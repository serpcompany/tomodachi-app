# Languages: any language you speak × any language you learn

Tomo works with a **language pair**:
- The **learner language** is the one you speak.
- The **target language** is the one you're learning.

Japanese-for-English-speakers is just the first pair. No Swift code contains text in a specific language; everything comes from data files (`.github/scripts/check-swift-text.mjs` fails on Japanese in Swift strings, on a time of day formatted without `tomoClockLocale`, which puts it on the learner's 12- or 24-hour clock, on a Lock Screen inline widget that draws anything but `TomoGlance.inline`, the line the width check measures (or that the iPhone's widget hands another face or wraps in a modifier), and on a widget that shows any glance but `TomoGlance.forWidgets`).

## The two sides

| | Learner language (you speak) | Target language (you learn) |
|---|---|---|
| Decides | The interface text, hints, translations, and the "need" labels (feed / bed / hug) | Tomo's words and lines, voice, speech recognition, the "is this the right language?" check, the AI's character rules, age labels (1さい / 1 año) |
| File | `TomoCore/Sources/TomoCore/Resources/languages/ui.<id>.json` | `TomoCore/Sources/TomoCore/Resources/languages/<id>.json` (a **language pack**) |
| Today | `en`, `ja` | `ja`, `en`, `es` (all drafts until a native speaker reviews them). The iPhone app leaves `es` out of its bundle (`ios-demo/scripts/strip-packs.sh`) |

Translations live inside each pack, keyed by learner language: `"meaning": {"en": "doggy", "es": "perrito"}`. If a translation is missing, English is used.

Code: `TomoCore/Sources/TomoCore/TomoLanguage.swift` holds:
- `TargetPack` and `LearnerPack` (the file formats)
- `LanguageContext` (the pair, passed to background work)
- `TomoLanguages` (the current selection)

**A learner's own language is never the one they learn** ([#199](https://github.com/serpcompany/tomodachi-app/issues/199)): the interface is never the target. `TomoLanguages.allows` is the rule, in one place, and everything that offers or sets a pair asks it:
- **Settings** offers "I speak" only when the target leaves more than one interface (`learnerChoices`), so not while Japanese is the only target, and "I'm learning" only with the testing tools (`TomoFeatures`). Learning the interface's language moves the interface to English (or the other one). The menus and the screens switch right away.
- **The first run** asks neither, and **the system's language** is never read: a Mac or iPhone set to Japanese gets English.
- **At launch**, a saved pair the rule forbids (ja:ja, from before) gets the interface it allows, and its Tomo moves there (`TomoStore.move`, below).

For testing: `TOMO_TARGET=en TOMO_LEARNER=ja` (the Japanese interface, learning English). `TOMO_LEARNER=ja` alone gets English.

## What a language pack contains

| Field | Purpose |
|---|---|
| `id`, `name`, `nativeName`, `script` | BCP-47 id, the language's name in each learner language, and its ISO 15924 script (`Jpan`, `Latn`) |
| `reviewedByNativeSpeaker` | `false` marks a draft. The menu shows "· draft" |
| `speechLocale`, `recognitionLocale` | Tomo's voice and the speech-recognition locale (`ja-JP`, `es-ES`) |
| `romanization` | The name of the romanization (romaji), or `null` for Latin-script languages |
| `age` | Age label format: `{n}さい`, `{n} año` / `{n} años` |
| `labels`, `lines` | Tomo's own words: "again", "listening…", wrong, ouch, grew up, level up, resting ("let's play later"), bye, "say it in my language", "I don't understand" |
| `calendar` | The language's year, as days ([TomoCalendar](../TomoCore/Sources/TomoCore/TomoCalendar.swift)): each entry a yearly range (`from`, `until`, "MM-DD", which may run across New Year) or, for a day that moves, a table by year (`years`), and what it brings: `weather` in Tomo's card (`petals`, `snow`) or the `dance` Tomo dances to music (`bonOdori`). Japanese: 桜 Mar 20 to Apr 15, snow Dec 15 to Feb 28, the 盆踊り during お盆 (Aug 13 to 16); English: blossom in April, the same snow. No calendar: no weather, and Tomo's own bounce. Holiday outfits can add their days here ([#130](https://github.com/serpcompany/tomodachi-app/issues/130)) |
| `postcard` | Tomo's words on its weekly postcard ([stats.md](stats.md)): a level-up (やったー！), signing off (またね！) and a week it slept through (Zz… またね！), each with what it means. A sign-off of more than one word joins them with a no-break space (`See\u00a0ya!`), and the sleepy line ends with the sign-off as it is |
| `zenbu` | Tomo's words on the Zenbu card in Settings ([zenbu-account.md](zenbu-account.md)): asking to connect (いっしょに？), connected (つながった！), no sync (へいき！), signed out by Zenbu (あれ？), waving goodbye (またね！), asking to mark the words it knows (しってる！) and still here after the account is deleted (ここに いるよ！), each with what it means. Only the pack of the language Zenbu teaches, Japanese; no `zenbu`: no card |
| `diary` | Tomo's words in its diary ([stats.md](stats.md)), by age (`fromAge`): after days apart (まってた！ もう！), on a run of days, on a hard day and at a birthday, each with what it means |
| `ai` | Persona (`"a {age}-year-old child from Spain"`) and language-specific rules (script, register), placed into a shared prompt template. `ai.rulesByAge` replaces the rules from an age on. Reply length and style follow Tomo's age |
| `levels` | Tomo's levels, in order. Each has an `age` and either `rounds` or `starters` (conversation openers with example answers). A round is a **picture** round (`answer` emoji + 3 `choices`), a **need** round (`need`: eat / sleep / hug), or, with neither, a **meaning** round: the learner picks its meaning out of three, the other two taken from other words (a different `category` first, never a word that sounds the same). Every item has an `id` like `ja:wanwan` or `ja:talk-onaka-suita`, its key in the store and iCloud. A Japanese word round also has `zenbuId`, the word's Zenbu Language Reference ID, or `null` for a word Zenbu's dictionary doesn't have (below); a talking question has none, and neither has an English or Spanish word. A level whose `age` is higher than the one before is a birthday. Japanese levels are generated: see below |
| `startersByAge` | Openers for ages past the levels (testing older Tomos), from an age on (`fromAge`) |
| `offlineReplies` | Placeholder keyword replies. The dictionary system replaces them |
| `helpPhrases` | Whole answers that mean "I didn't understand" in this language (なに, わかんない). The learner file has its own ("what", "huh") |

