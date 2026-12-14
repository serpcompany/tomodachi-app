import AuthenticationServices
import XCTest
@testable import TomoCore

// MARK: - Deleting the Zenbu account, against recorded answers (#313)
//
// Whole deletions played against the stand-in service (TomoZenbuStandIn), which checks what Zenbu's `DELETE /v1/me`
// does (the learner's yes, a sign-in from the last 10 minutes, Apple's code for an account that signs in with Apple),
// and against its answers recorded per route in the shapes zenbujapanese-monorepo's docs/api/account-api.md gives:
// each refusal, and an answer lost on the way back. Each test reads back what was sent.

final class TomoZenbuDeleteTests: TomoCheckCase {
    typealias Answer = TomoZenbuStandIn.Answer
    private let sendCode = "POST /v1/auth/email-otp/send-verification-otp"
    private let signIn = "POST /v1/auth/sign-in/email-otp"
    private let nonce = "POST /v1/auth/sign-in/nonce"
    private let social = "POST /v1/auth/sign-in/social"
    private let token = "GET /v1/auth/token"
    private let signOut = "POST /v1/auth/sign-out"
    private let delete = "DELETE /v1/me"
    private var folder: URL!
    private var tokens = TomoZenbuMemoryTokens(), signingOut = TomoZenbuMemoryTokens()

    /// The question first, then a fresh sign-in with an emailed code, then `DELETE /v1/me` with the learner's yes:
    /// signed out here, the earlier session signed out at Zenbu, the sync state gone, and Tomo still here.
    func testDeletingAsksFirstSignsInAgainAndDeletes() async throws {
        let account = signedIn()
        account.askToDelete()
        XCTAssertEqual(account.flow, .init(step: .confirm, email: TomoZenbuStandIn.learner, deletes: true))
        XCTAssertTrue(TomoZenbuStandIn.requests.isEmpty, "the question sends nothing")
        await account.confirmDelete()
        XCTAssertEqual(account.flow?.step, .email)
        XCTAssertEqual(account.flow?.email, TomoZenbuStandIn.learner, "the account's address, filled in")
        await account.sendCode(to: TomoZenbuStandIn.learner)
        XCTAssertEqual(account.flow?.step, .code)
        XCTAssertEqual(account.flow?.deletes, true, "the code step is still deleting's")
        await account.submit(code: TomoZenbuStandIn.code)

        XCTAssertEqual(account.flow?.step, .deleted)
        XCTAssertEqual(account.flow?.appStore, false)
        XCTAssertEqual(account.card, .signedOut)
        XCTAssertNil(account.saved.account)
        XCTAssertNil(account.saved.sync, "the deleted account's sync state goes with it")
        XCTAssertEqual(TomoZenbuAccount.load(from: folder), .init())
        XCTAssertNil(tokens.token)
        XCTAssertNil(signingOut.token, "the earlier session was signed out at Zenbu")
        XCTAssertEqual(account.moment.kind, .farewell, "Tomo waves")

        let sent = TomoZenbuStandIn.requests
        XCTAssertEqual(sent.map(\.route), [sendCode, signIn, token, delete, signOut])
        XCTAssertEqual(sent[3].json as NSDictionary, ["confirm": true], "the yes, and no Apple code")
        let bearer = try XCTUnwrap(sent[3].headers["authorization"])
        XCTAssertEqual(TomoZenbuStandIn.session(ofAccess: String(bearer.dropFirst("Bearer ".count))), "stand-in-session-1",
                       "the fresh session's access token, never a session token")
        XCTAssertEqual(sent[4].headers["authorization"], "Bearer \(TomoZenbuStandIn.seededSession)")

        XCTAssertNil(account.farewell, "Tomo's card line waits behind the sheet")
        account.cancel()   // Done
        XCTAssertNil(account.flow)
        XCTAssertEqual(account.farewell, .deleted)
        let lines = try XCTUnwrap(TomoLanguages.shared.targets.first { $0.id == "ja" }?.zenbu)
        XCTAssertEqual(TomoZenbuAccount.line(account.card, farewell: account.farewell, in: lines).say, lines.stillHere.say)
    }

