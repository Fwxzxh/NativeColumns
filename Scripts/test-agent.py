"""Run against the built CLI with a disposable macOS preferences directory."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args, error=None):
    result = subprocess.run([binary, *args], env=environment, capture_output=True, text=True, timeout=10)
    value = json.loads(result.stdout)
    assert result.returncode == (2 if error else 0), (args, value)
    if error:
        assert value["error"] == error, value
    return value


binary = sys.argv[1] if len(sys.argv) > 1 else ".build/debug/native-columns"
with tempfile.TemporaryDirectory() as folder:
    environment = dict(os.environ, CFFIXED_USER_HOME=folder)
    config = Path(folder) / "Library/Application Support/NativeColumns/configuration.json"
    config.parent.mkdir(parents=True)
    config.write_text(json.dumps({"modes": {"test": "floating"}, "gaps": {
        "top": 17, "bottom": 2, "inner": 4, "left": 3, "right": 5}}))
    assert run("--config", "show")["gaps"]["top"] == 17
    app = ("--bundle", "org.example.AgentTest")
    rule, = run("rules", "add", *app, "--mode", "tiling", "--width", "65")
    assert rule["width"] == 65
    first = config.read_bytes()
    run("rules", "add", *app, "--mode", "floating", error="duplicate_rule")
    update = ("rules", "update", "--id", rule["id"])
    run(*update, "--width", "100", error="invalid_arguments")
    run(*update, "--mode", "floating", "--width", "50", error="invalid_arguments")
    run(*update, "--width", "20", "--width", "60", error="invalid_arguments")
    run("rules", "remove", "--id", "bad", error="invalid_arguments")
    assert config.read_bytes() == first
    _, title = run("rules", "add", *app, "--mode", "floating", "--title", "Panel")
    run(*update, "--title", "PANEL", error="duplicate_rule")
    changed, other = run(*update, "--mode", "floating")
    assert changed["id"] == rule["id"] and "width" not in changed and other == title
    assert run("rules", "remove", "--id", title["id"]) == [changed]
    assert run("rules", "list") == [changed]
    assert not run("rules", "remove", "--id", changed["id"])
    assert json.loads(config.read_text())["modes"] == {"test": "floating"}
    run("windows", "watch", "--timeout", "0", error="invalid_arguments")
    for command in [("layout", "show"), ("windows", "list")]:
        run(*command, "--space", "0", error="invalid_arguments")
        run(*command, "--space", "1", "--space", "2", error="invalid_arguments")
        run(*command, "--space", "999999", error="space_not_found")
    print("Agent CLI checks passed")