## How each system uses the pair

| System | Target language | Learner language |
|---|---|---|
| Content | Levels (rounds, starters), "grown-ups say" | Meanings, example translations |
| Voice out | `speechLocale`: the best installed voice for it | — |
| Voice in | `recognitionLocale`, on-device only | Error messages |
| Language check (layer 1 of answer checking) | `Jpan`: contains kana or kanji. Latin-script: Apple's language identifier decides between target and learner, and a known pack word also passes | — |
| AI | Persona and rules from the pack; `say` must be in the target language | `translation` comes back in the learner language |
| Growth | Levels and their ages; item ids are namespaced per language (`ja:…`, `es:…`) | — |

## Japanese and English levels are generated

`mac-demo/scripts/build-levels.py ja|en` rebuilds a pack's levels from Wordbank's CDI data (Japanese; American English norming samples). Sources are pinned (commit and SHA-256 per file) in `mac-demo/scripts/sources/wordbank-<language>.source.json`; downloads are cached in `mac-demo/build/data-cache/`. Hand fixes live in `mac-demo/scripts/data/<id>-curation.json`: a picture (emoji) or an action per word, meaning and reading fixes, grown-up words for baby talk, and words to leave out. The talking level and `startersByAge` are kept as they are. `--review` writes a table of every word for checking.

Japanese goes on to 6さい with NINJAL's 幼児語彙 (words four preschoolers used in everyday speech) and 絵本語彙 (picture-book words), both CC BY 4.0 (`ninjal-bev.source.json`). Readings and English meanings come from JMdict, the same snapshot the Zenbu apps use (`jmdict.source.json`, read from `../zenbujapanese-monorepo`; CC BY-SA 4.0). Age: used by all 4 children or in 20+ books → 3さい; 3 children or 10+ books → 4さい; 2 or 5+ → 5さい; 1 or 3+ → 6さい, common words only. Wrong dictionary senses are fixed in `ja-curation.json` under `ninjal`, keyed by kana, or `kana:品詞` for one part of speech; a word NINJAL lists as noun and な-adjective may take the same entry twice.

Each Japanese word's Zenbu ID ([#292](https://github.com/serpcompany/tomodachi-app/issues/292)) comes from the monorepo's word-card export (`language-data/word-cards.md` there), kept in `mac-demo/scripts/data/ja-zenbu-cards.json` and pinned in `zenbu-word-cards.source.json` (the monorepo commit, the language-data release and its files' SHA-256s, and the export's, the list's and the kept cards'), so a rebuild never reads the monorepo. A NINJAL word takes the card with its JMdict entry number (a wrong entry is fixed by its `seq` under `ninjal`). A CDI word takes the ID pinned by hand under `zenbu` in `ja-curation.json`, chosen by its meaning, or `null` for none; a NINJAL word is pinned there only when the export can't find its own entry by headword and reading (more than one, or none, as with お城), and its pin must name its own entry. The build stops on a word it can't settle. It also writes each NINJAL word's entry number to `ja-ninjal-entries.json`, so TomoCore's tests work out every word's ID from the committed files and check them against the pack and the cards file against its SHA-256 (`TomoZenbuSourceTests`, in CI), and check the pack's IDs (`TomoZenbuIDs`). `build-levels.py ja --check` (or `en`) rebuilds a pack and fails unless it comes out byte for byte; it needs the caches and the JMdict snapshot, so CI doesn't run it. Exporting again is in `build-levels.py`'s docstring. Export from a separate clone of the monorepo or a worktree under its ignored `tmp/agent/`, never the read-only checkout beside this one, and record the new hashes in the source file.

