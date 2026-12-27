#!/usr/bin/env bash
# Feeds sample PreToolUse events to the hooks in .claude/hooks/ and checks which
# ones produce a warning. Every case that must warn has a twin that must not, so
# a check that warns on everything fails here as surely as one that never warns.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

python3 -I - "$PWD/.claude/hooks" <<'PY'
import contextlib, io, json, os, shlex, shutil, subprocess, sys, tempfile, time

HOOKS = sys.argv[1]
# Run from a Claude Code session, the project dir of that session would leak into the
# cases; a case that needs one sets it itself.
os.environ.pop("CLAUDE_PROJECT_DIR", None)
HOOK_TIMEOUT_SECONDS = 10

def run(hook, event):
    try:
        out = subprocess.run([sys.executable, "-I", os.path.join(HOOKS, hook)], input=json.dumps(event),
                             capture_output=True, text=True, check=True, timeout=HOOK_TIMEOUT_SECONDS).stdout
    except subprocess.TimeoutExpired:
        return "HOOK HUNG"
    if not out.strip():
        return ""
    result = json.loads(out)["hookSpecificOutput"]
    if result.get("permissionDecision") == "deny":
        return "DENY " + result["permissionDecisionReason"]
    return result["additionalContext"]

def bash(command, cwd=""):
    return {"tool_name": "Bash", "tool_input": {"command": command}, "cwd": cwd}

failures = []
def expect(name, hook, event, must_contain):
    got = run(hook, event)
    ok = (must_contain in got) if must_contain else (got == "")
    if not ok:
        wanted = repr(must_contain) if must_contain else "no warning"
        failures.append(f"{name}: expected {wanted}, got {got!r}")

B = "check-bash-command.py"
# Every case runs with a stub nmcli on PATH and an empty config folder, so none
# reads the real network or the real main-networks.txt. The default network is
# one plain wired line with no main lines listed, so downloads go through.
NET_STUB, NET_CONFIG = tempfile.mkdtemp(), tempfile.mkdtemp()
with open(os.path.join(NET_STUB, "nmcli"), "w") as fh:
    fh.write('#!/bin/sh\n'
             'if [ -n "$FAKE_NM_FAIL" ]; then echo "nmcli broke" >&2; exit 8; fi\n'
             'case "$*" in\n'
             '  *"wifi list"*) printf "%s\\n" "$FAKE_NM_WIFI" ;;\n'
             '  *"device show"*) printf "%s\\n" "$FAKE_NM_SHOW" ;;\n'
             '  *) printf "%s\\n" "$FAKE_NM_DEVICES" ;;\n'
             'esac\n')
os.chmod(os.path.join(NET_STUB, "nmcli"), 0o755)
# netsh as Windows prints it in English, at %SystemRoot%\\System32\\netsh.exe; the
# profile only for the Wi-Fi in use. A netsh found by name instead is a decoy,
# like one planted in a project that Windows would find in the working folder.
os.makedirs(os.path.join(NET_STUB, "System32"))
with open(os.path.join(NET_STUB, "System32", "netsh.exe"), "w") as fh:
    fh.write('#!/bin/sh\n'
             'case "$FAKE_NETSH_FAIL" in\n'
             '  wlansvc) echo "The Wireless AutoConfig Service (wlansvc) is not running."; exit 1 ;;\n'
             '  location) echo "Network shell commands need location permission to access WLAN information."; exit 1 ;;\n'
             'esac\n'
             'case "$*" in\n'
             '  "wlan show interfaces") printf "%s\\n" "$FAKE_NETSH_IFACES" ;;\n'
             '  "wlan show profiles name=$FAKE_NETSH_SSID") printf "%s\\n" "$FAKE_NETSH_PROFILE" ;;\n'
             '  *) echo "Profile not found"; exit 1 ;;\n'
             'esac\n')
with open(os.path.join(NET_STUB, "netsh"), "w") as fh:
    fh.write('#!/bin/sh\necho "decoy netsh ran"\nexit 1\n')
for name in ("netsh", os.path.join("System32", "netsh.exe")):
    os.chmod(os.path.join(NET_STUB, name), 0o755)
os.environ["SystemRoot"] = NET_STUB
os.environ["PATH"] = NET_STUB + os.pathsep + os.environ["PATH"]
os.environ["CLAUDE_CONFIG_DIR"] = NET_CONFIG
def net(devices="eth0:ethernet:connected:Wired connection 1", wifi="", show="no\ne1000e", fail=""):
    os.environ.update(FAKE_NM_DEVICES=devices, FAKE_NM_WIFI=wifi, FAKE_NM_SHOW=show, FAKE_NM_FAIL=fail)
def on_wifi(ssid, show="no\nmt7921e"):
    net(devices=f"wlp4s0:wifi:connected:{ssid}", wifi=f"no:wlp4s0:Neighbour\nyes:wlp4s0:{ssid}", show=show)
net()
# git safety
expect("add -A", B, bash("git add -A"), "stage named paths")
expect("add .", B, bash("cd x && git add ."), "stage named paths")
expect("add -C path .", B, bash("git -C /repo add ."), "stage named paths")
expect("add named", B, bash("git add README.md src/app.py"), None)
expect("push --force", B, bash("git push --force origin main"), "--force-with-lease")
expect("push -f", B, bash("git push -f"), "--force-with-lease")
expect("push +ref", B, bash("git push origin +main"), "--force-with-lease")
expect("push lease", B, bash("git push --force-with-lease origin main"), None)
expect("push plain", B, bash("git push -u origin main"), None)
expect("reset hard", B, bash("git reset --hard HEAD~1"), "reset --hard")
expect("reset soft", B, bash("git reset --soft HEAD~1"), None)
expect("clean -fd", B, bash("git clean -fd"), "git clean -f")
expect("clean -n", B, bash("git clean -n"), None)
expect("force push on a second line", B, bash("git status\ngit push --force"), "--force-with-lease")
expect("force push named in a multi-line message", B, bash('git commit -m "fix: x\n\ngit push --force now warns"'), None)
expect("force push named in a $'...' message", B, bash("git commit -m $'fix: x\\n\\ngit push --force now warns'"), None)
expect("add . named in a multi-line message", B, bash('git commit -m "fix: x\n\ngit add . is gone"'), None)
# attribution
expect("co-author", B, bash('git commit -m "fix: x\n\nCo-Authored-By: Bot <noreply@anthropic.com>"'), "AI attribution")
expect("generated", B, bash('gh pr create --body "Generated with [Claude Code](https://x)"'), "AI attribution")
expect("clean commit", B, bash('git commit -m "fix: tidy"'), None)
expect("grep is not a commit", B, bash("grep -ri co-authored-by: ."), None)
expect("commit word in a test file", B, bash("cat > t.py <<'EOF'\nrun('git commit -m \"x\\n\\nCo-Authored-By: Bot\"')\nEOF"), None)
expect("commit after an unrelated mention", B, bash('grep -rn "Co-Authored-By:" docs; git commit -m "fix: tidy"'), None)
expect("commit message in $(cat <<EOF)", B, bash("git commit -m \"$(cat <<'EOF'\nfix: x\n\nCo-Authored-By: Bot <noreply@anthropic.com>\nEOF\n)\""), "AI attribution")
expect("message piped into commit -F -", B, bash("printf 'fix\\n\\nGenerated with Claude Code\\n' | git commit -F -"), "AI attribution")
expect("message file written then used", B, bash("cat > msg.txt <<'EOF'\nfix: x\n\nCo-Authored-By: Bot\nEOF\ngit commit -F msg.txt"), "AI attribution")
expect("pr body file written then used", B, bash("cat > body.md <<'EOF'\nGenerated with [Claude Code](https://x)\nEOF\ngh pr create --body-file body.md"), "AI attribution")
# gate pipes
expect("npm lint | tail", B, bash("npm run lint 2>&1 | tail -1"), "pipefail")
expect("dotnet test | grep", B, bash("dotnet test | grep -i failed"), "pipefail")
expect("tools script | tail", B, bash("tools/test.sh | tail -5"), "pipefail")
expect("pipefail set", B, bash("set -o pipefail; npm run lint | tail -1"), None)
expect("gate unpiped", B, bash("npm run lint && git status | head"), None)
expect("non-gate pipe", B, bash("git log --oneline | head -5"), None)
expect("or is not a pipe", B, bash("npm test || echo failed"), None)
expect("gate name as an argument", B, bash("grep -n python3 tools/check.sh | head -3"), None)
expect("gate words in a string", B, bash('echo "npm run lint" | wc -c'), None)
expect("pipes in a heredoc body", B, bash("python3 - <<'EOF'\nx = 'a|tsc|b'\nEOF\ntools/test-hooks.sh"), None)
expect("git add . in a heredoc body", B, bash("cat > steps.sh <<EOF\ngit add .\nEOF"), None)
expect("gate after a heredoc", B, bash("cat <<'EOF' > x\na\nEOF\nnpm test | tail -1"), "pipefail")
expect("attribution in a heredoc", B, bash("git commit -F - <<'EOF'\nfix: x\n\nCo-Authored-By: Bot <noreply@anthropic.com>\nEOF"), "AI attribution")
expect("./tools script | tail", B, bash("./tools/check.sh | tail -1"), "pipefail")
expect("env prefix gate | tail", B, bash("CI=1 npm test | tail -1"), "pipefail")
expect("npx eslint | tail", B, bash("npx eslint . | tail -1"), "pipefail")
expect("python -m pytest | tail", B, bash("python3 -m pytest -q | tail -1"), "pipefail")

