#!/usr/bin/env python3
"""Builds a released version of Arc Lock as "Arc Lock QA" for the iOS Simulator, with today's fake Screen Time
(Tests/Fakes): to check updating by hand. Install it, set blocks up through its own screens, then install the new QA
build over it (same bundle ID and App Group, so its data stays, as with an App Store update) and look at the new screens.

    python3 tools/make_old_qa_app.py 1.1.2 [--udid <simulator UDID>] [--keep-tree]

Prints the built .app's path (built for testing, with the remote control of tools/qa_remote.py). With "new" instead of
a version it builds this checkout's QA app the same way. Works in build/upgrade/<version>/qa-tree (that commit, plus qa/, Tests/Fakes and the
QA App Group) and build/upgrade/<version>/dd (DerivedData; delete it afterwards, about 0.5 GB).
"""
import pathlib
import plistlib
import re
import shutil
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(root / "tools"))
from make_upgrade_fixtures import RELEASES  # noqa: E402


def sub(pattern, repl, text, count, version):
    new, n = re.subn(pattern, repl, text, flags=re.M)
    if n != count:
        sys.exit(f"make_old_qa_app {version}: expected {count} match(es) for {pattern!r}, found {n}")
    return new


def add_remote(spec, version):
    """The remote-control UI test (Tests/Remote) as a test target of the app's scheme."""
    if "    scheme: {}" in spec:
        spec = sub(r"^    scheme: \{\}$", "    scheme:\n      testTargets:\n        - ArcLockQARemote", spec, 1, version)
    else:
        spec = sub(r"^(    scheme:\n      testTargets:\n)", r"\1        - ArcLockQARemote\n", spec, 1, version)
    return spec + """
  ArcLockQARemote:
    type: bundle.ui-testing
    platform: iOS
    sources:
      - path: Tests/Remote
    dependencies:
      - target: ArcLock
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: io.github.weldingarc.arclock.qa.remote
        GENERATE_INFOPLIST_FILE: YES
        TEST_TARGET_NAME: ArcLock
        TARGETED_DEVICE_FAMILY: "1,2"
"""


def main():
    version = next((a for a in sys.argv[1:] if re.fullmatch(r"\d+\.\d+\.\d+", a) or a == "new"), None)
    commit = next((c for v, c, _ in RELEASES if v == version), None)
    if not commit and version != "new":
        sys.exit("usage: make_old_qa_app.py <released version>|new [--udid <simulator>]")
    work = root / "build" / "upgrade" / version
    if version == "new":
        # this checkout, as tools/make_qa_project.py makes it, plus the remote control
        subprocess.run([sys.executable, str(root / "tools" / "make_qa_project.py")], check=True)
        spec_file = root / "project-qa.yml"
        spec_file.write_text(add_remote(spec_file.read_text(), version))
        subprocess.run(["xcodegen", "generate", "--spec", "project-qa.yml", "--quiet"], cwd=root, check=True)
        build(root, work, version)
        return
    tree = work / "qa-tree"
    if "--keep-tree" in sys.argv and (tree / "ArcLockQA.xcodeproj").exists():
        # only the remote control changed: refresh it and build again
        shutil.rmtree(tree / "Tests" / "Remote", ignore_errors=True)
        shutil.copytree(root / "Tests" / "Remote", tree / "Tests" / "Remote")
        build(tree, work, version)
        return
    if tree.exists():
        shutil.rmtree(tree)
    tree.mkdir(parents=True)
    subprocess.run(f"git -C '{root}' archive {commit} | tar -x -C '{tree}'", shell=True, check=True)

    # the QA copy's own App Group (releases before 1.2.0 have no QA flag), entitlements and Home Screen name
    shared = tree / "Shared" / "ArcShared.swift"
    shared.write_text(sub(r'static let id = "group\.io\.github\.weldingarc\.arclock"',
                          'static let id = "group.io.github.weldingarc.arclock.qa"', shared.read_text(), 1, version))
    (tree / "qa").mkdir(exist_ok=True)
    shutil.copy(root / "qa" / "QA.entitlements", tree / "qa" / "QA.entitlements")
    info = plistlib.loads((tree / "App" / "Info.plist").read_bytes())
    info["CFBundleDisplayName"] = "Arc Lock QA"
    (tree / "qa" / "Info-QA.plist").write_bytes(plistlib.dumps(info))
    # today's fake iOS, so its data is made the same way as the new version's; the remote control (tools/qa_remote.py)
    for folder in ["Fakes", "Remote"]:
        shutil.rmtree(tree / "Tests" / folder, ignore_errors=True)
        shutil.copytree(root / "Tests" / folder, tree / "Tests" / folder)

    spec = (tree / "project.yml").read_text()
    spec = sub(r"^name: ArcLock$", "name: ArcLockQA", spec, 1, version)
    spec = sub(r"(PRODUCT_BUNDLE_IDENTIFIER: io\.github\.weldingarc\.arclock)", r"\1.qa", spec, 5, version)
    spec = sub(r"CODE_SIGN_ENTITLEMENTS: \S+", "CODE_SIGN_ENTITLEMENTS: qa/QA.entitlements", spec, 5, version)
    spec = sub(r"INFOPLIST_FILE: App/Info\.plist", "INFOPLIST_FILE: qa/Info-QA.plist", spec, 1, version)
    if "InfoPlist.xcstrings" in spec:
        spec = sub(r"^      - path: App/Resources/InfoPlist\.xcstrings\n        buildPhase: resources\n", "", spec, 1, version)
    spec = sub(r"^    OTHER_SWIFT_FLAGS: (.*)$",
               r'    OTHER_SWIFT_FLAGS: \1'
               r'\n  configs:'
               r'\n    Debug:'
               r'\n      SWIFT_ACTIVE_COMPILATION_CONDITIONS: "DEBUG QA"'
               r'\n      "SWIFT_ACTIVE_COMPILATION_CONDITIONS[sdk=iphonesimulator*]": "DEBUG QA FAKE_SCREEN_TIME"'
               r'\n    Release:'
               r'\n      SWIFT_ACTIVE_COMPILATION_CONDITIONS: "QA"'
               r'\n      "SWIFT_ACTIVE_COMPILATION_CONDITIONS[sdk=iphonesimulator*]": "QA FAKE_SCREEN_TIME"', spec, 1, version)
    spec = sub(r"^(      - path: Extensions/Report/UsageView\.swift\n)",
               r"\1      - path: Tests/Fakes\n      - path: Extensions/Monitor/ActivityMonitor.swift\n", spec, 1, version)
    spec = add_remote(spec, version)
    (tree / "project-qa.yml").write_text(spec)
    subprocess.run(["xcodegen", "generate", "--spec", "project-qa.yml", "--quiet"], cwd=tree, check=True)

    build(tree, work, version)


def build(tree, work, version):
    dest = "generic/platform=iOS Simulator"
    if "--udid" in sys.argv:
        dest = f"platform=iOS Simulator,id={sys.argv[sys.argv.index('--udid') + 1]}"
    dd = work / "dd"
    r = subprocess.run(["xcodebuild", "build-for-testing", "-project", "ArcLockQA.xcodeproj", "-scheme", "ArcLock",
                        "-configuration", "Debug", "-destination", dest, "-derivedDataPath", str(dd), "-quiet"], cwd=tree)
    if r.returncode != 0:
        sys.exit(f"make_old_qa_app {version}: build failed")
    print(dd / "Build" / "Products" / "Debug-iphonesimulator" / "ArcLock.app")
    for run in (dd / "Build" / "Products").glob("*.xctestrun"):
        print(run)


if __name__ == "__main__":
    main()