English is for learners who speak Japanese, so every English word needs a Japanese meaning. Words that match a Japanese CDI word for the same concept (Wordbank's `uni_lemma`, after the Japanese curation) get it automatically; the rest are written in `en-curation.json` (`ja`). English-only grammar words (helping verbs, a/an/the, of, to, at, by, for, about) are left out. Spanish can follow the same way.

## Adding a language

**A new target language:**
1. Copy `es.json` to `<id>.json`. Fill in the locales, script, labels, lines, AI persona and rules, and the levels (rounds and starters, each with an `id`).
2. Check the Mac has a voice (System Settings → Accessibility → Spoken Content) and on-device dictation for it.
3. Run the self-test: it fails unless every level can be finished (enough items a round can ask, each `id` in one level, ages never going down, talking on the first 3-year-old level) and a simulated learner grows through the pack, and unless the new pack carries no `zenbuId` (only Japanese words have Zenbu IDs: `TomoZenbuIDs`). Then run `TOMO_TARGET=<id>` with `TOMO_AUTOPLAY=1`, and `TOMO_STAGE=3 TOMO_AUTOCHAT="<an English word>|<a target answer>"` (see [debug-flags.md](debug-flags.md)).
4. Have a native speaker review it, then set `reviewedByNativeSpeaker: true`.

**A new learner language:**
1. Copy `ui.en.json` to `ui.<id>.json` and translate the strings.
2. Add `"<id>": "…"` translations to each pack's `name`, `meaning`, `translation` and example fields. Missing ones fall back to English.

## Decided

- **One Tomo per language pair.** Progress is saved keyed by `(learner, target)`, so switching "I speak" or "I'm learning" brings that pair's saved Tomo.
- **A pair the rule forbids moves, Tomo and all.** A ja:ja setup from before #199 opens as en:ja: its Tomo, words and logs move there, and its look comes along (`tomo.seed`). If en:ja had a Tomo too, they merge as two devices' Tomos do ([store-and-sync.md](store-and-sync.md)).
- **Item ids are namespaced by target language, and stay Tomo's own.** A Japanese word carries its Zenbu Language Reference ID beside its id (`zenbuId`), with its dictionary form and reading on Zenbu's card (`zenbuHeadword`, `zenbuReading`, what a Known mark names it by), used only when talking to Zenbu, so nothing in the store or iCloud moves ([decisions.md](decisions.md), 2026-12-14).
- **"Tomo" stays the character's name in every language** for now.
- **A Japanese heading marks where it may wrap with a space between two phrases** (「ことばのほうから 来てもらおう」):
  a first-run heading wraps only there, the space isn't drawn, and a space beside Latin text ("Tomo が") never
  breaks (`TomoLineBreaks`). A step's heading is its `onboarding.<step>.title`, drawn by `title`: the self-test finds
  every one in the packs and checks that each phrase fits an iPhone SE's line at the heading's size, so none breaks
  inside a word.
- **The Tomo screen's lines and the Today line mark their phrases the same way** (「今日は まだ これから」, #233).
  Where a phrase starts or ends with a number or a time, the mark is a zero-width space (`\u200b`, as in
  「{needed}語中\u200b{known}語わかる」), and a number stays with its word through a no-break space (`Lv\u00a0{next}`),
  as the postcard's sign-off stays one piece (`See\u00a0ya!`, also at the end of the sleepy line: `TomoPostcardCheck`)
  and Welcome back's age stays with its level (`{age}\u00a0·\u00a0Lv\u00a0{level}`; the age itself is kept whole in
  code, `TomoLineBreaks.whole`: `TomoFirstRunCheck`).
  A line that never wraps (the card, the iPhone header, the Lock Screen) shows them without the marks
  (`TomoGame.whatsLeft`, `timeText`, checked by `restLinesSelfTest`). The Tomo screen's days line has a marked key of
  its own (`growth.days`), since the diary and the postcards draw `words.days` as it is. The self-test
  (`TomoLargeTextCheck`) checks that every phrase fits an iPhone SE at the largest text, that Play with Tomo breaks only
  between its phrases at every accessibility size, that every word Tomo says fits its Words row, and that the first
  run's one-line labels (its buttons, the widget's tabs, the quiet hours' times) fit their line on an SE at the first
  run's largest text, in every ui pack.
- **Times of day are in the learner language, on the device's 12- or 24-hour clock** (`tomoClockLocale`):
  a language alone would bring its own clock (English 12-hour, Japanese 24-hour), whatever the learner set.
  Every one goes through it (`tomoTime` for a line).

## Open questions

Tracked in GitHub issues: more packs, interface text and harder cases ([#34](https://github.com/serpcompany/tomodachi-app/issues/34)), dictionaries for non-Japanese targets ([#31](https://github.com/serpcompany/tomodachi-app/issues/31)), and what Tomo asks per language ([#13](https://github.com/serpcompany/tomodachi-app/issues/13)).
