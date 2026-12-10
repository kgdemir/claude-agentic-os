#!/usr/bin/env python3
"""UserPromptSubmit hook: when the prompt names a plugin, skill, command or agent
that is installed but off, tell Claude to offer turning it on; when it names one
that is on, to use it; when it asks for all tools, to use every one that is on
and offer the ones that are off (ADR-0025).

Plugins in install.sh's PLUGINS_OFF are installed but off (ADR-0024). Their
skills and agents are not in Claude's lists, so a request for one would be
answered without it and nobody would notice.

What counts as naming one:
  /name             a slash command or skill, `/prompt-optimizer`
  plugin:name       `ecc:code-reviewer`
  plugin            an off plugin's name as a word, "review using ecc"
  hyphenated-name   an item name with a hyphen, as a word, "prompt-optimizer"
A one-word item name ("plan", "learn") is too common in plain text to count,
and an on plugin's name alone ("stop caveman") is not a request for its tools.
"All tools" counts only after a word that asks to use them ("review using all
tools"), so "brief each agent" or "update all plugins" does not. A subagent's
result arrives as a prompt inside <task-notification>; that text is not the
user's and is left out.

Never blocks. Silent when the prompt names nothing. Reads which plugins are on
through check-lsp-servers.py, so both hooks see the same three scopes.
"""
import importlib.util
import json
import pathlib
import re
import sys

LSP_HOOK = pathlib.Path(__file__).with_name("check-lsp-servers.py")
SKILLS_GUIDE = "~/.claude/guides/tools/skills.md"
# Claude Code's own commands that an off plugin also names: typing one runs the
# built-in, so it is not a request for the plugin.
BUILT_IN_COMMANDS = frozenset({"plan", "security-review", "code-review", "review", "init", "simplify"})
SLASH = re.compile(r"(?<![\w/.~-])/([a-z0-9][\w-]*(?::[\w-]+)?)(?=[\s,.;:!?)]|$)", re.I)
QUALIFIED = re.compile(r"(?<![\w/.:-])([a-z0-9][\w-]*):([a-z0-9][\w-]*)(?![\w/:-])", re.I)
WORD = re.compile(r"(?<![\w/.:-])([a-z0-9][a-z0-9-]*[a-z0-9])(?![\w/:-])", re.I)
ALL_TOOLS = re.compile(
    r"\b(?:use|using|with|run|running|try|apply)\s+(?:all|every)\s+(?:of\s+)?"
    r"(?:the\s+|your\s+|available\s+|possible\s+)*(?:tools?|skills?|agents?|plugins?|reviewers?)\b", re.I)
TASK_NOTIFICATION = re.compile(r"<task-notification>.*?(?:</task-notification>|\Z)", re.S)


def load_lsp_hook():
    spec = importlib.util.spec_from_file_location("check_lsp_servers", LSP_HOOK)
    if spec is None or spec.loader is None:
        raise ImportError(f"cannot load {LSP_HOOK}")
    module = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True  # importing must not leave __pycache__ beside the hooks
    spec.loader.exec_module(module)
    return module


def item_names(root: pathlib.Path) -> set:
    """Skill folder names, and command and agent file names, under one root."""
    names = {p.parent.name for p in root.glob("skills/*/SKILL.md")}
    names |= {p.stem for p in root.glob("commands/*.md")}
    names |= {p.stem for p in root.glob("agents/*.md")}
    return {n.lower() for n in names}


def inventory(lsp, config: pathlib.Path) -> dict:
    """{plugin id: item names} for every installed plugin."""
    installed = lsp.load(config / "plugins" / "installed_plugins.json") or {}
    plugins = installed.get("plugins") if isinstance(installed, dict) else None
    if not isinstance(plugins, dict):
        return {}
    found = {}
    for plugin_id in plugins:
        if isinstance(plugin_id, str) and "@" in plugin_id:
            names = set()
            for path in lsp.install_paths(config, plugin_id):
                names |= item_names(path)
            found[plugin_id] = names
    return found


def mentions(prompt: str):
    """(slash names, (plugin, item) pairs, pairs typed as slash commands, plain
    words), all lower case."""
    slashes = {m.group(1).lower() for m in SLASH.finditer(prompt)}
    pairs = {(m.group(1).lower(), m.group(2).lower()) for m in QUALIFIED.finditer(prompt)}
    slash_pairs = {tuple(s.split(":", 1)) for s in slashes if ":" in s}
    words = {m.group(1).lower() for m in WORD.finditer(prompt)}
    return {s for s in slashes if ":" not in s}, pairs | slash_pairs, slash_pairs, words