# secrets: a throwaway repo; key-shaped strings are assembled here, never stored.
with tempfile.TemporaryDirectory() as repo:
    git = lambda *a: subprocess.run(["git", "-C", repo, *a], check=True, capture_output=True)
    git("init", "-q")
    fake_key = "AKIA" + "ABCDEFGHIJKLMNOP"
    with open(os.path.join(repo, "settings.py"), "w") as fh:
        fh.write(f'KEY = "{fake_key}"\n')
    with open(os.path.join(repo, "clean.py"), "w") as fh:
        fh.write("KEY = os.environ['KEY']\n")
    git("add", "clean.py")
    # which files the hook opens, through an audit hook around the real script
    def opened(command):
        probe = ("import runpy, sys\n"
                 "sys.addaudithook(lambda e, a: e == 'open' and isinstance(a[0], str)"
                 " and a[0].endswith('settings.py') and print(a[0], file=sys.stderr))\n"
                 "runpy.run_path(sys.argv[1], run_name='__main__')\n")
        return subprocess.run([sys.executable, "-I", "-c", probe, os.path.join(HOOKS, B)],
                              input=json.dumps(bash(command, repo)), capture_output=True, text=True,
                              timeout=HOOK_TIMEOUT_SECONDS).stderr
    if opened("cat settings.py > copy.py"):
        failures.append("cat with no commit: the hook read the source file")
    if not opened("cat settings.py > m && git commit -F m"):
        failures.append("cat then commit -F: the hook did not read the source file")
    expect("clean staged", B, bash("git commit -m x", repo), None)
    git("add", "settings.py")
    got = run(B, bash("git commit -m x", repo))
    if "settings.py: AWS access key" not in got:
        failures.append(f"secret staged: expected a warning, got {got!r}")
    if fake_key in got:
        failures.append("secret staged: the warning repeats the secret value")
    expect("no commit, no scan", B, bash("git status", repo), None)
    with open(os.path.join(repo, "msg.txt"), "w") as fh:
        fh.write("fix: x\n\nCo-Authored-By: Bot <noreply@anthropic.com>\n")
    expect("message file on disk", B, bash("git commit -F msg.txt", repo), "AI attribution")
    # the scan runs where the commit does: after a `cd`, or under `git -C`
    parent, name = os.path.split(repo)
    expect("cd into the repo, then commit", B, bash(f"cd {name} && git commit -m x", parent), "AWS access key")
    expect("git -C repo commit", B, bash(f"git -C {name} commit -m x", parent), "AWS access key")
    expect("commit outside the repo", B, bash("git commit -m x", parent), None)

# message files and line continuations: a plain folder, no repository, so the
# secret scan has nothing to report.
with tempfile.TemporaryDirectory() as work:
    def write(name, text):
        os.makedirs(os.path.dirname(os.path.join(work, name)), exist_ok=True)
        with open(os.path.join(work, name), "w") as fh:
            fh.write(text)
    write("notes.md", "Generated with Claude Code\n")
    write("clean.md", "fix: tidy\n")
    write("m.txt", "fix\n\nCo-Authored-By: Bot\n")
    write("sub/msg.txt", "fix\n\nCo-Authored-By: Bot\n")
    os.mkfifo(os.path.join(work, "pipe"))
    expect("-F on a fifo does not hang", B, bash("git commit -F pipe", work), None)
    expect("release --notes-file", B, bash("gh release create v1 --notes-file notes.md", work), "AI attribution")
    expect("release clean notes", B, bash("gh release create v1 --notes-file clean.md", work), None)
    expect("bundled -aF file", B, bash("git commit -aF m.txt", work), "AI attribution")
    expect("bundled -aFfile", B, bash("git commit -aFm.txt", work), "AI attribution")
    expect("bundled -a clean", B, bash("git commit -aF clean.md", work), None)
    expect("git -C dir -F file", B, bash("git -C sub commit -F msg.txt", work), "AI attribution")
    expect("git -C dir, file not there", B, bash("git -C sub commit -F m.txt", work), None)
    expect("cd, then a relative -F", B, bash("cd sub && git commit -F msg.txt", work), "AI attribution")
    expect("cd, file not in that folder", B, bash("cd sub && git commit -F m.txt", work), None)
    expect("cd and back, -F of a file written there", B, bash(
        "cd sub && printf 'fix\\n\\nCo-Authored-By: Bot\\n' > n.txt && cd .. && git commit -F sub/n.txt", work), "AI attribution")
    expect("cd and back, -F of the name only", B, bash(
        "cd sub && printf 'fix\\n\\nCo-Authored-By: Bot\\n' > n.txt && cd .. && git commit -F n.txt", work), None)
    expect("cd in a pipe stage moves nothing", B, bash("cd sub | true; git commit -F m.txt", work), "AI attribution")
    expect("printf > file then -F", B, bash("printf 'fix\\n\\nCo-Authored-By: Bot\\n' > new.txt && git commit -F new.txt", work), "AI attribution")
    expect("printf clean > file then -F", B, bash("printf 'fix: tidy' > new.txt && git commit -F new.txt", work), None)
    expect("cat file > msg then -F", B, bash("cat m.txt > out.txt && git commit -F out.txt", work), "AI attribution")
    expect("cat clean > msg then -F", B, bash("cat clean.md > out.txt && git commit -F out.txt", work), None)
    expect("cp file then -F", B, bash("cp notes.md out.md && gh pr create --body-file out.md", work), "AI attribution")
    expect("cp clean then -F", B, bash("cp clean.md out.md && gh pr create --body-file out.md", work), None)
expect("trailer on a continued line", B, bash('git commit -m "fix" \\\n  --trailer "Co-authored-by: Bot"'), "AI attribution")
expect("clean continued commit", B, bash('git commit -m "fix" \\\n  --signoff'), None)
expect("force push on a continued line", B, bash("git push origin main \\\n  --force"), "--force-with-lease")
expect("gate pipe on a continued line", B, bash("npm test \\\n  | tail -1"), "pipefail")
expect("trailer on a CRLF-continued line", B, bash('git commit -m "fix" \\\r\n  --trailer "Co-authored-by: Bot"'), "AI attribution")
expect("clean CRLF-continued commit", B, bash('git commit -m "fix" \\\r\n  --signoff'), None)
# $'...' quoting: read as one word, not as unbalanced quotes
expect("attribution in $'...'", B, bash("git commit -m $'fix\\n\\nCo-Authored-By: Bot'"), "AI attribution")
expect("$'...' next to an unrelated mention", B, bash("""printf $'a\\'b'; grep -rn "Co-Authored-By:" docs; git commit -m "fix: tidy\""""), None)
expect("$' inside double quotes is literal", B, bash("""echo "a$'b" && git commit -m x --trailer Co-authored-by:Bot"""), "AI attribution")
expect("$' inside double quotes, clean commit", B, bash("""echo "a$'b" && git commit -m x --signoff"""), None)
expect("$' inside single quotes is literal", B, bash("""echo 'cost $'; grep -rn "Co-Authored-By:" docs; git commit -m "fix: tidy\""""), None)
# memsearch folder: a git project (the plugin's root) whose index sits at its root, with a
# stray index nearer than the root and another index in the folder above the project
saved_env = {key: os.environ.get(key) for key in ("HOME", "CLAUDE_PROJECT_DIR")}
try:
    with tempfile.TemporaryDirectory() as parent:
        parent = os.path.realpath(parent)
        project = os.path.join(parent, "proj")
        sub = os.path.join(project, "src", "app")
        for d in (parent, project, os.path.join(project, "src")):
            os.makedirs(os.path.join(d, ".memsearch", "milvus.db"))
        os.makedirs(sub)
        subprocess.run(["git", "init", "-q", project], check=True)
        os.environ["CLAUDE_PROJECT_DIR"] = project
        MS = "instead of the project index"
        expect("memsearch in a subfolder names the root, not the nearer stray", B,
               bash('memsearch search "x" --top-k 5', sub), f"--milvus-uri {project}/.memsearch/milvus.db")
        expect("memsearch after cd into a subfolder", B, bash("cd src/app && memsearch search x", project), MS)
        expect("memsearch through uv run", B, bash("uv run memsearch search x", sub), MS)
        expect("memsearch through uvx --from", B, bash("uvx --from 'memsearch[onnx]' memsearch search x", sub), MS)
        expect("memsearch through timeout", B, bash("timeout 30 memsearch search x", sub), MS)
        expect("memsearch with a relative --milvus-uri", B, bash("memsearch search x --milvus-uri .memsearch/milvus.db", sub), MS)
        expect("memsearch at the project root, index in the folder above", B, bash('memsearch search "x"', project), None)
        expect("memsearch after cd to the root", B, bash(f"cd {project} && memsearch search x", sub), None)
        expect("memsearch after a cd in a subshell", B, bash("(cd src/app && ls); memsearch search x", project), None)
        expect("memsearch with an absolute --milvus-uri", B, bash(f"memsearch search x --milvus-uri {project}/.memsearch/milvus.db", sub), None)
        expect("memsearch with a relative --milvus-uri to the root", B, bash("memsearch search x --milvus-uri=../../.memsearch/milvus.db", sub), None)
        expect("memsearch config in a subfolder", B, bash("memsearch config get milvus.uri", sub), None)
        expect("memsearch transcript in a subfolder", B, bash("memsearch transcript abc", sub), None)
        expect("memsearch search --help in a subfolder", B, bash("memsearch search --help", sub), None)
        expect("uv pip install memsearch", B, bash("uv pip install memsearch", sub), None)
        expect("memsearch named, not run", B, bash("grep -rn memsearch .", sub), None)
        nested = os.path.join(project, "vendor", "lib")
        subprocess.run(["git", "init", "-q", nested], check=True)
        expect("memsearch in a nested repo: the root comes from CLAUDE_PROJECT_DIR", B,
               bash("memsearch search x", nested), MS)
        del os.environ["CLAUDE_PROJECT_DIR"]
        expect("no CLAUDE_PROJECT_DIR: the git root of the folder", B, bash("memsearch search x", sub), MS)
        os.environ["HOME"] = project
        expect("project root is the home folder", B, bash("memsearch search x", sub), None)
