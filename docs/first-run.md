# The first run

Who sees the first run, and how each shell hosts it. What a learner sees is in
[concepts.md](concepts.md) ("First run"); the other systems are mapped in
[architecture.md](architecture.md).

## How it runs

`TomoOnboarding.swift` decides who sees it and runs the flow; `TomoOnboardingView.swift` draws it
(SwiftUI only, so any shell can host it), with the iPhone's own steps in
`TomoOnboardingPhone.swift`; the Mac shows it in a window (`TomoOnboardingWindow`), which
`AppDelegate` opens instead of the launch visit (its own steps: quiet hours for the visits, and open
at login as "Let Tomo find you", through the shell's `TomoLoginItem`; a test run never changes the
login item, and a Debug build has none, so the step says it never opens at login), and whose `preview` plays it on a copy of the Tomo (`TomoGame.useCopy`) for the Testing
menu, and the iPhone full screen over Tomo's screen (`TomoPhoneFirstRun`), holding the game, the
Lock Screen card and the reminders until it's done. `checkAtLaunch()` runs before anything opens the
store, because `TomoGame` hatches a Tomo when there's none (on the Mac, in `NotchBuddyApp.init`,
before the main menu reads the game). The guided round answers through `TomoProgress`, so the first
word counts; the visit clock is held while the window is open, and the flow ends with
`TomoGame.reload()`, which is Tomo's first visit. Invariants: the "done" mark is `onboarding.json`
in the data folder, never UserDefaults (it follows `TOMO_DATA_DIR`, which defaults don't); a learner with a
saved Tomo never sees a hatch; a preview never writes `onboarding.json`, the saved Tomo, or a
setting that wasn't changed in it; a device that joins the iCloud Tomo during the flow (an older
`metAt` arrives) gets "welcome back", followed by the device's own setup; the Lock Screen card
starts only after the learner says yes (`TomoReminderSettings.lockScreen`); on the iPhone its text follows
Dynamic Type up to a cap (`TomoOnboardingView.textGrowth`, the size of accessibility 1, which also caps the system's
controls in it; headings grow less, so each phrase fits an SE's line), its buttons stay pinned under a step's text,
which scrolls when it doesn't fit, and the Mac's fixed window never scales (#246); the ready step's first words
(`FirstWordChips`) each show whole at the size the others use, in chips as wide as their words that wrap to another
row on the iPhone (one row in the Mac's window, which can't scroll), never shrunk or cut, and an age in a step's
text never breaks inside (「1さい」, "age 1") nor away from its "Lv N" (every such text goes through
`TomoOnboardingView.ageText`: `TomoLineBreaks.whole` and the packs' no-break spaces); `TomoFirstRunCheck` holds both,
on the real steps too (#322). Planned: the reference's
trial and plan screens go before `ready` once pricing is decided.
