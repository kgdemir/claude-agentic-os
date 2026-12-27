#!/usr/bin/env python3
"""SessionStart and PostModelSwitch hook: rules and reply style follow the model.

The installed rules are written for the newest model of each family. On an older
model this hook sends guides/models/5.5-and-older.md as context and turns the
caveman plugin on at its "ultra" level; on a newer one caveman stays off, the
default install.sh writes. A level the user picks by hand stands until the
session moves between an older and a newer model.

SessionStart names the model only when an interactive session starts or resumes,
not after /clear, so the last model is kept per running Claude Code process. With
no model known (`claude -p`) nothing is sent and nothing is changed.

It never blocks: on any error it writes one line to stderr and exits 0.
"""
import importlib.util
import json
import os
import pathlib
import re
import subprocess
import sys
import time

# First version of each family that the rules on this branch are written for.
NEWEST = {"opus": (5, 6), "sonnet": (5, 6), "fable": (5, 2), "haiku": (5, 5)}
OLDER, NEWER = "older", "newer"
CAVEMAN_LEVEL = {OLDER: "ultra", NEWER: "off"}
OLDER_RULES = os.path.join("guides", "models", "5.5-and-older.md")
STATE_DIR = ".follow-model"
STATE_MAX_AGE_SECONDS = 30 * 24 * 3600
CAVEMAN = "caveman@caveman"
LSP_HOOK = pathlib.Path(__file__).with_name("check-lsp-servers.py")
# Caveman's own SessionStart hook runs at the same time and writes its level; wait
# until that file is fresh, so this hook's level is the one that stays.
CAVEMAN_WAIT_SECONDS = 3
CAVEMAN_FRESH_SECONDS = 10
CAVEMAN_TIMEOUT_SECONDS = 5
POLL_SECONDS = 0.05
SAFE_ID = re.compile(r"[A-Za-z0-9_-]{1,128}")

CONFIG = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".claude")


def generation(model):
    """OLDER, NEWER, or "" when no model is given. An unknown name counts as newer."""
    if not model:
        return ""
    if re.search(r"claude-\d", model):  # claude-3-5-haiku-...: the old naming
        return OLDER
    match = re.search(r"(opus|sonnet|fable|haiku)-(\d{1,2})(?!\d)(?:-(\d{1,2})(?!\d))?", model)
    if not match:
        return NEWER
    version = (int(match[2]), int(match[3] or 0))
    return NEWER if version >= NEWEST[match[1]] else OLDER


def read(path):
    try:
        with open(path, encoding="utf-8") as fh:
            return fh.read().strip()
    except FileNotFoundError:
        return ""


def state_path(kind, key):
    return os.path.join(CONFIG, STATE_DIR, f"{kind}-{key}") if SAFE_ID.fullmatch(key or "") else ""


def remember(path, value):
    if not path:
        return
    folder = os.path.dirname(path)
    os.makedirs(folder, exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(value)
    for entry in os.scandir(folder):
        try:
            if time.time() - entry.stat().st_mtime > STATE_MAX_AGE_SECONDS:
                os.remove(entry.path)
        except FileNotFoundError:  # another session cleaned it up first
            pass


def caveman_enabled(event):
    """On in the user's settings and not turned off by the project's."""
    spec = importlib.util.spec_from_file_location("check_lsp_servers", LSP_HOOK)
    if spec is None or spec.loader is None:
        raise ImportError(f"cannot load {LSP_HOOK}")
    lsp = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True  # importing must not leave __pycache__ beside the hooks
    spec.loader.exec_module(lsp)
    return bool(lsp.enabled_plugins(pathlib.Path(CONFIG), lsp.project_dir(event)).get(CAVEMAN))


def caveman_file(event):
    session = event.get("session_id") or ""
    return os.path.join(CONFIG, ".caveman-sessions", session + ".mode") if SAFE_ID.fullmatch(session) else ""


def is_fresh(path):
    try:
        return time.time() - os.path.getmtime(path) < CAVEMAN_FRESH_SECONDS
    except FileNotFoundError:
        return False


def caveman_script():
    try:
        plugins = json.loads(read(os.path.join(CONFIG, "plugins", "installed_plugins.json")) or "{}")
        root = plugins["plugins"][CAVEMAN][0]["installPath"]
    except (KeyError, IndexError):
        return ""
    script = os.path.join(root, "src", "hooks", "caveman-activate.js")
    return script if os.path.isfile(script) else ""


def set_caveman(level, event, starting):
    """Run caveman's own start script at this level; return the rules it prints."""
    script, mode_file = caveman_script(), caveman_file(event)
    if not script or not mode_file or not caveman_enabled(event):
        return ""
    deadline = time.monotonic() + CAVEMAN_WAIT_SECONDS
    while starting and not is_fresh(mode_file) and time.monotonic() < deadline:
        time.sleep(POLL_SECONDS)
    if not os.path.exists(mode_file):
        return ""  # caveman keeps no level for this session
    payload = {"source": "startup", "session_id": event["session_id"], "cwd": event.get("cwd") or os.getcwd()}
    done = subprocess.run(["node", script], input=json.dumps(payload), capture_output=True, text=True,
                          encoding="utf-8", check=True, timeout=CAVEMAN_TIMEOUT_SECONDS,
                          env=dict(os.environ, CAVEMAN_DEFAULT_MODE=level))
    return "" if level == "off" else done.stdout.strip()


def main():
    event = json.load(sys.stdin)
    switched = event.get("hook_event_name") == "PostModelSwitch"
    source = event.get("source")
    process = state_path("process", os.environ.get("CLAUDE_PID"))
    session = state_path("session", event.get("session_id"))

    model = event.get("to_model") if switched else event.get("model")
    if model:
        remember(process, model)
    elif source == "startup":  # a new process: a stored model belongs to an old one
        if process and os.path.exists(process):
            os.remove(process)
    elif process:
        model = read(process)
    now = generation(model)
    if not now:
        return
    before = (read(session) if session else "") or (generation(event.get("from_model")) if switched else "")
    remember(session, now)

    parts = []
    if now == OLDER and (before != now or source == "compact"):
        parts.append(read(os.path.join(CONFIG, OLDER_RULES)))
    # A session from before this hook has no stored generation, only caveman's level.
    fresh_session = source in ("startup", "clear")
    caveman_was_on = not before and not fresh_session and read(caveman_file(event) or os.devnull) not in ("", "off")
    if now == NEWER and (before == OLDER or caveman_was_on):
        parts.append(f"The model is now {model}. Any rules for 5.5 and older models and any caveman "
                     "rules sent in this session no longer apply: write normal, clear sentences.")
    # A plain new session on a newer model already starts with caveman off.
    if before != now and not (now == NEWER and fresh_session):
        try:
            parts.append(set_caveman(CAVEMAN_LEVEL[now], event, starting=not switched))
        except (OSError, ValueError, subprocess.SubprocessError) as exc:
            print(f"follow-model: caveman level not changed: {exc}", file=sys.stderr)
    text = "\n\n".join(part for part in parts if part)
    if text:
        print(json.dumps({"hookSpecificOutput": {
            "hookEventName": event["hook_event_name"], "additionalContext": text}}))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:  # never get in the way of a session
        print(f"follow-model: {exc}", file=sys.stderr)