    /// Deleted, the account's Known-words state goes too (#295): the first-link question, the marks waiting, Zenbu's
    /// words and the file; nothing is marked or asked for it again.
    func testDeletingDropsTheAccountsKnownWords() async throws {
        let account = signedIn()
        let earlier = TomoZenbuKnown.Word(zenbuID: "z-earlier", headword: "h", reading: "r", stage: TomoSRS.knows,
                                          knowsAt: Date(timeIntervalSince1970: 0))
        let later = TomoZenbuKnown.Word(zenbuID: "z-later", headword: "h", reading: "r", stage: TomoSRS.knows,
                                        knowsAt: Date().addingTimeInterval(3600))
        account.known.words = { [earlier, later] }
        let none = Answer(200, #"{"results":[],"changes":[],"cursor":"stand-in-cursor-0","hasMore":false}"#)
        TomoZenbuStandIn.record("POST /v1/sync", none, none)     // the mark waits
        await account.syncNow()
        XCTAssertEqual(account.known.asking, 1)
        XCTAssertEqual(account.known.saved?.queue.count, 1)
        XCTAssertNotNil(TomoZenbuKnown.load(from: folder))

        await signInAgain(account)
        XCTAssertEqual(account.flow?.step, .deleted)
        XCTAssertNil(account.known.saved, "nothing of the account's Known words stays")
        XCTAssertNil(account.known.asking, "nor its question")
        XCTAssertNil(TomoZenbuKnown.load(from: folder))
        XCTAssertFalse(account.known.owes(user: "stand-in-\(TomoZenbuStandIn.learner)"))
    }

    func testAnAppStoreSubscriberIsToldAppleKeepsBilling() async {
        TomoZenbuStandIn.reset(appStore: true)
        let account = signedIn()
        await signInAgain(account)
        XCTAssertEqual(account.flow?.step, .deleted)
        XCTAssertEqual(account.flow?.appStore, true)
    }

    func testCancellingTheQuestionSendsNothing() {
        let account = signedIn()
        account.askToDelete()
        account.cancel()
        XCTAssertNil(account.flow)
        XCTAssertNil(account.farewell)
        XCTAssertEqual(account.card, .connected)
        XCTAssertTrue(TomoZenbuStandIn.requests.isEmpty)
    }

    /// A fresh sign-in into another account (here Apple's, for an account that signs in with a code) deletes nothing:
    /// that account's new session is signed out at Zenbu, and this device keeps its own.
    func testAnotherAccountsSignInIsRefusedAndSignedOut() async {
        let account = signedIn(apple: .button)
        account.askToDelete()
        await account.confirmDelete()
        account.showEveryWay()
        await account.signInWithApple(authorize: TomoZenbuStandIn.apple)
        XCTAssertEqual(account.flow?.step, .email)
        XCTAssertEqual(account.flow?.error, "zenbu.delete.otherAccount")
        XCTAssertEqual(account.flow?.email, TomoZenbuStandIn.learner, "back to the account being deleted")
        XCTAssertEqual(account.saved.account?.email, TomoZenbuStandIn.learner)
        XCTAssertEqual(tokens.token, TomoZenbuStandIn.seededSession)
        XCTAssertNil(signingOut.token)
        let sent = TomoZenbuStandIn.requests
        XCTAssertEqual(sent.map(\.route), [nonce, social, signOut])
        XCTAssertEqual(sent[2].headers["authorization"], "Bearer stand-in-session-1")
    }

    /// While deleting, a code goes only to the account's own address: any other would sign in to another account, or
    /// make one at Zenbu.
    func testDeletingSendsACodeOnlyToTheAccountsOwnAddress() async {
        let account = signedIn()
        account.askToDelete()
        await account.confirmDelete()
        await account.sendCode(to: "other@example.com")
        XCTAssertEqual(account.flow?.step, .email)
        XCTAssertTrue(TomoZenbuStandIn.requests.isEmpty, "another address sends nothing")
        await account.sendCode(to: " Learner@Example.com")
        XCTAssertEqual(account.flow?.step, .code, "the account's own, however it's written")
        XCTAssertEqual(TomoZenbuStandIn.requests.map(\.route), [sendCode])
    }

    /// "Use another email" on the code step goes back to signing in with every way shown.
    func testUseAnotherEmailOffersEveryWay() async {
        let account = signedIn()
        account.askToDelete()
        await account.confirmDelete()
        XCTAssertEqual(account.flow?.everyWay, false, "the account's own way first")
        await account.sendCode(to: TomoZenbuStandIn.learner)
        XCTAssertEqual(account.flow?.step, .code)
        account.useAnotherEmail()
        XCTAssertEqual(account.flow?.step, .email)
        XCTAssertEqual(account.flow?.everyWay, true)
        XCTAssertEqual(account.flow?.deletes, true, "still deleting")
    }

    /// Zenbu wants a sign-in from the last 10 minutes: this one is too old, so nothing was deleted.
    func testAStaleSignInDeletesNothing() async {
        TomoZenbuStandIn.record(delete, TomoZenbuStandIn.refusal(403, "sign_in_again"))
        let account = signedIn()
        await signInAgain(account)
        XCTAssertEqual(account.flow?.step, .email)
        XCTAssertEqual(account.flow?.error, "zenbu.delete.nothing")
        XCTAssertEqual(account.card, .connected)
        XCTAssertEqual(tokens.token, "stand-in-session-1", "signed in with the fresh session")
    }

    /// The session a learner starts with is older than 10 minutes: the stand-in refuses it, as Zenbu does.
    func testTheStandInRefusesASessionThatIsntFresh() async throws {
        let api = TomoZenbuAPI(baseURL: TomoZenbuStandIn.url, language: "en", session: TomoZenbuStandIn.session())
        let access = try await api.accessToken(session: TomoZenbuStandIn.seededSession).token
        do {
            _ = try await api.deleteAccount(access: access, appleCode: nil)
            XCTFail("deleted with a stale sign-in")
        } catch {
            XCTAssertEqual(error as? TomoZenbuAPI.Failure, .refused(status: 403, code: "sign_in_again"))
        }
    }

    /// Signing in again with Apple sends Apple's code with the deletion at once.
    func testAFreshSignInWithAppleSendsApplesCodeAtOnce() async throws {
        TomoZenbuStandIn.reset(seededWithApple: true)
        let account = signedIn(as: TomoZenbuStandIn.relay, method: .apple, apple: .button)
        account.askToDelete()
        await account.confirmDelete()
        await account.signInWithApple(authorize: TomoZenbuStandIn.apple)
        XCTAssertEqual(account.flow?.step, .deleted)
        let sent = TomoZenbuStandIn.requests
        XCTAssertEqual(sent.map(\.route), [nonce, social, token, delete, signOut])
        XCTAssertEqual(sent[3].json as NSDictionary, ["confirm": true, "appleAuthorizationCode": "stand-in-apple-code-1"])
    }

    /// An account that signs in with Apple, signed in again another way: Zenbu asks for Apple, and Apple's sheet's code
    /// deletes it.
    func testZenbuAsksForAppleOnceMore() async throws {
        TomoZenbuStandIn.reset(seededWithApple: true)
        let account = signedIn(as: TomoZenbuStandIn.relay, method: .apple, apple: .button)
        await signInAgain(account, as: TomoZenbuStandIn.relay)
        XCTAssertEqual(account.flow?.step, .apple)
        XCTAssertNil(account.flow?.error)
        XCTAssertEqual(account.card, .connected, "nothing deleted yet")
        await account.deleteWithApple(authorize: TomoZenbuStandIn.apple)
        XCTAssertEqual(account.flow?.step, .deleted)
        let deletes = TomoZenbuStandIn.requests.filter { $0.route == delete }
        XCTAssertEqual(deletes.map { $0.json as NSDictionary },
                       [["confirm": true], ["confirm": true, "appleAuthorizationCode": "stand-in-apple-code-1"]])
    }

    /// Apple's refusals, and backing out of Apple's sheet, delete nothing and stay on Apple's step, saying so.
    func testApplesRefusalsDeleteNothing() async throws {
        TomoZenbuStandIn.reset(seededWithApple: true)
        let account = signedIn(as: TomoZenbuStandIn.relay, method: .apple, apple: .button)
        await signInAgain(account, as: TomoZenbuStandIn.relay)
        XCTAssertEqual(account.flow?.step, .apple)
        let refusals: [(Answer, String)] = [
            (TomoZenbuStandIn.refusal(400, "apple_authorization_invalid"), "zenbu.delete.apple.cancelled"),
            (TomoZenbuStandIn.refusal(400, "apple_account_mismatch"), "zenbu.delete.otherAccount"),
            (TomoZenbuStandIn.refusal(503, "apple_unavailable"), "zenbu.delete.apple.cancelled"),
        ]
        for (answer, message) in refusals {
            TomoZenbuStandIn.record(delete, answer)
            await account.deleteWithApple(authorize: TomoZenbuStandIn.apple)
            XCTAssertEqual(account.flow?.step, .apple)
            XCTAssertEqual(account.flow?.error, message)
            XCTAssertEqual(account.card, .connected)
        }
        await account.deleteWithApple { _ in throw ASAuthorizationError(.canceled) }
        XCTAssertEqual(account.flow?.step, .apple)
        XCTAssertEqual(account.flow?.error, "zenbu.delete.apple.cancelled", "backing out of Apple's sheet says so")
        await account.deleteWithApple { hashed in (try await TomoZenbuStandIn.apple(hashed).token, nil, nil) }
        XCTAssertEqual(account.flow?.error, "zenbu.delete.apple.cancelled", "no code from Apple: nothing sent")
        XCTAssertEqual(TomoZenbuStandIn.requests.filter { $0.route == delete }.count, 4)
        XCTAssertEqual(account.card, .connected)
    }

    /// Where Sign in with Apple can't be (a Debug build, the Mac), Apple's step says nothing was deleted and asks
    /// nothing of Apple; the sheet only closes.
    func testWhereAppleCantBeNothingIsDeleted() async {
        TomoZenbuStandIn.reset(seededWithApple: true)
        let account = signedIn(as: TomoZenbuStandIn.relay, method: .apple, apple: .debugNote)
        await signInAgain(account, as: TomoZenbuStandIn.relay)
        XCTAssertEqual(account.flow?.step, .apple)
        let sent = TomoZenbuStandIn.requests.count
        await account.deleteWithApple(authorize: TomoZenbuStandIn.apple)
        XCTAssertEqual(TomoZenbuStandIn.requests.count, sent, "no Apple here")
        account.cancel()
        XCTAssertNil(account.flow)
        XCTAssertEqual(account.card, .connected)
    }

    /// The answer to the deletion never came: asking for an access token settles it. A 401 means the account is gone.
    func testALostAnswerIsSettledByAskingForAToken() async {
        TomoZenbuStandIn.lose(delete)
        let account = signedIn()
        await signInAgain(account)
        XCTAssertEqual(account.flow?.step, .deleted)
        XCTAssertNil(account.saved.account)
        XCTAssertNil(tokens.token)
        XCTAssertEqual(TomoZenbuStandIn.requests.map(\.route), [sendCode, signIn, token, delete, token, signOut])
    }

    /// A lost answer, and the account is still there: nothing was deleted, and the question says there's no connection.
    func testALostAnswerWithTheAccountStillThereDeletesNothing() async {
        TomoZenbuStandIn.record(delete, Answer.lost)
        let account = signedIn()
        await signInAgain(account)
        XCTAssertEqual(account.flow?.step, .confirm)
        XCTAssertEqual(account.flow?.error, "zenbu.error.offline")
        XCTAssertEqual(account.card, .connected)
        XCTAssertEqual(TomoZenbuStandIn.requests.map(\.route), [sendCode, signIn, token, delete, token, signOut])
    }

    /// The deletion's answer never came, and neither did the check's: the sheet can't tell whether the account went, and
    /// says so. Going on asks Zenbu again before any sign-in: a 401 means it's gone, and no code or sign-in is sent (one
    /// to a deleted account's address would make a new account).
    func testAnUnsettledDeletionIsAskedAboutBeforeSigningInAgain() async {
        TomoZenbuStandIn.lose(delete)
        TomoZenbuStandIn.record(token, Answer.served, Answer.noConnection)
        let account = signedIn()
        await signInAgain(account)
        XCTAssertEqual(account.flow?.step, .confirm)
        XCTAssertEqual(account.flow?.error, "zenbu.delete.unsettled")
        XCTAssertEqual(account.card, .connected)
        XCTAssertEqual(TomoZenbuAccount.load(from: folder).account?.unsettled, true, "remembered")
        let before = TomoZenbuStandIn.requests.count
        await account.confirmDelete()
        XCTAssertEqual(account.flow?.step, .deleted)
        XCTAssertNil(account.saved.account)
        XCTAssertNil(tokens.token)
        XCTAssertEqual(TomoZenbuStandIn.requests.dropFirst(before).map(\.route), [token], "no code, no sign-in")
    }

    /// Unsettled, and the account turns out to be there: nothing was deleted, and signing in again goes on.
    func testAnUnsettledDeletionOfAnAccountStillThereSignsInAgain() async {
        TomoZenbuStandIn.record(delete, Answer.lost)
        TomoZenbuStandIn.record(token, Answer.served, Answer.noConnection)
        let account = signedIn()
        await signInAgain(account)
        XCTAssertEqual(account.flow?.error, "zenbu.delete.unsettled")
        let before = TomoZenbuStandIn.requests.count
        await account.confirmDelete()
        XCTAssertEqual(account.flow?.step, .email)
        XCTAssertNil(account.flow?.error)
        XCTAssertEqual(account.card, .connected)
        XCTAssertNil(TomoZenbuAccount.load(from: folder).account?.unsettled, "settled: nothing was deleted")
        XCTAssertEqual(TomoZenbuStandIn.requests.dropFirst(before).map(\.route), [token])
    }

    /// An unsettled deletion is asked about when Settings shows too: gone, the sheet says the account is deleted.
    func testAnUnsettledDeletionIsSettledWhenSettingsShows() async {
        TomoZenbuStandIn.lose(delete)
        TomoZenbuStandIn.record(token, Answer.served, Answer.noConnection)
        let account = signedIn()
        await signInAgain(account)
        account.cancel()
        let later = make()   // the next launch
        await later.settingsAppeared()
        XCTAssertEqual(later.flow?.step, .deleted)
        XCTAssertEqual(later.card, .signedOut)
        XCTAssertNil(tokens.token)
    }

    /// Signing out while a deletion is unsettled asks Zenbu first. No answer: still connected, nothing signed out
    /// (connecting again after would make a new account), and the sheet says it couldn't tell. Gone: Deleted.
    func testSigningOutWhileUnsettledAsksFirst() async {
        TomoZenbuStandIn.lose(delete)
        TomoZenbuStandIn.record(token, Answer.served, Answer.noConnection, Answer.noConnection)
        let account = signedIn()
        await signInAgain(account)
        account.cancel()
        let before = TomoZenbuStandIn.requests.count
        await account.signOut()
        XCTAssertEqual(account.card, .connected)
        XCTAssertEqual(TomoZenbuAccount.load(from: folder).account?.unsettled, true, "still unsettled")
        XCTAssertEqual(account.flow?.error, "zenbu.delete.unsettled")
        XCTAssertEqual(tokens.token, "stand-in-session-1")
        XCTAssertNil(signingOut.token)
        XCTAssertEqual(TomoZenbuStandIn.requests.dropFirst(before).map(\.route), [token], "no sign-out sent")
        account.cancel()
        await account.signOut()   // Zenbu answers now: the account is gone
        XCTAssertEqual(account.flow?.step, .deleted)
        XCTAssertEqual(account.card, .signedOut)
        XCTAssertEqual(TomoZenbuStandIn.requests.dropFirst(before).map(\.route), [token, token])
    }

    /// Signing out while unsettled, and the account is there: nothing was deleted, and it signs out as ever.
    func testSigningOutWhileUnsettledWithTheAccountThereSignsOut() async {
        TomoZenbuStandIn.record(delete, Answer.lost)
        TomoZenbuStandIn.record(token, Answer.served, Answer.noConnection)
        let account = signedIn()
        await signInAgain(account)
        account.cancel()
        let before = TomoZenbuStandIn.requests.count
        await account.signOut()
        XCTAssertNil(account.flow)
        XCTAssertEqual(account.card, .signedOut)
        XCTAssertEqual(account.farewell, .signedOut)
        XCTAssertEqual(TomoZenbuStandIn.requests.dropFirst(before).map(\.route), [token, signOut])
    }

    /// A sync Zenbu answers settles an unsettled deletion (the account is there), so a later 401 is only Zenbu ending
    /// the session, not the account deleted.
    func testASyncZenbuAnswersSettlesAnUnsettledDeletion() async {
        TomoZenbuStandIn.record(delete, Answer.lost)
        TomoZenbuStandIn.record(token, Answer.served, Answer.noConnection)
        let account = signedIn()
        await signInAgain(account)
        account.cancel()
        await account.syncNow()
        XCTAssertNil(TomoZenbuAccount.load(from: folder).account?.unsettled, "settled: the account is there")
        TomoZenbuStandIn.record("POST /v1/sync", TomoZenbuStandIn.refusal(401, "unauthorized"))
        TomoZenbuStandIn.record(token, TomoZenbuStandIn.refusal(401, "unauthorized"))
        await account.syncNow()
        XCTAssertNil(account.flow, "not Deleted")
        XCTAssertEqual(account.card, .ended)
    }

    /// A 5xx other than the two that say nothing was deleted may come after the account went: it's settled by asking
    /// for an access token too.
    func testA5xxIsSettledByAskingForAToken() async {
        for refusal in [TomoZenbuStandIn.refusal(500, "internal"), TomoZenbuStandIn.refusal(503, "unavailable")] {
            TomoZenbuStandIn.reset()
            TomoZenbuStandIn.record(delete, refusal)
            TomoZenbuStandIn.record(token, Answer.served, TomoZenbuStandIn.refusal(401, "unauthorized"))
            let account = signedIn()
            await signInAgain(account)
            XCTAssertEqual(account.flow?.step, .deleted)
            XCTAssertEqual(TomoZenbuStandIn.requests.map(\.route), [sendCode, signIn, token, delete, token, signOut])
        }
    }

    /// A 2xx that doesn't say `deleted` is settled the way a lost answer is, by asking for an access token.
    func testAnAnswerThatDoesntSayDeletedIsSettledByAskingForAToken() async {
        TomoZenbuStandIn.record(delete, Answer(200, #"{"status":"pending"}"#))
        TomoZenbuStandIn.record(token, Answer.served, TomoZenbuStandIn.refusal(401, "unauthorized"))
        let account = signedIn()
        await signInAgain(account)
        XCTAssertEqual(account.flow?.step, .deleted)
        XCTAssertEqual(TomoZenbuStandIn.requests.map(\.route), [sendCode, signIn, token, delete, token, signOut])
    }

    /// Zenbu ends the session just after the fresh sign-in: signed out here, as anywhere, with nothing sent to delete
    /// and Tomo's data untouched.
    func testZenbuEndingTheSessionMidDeleteSignsOutAndDeletesNothing() async throws {
        TomoZenbuStandIn.record(token, TomoZenbuStandIn.refusal(401, "unauthorized"))
        let account = signedIn()
        let store = folder.appendingPathComponent("learner.sqlite"), tomo = Data("Tomo's progress".utf8)
        try tomo.write(to: store)
        await signInAgain(account)
        XCTAssertNil(account.flow)
        XCTAssertEqual(account.card, .ended)
        XCTAssertFalse(TomoZenbuStandIn.requests.contains { $0.route == delete }, "nothing sent to delete")
        XCTAssertEqual(try Data(contentsOf: store), tomo, "Tomo's data untouched")
        // The account's own files stay as for any session Zenbu ends: its sign-in linked it (zenbu-known.json, #295).
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)),
                       ["learner.sqlite", "zenbu-account.json", "zenbu-known.json"])
    }

