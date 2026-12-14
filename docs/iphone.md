# The iPhone app

How the iPhone app hosts the game: its shell, its files, and the widgets and Lock Screen card that
draw what the app writes. Building it is only in [ios-demo/README.md](../ios-demo/README.md);
what a learner sees is in [concepts.md](concepts.md) ("On the iPhone", "Reminders (iPhone)"); the
other systems are mapped in [architecture.md](architecture.md).

## The shell

The iPhone app in `ios-demo/` is a shell around `TomoCore`, with its widget extension. Its
`TomoPhoneShell` sets the same closures on `TomoGame` as the Mac's `AppDelegate`
([island.md](island.md)): it treats the app being on screen as open, so Tomo never times out while
you look at it, and so is a round open on the Lock Screen card (`TomoLiveVisit.isPlaying`).

## Widgets and the Lock Screen card

Widgets can't run the game: the app writes a `TomoGlance` (age, level, bar, what Tomo's doing and
the `TomoMoment` it's lit in, never a count, in the learner's language) to the App Group
`group.com.zenbujapanese.tomo`, and the widget draws it, with the mascot moving through a font of
its own frames (`TomoMovingMascot`; [decisions-2026-10-06.md](decisions-2026-10-06.md)). Before
the app has ever run there's no glance, and the widgets and the gallery show a new Tomo instead,
never a blank: 1さい at Lv 1, an empty bar, wanting to play, in the pair the app starts on (English
learning Japanese: the learner's own pair is in the app's settings, which a widget can't read)
(`TomoGlance.neverOpened`, read from the packs' files;
[#249](https://github.com/serpcompany/tomodachi-app/issues/249), checked by `TomoGlance.selfTest`
in every pair). Every glance the widget shows comes from one function, `TomoGlance.shown` (read
through `forWidgets`), which the self-test checks and `check-swift-text.mjs` holds the widget to. A
saved glance it can't read is logged and says that new Tomo's line with no age or level. What each family draws is TomoCore's `TomoWidgetFace`, so the Mac renders the
widgets headless (`TOMO_RENDER_WIDGETS`, [debug-flags.md](debug-flags.md)). Each
widget says what Tomo's doing in the glance's one line (`TomoGlance.line`: "Tomo wants to play", or
when it's back), and the Lock Screen's inline widget draws exactly `TomoGlance.inline`, the text of
`TomoGlance.inlineLine`: never Tomo's call before it
([#247](https://github.com/serpcompany/tomodachi-app/issues/247)), and resting, its own short line
(`backInline`, written beside `back` and cleared when the words come due), or "Tomo is resting" with
no time (so does a glance saved before it) ([#301](https://github.com/serpcompany/tomodachi-app/issues/301)).

No line written ahead of time says "tomorrow" ([#320](https://github.com/serpcompany/tomodachi-app/issues/320)):
the widgets, the Lock Screen card and the Dynamic Island show lines the app wrote when it wrote the
glance (`TomoGlance.backLine`), by how far off Tomo's back is from that moment, never by which day
it is. Within 24 hours (before the same wall-clock time the next day, so a clock change can't
make a time alone read as tonight's), the time alone ("Back at 04:58", "Back 04:58" beside the date); further
off, the short weekday with the time ("Back Wed 04:58" / 「水 4:58にもどってきます」), and beside the
date the day alone ("Back Wed"); from seven days on, the date alone everywhere ("Back 12/21" /
「12/21にもどってきます」). Every line naming a day fits an SE's small widget whole
(`fitsTheSmallWidget`), and the medium widget, which wraps the line, breaks Japanese only before the verb, never
inside 「もどってきます」 (word joiners, `wrapsWholeOnTheMedium`). So a line is right whenever it's read, and nothing changes at midnight. The app's
own resting card is drawn as it's read, so it keeps "Back tomorrow, 04:58" (`backText`).
The app writes the glance again on a new time zone (`NSSystemTimeZoneDidChange`, after
`NSTimeZone.resetSystemTimeZone()`), but only once it runs: until then, a time alone is in the old
zone. The widget's timeline (`TomoGlance.timeline`) has
Tomo want to play when its words come due (`cameDue`). Every line
it can say is 160 pt or less at the Lock Screen's font, under the 188 pt an SE leaves beside the
date (`TomoGlance.selfTest` measures them; `check-swift-text.mjs` holds the widget to it). The same
glance drives Tomo's Lock Screen card, a Live Activity (`TomoLiveVisit` in the app,
`TomoVisitLiveActivity` in the extension), once the learner said yes to it; it takes the app's rule
and time (`TomoGlance.follow`, times via `tomoClockLocale`), and its stale date is when something
counts again, so it turns to "ready" without the app running. It reads the glance only through
`TomoGlance.onTheCard` (`check-swift-text.mjs` holds it to that), as it stands when iOS draws it: a
Live Activity has no timeline, and iOS draws it when the app updates it and at that stale date,
nothing else.

The card's Play and choice buttons are `LiveActivityIntent`s (`TomoPlayIntent`, `TomoAnswerIntent`)
that iOS runs in the app's process, launching it in the background if needed; they reach the game
through `TomoVisitHook`, set in the app's `init`
([#52](https://github.com/serpcompany/tomodachi-app/issues/52)). There's one card: a launch updates
the one on the Lock Screen, stale or not, and ends any others (`TomoLockCard`).

## Files

| File | What |
|---|---|
| `Tomodachi/Sources/TomodachiApp.swift` | The app, and `TomoPhoneShell`: sets `TomoGame`'s closures (open = the app is active; `onBotState` → Tomo). The app follows Reduce Motion for every live Tomo (`TomoMotion`) |
| `Tomodachi/Sources/TomoPhoneHome.swift` | The tabs: Play (`TomoPhoneView`) and TomoCore's Tomo, Words, Together and Settings screens, with About in Settings. Settings shows the reminders' settings (`TomoReminderSettingsView`, from TomoCore) |
| `Tomodachi/Sources/TomoPhoneFirstRun.swift` | The first run, full screen over the tabs; `TomoPhoneShell` holds the game, the Lock Screen card and the reminders until it's done (`endFirstRun`) |
| `Tomodachi/Sources/TomoPhoneView.swift` | The play screen: header and level bar, `TomoBlobView` under its frame's top (`Stage.playTab`, [character.md](character.md); tap: a poke; long press: love, `TomoLoveCooldown`), what Tomo says, the result, the answers |
| `Tomodachi/Sources/TomoWordSheet.swift` | Tap a word in Tomo's line: its word card, with Open in Zenbu and the iPhone's dictionary (`UIReferenceLibraryViewController`) |
| `Tomodachi/Widgets/TomoWidgets.swift` | The Home Screen widget (small, medium) and the Lock Screen widget (rectangular, circular, inline): reads the `TomoGlance` the shell writes to the App Group (`TomoGlance.forWidgets`: a new Tomo before there's one) and draws TomoCore's `TomoWidgetFace` for its family, which draws the mascot with `TomoMovingMascot` (Lock Screen: text and a gauge) |
| `Tomodachi/Sources/TomoLiveVisit.swift`, `Shared/TomoVisitActivity.swift`, `Widgets/TomoVisitLiveActivity.swift` | Tomo's Lock Screen card and Dynamic Island (a Live Activity, only once the learner said yes): "Tomo wants to play" with the experience bar and a Play button that opens one round on the card (`TomoPlayIntent`, `TomoAnswerIntent`), or asleep, saying when it's back in the app's own line ("Back at 10:12", `TomoGlance.back`) |
| `Widgets/Fonts/` (`TomoMovingMascot` is in TomoCore) | The mascot moving on widgets and the Lock Screen: a seconds timer set in a font whose digits are frames of the mascot (`TomoLook.mascot`). Rebuild the fonts after changing the mascot or Tomo's drawing: `TOMO_RENDER_CARD_FRAMES=<dir>` on the Mac app, then `python3 ios-demo/scripts/make-frame-font.py <dir> ios-demo/Tomodachi/Widgets/Fonts` (needs `pip install fonttools pillow`) |
| `Tomodachi/project.yml` | XcodeGen spec. iOS 18+, iPhone only, bundle ID `com.zenbujapanese.tomo` (same as the Mac app); a Debug build is its own app, `com.zenbujapanese.tomo.debug` ("Tomodachi Debug", widgets `….debug.widgets`, App Group `group.com.zenbujapanese.tomo.debug`, [#54](https://github.com/serpcompany/tomodachi-app/issues/54)). No microphone or speech-recognition permission: answers are choices, and TomoCore leaves its listener out of iOS builds. Sign in with Apple is in the app's entitlements, the iPhone's only (the Zenbu account, [zenbu-account.md](zenbu-account.md)). The last build phase of the app and the widget runs `scripts/strip-packs.sh`, which leaves the Spanish draft pack out (the iPhone has no way to pick it) |

Paths are under `ios-demo/`.