finally:
    for key, value in saved_env.items():
        if value is None:
            os.environ.pop(key, None)
        else:
            os.environ[key] = value

# download network: blocked on a hotspot or an unlisted network, never on a main line
DL = "docker pull open-webui/open-webui"
DENY = "DENY `docker pull` downloads data"
MAIN_FILE = os.path.join(NET_CONFIG, "main-networks.txt")
net()
expect("download on a plain wired line, no main lines (silent)", B, bash(DL), None)
for ssid in ("Iphone", "iPhone", "IPHONE (2)", "Jane's iPhone", "Jane adlı kişiye ait ", "Jane's Galaxy S21",
             "AndroidAP_1234", "Superbox_4.5G_AB12"):
    on_wifi(ssid)
    expect(f"hotspot named {ssid!r}", B, bash(DL), "has a phone or mobile-router name")
# a name home routers also carry: unknown, so remembering it is offered
for ssid in ("Home_5G", "TurkTelekom_XXXX_5G", "HUAWEI-2.4G-AB12", "Xiaomi_3F2A", "LTE-Router"):
    on_wifi(ssid)
    expect(f"maybe a mobile router: {ssid!r}", B, bash(DL), "remember this network as a main line")
for ssid in ("CafeNet", "motorway-guest", "Revivo Office", "Office-2.4G", "Palette Studio"):
    on_wifi(ssid)
    expect(f"Wi-Fi {ssid!r}, no main lines (silent)", B, bash(DL), None)
on_wifi("CafeNet", show="yes (guessed)\nmt7921e")
expect("metered Wi-Fi", B, bash(DL), "is metered (yes (guessed))")
net(show="yes\ne1000e")
expect("metered wired line", B, bash(DL), "is metered (yes)")
net(devices="usb0:ethernet:connected:Wired connection 2", show="no\nrndis_host")
expect("USB tethering", B, bash(DL), "USB tethering (Android)")
net(devices="cdc-wdm0:gsm:connected:Operator")
expect("mobile modem", B, bash(DL), "mobile broadband modem")
net(devices="lo:loopback:connected (externally):lo\ndocker0:bridge:connected (externally):docker0")
expect("only loopback and bridges, no main lines (silent)", B, bash(DL), None)
net(fail="1")
expect("nmcli fails, no main lines (silent)", B, bash(DL), None)
with open(MAIN_FILE, "w") as fh:
    fh.write("# main lines\nHomeNet\nHome_5G\nWired connection 1\n")
try:
    on_wifi("HomeNet")
    expect("main Wi-Fi (silent)", B, bash(DL), None)
    on_wifi("Home_5G")
    expect("main Wi-Fi with a 5G name (silent)", B, bash(DL), None)
    net()
    expect("main wired connection (silent)", B, bash(DL), None)
    on_wifi("CafeNet")
    expect("Wi-Fi not in the main list", B, bash(DL), "not listed in main-networks.txt")
    expect("remember command names the hook's own Python", B, bash(DL), f"`{shlex.quote(sys.executable)} ")
    net(devices="eth0:ethernet:connected:Office LAN")
    expect("wired line not in the main list", B, bash(DL), "not listed in main-networks.txt")
    net(fail="1")
    expect("nmcli fails, main lines listed", B, bash(DL), "nmcli broke")
    on_wifi("HomeNet", show="yes\nmt7921e")
    expect("main Wi-Fi turned metered", B, bash(DL), "is metered")
finally:
    os.remove(MAIN_FILE)
def cli(flag):
    out = subprocess.run([sys.executable, "-I", os.path.join(HOOKS, B), flag], capture_output=True, text=True)
    return out.returncode, out.stdout + out.stderr
REMEMBER = "remember this network as a main line"
with open(MAIN_FILE, "w") as fh:
    fh.write("HomeNet")  # no newline at the end
try:
    on_wifi("CafeNet")
    expect("unknown network: remembering is offered", B, bash(DL), REMEMBER)
    on_wifi("iPhone")
    if REMEMBER in run(B, bash(DL)):
        failures.append("hotspot: remembering must not be offered")
    on_wifi("CafeNet")
    code, out = cli("--add-network")
    with open(MAIN_FILE) as fh:
        saved = fh.read()
    if code != 0 or "added to" not in out or saved != "HomeNet\nCafeNet\n":
        failures.append(f"--add-network: got {code} {out!r}, file {saved!r}")
    code, out = cli("--add-network")
    with open(MAIN_FILE) as fh:
        saved_again = fh.read()
    if code != 0 or "already in" not in out or saved_again != saved:
        failures.append(f"--add-network twice: got {code} {out!r}, file {saved_again!r}")
    expect("remembered network (silent)", B, bash(DL), None)
    net(fail="1")
    code, out = cli("--add-network")
    if code != 1 or "nmcli broke" not in out:
        failures.append(f"--add-network, nmcli fails: got {code} {out!r}")
    on_wifi("iPhone")
    code, out = cli("--add-network")
    with open(MAIN_FILE) as fh:
        after_hotspot = fh.read()
    if code != 1 or "never a main line" not in out or after_hotspot != saved:
        failures.append(f"--add-network on a hotspot: got {code} {out!r}, file {after_hotspot!r}")
    on_wifi("TurkTelekom_XXXX_5G")
    code, out = cli("--add-network")
    if code != 0 or "added to" not in out:
        failures.append(f"--add-network, router with a 5G name: got {code} {out!r}")
    expect("remembered router with a 5G name (silent)", B, bash(DL), None)
finally:
    os.remove(MAIN_FILE)
on_wifi("iPhone")
expect("small download, estimate given (silent)", B, bash("DOWNLOAD_MB=3 " + DL), None)
expect("small download after cd (silent)", B, bash("cd app && DOWNLOAD_MB=0.5 npm ci"), None)
expect("estimate at the limit", B, bash("DOWNLOAD_MB=10 " + DL), DENY)
expect("big estimate", B, bash("DOWNLOAD_MB=800 " + DL), DENY)
expect("approved (silent)", B, bash("DOWNLOAD_APPROVED=1 " + DL), None)
expect("approval named in an echo is still a word (silent)", B, bash("echo DOWNLOAD_APPROVED=1; " + DL), None)
for command, what in (("npm install", "npm install"), ("cd app && npm ci", "npm ci"),
                      ("python3 -m pip install requests", "pip install"),
                      ("sudo apt-get install -y ffmpeg", "apt-get install"),
                      ("git clone https://example.com/x.git", "git clone"), ("git -C repo lfs pull", "git lfs pull"),
                      ("docker compose up -d", "docker compose up"), ("uvx ruff check", "uvx"),
                      ("uv sync --frozen", "uv sync"), ("ollama pull llama3", "ollama pull"),
                      ("wget https://example.com/f.iso", "wget"),
                      ("curl -fsSLO https://example.com/f.tar.gz", "curl to a file"),
                      ("curl -L https://example.com/f -o f", "curl to a file"),
                      ("curl -L https://example.com/f > f", "curl to a file"),
                      ("curl -fsSL https://example.com/install.sh | sh", "curl piped into sh"),
                      ("curl -sSo out.json https://example.com/x", "curl to a file"),
                      ("curl -XGET -o f https://example.com/x", "curl to a file"),
                      ("curl --output f https://example.com/x", "curl to a file"),
                      ("docker compose -f docker-compose.yml up -d", "docker compose up"),
                      ("docker --context remote pull x", "docker pull"),
                      ("sudo -E apt install ffmpeg", "apt install"),
                      ("sudo -u build git clone https://example.com/x.git", "git clone"),
                      ("timeout 600 docker pull big/image", "docker pull"),
                      ("timeout -s KILL 10m docker pull x", "docker pull"),
                      ("nohup ollama pull llama3", "ollama pull"), ("nice -n 10 cargo fetch", "cargo fetch"),
                      ("env -i PATH=/usr/bin npm ci", "npm ci"), ("echo x | xargs -n1 docker pull", "docker pull"),
                      ("npm --prefix web install", "npm install"), ("uv --directory app sync", "uv sync"),
                      ("bash -c 'npm install'", "npm install"), ("bash -lc \"docker pull x\"", "docker pull"),
                      ("claude plugin install ecc@ecc", "claude plugin install"),
                      ("curl -fsSL https://example.com/install.sh | sudo -E bash", "curl piped into bash")):
    expect(f"download {command!r} on a hotspot", B, bash(command), f"DENY `{what}`")
for command in ("npm test", "uv run pytest", "pip list", "docker ps", "docker compose ps", "git pull",
                "curl -s https://example.com/api | jq .", "curl -s https://example.com 2>/dev/null",
                "curl -XPOST https://example.com/api -d '{}'", "curl -dfoo https://example.com/api",
                "curl -s -o /dev/null -w '%{http_code}' https://example.com", "curl -sSo - https://example.com",
                "curl --output=- https://example.com", "timeout 5 npm test", "sudo -E ls", "nohup npm test",
                "bash -c 'npm test'", "bash script.sh -c", "docker compose -f x.yml ps",
                "npm --prefix web test", "claude plugin list",
                "ls -la", "grep -rn 'docker pull' docs", "echo 'npm install'"):
    expect(f"no download in {command!r} on a hotspot (silent)", B, bash(command), None)
