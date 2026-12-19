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
    for args in [
        ("layout", "pair", "--id", "1", "--with", "1", "--width", "60"),
        ("layout", "group", "--id", "1", "--with", "2", "--style", "unknown"),
        ("layout", "width", "--id", "1", "--width", "99"),
        ("windows", "move", "--id", "1"),
        ("windows", "focus", "--id", "1", "--space", "3"),
        ("layout", "balance", "--id", "1"),
    ]:
        run(*args, error="invalid_arguments")
    run("telemetry", "sample", "--seconds", "0", error="invalid_arguments")
    run("telemetry", "sample", "--seconds", "31", error="invalid_arguments")
    run("motion", "parallel", "--extra", error="invalid_arguments")
    run("motion", "invalid", error="invalid_arguments")
    for args in [("session",), ("session","end","bad"), ("session","begin","extra"),
                 ("session","run","00000000-0000-0000-0000-000000000000","quit","now"),
                 ("context", "--limit", "51"), ("context", "--limit", "0"),
                 ("context", "Mail", "--id", "4"), ("context", "--id", "0"), ("context", "--titles"),
                 ("ensure-visible",), ("ensure-visible", "--space", "1"),
                 ("ensure-visible", "--id", "0"), ("ensure-visible", "Mail"),
                 ("ensure-visible", "--id", "1", "--column", "2"), ("focus",), ("focus", "--id", "0"), ("focus", "--tab", "1"),
                 ("focus", "Mail", "--id", "5"), ("focus", "--column", "1", "--row", "1", "--tab", "1"),
                 ("focus", "--column", "-1"), ("find",), ("find", " "), ("overview", "--titles"),
                 ("navigate", "unknown"), ("navigate", "left", "again"), ("wait",),
                 ("wait", "--settled", "--timeout", "0"), ("wait", "--settled", "--timeout", "31")]:
        run(*args, error="invalid_arguments")
    run("telemetry", "reset", "--extra", error="invalid_arguments")
    for args in [("auto",), ("auto","clear","extra"), ("auto","invalid"), ("show",), ("watch", "--bundle", "test", "--seconds", "0"),
                 ("watch", "--bundle", "test", "--seconds", "301"), ("show", "--titles"),
                 ("watch", "--app", "A", "--bundle", "test"), ("show", "--bundle", "")]:
        run("zorder", *args, error="invalid_arguments")
    empty = run("zorder", "show", "--bundle", "org.example.NativeColumnsNoWindows")
    assert empty["order"]["windows"] == [] and empty["focus"] == "inactive"
    print("Agent CLI checks passed")
