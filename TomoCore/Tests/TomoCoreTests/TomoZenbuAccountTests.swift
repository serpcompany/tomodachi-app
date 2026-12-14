import XCTest
@testable import TomoCore

// MARK: - Signing in to Zenbu, against recorded answers (#294)
//
// Whole sign-ins, sign-outs and sync questions, played against the stand-in service (TomoZenbuStandIn), never the real
// one: its own answers, or the service's answers recorded per route in the shapes zenbujapanese-monorepo's
// docs/api/account-api.md gives. Each test reads back what was sent. The rules without a service are the self-test's.

final class TomoZenbuAccountTests: TomoCheckCase {
    typealias Answer = TomoZenbuStandIn.Answer
    private let sendCode = "POST /v1/auth/email-otp/send-verification-otp"
    private let signIn = "POST /v1/auth/sign-in/email-otp"
    private let token = "GET /v1/auth/token"
    private let sync = "POST /v1/sync"
    private let signOut = "POST /v1/auth/sign-out"
    private var folder: URL!

    func testRules() { expect(TomoZenbuAccount.selfTest) }

    // MARK: Which builds have a service

    /// 1.1 ships from main with no account (#290): every Release build, the iPhone's and the Mac's (its beta too), has
    /// no service, so Settings shows no card and nothing asks Zenbu; Debug builds sign in to staging. Read from the Xcode
    /// projects the builds use. #297 sets production in Release for 1.2, and changes this test.
    func testReleaseBuildsOfferNoCardUntilOnePointTwo() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }      // TomoCore/Tests/TomoCoreTests/<this file>
        for project in ["ios-demo/Tomodachi/Tomodachi.xcodeproj", "mac-demo/NotchBuddy/NotchBuddy.xcodeproj"] {
            let text = try String(contentsOf: root.appendingPathComponent("\(project)/project.pbxproj"), encoding: .utf8)
            let services = Self.zenbuServices(in: text)
            XCTAssertEqual(Set(services.keys), ["Debug", "Release"], project)
            for value in services["Release", default: []] {
                let service = TomoZenbuService.resolve(value)
                XCTAssertNil(service, "\(project): a Release build has no Zenbu service until 1.2: \(value)")
                XCTAssertFalse(TomoZenbuAccount.offered(target: TomoZenbuAccount.language, service: service), project)
            }
            for value in services["Debug", default: []] {
                XCTAssertEqual(TomoZenbuService.resolve(value)?.host, "api-staging.zenbujapanese.com", project)
            }
        }
    }

    /// The card shows only while Tomo teaches Japanese, the language Zenbu teaches. The other pack here is Japanese's
    /// with another id, so it has every Zenbu line: the gate, not a missing block, is what hides the card.
    func testTheCardShowsOnlyWhileTomoTeachesJapanese() throws {
        let service = URL(string: "https://api-staging.zenbujapanese.com")!
        let japanese = try XCTUnwrap(TomoLanguages.shared.targets.first { $0.id == "ja" })
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(japanese)) as? [String: Any])
        json["id"] = "en"
        let english = try JSONDecoder().decode(TargetPack.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNotNil(english.zenbu, "the English pack here has Tomo's Zenbu lines")

        XCTAssertNotNil(TomoZenbuAccount.lines(for: japanese, service: service), "teaching Japanese: the card")
        XCTAssertNil(TomoZenbuAccount.lines(for: english, service: service), "teaching English: no card")
        XCTAssertNil(TomoZenbuAccount.lines(for: japanese, service: nil), "no service: no card")
    }

    /// Each build configuration's TOMO_ZENBU_SERVICE_URL in a project.pbxproj, by the configuration's name.
    private static func zenbuServices(in project: String) -> [String: [String]] {
        let block = try! NSRegularExpression(
            pattern: #"isa = XCBuildConfiguration;\s*buildSettings = \{(.*?)\n\t\t\t\};\s*name = (\w+);"#,
            options: [.dotMatchesLineSeparators])
        let setting = try! NSRegularExpression(pattern: #"\bTOMO_ZENBU_SERVICE_URL = ([^;\n]*);"#)
        func text(_ range: NSRange, in s: String) -> String { String(s[Range(range, in: s)!]) }
        var found: [String: [String]] = [:]
        for match in block.matches(in: project, range: NSRange(project.startIndex..., in: project)) {
            let settings = text(match.range(at: 1), in: project), name = text(match.range(at: 2), in: project)
            for value in setting.matches(in: settings, range: NSRange(settings.startIndex..., in: settings)) {
                found[name, default: []].append(text(value.range(at: 1), in: settings)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"")))
            }
        }
        return found
    }

    // MARK: Signing in

    func testAnEmailedCodeSignsInAndAsksOnceAboutSync() async throws {
        let tokens = TomoZenbuMemoryTokens()
        let account = make(tokens: tokens)
        account.connect()
        await account.sendCode(to: " learner@example.com ")
        XCTAssertEqual(account.flow, .init(step: .code, email: "learner@example.com"))
        await account.submit(code: "123 456")

        XCTAssertNil(account.flow, "the sheet closes once signed in")
        XCTAssertEqual(account.card, .connected)
        XCTAssertEqual(account.moment.kind, .linked)
        XCTAssertEqual(account.saved.account, .init(userID: "stand-in-learner@example.com", email: "learner@example.com",
                                                     method: .email))
        XCTAssertEqual(account.saved.sync?.included, true)
        XCTAssertNotNil(account.saved.sync?.synced)
        XCTAssertEqual(tokens.token, "stand-in-session-1", "the session from set-auth-token, not the body's bare token")

        let sent = TomoZenbuStandIn.requests
        XCTAssertEqual(sent.map(route), [sendCode, signIn, token, sync])
        XCTAssertTrue(sent.allSatisfy { $0.headers["x-zenbu-client"] == "tomodachi" && $0.headers["content-language"] == "en" })
        XCTAssertEqual(sent[0].json as NSDictionary, ["email": "learner@example.com", "type": "sign-in"])
        XCTAssertEqual(sent[1].json as NSDictionary, ["email": "learner@example.com", "otp": "123456"])
        XCTAssertNil(sent[0].headers["authorization"])
        XCTAssertNil(sent[1].headers["authorization"])
        XCTAssertEqual(sent[2].headers["authorization"], "Bearer stand-in-session-1", "the session goes to /v1/auth")
        let access = try XCTUnwrap(sent[3].headers["authorization"])
        XCTAssertTrue(access.hasPrefix("Bearer ") && !access.contains("stand-in-session"),
                      "sync gets the access token, never the session")
        XCTAssertEqual(sent[3].json as NSDictionary, ["limit": 1])

        let file = try String(contentsOf: TomoZenbuAccount.file(in: folder), encoding: .utf8)
        XCTAssertFalse(file.contains("stand-in-session"), "the session token is never written to the file")
        XCTAssertEqual(TomoZenbuAccount.load(from: folder), account.saved)
    }

    func testWrongAndExpiredCodesSayWhatToDoAndFiveWrongOnesStop() async {
        TomoZenbuStandIn.record(signIn, TomoZenbuStandIn.refusal(400, "otp_expired"),
                                Answer(429, #"{"error":{"code":"too_many_requests","message":"Slow down."}}"#,
                                       headers: ["Content-Type": "application/json", "Retry-After": "60"]))
        let account = make()
        account.connect()
        await account.sendCode(to: "learner@example.com")
        await account.submit(code: "222222")
        XCTAssertEqual(account.flow?.error, "zenbu.error.codeExpired")
        await account.submit(code: "222222")
        XCTAssertEqual(account.flow?.error, "zenbu.error.wait")
        XCTAssertEqual(account.flow?.tries, 0, "only a wrong code counts as a try")
        for n in 1...4 {
            await account.submit(code: "999999")
            XCTAssertEqual(account.flow?.error, "zenbu.error.wrongCode")
            XCTAssertEqual(account.flow?.tries, n)
        }
        await account.submit(code: "999999")
        XCTAssertEqual(account.flow?.error, "zenbu.error.tooManyTries", "the fifth wrong code asks for a new one")
        XCTAssertEqual(account.flow?.locked, true)
        let asked = TomoZenbuStandIn.requests.count
        await account.submit(code: "123456")
        XCTAssertEqual(TomoZenbuStandIn.requests.count, asked, "a used-up code isn't sent again")

        await account.resend()
        XCTAssertEqual(account.flow, .init(step: .code, email: "learner@example.com", info: "zenbu.code.resent"))
        await account.submit(code: "123456")
        XCTAssertEqual(account.card, .connected, "a new code starts the count again")
    }

    func testTheServiceStoppingTheCodeLocksItAtOnce() async {
        TomoZenbuStandIn.record(signIn, TomoZenbuStandIn.refusal(403, "too_many_attempts"))
        let account = make()
        account.connect()
        await account.sendCode(to: "learner@example.com")
        await account.submit(code: "999999")
        XCTAssertEqual(account.flow?.locked, true)
        XCTAssertEqual(account.flow?.error, "zenbu.error.tooManyTries")
    }

    func testRefusedOrUnreachableEmailsStayOnTheEmailStep() async {
        TomoZenbuStandIn.record(sendCode, TomoZenbuStandIn.refusal(503, "email_unavailable"),
                                Answer(403, "<html>Attention required</html>", headers: ["Content-Type": "text/html"]),
                                TomoZenbuStandIn.refusal(400, "invalid_email"))
        let account = make()
        account.connect()
        for expected in ["zenbu.error.noEmail", "zenbu.error.offline", "zenbu.error.badEmail"] {
            await account.sendCode(to: "learner@example.com")
            XCTAssertEqual(account.flow?.step, .email)
            XCTAssertEqual(account.flow?.error, expected)
            XCTAssertEqual(account.flow?.busy, false)
        }
        await account.sendCode(to: "not an email")
        XCTAssertEqual(TomoZenbuStandIn.requests.count, 3, "nothing is sent for an address that can't be one")
    }

    func testAnEmailWithAnotherWayInIsSentThere() async {
        let account = make()
        account.connect()
        await account.sendCode(to: "linked@example.com")
        await account.submit(code: "123456")
        XCTAssertEqual(account.flow?.step, .code)
        XCTAssertEqual(account.flow?.error, "zenbu.error.otherWay")
        XCTAssertNil(account.saved.account)
    }

    func testAnAccountWithoutSyncSaysSoAndNothingElseChanges() async {
        TomoZenbuStandIn.reset(refusesSync: true)
        let account = make()
        account.connect()
        await account.sendCode(to: "learner@example.com")
        await account.submit(code: "123456")
        XCTAssertNil(account.flow)
        XCTAssertEqual(account.card, .noSync)
        XCTAssertEqual(account.moment.kind, .noSync)
        XCTAssertEqual(account.saved.sync?.included, false)
        XCTAssertNil(account.saved.sync?.synced)
        XCTAssertNotNil(account.saved.account, "still signed in")
    }

    /// The last account had no sync; the next one's first question about sync goes unanswered (the service fails), so
    /// only starting its own sync state keeps the last account's answer off its card.
    func testAnotherAccountStartsItsOwnSyncState() async {
        let last = TomoZenbuAccount.Saved.Sync(userID: "stand-in-learner@example.com", included: false, checked: Date())
        TomoZenbuStandIn.record(sync, TomoZenbuStandIn.refusal(500, "internal"))
        let account = make(saved: .init(sync: last))
        account.connect()
        await account.sendCode(to: "other@example.com")
        await account.submit(code: "123456")
        XCTAssertEqual(TomoZenbuStandIn.requests.map(route).last, sync, "sync was asked, and failed")
        XCTAssertEqual(account.saved.sync, .init(userID: "stand-in-other@example.com"), "not asked yet, as far as it knows")
        XCTAssertEqual(account.card, .connected, "never the last account's no-sync")
        XCTAssertEqual(account.moment.kind, .linked)
    }

    /// The service refuses a sign-in that doesn't name its app (`unknown_client`); the stand-in does too, so every
    /// sign-in here also checks Tomodachi names itself.
    func testASignInThatDoesntNameTheAppIsRefused() async throws {
        var request = URLRequest(url: TomoZenbuStandIn.url.appendingPathComponent("/v1/auth/sign-in/email-otp"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(#"{"email":"learner@example.com","otp":"123456"}"#.utf8)
        let (data, response) = try await TomoZenbuStandIn.session().data(for: request)
        let failure = TomoZenbuAPI.read(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data)
        XCTAssertEqual(failure, .refused(status: 400, code: "unknown_client"))
        XCTAssertEqual(failure.map(TomoZenbuAccount.message(for:)), "zenbu.error.other", "a sign-in this app can't make")
    }

    // MARK: Sync, tokens, and the session ending

    func testAnExpiredAccessTokenIsAskedForAgainOnce() async {
        TomoZenbuStandIn.record(sync, TomoZenbuStandIn.refusal(401, "unauthorized"))
        let account = signedIn()
        await account.syncNow()
        XCTAssertEqual(TomoZenbuStandIn.requests.map(route), [token, sync, token, sync])
        XCTAssertEqual(account.saved.sync?.included, true)
        XCTAssertEqual(account.card, .connected)
    }

    /// One clock for both sides: the stand-in gives a token that expires 15 minutes after its time, and the account
    /// reads the same time. A whole second, so the token's `exp` (whole seconds) is exactly 15 minutes on.
    func testAnAccessTokenIsKeptUntilAMinuteBeforeItExpires() async {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var now = start
        TomoZenbuStandIn.clock = start
        let account = signedIn(now: { now })
        await account.syncNow()
        await account.syncNow()
        XCTAssertEqual(TomoZenbuStandIn.requests.map(route), [token, sync, sync])
        now = start.addingTimeInterval(15 * 60 - 61)
        await account.syncNow()
        XCTAssertEqual(TomoZenbuStandIn.requests.map(route), [token, sync, sync, sync], "61 s left: the same one")
        now = start.addingTimeInterval(15 * 60 - 59)
        await account.syncNow()
        XCTAssertEqual(TomoZenbuStandIn.requests.map(route), [token, sync, sync, sync, token, sync], "59 s left: a new one")
    }

    func testAnAccessTokenThatArrivesAfterSigningOutIsNeverUsed() async throws {
        let account = signedIn(checked: nil)
        TomoZenbuStandIn.hold(token)
        let asking = Task { await account.syncNow() }
        try await waitFor(token)
        await account.signOut()
        let signedOutAt = TomoZenbuStandIn.requests.count
        TomoZenbuStandIn.release(token)
        await asking.value

        let after = TomoZenbuStandIn.requests.dropFirst(signedOutAt)
        XCTAssertFalse(after.contains { route($0) == sync }, "no sync after signing out: \(after.map(route))")
        XCTAssertEqual(account.card, .signedOut)
        XCTAssertNil(account.saved.sync?.checked, "the dropped answer changes nothing")
    }

    func testAnAccessTokenForTheLastAccountIsNeverUsedForTheNextOne() async throws {
        let account = signedIn(checked: nil)
        TomoZenbuStandIn.hold(token)
        let asking = Task { await account.syncNow() }
        try await waitFor(token)
        await account.signOut()
        account.connect()
        await account.sendCode(to: "other@example.com")
        await account.submit(code: "123456")
        XCTAssertEqual(account.saved.account?.email, "other@example.com")
        TomoZenbuStandIn.release(token)
        await asking.value

        let before = TomoZenbuStandIn.requests.count
        await account.syncNow()
        let sent = Array(TomoZenbuStandIn.requests.dropFirst(before))
        XCTAssertEqual(sent.map(route), [token, sync], "the next account asks for its own access token")
        XCTAssertEqual(sent.first?.headers["authorization"], "Bearer stand-in-session-1")
        for request in TomoZenbuStandIn.requests where route(request) == sync {
            let access = String(request.headers["authorization"]?.dropFirst("Bearer ".count) ?? "")
            XCTAssertEqual(TomoZenbuStandIn.session(ofAccess: access), "stand-in-session-1",
                           "every sync is the signed-in account's, never the last one's")
        }
        XCTAssertEqual(account.saved.sync?.userID, "stand-in-other@example.com")
        XCTAssertEqual(account.saved.sync?.included, true)
    }

    func testZenbuEndingTheSessionSignsOutHere() async {
        TomoZenbuStandIn.record(token, TomoZenbuStandIn.refusal(401, "sign_in_again"))
        let tokens = TomoZenbuMemoryTokens()
        let account = signedIn(tokens: tokens)
        let sync = account.saved.sync
        await account.syncNow()
        XCTAssertEqual(account.card, .ended)
        XCTAssertEqual(account.moment.kind, .ended)
        XCTAssertNil(account.saved.account)
        XCTAssertNil(tokens.token)
        XCTAssertEqual(account.saved.sync, sync, "the account's sync state is kept for when it signs in again")
        XCTAssertEqual(TomoZenbuAccount.load(from: folder).ended, true)
    }

    /// No network at all: the load fails before any answer (URLError), not a page that isn't JSON.
    func testNoConnectionSaysSoAndChangesNothing() async {
        TomoZenbuStandIn.reset(offline: true)
        let signingIn = make()
        signingIn.connect()
        await signingIn.sendCode(to: "learner@example.com")
        XCTAssertEqual(signingIn.flow?.step, .email)
        XCTAssertEqual(signingIn.flow?.error, "zenbu.error.offline")
        XCTAssertEqual(signingIn.flow?.busy, false)

        let old = Date().addingTimeInterval(-3600)
        let account = signedIn(included: false, checked: old)
        let before = account.saved
        await account.syncNow()
        XCTAssertEqual(account.saved, before)
        XCTAssertEqual(account.card, .noSync)
        XCTAssertEqual(TomoZenbuStandIn.requests.map(route), [sendCode, token], "both were tried")
    }

    func testSettingsAsksAboutSyncOnlyWhenTheAnswerIsOld() async {
        var now = Date()
        let account = signedIn(checked: now, now: { now })
        await account.settingsAppeared()
        XCTAssertTrue(TomoZenbuStandIn.requests.isEmpty)
        now = now.addingTimeInterval(16 * 60)
        await account.settingsAppeared()
        XCTAssertEqual(TomoZenbuStandIn.requests.map(route), [token, sync])
    }

    // MARK: Signing out, and launch

    func testSigningOutForgetsTheSessionHereEvenWithNoConnection() async throws {
        TomoZenbuStandIn.record(signOut, Answer(502, "Bad gateway", headers: ["Content-Type": "text/plain"]))
        let tokens = TomoZenbuMemoryTokens()
        let account = signedIn(tokens: tokens)
        let sync = try XCTUnwrap(account.saved.sync)
        account.confirmingSignOut = true
        await account.signOut()
        XCTAssertEqual(account.saved.sync, sync, "the account's sync state is kept for when it signs in again")
        XCTAssertEqual(TomoZenbuAccount.load(from: folder).sync, sync, "in the file too")
        XCTAssertFalse(account.confirmingSignOut)
        XCTAssertEqual(account.card, .signedOut)
        XCTAssertTrue(account.farewell, "Tomo says see you")
        XCTAssertEqual(account.moment.kind, .farewell)
        XCTAssertNil(tokens.token)
        XCTAssertNil(TomoZenbuAccount.load(from: folder).account)
        let sent = TomoZenbuStandIn.requests
        XCTAssertEqual(sent.map(route), [signOut])
        XCTAssertEqual(sent.first?.headers["authorization"], "Bearer \(TomoZenbuStandIn.seededSession)")
        account.settingsLeft()
        XCTAssertFalse(account.farewell)
    }

    func testLaunchMakesTheFileAndTheKeychainAgree() {
        let you = TomoZenbuAccount.Saved.Account(userID: "u1", email: "learner@example.com", method: .email)
        let restored = make(saved: .init(account: you))
        XCTAssertEqual(restored.card, .ended, "an account with no token (a restored backup) was signed out")
        XCTAssertEqual(TomoZenbuAccount.load(from: folder).ended, true)

        try? FileManager.default.removeItem(at: folder)
        let tokens = TomoZenbuMemoryTokens("left-from-before"), signingOut = TomoZenbuMemoryTokens()
        let reinstalled = make(tokens: tokens, signingOut: signingOut)
        XCTAssertEqual(reinstalled.card, .signedOut)
        XCTAssertNil(tokens.token, "a token with no account (a reinstall) isn't used")
        XCTAssertEqual(signingOut.token, "left-from-before", "it's signed out at Zenbu instead of just dropped")
        XCTAssertTrue(TomoZenbuStandIn.requests.isEmpty, "nothing is sent before launch asks")
    }

    /// Two sign-outs Zenbu didn't hear: the second doesn't push out the first.
    func testEverySignOutZenbuDidntHearIsKept() async throws {
        // Offline for both sign-outs: the second also tries the first again (three tries).
        TomoZenbuStandIn.record(signOut, Answer.noConnection, Answer.noConnection, Answer.noConnection)
        let signingOut = TomoZenbuMemoryTokens()
        let account = signedIn(signingOut: signingOut)
        await account.signOut()
        account.connect()
        await account.sendCode(to: "other@example.com")
        await account.submit(code: TomoZenbuStandIn.code)
        XCTAssertEqual(account.card, .connected)
        await account.signOut()
        let waiting = try XCTUnwrap(signingOut.token).split(separator: "\n").map(String.init)
        XCTAssertEqual(waiting.count, 2, "both sessions wait to be signed out")
        XCTAssertEqual(waiting.first, TomoZenbuStandIn.seededSession)

        await account.finishSigningOut()
        XCTAssertNil(signingOut.token, "online: both let go")
        let bearers = TomoZenbuStandIn.requests.filter { route($0) == signOut }.map { $0.headers["authorization"] }
        XCTAssertEqual(bearers.count, 5)
        XCTAssertEqual(Set(bearers.suffix(2)), Set(waiting.map { "Bearer \($0)" }))
    }

    /// A token left from before (a reinstall), and one Zenbu already ended (401): both are let go once Zenbu answers.
    func testALeftoverTokenIsSignedOutAtZenbuAtLaunch() async {
        TomoZenbuStandIn.record(signOut, Answer.noConnection, TomoZenbuStandIn.refusal(401, "unauthorized"))
        let tokens = TomoZenbuMemoryTokens("left-from-before"), signingOut = TomoZenbuMemoryTokens()
        await make(tokens: tokens, signingOut: signingOut).finishSigningOut()
        XCTAssertEqual(signingOut.token, "left-from-before", "offline at launch: kept")
        await make(tokens: tokens, signingOut: signingOut).finishSigningOut()
        XCTAssertNil(signingOut.token, "a 401 means the session is over at Zenbu: let go")
        XCTAssertEqual(TomoZenbuStandIn.requests.map(route), [signOut, signOut])
        XCTAssertEqual(Set(TomoZenbuStandIn.requests.map { $0.headers["authorization"] }), ["Bearer left-from-before"])
    }

    /// Signing out with no connection signs out here at once, and Zenbu hears it later: at a Settings visit or the next
    /// launch, until it answers. Nothing more is sent after that.
    func testASignOutZenbuDidntHearIsSentAgainUntilItIs() async {
        TomoZenbuStandIn.record(signOut, Answer.noConnection, TomoZenbuStandIn.refusal(500, "internal"))
        let tokens = TomoZenbuMemoryTokens(), signingOut = TomoZenbuMemoryTokens()
        let account = signedIn(tokens: tokens, signingOut: signingOut)
        await account.signOut()
        XCTAssertEqual(account.card, .signedOut, "signed out here at once")
        XCTAssertNil(tokens.token)
        XCTAssertEqual(signingOut.token, TomoZenbuStandIn.seededSession, "offline: kept to tell Zenbu later")

        await account.settingsAppeared()
        XCTAssertEqual(signingOut.token, TomoZenbuStandIn.seededSession, "Zenbu failed (500): still kept")

        let next = make(tokens: tokens, signingOut: signingOut)    // the next launch, online
        XCTAssertEqual(next.card, .signedOut)
        await next.finishSigningOut()
        XCTAssertNil(signingOut.token, "Zenbu heard it: let go")
        await next.settingsAppeared()
        let sent = TomoZenbuStandIn.requests
        XCTAssertEqual(sent.map(route), [signOut, signOut, signOut], "three tries, then nothing more")
        XCTAssertEqual(Set(sent.map { $0.headers["authorization"] }), ["Bearer \(TomoZenbuStandIn.seededSession)"])
    }

    /// A run on another data folder (TOMO_DATA_DIR, as every agent's run has) never drops the app's own session: each
    /// folder's token is its own Keychain item. The Keychain here is a stand-in keyed the same way (`swift test` has no
    /// data protection keychain).
    func testATokenSavedForOneDataFolderSurvivesARunOnAnother() {
        var keychain: [String: TomoZenbuMemoryTokens] = [:]
        func item(_ key: String) -> TomoZenbuMemoryTokens {
            if let tokens = keychain[key] { return tokens }
            keychain[key] = TomoZenbuMemoryTokens()
            return keychain[key]!
        }
        let appFolder: URL = folder, runFolder = folder.appendingPathExtension("run")
        defer { try? FileManager.default.removeItem(at: runFolder) }
        XCTAssertEqual(TomoZenbuKeychainTokens.key(for: appFolder, appFolder: appFolder), "zenbu-session",
                       "the app's own folder keeps the item it always had")
        let you = TomoZenbuAccount.Saved.Account(userID: "u1", email: "learner@example.com", method: .email)
        TomoZenbuAccount.write(.init(account: you), to: appFolder)
        let owners = item(TomoZenbuKeychainTokens.key(for: appFolder, appFolder: appFolder))
        owners.save("the-owners-session")

        let runKey = TomoZenbuKeychainTokens.key(for: runFolder, appFolder: appFolder)
        let run = TomoZenbuAccount(service: TomoZenbuStandIn.url, tokens: item(runKey),
                                   signingOut: item(runKey + "-signing-out"),
                                   directory: runFolder, session: TomoZenbuStandIn.session(), language: { "en" })
        XCTAssertEqual(run.card, .signedOut, "the run's own folder has nobody signed in")
        XCTAssertEqual(owners.token, "the-owners-session", "and the app's session is still there")
        XCTAssertNil(item("zenbu-session-signing-out").token, "and isn't on its way to being signed out")
        let back = TomoZenbuAccount(service: TomoZenbuStandIn.url, tokens: owners,
                                    signingOut: item("zenbu-session-signing-out"), directory: appFolder,
                                    session: TomoZenbuStandIn.session(), language: { "en" })
        XCTAssertEqual(back.card, .connected)
    }

    func testTheFileKeepsEveryDateToTheLastBit() {
        // Seconds since 1970 can't hold this one exactly; the account compares what it holds with what it reads back.
        let when = Date(timeIntervalSinceReferenceDate: 819_000_000.00146377)
        let you = TomoZenbuAccount.Saved.Account(userID: "u1", email: "learner@example.com", method: .email)
        let saved = TomoZenbuAccount.Saved(account: you, sync: .init(userID: "u1", included: true, checked: when, synced: when))
        TomoZenbuAccount.write(saved, to: folder)
        XCTAssertEqual(TomoZenbuAccount.load(from: folder), saved)
    }

    func testTheSignInSheetCancelsExceptWhileChecking() async {
        let account = make()
        account.connect()
        account.cancel()
        XCTAssertNil(account.flow)
        account.connect()
        await account.sendCode(to: "learner@example.com")
        account.useAnotherEmail()
        XCTAssertEqual(account.flow, .init(step: .email, email: "learner@example.com"))
    }

    // MARK: Helpers

    override func setUp() async throws {
        TomoZenbuStandIn.reset()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tomo-zenbu-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func route(_ r: TomoZenbuStandIn.Request) -> String { "\(r.method) \(r.path)" }

    /// Waits until a request for the route has reached the stand-in.
    private func waitFor(_ wanted: String) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !TomoZenbuStandIn.requests.contains(where: { route($0) == wanted }) {
            guard Date() < deadline else { return XCTFail("\(wanted) never came") }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    private func make(tokens: TomoZenbuMemoryTokens = .init(), signingOut: TomoZenbuMemoryTokens = .init(),
                      saved: TomoZenbuAccount.Saved? = nil, now: @escaping () -> Date = Date.init) -> TomoZenbuAccount {
        if let saved { TomoZenbuAccount.write(saved, to: folder) }
        return TomoZenbuAccount(service: TomoZenbuStandIn.url, tokens: tokens, signingOut: signingOut,
                                directory: folder, session: TomoZenbuStandIn.session(), language: { "en" }, now: now)
    }

    /// Signed in with an emailed code as learner@example.com, with a session the stand-in knows.
    private func signedIn(tokens: TomoZenbuMemoryTokens = .init(), signingOut: TomoZenbuMemoryTokens = .init(),
                          included: Bool? = true, checked: Date? = Date(),
                          now: @escaping () -> Date = Date.init) -> TomoZenbuAccount {
        let id = "stand-in-learner@example.com"
        tokens.save(TomoZenbuStandIn.seededSession)
        return make(tokens: tokens, signingOut: signingOut, saved: .init(account: .init(userID: id, email: "learner@example.com", method: .email),
                                                 sync: .init(userID: id, included: included, checked: checked)),
                    now: now)
    }
}
