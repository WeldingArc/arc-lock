#!/usr/bin/env python3
"""Every string the app's code asks for has a Korean translation in App/Resources/Localizable.xcstrings.

    python3 tools/loccheck.py <DerivedData folder of a simulator build of the ArcLock scheme>

Reads the .stringsdata files the compiler wrote for that build (what the code really extracts, interpolations as
%@/%lld) and reports each key of the Localizable table that has no Korean value in the catalog. Exit 1 if any.

The widgets' text (widgetText, and the Settings card's text(), which read table "Widgets") is extracted under
Localizable too, as the compiler can't see the table those helpers pass on: a key found only in the files that use
them (WIDGET_SOURCES) passes when Extensions/Widgets/Widgets.xcstrings has its Korean.
"""
import json
import pathlib
import sys

root = pathlib.Path(__file__).resolve().parent.parent
catalog = json.loads((root / "App/Resources/Localizable.xcstrings").read_text())["strings"]
widgets = json.loads((root / "Extensions/Widgets/Widgets.xcstrings").read_text())["strings"]
WIDGET_SOURCES = ("App/Views/ScreenTimeCard.swift", "Extensions/Widgets/ScreenTimeViews.swift",
                  "Extensions/Widgets/BlocksViews.swift", "Extensions/Widgets/ArcLockWidgets.swift")
derived = pathlib.Path(sys.argv[1])


def has_korean(entry):
    ko = entry.get("localizations", {}).get("ko")
    if not ko:
        return False
    if ko.get("stringUnit", {}).get("value"):
        return True
    # plural or device variations: every form needs a value
    forms = [v for group in ko.get("variations", {}).values() for v in group.values()]
    return bool(forms) and all(f.get("stringUnit", {}).get("value") for f in forms)


keys = set()
sources = {}          # key -> the source files it was extracted from
files = [p for p in derived.rglob("*.stringsdata") if "/ArcLock.build/" in str(p) or "/ArcLockQA.build/" in str(p)]
for f in files:
    try:
        data = json.loads(f.read_text())
    except (ValueError, UnicodeDecodeError):
        continue
    for table, items in data.get("tables", {}).items():
        if table != "Localizable":
            continue
        for item in items:
            keys.add(item["key"])
            sources.setdefault(item["key"], set()).add(data.get("source", ""))

def translated(k):
    if k in catalog and (not catalog[k].get("shouldTranslate", True) or has_korean(catalog[k])):
        return True
    only_widgets = all(src.endswith(WIDGET_SOURCES) for src in sources.get(k, {""}))
    return only_widgets and k in widgets and has_korean(widgets[k])


missing = sorted(k for k in keys if not translated(k))
print(f"loccheck: {len(files)} stringsdata files, {len(keys)} extracted keys, {len(missing)} missing Korean")
for k in missing:
    print("  missing:", k)
sys.exit(1 if missing or not keys else 0)
