# /// script
# requires-python = ">=3.10"
# dependencies = ["mcp==1.30.0", "tiktoken==0.12.0"]
# ///
"""Read-only window discovery benchmark. No screenshots, activation or title reads."""
import argparse
import asyncio
import json
import statistics
import time
from pathlib import Path

import tiktoken
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client


def compact(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), sort_keys=True)


def ids(rows):
    return {row["id"] for row in rows}


async def measure(args, client, native, locked):
    encoding = tiktoken.get_encoding("o200k_base") if args.tokens else None

    async def call(tool, **params):
        response = await client.call_tool(tool, params)
        if response.isError:
            raise RuntimeError(f"{tool} failed")
        return json.loads(response.content[0].text)

    async def macos():
        native.stdin.write((compact(args.apps) + "\n").encode())
        await native.stdin.drain()
        rows = json.loads(await native.stdout.readline())
        if rows is None:
            raise RuntimeError("macOS window query failed")
        return [rows], ids(rows)

    async def context():
        result = await call("context", apps=args.apps, limit=50)
        if result["truncated"]:
            raise RuntimeError("More than 50 matches. Narrow the query.")
        return [result], ids(result["windows"])

    async def find():
        replies = [await call("find", query=app) for app in args.apps]
        return replies, ids(row for reply in replies for row in reply)

    strategies = {"ax" if args.ax else "windowServer": macos, "find": find, "context": context}
    results = {}
    # One warm-up, then rotate the starting strategy to reduce cache/order bias.
    for turn in range(args.runs + 1):
        order = list(strategies)
        start = turn % len(order)
        for name in order[start:] + order[:start]:
            t0 = time.perf_counter()
            replies, found = await asyncio.wait_for(strategies[name](), timeout=60)
            elapsed = (time.perf_counter() - t0) * 1000
            if turn == 0:
                results[name] = {"ids": found, "samples": []}
                continue
            if results[name]["ids"] != found:
                raise RuntimeError(f"{name}: window IDs changed during measurement. Repeat on a stable desktop.")
            texts = [compact(reply) for reply in replies]
            sample = {"ms": elapsed, "calls": len(replies), "bytes": sum(len(t.encode()) for t in texts)}
            if encoding:
                sample["tokens"] = sum(len(encoding.encode_ordinary(t)) for t in texts)
            results[name]["samples"].append(sample)

    reference = results["context"]["ids"]
    if not reference or reference != results["find"]["ids"]:
        raise RuntimeError("No matches or inconsistent MCP results. Check the app names and desktop state.")
    output = {}
    for name, data in results.items():
        samples = data["samples"]
        metrics = {k: round(statistics.median(s[k] for s in samples), 1) for k in samples[0]}
        output[name] = {**metrics, "windows": len(data["ids"]), "onlyHere": len(data["ids"] - reference),
                        "missingVsContext": len(reference - data["ids"])}
    return {"runs": args.runs, "locked": locked, "screenshots": 0, "tokenizer": encoding.name if encoding else None,
            "median": output}


async def run(args):
    helper = Path(__file__).with_name("benchmark-macos.swift")
    native = await asyncio.create_subprocess_exec("swift", str(helper), *(["--ax"] if args.ax else []),
                                                 stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE)
    try:
        state = await asyncio.wait_for(native.stdout.readline(), timeout=45)
        if state not in (b"locked\n", b"unlocked\n"):
            raise RuntimeError("macOS adapter unavailable")
        locked = state == b"locked\n"
        if args.ax and locked:
            raise RuntimeError("Unlock macOS to benchmark accessibility.")
        params = StdioServerParameters(command=args.binary, args=["mcp", "--read-only"])
        async with stdio_client(params) as streams, ClientSession(*streams) as client:
            info = await client.initialize()
            report = await measure(args, client, native, locked)
            report["version"] = info.serverInfo.version
            print(json.dumps(report, indent=2))
    finally:
        native.stdin.close()
        try:
            await asyncio.wait_for(native.wait(), timeout=3)
        except asyncio.TimeoutError:
            native.kill()
            await native.wait()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apps", nargs="+", help="App names or bundle substrings")
    parser.add_argument("--binary", default=str(Path.home() / "Applications/NativeColumns.app/Contents/MacOS/NativeColumns"))
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--tokens", action="store_true", help="Count o200k_base tokens locally")
    parser.add_argument("--ax", action="store_true", help="Use Accessibility instead of WindowServer")
    args = parser.parse_args()
    if not 1 <= args.runs <= 50 or len(args.apps) > 16 or any(not app.strip() for app in args.apps):
        parser.error("Choose 1–50 runs and 1–16 nonempty search terms")
    asyncio.run(run(args))
