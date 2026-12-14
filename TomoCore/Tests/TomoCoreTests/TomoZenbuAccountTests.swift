import AuthenticationServices
import XCTest
@testable import TomoCore

// MARK: - Signing in to Zenbu, against recorded answers (#294)
//
// Whole sign-ins, sign-outs and sync questions, played against the stand-in service (TomoZenbuStandIn), never the real
// one: its own answers, or the service's answers recorded per route in the shapes zenbujapanese-monorepo's
// docs/api/account-api.md gives. Apple and Google are stood in too (#312): Google's page and token endpoint, and Apple's
// sheet. Each test reads back what was sent. The rules without a service are the self-test's.

final class TomoZenbuAccountTests: TomoCheckCase {
    typealias Answer = TomoZenbuStandIn.Answer
    private let sendCode = "POST /v1/auth/email-otp/send-verification-otp"
    private let signIn = "POST /v1/auth/sign-in/email-otp"
    private let token = "GET /v1/auth/token"
    private let sync = "POST /v1/sync"
    private let signOut = "POST /v1/auth/sign-out"
    private let nonce = "POST /v1/auth/sign-in/nonce"
    private let social = "POST /v1/auth/sign-in/social"
    private let googlePage = "GET accounts.google.com/o/oauth2/v2/auth"
    private let googleTokens = "POST oauth2.googleapis.com/token"
    private var folder: URL!

    func testRules() { expect(TomoZenbuAccount.selfTest) }

    // MARK: Which builds have a service

