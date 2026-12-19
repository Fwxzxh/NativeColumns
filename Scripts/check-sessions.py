"""Verify restoration and external focus changes using two independent sessions."""
import json
import subprocess
import sys


def call(*args, error=None):
    result = subprocess.run([sys.argv[1], *map(str, args)], text=True, capture_output=True, timeout=20)
    data = json.loads(result.stdout)
    if error:
        assert result.returncode != 0 and data["error"] == error, data
    else:
        assert result.returncode == 0, data
    return data


def begin():
    return call("session", "begin")["session"]


def end(token):
    return call("session", "end", token)


before = call("layout", "show")
original = before["focused"]
space = before["spaceNumber"]
group = next((c for c in before["columns"] if c["tabbed"] and len(c["ids"]) > 1), None)
outer = begin()
try:
    if group:
        selected = group["selected"]
        target = next(i for i in group["ids"] if i != selected)
        if original != selected:
            call("session", "run", outer, "focus", "--space", space, "--id", selected)
    else:
        target = next(c["selected"] for c in before["columns"] if original not in c["ids"])
    observer = begin()
    actor = begin()
    try:
        call("session", "run", actor, "focus", "--space", space, "--id", target)
        call("session", "run", observer, "focus", "--space", space, "--id", original,
             error="session_interrupted")
        outcome = end(observer)
        assert outcome == {"status": "skipped", "reason": "session_interrupted"}, outcome
        assert call("wait", "--settled")["focused"] == target
        call("session", "end", observer, error="session_expired")
    finally:
        restored = end(actor)
    assert restored["status"] == "restored", restored
finally:
    final = end(outer)
assert final["status"] in ("unchanged", "restored"), final
assert call("layout", "show") == before
print("External focus respected, original layout restored, tab tested:", bool(group))

# Optional round trip through Mission Control. Its own synthetic key must not cancel restoration.
if len(sys.argv) == 3:
    destination = int(sys.argv[2])
    assert destination != space
    token = begin()
    try:
        visit = call("session", "run", token, "focus", "--space", destination)
        assert visit["spaceNumber"] == destination
    finally:
        outcome = end(token)
    assert outcome["status"] == "restored", outcome
    assert outcome["spaceNumber"] == space and outcome["focused"] == original
    assert call("layout", "show") == before
    print("Mission Control round trip passed", space, destination, space)
