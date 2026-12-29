#!/usr/bin/env python3
"""Check the local skill catalogs of installed clients. No user prompt or model call."""
import json
from pathlib import Path
import shutil
import signal
import subprocess
import sys
from tempfile import TemporaryDirectory


def codex(executable, project, env):
    # Wait for initialization before listing skills. Closing stdin early can drop the reply.
    process = subprocess.Popen([executable, "app-server", "--stdio"], cwd=project, env=env, text=True,
                               stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)

    def send(method, number=None, **params):
        message = {"method": method, "params": params}
        if number:
            message["id"] = number
        process.stdin.write(json.dumps(message) + "\n")
        process.stdin.flush()
        if number:
            for line in process.stdout:
                response = json.loads(line)
                if response.get("id") == number:
                    return response["result"]
            raise RuntimeError("Codex closed the catalog without replying.")

    def timed_out(*_):
        raise TimeoutError("Codex catalog timed out.")

    previous = signal.signal(signal.SIGALRM, timed_out)
    signal.alarm(15)
    try:
        send("initialize", 1, clientInfo={"name": "cull_check", "title": "Cull check", "version": "1.0"},
             capabilities={"experimentalApi": True})
        send("initialized")
        result = send("skills/list", 2, cwds=[str(project)], forceReload=True)["data"]
        assert len(result) == 1
        return [skill for skill in result[0]["skills"] if skill["enabled"]]
    finally:
        signal.alarm(0)
        signal.signal(signal.SIGALRM, previous)
        process.stdin.close()
        try:
            process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def claude(executable, project, env):
    request = {"type": "control_request", "request_id": "catalog", "request": {"subtype": "initialize"}}
    command = [executable, "--no-session-persistence", "-p", "--input-format", "stream-json",
               "--output-format", "stream-json", "--verbose", "--permission-mode", "dontAsk",
               "--tools", "Skill", "--strict-mcp-config", "--mcp-config", '{"mcpServers":{}}',
               "--settings", '{"disableAllHooks":true}']
    result = subprocess.run(command, input=json.dumps(request) + "\n", cwd=project, env=env,
                            text=True, capture_output=True, timeout=20, check=True)
    for line in result.stdout.splitlines():
        reply = json.loads(line)
        if reply.get("type") == "control_response" and reply["response"].get("request_id") == "catalog":
            return reply["response"]["response"]["commands"]
    raise RuntimeError("Claude Code did not return a catalog.")


def check(client, executable, config, skill):
    with TemporaryDirectory(prefix="Cull discovery ") as folder:
        root = Path(folder).resolve()
        home, project = root / "home", root / "project"
        for directory in [home, home / ".codex", home / ".claude", project, root / "tmp", root / "cache"]:
            directory.mkdir()
        # Pass no inherited credentials, agent settings, project hooks or user data.
        env = dict(HOME=str(home), CODEX_HOME=str(home / ".codex"), CLAUDE_CONFIG_DIR=str(home / ".claude"),
                   TMPDIR=str(root / "tmp"), XDG_CACHE_HOME=str(root / "cache"),
                   PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                   CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC="1", DISABLE_AUTOUPDATER="1", DISABLE_TELEMETRY="1")

        def matches():
            return [item for item in client(executable, project, env) if item["name"] == "cull"]

        assert not matches()
        link = home / config / "skills" / "cull"
        link.parent.mkdir(parents=True, exist_ok=True)
        link.symlink_to(skill)
        installed = matches()
        assert len(installed) == 1 and installed[0]["description"].strip()
        link.unlink()
        assert not matches()
        print(f"{client.__name__} discovered Cull only while installed.")


if __name__ == "__main__":
    app = Path(sys.argv[1] if len(sys.argv) > 1 else "build/Cull.app").resolve()
    skill = app / "Contents" / "Resources" / "cull"
    if not (skill / "SKILL.md").is_file():
        sys.exit("Build Cull first or pass the path to a built app.")
    tested = False
    for client, config in [(codex, ".agents"), (claude, ".claude")]:
        executable = shutil.which(client.__name__)
        if executable:
            check(client, executable, config, skill)
            tested = True
        else:
            print(f"Skipped {client.__name__}. Its CLI is unavailable.")
    if not tested:
        sys.exit("Install Codex or Claude Code to check local discovery.")
