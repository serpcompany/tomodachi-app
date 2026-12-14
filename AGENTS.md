# AGENTS

**Tomodachi** (by Zenbu Japanese) is a language-learning app whose character, **Tomo**, lives in the
MacBook notch, comes to you through the day, and speaks at its age level. What it teaches comes from
a content source (the age track by default). Use "Tomodachi" for the app and "Tomo" for the
character. Bundle ID: `com.zenbujapanese.tomo`, on TSMC LLC's team `847HR8U8D9` (the Zenbu Japanese
app's).

Stage: explore
Agents may merge: yes

The current goal is to prove each part works and map out clean extension points; polish comes
later. This file is a map: read only what the task needs, then check claims against the code. The
repo follows the
[SERP engineering standards](https://github.com/serpcompany/serp/tree/main/docs/engineering/standards)
(git workflow, verification cadence, agent harness).

## Where to look

- **What Tomodachi is:** [README.md](README.md) has the pitch and the original idea notes. The
  owner wrote it; don't rewrite it.
- **What works, and the rules we've settled on:** [docs/concepts.md](docs/concepts.md). Read it
  before changing anything a learner sees.
- **How the code fits together:** [docs/architecture.md](docs/architecture.md) maps the systems and
  the seam each one keeps, and links each system's leaf with its invariants (the island, the iPhone
  app, growth, the store and sync, the Zenbu account, visits and reminders, the first run,
  screens). Read it, and the leaf you touch, before changing code. Also
  [docs/character.md](docs/character.md) (how Tomo the blob is drawn, moved and hosted) and
  [docs/stats.md](docs/stats.md) (what the stats screens count and the rules they keep).
- **Language pairs:** [docs/languages.md](docs/languages.md) covers the pack format, the generated
  word levels, and adding a language.
- **Why things are the way they are:** [docs/decisions.md](docs/decisions.md), newest first, and
  [docs/decisions-content.md](docs/decisions-content.md) for what Tomo teaches. Read them before
  reopening a settled question.
- **Checking a change:** [docs/verification.md](docs/verification.md) covers the evidence and the
  self-test; [docs/automated-tests.md](docs/automated-tests.md) the automated checks;
  [docs/debug-flags.md](docs/debug-flags.md) the flags and seeding. Read them first.
- **Running the demo app:** [mac-demo/README.md](mac-demo/README.md) covers running, rebuilding,
  beta builds and icons. The iPhone app: [ios-demo/README.md](ios-demo/README.md).
- **The Coucou fork:** [docs/coucou-fork.md](docs/coucou-fork.md) says what we may ship, which
  Coucou files we changed, and what's switched off. Our design pages are in
  [docs/reference/tomo/](docs/reference/tomo/). Coucou's screens and media (look only, reserved) are
  in the private [tomodachi-reference](https://github.com/serpcompany/tomodachi-reference) repo,
  cloned next to the main checkout.
- **Research:** [docs/research/README.md](docs/research/README.md) holds the evidence behind the
  issues (levels, the data schema, word lists, voices, learning modes, answer checking, AI cost).
- **Beta testers:** [docs/beta-testing.md](docs/beta-testing.md) is what testers are told. Update
  it when something they see changes.
- **Plans, ideas and open questions:**
  [GitHub issues](https://github.com/serpcompany/tomodachi-app/issues), one each, labeled `next`,
  `idea`, `researched` or `question`. `idea` and `question` are what SERP's git workflow calls
  `brainstorm`: not ready to build.
- **The dictionary, Language Reference IDs and the word splitter (Sudachi):**
  `zenbujapanese-monorepo`, cloned next to the main checkout, read-only from here.

## Build and check

```bash
cd mac-demo/NotchBuddy && xcodegen && xcodebuild -scheme NotchBuddy -configuration Debug -derivedDataPath ../build -allowProvisioningUpdates build
mac-demo/scripts/release-beta.sh --owner && mac-demo/run.sh  # rebuild and relaunch the owner's copy
cd TomoCore && swift test    # the shared package and its tests (30 s); iPhone: ios-demo/README.md
node .github/scripts/check-docs.mjs && node .github/scripts/check-swift-text.mjs
scripts/finish-gate.sh    # the finish gate: build, privacy manifest and label, swift test, self-test, repo checks
```

- **Inner loop:** the incremental build (seconds); `xcodegen` only when files were added or
  removed. The finish gate, and the evidence each kind of change needs (a UI change needs the
  snapshot matrix): [docs/verification.md](docs/verification.md). macOS CI runs TomoCore's tests,
  both builds and the iPhone's UI journeys once a PR is ready for review.
- **Test runs never touch the owner's Tomo or screen:** always pass `TOMO_DATA_DIR=<a temp dir>`
  and `TOMO_HEADLESS=1` (invisible, silent, never takes the keyboard), never `pkill` by name, and
  never open Simulator.app (`xcrun simctl` runs headless).
- **Simulators are headless and yours alone:** `ios-demo/scripts/simulator.sh udid` gives each agent
  its own; drive it with `xcrun simctl` and XCUITest, never the iOS Simulator MCP tool (it asks the
  owner's permission for every new simulator), and `simulator.sh delete` it before you hand back.

## Rules

Checks in `.github/scripts/` enforce what they can. These rules need judgment:

- **Docs are maps.** Maps (`AGENTS.md`, `README.md`) point to things. Leaves cover one topic each:
  its purpose, invariants, boundaries and reasons. The code and its comments hold the detail.
  Update a doc when a boundary, an invariant, a term or a decision changes, not for every
  implementation change; the PR description holds the rest. Docs describe what's real, and plans go
  in issues that the docs link to. Sizes and names are checked: split a doc by topic rather than
  squeezing it.
- **Put Tomo's code behind the seams** in [docs/architecture.md](docs/architecture.md), in
  `Tomo*.swift` files, not inside Coucou files. Code that isn't Mac-only goes in the `TomoCore`
  package, so the iPhone app gets it too. If a change has to go into a Coucou file, add the file to
  [docs/coucou-fork.md](docs/coucou-fork.md).
- **Text lives in data.** Tomo's words go in the target pack
  (`TomoCore/Sources/TomoCore/Resources/languages/<id>.json`) and interface text in `ui.<id>.json`
  ([docs/languages.md](docs/languages.md)). A check fails on Japanese in Swift strings. English in
  Swift is just as wrong, but no check catches it.
- **Tomo is always alive.** It's drawn and animated live in code, with no static images or sprite
  sheets. Every new look, state or reaction needs motion, and Tomo never sits frozen.
- **Tomo's card is a fixed grid** (`TomoGrid`, [docs/island.md](docs/island.md)). New UI goes into
  a slot, no row sizes itself, and text that can grow is capped. Help content goes in the panel under the card, never in the card.
- **Coucou's assets are reserved:** its name, the Mochi character and its sounds. Never ship them.
- **Secrets** live in `.env` (gitignored) or the Keychain. Never commit, print or log a key.
- **Don't invest in the offline keyword matcher** (`TomoBrain.offlineReply` and the packs'
  `offlineReplies`). The Zenbu dictionary replaces it.
- **PR titles are the changelog.** Use Conventional Commits (`feat:`, `fix:`, `docs:`…) and
  describe the outcome a user notices.
