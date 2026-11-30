#!/usr/bin/env python3
"""Writes project-qa.yml: "Arc Lock QA", a test copy of Arc Lock that installs next to the real app.

It has its own bundle IDs (io.github.weldingarc.arclock.qa…), its own App Group (Shared/ArcShared.swift reads it
under the QA flag), its own name on the Home Screen, and the UI test target (Tests/UI). So tests that add, change and
delete blocks on a real iPhone never see or touch the owner's real blocks. Built for the iOS Simulator it also carries
the fake iOS (Tests/Fakes, FAKE_SCREEN_TIME): Screen Time doesn't work there, so the UI tests run against SimOS.

    python3 tools/make_qa_project.py && xcodegen generate --spec project-qa.yml

Made from project.yml every time, so the two can't drift apart. Both outputs are git-ignored.
"""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
spec = (root / "project.yml").read_text()


def sub(pattern, repl, text, count_expected):
    new, n = re.subn(pattern, repl, text, flags=re.M)
    if n != count_expected:
        sys.exit(f"make_qa_project: expected {count_expected} match(es) for {pattern!r}, found {n}")
    return new


spec = sub(r"^name: ArcLock$", "name: ArcLockQA", spec, 1)
# every target: its own bundle ID under the QA app's
spec = sub(r"(PRODUCT_BUNDLE_IDENTIFIER: io\.github\.weldingarc\.arclock)", r"\1.qa", spec, 5)
spec = sub(r"CODE_SIGN_ENTITLEMENTS: \S+", "CODE_SIGN_ENTITLEMENTS: qa/QA.entitlements", spec, 5)
spec = sub(r"INFOPLIST_FILE: App/Info\.plist", "INFOPLIST_FILE: qa/Info-QA.plist", spec, 1)
# its Home Screen name comes from qa/Info-QA.plist alone (the catalog would translate it back to "Arc Lock")
spec = sub(r"^      - path: App/Resources/InfoPlist\.xcstrings\n        buildPhase: resources\n", "", spec, 1)
# the QA flag (App Group), per configuration: a project-wide value would replace XcodeGen's own DEBUG in Debug (no
# inheriting it), and without DEBUG the Debug build on an iPhone keeps no diag.log (2026-12-01 phone run)
spec = sub(r"^    OTHER_SWIFT_FLAGS: (.*)$",
           r'    OTHER_SWIFT_FLAGS: \1'
           r'\n  configs:'
           r'\n    Debug:'
           r'\n      SWIFT_ACTIVE_COMPILATION_CONDITIONS: "DEBUG QA"'
           r'\n      "SWIFT_ACTIVE_COMPILATION_CONDITIONS[sdk=iphonesimulator*]": "DEBUG QA FAKE_SCREEN_TIME"'
           r'\n    Release:'
           r'\n      SWIFT_ACTIVE_COMPILATION_CONDITIONS: "QA"'
           r'\n      "SWIFT_ACTIVE_COMPILATION_CONDITIONS[sdk=iphonesimulator*]": "QA FAKE_SCREEN_TIME"', spec, 1)
# in the simulator the app carries the fake iOS (Tests/Fakes) and runs the monitor extension's code in-process, since
# the simulator can't run Screen Time at all; on an iPhone these compile to nothing and the real iOS is used
spec = sub(r"^(      - path: Extensions/Report/UsageView\.swift\n)",
           r"\1      - path: Tests/Fakes\n      - path: Extensions/Monitor/ActivityMonitor.swift\n", spec, 1)
# the app's scheme runs the UI tests
spec = sub(r"^    scheme: \{\}$", "    scheme:\n      testTargets:\n        - ArcLockQAUITests", spec, 1)

spec += """
  ArcLockQAUITests:
    type: bundle.ui-testing
    platform: iOS
    sources:
      - path: Tests/UI
    dependencies:
      - target: ArcLock
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: io.github.weldingarc.arclock.qa.uitests
        GENERATE_INFOPLIST_FILE: YES
        TEST_TARGET_NAME: ArcLock
        TARGETED_DEVICE_FAMILY: "1,2"
"""

(root / "project-qa.yml").write_text(spec)
print("wrote project-qa.yml")