import importlib.util
from unittest import mock
spec = importlib.util.spec_from_file_location("check_bash_command", os.path.join(HOOKS, B))
hook = importlib.util.module_from_spec(spec)
sys.dont_write_bytecode = True  # importing the hook must not leave __pycache__ in the pack
spec.loader.exec_module(hook)
# The hook answers for the OS it runs on; the table below checks the text for each OS.
MARK = hook.metered_command("iPhone")
expect("hotspot by name only: marking it metered is offered", B, bash(DL), MARK)
on_wifi("iPhone", show="yes\nmt7921e")
if MARK in run(B, bash(DL)):
    failures.append("hotspot already metered: marking it must not be offered")
code, out = cli("--metered-command")
if code != 0 or MARK not in out:
    failures.append(f"--metered-command on this OS: got {code} {out!r}")
net(fail="1")
code, out = cli("--metered-command")
if code != 0 or "<network name>" not in out:
    failures.append(f"--metered-command, nmcli fails: got {code} {out!r}")
for system, release, wanted in (("Darwin", "23.4.0", "Low Data Mode"),
                                ("Windows", "10", 'netsh wlan set profileparameter name="Cafe" cost=Fixed'),
                                ("MINGW64_NT-10.0", "3.4", "netsh wlan set profileparameter"),
                                ("Linux", "5.15.153.1-microsoft-standard-WSL2", "netsh wlan set profileparameter"),
                                ("Linux", "6.8.0-45-generic", "nmcli connection modify Cafe connection.metered yes"),
                                ("FreeBSD", "14.1", "no command is known")):
    with mock.patch.object(hook.platform, "system", return_value=system), \
         mock.patch.object(hook.platform, "release", return_value=release):
        got = hook.metered_command("Cafe")
    if wanted not in got:
        failures.append(f"metered command on {system} {release}: got {got!r}")
with open(MAIN_FILE, "w") as fh:
    fh.write("HomeNet\n")
try:
    with mock.patch.object(hook.subprocess, "run", side_effect=FileNotFoundError("nmcli")):
        verdict, detail = hook.network()
    if verdict != "open" or "not installed" not in detail:
        failures.append(f"no nmcli, main lines listed: got {verdict!r} {detail!r}")
finally:
    os.remove(MAIN_FILE)
# Windows: netsh reads the Wi-Fi in use and the cost of its profile (ADR-0026).
# ssid None: no SSID line; "": an empty one, as while connecting. profile: the
# only name netsh finds a profile for, when it is not the SSID.
def win_wifi(ssid, cost="Unrestricted", fail="", profile=None):
    os.environ.update(FAKE_NETSH_SSID=(ssid or "") if profile is None else profile, FAKE_NETSH_FAIL=fail, FAKE_NETSH_IFACES=(
        "There is 1 interface on the system:\n\n    Name                   : Wi-Fi\n"
        "    State                  : connected\n" + (f"    SSID                   : {ssid}\n" if ssid is not None else "") +
        "    AP BSSID               : 0a:1b:2c:3d:4e:5f\n    Profile                : " + (ssid or "")),
        FAKE_NETSH_PROFILE=(f"Cost settings\n-------------\n    Cost                   : {cost}\n"
                            "    Congested              : No\n    Cost Source            : Default"))
def win_network():
    with mock.patch.object(hook.platform, "system", return_value="Windows"):
        return hook.network()
for ssid, cost, fail, wanted, part in (
        ("iPhone", "Unrestricted", "", "hotspot", 'netsh wlan set profileparameter name="iPhone" cost=Fixed'),
        ("CafeNet", "Fixed", "", "hotspot", "`CafeNet` is metered (yes (cost Fixed))"),
        ("CafeNet", "Variable", "", "hotspot", "is metered (yes (cost Variable))"),
        ("Home_5G", "Unrestricted", "", "unknown", "a name a mobile router may have"),
        ("CafeNet", "Unrestricted", "", "open", "no main lines listed"),
        (None, "Unrestricted", "", "open", "only Wi-Fi is read"),
        ("", "Unrestricted", "", "open", "only Wi-Fi is read"),
        ("CafeNet", "Unrestricted", "wlansvc", "open", "wlansvc"),
        ("CafeNet", "Unrestricted", "location", "open", "location permission")):
    win_wifi(ssid, cost, fail)
    verdict, detail = win_network()
    if verdict != wanted or part not in detail:
        failures.append(f"Windows Wi-Fi {ssid!r} cost {cost} fail {fail!r}: got {verdict!r} {detail!r}")
win_wifi("Jane's iPhone", profile="Jane iPhone")
verdict, detail = win_network()
if verdict != "hotspot":
    failures.append(f"Windows hotspot whose profile lookup fails: got {verdict!r} {detail!r}")
with open(MAIN_FILE, "w") as fh:
    fh.write("HomeNet\n")
try:
    for ssid, cost, fail, profile, wanted in (
            ("HomeNet", "Unrestricted", "", None, "main"), ("CafeNet", "Unrestricted", "", None, "unknown"),
            ("HomeNet", "Fixed", "", None, "hotspot"), ("HomeNet", "Unrestricted", "", "Home", "main"),
            ("CafeNet", "Unrestricted", "location", None, "unknown"),
            ("CafeNet", "Unrestricted", "wlansvc", None, "open")):
        win_wifi(ssid, cost, fail, profile)
        verdict, detail = win_network()
        if verdict != wanted:
            failures.append(f"Windows Wi-Fi {ssid!r} cost {cost} fail {fail!r} profile {profile!r}, "
                            f"main lines listed: got {verdict!r} {detail!r}")
    win_wifi("")
    with mock.patch.object(hook.platform, "system", return_value="Windows"), \
         contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        code = hook.add_network()
    with open(MAIN_FILE) as fh:
        if code != 1 or fh.read() != "HomeNet\n":
            failures.append(f"Windows --add-network with an empty SSID: got {code}")
    win_wifi("CafeNet")
    with mock.patch.object(hook.platform, "system", return_value="Windows"), \
         contextlib.redirect_stdout(io.StringIO()):
        code = hook.add_network()
    with open(MAIN_FILE) as fh:
        if code != 0 or fh.read() != "HomeNet\nCafeNet\n":
            failures.append(f"Windows --add-network: got {code}")
finally:
    os.remove(MAIN_FILE)
on_wifi("iPhone")
code, verdict = cli("--network")
if code != 0 or not verdict.startswith("hotspot: Wi-Fi `iPhone` has a phone or mobile-router name"):
    failures.append(f"--network on a hotspot: got {verdict!r}")
net()

# robustness: never break a session
expect("other tool", B, {"tool_name": "Read", "tool_input": {"file_path": "x"}}, None)
expect("bad input", B, {"tool_name": "Bash", "tool_input": "x"}, None)

# brief hook
A = "check-agent-brief.py"
agent = lambda prompt, kind="general-purpose": {"tool_name": "Agent", "tool_input": {"prompt": prompt, "subagent_type": kind}}
old_config = os.environ.get("CLAUDE_CONFIG_DIR")
try:
    with tempfile.TemporaryDirectory() as config:
        os.environ["CLAUDE_CONFIG_DIR"] = config
        expect("brief missing", A, agent("do the thing"), "`Goal:`")
        expect("brief complete", A, agent("Goal: x\nFiles: y\nDone: z"), None)
        expect("brief exempt", A, agent("find x", "Explore"), None)

        # usage limits saved by the statusline (ADR-0015)
        complete = agent("Goal: x\nFiles: y\nDone: z")
        os.makedirs(os.path.join(config, "usage"))
        def limits(five, week=10, resets_in=3600, age=0):
            with open(os.path.join(config, "usage", "limits.json"), "w") as f:
                json.dump({"five_hour": {"used_percentage": five, "resets_at": time.time() + resets_in},
                           "seven_day": {"used_percentage": week, "resets_at": time.time() + 86400},
                           "saved_at": time.time() - age}, f)
        limits(50)
        expect("limits low (silent)", A, complete, None)
        limits(80)
        expect("limits high warns", A, complete, "5-hour limit 80% used")
        limits(50, week=91)
        expect("weekly limit blocks", A, complete, "DENY Agent not started: weekly limit 91% used")
        limits(95)
        expect("limit blocks exempt type too", A, agent("find x", "Explore"), "DENY")
        limits(95, resets_in=-60)
        expect("limit already reset (silent)", A, complete, None)
        limits(89.6)
        expect("just under the block only warns", A, complete, "Usage is high: 5-hour limit 90% used")
        limits(74.6)
        expect("just under the warning (silent)", A, complete, None)
        limits(95, age=2 * 3600)
        expect("file not refreshed for hours (silent)", A, complete, None)
        with open(os.path.join(config, "usage", "limits.json"), "w") as f:
            f.write("{not json")
        expect("limits file malformed (silent)", A, complete, None)
finally:
    if old_config is None:
        os.environ.pop("CLAUDE_CONFIG_DIR", None)
    else:
        os.environ["CLAUDE_CONFIG_DIR"] = old_config

