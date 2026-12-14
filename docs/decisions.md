# Decisions

Newest first. Add an entry when a direction is chosen. Keep the reason, so later sessions don't reopen it by accident. The first days' decisions are in [decisions-2026-10-03.md](decisions-2026-10-03.md), [decisions-2026-10-05.md](decisions-2026-10-05.md), [decisions-2026-10-06.md](decisions-2026-10-06.md), [decisions-2026-10-07.md](decisions-2026-10-07.md) and [decisions-2026-10-08.md](decisions-2026-10-08.md), and the ones about what Tomo teaches (the content source, word lists, levels and rounds) in [decisions-content.md](decisions-content.md).

### 2026-12-14: Words Tomo knows show as Known in Zenbu, by the owner's four rules
Known in Zenbu: still introduced, its first Win (what Tomodachi already counts as a right answer, with
no condition of its own) knows it. Learned on an unlinked device: still marked. On first link: asked
once, with Not now, per device and per account. Learning in Zenbu: stays Learning, replacing the
research's advice ([#295](https://github.com/serpcompany/tomodachi-app/issues/295#issuecomment-7699057044)).
**Why:** levels still fill, nothing is marked by surprise, and what the learner set in Zenbu stays.
Each device asks because each knows only the words it learned before it linked.

### 2026-12-14: No widget or the Lock Screen card says "tomorrow"
Resting, they give the time alone before the same wall-clock time the next day as the app wrote the line ("Back at
04:58"; not 86,400 s, which a clock change into summer time outruns), else the short
weekday ("Back Wed 04:58", 水), or from seven days on the date alone ("Back 12/21"): the long weekday and the date with
the time were cut on an SE's small widget. Beside the date, the day alone ("Back Wed")
([#320](https://github.com/serpcompany/tomodachi-app/issues/320), the lead's call under the owner's word). **Why:**
"Back tomorrow" was wrong from midnight on, and the card, with no timeline and a suspended app, couldn't switch. A
time alone written at 05:00 for 04:58 the next day is accepted. The rule covers only lines written ahead of time: the
app's own resting card is drawn as it's read, so it keeps "Back tomorrow".

### 2026-12-14: Tomo keeps its own item ids; a Japanese word carries its Zenbu ID beside them
The owner decided that words stay keyed by Tomo's ids (`ja:wanwan`) in the store and in iCloud. Each Japanese word
round in the pack carries its Zenbu Language Reference ID (`zenbuId`), used only when talking to Zenbu; talking
questions and the English and Spanish packs carry none. This replaces the plan to make Language Reference IDs the item
ids (`ja:<LRID>`). The IDs come from a pinned export of Zenbu's word cards, a CDI word's chosen by hand from its
meaning, and 9 words with no entry, or no clear child sense, are `null` ([languages.md](languages.md),
[#292](https://github.com/serpcompany/tomodachi-app/issues/292)). **Why:** the ids are part of every word's store key
and iCloud record name, so changing them would mean a migration on every device and in iCloud, for nothing a learner
sees; a field beside them gives Zenbu the same connection.

### 2026-12-14: The Lock Screen's inline widget says when Tomo's back in its own short line
Superseded for the wording by "No widget or the Lock Screen card says tomorrow" ([#320](https://github.com/serpcompany/tomodachi-app/issues/320)): no line
says tomorrow; further off it names the day.
Resting, the inline widget beside the date says "Back 10:58 PM" / "午後10:58にもどる" later today and "Back
tomorrow" / "あしたもどる" the next day, with no time; from that day's midnight on, once the date beside it is that
day, it gives the time as later today does ("Back tomorrow" beside that date was wrong,
[#309](https://github.com/serpcompany/tomodachi-app/pull/309)'s review). Further off, "Tomo is resting": the decided
wording had no line for that, so the session that built it chose this one (a line that far off would need a date and
run as long as the lines that were cut off). Every other place keeps the app's line ("Back tomorrow, 10:58 PM"). Each
line keeps to 160 pt, under the 188 pt an SE leaves ([#301](https://github.com/serpcompany/tomodachi-app/issues/301)). **Why:** the app's lines for a Japanese 12-hour
clock and for tomorrow were cut off there. The date is right beside it, so "tomorrow" without the time is enough, and
the app and the rectangular widget still say when. The owner handed the call to the #290 session.

### 2026-10-27: At a birthday, Tomo's old shape flows into its new one
A birthday morphs Tomo's outline from its old form to its new one over 1.2 s, springing past it and settling (the
states lab's Flubber option), in place of the 0.6 s squeeze-and-pop; under Reduce Motion the new form crossfades in
over 0.9 s. The morph is a Swift port of [flubber](https://github.com/veltman/flubber) (MIT, `TomoCore/LICENSE-flubber`,
credited in About): equal-arc samples, the start point that moves least, and a straight mix (`TomoFormMorph`), one
function of two forms and a progress that the egg's hatch reuses
([#258](https://github.com/serpcompany/tomodachi-app/issues/258); [#259](https://github.com/serpcompany/tomodachi-app/issues/259)).
**Why:** the owner picked it in the states lab ([#251](https://github.com/serpcompany/tomodachi-app/issues/251)): you
watch one shape become the next, where the pop is easy to miss and its swap is a cut, and Grand (2.6 s) owns Tomo too
long. The lab's own polar morph (96 rays from the centre) was ruled out for flubber, which the owner named. Pop and
Grand stay in the lab.

### 2026-10-12: A learner's own language is never the one they learn
The interface language is never the target language: one rule in TomoCore (`TomoLanguages.allows`), asked by
everything that offers or sets a pair. While Japanese is the only target, nothing offers or sets a Japanese
interface: Settings shows "I speak" only when the target leaves more than one interface to pick (none today), the first
run never asked, and the system's language is never read, so a Mac or iPhone set to Japanese gets English. A ja:ja setup
from before (Settings' "I speak 日本語") opens in English at its next launch with its Tomo, words and logs, which move to
en:ja (`TomoStore.move`) with the Tomo's look. Most have an en:ja Tomo too (the first run hatched it), and then the two
merge as two devices' Tomos do: the earlier-met Tomo and its look, the higher level and age, each word's copy answered
last; the answers and visits move, and the growth log of the Tomo kept is the one en:ja keeps. The move is all or
nothing, and a failed one is tried again at the next launch; that launch shows a new en:ja Tomo until the retry merges
theirs back. `ui.ja.json` and the Japanese
interface stay for a later target, English for Japanese speakers ([#199](https://github.com/serpcompany/tomodachi-app/issues/199)).
**Why:** the owner: someone doesn't learn their own language with this app. A ja:ja learner saw English glosses
everywhere (the packs have no Japanese meanings) and a first run written for someone who can't speak Japanese; hiding
the glosses for ja:ja (#199's first decision) or writing a pack for it went with the pair. The merge follows sync's
rule because any other choice would be undone by the learner's other devices, which keep the earlier meeting.

### 2026-10-11: Debug builds are their own app, `com.zenbujapanese.tomo.debug`
Debug builds of both apps carry the product's bundle ID plus `.debug` (the widgets `com.zenbujapanese.tomo.debug.widgets`) and are "Tomodachi Debug" to the system: the Home Screen, the widget gallery, window titles and About. Release builds (the owner's copy, the betas, TestFlight and the App Store) keep `com.zenbujapanese.tomo`, and their scripts refuse any other. Everything Tomo keeps follows the bundle ID: the preferences, the data folder, the keychain service (the bundle ID, no longer `co.zenbu.tomodachi`) and the iPhone's App Group (`group.com.zenbujapanese.tomo.debug`). So a Debug run, even without `TOMO_DATA_DIR`, never reads or writes the owner's Tomo, settings or keys ([#54](https://github.com/serpcompany/tomodachi-app/issues/54)). A Debug build never opens at login either: `TomoLoginItem` never calls the login-item API in one, and its first run and Settings say so instead of showing the switch, so a copy run from Xcode can't start next to the owner's Tomo at login. Debug keeps the one iCloud container, in CloudKit's Development environment as before. Tomo's own screens draw `CFBundleName`, "Tomodachi" in every build, so snapshots and the store screenshots (taken from Debug builds) don't change. **Why:** SERP's [native-app-build-identity](https://github.com/serpcompany/serp/blob/main/docs/engineering/standards/native-app-build-identity.md) standard; until now only each run's discipline kept the owner's copy safe. A Debug iCloud container of its own was ruled out: a container can never be deleted, and the Development environment already keeps tests apart from learners. Nothing moves: the owner runs a Release build, and AI keys saved by earlier Debug builds stay where they were, unread.

### 2026-10-11: A Daily reminder never comes at midnight; with quiet hours off it comes at 8 AM
Settled on [#208](https://github.com/serpcompany/tomodachi-app/issues/208): a Daily reminder comes when quiet hours end, as before, and moves when they change; with quiet hours off it comes at 8 AM, the end of the usual 9 PM to 8 AM. The once-a-morning reminders after two days ignored follow the same rule. Saved quiet hours are never rewritten (off stays 0:00 to 0:00). **Why:** off is saved as equal times, 0:00 to 0:00 from the switch, so taking the morning from them sent one reminder a day at midnight ("Once a day at 12:00 AM"). 8 AM is the app's own morning: the default quiet hours end then, and Settings' switch brings them back as 9 PM to 8 AM. Remembering the last end a learner had was ruled out: the switch already forgets their hours, and keeping one would need a new saved setting.

### 2026-10-11: The word card shows the Mac's dictionary only in the learner's language
The word card's Mac Dictionary section shows an entry from the first dictionary switched on in Dictionary's settings whose languages are the pair's: ウィズダム英和・和英 (ja-en) for an English speaker, スーパー大辞林 (ja) for a Japanese speaker. With none, the section is left out, never a Japanese-only entry for an English speaker ([#198](https://github.com/serpcompany/tomodachi-app/issues/198)). **Why:** the system's own lookup takes the first dictionary with an entry, and 大辞林 comes before ウィズダム, so English speakers got definitions they can't read. Choosing the dictionary needs two calls Apple doesn't publish (`DCSGetActiveDictionaries`, `DCSDictionaryGetIdentifier`, found at run time); guessing the language from the entry's text was ruled out, because 大辞林 answers some words with English acronyms (あさ → ASA, ペン → PEN). The Mac App Store build drops the two calls or has the Zenbu dictionary by then ([#9](https://github.com/serpcompany/tomodachi-app/issues/9)).

### 2026-10-11: The Lock Screen card says what the app says, on the person's own clock
Settled on [#192](https://github.com/serpcompany/tomodachi-app/issues/192): the widgets, the Lock Screen card and the Dynamic Island say what the app says. While anything counts by the app's rule (early reviews too), Tomo wants to play, in #169's amber and never with a count; resting, they show the app's own "Back at" line, which the app writes into the glance, so nothing on the iPhone formats a time of its own. Every time Tomo shows is on the person's 12- or 24-hour setting, in the learner's language (`tomoClockLocale`): a locale made from the language alone put English on a 12-hour clock for someone who chose 24 hours, while iOS drew the card on the device's clock. The hour between them was two rules, not a time zone: the card counted to a word's due time, the app to halfway through its wait.

### 2026-10-11: release-please versions Tomodachi and the Mac app; the iPhone's version stays the App Store's
release-please (SERP's git-workflow.md) keeps one release PR open on `main`, "release: Tomodachi x.y.z". Merging it tags `v<x.y.z>`, publishes the release with its notes and adds them to [CHANGELOG.md](../CHANGELOG.md). It starts from v0.2.0, the one version tagged by hand (`be3c820`). One package covers the repo, and the Mac app's version (`CFBundleShortVersionString` in `NotchBuddy/project.yml` and its Info.plist) is that version: until 1.0, a `feat:` takes 0.2.0 to 0.3.0 and fixes alone to 0.2.1. The iPhone's version (1.1, the app's and the widgets', in `ios-demo/Tomodachi/project.yml`) stays manual: the owner raises it when a new App Store version opens in App Store Connect. **Why:** an App Store version only goes up and needs a new number only after one ships, while every upload already gets its own build number (#172). Following the repo would take it from 1.1 down to 0.3.0. A release-please component of its own would count only commits under `ios-demo/`, missing TomoCore, which the iPhone shares with the Mac, and would add a second tag and release PR. Revisit when the iPhone ships updates often. **Merging a release PR** publishes, so it needs the owner's go-ahead. release-please opens it with the built-in `GITHUB_TOKEN`, which starts no workflows, so `main`'s required checks never run on it by themselves: close and reopen it right before merging (a person's reopen runs them), or merge it as an admin.

### 2026-10-11: Tomo dances to Music and Spotify from their own notifications
Small Tomo dances while Music or Spotify plays, from the notifications the players post anyway (`com.apple.Music.playerInfo`, `com.spotify.client.PlaybackStateChanged`), reading only their "Player State": no AppleScript, no Automation prompt, no permission. It rests to dance: visits and quiet hours win. **Why:** #130 asked to check first that a sandboxed build (the Mac App Store's, #108) gets them. A throwaway sandboxed app got named distributed notifications with their userInfo from another app, and Apple documents limits only on a sandboxed *sender*. AppKit holds an inactive app's distributed notifications, and Tomodachi is rarely the active app, so it observes them with `.deliverImmediately`. Music already playing at launch shows at the player's next notification (accepted in #130).

### 2026-10-11: The shortcut to play is a Carbon hot key, and there's none until the learner records one
On the Mac, Settings records a shortcut that opens Tomo to play from any app, as a click does: free play, and it takes the keyboard, so Esc closes it; pressed while the card is open it takes the keyboard, or closes Tomo if it has it. It's a Carbon hot key (`RegisterEventHotKey`), so it needs no Accessibility permission. It refuses a key without ⌘, ⌃ or ⌥, ⌘ or ⌘⇧ with one key (every app's), and macOS's own (Spotlight, switching input sources, emoji, Spaces, the lock screen, Force Quit), and says when another app already holds it. **Why none by default:** a hot key takes its combination from every app on the Mac, and any default (⌃⌥T, ⌥⌘T…) belongs to some app or some learner's muscle memory; Tomo shouldn't take a keystroke the learner didn't give it, which is also why visits never take one (2026-10-07, Esc).

### 2026-10-11: Stats show what you and Tomo did, starting with a postcard every Monday
The owner marked all four directions of [Stats, Take Two](reference/tomo/stats-take-two.html) good (Tomo's diary, the word garden, a height pillar, a weekly postcard) and wants them all, in stages, on one stats layer (`TomoStats`, [stats.md](stats.md)): Tomo's week as a postcard and the Today line first, on a screen of its own (Together). Under the rule below, the layer gives streaks, missed days, misses and ignored visits: the Today line shows the streak, the postcard's back the misses and the week's run of days in a row, kept light (no zeros, Tomo asleep through a quiet week), and ignored visits stay off the screens for now, by choice. Nothing counts what's left to do. Export comes with the stats screen. Stats count this device's logs until they sync. **Why:** a postcard carries Tomo, not a chart, and is made to be shared (#29).

### 2026-10-11: Tomo is jelly; the other materials wait for other friends
Of the four materials on the motion page ([motion-directions.html](reference/tomo/motion-directions.html), #137 item 3), the owner liked Jelly's best: the learner's own Tomo is now jelly, wet and glossy, lit from inside, on loose springs, with a hello when the app starts and when the Mac wakes (a drop falls from the notch and gathers into Tomo). #142's goo strand stays its way into the card. A material is an input to the character (`TomoMaterial`), passed in by its host beside the look, so lit clay, paper cut and lantern can come back as other friends' materials. The mascot and everything that ships as files (the widgets' and the Live Activity's frame font, the icons) stay `classic`, Tomo as it was. **Why:** the owner's pick, and "keep all four for later". Keeping the shipped renders classic means no font to rebuild and the same mascot on every surface; the jelly passes are fixed fills, so a Tomo at rest costs what it did (no blur or particles until a moment).

### 2026-10-11: Stage stays Explore; Mac betas have no update checks yet
SERP's verification-cadence.md moves a repository to Ship before its first real user. Tomodachi stays at Explore: the only TestFlight tester and the only Mac beta user is the owner, so agents keep merging. And native-app-licensing-and-updates.md wants Sparkle update checks in Developer ID builds; Tomodachi's Mac betas ship without them for now, as zips. **Why:** the owner, 2026-10-11: "its just me on testflight", and Sparkle is "prolly too soon". Revisit both before the first tester who isn't the owner.

### 2026-10-11: Guilt is allowed; only to-do counts are out
The no-guilt rule of 2026-10-10 ("Tomo misses you; it never keeps score", #129) is gone. Tomo can guilt-trip you, toddler-style. Misses, wrong answers and warnings can be red. Stats and Tomo can show streaks, missed days and miss counts. An ignored Tomo can get more intrusive (visit more often, louder), not only more expressive. The one rule left: never a growing count of things to review or do, on a badge, in the notch or in an alert; waiting shows through Tomo's mood. Quiet hours stay, as the learner's own setting. **Why:** the owner: streaks are data, and guilt trips are funny when Tomo does them; a badge of things to do feels like homework.

### 2026-10-11: The new app is "Tomodachi by Zenbu Japanese" on the App Store
The App Store Connect record on TSMC LLC is **Tomodachi by Zenbu Japanese** (app ID `6821401516`, bundle ID `com.zenbujapanese.tomo`, SKU `zenbujapanese-tomo`, primary language English (U.S.)), with iOS and macOS versions, so one purchase covers both. The new iCloud container's schema (`Tomo`, `Item`) is deployed to Production. **Why:** the old name, "Tomodachi: Language Companion", is held by the rejected record on the old team, and the owner chose a name that ties Tomodachi to the Zenbu Japanese brand. It can still change before the first release.

### 2026-10-10: A visit can peek first; opening the card stays the default for now
On the Mac a visit can start as a peek: the island widens into a bar where Tomo calls, with あそぼ！ over the visit's word, and it opens into the card when the pointer rests on it or on a click. Or it opens the card, as before. It's a Settings switch (**Peek first**, **Open the card**), and the default stays **Open the card**, so a learner who never touches it sees nothing new. The iPhone is unchanged. The lasting default is still open in [#19](https://github.com/serpcompany/tomodachi-app/issues/19). **Why:** the owner wants to try both for a while before choosing. A peek is never pushier than the card: it takes no keystroke, says nothing until it's opened, and leaves on the same countdown.

### 2026-10-10: Tomodachi moves to TSMC LLC's team, as a new app (`com.zenbujapanese.tomo`)
Both apps now sign with team `847HR8U8D9` (TSMC LLC, the Zenbu Japanese app's team), with bundle ID `com.zenbujapanese.tomo` (the widgets `com.zenbujapanese.tomo.widgets`), App Group `group.com.zenbujapanese.tomo` and iCloud container `iCloud.com.zenbujapanese.tomo`. Each app names its App Group and container in its Info.plist (`TomoAppGroup`, `TomoCloudContainer`), so TomoCore hard-codes none of them. It's a new app, not a transfer: App Store Connect only transfers an app with a version released on the App Store, and iPhone 1.0 was rejected. A bundle ID with uploaded builds can't be reused, and an iCloud container can't be deleted, so `com.zenbujapanese.tomodachi`, its container and its App Store record ("Tomodachi: Language Companion") stay on team `W3GXL2NQQP`. The new app starts with an empty iCloud container: the owner, the only tester, carries the Mac's Tomo across by hand. **Why:** the owner chose the team the Zenbu Japanese app ships on. App Groups, iCloud containers and sign-in can only be shared within one team, so this keeps moving Tomo into the Zenbu app (2026-10-06) or sharing with it possible.

### 2026-10-10: Tomo misses you: it sulks when ignored, and never shows a count
Tomo may now show that it misses you. Visits ignored in a row and time since you last played raise its mood: restless (more bounces, watching the pointer), then pouty (puffed cheeks, かまって！), then lonely (turned half away, さみしい). Any answer resets it, and coming back is always a happy reunion. It gets more expressive, never more intrusive: no extra visits, no louder sounds, nothing in quiet hours, and after several days it stops escalating and sleeps until you're back. The notch never shows how many words are waiting, so the red dot of 2026-10-03 goes. A setting will choose how needy Tomo is ([#19](https://github.com/serpcompany/tomodachi-app/issues/19)). Planned from the research on [#110](https://github.com/serpcompany/tomodachi-app/issues/110). **Why:** the owner prefers a little guilt to a growing to-do list ("guilt is better than accumulation of todos"), and "never disappointed in you" made Tomo easy to ignore. Neglect reactions are normal for virtual pets, a sulky toddler is in character, and its sulky words are real toddler Japanese, so they teach. Gentle sounds stay: a Miss is still never a buzzer.
