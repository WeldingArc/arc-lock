#!/usr/bin/env python3
"""Sends one command to the remote control running in the simulator (Tests/Remote/RemoteControl.swift) and prints its
result: the screen's accessibility tree for "dump", "ok" or what went wrong otherwise.

    python3 tools/qa_remote.py <dir> '{"do": "tap", "label": "Blocks"}'

Start the remote first (it reads commands from <dir>):
    TEST_RUNNER_REMOTE_DIR=<dir> xcodebuild test-without-building -xctestrun <…xctestrun> \\
        -destination 'platform=iOS Simulator,id=<udid>' -only-testing:ArcLockQARemote/RemoteControl/testRemote
Commands: launch (args), activate, terminate, tap (label, index, type), tapId (id), tapXY (x, y in points), hold,
type (text), typeInto (label, text, clear), wheel (index, value), swipe (dir), wait (seconds), exists (label), dump,
shot (name → <dir>/<name>.png), springboard, alert (button), home, quit.
"""
import json
import pathlib
import sys
import time


def main():
    d = pathlib.Path(sys.argv[1])
    cmd = json.loads(sys.argv[2])
    n = len(list(d.glob("cmd-*.json")))
    (d / f"cmd-{n}.tmp").write_text(json.dumps(cmd))
    (d / f"cmd-{n}.tmp").rename(d / f"cmd-{n}.json")
    res = d / f"res-{n}.txt"
    end = time.time() + float(cmd.get("timeout", 60)) + 30
    while time.time() < end:
        if res.exists():
            time.sleep(0.1)
            print(res.read_text())
            return
        time.sleep(0.2)
    sys.exit(f"no answer to command {n}")


if __name__ == "__main__":
    main()