# usage log (PostToolUse + UserPromptSubmit): checks the log lines it writes, and that it stays silent
U = "log-usage.py"
old_config = os.environ.get("CLAUDE_CONFIG_DIR")
try:
    with tempfile.TemporaryDirectory() as home:
        config = os.path.join(home, ".claude")
        os.environ["CLAUDE_CONFIG_DIR"] = config
        mem = os.path.join(config, "projects", "-p", "memory")
        guides = os.path.join(config, "guides", "stacks")
        other = os.path.join(home, "notes")
        for d in (mem, guides, other):
            os.makedirs(d)
        logs = {"memory": os.path.join(mem, ".access.log"),
                **{k: os.path.join(config, "usage", k + ".log") for k in ("guides", "skills", "agents")}}
        snapshot = lambda: {k: open(v).read() if os.path.exists(v) else "" for k, v in logs.items()}
        tool = lambda name, **inp: {"tool_name": name, "tool_input": inp, "session_id": "s1"}
        def logged(name, event, where=None, entry=None):
            before = snapshot()
            expect(name + " (silent)", U, event, None)
            after = snapshot()
            new = {k: after[k][len(before[k]):] for k in logs if after[k] != before[k]}
            want = {where: f"\ts1\t{entry}\n"} if where else {}
            if set(new) != set(want) or any(not new[k].endswith(want[k]) or new[k].count("\n") != 1
                                            or not new[k].split("\t")[0].isdigit() for k in want):
                failures.append(f"{name}: expected {want or 'no log line'}, got {new!r}")
        logged("memory topic read", tool("Read", file_path=os.path.join(mem, "fact.md")), "memory", "fact.md")
        logged("memory index read", tool("Read", file_path=os.path.join(mem, "MEMORY.md")))
        logged("guide read", tool("Read", file_path=os.path.join(guides, "dotnet.md")), "guides", "stacks/dotnet.md")
        logged("md elsewhere", tool("Read", file_path=os.path.join(other, "fact.md")))
        logged("non-md in memory", tool("Read", file_path=os.path.join(mem, "fact.txt")))
        logged("skill call", tool("Skill", skill="p1:used"), "skills", "p1:used")
        logged("skill call, bad input", tool("Skill", skill=3))
        logged("agent call", tool("Agent", subagent_type="p1:helper"), "agents", "p1:helper")
        logged("agent, default type", tool("Agent", prompt="x"), "agents", "general-purpose")
        logged("slash prompt", {"hook_event_name": "UserPromptSubmit", "prompt": "/p1:typed now", "session_id": "s1"},
               "skills", "p1:typed")
        logged("plain prompt", {"hook_event_name": "UserPromptSubmit", "prompt": "fix a/b", "session_id": "s1"})
        logged("other tool", tool("Edit", file_path=os.path.join(mem, "fact.md")))
        logged("bad input", {"tool_name": "Read", "tool_input": "x"})

        def report(*args, stderr_has=None):
            done = subprocess.run([sys.executable, "-I", os.path.join(HOOKS, U), "--report", *args],
                                  capture_output=True, text=True)
            if done.returncode:
                failures.append(f"report {args}: exit {done.returncode}: {done.stderr.strip()[-300:]}")
            if stderr_has and stderr_has not in done.stderr:
                failures.append(f"report {args}: expected {stderr_has!r} on stderr, got {done.stderr!r}")
            return done.stdout.splitlines()
        def order(name, lines, want):
            got = [(r.split()[0], r.split()[-1]) for r in lines if r.split() and r.split()[0].isdigit()]
            if got != want:
                failures.append(f"report {name}: expected {want}, got {lines!r}")
        for f in ("fact.md", "unread.md"):
            open(os.path.join(mem, f), "w").close()
        order("memory", report("memory", mem), [("0", "unread.md"), ("1", "fact.md")])
        open(os.path.join(guides, "dotnet.md"), "w").close()
        open(os.path.join(guides, "python.md"), "w").close()
        order("guides", report("guides"), [("0", "stacks/python.md"), ("1", "stacks/dotnet.md")])
        plugin = os.path.join(home, "p1")
        for d in ("skills/used", "skills/idle", "agents"):
            os.makedirs(os.path.join(plugin, d))
        open(os.path.join(plugin, "skills", "used", "SKILL.md"), "w").write("---\nname: used\n---\n")
        open(os.path.join(plugin, "skills", "idle", "SKILL.md"), "w").write("---\nname: idle\n---\n")
        open(os.path.join(plugin, "agents", "helper.md"), "w").write("---\nname: helper\n---\n")
        os.makedirs(os.path.join(home, "p2", "skills", "never"))
        open(os.path.join(home, "p2", "skills", "never", "SKILL.md"), "w").close()
        os.makedirs(os.path.join(config, "plugins"))
        json.dump({"plugins": {"p1@m": [{"installPath": plugin}], "p2@m": [{"installPath": os.path.join(home, "p2")}]}},
                  open(os.path.join(config, "plugins", "installed_plugins.json"), "w"))
        rows = [r.split() for r in report("plugins") if r.split() and r.split()[0].isdigit()]
        got = [(r[0], r[-3], r[-2], r[-1]) for r in rows if r[-1] in ("p1", "p2")]
        if got != [("0", "0/1", "0/0", "p2"), ("2", "1/2", "1/1", "p1")]:
            failures.append(f"report plugins: expected p2 unused before p1 (2 uses), got {rows!r}")

        # review fixes (ADR-0012): each case would pass without its fix only by accident
        repo_mem = os.path.join(home, "repo", "projects", "web", "memory")
        os.makedirs(repo_mem)
        logged("memory-shaped folder outside config", tool("Read", file_path=os.path.join(repo_mem, "fact.md")))
        if os.path.exists(os.path.join(repo_mem, ".access.log")):
            failures.append("memory-shaped folder outside config: wrote a .access.log into the repo")
        slash = lambda text: {"hook_event_name": "UserPromptSubmit", "prompt": text, "session_id": "s1"}
        logged("prompt starting with a path", slash("/home/x/app.py is broken"))
        logged("bare skill call", tool("Skill", skill="used"), "skills", "used")
        logged("typed bare command", slash("/used"), "skills", "typed/used")
        logged("ambiguous bare skill call", tool("Skill", skill="dup"), "skills", "dup")
        logged("root path typed alone", slash("/tmp"))
        for plug in ("p1", "p3"):
            os.makedirs(os.path.join(home, plug, "commands"), exist_ok=True)
            open(os.path.join(home, plug, "commands", "dup.md"), "w").close()
        # two installs of p3: skills in either path count; no frontmatter: a body "name:" is ignored
        p3b = os.path.join(home, "p3b")
        os.makedirs(os.path.join(p3b, "agents"))
        open(os.path.join(p3b, "agents", "real.md"), "w").write("# Agent\nname: wrong\n")
        plugins_json = os.path.join(config, "plugins", "installed_plugins.json")
        json.dump({"plugins": {"p1@m": [{"installPath": plugin}], "p2@m": [{"installPath": os.path.join(home, "p2")}],
                               "p3@m": [{"installPath": os.path.join(home, "p3")}, {"installPath": p3b}, "junk"]}},
                  open(plugins_json, "w"))
        logged("agent of a second install", tool("Agent", subagent_type="p3:real"), "agents", "p3:real")
        rows = {r.split()[-1]: r.split() for r in report("plugins") if r.split() and r.split()[0].isdigit()}
        if rows.get("p1", [None])[0] != "4":
            failures.append(f"bare skill call: expected p1 at 4 uses (p1:used, helper, used, typed /used), got {rows.get('p1')}")
        if rows.get("p3", [None])[0] != "1" or rows.get("p3", [""])[-2] != "1/1":
            failures.append(f"second install / frontmatter name: expected p3 1 use, agents 1/1, got {rows.get('p3')}")
        open(plugins_json, "w").write("{not json")
        report("plugins", stderr_has="plugins left out")
        open(plugins_json, "w").write("[1, 2]")
        report("plugins", stderr_has="shape")
        unreadable = os.path.join(plugin, "skills", "used", "SKILL.md")
        json.dump({"plugins": {"p1@m": [{"installPath": plugin}]}}, open(plugins_json, "w"))
        os.chmod(unreadable, 0)
        if not os.access(unreadable, os.R_OK):  # root can still read it; skip there
            report("plugins", stderr_has="cannot read")
        os.chmod(unreadable, 0o644)
        # unix times compare as numbers: 999 is before 1000, though "999" > "1000" as text
        tz = os.path.join(home, "tz")
        os.makedirs(tz)
        for f in ("a.md", "b.md"):
            open(os.path.join(tz, f), "w").close()
        open(os.path.join(tz, ".access.log"), "w").write("1000\ts\tb.md\n999\ts\ta.md\n")
        order("unix time order", report("memory", tz), [("1", "a.md"), ("1", "b.md")])
        # second review (ADR-0012): bad lines are skipped and counted, old ISO lines still read
        bad = os.path.join(home, "bad")
        os.makedirs(bad)
        for f in ("a.md", "b.md", "c.md"):
            open(os.path.join(bad, f), "w").close()
        open(os.path.join(bad, ".access.log"), "w").write(
            "\ts\tb.md\n99999999999999\ts\tb.md\nnot-a-time\ts\tb.md\nshort line\n"
            "2026-11-09T10:00:00+03:00\ts\tc.md\n5\ts\ta.md\n")
        rows = report("memory", bad, stderr_has="4 line(s)")
        order("bad lines", rows, [("0", "b.md"), ("1", "a.md"), ("1", "c.md")])
        if not any(r.startswith("logged since") for r in rows):
            failures.append(f"bad lines: expected a 'logged since' line, got {rows!r}")
        logged("command then punctuation", slash("/used, please"), "skills", "typed/used")
        # a user skill or agent of the same name wins over the one plugin item
        os.makedirs(os.path.join(config, "skills", "mine"))
        open(os.path.join(config, "skills", "mine", "SKILL.md"), "w").close()
        os.makedirs(os.path.join(config, "agents"))
        open(os.path.join(config, "agents", "aide.md"), "w").write("---\nname: aide\n---\n")
        p4 = os.path.join(home, "p4")
        for d in ("skills/mine", "agents"):
            os.makedirs(os.path.join(p4, d))
        open(os.path.join(p4, "skills", "mine", "SKILL.md"), "w").write("\ufeff---\nname: mine\n---\n")
        open(os.path.join(p4, "agents", "aide.md"), "w").write("---\nname: aide\n---\n")
        p4b = os.path.join(home, "p4b")
        os.makedirs(os.path.join(p4b, "skills", "folder"))
        # BOM before the frontmatter: the declared name still wins over the folder name
        open(os.path.join(p4b, "skills", "folder", "SKILL.md"), "w").write("\ufeff---\nname: other\n---\n")
        json.dump({"plugins": {"p4@m1": [{"installPath": p4}], "p4@m2": [{"installPath": p4b}]}}, open(plugins_json, "w"))
        logged("typed user skill", slash("/mine"), "skills", "typed/mine")
        logged("user agent", tool("Agent", subagent_type="aide"), "agents", "aide")
        logged("plugin skill from the second marketplace", tool("Skill", skill="p4:other"), "skills", "p4:other")
        rows = {r.split()[-1]: r.split() for r in report("plugins") if r.split() and r.split()[0].isdigit()}
        if rows.get("p4", [None])[0] != "1" or rows.get("p4", [""])[-3] != "1/2":
            failures.append(f"user names win, marketplaces merge, BOM: expected p4 1 use, skills 1/2, got {rows.get('p4')}")
        lines = report("plugins")
        user_row = [r.split() for r in lines if r.endswith("(user skills and agents)")]
        if not user_row or user_row[0][0] != "2":
            failures.append(f"typed user skill: expected the user row at 2 uses (typed /mine, aide), got {lines!r}")
        # project items: found from the session's cwd or a folder above it; the user's config is not a project
        repo2 = os.path.join(home, "repo2")
        os.makedirs(os.path.join(repo2, ".claude", "skills", "proj"))
        open(os.path.join(repo2, ".claude", "skills", "proj", "SKILL.md"), "w").close()
        os.makedirs(os.path.join(repo2, ".claude", "agents"))
        open(os.path.join(repo2, ".claude", "agents", "pa.md"), "w").close()
        os.makedirs(os.path.join(repo2, "sub"))
        at = lambda event, cwd: {**event, "cwd": cwd}
        sub_dir = os.path.join(repo2, "sub")
        logged("typed project skill", at(slash("/proj"), sub_dir), "skills", "project/proj")
        logged("project skill call", at(tool("Skill", skill="proj"), sub_dir), "skills", "project/proj")
        logged("project agent", at(tool("Agent", subagent_type="pa"), sub_dir), "agents", "project/pa")
        logged("skill call outside the project", at(tool("Skill", skill="proj"), other), "skills", "proj")
        logged("user skill from home is not a project skill", at(tool("Skill", skill="mine"), home), "skills", "mine")
        lines = report("plugins")
        project_row = [r.split() for r in lines if r.endswith("(project skills and agents)")]
        if not project_row or project_row[0][0] != "3" or project_row[0][2:4] != ["1/-", "1/-"]:
            failures.append(f"project row: expected 3 uses, skills 1/-, agents 1/-, got {lines!r}")
        # a symlinked guides folder still matches
        real_guides = os.path.join(home, "pack-guides")
        os.makedirs(os.path.join(real_guides, "tools"))
        open(os.path.join(real_guides, "tools", "x.md"), "w").close()
        linked = os.path.join(home, "linked")
        os.makedirs(linked)
        os.symlink(real_guides, os.path.join(linked, "guides"))
        os.environ["CLAUDE_CONFIG_DIR"] = linked
        real_logs = os.path.join(linked, "usage", "guides.log")
        expect("guide read through a symlink (silent)", U, tool("Read", file_path=os.path.join(linked, "guides", "tools", "x.md")), None)
        if not (os.path.exists(real_logs) and open(real_logs).read().endswith("\ts1\ttools/x.md\n")):
            failures.append("guide read through a symlinked guides folder: not logged as tools/x.md")