    /// No connection before the deletion was sent: nothing to ask about.
    func testNoConnectionBeforeDeletingAsksNothingMore() async {
        TomoZenbuStandIn.record(token, Answer.noConnection)
        let account = signedIn()
        await signInAgain(account)
        XCTAssertEqual(account.flow?.step, .confirm)
        XCTAssertEqual(account.flow?.error, "zenbu.error.offline")
        XCTAssertEqual(TomoZenbuStandIn.requests.map(\.route), [sendCode, signIn, token, signOut])
    }

    /// An access token Zenbu no longer takes is asked for again, once.
    func testAnExpiredAccessTokenIsAskedForAgainOnce() async {
        TomoZenbuStandIn.record(delete, TomoZenbuStandIn.refusal(401, "unauthorized"))
        let account = signedIn()
        await signInAgain(account)
        XCTAssertEqual(account.flow?.step, .deleted)
        XCTAssertEqual(TomoZenbuStandIn.requests.map(\.route), [sendCode, signIn, token, delete, token, delete, signOut])
    }

    /// Anything else deletes nothing and goes back to the question, saying what went wrong. A 500 is asked about
    /// first (the account is there here); a 429 and `billing_unavailable` say nothing was deleted, so nothing is asked.
    func testOtherRefusalsGoBackToTheQuestion() async {
        let account = signedIn()
        let refusals: [(Answer, String, asked: Bool)] = [
            (TomoZenbuStandIn.refusal(429, "too_many_requests"), "zenbu.error.wait", false),
            (TomoZenbuStandIn.refusal(500, "internal"), "zenbu.error.other", true),
            (TomoZenbuStandIn.refusal(503, "billing_unavailable"), "zenbu.delete.billing", false),
        ]
        for (answer, message, asked) in refusals {
            TomoZenbuStandIn.record(delete, answer)
            let before = TomoZenbuStandIn.requests.count
            await signInAgain(account)
            XCTAssertEqual(account.flow?.step, .confirm)
            XCTAssertEqual(account.flow?.error, message)
            XCTAssertEqual(account.card, .connected)
            let after = TomoZenbuStandIn.requests.dropFirst(before).map(\.route)
            XCTAssertEqual(after.drop { $0 != delete }.dropFirst().first == token, asked, message)
        }
    }

