# The Coucou fork

The demo app started as a fork of [Coucou](https://github.com/Louis-CFM/coucou), a notch companion for
coding agents. Coucou supplies the notch window and its open/close logic; everything Tomo is our own.
This page says what we may use, which Coucou files we changed, what we deleted, and what's left.

## What we may use

- **Code: MIT** (`mac-demo/LICENSE`). Use, change and ship it.
- **Assets: reserved** (`mac-demo/LICENSE-ASSETS.md`): the Coucou name, the Mochi character and its
  sounds. Never ship them.
  - The sounds are deleted; Tomo's are synthesized in `TomoSounds.swift`. `release-beta.sh` refuses a
    build that bundles a Coucou sound.
  - The icons are drawn from Tomo's own code.
  - Coucou's screens and media never go in this public repo. The design reference copies are in the
    private [tomodachi-reference](https://github.com/serpcompany/tomodachi-reference) repo (#109).
  - Coucou's character code is deleted. The last version is in git history
    (`git show 43a5ada:mac-demo/NotchBuddy/Sources/App/BotEngine.swift`) and upstream. Read it for
    technique only: Mochi's look, expressions and animations are reserved.

## Coucou files we changed

Tomo's code lives in new `Tomo*.swift` files behind the seams in [architecture.md](architecture.md).
These are the Coucou files we had to touch; add a file here when a change has to go into one.

| File | Change |
|---|---|
| `AppDelegate.swift`, `AppState.swift` | Launches straight into the game (its first visit waits out quiet hours, `TomoGame.launchVisit`; `TOMO_ONBOARDING=preview` opens the first run's preview instead). `AppDelegate` sets `TomoGame`'s shell closures (a visit peeks first if the learner chose it: `peeksFirst`, `peekIsland`; a peek counts as open), `TomoSync.registerForPushes`, `TomoZenbuAccount.launched` (a Zenbu sign-out the service hasn't heard is sent again), the shortcut to play (`TomoHotKey`), the scroll probe (`TomoScrollProbe`, `TOMO_SCROLL_PROBE`) and Reduce Motion (`TomoMotion.follow`, from `NSWorkspace`); `TOMO_SNAPSHOT_EVERY` sets how often snapshots are taken. A visit opens the island as an arrival (`open(arriving:)`, so Tomo drips in), and the game sees the island closed as soon as it starts to fold. `AppState` keeps only what the island draws: its mode and view, Tomo's state (`tomoState`, from `TomoGame.onBotState`), the pointer, a peek's word on its way into the card (`wordFlight`), Tomo's arrivals (`arrivals`), the pointer on the resting island (`restingHover`) and a fold waiting for Tomo to leave (`leaving`); `soundEnabled` forwards to `TomoGame.soundEnabled`. Tomodachi is a regular app with a Dock icon (an agent until launch, so test runs stay out of the Dock); opening it again opens the Tomodachi window (`applicationShouldHandleReopen`). The menu bar icon's menu comes from `TomoMenus`, shared with the main menu; ⌥-click adds the testing tools (`TomoTestingTools`) |
| `IslandRootView.swift`, `IslandViewContent.swift`, `IslandTypes.swift`, `IslandScreenGeometry.swift` | The island shows Tomo's card (`TomoView`), the dizzy card, or a visit's peek (`IslandMode.peek`: the bar from `TomoPeek.swift`, with its countdown line; opening, its word slides into the card, `TomoWordFlight`), nothing else. The header shows Tomo, with room for the level bar. Draws `TomoCharacterView` where `BotPlacement`'s `TomoTraveller` puts it: one Tomo travelling between the island's states (`TomoTravel.swift`), its halo with it; in the card it and its particles draw only within the card (`TomoRoomShape`). What comes and goes with the island's state is cut by its outline as it is now (`inIsland`), so the card fading as the island folds stays inside it. Open, an amber countdown line under the card while an ignored visit runs out (`TomoCountdownLine`). Resting, small Tomo sits left of the notch and Tomo's right side (`TomoRestingSide`: あそぼ！ or when words are back, and a level ring) right of it, never under it (`IslandRestingLayout`); no count or red dot. Tomo's canvas has room above it for an arrival, which hangs from the island's top edge (its coordinate space). Resting, small Tomo glows amber while something counts (`callGlow`), and the island grows a little under the pointer (`IslandRestingLayout.hoverGrowth`). The island and the card wash in the moment's light from Tomo (`TomoIslandLight`, and `CardBackground`'s `moment` wash, in `TomoMomentLight.swift`): around small Tomo and along a peek's bar in amber, past the card's edges with the card's moment. The halo behind Tomo in the card takes the moment's colour (`TomoMomentHalo`); Coucou's glow colour per agent state, a red one among them, is gone, and so are the card's cyan, indigo and red washes. Without a notch, `IslandScreenGeometry` makes the island a capsule and `IslandShape` rounds its top corners too; the island hangs 4 pt below the top of the screen, and Tomo sits in the capsule even when the island would hide. The dizzy card's text comes from the language files. `BotState` and `BotEmote` moved to TomoCore (`TomoSignals.swift`) |
| `IslandWindowController.swift`, `IslandStateMachine.swift` | A taller window (560 pt) so the help panel fits. Hover, click, pokes and Esc only (resting on Tomo shows love at most every 6 s: `TomoLoveCooldown`, shared with the iPhone); no greeting state. Esc is a local key monitor (no Accessibility), and the island goes where Settings picks (`TomoScreenChoice`: the notch screen by default, the main one, a display by name, or the pointer's, moving there only while it's closed), again whenever displays change. Without a notch the island is a capsule (300 × 30 pt resting, 4 pt below the top of the screen, rounded all round, 22 pt open or peeking; `IslandScreenGeometry.corners`), never hidden (`shownMode`), in place of Coucou's 80 × 24 strip; `TOMO_NO_NOTCH` gives it on any screen, for snapshots. The panel can't be hidden, so hiding the app (now a regular one) leaves Tomo in the notch. Tomo's notification names moved to TomoCore (`TomoSignals.swift`). Coucou's 60 Hz pointer poll is gone: the pointer's moves come from mouse event monitors (global and local, no permission), and the island's own changes check it again; the 60 Hz clock runs only while the pointer is in the island or Tomodachi is the active app. The state machine is pure and runs on the time it's given: each input returns when it next needs the clock, and the controller keeps one timer for that, in place of Coucou's `DispatchWorkItem`s. It has a peek state (a visit offered, before its card opens): the controller's `peek()` shows it, the rules open it when a pointer that came in rests on it (0.45 s) or on a click, and it never takes the keyboard; whenever the card opens, `onOpen` lets the game ask what it offered. `TOMO_PEEK_OPEN` opens a peek as a click would, for snapshots. The learner's shortcut to play (`TomoShortcut`) opens the island as a click does, takes the keyboard, or closes it (`shortcutPressed`). Only a pointer that comes in hovers, so after a close, hovering doesn't reopen the island until the pointer has left it once. A visit's card or peek counts an arrival (Tomo drips in); the card or the peek waits 0.45 s to fold while Tomo is pulled up out of it only when it folds away to hidden (`foldWaits`, not under Reduce Motion), and opening it again stays open; folding to rest, Tomo travels back beside the notch (`TomoTravel`), and `TOMO_SLOW_MOTION` slows the island's opening and folding with it, for snapshots. The resting island grows under a pointer that came onto it (`restingGrows`), and `islandSize` sizes the drawing and the click area alike; `TOMO_RESTING_HOVER` shows it grown, for snapshots |
| `NotchBuddyApp.swift` | An empty Settings scene that carries the main menu (`TomoCommands`); the window is `TomoAppWindow`. Its `init` decides who sees the first run (`TomoOnboarding.checkAtLaunch`) before the menu opens the store |
| `project.yml`, `Resources/Info.plist` | App name, bundle ID `com.zenbujapanese.tomo` (a Debug build's is `….debug`, named "Tomodachi Debug", [#54](https://github.com/serpcompany/tomodachi-app/issues/54)), starts as an agent (`LSUIElement`; `AppDelegate` makes it regular), no microphone or speech permission while answers are choices, Release signing for beta builds, Zenbu's service (`TomoZenbuServiceURL`: staging in Debug, production in Release, [#294](https://github.com/serpcompany/tomodachi-app/issues/294), [#297](https://github.com/serpcompany/tomodachi-app/issues/297)) and the Google client for signing in to it (`TomoGoogleClientID`, one per bundle ID, [#312](https://github.com/serpcompany/tomodachi-app/issues/312)). Depends on the local `TomoCore` package; the language packs come from its bundle |
| `SoundEngine.swift` | A shim that sends the island's open, close and peek to `TomoSounds`. Coucou's 28 sound files are deleted |

## Deleted

- **Coucou's character:** `BotEngine`, `BotCanvasView`, `GreetingCanvasView`, `UploadCanvasView`.
- **Its coding-agent features** ([#1](https://github.com/serpcompany/tomodachi-app/issues/1)): the hook
  server (`HookServer`), the seven `*Poller` integrations and their pills (`PillCatalog`), the chat
  (`ClaudeService`, which also read Coucou's API keys from the Keychain at every launch), file drop with
  its "ask a question" and "send by email" flow (`FileDropView`, `UploadSequenceEngine`), drag-to-attach a
  window (`WindowContextCapture`), Coucou's settings (`SettingsView`), `AppLog`, `SafeWebURL`, and the
  views they drew in the island. The `Keychain` helper moved to TomoCore first (`TomoKeychain.swift`).
- The last versions are in git history, for example
  `git show 7992e4e:mac-demo/NotchBuddy/Sources/App/WindowContextCapture.swift`, worth a look for
  [#24](https://github.com/serpcompany/tomodachi-app/issues/24) (Tomo names what's on your screen).

## Left to do

Renaming the Xcode project, target, scheme and folder from `NotchBuddy` to `Tomodachi`
([#1](https://github.com/serpcompany/tomodachi-app/issues/1)). It touches every path under
`mac-demo/NotchBuddy/`, so it waits until no branches are open there.