    /// 1.2 connects Tomodachi to Zenbu (#297): every Release build, the iPhone's and the Mac's (TestFlight, the App
    /// Store, the Mac's betas and the owner's copy), names Zenbu's production service, so Settings shows the card while
    /// Tomo teaches Japanese; Debug builds name staging, so a test build never touches a real account. Read from the
    /// Xcode projects the builds use, each value exactly, and from the Info.plist that carries it into the build.
    func testReleaseBuildsSignInToProductionAndDebugBuildsToStaging() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }      // TomoCore/Tests/TomoCoreTests/<this file>
        let expected = ["Release": "https://api.zenbujapanese.com", "Debug": "https://api-staging.zenbujapanese.com"]
        for project in ["ios-demo/Tomodachi/Tomodachi.xcodeproj", "mac-demo/NotchBuddy/NotchBuddy.xcodeproj"] {
            let text = try String(contentsOf: root.appendingPathComponent("\(project)/project.pbxproj"), encoding: .utf8)
            let services = Self.settings("TOMO_ZENBU_SERVICE_URL", in: text)
            XCTAssertEqual(Set(services.keys), Set(expected.keys), project)
            for (config, values) in services {
                XCTAssertEqual(values, [expected[config]!], "\(project) \(config)")
                let service = values.first.flatMap(TomoZenbuService.resolve)
                XCTAssertEqual(service?.absoluteString, expected[config], "\(project) \(config): a service address")
                XCTAssertTrue(TomoZenbuAccount.offered(target: TomoZenbuAccount.language, service: service),
                              "\(project) \(config): the card shows while Tomo teaches Japanese")
            }
        }
        for plist in ["ios-demo/Tomodachi/Resources/Info.plist", "mac-demo/NotchBuddy/Resources/Info.plist"] {
            let text = try String(contentsOf: root.appendingPathComponent(plist), encoding: .utf8)
            XCTAssertTrue(text.contains("<key>TomoZenbuServiceURL</key>\n\t<string>$(TOMO_ZENBU_SERVICE_URL)</string>"),
                          plist)
        }
    }

    /// Each build signs in with Google through the iOS client made for its bundle ID (#312): Release's for
    /// com.zenbujapanese.tomo (TestFlight, the App Store, the Mac's betas), Debug's for com.zenbujapanese.tomo.debug.
    /// Google sends its answer only to the client's own reversed scheme, so a swap would leave Google's page with
    /// nowhere to return. Both are in staging's GOOGLE_CLIENT_IDS; production has Release's.
    func testEachBuildSignsInWithGoogleThroughItsOwnClient() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let clients = ["Release": "881343714137-e3ggiiqdj0j5en40ji1bvpq2stube59a.apps.googleusercontent.com",
                       "Debug": "881343714137-gmkckq19nej506255caomlkuhvj2r6ki.apps.googleusercontent.com"]
        for project in ["ios-demo/Tomodachi/Tomodachi.xcodeproj", "mac-demo/NotchBuddy/NotchBuddy.xcodeproj"] {
            let text = try String(contentsOf: root.appendingPathComponent("\(project)/project.pbxproj"), encoding: .utf8)
            let found = Self.settings("TOMO_GOOGLE_CLIENT_ID", in: text)
            XCTAssertEqual(Set(found.keys), ["Debug", "Release"], project)
            for (config, values) in found {
                XCTAssertEqual(Set(values), [clients[config]!], "\(project) \(config)")
                XCTAssertNotNil(values.first.flatMap(TomoZenbuGoogle.clientID), "\(project) \(config)")
            }
        }
        let plists = ["ios-demo/Tomodachi/Resources/Info.plist", "mac-demo/NotchBuddy/Resources/Info.plist"]
        for plist in plists {
            let text = try String(contentsOf: root.appendingPathComponent(plist), encoding: .utf8)
            XCTAssertTrue(text.contains("<key>TomoGoogleClientID</key>\n\t<string>$(TOMO_GOOGLE_CLIENT_ID)</string>"), plist)
        }
        let sign = TomoZenbuGoogle(clientID: clients["Debug"]!, session: .shared)
        XCTAssertEqual(sign.redirect, "com.googleusercontent.apps.881343714137-gmkckq19nej506255caomlkuhvj2r6ki:/oauthredirect")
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

    /// Each build configuration's value of a build setting in a project.pbxproj, by the configuration's name.
    private static func settings(_ name: String, in project: String) -> [String: [String]] {
        let block = try! NSRegularExpression(
            pattern: #"isa = XCBuildConfiguration;\s*buildSettings = \{(.*?)\n\t\t\t\};\s*name = (\w+);"#,
            options: [.dotMatchesLineSeparators])
        let setting = try! NSRegularExpression(pattern: #"\b"# + name + #" = ([^;\n]*);"#)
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
        XCTAssertEqual(sent[3].json as NSDictionary, ["limit": 500])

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
    /// sign-in here also checks Tomodachi names itself. A build the service doesn't know asks for an update.
    func testASignInThatDoesntNameTheAppIsRefused() async throws {
        for (path, body) in [("/v1/auth/sign-in/email-otp", #"{"email":"learner@example.com","otp":"123456"}"#),
                             ("/v1/auth/sign-in/social", #"{"provider":"google","idToken":{"token":"t","nonce":"n"}}"#)] {
            var request = URLRequest(url: TomoZenbuStandIn.url.appendingPathComponent(path))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(body.utf8)
            let (data, response) = try await TomoZenbuStandIn.session().data(for: request)
            let failure = TomoZenbuAPI.read(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data)
            XCTAssertEqual(failure, .refused(status: 400, code: "unknown_client"), path)
            XCTAssertEqual(failure.map { TomoZenbuAccount.message(for: $0) }, "zenbu.error.update", path)
        }
    }

    // MARK: Signing in with Google and Apple (#312)

    /// Google: Zenbu's nonce, Google's page with PKCE, the code exchanged with its verifier, and Google's ID token to
    /// Zenbu with the same nonce. The stand-in's Google checks each against the last, as Google and Zenbu do.
    func testGoogleSignsInWithZenbusNonceAndPKCE() async throws {
        let tokens = TomoZenbuMemoryTokens()
        let account = make(tokens: tokens, google: TomoZenbuStandIn.googleClient)
        account.connect()
        await account.signInWithGoogle { page, scheme in
            XCTAssertEqual(account.flow?.waiting, .google, "the sheet waits for Google")
            XCTAssertEqual(account.flow?.step, .email)
            return try await TomoZenbuStandIn.google(page, scheme)
        }

        XCTAssertNil(account.flow, "the sheet closes once signed in")
        XCTAssertEqual(account.card, .connected)
        XCTAssertEqual(account.moment.kind, .linked)
        XCTAssertEqual(account.saved.account, .init(userID: "stand-in-learner@example.com", email: "learner@example.com",
                                                     method: .google))
        XCTAssertEqual(tokens.token, "stand-in-session-1")

        let sent = TomoZenbuStandIn.requests
        XCTAssertEqual(sent.map(route), [nonce, googlePage, googleTokens, social, token, sync])
        XCTAssertEqual(sent[0].json as NSDictionary, [:])
        XCTAssertEqual(sent[0].headers["x-zenbu-client"], "tomodachi")
        let page = sent[1].query
        XCTAssertEqual(page["client_id"], TomoZenbuStandIn.googleClient)
        XCTAssertEqual(page["redirect_uri"], "com.googleusercontent.apps.000000000000-standin:/oauthredirect")
        XCTAssertEqual(page["nonce"], "stand-in-nonce-1", "Google puts Zenbu's nonce in its token")
        XCTAssertEqual(page["code_challenge_method"], "S256")
        XCTAssertEqual(page["scope"], "openid email")
        let form = sent[2].form
        XCTAssertEqual(form["code"], "stand-in-google-code-1")
        XCTAssertEqual(form["grant_type"], "authorization_code")
        XCTAssertEqual(form["redirect_uri"], page["redirect_uri"])
        XCTAssertEqual(TomoZenbuGoogle.challenge(for: try XCTUnwrap(form["code_verifier"])), page["code_challenge"])
        XCTAssertNil(sent[2].headers["x-zenbu-client"], "Google hears nothing of Zenbu's")
        XCTAssertNil(sent[2].headers["authorization"])
        let id = try XCTUnwrap(sent[3].json["idToken"] as? [String: Any])
        XCTAssertEqual(sent[3].json["provider"] as? String, "google")
        XCTAssertEqual(id["nonce"] as? String, "stand-in-nonce-1")
        XCTAssertEqual(TomoZenbuStandIn.claims(of: try XCTUnwrap(id["token"] as? String))["nonce"] as? String,
                       "stand-in-nonce-1", "Google's own ID token goes to Zenbu")
        XCTAssertNil(id["user"], "Google sends no name")
        XCTAssertEqual(sent[3].headers["x-zenbu-client"], "tomodachi")
        XCTAssertEqual(sent[3].headers["content-language"], "en")
        XCTAssertNil(sent[3].headers["authorization"])

        let file = try String(contentsOf: TomoZenbuAccount.file(in: folder), encoding: .utf8)
        XCTAssertFalse(file.contains("stand-in-session") || file.contains("stand-in-nonce"), "no token or nonce in the file")
    }

    /// Apple: Apple gets the nonce's SHA-256, Zenbu the nonce itself, and the learner's name when Apple gives one (its
    /// first sign-in only).
    func testAppleGetsTheNoncesHashAndZenbuGetsTheNameOnlyWhenAppleGivesIt() async throws {
        let account = make(apple: .button)
        var asked: [String] = []
        account.connect()
        await account.signInWithApple { hashed in
            asked.append(hashed)
            XCTAssertEqual(account.flow?.waiting, .apple)
            return try await TomoZenbuStandIn.apple(hashed)
        }
        XCTAssertEqual(account.card, .connected)
        XCTAssertEqual(account.saved.account?.email, TomoZenbuStandIn.relay, "a private relay address, shown as it is")
        XCTAssertEqual(account.saved.account?.method, .apple)
        XCTAssertEqual(asked, [TomoZenbuAccount.hashed("stand-in-nonce-1")])
        var sent = TomoZenbuStandIn.requests
        XCTAssertEqual(sent.map(route), [nonce, social, token, sync])
        var id = try XCTUnwrap(sent[1].json["idToken"] as? [String: Any])
        XCTAssertEqual(sent[1].json["provider"] as? String, "apple")
        XCTAssertEqual(id["nonce"] as? String, "stand-in-nonce-1", "Zenbu gets the nonce, not its hash")
        XCTAssertEqual(id["user"] as? NSDictionary, ["name": ["firstName": "Stand-in", "lastName": "Learner"]])

        await account.signOut()
        TomoZenbuStandIn.reset()
        account.connect()
        await account.signInWithApple { hashed in (try await TomoZenbuStandIn.apple(hashed).token, nil, nil) }
        XCTAssertEqual(account.card, .connected)
        sent = TomoZenbuStandIn.requests
        id = try XCTUnwrap(sent.first { route($0) == social }?.json["idToken"] as? [String: Any])
        XCTAssertNil(id["user"], "no name when Apple gives none")
    }

    /// Apple gives the name only the first time: when Zenbu refuses that sign-in, or the sheet closes as Apple answers,
    /// the next try still sends it, and once Zenbu has it, it's sent no more.
    func testApplesNameOutlivesASignInZenbuRefusedOrASheetClosed() async throws {
        let name: NSDictionary = ["name": ["firstName": "Stand-in", "lastName": "Learner"]]
        func users() -> [NSDictionary?] {
            TomoZenbuStandIn.requests.filter { route($0) == social }.map {
                ($0.json["idToken"] as? [String: Any])?["user"] as? NSDictionary
            }
        }
        let account = make(apple: .button)
        let nameless: TomoZenbuAccount.Authorize = { hashed in (try await TomoZenbuStandIn.apple(hashed).token, nil, nil) }

        TomoZenbuStandIn.record(social, TomoZenbuStandIn.refusal(500, "internal"))
        account.connect()
        await account.signInWithApple(authorize: TomoZenbuStandIn.apple)
        XCTAssertEqual(account.flow, .init(error: "zenbu.error.other"))
        await account.signInWithApple(authorize: nameless)
        XCTAssertEqual(account.card, .connected)
        XCTAssertEqual(users(), [name, name], "the try after a refusal still carries the name Apple gave")

        await account.signOut()
        TomoZenbuStandIn.reset()
        account.connect()
        await account.signInWithApple(authorize: nameless)
        XCTAssertEqual(users(), [nil], "Zenbu has the name: it isn't sent again")

        await account.signOut()
        TomoZenbuStandIn.reset()
        account.connect()
        await account.signInWithApple { hashed in
            account.cancel()
            return try await TomoZenbuStandIn.apple(hashed)
        }
        XCTAssertNil(account.flow, "an answer for a closed sheet is dropped")
        account.connect()
        await account.signInWithApple(authorize: nameless)
        XCTAssertEqual(account.card, .connected)
        XCTAssertEqual(users(), [name], "but the name it gave is kept for the next try")
    }

    /// The name kept from a refused sign-in belongs to the Apple account that gave it: another Apple account signing in
    /// next on the same device never gets it.
    func testApplesKeptNameGoesOnlyWithTheAppleAccountThatGaveIt() async throws {
        TomoZenbuStandIn.record(social, TomoZenbuStandIn.refusal(500, "internal"))
        let account = make(apple: .button)
        account.connect()
        await account.signInWithApple(authorize: TomoZenbuStandIn.apple)
        XCTAssertEqual(account.flow, .init(error: "zenbu.error.other"))
        await account.signInWithApple { hashed in
            (TomoZenbuStandIn.idToken(issuer: "https://appleid.apple.com", audience: "com.zenbujapanese.tomo",
                                      email: "someone-else@privaterelay.appleid.com", nonce: hashed), nil, nil)
        }
        XCTAssertEqual(account.card, .connected)
        let users = TomoZenbuStandIn.requests.filter { route($0) == social }.map {
            ($0.json["idToken"] as? [String: Any])?["user"] as? NSDictionary
        }
        XCTAssertEqual(users.count, 2)
        XCTAssertNil(users.last ?? nil, "another Apple account's sign-in carries no one else's name")
    }

    /// Sign in with Apple's button is the iPhone's, in a build with the product's bundle ID; the Mac's (Developer ID)
    /// shows its note, and a Debug build its own.
    func testApplesButtonIsOnlyOnTheIPhonesProductBuild() {
        #if os(iOS)
        XCTAssertEqual(TomoZenbuAccount.Apple.release, .button)
        #else
        XCTAssertEqual(TomoZenbuAccount.Apple.release, .macNote)
        #endif
        XCTAssertEqual(TomoZenbuAccount.Apple.here(bundleID: "com.zenbujapanese.tomo"), .release)
        XCTAssertEqual(TomoZenbuAccount.Apple.here(bundleID: "com.zenbujapanese.tomo.debug"), .debugNote)
    }

    /// A token for the raw nonce (Apple's would have its hash) is refused, as Zenbu refuses it.
    func testAnAppleTokenForTheWrongNonceIsRefused() async {
        let account = make(apple: .button)
        account.connect()
        await account.signInWithApple { _ in
            (TomoZenbuStandIn.idToken(issuer: "https://appleid.apple.com", audience: "com.zenbujapanese.tomo",
                                      email: TomoZenbuStandIn.relay, nonce: "stand-in-nonce-1"), nil, nil)
        }
        XCTAssertEqual(account.flow, .init(error: "zenbu.error.tryAgain"))
        XCTAssertNil(account.saved.account)
    }

    /// Zenbu refusing the token: each says what to do, back on the email step, and the next try asks for a new nonce.
    func testRefusedSocialSignInsSayWhatToDo() async {
        TomoZenbuStandIn.record(social, TomoZenbuStandIn.refusal(401, "invalid_nonce"),
                                TomoZenbuStandIn.refusal(401, "invalid_token"),
                                TomoZenbuStandIn.refusal(403, "email_not_verified"),
                                TomoZenbuStandIn.refusal(403, "client_mismatch"),
                                TomoZenbuStandIn.refusal(401, "oauth_link_error"),
                                TomoZenbuStandIn.refusal(400, "nonce_required"))
        let account = make(google: TomoZenbuStandIn.googleClient)
        account.connect()
        for expected in ["zenbu.error.tryAgain", "zenbu.error.tryAgain", "zenbu.error.unverified", "zenbu.error.update",
                         "zenbu.error.otherWay", "zenbu.error.update"] {
            await account.signInWithGoogle(browser: TomoZenbuStandIn.google)
            XCTAssertEqual(account.flow, .init(error: expected))
        }
        XCTAssertNil(account.saved.account)
        let nonces = TomoZenbuStandIn.requests.filter { route($0) == social }.compactMap {
            ($0.json["idToken"] as? [String: Any])?["nonce"] as? String
        }
        XCTAssertEqual(nonces, (1...6).map { "stand-in-nonce-\($0)" }, "a nonce is used once")
        await account.signInWithGoogle(browser: TomoZenbuStandIn.google)
        XCTAssertEqual(account.card, .connected, "the stand-in's own answer signs in")
    }

    /// Google's page or its token endpoint refusing asks to try again, and nothing reaches Zenbu's sign-in.
    func testGoogleRefusingAsksToTryAgain() async throws {
        TomoZenbuStandIn.record(googleTokens, Answer(400, #"{"error":"invalid_grant"}"#))
        let account = make(google: TomoZenbuStandIn.googleClient)
        account.connect()
        await account.signInWithGoogle(browser: TomoZenbuStandIn.google)
        XCTAssertEqual(account.flow, .init(error: "zenbu.error.tryAgain"), "the code wasn't exchanged")

        await account.signInWithGoogle { page, scheme in
            let given = try await TomoZenbuStandIn.google(page, scheme)
            var back = try XCTUnwrap(URLComponents(url: given, resolvingAgainstBaseURL: false))
            back.queryItems = back.queryItems?.map { $0.name == "state" ? URLQueryItem(name: "state", value: "other") : $0 }
            return try XCTUnwrap(back.url)
        }
        XCTAssertEqual(account.flow, .init(error: "zenbu.error.tryAgain"), "a return for another attempt")

        await account.signInWithGoogle { _, scheme in
            try XCTUnwrap(URL(string: scheme + ":/oauthredirect?error=server_error"))
        }
        XCTAssertEqual(account.flow, .init(error: "zenbu.error.tryAgain"), "Google's page refused")

        XCTAssertEqual(TomoZenbuStandIn.requests.map(route).filter { $0 == googleTokens }.count, 1,
                       "only a return for this attempt is exchanged")
        XCTAssertFalse(TomoZenbuStandIn.requests.map(route).contains(social))
    }

    /// Backing out of Apple's sheet, Google's web sheet or Google's page goes back to the email step without a word.
    func testBackingOutOfAppleOrGoogleSaysNothing() async throws {
        let account = make(google: TomoZenbuStandIn.googleClient, apple: .button)
        account.connect()
        await account.signInWithApple { _ in throw ASAuthorizationError(.canceled) }
        XCTAssertEqual(account.flow, .init())
        await account.signInWithGoogle { _, _ in throw ASWebAuthenticationSessionError(.canceledLogin) }
        XCTAssertEqual(account.flow, .init())
        await account.signInWithGoogle { page, scheme in
            let state = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }
            return try XCTUnwrap(URL(string: scheme + ":/oauthredirect?error=access_denied&state=\(state?.value ?? "")"))
        }
        XCTAssertEqual(account.flow, .init(), "Google's own Cancel")
        await account.signInWithApple { _ in throw ASAuthorizationError(.failed) }
        XCTAssertEqual(account.flow, .init(error: "zenbu.error.tryAgain"), "Apple failing isn't backing out")
        XCTAssertFalse(TomoZenbuStandIn.requests.map(route).contains(social))
    }

    func testNoConnectionStopsAppleAndGoogleBeforeTheirSheets() async {
        TomoZenbuStandIn.reset(offline: true)
        let account = make(google: TomoZenbuStandIn.googleClient, apple: .button)
        account.connect()
        await account.signInWithGoogle { _, _ in XCTFail("no sheet without Zenbu's nonce"); throw CancellationError() }
        XCTAssertEqual(account.flow, .init(error: "zenbu.error.offline"))
        await account.signInWithApple { _ in XCTFail("no sheet without Zenbu's nonce"); throw CancellationError() }
        XCTAssertEqual(account.flow, .init(error: "zenbu.error.offline"))
        XCTAssertEqual(TomoZenbuStandIn.requests.map(route), [nonce, nonce])
    }

    /// The sheet closed (or closed and opened again) while Google's or Apple's was up: their answer is dropped, Google's
    /// code is never exchanged, and nothing reaches Zenbu's sign-in.
    func testAnAnswerForAClosedSheetIsDropped() async throws {
        let account = make(google: TomoZenbuStandIn.googleClient, apple: .button)
        account.connect()
        await account.signInWithGoogle { page, scheme in
            account.cancel()
            return try await TomoZenbuStandIn.google(page, scheme)
        }
        XCTAssertNil(account.flow)
        account.connect()
        await account.signInWithGoogle { page, scheme in
            account.cancel()
            account.connect()
            return try await TomoZenbuStandIn.google(page, scheme)
        }
        XCTAssertEqual(account.flow, .init(), "the new sheet starts clean")
        await account.signInWithApple { hashed in
            account.cancel()
            return try await TomoZenbuStandIn.apple(hashed)
        }
        XCTAssertNil(account.flow)
        XCTAssertNil(account.saved.account)
        let routes = TomoZenbuStandIn.requests.map(route)
        XCTAssertFalse(routes.contains(googleTokens) || routes.contains(social), "\(routes)")
    }

    /// One sign-in at a time: while Google's sheet is up, the email and Apple start nothing.
    func testWhileOneProviderIsOutNothingElseStarts() async {
        let account = make(google: TomoZenbuStandIn.googleClient, apple: .button)
        account.connect()
        await account.signInWithGoogle { page, scheme in
            await account.sendCode(to: "learner@example.com")
            await account.signInWithApple { _ in XCTFail("Apple started meanwhile"); throw CancellationError() }
            await account.signInWithGoogle { _, _ in XCTFail("Google started twice"); throw CancellationError() }
            return try await TomoZenbuStandIn.google(page, scheme)
        }
        XCTAssertEqual(account.card, .connected)
        XCTAssertFalse(TomoZenbuStandIn.requests.map(route).contains(sendCode))
        XCTAssertEqual(TomoZenbuStandIn.requests.filter { route($0) == nonce }.count, 1)
    }

    /// No button, no sign-in: Apple's needs its button (a .debug build and the Mac show a note), Google's a client ID.
    func testAProviderThisBuildDoesntOfferStartsNothing() async {
        for apple in [TomoZenbuAccount.Apple.debugNote, .macNote] {
            let account = make(apple: apple)
            account.connect()
            await account.signInWithApple { _ in XCTFail("Apple without its button"); throw CancellationError() }
            await account.signInWithGoogle { _, _ in XCTFail("Google without a client"); throw CancellationError() }
            XCTAssertEqual(account.flow, .init())
        }
        XCTAssertTrue(TomoZenbuStandIn.requests.isEmpty)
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
        let before = TomoZenbuStandIn.requests.count
        TomoZenbuStandIn.release(token)
        await asking.value                       // the sign-in's own sync waits for the dropped one, then runs (#295)

        await account.syncNow()
        let sent = Array(TomoZenbuStandIn.requests.dropFirst(before))
        XCTAssertEqual(sent.map(route), [token, sync, sync], "the next account asks for its own access token")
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
        XCTAssertEqual(account.farewell, .signedOut, "Tomo says see you")
        XCTAssertEqual(account.moment.kind, .farewell)
        XCTAssertNil(tokens.token)
        XCTAssertNil(TomoZenbuAccount.load(from: folder).account)
        let sent = TomoZenbuStandIn.requests
        XCTAssertEqual(sent.map(route), [signOut])
        XCTAssertEqual(sent.first?.headers["authorization"], "Bearer \(TomoZenbuStandIn.seededSession)")
        account.settingsLeft()
        XCTAssertNil(account.farewell)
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

    /// Zenbu refusing a sign-out with a status below 500 (other than 429) won't take it later either: let go. A 429 or a
    /// 5xx may pass later: kept.
    func testARefusedSignOutIsLetGoUnlessItMayPassLater() async {
        TomoZenbuStandIn.record(signOut, TomoZenbuStandIn.refusal(429, "too_many_requests"),
                                TomoZenbuStandIn.refusal(503, "unavailable"), TomoZenbuStandIn.refusal(400, "unknown_client"),
                                TomoZenbuStandIn.refusal(403, "forbidden"), TomoZenbuStandIn.refusal(500, "internal"),
                                TomoZenbuStandIn.refusal(499, "http_499"))
        let signingOut = TomoZenbuMemoryTokens()
        for (left, kept) in [("left-1", true), ("left-1", true), ("left-1", false), ("left-2", false), ("left-3", true),
                             ("left-3", false)] {
            if signingOut.token == nil { signingOut.save(left) }
            await make(signingOut: signingOut).finishSigningOut()
            XCTAssertEqual(signingOut.token != nil, kept, left)
        }
        XCTAssertEqual(TomoZenbuStandIn.requests.map(route), Array(repeating: signOut, count: 6))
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

    private func route(_ r: TomoZenbuStandIn.Request) -> String { r.route }

    /// Waits until a request for the route has reached the stand-in.
    private func waitFor(_ wanted: String) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !TomoZenbuStandIn.requests.contains(where: { route($0) == wanted }) {
            guard Date() < deadline else { return XCTFail("\(wanted) never came") }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    /// An account on the stand-in. No Google client and Apple's note unless a test gives them.
    private func make(tokens: TomoZenbuMemoryTokens = .init(), signingOut: TomoZenbuMemoryTokens = .init(),
                      saved: TomoZenbuAccount.Saved? = nil, google: String? = nil,
                      apple: TomoZenbuAccount.Apple = .debugNote,
                      now: @escaping () -> Date = Date.init) -> TomoZenbuAccount {
        if let saved { TomoZenbuAccount.write(saved, to: folder) }
        return TomoZenbuAccount(service: TomoZenbuStandIn.url, tokens: tokens, signingOut: signingOut,
                                directory: folder, session: TomoZenbuStandIn.session(), google: google, apple: apple,
                                language: { "en" }, now: now)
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