    /// Signing in again to delete offers the account's own way first, and the others when asked for, or at once when
    /// its own can't be here.
    func testTheAccountsOwnWayComesFirst() {
        let ways = TomoZenbuAccount.ways
        XCTAssertEqual(ways(.email, .button, true, false).shown, [.email])
        XCTAssertEqual(ways(.email, .button, true, false).more, true)
        XCTAssertEqual(ways(.email, .button, true, true).shown, [.email, .apple, .google])
        XCTAssertEqual(ways(.google, .debugNote, true, false).shown, [.google])
        XCTAssertEqual(ways(.apple, .button, false, false).shown, [.apple])
        XCTAssertEqual(ways(.apple, .debugNote, true, false).shown, [.apple, .google, .email], "Apple's note, then the rest")
        XCTAssertEqual(ways(.apple, .debugNote, true, false).more, false)
        XCTAssertEqual(ways(.google, .button, false, false).shown, [.google, .apple, .email], "no Google client here")
    }

    // MARK: Helpers

    override func setUp() async throws {
        TomoZenbuStandIn.reset()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tomo-zenbu-\(UUID().uuidString)")
        tokens = TomoZenbuMemoryTokens()
        signingOut = TomoZenbuMemoryTokens()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Signed in on this device with the stand-in's starting session, which isn't fresh enough to delete with.
    private func signedIn(as email: String = TomoZenbuStandIn.learner, method: TomoZenbuAccount.Method = .email,
                          apple: TomoZenbuAccount.Apple = .debugNote) -> TomoZenbuAccount {
        let id = "stand-in-\(email)"
        tokens.save(TomoZenbuStandIn.seededSession)
        TomoZenbuAccount.write(.init(account: .init(userID: id, email: email, method: method),
                                     sync: .init(userID: id, included: true, checked: Date())), to: folder)
        return TomoZenbuAccount(service: TomoZenbuStandIn.url, tokens: tokens, signingOut: signingOut,
                                directory: folder, session: TomoZenbuStandIn.session(), google: nil, apple: apple,
                                language: { "en" }, now: Date.init)
    }

    /// This device's account as it is now, as the next launch finds it.
    private func make() -> TomoZenbuAccount {
        TomoZenbuAccount(service: TomoZenbuStandIn.url, tokens: tokens, signingOut: signingOut, directory: folder,
                         session: TomoZenbuStandIn.session(), google: nil, apple: .debugNote, language: { "en" },
                         now: Date.init)
    }

    /// From the question (asked if the sheet isn't open), a fresh sign-in with an emailed code.
    private func signInAgain(_ account: TomoZenbuAccount, as email: String = TomoZenbuStandIn.learner) async {
        if account.flow == nil { account.askToDelete() }
        await account.confirmDelete()
        await account.sendCode(to: email)
        await account.submit(code: TomoZenbuStandIn.code)
    }
}
