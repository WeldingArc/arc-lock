#!/usr/bin/env python3
"""Arc Lock's scenario tests: the real engine, monitor extension and app model on a simulated iPhone (Tests/Harness).

    python3 tools/run_scenarios.py [name-filter] [--tz Asia/Seoul] [--keep-sim]

1. Copies the code under test into build/harness/src, with `Date()` reading the test clock (`VClock.now()`) and a few
   `private`s opened for the tests. The real files are never changed.
2. Compiles it with Tests/Harness/*.swift for the iOS Simulator (the fakes there shadow DeviceActivityCenter,
   ManagedSettingsStore, AuthorizationCenter, notifications and UIApplication).
3. Runs it inside a simulator (`simctl spawn`): $HARNESS_SIM (a UDID) if set, else a booted one, else it boots an
   iPhone; one it booted is shut down afterwards.
"""
import os
import pathlib
import re
import shutil
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parent.parent
out = root / "build" / "harness"
src = out / "src"

UNDER_TEST = [
    "Core/ArcCore.swift",
    "Shared/ArcShared.swift", "Shared/Diag.swift", "Shared/Engine.swift", "Shared/Themes.swift", "Shared/WidgetSummary.swift", "Shared/UsageTracker.swift",
    "Extensions/Monitor/ActivityMonitor.swift",
    "App/AppModel.swift", "App/AppModel+Status.swift", "App/AppModel+Blocks.swift", "App/AppModel+BlockNow.swift",
    "App/AppModel+LockIn.swift", "App/AppModel+Settings.swift", "App/AppModel+Messages.swift",
    "App/ScreenTimeWork.swift", "App/PlaceWatcher.swift",
]
# (file, pattern, replacement, expected count) — the only edits besides the clock
OPEN_UP = [
    ("App/ScreenTimeWork.swift", r"private static let (shieldQueue|monitorQueue)", r"static let \1", 2),
    ("App/AppModel.swift", r"private func tick\(\)", "func tick()", 1),
]


def tripwires():
    """AppModel.commit and .monitors are internal since the 1.2.0 cleanup (its extension files need them), but only
    AppModel's own files may call them: save/apply hold the Strict lock and Lock in checks that a direct commit skips."""
    bad = []
    for p in sorted((root / "App").rglob("*.swift")):
        if re.fullmatch(r"AppModel(\+\w+)?\.swift", p.name):
            continue
        for i, line in enumerate(p.read_text().splitlines(), 1):
            if re.search(r"\bmodel\??\.(commit|monitors)\b", line):
                bad.append(f"  {p.relative_to(root)}:{i}: {line.strip()}")
    if bad:
        sys.exit("run_scenarios: AppModel.commit/monitors used outside App/AppModel*.swift (that skips the lock checks"
                 " in save/apply):\n" + "\n".join(bad))


def prepare():
    if src.exists():
        shutil.rmtree(src)
    src.mkdir(parents=True)
    files = []
    for rel in UNDER_TEST:
        text = (root / rel).read_text()
        text = re.sub(r"(?<![A-Za-z0-9_.])Date\(\)", "VClock.now()", text)
        text = text.replace(".timeIntervalSinceNow", ".timeIntervalSince(VClock.now())")
        for f, pat, rep, n in OPEN_UP:
            if f == rel:
                text, k = re.subn(pat, rep, text)
                if k != n:
                    sys.exit(f"run_scenarios: {rel}: expected {n} match(es) of {pat!r}, found {k}")
        dest = src / rel.replace("/", "__")
        dest.write_text(text)
        files.append(str(dest))
    # two text helpers the app model uses, from the formatting file (App/Theme.swift before 1.2.0's cleanup)
    formats = (root / "App/Formatting.swift").read_text()
    m = re.search(r"^func durationText\(.*?^func minutesText\(.*?$", formats, flags=re.S | re.M)
    if not m:
        sys.exit("run_scenarios: durationText/minutesText not found in App/Formatting.swift")
    helpers = src / "App__Theme_helpers.swift"
    helpers.write_text("import Foundation\n\n" + m.group(0) + "\n")
    files.append(str(helpers))
    files += sorted(str(p) for p in (root / "Tests" / "Fakes").glob("*.swift"))
    files += sorted(str(p) for p in (root / "Tests" / "Harness").glob("*.swift"))
    files.append(str(root / "Tests" / "Upgrade" / "Common.swift"))      # shared with the upgrade fixtures' writer
    return files