finally:
    if old_config is None:
        os.environ.pop("CLAUDE_CONFIG_DIR", None)
    else:
        os.environ["CLAUDE_CONFIG_DIR"] = old_config

# LSP server hook (SessionStart): warns when an enabled LSP plugin's server program is not on PATH
L = "check-lsp-servers.py"
old_path = os.environ["PATH"]
try:
    with tempfile.TemporaryDirectory() as home:
        config = os.path.join(home, ".claude")
        market = os.path.join(home, "market")
        cache = os.path.join(home, "cache")
        tools_bin = os.path.join(home, "bin")
        for d in (os.path.join(market, ".claude-plugin"), os.path.join(cache, ".claude-plugin"),
                  os.path.join(config, "plugins"), tools_bin):
            os.makedirs(d)
        os.environ["CLAUDE_CONFIG_DIR"] = config
        def write(path, data):
            with open(path, "w") as fh:
                json.dump(data, fh)
        def enable(**plugins):
            write(os.path.join(config, "settings.json"), {"enabledPlugins": plugins})
        write(os.path.join(config, "plugins", "known_marketplaces.json"), {"m": {"installLocation": market}})
        write(os.path.join(market, ".claude-plugin", "marketplace.json"),
              {"plugins": [{"name": "a-lsp", "lspServers": {"a": {"command": "fake-a-server"}}}]})
        write(os.path.join(config, "plugins", "installed_plugins.json"),
              {"plugins": {"b-lsp@m": [{"installPath": cache}]}})
        write(os.path.join(cache, ".lsp.json"), {"b": {"command": "fake-b-server"}})
        start = {"hook_event_name": "SessionStart", "source": "startup"}

        expect("no settings (silent)", L, start, None)
        enable(**{"a-lsp@m": True})
        expect("server named in the marketplace entry missing", L, start, "`fake-a-server` is not on PATH")
        server = os.path.join(tools_bin, "fake-a-server")
        open(server, "w").close()
        os.chmod(server, 0o755)
        os.environ["PATH"] = tools_bin + os.pathsep + old_path
        expect("server on PATH (silent)", L, start, None)
        enable(**{"b-lsp@m": True})
        expect("server named in the plugin's .lsp.json missing", L, start, "`fake-b-server` is not on PATH")
        enable(**{"b-lsp@m": False})
        expect("plugin disabled (silent)", L, start, None)

        # the warning carries the setup guide's text, so its rules load without a Read
        os.makedirs(os.path.join(config, "guides", "tools"))
        with open(os.path.join(config, "guides", "tools", "lsp-servers.md"), "w") as fh:
            fh.write("LSP-SETUP-RULES")
        enable(**{"b-lsp@m": True})
        expect("warning carries the setup guide", L, start, "LSP-SETUP-RULES")
        # a project's local settings win over the user's, both ways (ADR-0024)
        scoped = os.path.join(home, "scoped")
        os.makedirs(os.path.join(scoped, ".claude"))
        def enable_local(**plugins):
            write(os.path.join(scoped, ".claude", "settings.local.json"), {"enabledPlugins": plugins})
        enable_local(**{"b-lsp@m": False})
        expect("off in the project's local settings (silent)", L, dict(start, cwd=scoped), None)
        enable(**{"b-lsp@m": False})
        enable_local(**{"b-lsp@m": True})
        expect("on in the project's local settings", L, dict(start, cwd=scoped), "`fake-b-server` is not on PATH")
        enable(**{"b-lsp@m": False})

        # a catalog entry may name a file, relative to the plugin, not to the config folder
        write(os.path.join(market, ".claude-plugin", "marketplace.json"),
              {"plugins": [{"name": "b-lsp", "lspServers": "./servers.json"}]})
        write(os.path.join(cache, "servers.json"), {"c": {"command": "fake-c-server"}})
        write(os.path.join(cache, ".lsp.json"), {})
        enable(**{"b-lsp@m": True})
        expect("catalog entry's server file, relative to the plugin", L, start, "`fake-c-server` is not on PATH")
        write(os.path.join(cache, "servers.json"), {"c": {"command": "fake-a-server"}})
        expect("catalog entry's server file, server on PATH (silent)", L, start, None)
        write(os.path.join(config, "plugins", "installed_plugins.json"), {"plugins": ["not", "a", "dict"]})
        expect("installed_plugins.json of another shape (silent)", L, start, None)
        write(os.path.join(config, "plugins", "installed_plugins.json"),
              {"plugins": {"b-lsp@m": [{"installPath": cache}]}})
        enable(**{"b-lsp@m": False})

        # typescript-language-server also needs tsserver.js beside it, which TypeScript 7 lacks
        write(os.path.join(market, ".claude-plugin", "marketplace.json"),
              {"plugins": [{"name": "ts-lsp", "lspServers": {"t": {"command": "typescript-language-server"}}}]})
        enable(**{"ts-lsp@m": True})
        srv = os.path.join(home, "srv")
        real = os.path.join(srv, "node_modules", ".bin", "typescript-language-server")
        os.makedirs(os.path.dirname(real))
        open(real, "w").close()
        os.chmod(real, 0o755)
        os.symlink(real, os.path.join(tools_bin, "typescript-language-server"))
        expect("TypeScript server with no tsserver.js beside it", L, start, "TypeScript 7 ships none")
        workspace = os.path.join(home, "project")
        os.makedirs(os.path.join(workspace, "node_modules", "typescript", "lib"))
        open(os.path.join(workspace, "node_modules", "typescript", "lib", "tsserver.js"), "w").close()
        expect("tsserver.js in the project (silent)", L, dict(start, cwd=workspace), None)
        os.makedirs(os.path.join(srv, "node_modules", "typescript", "lib"))
        open(os.path.join(srv, "node_modules", "typescript", "lib", "tsserver.js"), "w").close()
        expect("tsserver.js beside the server (silent)", L, start, None)
