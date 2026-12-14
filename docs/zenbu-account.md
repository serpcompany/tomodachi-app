# The Zenbu account

Connecting the learner's Zenbu account, so Tomodachi and the Zenbu app can share what the learner
knows. What a learner sees is in [concepts.md](concepts.md) ("Zenbu account"); the other systems are
mapped in [architecture.md](architecture.md). The plan is
[#290](https://github.com/serpcompany/tomodachi-app/issues/290), the design the owner picked is
[zenbu-account-connect.html](reference/tomo/zenbu-account-connect.html) (C, "Tomo introduces it"),
and Zenbu's side is the account API in `zenbujapanese-monorepo` (`docs/api/account-api.md`).

## How it works

Three files in TomoCore, so both apps get the same account:

- `TomoZenbuAPI.swift`: the service (`TomoZenbuService`, from Info.plist's `TomoZenbuServiceURL`)
  and its routes. Every request says `X-Zenbu-Client: tomodachi` and the learner's language; an
  answer is read by its error code (`{error:{code,message}}`), never its message, and an answer that
  isn't JSON counts as no connection.
- `TomoZenbuAccount.swift`: the account on this device, what the card shows (`Card`), the sign-in
  flow (`Flow`) and what Tomo just reacted to (`Moment`). Its header lists the rules below.
- `TomoZenbuCard.swift`: draws them. The card is the first section of `TomoSettingsScreen`, and
  `tomoZenbuSheets()` adds the sign-in sheet and the sign-out question.

The card has four states: signed out (Tomo asks いっしょに？ and Connect opens the sheet), connected
(the email and when it last checked with Zenbu, "Checked just now": until
[#295](https://github.com/serpcompany/tomodachi-app/issues/295) a sync only asks whether the account
includes it), no sync (the account doesn't include it), and signed out by Zenbu (Sign in again). Tomo's lines are the target pack's `zenbu` block
([languages.md](languages.md)); its reactions (glad, a wink, puzzled, a wave) play on the learner's
own Tomo, drawn live. Once signed in, the account's rows sit under the card: who, how, Sync now
(when sync is included) and Sign out.

Signing in today is an emailed code: the email, then the 6-digit code, then "Signing in…" until
Zenbu has said whether the account includes sync. A wrong code says so and counts; after five, or
when Zenbu stops the code, the code field locks until a new code is sent. An address that signs in
with Google or Apple is told so. Google and Apple themselves are
[#312](https://github.com/serpcompany/tomodachi-app/issues/312); deleting the account is
[#313](https://github.com/serpcompany/tomodachi-app/issues/313).

## Invariants

- **Only while Tomo teaches Japanese** (`TomoZenbuAccount.offered`), the language Zenbu teaches, and
  only in a build with a service. The interface is never the target (#199), so a learner reading
  Tomodachi in Japanese never sees the card.
- **Debug builds use Zenbu's staging service; Release builds have none until 1.2.** 1.1 ships with
  no account ([#290](https://github.com/serpcompany/tomodachi-app/issues/290)), so a Release build
  (TestFlight, the Mac beta, the App Store) shows no card and never asks Zenbu, except a test-only
  TestFlight build from `testflight.sh --zenbu-staging` ([ios-demo/README.md](../ios-demo/README.md));
  [#297](https://github.com/serpcompany/tomodachi-app/issues/297) sets production there. The URL is a
  build setting (`TOMO_ZENBU_SERVICE_URL` in each `project.yml`), written into Info.plist;
  `TomoZenbuAccountTests` reads both Xcode projects, and the self-test checks which one a build has
  (`TomoIdentity`). A Debug build may point elsewhere with the environment.
- **The session token is a secret.** It's kept in the Keychain under `zenbu-session`, in this
  build's own Keychain service (its bundle ID); a run on another data folder (`TOMO_DATA_DIR`) gets
  an item of its own, so it never drops the build's session. Readable after the first unlock and on this device only (on the Mac, in the
  data protection keychain), sent only to `/v1/auth`, and never logged or printed. The 15-minute
  access token it buys stays in memory, used only while its session is the one signed in (one that
  arrives after signing out, or after another account signed in, is dropped), and is asked for again
  a minute before it expires, or once after a 401.
- **What else is kept is apart from Tomo.** `zenbu-account.json` in the data folder says who's
  signed in and the account's sync state. Tomo's store and its iCloud sync never see it.
- **The file and the Keychain agree at launch.** A token with no account is signed out, as below (the
  iPhone keeps the Keychain through a reinstall); an account with no token was signed out by Zenbu.
- **Signing out never waits on the service, and always reaches it.** The device forgets the session
  first. Its token moves to a Keychain item of its own (`zenbu-session-signing-out`, beside the
  session's) until Zenbu answers the sign-out with a 2xx or a 401, sent again at each launch and
  Settings visit, so going offline never leaves the session live at Zenbu for its 60 days. A 401 from `/v1/auth/token` means Zenbu ended the session: signed out here, with the
  card asking to sign in again. Nothing of Tomo's is lost either way.
- **Sync is asked, never timed.** One call to `/v1/sync` after signing in, on Sync now, and when
  Settings shows if the last answer is over 15 minutes old. An answer counts only for the account
  that asked, and a different account signing in starts its own sync state.
- **Nothing is sold.** A 402 `subscription_required` means the account doesn't include sync: the
  card says so plainly, with no price and no link, and Tomodachi carries on. Progress stays in
  iCloud.

## Testing it

The stand-in service (`TomoZenbuStandIn`, Debug only) answers on a host that can't resolve, inside
the app, so a test never reaches Zenbu: `TOMO_ZENBU_STAND_IN` and `TOMO_ZENBU_OPEN`
([debug-flags.md](debug-flags.md)). Its code is 123456. TomoCore's `TomoZenbuAccountTests` replay
recorded answers through it, and the iPhone's journeys sign in with a code and sign out. Signing in
to the real service (staging included) needs a person.

## Planned

Known words in the Zenbu app: [#295](https://github.com/serpcompany/tomodachi-app/issues/295). The
privacy manifest and the App Store's privacy answers for the account:
[#296](https://github.com/serpcompany/tomodachi-app/issues/296).
