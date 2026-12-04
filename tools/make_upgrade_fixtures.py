#!/usr/bin/env python3
"""Writes the upgrade fixtures: what each released version of Arc Lock leaves on an iPhone, made by that version's own
code, for the scenarios that check the new version keeps all of it (Tests/Harness/Upgrades.swift).

    python3 tools/make_upgrade_fixtures.py [1.0.3 1.1.0 …] [--world mixed] [--keep-sim]

For each release (its commit, from project.yml's version history; there are no git tags):
1. Exports that commit's Core, Shared, monitor extension, app model and place watcher into build/upgrade/<version>.
2. Builds them, with `Date()` reading the test clock like tools/run_scenarios.py does, together with TODAY's fake iOS
   (Tests/Fakes, so both versions run on the same simulated iPhone) and the writer (Tests/Upgrade/Writer.swift), for the
   iOS Simulator.
3. Runs it there (`simctl spawn`): it sets up blocks through that version's app model, lets the simulated person use
   their apps, saves the App Group, iOS's monitors and shields at the moment of the update, then carries on with the old
   version and records what it enforces and shows. Output: Tests/Fixtures/upgrade/<version>/<world>.json (made-up apps,
   websites and places only, so they're committed).

Runs on the simulator named by $HARNESS_SIM (a UDID), else a booted one, else boots an iPhone; shuts down one it booted.
"""
import os
import pathlib
import re
import shutil
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(root / "tools"))
from run_scenarios import simulator  # noqa: E402  (same device choice)

# version, commit, flags. 1.0.3 (8) went live 2026-10-21; 1.1.0 (15) 2026-10-30; 1.1.1 (18) 2026-11-24; 1.1.2 (19) was
# approved and waits for Josh's release. 1.2.0 (21) was uploaded, never released.
RELEASES = [
    ("1.0.3", "607a1dd", ["V103"]),
    ("1.1.0", "bb8b502", ["V110", "PLACES", "RESETS"]),
    ("1.1.1", "d4bf91b", ["V111", "PLACES", "RESETS", "LOCKIN14", "FRESH"]),
    ("1.1.2", "0d9e9ca", ["V112", "PLACES", "RESETS", "LOCKIN14", "FRESH"]),
]
OLD_FILES = [
    "Core/ArcCore.swift", "Shared/ArcShared.swift", "Shared/Diag.swift", "Shared/Engine.swift", "Shared/Themes.swift",
    "Extensions/Monitor/ActivityMonitor.swift", "App/AppModel.swift", "App/PlaceWatcher.swift",
    # the app model's other files since 1.2.0 (releases before it don't have them: skipped)
    "App/AppModel+Status.swift", "App/AppModel+Blocks.swift", "App/AppModel+BlockNow.swift", "App/AppModel+LockIn.swift",
    "App/AppModel+Settings.swift", "App/AppModel+Messages.swift",
]


def export(version, commit):
    tree = root / "build" / "upgrade" / version
    if tree.exists():
        shutil.rmtree(tree)
    (tree / "src").mkdir(parents=True)
    # the two text helpers live in App/Formatting.swift since 1.2.0's cleanup, in App/Theme.swift before it
    helper_files = ["App/Formatting.swift", "App/Theme.swift"]
    paths = [p for p in OLD_FILES + helper_files
             if subprocess.run(["git", "-C", str(root), "cat-file", "-e", f"{commit}:{p}"], capture_output=True).returncode == 0]
    files = []
    helpers_found = False
    for rel in paths:
        text = subprocess.check_output(["git", "-C", str(root), "show", f"{commit}:{rel}"], text=True)
        if rel in helper_files:
            m = re.search(r"^func durationText\(.*?^func minutesText\(.*?$", text, flags=re.S | re.M)
            if helpers_found or not m:
                continue
            helpers_found = True
            text = "import Foundation\n\n" + m.group(0) + "\n"
            dest = tree / "src" / "App__Theme_helpers.swift"
        else:
            text = re.sub(r"(?<![A-Za-z0-9_.])Date\(\)", "VClock.now()", text)
            text = text.replace(".timeIntervalSinceNow", ".timeIntervalSince(VClock.now())")
            dest = tree / "src" / rel.replace("/", "__")
        dest.write_text(text)
        files.append(str(dest))
    if not helpers_found:
        sys.exit(f"{version}: durationText/minutesText not found")
    return tree, files


def build(version, tree, files, flags):
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True).strip()
    exe = tree / "writer"
    ours = sorted(str(p) for p in (root / "Tests" / "Fakes").glob("*.swift"))
    ours += [str(root / "Tests" / "Harness" / "HarnessOnly.swift"), str(root / "Tests" / "Upgrade" / "Common.swift"),
             str(root / "Tests" / "Upgrade" / "Writer.swift")]
    cmd = ["xcrun", "--sdk", "iphonesimulator", "swiftc", "-target", "arm64-apple-ios18.0-simulator", "-sdk", sdk,
           "-parse-as-library", "-module-name", "ArcHarness", "-swift-version", "5", "-D", "HARNESS", "-O",
           "-suppress-warnings", "-o", str(exe)]
    for f in flags:
        cmd += ["-D", f]
    r = subprocess.run(cmd + files + ours, capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stdout + r.stderr)
        sys.exit(f"make_upgrade_fixtures: {version} didn't build")
    return exe


def main():
    wanted = [a for a in sys.argv[1:] if re.fullmatch(r"\d+\.\d+\.\d+", a)]
    world = sys.argv[sys.argv.index("--world") + 1] if "--world" in sys.argv else None
    releases = [r for r in RELEASES if not wanted or r[0] in wanted]
    built = []
    for version, commit, flags in releases:
        tree, files = export(version, commit)
        built.append((version, build(version, tree, files, flags)))
        print(f"built {version} ({commit})")
    udid, booted_here = simulator()
    code = 0
    try:
        for version, exe in built:
            out = root / "Tests" / "Fixtures" / "upgrade" / version
            out.mkdir(parents=True, exist_ok=True)
            env = dict(os.environ, SIMCTL_CHILD_TZ="Asia/Seoul", SIMCTL_CHILD_UPGRADE_OUT=str(out),
                       SIMCTL_CHILD_UPGRADE_VERSION=version)
            r = subprocess.run(["xcrun", "simctl", "spawn", udid, str(exe)] + ([world] if world else []), env=env)
            code = max(code, r.returncode)
    finally:
        if booted_here and "--keep-sim" not in sys.argv:
            subprocess.run(["xcrun", "simctl", "shutdown", udid])
    sys.exit(code)


if __name__ == "__main__":
    main()
