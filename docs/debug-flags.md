# Debug flags

How to drive the Mac app in a test run: the environment flags, and saved progress to start from. Which evidence a change
needs, and the rules that keep the owner's Tomo safe (every run headless, with its own data folder), are in
[verification.md](verification.md). The iPhone's own flags and simulator rules are in
[ios-demo/debug-flags.md](../ios-demo/debug-flags.md).

## Driving the app

Set these in the app's environment (run the binary in `Tomodachi.app/Contents/MacOS/` directly):

- `TOMO_HEADLESS=1`: nothing shows, sounds or takes focus ([verification.md](verification.md), "Keep the owner's Tomo
  safe"). Use it on every test run.
- `TOMO_SNAPSHOT_DIR=<dir>`: a PNG of the island every second, and of the Tomodachi window while it's open
  (`window-<screen>-NNN.png`, and `window-sheet-NNN.png` for the start-over question), and the picture Together
  shares (`postcard-share-<day>.png`). `TOMO_SNAPSHOT_EVERY=<seconds>` takes them more often (0.1, to catch a motion
  midway). Materials only draw on screen, so the window's snapshots show its sidebar's selected row in the colour of a
  window that isn't in front (#239). `TOMO_APPEARANCE=light|dark` draws the window in either. In a headless run the card's first frame takes about 0.4 s
  to draw, and each snapshot stalls the run, so a motion as it opens shows in one or two frames.
- `TOMO_SLOW_MOTION=<n>`: Tomo's travel between the island's states, the island's own opening and folding, and the
  first run's fade from one step's text to the next take n times longer, so snapshots catch each step (5 shows four or
  five frames of a move).
- `TOMO_RESTING_HOVER=1`: the resting island as it is under the pointer (a little bigger), which a headless run can't
  move there.
- `TOMO_PEEK=1` (or `0`): visits peek first (or open the card), whatever Settings says. `TOMO_PEEK_OPEN=<seconds>`:
  that long after a peek shows, it opens as a click on it would (without taking the keyboard), so a test run sees its
  word slide into the card. A headless run can't point at it.
- `TOMO_OPEN_WINDOW=<screen>` (tomo, words, together, settings, about, ai, testing): the Tomodachi window opens at that
  screen a second after launch (`ai` and `testing` also show the testing tools). `startOver` opens Settings
  asking to start over; `tour` shows every screen for 3 s each, then the question. On the iPhone it picks the
  tab. `TOMO_OPEN_SETTINGS` is its old name. Seed a mid-level Tomo first (below), so the screens have content.
- `TOMO_POSTCARD=<n>`: Together shows the postcard n weeks before the newest. `TOMO_POSTCARD_TURN=<seconds>`: that
  long after it shows, it turns over. On the iPhone, either scrolls Together to the postcard (the largest text pushes
  it off the screen); the Mac's window doesn't scroll.
- `TOMO_PILLAR=levels|ages`: the Tomo screen's height pillar at that scale (on the iPhone, the screen scrolls to it).
  `TOMO_PILLAR_BACK=<0…1>` slides back in time that share of the way; `TOMO_PILLAR_MARK=<level>` selects a mark (a
  negative level: the next birthday). On the Mac, `TOMO_WINDOW_HEIGHT=<points>` makes the Tomodachi window that tall,
  to see a long page (a test run's window is never on screen).
- `TOMO_DIARY=<n>`: Together scrolls to Tomo's diary and opens the page n days played before the newest;
  `TOMO_DIARY_WORD=first` shows its first sticker's card.
- `TOMO_GARDEN=today|week|all`: the garden's range. `TOMO_GARDEN_REPLAY=<seconds>`: that long after it shows, the
  replay starts. `TOMO_GARDEN_WORD=newest`: the newest word's card shows. With `TOMO_SNAPSHOT_DIR`, Together also
  writes its exports and recaps there (`export.md`, `export.json`, `recap-<range>.txt`).
- `TOMO_AUTOPLAY=1`: answers picture rounds by itself (one miss, then right) and picks Practice when Tomo rests.
  `TOMO_AUTOPLAY=right` answers every round right the first time, so the answer counts in full: a level-up on cue
  from a `seed-progress.py --edge` folder.
- `TOMO_AUTOREOPEN=<seconds>`: that long after Tomo first tucks back in, it opens once, the way a click on
  small Tomo does (free play), to see what the learner gets then (the resting card, or what counts now).
- `TOMO_AUTOLOOKUP=<n>`: 1.5 s after Tomo first asks, the card of word n (from 0) in Tomo's line opens, as a
  click on it would (`TomoLineView`), once a run. `TOMO_AUTOHINT=1` and `TOMO_AUTOEXPLAIN=<text>` (`-` for the
  whole line) open the hint or Explain the same way, but only in the typed conversation, which is switched off
  (`TomoGame.talkAsChoices`).
- `TOMO_AI_PROVIDER=<anthropic|openai|gemini|openrouter|groq|ollama|custom>`, `TOMO_AI_MODEL`,
  `TOMO_AI_BASE_URL`, `TOMO_AI_KEY`: the AI provider, over the AI page's and `OPENAI_API_KEY` or
  `ANTHROPIC_API_KEY` (`TomoAI.config`). Debug builds only: Release builds have no AI.
- `TOMO_GROW=step|level|birthday`: 3 s after launch, grows Tomo that much on a copy in memory and celebrates,
  as the menu's Grow items do ([verification.md](verification.md)).
- `TOMO_DUMP_MENU=<file>`: writes the main menu and the menu bar icon's menu, with their shortcuts, since a
  headless run can't press them.
- `TOMO_SYNC=1`: a test run (`TOMO_DATA_DIR`) syncs only with it; `TOMO_SYNC_CHECK=<step>` (`play:N`, `blind:N`,
  `reset`, `show`) syncs that folder and quits, printing the Tomo ([verification.md](verification.md)).
- `TOMO_STAGE=3 TOMO_AUTOCHAT="しごと してる|うん"`: a testing Tomo at that age, typing those answers. Testing
  ages run in memory; saved progress isn't touched.
- `TOMO_TARGET=es`, `TOMO_LEARNER=ja`: the language pair. The interface is never the target ([languages.md](languages.md)):
  `TOMO_LEARNER=ja` while learning Japanese gets English, and moves a ja:ja Tomo in the data folder to en:ja. The
  Japanese interface needs another target: `TOMO_TARGET=en TOMO_LEARNER=ja`.
- `TOMO_TIME_TRAVEL=<hours>`: Tomo's clock starts that far ahead, so due words come back. Answers given
  while ahead are saved with those dates, so only in a test run's `TOMO_DATA_DIR`. The window's Testing
  page → "Skip ahead a day" moves the clock live, on a copy of Tomo in memory.
- `TOMO_DROPIN_EVERY=8`, `TOMO_NUDGE_EVERY=5`: seconds between visits and between nudge bounces.
- `TOMO_RENDER_ICON`, `TOMO_RENDER_SHEET`, `TOMO_RENDER_SOUNDS`, `TOMO_RENDER_ANIM`, `TOMO_RENDER_CARD_FRAMES` (`=<dir>`): render
  the icons, every age and face, every sound (WAV), or a 44-second scene (20 fps frames, with the hello at 25.2 s,
  small Tomo's badges from 27.6 s, drawn as the resting island draws them, 3 times as big, the card's weather:
  snow from 32 s, petals from 34 s, and dancing to music: its bounce from 36 s, the 盆踊り from 40 s), then quit. The
  sheet shows one Tomo at every age and with every face, then a crowd of other seeds. The sounds are
  `<effect>-age<N>.wav` for 1さい to 6さい, and `all-sounds.wav` (every effect at 1さい, in order).
  `TOMO_ICON_BG="#top,#bottom"`: the iPhone icon's gradient for `TOMO_RENDER_ICON`, to try other backgrounds
  (`#8FD3FF,#3E9BEA` otherwise).
- `TOMO_RENDER_WIDGETS=<dir>`: the iPhone's widgets as a brand-new Tomo shows them before the app has ever run, in
  each pair (`widgets-<ui>-<target>.png`): small and medium, the gallery's text, then the Lock Screen's rectangular,
  circular and inline, drawn by their own faces (`TomoWidgetFace`), and `widgets-unread.png`, what they show when
  the saved glance won't decode, then quit. Run it from the checkout's root, so
  the mascot's frames (the widget's fonts) draw Tomo. Not WidgetKit's drawing: the Lock Screen's tint and the
  gallery's chrome aren't there, and the rectangular one's gauge is a plain bar. Resting, with the glance written on
  Monday 14 December 2026 at 22:00 (`TomoGlance.checkMoment`), as read at 23:00 or 00:01 (`TomoGlance.at`):
  `resting-<ui>.png`, the rectangular widget's line beside the inline one's own short line (#301), back at 23:58 that
  evening, the next day at 12:58 and at 4:58 (read on both sides of midnight) on a 24- and a 12-hour clock, on
  Thursday, and on the next Monday; and `midnight-<ui>.png`, every family at 23:00 beside 00:01, back at 4:58 the
  next day, then on Wednesday, on a 24- and a 12-hour clock, then on the next Monday at 10:58 on a 12-hour
  one (#320).
- `TOMO_SEED=<text>`: the seed Tomo's look is made from, in place of the saved Tomo's.
- `TOMO_SHORTCUT=<saved JSON>`: the shortcut to play, whatever Settings says, without saving it (a test run never
  registers a hot key). `TOMO_SHORTCUT_PRESS=<seconds,…>`: the shortcut pressed at those times after launch.
- `TOMO_SCROLL_PROBE=1`: logs every scroll over the island to stderr, and which window got it, to check whether
  swipes reach the panel without it taking the keyboard (#130). By hand only: a headless run can't swipe.
- `TOMO_SCREEN=<notch|main|mouse|display:name>`: which screen Tomo lives on, whatever Settings says, without saving it.
  A headless run has only this Mac's screens, so the choices between screens are checked in `TomoIslandSelfTest`.
- `TOMO_MATERIAL=classic|jelly`: the material of `TOMO_RENDER_ANIM` and the sheets (the learner's own, jelly, otherwise).
  The icons and the card frames are always classic.
- `TOMO_RENDER_PHONE=1`: `TOMO_RENDER_SHEET`, `TOMO_RENDER_ANIM`, `TOMO_RENDER_FEELINGS` and `TOMO_RENDER_MOSS_EGG` draw
  Tomo as the iPhone's Play tab does (`TomoBlobView.Stage.playTab`): under its frame's top, at its look's one size for
  every age, standing lower, with the canvas's room above it. A faint line marks the frame's top and a faint box the
  canvas, which clips, so anything cut flat shows.
- `TOMO_HELLO=<seconds>`: that long after Tomo first shows, it says hello as it does when the Mac wakes (a test run
  can't sleep the Mac). The hello at launch needs no flag: the launch visit's card shows it.
- `TOMO_DATE=YYYY-MM-DD`: the day the language's calendar reads (its seasons' weather in the card, the day's dance),
  whatever today is; Tomo's clock and progress don't move. For example `2026-04-02` for 桜 petals, `2027-01-01` for
  snow, `2026-08-14` for the 盆踊り.
- `TOMO_MUSIC=playing`: music plays, as if Music or Spotify said so, so small Tomo dances while it rests (a test run
  can't play any). `TOMO_MUSIC_PROBE=1`: every player notification that arrives is logged (`Tomo music:` in the
  system log: its "Player State" and which keys it carries, never a song's name), to check the players by hand:
  `log stream --style compact --predicate 'eventMessage CONTAINS "Tomo music"'`.
- `TOMO_BADGE=checking|dozing`: small Tomo wears that badge in the resting island. `checking` holds Tomo in its
  thinking state (nothing makes it check an answer while small today: answers are choices); `dozing` lets it doze 2 s
  after the pointer stops instead of 45 s (the real doze needs the owner's pointer to stay still).
- `TOMO_REDUCE_MOTION=1`: Tomo honours Reduce Motion whatever the system says, in snapshots, `TOMO_RENDER_ANIM` and
  the sheet (on the iPhone, `SIMCTL_CHILD_TOMO_REDUCE_MOTION=1`). Without it a test run (`TOMO_HEADLESS`) ignores this
  Mac's setting, and the renders always do, so none depends on the Mac it runs on. `TOMO_RENDER_CARD_FRAMES` ignores
  the flag too: its frames are the shipped font.
- `TOMO_NO_NOTCH=1`: the island a Mac without a notch gets (a 300 × 30 capsule 4 pt below the top, never hidden), on
  any screen.
  Snapshots of the resting island need both. A test run at night has no visits (quiet hours); `TZ=<a daytime zone>`
  gives it one.
- `TOMO_ONBOARDING=1`: the first run, if the data folder has no Tomo (test runs skip it otherwise). A step
  name opens it there: `hatch`, `round`, `result`, `visits`, `rhythm`, `quiet`, `login`, `ready`, or
  `welcomeBack` (the iPhone has `notify`, `widget` and `lockScreen` in place of `login`). `preview` opens the
  Testing menu's preview of it on a copy of the data folder's Tomo, which is never changed (seed one first,
  below). A Debug build never opens at login: its `login` step says so instead of showing the switch (#54), and a
  Release test run only logs what it would have done. With
  `TOMO_AUTOPLAY=1` it plays itself through; `TOMO_SNAPSHOT_DIR` captures its window (`onboarding-NNN.png`).
- `TOMO_RENDER_VARIETY=<dir>`: the same eight Tomos at several `TomoLook.variety` settings, to judge how
  different Tomos should be.
- `TOMO_RENDER_EVOLUTION=<dir>`: eight Tomos at every age, one per row, to judge how they evolve
  (`tomo-evolution.png`), and their birthdays' morphs: moments through a birthday (`tomo-morphs.png`; Reduce Motion's
  crossfade, `tomo-morphs-calm.png`) and, for each seed, every shape's outline flowing into every other, with the
  points' paths (`tomo-morph-pairs-<seed>.png`). It prints the morph survey for all eight seeds and exits 1 if any
  morph tangles, flips or spins.
- `TOMO_FEELING=droopy|sickly|mossy`: Tomo shows that look from launch, as the Testing menu's "Look droopy", "Look
  sickly" and "Turn mossy" do (on the iPhone, which has no Testing menu, `SIMCTL_CHILD_TOMO_FEELING`); `TOMO_WELL=<s>`
  makes it well again that many seconds after launch (from mossy, the brush-off). `TOMO_RENDER_FEELINGS=<dir>`: a sheet
  (`tomo-feelings.png`: well, droopy, sickly and mossy rows, each with every silhouette, one Tomo at every age, and
  every topper) and a 40-second scene (`frames/`, 10 fps: droopy from 1 s, sickly from 22 s, well again from 34 s),
  then quit. It draws `TOMO_SEED`'s Tomo, or one with ears.
- `TOMO_EGG=<s>`: Tomo goes back into its egg that many seconds after launch (`0`: it's in its egg from launch), and
  `TOMO_HATCH=<s>` hatches it, as the Testing menu's "Go back into its egg" and "Hatch" do (on the iPhone,
  `SIMCTL_CHILD_TOMO_EGG` and `SIMCTL_CHILD_TOMO_HATCH`). `TOMO_RENDER_MOSS_EGG=<dir>`: the eight render seeds well,
  mossy, brushing the moss off, going into the egg, resting in it, peeking, cracking, hatching and out again
  (`tomo-moss-egg.png`; under Reduce Motion, `tomo-moss-egg-calm.png`) and a 30-second scene (`frames/`, 10 fps:
  mossy from 1 s, the brush-off at 9 s, sickly from 13 s, into its egg at 15 s, a poke at 19 s, the hatch at 23 s,
  well at 27 s), then quit. The scene draws `TOMO_SEED`'s Tomo, or one with ears.
- `TOMO_ZENBU_STAND_IN=<words>` (Debug builds): the Zenbu account talks to a stand-in for Zenbu's service inside
  the app, never the real one, with its token in memory ([zenbu-account.md](zenbu-account.md)). Words,
  comma-separated: `1` starts signed out, and the code 123456 signs in (any other is wrong); `signedIn` starts
  signed in as learner@example.com; `nosync`, the account doesn't include sync; `ended`, signed out by Zenbu;
  `offline`, no connection; `apple`, the sheet a Release build shows (Apple's button on the iPhone, the Mac's note);
  `withApple`, signed in with Apple; `appStore`, deleting says the App Store subscription carries on.
  Google and Apple are stood in too, never their real sheets: Google signs in as learner@example.com, Apple as a
  private relay address. An address starting `linked` signs in another way. `TOMO_ZENBU_OPEN=<sheet>` opens the sign-in
  sheet at a step (`signIn`, `code`, `codeError` with a wrong code, `checking`, `checkingGoogle`, `googleError` with
  Zenbu refusing Google's account), asks to sign out (`signOut`) or asks about the words Tomo knows (`known`); signed
  in, deleting's (`delete`, `deleteSignIn`, `deleteOther`, `deleteApple`, `deleting`, `deleted`, `deletedAppStore`), with
  `TOMO_OPEN_WINDOW=settings` and `TOMO_SNAPSHOT_DIR` for screenshots. `TOMO_ZENBU_SERVICE_URL=<url>` points a Debug
  build at another service; signing in to a real one needs a person, never a test run.

## Starting from a known state

`mac-demo/scripts/seed-progress.py <dir>` writes saved progress for a run: a level, an age, and items at
chosen stages and due times (and best stages, for a slip), for any language pair. For example, all of
level 1 just learned, so nothing counts and Tomo rests:

```bash
python3 mac-demo/scripts/seed-progress.py /tmp/tomo-test --through-level 1 --stage 1 --due 2
```

`--edge N` is one word short of finishing level N (the word due now), with Tomo at that level's age: with
`TOMO_AUTOPLAY=right`, the first answer levels up, so `--edge 15` shows the 2さい birthday and `--edge 60` the
3さい one and the first talking question. `--history` adds the logs of a learner who played since Tomo hatched
(`--days`), with each word reviewed when its wait is up (now and then a miss sets it back), and leaves the words at
the stages that history gives them, so Together has weeks, postcards and a garden; `--quiet A-B` leaves days A to B
ago quiet. A longer one (`--through-level 30 --days 150`) grows flowers. Its docstring has the
options. Snapshots of the real data are a copy away:
`sqlite3 -readonly "<Application Support>/com.zenbujapanese.tomo/learner.sqlite" ".backup '<dir>/learner.sqlite'"`.