def classify(prompt: str, plugins: dict, enabled: dict, own: set):
    """({off plugin id: names that point to it}, [(name, on plugin id)], all tools?)."""
    short = {}
    for plugin_id in plugins:
        short.setdefault(plugin_id.split("@", 1)[0].lower(), []).append(plugin_id)
    on = {p for p in plugins if enabled.get(p) is True}
    off = {p for p in plugins if enabled.get(p) is False}
    slashes, pairs, slash_pairs, words = mentions(prompt)
    off_hits, on_hits = {}, []

    def owners(name):
        return [p for p, names in plugins.items() if name in names]

    for plugin, name in pairs:
        for plugin_id in short.get(plugin, []):
            if name not in plugins[plugin_id]:
                continue
            if plugin_id in off:
                off_hits.setdefault(plugin_id, []).append(f"{plugin}:{name}")
            elif plugin_id in on and (plugin, name) not in slash_pairs:  # a slash command already runs
                on_hits.append((f"{plugin}:{name}", plugin_id))
    for word in words:
        for plugin_id in short.get(word, []):
            if plugin_id in off:
                off_hits.setdefault(plugin_id, []).append(word)
    items = slashes | {w for w in words if "-" in w and w not in short}
    for name in sorted(items):
        found = owners(name)
        if not found or name in own or name in BUILT_IN_COMMANDS:
            continue
        on_owners = [p for p in found if p in on]
        if on_owners:
            if name not in slashes:  # a slash command of an on plugin already runs
                on_hits.append((name, on_owners[0]))
            continue
        for plugin_id in found:
            if plugin_id in off:
                off_hits.setdefault(plugin_id, []).append(("/" if name in slashes else "") + name)
    return off_hits, on_hits, bool(ALL_TOOLS.search(prompt)), sorted(off)


def own_items(config: pathlib.Path, workspace: str) -> set:
    """Names of the user's and the project's own skills, commands and agents."""
    names = item_names(config)
    if workspace:
        names |= item_names(pathlib.Path(workspace) / ".claude")
    return names


def note_for(off_hits: dict, on_hits: list, all_tools: bool, off: list) -> str:
    parts = []
    if off_hits:
        named = "; ".join(f"`{p}` ({', '.join(f'`{n}`' for n in sorted(set(names)))})"
                          for p, names in sorted(off_hits.items()))
        parts.append(
            f"The prompt names plugins that are installed but off: {named}. Before the task, ask "
            "the user in one AskUserQuestion whether to turn each on: for this project "
            "(`claude plugin enable <id> --scope local`, recommended), everywhere "
            "(`--scope user`), or go on without it. After the command runs, the user types "
            "`/reload-plugins`; then use what the prompt named.")
    if on_hits:
        named = ", ".join(f"`{n}` (`{p}`)" for n, p in on_hits)
        parts.append(f"The prompt names tools that are on: {named}. Use them for this request.")
    if all_tools:
        rest = [p for p in off if p not in off_hits]
        offer = (f" Off now, offer in the same AskUserQuestion the ones that fit the task: "
                 f"{', '.join(f'`{p}`' for p in rest)}." if rest else "")
        parts.append(
            "The user asked for all tools: use every tool that is on and fits the task "
            f"({SKILLS_GUIDE} lists them by task); this request overrides \"one reviewer per "
            f"diff\".{offer}")
    return " ".join(parts)


def main() -> int:
    try:
        event = json.load(sys.stdin)
    except ValueError as exc:
        print(f"check-plugin-mention: unreadable event: {exc}", file=sys.stderr)
        return 0
    try:
        return mention_check(event)
    except Exception as exc:  # a broken hook must never get in the way of a prompt
        print(f"check-plugin-mention: {type(exc).__name__}: {exc}", file=sys.stderr)
        return 0


def mention_check(event: object) -> int:
    prompt = event.get("prompt") if isinstance(event, dict) else None
    if not isinstance(prompt, str):
        return 0
    prompt = TASK_NOTIFICATION.sub("", prompt)
    if not prompt.strip():
        return 0
    lsp = load_lsp_hook()
    config = lsp.config_dir()
    workspace = lsp.project_dir(event)
    plugins = inventory(lsp, config)
    if not plugins:
        return 0
    off_hits, on_hits, all_tools, off = classify(
        prompt, plugins, lsp.enabled_plugins(config, workspace), own_items(config, workspace))
    if not (off_hits or on_hits or all_tools):
        return 0
    out: dict = {"hookSpecificOutput": {"hookEventName": "UserPromptSubmit",
                                  "additionalContext": note_for(off_hits, on_hits, all_tools, off)}}
    if off_hits:
        out["systemMessage"] = "Installed but off: " + ", ".join(sorted(off_hits)) + "; Claude will offer to turn it on."
    json.dump(out, sys.stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main())
