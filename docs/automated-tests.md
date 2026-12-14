# Automated tests

The checks that run without a human: TomoCore's tests, the iPhone's UI journeys, the test plans and CI. This list
grows with each new rule, so it has its own leaf; the rest of how to check a change (levels, the self-test, the
evidence each kind of change needs) is in [verification.md](verification.md).

- **TomoCore's tests** (`TomoCore/Tests/TomoCoreTests`, `cd TomoCore && swift test`, about 30 s): every rule
  check as XCTest. Word stages, levels and the store; the stats against a simulated learner; every pack and the
  simulated learners; Tomo's drawing, look and the calendar; sync merges; the first run; reminders and the
  iPhone's one Lock Screen card; sounds; the moment's light; a visit that peeks first; the iPhone's Tomo and Words at
  the largest text on an SE (every word fits its row, every phrase of the Tomo screen its line, Play with Tomo
  breaks only between its phrases, and the first run's one-line labels fit theirs: `TomoLargeTextCheck`); the postcard
  as drawn, with Bold Text on and off: its facts in one size that fits, its first postcard in 5 lines, and its sign-off
  in one piece (`TomoPostcardCheck`); the first run's words whole at one size (one row on the Mac)
  and Tomo's age never broken, from the real steps too (`TomoFirstRunCheck`); each word's Zenbu ID
  against its pinned sources (`TomoZenbuSourceTests`); the Zenbu account's sign-ins and syncs against recorded
  answers (`TomoZenbuAccountTests`), and its Known marks, one test per owner rule that fails without it
  (`TomoZenbuKnownTests`). Each check reports to a `check` closure
  (`TomoCheck.swift`): tests fail with its words, and `TOMO_SELFTEST=1` prints them plus the Mac's
  island rules (`TomoIslandSelfTest`). A new rule gets its check beside the others and runs in both.
  The tests set `TOMO_DATA_DIR` to a fresh temporary folder before anything opens a store. A check
  never rests on chance: random draws it looks at come from a seed (Tomo's particles: `TomoBlob.dice`, #203).
- **The iPhone's UI journeys** (`ios-demo/Tomodachi/UITests`, XCUITest): launch, a picture round answered wrong
  then right, the practice offer, Together (and, at the largest text, nothing on it wider than the phone and its range
  menu whole), Tomo and Words at the largest text (nothing on either wider than the phone), the first run at the largest
  text (at every step nothing wider than the phone, and its button grown and whole on the screen), Words at Tomo's level (opened, tapped from Play, and keeping your place when you come back), a long press
  on Tomo showing its love, connecting a Zenbu account with an emailed code and signing out, with Google then Apple (and a Debug build's note in Apple's place), an account without sync, deleting it (an emailed code, and Apple's button)
  (both against the stand-in inside the app, never Zenbu's service), and the build's own identity checks
  (`TOMO_SELFTEST=1` in the app). Each launches on a fresh
  folder in the test runner's temporary folder, silent, in English, without the first run (but for its own journey), and starts once the app shows its tab with those settings (`launch` launches it again, once, and
  records why); progress a journey needs is written there through TomoCore's own store (`TomoSeed`), and the text
  they look for comes from `ui.en.json`. A journey waits on what the screen shows, and a state that shows for a
  moment must outlast XCUITest's own waits, which take seconds on a busy simulator (Tomo's love stays its VoiceOver
  value for 6 s, #203), or the journey checks what lasts instead (a picture round reads its Win off the bar, #305).
  A journey retries only what slowness explains, and records each retry.
- **Test plans** (`ios-demo/Tomodachi/TestPlans`): **Unit** is TomoCore's tests on the simulator; **Pull Request**
  adds the UI journeys. Run them on your own simulator (`ios-demo/scripts/simulator.sh delete` after; never
  Simulator.app):

  ```bash
  udid=$(ios-demo/scripts/simulator.sh udid)
  cd ios-demo/Tomodachi && xcodebuild test -scheme Tomodachi -testPlan PullRequest \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath ../build
  ```

  One journey: `-only-testing:TomodachiUITests/TomodachiUITests/testThePracticeOffer`. Unsigned, as CI builds:
  add `CODE_SIGNING_ALLOWED=NO TOMO_ICLOUD_ENV=` (no iCloud: CloudKit stops an app without the entitlement).
- **CI** (`.github/workflows/apple.yml`, GitHub's `xcode-27` runners, Xcode pinned in `.xcode-version`): `swift test`,
  the Mac and iPhone apps built unsigned, and the Pull Request plan on a simulator of its own. Draft PRs skip it, and a
  change to docs alone (`**/*.md`, `docs/**`) skips its steps; a PR's passing UI run leaves a receipt, so main doesn't
  run the same tree again. No secrets.

What only a person (or an agent driving the owner's screen) can check, with each check's setup, steps and what
passes: [hand-checks.md](hand-checks.md).
