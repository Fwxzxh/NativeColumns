# /// script
# requires-python = ">=3.10"
# dependencies = ["mcp==1.30.0"]
# ///
"""Real SDK client. Opt in to a single adjacent-column round trip with --navigate."""
import argparse
import asyncio
import json
import time

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client


async def check(session, navigate):
    info = await session.initialize()
    print(info.serverInfo.name, info.serverInfo.version, info.protocolVersion)
    tools = (await session.list_tools()).tools
    assert {t.name for t in tools} == {"appearance_show", "appearance_set", "shortcuts_show", "shortcut_set", "shortcut_reset", "context", "overview", "find", "focus", "navigate", "visit_space", "wait_settled", "ensure_visible",
                                              "session_begin", "session_end", "session_cancel"}

    async def call(name, **args):
        start = time.perf_counter()
        response = await session.call_tool(name, args)
        print(f"{name} {(time.perf_counter()-start)*1000:.0f} ms")
        data = json.loads(response.content[0].text)
        if response.isError:
            raise RuntimeError(data.get("error"))
        key = {"overview": "spaces", "find": "windows"}.get(name)
        assert response.structuredContent == ({key: data} if key else data)
        return data

    spaces = await call("overview")
    current, = (s for s in spaces if s["current"])
    number = current["spaceNumber"]
    active, = (w for w in current["windows"] if w["focused"])
    original = active["id"]
    compact = await call("context")
    assert compact["currentSpace"] == number and compact["total"] == len(current["windows"])
    assert compact["windows"][0]["id"] == original
    assert all(w["spaceNumber"] == number for w in compact["windows"])
    scoped = await call("context", id=original, space=number)
    assert scoped["total"] == 1 and scoped["windows"][0]["focused"]
    def size(value):
        return len(json.dumps(value, separators=(",", ":"), ensure_ascii=False).encode())
    print(f"JSON bytes: overview={size(spaces)}, overview(current)={size([current])}, context={size(compact)}")
    hits = await call("find", query=active["bundle"] or active["app"], space=number)
    assert any(w["id"] == original for w in hits)
    print(f"{len(spaces)} desktops, focused window found on desktop {number}")
    if not navigate:
        return

    def verify(state, expected):
        assert state["spaceNumber"] == number and state.get("focused") == expected

    columns = current["columns"]
    index = next(i for i, c in enumerate(columns) if original in c["ids"])
    assert len(columns) > 1, "Select a desktop with at least two columns"
    target = columns[index-1 if index else 1]["selected"]
    verify(await call("wait_settled"), original)
    verify(await call("visit_space", space=number), original)
    try:
        verify(await call("navigate", direction="left" if index else "right"), target)
    finally:
        # If the user took over, leave their new destination alone.
        now = await call("wait_settled")
        if now["spaceNumber"] == number and now.get("focused") == target:
            verify(await call("focus", id=original, space=number), original)
    verify(await call("wait_settled"), original)
    after, = await call("overview", space=number)
    assert after["current"] and after["columns"] == columns
    ready = await call("ensure_visible", id=original, space=number)
    assert ready["status"] == "ready" and ready["id"] == original and ready["spaceNumber"] == number
    assert ready["visibility"] in ("full", "partial") and ready["visiblePoint"]
    verify(await call("wait_settled"), original)
    cancelled = await call("session_begin")
    assert (await call("session_cancel", session=cancelled["session"]))["status"] == "cancelled"
    token = (await call("session_begin"))["session"]
    try:
        verify(await call("navigate", direction="left" if index else "right", session=token), target)
    finally:
        outcome = await call("session_end", session=token)
    assert outcome["status"] == "restored", outcome
    verify(outcome, original)
    verify(await call("wait_settled"), original)
    print("All eleven tools passed, focus and columns restored")


async def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("binary")
    parser.add_argument("--navigate", action="store_true")
    args = parser.parse_args()
    params = StdioServerParameters(command=args.binary, args=["mcp"])
    async with stdio_client(params) as streams, ClientSession(*streams) as session:
        await asyncio.wait_for(check(session, args.navigate), timeout=45)


if __name__ == "__main__":
    asyncio.run(main())
