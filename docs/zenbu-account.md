# The Zenbu account

Connecting the learner's Zenbu account, so Tomodachi and the Zenbu app can share what the learner
knows. What a learner sees is in [concepts.md](concepts.md) ("Zenbu account"); the other systems are
mapped in [architecture.md](architecture.md). The plan is
[#290](https://github.com/serpcompany/tomodachi-app/issues/290), the design the owner picked is
[zenbu-account-connect.html](reference/tomo/zenbu-account-connect.html) (C, "Tomo introduces it"),
and Zenbu's side is the account API in `zenbujapanese-monorepo` (`docs/api/account-api.md`).

## How it works

Five files in TomoCore, so both apps get the same account:

- `TomoZenbuAPI.swift`: the service (`TomoZenbuService`, from Info.plist's `TomoZenbuServiceURL`)
  and its routes. Every request says `X-Zenbu-Client: tomodachi` and the learner's language; an
  answer is read by its error code (`{error:{code,message}}`), never its message, and an answer that
  isn't JSON counts as no connection.
- `TomoZenbuAccount.swift`: the account on this device, what the card shows (`Card`), the sign-in
  flow (`Flow`) and what Tomo just reacted to (`Moment`). Its header lists the rules below.
- `TomoZenbuKnown.swift`: the words Tomo knows, marked Known in the account (below), and the
  first-link question. Its header lists the owner's rules.
- `TomoZenbuGoogle.swift`: Google's OAuth for an iOS client, with PKCE and no SDK: the page's
  address, and its return checked and exchanged for Google's ID token.
- `TomoZenbuCard.swift`: draws them. The card is the first section of `TomoSettingsScreen`, and
  `tomoZenbuSheets()` adds the sign-in sheet and the sign-out question. It hands the account the
  system's sheets: `ASWebAuthenticationSession` for Google's page, `ASAuthorizationController` for
  Apple.
- `TomoZenbuDelete.swift`: the sheet's steps only deleting the account has (the question, Apple once
  more, Deleted).

The card has four states: signed out (Tomo asks いっしょに？ and Connect opens the sheet), connected
(the email and when it last synced with Zenbu, "Synced just now"), no sync (the account doesn't include it), and signed out by Zenbu (Sign in again). Tomo's lines are the target pack's `zenbu` block
([languages.md](languages.md)); its reactions (glad, a wink, puzzled, a wave) play on the learner's
own Tomo, drawn live. Once signed in, the account's rows sit under the card: who, how, Sync now
(when sync is included), "Mark Tomo's words as Known…" (after Not now, below), Sign out and Delete
Zenbu account.

The sign-in sheet offers three ways in, in the mockups' order: Apple (or a note in its place),
Google, then an emailed code. Each ends in "Signing in…" until Zenbu has said whether the account
includes sync.

- **Apple** (the iPhone only): Apple's own button, which the system draws in the device's language
  (not always Tomodachi's). Zenbu's nonce (`/v1/auth/sign-in/nonce`), its SHA-256 to Apple,
  then Apple's identity token to `/v1/auth/sign-in/social` with the nonce itself, and the learner's
  name when Apple gives it (the first sign-in only). That name is kept in memory, never on disk,
  with the Apple account it came from, and goes only with that account's token, until someone signs
  in or out, so a refused or interrupted sign-in doesn't lose it. A private
  relay address is the account's email, shown as it is.
- **Google** (iPhone and Mac): Zenbu's nonce, Google's page in the system's web sign-in sheet (PKCE,
  the nonce, a fresh state), its code exchanged for Google's ID token, and that token to Zenbu.
- **An emailed code**: the email, then the 6-digit code. A wrong code says so and counts; after
  five, or when Zenbu stops the code, the code field locks until a new code is sent. An address that
  signs in another way is told so.

Backing out of Apple's or Google's sheet goes back to the sheet without a word; Zenbu refusing says
what to do (try again, an unverified email, sign in another way, or update the app).

## Deleting the account

Delete Zenbu account… ([#313](https://github.com/serpcompany/tomodachi-app/issues/313), App Review
5.1.1(v)) opens the same sheet at a question: what goes (the account and all it synced, in every
Zenbu app), that Tomo isn't part of it, and why it asks for a sign-in. Then a fresh sign-in: the
account's own way first, its address filled in and read-only (a code goes only there), the others
behind "Use another way" (all at once where its own can't be here, as with Apple's note). Then `DELETE /v1/me` with `confirm: true`, which
Zenbu takes only from a sign-in in the last 10 minutes.

- **Another account's sign-in is refused.** Nothing is deleted, its new session is signed out at
  Zenbu, and this device keeps its own. The account's own replaces this device's session, and the
  old token is signed out as a sign-out is.
- **Apple's code.** An account that signs in with Apple needs Apple's authorization code: sent at
  once when the fresh sign-in was Apple's, else Zenbu answers `apple_authorization_needed` and the
  sheet asks for Apple once more. Apple's refusals (`apple_authorization_invalid`,
  `apple_account_mismatch`, `apple_unavailable`) and backing out of Apple's sheet delete nothing and
  say so. Where Apple can't be (a Debug build, the Mac), the sheet says nothing was deleted and where
  to delete the account.
- **Deleted: signed out, Tomo kept.** The session is forgotten and the account's sync state dropped;
  Tomo, still here, says ここに いるよ！. An App Store subscriber is told Apple keeps billing until
  they cancel it in the App Store, with no button or link.
- **A lost answer is asked about.** When the deletion gets no answer, a 2xx that doesn't say
  `deleted`, or a 5xx (Zenbu's API doesn't say a 500 deleted nothing), `/v1/auth/token` settles it:
  a 401 means the account is gone. With no answer to that either, the deletion is unsettled: the
  sheet says it couldn't tell, and `zenbu-account.json` keeps it. It's asked about again before any
  sign-in to delete, before signing out (which stays signed in without an answer), and when Settings
  shows, since signing in to a deleted account's address makes a new account. Any token Zenbu gives
  the session settles it too. `apple_unavailable` and `billing_unavailable` say nothing was deleted.
  Any other refusal deletes nothing and goes back to the question (to signing in again for a stale
  sign-in), saying what went wrong.

## Known words

When a word with a Zenbu ID reaches "knows it" (stage 5, [growth.md](growth.md)), Tomodachi marks it
Known in the learner's Zenbu account ([#295](https://github.com/serpcompany/tomodachi-app/issues/295)):
`knownWord`'s `mark` through `/v1/sync`, naming the word by its dictionary form and reading on
Zenbu's card (`zenbuHeadword`, `zenbuReading`, [languages.md](languages.md)), with the moment as
`stateChangedAt`. A sync reads Zenbu's changes from its cursor first (500 at a time, keeping only
the words Tomodachi teaches), then sends the marks owed (50 at a time). The owner's rules
([#295](https://github.com/serpcompany/tomodachi-app/issues/295#issuecomment-7699057044)):

1. **A word already Known in Zenbu is still introduced**, and its first Win (a right answer that
   counts, as Tomodachi already counts one: after a wrong try or the hint too) takes it to "knows
   it", so its level can still reach its 90% (`TomoProgress.knownInZenbu`).
2. **A word learned on a device that isn't linked still gets marked.** The moment it reached "knows
   it" syncs through iCloud ([store-and-sync.md](store-and-sync.md)), and a linked device marks
   every moment since it linked, wherever it happened.
3. **On first link, the learner is asked**, once Zenbu has been read through, about the words Tomo
   knew before linking that Zenbu doesn't have: Tomo says しってる！ ("I know these!") and the card
   asks "Tomo knows {n} words already", with Mark as Known and Not now. Only a yes marks them, and
   words like them that iCloud brings later. After Not now it comes back only from the account's
   rows. With no word to ask about yet, nothing is kept, so words that arrive later are asked about;
   an unanswered question is asked again when the card shows after a relaunch. The answer is per
   device (each device asks for the words it knew before it linked) and per account: each account
   keeps its own link and answer on the device, through switching accounts.
4. **A word that's Learning in Zenbu stays Learning.** A mark goes only for a word Zenbu doesn't
   have, or has as Unknown since before the moment, at the version last read, so a word the learner
   set in Zenbu meanwhile (on the first-link yes too) comes back as a conflict, and Zenbu's state
   stays.

One mark per moment: once Zenbu answers it (applied, a conflict or a refusal) it's settled, and the
word is marked again only when it reaches "knows it" again (after the learner un-marked it in Zenbu
and it slipped, say). Marks wait in a queue with their mutation IDs, so one sent again after a lost
answer is the same change. A 410 reads everything again; a 400 or 413 halves the batch, and so does
a 500 twice running (it's sent once more first, as it may have applied); a mark refused alone is
held, kept behind the others for the next sync, never dropped; `unknown_entity` waits for the next
sync; a sync makes 16 requests at most (the monorepo's `docs/agents/account-clients.md`).
A word Unknown in Zenbu with no time (`stateChangedAt` null) counts as Unknown since always, and
rounds that share a Zenbu ID know it since the earliest of them now at "knows it" (one there with no
moment makes it an earlier word: asked about, never marked by itself). Each request goes
with the session the sync started with: a sync that outlives its account (a 401's retry too) stops.
It's kept in `zenbu-known.json`: the account synced, with each account's link and answer; words are
never logged, only a refusal's code.

## Invariants

- **Only while Tomo teaches Japanese** (`TomoZenbuAccount.offered`), the language Zenbu teaches, and
  only in a build with a service. The interface is never the target (#199), so a learner reading
  Tomodachi in Japanese never sees the card.
- **Release builds sign in to Zenbu's production service, Debug builds to staging.** A Release
  build (TestFlight, the App Store, the Mac's betas and the owner's copy) uses
  `https://api.zenbujapanese.com` (the iPhone's first with it is 1.2, the first App Store version;
  [#297](https://github.com/serpcompany/tomodachi-app/issues/297)); a Debug build uses staging, so
  a test build never touches a real account. The one exception is a test-only TestFlight build from
  `testflight.sh --zenbu-staging` ([ios-demo/README.md](../ios-demo/README.md)), on staging and
  never for App Review. The URL is a build setting (`TOMO_ZENBU_SERVICE_URL` in each `project.yml`), written into
  Info.plist; `TomoZenbuAccountTests` pins each configuration's value in both Xcode projects,
  `testflight.sh` checks the archive's, and the self-test checks which one a build has
  (`TomoIdentity`). A Debug build may point elsewhere with the environment.
- **Apple's button only where Apple signs in.** Sign in with Apple needs the product's bundle ID
  (`com.zenbujapanese.tomo`, the one Zenbu accepts from Tomodachi) and its entitlement, which
  only the iPhone has (`com.apple.developer.applesignin`). A `.debug` build shows the mockups' note
  in its place, and the Mac, a Developer ID build, its own note until
  [#108](https://github.com/serpcompany/tomodachi-app/issues/108) (`TomoZenbuAccount.Apple`).
- **Each build signs in with Google through its own client.** One Google iOS client per bundle ID,
  Release's and Debug's, both in staging's `GOOGLE_CLIENT_IDS` (production has Release's): the
  build setting `TOMO_GOOGLE_CLIENT_ID` in each `project.yml`, written into Info.plist. Google
  returns only to the client's reversed scheme, which the web sign-in sheet catches, so no URL
  scheme is registered. `TomoZenbuAccountTests` reads both Xcode projects; the self-test checks the
  build has one.
- **A nonce is used once, and an answer belongs to its sheet.** Each sign-in asks Zenbu for a new
  nonce. Only one way in runs at a time, and an answer that comes after the sheet was closed (or
  closed and opened again) is dropped: Google's code isn't exchanged, and nothing reaches Zenbu.
- **The session token is a secret.** It's kept in the Keychain under `zenbu-session`, in this
  build's own Keychain service (its bundle ID); a run on another data folder (`TOMO_DATA_DIR`) gets
  an item of its own, so it never drops the build's session. Readable after the first unlock and on this device only (on the Mac, in the
  data protection keychain), sent only to `/v1/auth`, and never logged or printed. Nor are the nonce,
  Google's code, verifier and tokens, or Apple's token: they live in memory for one sign-in, and
  Apple's authorization code only while deleting. The 15-minute
  access token it buys stays in memory, used only while its session is the one signed in (one that
  arrives after signing out, or after another account signed in, is dropped), and is asked for again
  a minute before it expires, or once after a 401.
- **What else is kept is apart from Tomo.** `zenbu-account.json` in the data folder says who's
  signed in and the account's sync state. Tomo's store and its iCloud sync never see it.
- **The file and the Keychain agree at launch.** A token with no account is signed out, as below (the
  iPhone keeps the Keychain through a reinstall); an account with no token was signed out by Zenbu.
- **Signing out never waits on the service, and always reaches it,** except while a deletion is
  unsettled: then it asks Zenbu first and stays signed in without an answer. The device forgets the
  session first. Its token moves to a Keychain item of its own (`zenbu-session-signing-out`, beside
  the session's) until Zenbu answers the sign-out with a 2xx, or refuses it with a status below 500
  other than 429 (it would refuse it again), sent again at each launch and Settings visit, so going
  offline never leaves the session live at Zenbu for its 60 days. A 401 from `/v1/auth/token` means
  Zenbu ended the session: signed out here, with the card asking to sign in again. Nothing of Tomo's
  is lost either way.
- **Sync is asked, never timed.** A sync after signing in, on Sync now, when Settings shows if the
  last answer is over 15 minutes old, and when a mark is owed: at launch, or when a word reaches
  "knows it" here or arrives from iCloud having reached it. One runs at a time, and one asked
  meanwhile runs after it. An answer counts only for the account that asked, and a different
  account signing in starts its own sync state and Known words. Deleting the account drops its
  Known-words state too: its link, its answer, its queue.
- **Nothing is sold.** A 402 `subscription_required` means the account doesn't include sync: the
  card says so plainly, with no price and no link, and Tomodachi carries on. Progress stays in
  iCloud.
- **What the account keeps is declared.** The app's and the Mac's privacy manifests, and the App
  Store's privacy label, list the five types Zenbu's doc gives for Tomodachi: email, name, user IDs,
  the Known marks, and each session's IP address and user agent
  ([ios-demo/app-store.md](../ios-demo/app-store.md), The privacy label;
  [#296](https://github.com/serpcompany/tomodachi-app/issues/296)). Signed out, nothing is collected.
  Sending Zenbu anything new changes all three, and Zenbu's `app-store-privacy-labels.md` first.

## Testing it

The stand-in service (`TomoZenbuStandIn`, Debug only) answers on a host that can't resolve, inside
the app, so a test never reaches Zenbu: `TOMO_ZENBU_STAND_IN` and `TOMO_ZENBU_OPEN`
([debug-flags.md](debug-flags.md)). Its code is 123456. It stands in for Apple and Google too:
Google's page and token endpoint, and Apple's sheet, each checking what the real one does (the
client and its scheme, PKCE, the nonce in the token), and for Zenbu's deletion (the yes, a fresh
sign-in, Apple's code once). It keeps a Known-words journal (`setWord`, `word`), so a sync's marks,
conflicts and cursor play out as Zenbu's would. TomoCore's `TomoZenbuAccountTests`,
`TomoZenbuKnownTests` (one test per owner rule, each failing without it) and `TomoZenbuDeleteTests`
replay recorded answers through it, and the iPhone's journeys sign in with a code, with Google and
with Apple, and delete an account. Signing in to the real service (staging included), deleting there,
and Google's and Apple's real sheets need a person: Google, and deleting an email-code account, on a
Debug build on staging; Apple on a TestFlight build, either a store build on production or a test build
from `testflight.sh --zenbu-staging` on staging ([ios-demo/README.md](../ios-demo/README.md)). The store builds and the Mac's betas
sign in to production; checking them there end to end, with the owner's own account, is
[#297](https://github.com/serpcompany/tomodachi-app/issues/297)'s.

## Planned

The end-to-end check on production, before 1.2 is submitted:
[#297](https://github.com/serpcompany/tomodachi-app/issues/297).