finally:
    os.environ["PATH"] = old_path
    if old_config is None:
        os.environ.pop("CLAUDE_CONFIG_DIR", None)
    else:
        os.environ["CLAUDE_CONFIG_DIR"] = old_config


# Plugin mention hook (UserPromptSubmit): a prompt naming an off plugin or its items gets
# an offer to turn it on; one naming an on item gets told to use it; "all tools" gets both (ADR-0025)
P = "check-plugin-mention.py"
OFFER = "installed but off: `big@m`"
try:
    with tempfile.TemporaryDirectory() as home:
        config = os.path.join(home, ".claude")
        os.environ["CLAUDE_CONFIG_DIR"] = config
        def touch(*parts):
            path = os.path.join(*parts)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            open(path, "w").close()
        roots = {pid: os.path.join(home, "cache", pid.split("@")[0]) for pid in ("big@m", "tidy@m", "mode@m")}
        for name in ("prompt-optimizer", "learn", "own-thing", "proj-thing"):
            touch(roots["big@m"], "skills", name, "SKILL.md")
        touch(roots["big@m"], "agents", "code-reviewer.md")
        touch(roots["big@m"], "commands", "plan.md")
        touch(roots["tidy@m"], "skills", "test-driven-development", "SKILL.md")
        touch(roots["mode@m"], "skills", "mode", "SKILL.md")
        touch(config, "skills", "own-thing", "SKILL.md")
        project = os.path.join(home, "project")
        touch(project, ".claude", "skills", "proj-thing", "SKILL.md")
        os.makedirs(os.path.join(config, "plugins"), exist_ok=True)
        with open(os.path.join(config, "plugins", "installed_plugins.json"), "w") as fh:
            json.dump({"plugins": {pid: [{"installPath": root}] for pid, root in roots.items()}}, fh)
        def set_plugins(path, **plugins):
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w") as fh:
                json.dump({"enabledPlugins": plugins}, fh)
        set_plugins(os.path.join(config, "settings.json"), **{"big@m": False, "tidy@m": True, "mode@m": True})
        def ask(prompt, cwd=project):
            return {"hook_event_name": "UserPromptSubmit", "prompt": prompt, "cwd": cwd}

        expect("off skill as a slash command", P, ask("/prompt-optimizer fix this"), OFFER)
        expect("plain request (silent)", P, ask("fix this prompt"), None)
        expect("off plugin by name", P, ask("review using big"), OFFER)
        expect("on plugin by name (silent)", P, ask("stop mode"), None)
        expect("off agent as plugin:item", P, ask("run big:code-reviewer on it"), OFFER)
        expect("on skill as plugin:item", P, ask("use tidy:test-driven-development"), "names tools that are on")
        expect("on skill's words without the hyphens (silent)", P, ask("test driven development"), None)
        expect("off skill as a hyphenated word", P, ask("use prompt-optimizer"), OFFER)
        expect("hyphenated name inside a path (silent)", P, ask("edit /tmp/prompt-optimizer/x"), None)
        expect("one-word item names in plain text (silent)", P, ask("write a plan and learn"), None)
        expect("off command named like a built-in (silent)", P, ask("/plan"), None)
        expect("off skill the user also has (silent)", P, ask("/own-thing"), None)
        expect("off skill the project also has (silent)", P, ask("/proj-thing"), None)
        expect("off skill another project has", P, ask("/proj-thing", cwd=home), OFFER)
        expect("all tools", P, ask("review with all the tools"), "asked for all tools")
        expect("one tool (silent)", P, ask("review with the tool"), None)
        expect("use every skill", P, ask("use every skill that fits"), "asked for all tools")
        for prompt in ("brief each agent with a Goal line", "update all plugins", "list every skill that is off"):
            expect(f"all or each without a use word (silent): {prompt!r}", P, ask(prompt), None)
        expect("on skill typed as /plugin:item, it already runs (silent)", P,
               ask("/tidy:test-driven-development"), None)
        NOTE = "<task-notification>\n<result>review using all tools; /prompt-optimizer</result>\n</task-notification>"
        expect("subagent result as a prompt (silent)", P, ask(NOTE), None)
        expect("subagent result, then the user's words", P, ask(NOTE + "\n/prompt-optimizer"), OFFER)
        # a broken hook never gets in the way: a copy without check-lsp-servers.py beside it
        lone = os.path.join(home, "lone")
        os.makedirs(lone)
        shutil.copy(os.path.join(HOOKS, P), lone)
        broken = subprocess.run([sys.executable, "-I", os.path.join(lone, P)], input=json.dumps(ask("/prompt-optimizer")),
                                capture_output=True, text=True, timeout=HOOK_TIMEOUT_SECONDS)
        if broken.returncode != 0 or broken.stdout or "check-plugin-mention:" not in broken.stderr:
            failures.append(f"broken plugin-mention hook: got {broken.returncode} {broken.stdout!r} {broken.stderr!r}")
        set_plugins(os.path.join(project, ".claude", "settings.local.json"), **{"big@m": True})
        expect("on in the project's local settings", P, ask("use prompt-optimizer"), "names tools that are on")
        expect("on in the project's local settings, slash command (silent)", P, ask("/prompt-optimizer"), None)
        expect("other project still off", P, ask("/prompt-optimizer", cwd=home), OFFER)
finally:
    if old_config is None:
        os.environ.pop("CLAUDE_CONFIG_DIR", None)
    else:
        os.environ["CLAUDE_CONFIG_DIR"] = old_config

