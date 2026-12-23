"""Exercise both stdio modes without changing focus. Requires a running manager."""
import json
import select
import statistics
import subprocess
import sys
import time

binary = sys.argv[1]
for restricted in (False, True):
    command = [binary, "mcp"] + (["--read-only"] if restricted else [])
    with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as process:
        seq = 0

        def rpc(method, params, notify=False):
            global seq
            seq += 1
            request = dict(jsonrpc="2.0", method=method, params=params)
            if not notify:
                request["id"] = seq
            process.stdin.write(json.dumps(request) + "\n")
            process.stdin.flush()
            if notify:
                return
            assert select.select([process.stdout], [], [], 10)[0], method
            response = json.loads(process.stdout.readline())
            assert response["id"] == seq and response["jsonrpc"] == "2.0"
            return response

        def call(name, **arguments):
            result = rpc("tools/call", dict(name=name, arguments=arguments))["result"]
            assert not result["isError"], result
            return json.loads(result["content"][0]["text"])

        try:
            version = "2025-11-25"
            hello = rpc("initialize", dict(protocolVersion=version, capabilities={},
                                           clientInfo=dict(name="check", version="1")))
            assert hello["result"]["protocolVersion"] == version
            rpc("notifications/initialized", {}, notify=True)
            names = {tool["name"] for tool in rpc("tools/list", {})["result"]["tools"]}
            expected = {"context", "overview", "find", "wait_settled", "appearance_show", "shortcuts_show"}
            if not restricted:
                expected.update(["appearance_set", "shortcut_set", "shortcut_reset", "focus", "visit_space", "navigate", "ensure_visible", "session_begin", "session_end", "session_cancel"])
            assert names == expected
            assert "slideMS" in call("appearance_show")
            assert len(call("shortcuts_show")["shortcuts"]) == 36
            if restricted:
                assert rpc("tools/call", dict(name="appearance_set", arguments={"speed":"1"}))["error"]["code"] == -32602
            invalid = dict(name="focus", arguments={"id": 1 if restricted else False})
            assert rpc("tools/call", invalid)["error"]["code"] == -32602
            if restricted:
                times = []
                for _ in range(10):
                    start = time.perf_counter()
                    spaces = call("overview")
                    times.append(1000 * (time.perf_counter() - start))
                    assert sum(space["current"] for space in spaces) == 1
                    assert all("title" not in w for s in spaces for w in s["windows"])
                print(f"overview n=10 median={statistics.median(times):.0f} ms max={max(times):.0f} ms")
                assert call("find", query="org.example.NativeColumnsMissingWindow") == []
                empty = call("context", apps=["org.example.NativeColumnsMissingWindow"])
                assert not empty["windows"] and not empty["truncated"] and empty["total"] == 0
                terms = list(dict.fromkeys(w["app"] for s in spaces for w in s["windows"] if w["app"]))[:2]
                if terms:
                    filtered = call("context", apps=terms, limit=1)
                    assert filtered["total"] >= len(terms) and len(filtered["windows"]) == 1
                    assert filtered["truncated"] == (filtered["total"] > 1)
                    assert not {"title", "frame", "visiblePoint", "bundle"} & filtered["windows"][0].keys()
                call("wait_settled", timeout=4)
        finally:
            process.stdin.close()
            try:
                process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                process.kill()
                raise
        assert process.returncode == 0
print("MCP checks passed")