def build(files):
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True).strip()
    exe = out / "arc-harness"
    cmd = ["xcrun", "--sdk", "iphonesimulator", "swiftc", "-target", "arm64-apple-ios18.0-simulator", "-sdk", sdk,
           "-parse-as-library", "-module-name", "ArcHarness", "-swift-version", "5", "-D", "QA", "-D", "HARNESS",
           "-O", "-suppress-warnings", "-o", str(exe)] + files
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stdout + r.stderr)
        sys.exit("run_scenarios: build failed")
    return exe


def simulator():
    # $HARNESS_SIM: a simulator of its own (another session's booted one may be running its UI tests, and two harness
    # runs in one simulator would share, and wipe, the same saved data)
    own = os.environ.get("HARNESS_SIM")
    if own:
        state = subprocess.check_output(["xcrun", "simctl", "list", "devices"], text=True)
        if re.search(re.escape(own) + r"\) \(Booted\)", state):
            return own, False
        subprocess.check_call(["xcrun", "simctl", "boot", own])
        return own, True
    listing = subprocess.check_output(["xcrun", "simctl", "list", "devices", "booted"], text=True)
    m = re.search(r"\(([0-9A-F-]{36})\) \(Booted\)", listing)
    if m:
        return m.group(1), False
    listing = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available"], text=True)
    m = re.search(r"iPhone 18 Pro \(([0-9A-F-]{36})\)", listing) or re.search(r"iPhone[^(]*\(([0-9A-F-]{36})\)", listing)
    if not m:
        sys.exit("run_scenarios: no iPhone simulator available")
    subprocess.check_call(["xcrun", "simctl", "boot", m.group(1)])
    return m.group(1), True


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    tz = "Asia/Seoul"
    if "--tz" in sys.argv:
        tz = sys.argv[sys.argv.index("--tz") + 1]
        args = [a for a in args if a != tz]
    tripwires()
    exe = build(prepare())
    udid, booted_here = simulator()
    fixtures = str(out / "fixtures")
    code = 0
    try:
        # everything in Seoul (no daylight saving), then the daylight-saving scenarios in Los Angeles
        for zone in [tz, "America/Los_Angeles"]:
            env = dict(os.environ, SIMCTL_CHILD_TZ=zone, SIMCTL_CHILD_HARNESS_FIXTURES=fixtures,
                       SIMCTL_CHILD_HARNESS_UPGRADE=str(root / "Tests" / "Fixtures" / "upgrade"))
            if "HARNESS_VERBOSE" in os.environ:
                env["SIMCTL_CHILD_HARNESS_VERBOSE"] = "1"
            if "HARNESS_UPGRADE_DUMP" in os.environ:          # see Tests/Harness/Upgrades.swift
                env["SIMCTL_CHILD_HARNESS_UPGRADE_DUMP"] = os.environ["HARNESS_UPGRADE_DUMP"]
            r = subprocess.run(["xcrun", "simctl", "spawn", udid, str(exe)] + args, env=env)
            code = max(code, r.returncode)
            if zone == "America/Los_Angeles" or tz == "America/Los_Angeles":
                break
    finally:
        if booted_here and "--keep-sim" not in sys.argv:
            subprocess.run(["xcrun", "simctl", "shutdown", udid])
    sys.exit(code)


if __name__ == "__main__":
    main()
