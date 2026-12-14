# iPhone App Store listing

What the App Store listing says, where it lives, and how its screenshots are made. The owner pastes it into App
Store Connect and uploads the screenshots; nothing in the repo uploads them. Builds reach App Store Connect
through TestFlight ([README.md](README.md)).

## Version

The listing is for **version 1.2**, the first that connects to the Zenbu account and the first submitted
([#297](https://github.com/serpcompany/tomodachi-app/issues/297)). Version 1.0 was rejected as incomplete, and build
1.1 (261214.1842) stays in TestFlight, never submitted: the owner held the first release for the account
([#290](https://github.com/serpcompany/tomodachi-app/issues/290)). In App Store Connect the version waiting for review
becomes 1.2 and gets a 1.2 build. It's still the app's first release, so **What's New** stays empty: App Store Connect
only asks for it from the second release on. The privacy policy already covers Tomodachi and linking an app to the
account ([#105](https://github.com/serpcompany/tomodachi-app/issues/105); zenbujapanese-monorepo#575 and #686). The
version is set by hand, in `Tomodachi/project.yml` (the app's and the widgets'), only when a new App Store version
opens; release-please versions the repo and the Mac app, not the iPhone ([decisions.md](../docs/decisions.md)).

## The listing

| File | What |
|---|---|
| `metadata/app-info/en-US.json` | Name, subtitle, category, privacy policy, age rating and the privacy label. App Store Connect keeps these per app, not per version, so the Mac listing ([mac-demo/app-store.md](../mac-demo/app-store.md)) uses the same values |
| `metadata/version/1.2/en-US.json` | Description, keywords, promotional text, support URL, copyright, What's New and the review notes. One folder per version: the next version starts from a copy, and the old folder goes |
| `metadata/screenshots/6.9/`, `6.3/` | The screenshots (below) |

Limits: name and subtitle 30 characters, promotional text 170, keywords 100 (commas, no spaces; words already in
the name or subtitle are wasted there), description and review notes 4,000.

What the listing may say is what the build does:

- **Japanese only**, for English speakers. The name is "Tomodachi by Zenbu Japanese" (the old app's name is held by its record on the old team).
- **No AI.** Meanings come from the pack, and the iPhone's dictionary is a tap away.
- **Progress stays in the learner's own iCloud** (CloudKit's private database), never "on your iPhone" alone, and
  never on a server of ours.
- **The Zenbu account is optional.** Tomodachi works fully without one. **Connect your Zenbu account** (the card at
  the top of Settings; its button says Connect Zenbu) signs in with Apple, Google or an emailed code, and a first
  sign-in makes the account. With sync, a feature of the separate Zenbu service, words Tomo comes to know show as
  Known in Zenbu. On connecting, Tomo asks before marking the words it already knows, and a word the learner set to
  Learning stays Learning (**waiting on [#295](https://github.com/serpcompany/tomodachi-app/issues/295)**). Nothing is sold
  or unlocked: no price, no link to buy, and the public description never says "subscription" (the review notes
  explain it). Deleting the account is in Settings (**waiting on
  [#313](https://github.com/serpcompany/tomodachi-app/issues/313)**; [zenbu-account.md](../docs/zenbu-account.md)).
- **Honest pacing:** words come back over hours and days, and Tomo rests in between. Growing up takes months.
- **Tomo is a blob,** a different one for every learner ([docs/concepts.md](../docs/concepts.md)).

The review notes are for a reviewer with five minutes: no sign-in needed, what the first run asks (notifications and
the Lock Screen card are optional, each with its reason first), where the tabs are, how to connect a Zenbu account and
that nothing is sold, the question Tomo asks on first linking, that a Known mark takes days of spaced review, that
no demo account is needed, that resting is spaced review and not a dead end, how sync works, and where the widgets and
the Live Activity are. There's no demo account, as for the Zenbu app's own review (zenbujapanese-monorepo#932): the
reviewer signs in with Apple or any email they can read, and a new account without sync is expected. App Store
Connect's sign-in fields stay empty.

## The privacy label

App Privacy takes Zenbu's answers for Tomodachi (`apps/web/docs/app-store-privacy-labels.md` in
`zenbujapanese-monorepo`), held in `metadata/app-info/en-US.json` (`appPrivacy`). Data is collected; five types, each
for App Functionality, linked to the user, and not used for tracking:

| Apple's data type | What Tomodachi's account keeps |
|---|---|
| Contact Info → Email Address | The account's email, or Apple's relay address |
| Contact Info → Name | A name, if Apple or Google sends one at sign-up |
| Identifiers → User ID | The Zenbu user ID, and the learner's account ID at Apple or Google |
| User Content → Other User Content | The Known marks Tomodachi sends ([#295](https://github.com/serpcompany/tomodachi-app/issues/295)) |
| Other Data → Other Data Types | Each session's IP address and user agent, and a profile picture's address if Google sends one at sign-up |

The App Store then shows Contact Info, Identifiers, User Content and Other Data under Data Linked to You, and nothing
under Data Used to Track You or Data Not Linked to You. Not collected: Tomo's progress (the learner's own iCloud).
While signed out, nothing is collected. The label belongs to the app record, iPhone and Mac alike, so it's entered
when 1.2 is submitted ([#297](https://github.com/serpcompany/tomodachi-app/issues/297)). Zenbu's doc speaks of two
records; Tomodachi has one ([mac-demo/app-store.md](../mac-demo/app-store.md)), so the answers go in once (the doc's
fix is [zenbujapanese-monorepo#1913](https://github.com/serpcompany/zenbujapanese-monorepo/issues/1913)).

The privacy manifests list the same five types: the app's (`Tomodachi/Resources/PrivacyInfo.xcprivacy`) and the Mac's.
The widgets' lists none: they never sign in (no Zenbu service in their Info.plist), and the Live Activity's buttons
run in the app. Each manifest also gives Apple's reason for each required-reason API the code calls
([#231](https://github.com/serpcompany/tomodachi-app/issues/231)); one the code starts calling goes in its target's
manifest (`project.yml` says which), and CI fails the build until it does (`scripts/check-privacy-manifests.sh`). The
data types change by hand, with the label and Zenbu's doc; `scripts/check-privacy-label.py`, in the finish gate, fails
when the two `appPrivacy` blocks differ, when either app's manifest doesn't match them type for type (linked, tracking,
purposes), or when the widgets' lists any.

## Screenshots

App Store Connect asks for 6.9" (1320 × 2868) and 6.3" (1206 × 2622). Both come from the same raw captures:
`python3 ios-demo/scripts/make-screenshots.py <raw dir> ios-demo/metadata/screenshots` puts each under its
headline on the icon's sky blue and writes both sizes. The headlines are in the script's `SHOTS`.

The set is honest about the early game: Tomo at Lv 1–3, its garden three weeks in, and one later age, as "watch it
grow". There's no Home Screen widget shot: a headless simulator can't add widgets, and a mock-up would be a fake.
Together's garden and postcard don't fit on one screen, so the garden has the shot and the postcard the subline.

| Raw file | Shows | Seed (`mac-demo/scripts/seed-progress.py <dir> …`) and flags |
|---|---|---|
| `1-hatch.png` | The first run: "This is your Tomo" | A fresh data folder, `TOMO_ONBOARDING=1 TOMO_AUTOPLAY=1`: the frame just after the egg cracks, with sparkles |
| `2-round.png` | A picture round at Lv 2 (ワンワン) | `--level 2 --through-level 1 --stage 5 --due 120 ja:wanwan=1=-0.2 ja:banana=2=3 ja:booru=1=1.5 ja:nyannyan=2=6 ja:te=1=2.5 ja:hai=1=3.5` |
| `3-win.png` | A Win, "1 more word to Lv 2" | `--level 1 --through-level 1 --stage 5 --due 120 ja:mama=4=-0.3 ja:papa=4=-0.1 ja:aita=4=9`, `TOMO_AUTOPLAY=right` |
| `4-tomo.png` | The Tomo tab, 2さい Lv 24, day 171 | `--level 24 --through-level 23 --stage 6 --due 200 --days 170 ja:hashi=5=150 ja:iru2=5=160 ja:jitensya=5=140 ja:mame=4=20 ja:nori2=3=6 ja:omoi=2=3 ja:onaji=1=1.5 ja:oshigoto=1=2`, `TOMO_OPEN_WINDOW=tomo` |
| `5-words.png` | The Words tab at Lv 3 | `--level 3 --through-level 1 --stage 5 --due 100 ja:hai=4=20 ja:wanwan=4=10 ja:banana=3=5 ja:dakko=3=6 ja:nenne=4=15 ja:nyannyan=2=3 ja:oichii=3=7 ja:te=2=2 ja:arigatou=3=4 ja:booru=4=12 ja:gohan=1=1 ja:kutsu=1=1.5 ja:ocha=1=1.8`, `TOMO_OPEN_WINDOW=words` |
| `6-comes-to-you.png` | The first run's "Tomo comes to you" | A fresh data folder, `TOMO_ONBOARDING=visits` |
| `7-together.png` | The Together tab: today's answers and this week's garden, at Lv 6 three weeks in | `--through-level 6 --days 24 --history`; play a round with `TOMO_TIME_TRAVEL=24 TOMO_AUTOPLAY=right` for 20 seconds, then launch again with `TOMO_TIME_TRAVEL=24 TOMO_OPEN_WINDOW=together`. Tomo's day mustn't be a Monday (travel 48 hours on a Sunday): on Mondays the postcard comes first and pushes the garden off the screen |

Every run also gets `TOMO_SEED=variety-1` (the same blue Tomo in every shot), `TZ=` a zone where it's mid-morning
(`America/Denver` while it's night in Japan), so no time on screen falls in quiet hours, and
`TOMO_NOTIFY_PROVISIONAL=1`, so the hatch run's autoplay never raises the notification prompt, which would stay over
every later shot. Seed with Python 3.12 or later (older ones reject the items after the options), under the same
`TZ`, since `--history` dates its logs in the Mac's zone. Capture on an iPhone 17 Pro Max simulator of your own,
headless ([debug-flags.md](debug-flags.md)):

```bash
shots="$(ios-demo/scripts/simulator.sh scope)-shots"   # your scope, kept apart from your test simulator
sim=$(TOMO_SIM_DEVICE="iPhone 17 Pro Max" ios-demo/scripts/simulator.sh udid "$shots")
xcrun simctl boot "$sim"
xcrun simctl spawn "$sim" defaults write -g AppleICUForce24HourTime -bool false   # then shut down and boot again
xcrun simctl status_bar "$sim" override --time 9:41 --batteryState discharging --batteryLevel 100 \
  --dataNetwork wifi --wifiBars 3 --cellularBars 4
xcrun simctl install "$sim" ios-demo/build/Build/Products/Debug-iphonesimulator/Tomodachi.app
xcrun simctl spawn "$sim" defaults write com.zenbujapanese.tomo.debug soundEnabled -bool false
SIMCTL_CHILD_TOMO_DATA_DIR=<dir> SIMCTL_CHILD_TOMO_SEED=variety-1 SIMCTL_CHILD_TZ=America/Denver \
  SIMCTL_CHILD_TOMO_NOTIFY_PROVISIONAL=1 SIMCTL_CHILD_TOMO_OPEN_WINDOW=tomo \
  xcrun simctl launch --terminate-running-process "$sim" com.zenbujapanese.tomo.debug
xcrun simctl io "$sim" screenshot <raw dir>/4-tomo.png
```

The simulator copies the Mac's 24-hour setting, which turns the status bar's 9:41 into 09:41; the `defaults` line
undoes that. For a moment that passes (the hatch, a Win), take screenshots in a loop and pick one, skipping frames
where the Dynamic Island shows. Tomo is muted for test runs, so the Play screen's speaker button shows as off.
Delete the simulator afterwards (`ios-demo/scripts/simulator.sh delete "$shots"`).
