"""Read-only checks for a build that implements --debug. Requires a running manager."""
import json
import subprocess
import sys


def check(*args, code=0):
    result = subprocess.run([sys.argv[1], "--debug", *args], capture_output=True,
                            text=True, timeout=8)
    data = json.loads(result.stdout)
    assert result.returncode == code and data["ok"] == (code == 0), (args, data)
    assert data["schema"] == 1
    return data


if __name__ == "__main__":
    assert check("help")["commands"]
    status = check("status")
    assert status["managerPID"] and "lastManagerMove" in status
    for window in check("windows")["windows"]:
        assert set(window) == {"id", "pid", "x", "y", "width", "height"}
    assert check("watch", "1")["changes"]
    assert "navigation" in check("performance")
    live = check("performance", "1")["live"]
    assert live["pid"] == status["managerPID"] and live["cpuPercent"] >= 0
    assert live["peakResidentBytes"] > 0
    cases = check("test", "layout")["cases"]
    assert len(cases) == 4 and all(c["order"] == [1, 2, 3] for c in cases)
    assert check("test", "move", "999999", code=2)["error"] == "invalidDestination"
    assert check("watch", "0", code=2)["error"] == "invalidArguments"
    assert check("status")["managerPID"] == status["managerPID"]
    print("NativeColumns diagnostics OK")