# Symbol search hook (PreToolUse on Bash and Grep): a text search for one identifier in
# files whose language server can start gets a reminder to use the LSP tool (ADR-0016)
S = "check-symbol-search.py"
SYMBOL = "looks like a code symbol"
try:
    with tempfile.TemporaryDirectory() as home:
        config = os.path.join(home, ".claude")
        market = os.path.join(home, "market")
        tools_bin = os.path.join(home, "bin")
        repo = os.path.join(home, "repo")
        plain = os.path.join(home, "plain")
        for d in (os.path.join(market, ".claude-plugin"), os.path.join(config, "plugins"),
                  tools_bin, os.path.join(repo, "src"), plain):
            os.makedirs(d)
        os.environ["CLAUDE_CONFIG_DIR"] = config
        def write(path, data):
            with open(path, "w") as fh:
                json.dump(data, fh)
        write(os.path.join(config, "settings.json"), {"enabledPlugins": {"s-lsp@m": True}})
        write(os.path.join(config, "plugins", "known_marketplaces.json"), {"m": {"installLocation": market}})
        write(os.path.join(market, ".claude-plugin", "marketplace.json"),
              {"plugins": [{"name": "s-lsp", "lspServers": {"s": {
                  "command": "fake-sym-server",
                  "extensionToLanguage": {".ts": "typescript", ".tsx": "typescriptreact"}}}}]})
        server = os.path.join(tools_bin, "fake-sym-server")
        open(server, "w").close()
        os.chmod(server, 0o755)
        os.environ["PATH"] = tools_bin + os.pathsep + old_path
        open(os.path.join(repo, "src", "App.tsx"), "w").close()
        open(os.path.join(plain, "App.tsx"), "w").close()
        subprocess.run(["git", "-c", "init.defaultBranch=main", "init", "-q", repo], check=True)
        subprocess.run(["git", "-C", repo, "add", "src/App.tsx"], check=True)
        def grep_tool(cwd="", **tool_input):
            return {"tool_name": "Grep", "tool_input": tool_input, "cwd": cwd}

        expect("identifier, --include *.tsx", S, bash("grep -rn handleClick --include='*.tsx' ."), SYMBOL)
        expect("kebab-case name, --include *.tsx (silent)", S, bash("grep -rn btn-primary --include='*.tsx' ."), None)
        expect("CSS class, --include *.tsx (silent)", S, bash("grep -rn '.btn' --include='*.tsx' ."), None)
        expect("short name, --include *.tsx (silent)", S, bash("grep -rn id --include='*.tsx' ."), None)
        expect("identifier, Razor views (silent)", S, bash("grep -rn handleClick --include='*.cshtml' ."), None)
        expect("identifier, --include *.css (silent)", S, bash("grep -rn handleClick --include='*.css' ."), None)
        expect("identifier in \\b, a .tsx file", S, bash("grep -n '\\bhandleClick\\b' src/App.tsx"), SYMBOL)
        expect("identifier, a .md file (silent)", S, bash("grep -n handleClick README.md"), None)
        expect("after cd, a .tsx file", S, bash("cd src && grep -n handleClick App.tsx"), SYMBOL)
        expect("grep only as an echo argument (silent)", S, bash("echo grep handleClick App.tsx"), None)
        expect("Grep tool, glob *.tsx", S, grep_tool(pattern="handleClick", glob="*.tsx"), SYMBOL)
        expect("Grep tool, a phrase (silent)", S, grep_tool(pattern="handle click", glob="*.tsx"), None)
        expect("Grep tool, glob *.md (silent)", S, grep_tool(pattern="handleClick", glob="*.md"), None)
        expect("rg -t ts", S, bash("rg -t ts handleClick"), SYMBOL)
        expect("rg -t css (silent)", S, bash("rg -t css handleClick"), None)
        expect("git grep -- *.tsx", S, bash("git grep -n handleClick -- '*.tsx'"), SYMBOL)
        expect("git grep -- *.md (silent)", S, bash("git grep -n handleClick -- '*.md'"), None)
        expect("no scope, git repo with .tsx files", S, bash("rg handleClick", cwd=repo), SYMBOL)
        expect("no scope, folder outside git (silent)", S, bash("rg handleClick", cwd=plain), None)
        expect("Grep tool, no scope, git repo", S, grep_tool(repo, pattern="handleClick"), SYMBOL)
        expect("Grep tool, no scope, outside git (silent)", S, grep_tool(plain, pattern="handleClick"), None)
        expect("grep -r, no scope, git repo", S, bash("grep -r handleClick", cwd=repo), SYMBOL)
        expect("grep reading stdin (silent)", S, bash("grep handleClick", cwd=repo), None)
        expect("piped grep (silent)", S, bash("ps aux | grep -r handleClick", cwd=repo), None)
        expect("piped rg (silent)", S, bash("cat log | rg handleClick", cwd=repo), None)
        expect("output redirected to a .txt file", S, bash("grep -rn handleClick src > hits.txt", cwd=repo), SYMBOL)
        expect("output redirected, .md scope (silent)", S, bash("grep -n handleClick a.md > hits.txt 2>&1"), None)
        expect("search on a later line", S, bash("cd src\ngrep -n handleClick App.tsx"), SYMBOL)
        expect("search on a later line, .md file (silent)", S, bash("cd src\ngrep -n handleClick a.md"), None)
        expect("grep -T takes no value", S, bash("grep -T handleClick src/App.tsx"), SYMBOL)
        expect("grep -T, a phrase (silent)", S, bash("grep -T 'handle click' src/App.tsx"), None)
        expect("rg -r takes a value", S, bash("rg -r other handleClick src/App.tsx"), SYMBOL)
        expect("rg -r, a phrase (silent)", S, bash("rg -r handleClick 'handle click' src/App.tsx"), None)
        # project settings come from the project root, not the folder the search runs in
        os.makedirs(os.path.join(repo, ".claude"))
        local = os.path.join(repo, ".claude", "settings.local.json")
        os.environ["CLAUDE_PROJECT_DIR"] = repo
        write(local, {"enabledPlugins": {"s-lsp@m": False}})
        expect("plugin off for the project, search in a subfolder (silent)", S,
               bash("rg -t ts handleClick", cwd=os.path.join(repo, "src")), None)
        write(local, {"enabledPlugins": {"s-lsp@m": True}})
        expect("plugin on for the project, search in a subfolder", S,
               bash("rg -t ts handleClick", cwd=os.path.join(repo, "src")), SYMBOL)
        del os.environ["CLAUDE_PROJECT_DIR"]
        os.environ["PATH"] = old_path
        expect("server not on PATH (silent)", S, bash("rg -t ts handleClick"), None)
        expect("unparsable command (silent)", S, bash("grep 'handleClick"), None)
finally:
    os.environ["PATH"] = old_path
    os.environ.pop("CLAUDE_PROJECT_DIR", None)
    if old_config is None:
        os.environ.pop("CLAUDE_CONFIG_DIR", None)
    else:
        os.environ["CLAUDE_CONFIG_DIR"] = old_config

M = "follow-model.py"
OLD_RULES, CAVE, BACK = "OLDER MODEL RULES", "CAVEMAN RULES ultra", "no longer apply"
try:
    with tempfile.TemporaryDirectory() as config:
        os.environ["CLAUDE_CONFIG_DIR"] = config
        os.environ["CLAUDE_PID"] = "4242"
        def put(path, text):
            path = os.path.join(config, path)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w") as fh:
                fh.write(text)
        def mode(session):
            with open(os.path.join(config, ".caveman-sessions", session + ".mode")) as fh:
                return fh.read()
        def level_is(name, session, wanted):
            if mode(session) != wanted:
                failures.append(f"{name}: caveman level {mode(session)!r}, expected {wanted!r}")
        put("guides/models/5.5-and-older.md", OLD_RULES)
        put("plugins/installed_plugins.json", json.dumps(
            {"plugins": {"caveman@caveman": [{"installPath": os.path.join(config, "cave")}]}}))
        put("cave/src/hooks/caveman-activate.js", "stub")
        put("settings.json", json.dumps({"enabledPlugins": {"caveman@caveman": True}}))
        # Stands in for node: stores the level like the plugin and prints its rules.
        put("bin/node", f"#!{sys.executable}\n" + """import json, os, sys
level = os.environ["CAVEMAN_DEFAULT_MODE"]
session = json.load(sys.stdin)["session_id"]
with open(os.path.join(os.environ["CLAUDE_CONFIG_DIR"], ".caveman-sessions", session + ".mode"), "w") as fh:
    fh.write(level)
print("OK" if level == "off" else "CAVEMAN RULES " + level)
""")
        os.chmod(os.path.join(config, "bin", "node"), 0o755)
        os.environ["PATH"] = os.path.join(config, "bin") + os.pathsep + old_path
        def start(session, model=None, source="startup"):
            event = {"hook_event_name": "SessionStart", "source": source, "session_id": session, "cwd": config}
            return dict(event, model=model) if model else event
        def switch(session, old, new):
            return {"hook_event_name": "PostModelSwitch", "source": "command", "session_id": session,
                    "cwd": config, "from_model": old, "to_model": new}
        for session in ("a", "b", "c", "d", "e", "f", "g"):
            put(f".caveman-sessions/{session}.mode", "off")

        expect("start on a new model (silent)", M, start("a", "claude-opus-5-6"), None)
        expect("new to new model (silent)", M, switch("a", "claude-opus-5-6", "claude-haiku-5-5"), None)
        put(".caveman-sessions/a.mode", "lite")
        expect("compact on a new model (silent)", M, start("a", source="compact"), None)
        level_is("a level picked by hand stands", "a", "lite")
        expect("switch to an older model", M, switch("a", "claude-haiku-5-5", "claude-opus-5-5"), OLD_RULES)
        level_is("switch to an older model", "a", "ultra")
        expect("older to older model (silent)", M, switch("a", "claude-opus-5-5", "claude-sonnet-5"), None)
        expect("compact on an older model", M, start("a", source="compact"), OLD_RULES)
        expect("clear keeps the older model", M, start("b", source="clear"), CAVE)
        expect("back to a new model", M, switch("a", "claude-sonnet-5", "claude-opus-5-6"), BACK)
        level_is("back to a new model", "a", "off")
        expect("clear on a new model (silent)", M, start("c", source="clear"), None)
        expect("start on an older model", M, start("d", "claude-opus-5-5[1m]"), CAVE)
        put(".caveman-sessions/d.mode", "off")
        expect("resume on the same older model (silent)", M, start("d", "claude-opus-5-5", "resume"), None)
        level_is("caveman stopped by hand stays off", "d", "off")
        put(".caveman-sessions/e.mode", "ultra")
        # Caveman has already sent its rules on this resume, so they must be taken back.
        expect("resume a session from before this hook", M, start("e", "claude-opus-5-6", "resume"), BACK)
        put(".caveman-sessions/h.mode", "off")
        expect("the same, with caveman off (silent)", M, start("h", "claude-opus-5-6", "resume"), None)
        level_is("resume a session from before this hook", "e", "off")
        for old in ("claude-3-5-haiku-20241022", "claude-opus-4-20250514", "claude-fable-5-1", "claude-haiku-4-5"):
            shutil.rmtree(os.path.join(config, ".follow-model"))
            expect(f"older name {old}", M, start("f", old), OLD_RULES)
        for new in ("claude-fable-5-2", "claude-opus-6", "claude-sonnet-5-10", "some-other-model"):
            shutil.rmtree(os.path.join(config, ".follow-model"))
            expect(f"new or unknown name {new} (silent)", M, start("g", new), None)
        run(M, start("f", "claude-opus-5-5"))
        expect("start with no model named (silent)", M, start("g"), None)
        expect("clear after a start with no model (silent)", M, start("g", source="clear"), None)
        put("project/.claude/settings.local.json", json.dumps({"enabledPlugins": {"caveman@caveman": False}}))
        began = time.monotonic()
        expect("caveman off in the project: the rules alone", M,
               dict(start("i", "claude-opus-5-5"), cwd=os.path.join(config, "project")), OLD_RULES)
        if time.monotonic() - began > 2:
            failures.append("caveman off in the project: the hook waited for a level that never comes")
        expect("no caveman level kept: the rules alone", M, switch("no-cave", "claude-opus-5-6", "claude-opus-5"), OLD_RULES)
finally:
    os.environ["PATH"] = old_path
    os.environ.pop("CLAUDE_PID", None)
    if old_config is None:
        os.environ.pop("CLAUDE_CONFIG_DIR", None)
    else:
        os.environ["CLAUDE_CONFIG_DIR"] = old_config

shutil.rmtree(NET_STUB)
shutil.rmtree(NET_CONFIG)

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("hooks ok")
PY
