# Arc Lock 1.3 redesign: build plan (ready 2026-12-01, not started)

Josh, 2026-12-01: "ok now build the redesign". Picks: **Blocks list style C (numbers)**, **all screens in one go, then
show him**, **review in Arc Lock QA on his iPhone**. He said "get ready to run but don't run now" (moving, low
battery): start only on his word, with the Mac plugged in and awake.

## Source of truth
- Prototype v6: `~/dev/arc-lock/build/prototype-1.3/arc-lock-prototype.html` (artifact
  https://claude.ai/artifact/P2K5CmqMCJEsR7ZMsv5TK7, version 6). Every screen, control, text and rule there is the
  spec, except where the app's real behavior differs (the app wins on rules: `Core/ArcCore.swift`, `App/AppModel.swift`).
- Decisions: `~/dev/arc-lock/STATE.md` (2026-12-01 entries), and this file.

## Branch and files
- Worktree `~/dev/arc-lock-redesign`, branch `redesign`, from `lockin-stricter` (981aef3: Lock in takes stricter
  changes + the Opus-check fixes). Not pushed; ships with the held 1.2.0, widgets and the shorter-text pass.
- The redesign owns `App/Views/*`, `App/Theme.swift`, `Extensions/ShieldConfig`. Per-kind colors go in
  `Shared/Themes.swift` (extensions read them). The widgets session (branch `widgets`, ~/dev/arc-lock-widgets) owns
  its widget files; message it before touching anything else shared.
- No behavior changes in `AppModel`/Core unless a screen truly needs one (then a test first).

## Screens
1. **Home: arc dial.** 24-hour ring, today's schedule arcs (yesterday's overnight tail too), a "now" dot, the center
   status (Locked / Unlocked, next unlock), tap an arc to open its block. Below: Blocking now, Not blocking now,
   the Lock in row. Block now as a Liquid Glass button. System TabView (Liquid Glass tab bar).
2. **Blocks tab, style C.** Groups: Schedules, Daily limits, Time-outs, Places, each with "+ New ...". Each row leads
   with a big number (the prototype's `bigNum`): time left, minutes left, back at, or there/away. Lock in row on top.
3. **Editors (controls, not sentences):**
   - Schedule: 24-hour ring, drag either end or the arc; typed times (AM/PM); −/+ by 15 min; days.
   - Daily limit: timer dial (one turn = 60 min, hour dots), tap the number to type, −/+ (5, then 15 past an hour).
   - Place: map circle, drag the edge for the radius, typed meters, −/+; days; ends when you leave or after a time.
   - **Time-out: a sentence** ("After [20 min] of use, take a [10 min] break") with tappable values, and the blocked
     apps as icons with names under it.
   - Every circle can be dragged; every number can be typed and stepped with −/+. Real ranges from `Limits`.
4. **Block now** sheet (hours dial, presets, typed length, websites, Strict lock) and the running sheet.
5. **Lock in** sheet: days dial (14 segments), chips 1/3/7/14, typed days, LOCK box that closes the keyboard once LOCK
   is typed, hold 3 s (keep `LockInConfirm`'s behavior).
6. **Settings:** the current list with its switches, restyled.

## Behaviors to keep (already in the code)
- During a lock-in: stricter changes save; looser → Save off + pinned note ("This change loosens the block..."), no
  Delete; strict holds (running / used up / on a break / at the place) take only added apps. Messages in `AppModel`.
- Editor: one tap only on Save; "starts right away" confirmation; waiting changes; place picker; Block the workarounds link (was Close the gaps).
- Keyboard: the typing row and its Set button stay above the keyboard and its bar (found on Josh's phone with the
  prototype: iOS 27 floats a bar ~50 pt above the keyboard).

## Look
- "Classy": thin modern fonts (the app's `.p()` / Pretendard for Korean), muted deep palette, the app's themes.
- Per-kind colors: brass = schedules, rose = limits, sage = time-outs and places.
- Liquid Glass from SwiftUI (TabView, `.glassEffect`), not imitated.
- Fix the known audit issue if the new look allows: grey text contrast ≥ 4.5:1, the small tap area in the editor.

## Text
- English + Korean (합니다체), short, no em dashes; every string in `App/Resources/Localizable.xcstrings` (never .lproj);
  `python3 tools/loccheck.py <DerivedData>` must show 0 missing Korean.

## Tests and checks (release check in CLAUDE.md)
- Update the UI tests to the new screens (`Tests/UI`: BlockFlow, SetupAndSettings incl. the Lock in tests,
  Accessibility audit, DeviceTests); Core tests; scenario harness (`python3 tools/run_scenarios.py`, logic only).
- Every control from a code inventory walked in the simulator (iPhone 18 Pro Max + iPad 13", English + Korean),
  fast double taps on Save/Start/Stop/Delete/Done, a slow-iOS run (QA_SLOW), Debug + Release builds.
- Screenshots at milestones; an independent refute check (Opus) at the end; then install Arc Lock QA on Josh's
  iPhone (Face ID approval + unlocked; his real Arc Lock untouched) for him to try.
- Known flakiness: the 250 ms Save timing in the harness and the double-tap Save UI test fail under heavy Mac load
  (1.2.0 fails them too at load ~100): compare with the baseline before calling a regression.

## Out of scope here
Shortcuts (App Intents), the widgets (their own session), the App Store listing and submission (needs Josh's OK).

## Disk
~7.5 GB free when this was written: clear finished DerivedData folders (ArcLock-gaps*, ArcLock-shot, ArcLockQA-sim,
ArcLockQA) before the long build if space runs low (not the widgets session's).
