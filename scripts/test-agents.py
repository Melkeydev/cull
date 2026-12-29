#!/usr/bin/env python3
"""Exercise the bundled CLI and both skill locations using only fictional apps."""
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
from tempfile import TemporaryDirectory


def run(program, *args, code=0, override=None):
    env = os.environ.copy()
    env.pop("CULL_BIN", None)
    if override:
        env["CULL_BIN"] = str(override)
    result = subprocess.run([program, *args], env=env, cwd=work, timeout=12,
                            text=True, capture_output=True)
    assert result.returncode == code, (args, result.returncode, result.stderr)
    return result.stdout


def query(program, *args, code=0, **kwargs):
    raw = run(program, *args, code=code, **kwargs)
    assert raw.count("\n") == 1
    doc = json.loads(raw)
    assert doc["schemaVersion"] == 1 and doc["ok"] == (code == 0)
    assert doc["demo"] == ("--demo" in args)
    if "--paths" not in args:
        assert '"path":' not in raw and "/Users/" not in raw and str(work) not in raw
    if code:
        assert "result" not in doc
        return doc["error"]["code"]
    assert "error" not in doc
    return doc["result"]


def test_binary(binary):
    assert query(binary, "--version", "--json")["version"]
    assert query(binary, "--help", "--json")["usage"]
    # Invalid requests must exit promptly without opening a window or writing a snapshot.
    for args in [
        ["--bad-command"], ["--snapshot"], ["--check-signers"], ["--plan", "Drydock"],
        ["--list", "--limit", "-1"], ["--list", "--unused-days", "1", "--unused-days", "2"],
        ["--plan", "--path", "/Applications/Studio Reel.app", "--open-review", "--demo"],
    ]:
        assert query(binary, *args, "--json", code=2) == "usage"
    assert not list(work.iterdir())
    # A real, disposable .app must still be absent from demo data.
    target = work / "Personal.app"
    contents = target / "Contents"
    contents.mkdir(parents=True)
    info = contents / "Info.plist"
    original = plistlib.dumps({"CFBundleIdentifier": "test.example.personal"})
    info.write_bytes(original)
    assert query(binary, "--inspect", str(target), "--json", "--demo", code=1) == "invalidApp"
    assert info.read_bytes() == original


def test_skill(helper):
    studio = "/Applications/Studio Reel.app"
    result = query(helper, "--demo", "--list", "--unused-days", "180",
                   "--min-bytes", "1000000000", "--limit", "5")
    assert result["matchedCount"] == 1 and result["apps"][0]["name"] == "Studio Reel"
    assert result["apps"][0]["usage"]["daysAgo"] == 215
    assert "checkedCount" not in result and "security" not in result["apps"][0]["copies"][0]
    combined = query(helper, "--list", "--unused-days", "180", "--min-bytes", "1000000000",
                     "--with-security", "--demo")
    assert combined["checkedCount"] == 1 and combined["historyAvailable"] and not combined["incomplete"]
    assert combined["apps"][0]["copies"][0]["security"]["comparison"] == "changed"
    pair = query(helper, "--list", "--search", "Drydock", "--with-security", "--limit", "1", "--demo")
    assert pair["checkedCount"] == 2 and pair["matchedCount"] == 1
    assert query(helper, "--inspect", studio, "--with-security", "--demo", code=2) == "usage"
    selected = query(helper, "--security", result["apps"][0]["name"], "--demo")
    assert selected["checkedCount"] == selected["matchedCount"] == 1
    assert selected["apps"][0]["security"]["comparison"] == "changed"
    check = query(helper, "--inspect", studio, "--demo")
    assert check["security"]["comparison"] == "changed"
    assert check["security"]["previousSigner"]["team"] == "DEMO456789"
    assert check["security"]["signer"]["team"] == "DEMO123456"
    plan = query(helper, "--plan", "--path", studio, "--demo")
    assert plan["totalBytes"] == check["totalBytes"] == 8_094_000_000
    assert sum(item["sizeBytes"] for item in plan["files"]) + plan["app"]["sizeBytes"] == plan["totalBytes"]
    warnings = query(helper, "--security", "--needs-review", "--demo")
    assert not warnings["incomplete"] and warnings["checkedCount"] == 6
    assert [row["app"]["name"] for row in warnings["apps"]] == ["Studio Reel", "Draft Table"]
    assert warnings["apps"][1]["app"]["eligibility"] == "kept"
    matches = query(helper, "--list", "--search", "Drydock", "--paths", "--demo")
    copies = matches["apps"][0]["copies"]
    assert [app["version"] for app in copies] == ["8.6", "4.2"]
    old = query(helper, "--plan", "--path", copies[1]["path"], "--demo")
    assert old["totalBytes"] == 1_370_000_000 and old["hasOtherCopies"] and not old["files"]
    assert query(helper, "--plan", "Drydock", "--demo", code=2) == "usage"
    for args in [["--bench"], ["--snapshot"], ["--selftest"], ["--security", "--json"], ["--check-signers"],
                 ["--plan", "--path", studio, "--open-review", "--demo"]]:
        assert not run(helper, *args, code=2)
    tricky = 'A "name" $(touch untrusted) * ; echo hello'
    assert not query(helper, "--list", "--search", tricky, "--demo")["apps"]
    assert not (work / "untrusted").exists()


if __name__ == "__main__":
    app = Path(sys.argv[1] if len(sys.argv) > 1 else "build/Cull.app").resolve()
    contents = app / "Contents"
    executable = contents / "MacOS" / plistlib.loads((contents / "Info.plist").read_bytes())["CFBundleExecutable"]
    skill = contents / "Resources" / "cull"
    assert (skill / "SKILL.md").is_file() and (skill / "agents/openai.yaml").is_file()
    with TemporaryDirectory(prefix="Cull Skill ") as temp:
        work = Path(temp)
        test_binary(executable)
        for client in (".agents", ".claude"):
            link = work / client / "skills" / "cull"
            link.parent.mkdir(parents=True)
            link.symlink_to(skill)
            helper = link / "scripts/cull"
            test_skill(helper)
        legacy = work / "old Cull"
        legacy.write_text('#!/bin/bash\nif [[ $* == "--inspect --help --json" ]]; then exit 2; fi\n'
                          'echo "unexpected query"\n')
        legacy.chmod(0o700)
        assert not run(helper, "--list", "--demo", code=1, override=legacy)
        assert not run(helper, "--list", "--demo", code=1, override="relative")
    print("Passed CLI, Codex and Claude Code skill checks with fictional data.")
