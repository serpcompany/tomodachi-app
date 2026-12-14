import Foundation

// MARK: - The Zenbu account's rules, checked (#294)
//
// The rules in TomoZenbuAccount.swift that need no service: how an answer is read, what's kept and how it's made to
// agree with the Keychain at launch, whose sync state it is, what the card shows and Tomo says, when the card is
// offered, where Sign in with Apple is, what Apple and Google are sent, what each refusal tells the learner, and that
// every word of it is in every interface pack. Run by the Mac's
// self-test and by TomoCore's tests (TomoZenbuAccountTests, which also play whole sign-ins against recorded answers).

extension TomoZenbuAccount {
    /// Every interface key the card and its sheets use: each must be in every ui pack.
    nonisolated static let uiKeys = [
        "zenbu.section", "zenbu.card.signedOut.title", "zenbu.card.signedOut.body", "zenbu.card.connect",
        "zenbu.card.connected.title", "zenbu.card.noSync.title", "zenbu.card.noSync.body", "zenbu.card.ended.title",
        "zenbu.card.ended.body", "zenbu.signInAgain", "zenbu.signedInAs", "zenbu.signedInWith", "zenbu.with.email",
        "zenbu.with.apple", "zenbu.with.google",
        "zenbu.synced.now", "zenbu.synced.minutes", "zenbu.synced.earlier", "zenbu.syncing", "zenbu.syncNow",
        "zenbu.promise", "zenbu.signOut", "zenbu.signOut.more", "zenbu.signOut.title", "zenbu.signOut.body",
        "zenbu.cancel", "zenbu.signIn.title", "zenbu.signIn.apple", "zenbu.signIn.google", "zenbu.signIn.or",
        "zenbu.signIn.debugNote", "zenbu.signIn.macNote", "zenbu.email.label", "zenbu.email.placeholder", "zenbu.email.send",
        "zenbu.code.title", "zenbu.code.sent", "zenbu.code.label", "zenbu.code.submit", "zenbu.code.resend",
        "zenbu.code.resent", "zenbu.code.otherEmail", "zenbu.signingIn", "zenbu.error.wrongCode",
        "zenbu.error.codeExpired", "zenbu.error.tooManyTries", "zenbu.error.wait", "zenbu.error.badEmail",
        "zenbu.error.offline", "zenbu.error.noEmail", "zenbu.error.otherWay", "zenbu.error.tryAgain",
        "zenbu.error.unverified", "zenbu.error.update", "zenbu.error.other",
        "zenbu.delete", "zenbu.delete.title", "zenbu.delete.body", "zenbu.delete.keeps", "zenbu.delete.why",
        "zenbu.device.phone", "zenbu.device.mac", "zenbu.delete.go", "zenbu.delete.signIn.title",
        "zenbu.delete.signIn.body", "zenbu.delete.otherWays", "zenbu.delete.otherAccount", "zenbu.delete.apple.title",
        "zenbu.delete.apple.body", "zenbu.delete.apple.cancelled", "zenbu.delete.nothing", "zenbu.delete.unsettled",
        "zenbu.delete.billing", "zenbu.delete.apple.debug",
        "zenbu.delete.apple.mac", "zenbu.close", "zenbu.deleting", "zenbu.deleted.title", "zenbu.deleted.body",
        "zenbu.deleted.appStore", "zenbu.done",
    ]

    public static func selfTest(_ check: (Bool, String) -> Void) {
        answers(check)
        providers(check)
        keeping(check)
        showing(check)
        words(check)
        TomoZenbuKnown.selfTest(check)
    }

    /// The service's answers, read by its rules.
    private static func answers(_ check: (Bool, String) -> Void) {
        let json = Data(#"{"error":{"code":"subscription_required","message":"Sync needs a plan."}}"#.utf8)
        check(TomoZenbuAPI.read(status: 200, body: Data(#"{"success":true}"#.utf8)) == nil
              && TomoZenbuAPI.read(status: 402, body: json) == .refused(status: 402, code: "subscription_required")
              && TomoZenbuAPI.read(status: 429, body: Data(#"{"error":{}}"#.utf8)) == .refused(status: 429, code: "http_429"),
              "Zenbu's answers are read by their error code, never by their message")
        check(TomoZenbuAPI.read(status: 200, body: Data("<html>Just a moment…</html>".utf8)) == .unreachable
              && TomoZenbuAPI.read(status: 403, body: Data()) == .unreachable,
              "an answer that isn't JSON (a challenge page, a proxy) counts as no connection, whatever its status")
        let exp = 1_900_000_000
        let payload = Data(#"{"sub":"u","exp":\#(exp)}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
        check(TomoZenbuAPI.expiry(ofJWT: "e30.\(payload).sig") == Date(timeIntervalSince1970: TimeInterval(exp))
              && TomoZenbuAPI.expiry(ofJWT: "not-a-token") == nil,
              "an access token's expiry is read from its exp")
        check(TomoZenbuService.resolve("https://api-staging.zenbujapanese.com")?.host == "api-staging.zenbujapanese.com"
              && TomoZenbuService.resolve("https://api.zenbujapanese.com/") != nil
              && TomoZenbuService.resolve("https://api.zenbujapanese.com/v1") == nil
              && TomoZenbuService.resolve("ftp://api.zenbujapanese.com") == nil
              && TomoZenbuService.resolve("") == nil && TomoZenbuService.resolve("$(TOMO_ZENBU_SERVICE_URL)") == nil,
              "a service address is http or https, a host and nothing after it; anything else is no service")
        let refusals: [(String, Int, String)] = [
            ("invalid_otp", 400, "zenbu.error.wrongCode"), ("otp_expired", 400, "zenbu.error.codeExpired"),
            ("too_many_attempts", 403, "zenbu.error.tooManyTries"), ("email_unavailable", 503, "zenbu.error.noEmail"),
            ("account_not_linked", 403, "zenbu.error.otherWay"), ("oauth_link_error", 401, "zenbu.error.otherWay"),
            ("invalid_email", 400, "zenbu.error.badEmail"), ("validation_error", 400, "zenbu.error.badEmail"),
            ("http_429", 429, "zenbu.error.wait"), ("internal", 500, "zenbu.error.other"),
            ("unknown_client", 400, "zenbu.error.update"), ("too_many_requests", 429, "zenbu.error.wait"),
        ]
        // Apple's and Google's: a stale nonce or token asks to try again; an app the service doesn't take, to update.
        let social: [(String, Int, String)] = [
            ("invalid_nonce", 401, "zenbu.error.tryAgain"), ("invalid_token", 401, "zenbu.error.tryAgain"),
            ("email_not_verified", 403, "zenbu.error.unverified"), ("client_mismatch", 403, "zenbu.error.update"),
            ("oauth_link_error", 401, "zenbu.error.otherWay"), ("validation_error", 400, "zenbu.error.update"),
            ("nonce_required", 400, "zenbu.error.update"), ("http_429", 429, "zenbu.error.wait"),
            ("provider_not_found", 404, "zenbu.error.otherWay"),
        ]
        let wrong = refusals.filter { message(for: TomoZenbuAPI.Failure.refused(status: $0.1, code: $0.0)) != $0.2 }
            + social.filter { message(for: TomoZenbuAPI.Failure.refused(status: $0.1, code: $0.0), method: .google) != $0.2 }
        check(wrong.isEmpty && message(for: TomoZenbuAPI.Failure.unreachable) == "zenbu.error.offline"
              && message(for: TomoZenbuAPI.Failure.unreadable) == "zenbu.error.other"
              && message(for: TomoZenbuGoogle.Failure.refused("token_exchange_failed"), method: .google) == "zenbu.error.tryAgain"
              && message(for: TomoZenbuAPI.Failure.unreachable, method: .apple) == "zenbu.error.offline",
              "each refusal tells the learner what to do: \(wrong.map(\.0).joined(separator: ", "))")
        check(isEmail("learner@example.com") && isEmail(" a@b.jp ") && !isEmail("learner@example")
              && !isEmail("learner example.com") && !isEmail("@example.com") && !isEmail(""),
              "a code is sent only to something that looks like an email address")
    }

    /// Where Sign in with Apple is, and what Apple and Google are sent: Google's PKCE page, Apple's hashed nonce.
    private static func providers(_ check: (Bool, String) -> Void) {
        #if os(iOS)
        let product = Apple.button
        #else
        let product = Apple.macNote
        #endif
        check(Apple.here(bundleID: "com.zenbujapanese.tomo.debug") == .debugNote
              && Apple.here(bundleID: "com.zenbujapanese.tomo") == product && Apple.release == product,
              "Sign in with Apple's button is only in a build with the product's bundle ID, on the iPhone; the Mac's "
                + "shows its note (\(Apple.release))")
        let google = TomoZenbuGoogle(clientID: "123-abc.apps.googleusercontent.com", session: .shared)
        let attempt = google.attempt(nonce: "n-1")
        let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: attempt.url, resolvingAgainstBaseURL: false)?
            .queryItems ?? []).map { ($0.name, $0.value ?? "") })
        check(google.scheme == "com.googleusercontent.apps.123-abc"
              && query["redirect_uri"] == "com.googleusercontent.apps.123-abc:/oauthredirect"
              && query["code_challenge"] == TomoZenbuGoogle.challenge(for: attempt.verifier)
              && query["code_challenge_method"] == "S256" && query["nonce"] == "n-1" && query["state"] == attempt.state
              && query["scope"] == "openid email" && attempt.verifier.count == 43
              && attempt.state != google.attempt(nonce: "n-1").state,
              "Google's page is asked with PKCE (S256), Zenbu's nonce and a fresh state, back to the client's own scheme")
        // RFC 7636's own example, and SHA-256 of "abc" in hex.
        check(TomoZenbuGoogle.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
                == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
              && hashed("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
              "PKCE's challenge is the verifier's SHA-256 in base64url; Apple gets the nonce's SHA-256 in hex")
        check(TomoZenbuGoogle.clientID("881343714137-x.apps.googleusercontent.com") != nil
              && TomoZenbuGoogle.clientID("") == nil && TomoZenbuGoogle.clientID("$(TOMO_GOOGLE_CLIENT_ID)") == nil,
              "a Google client ID is one, or there's no Google button")
        let full = name(PersonNameComponents(givenName: "Ada", familyName: "Lovelace"))
        check(full == .init(firstName: "Ada", lastName: "Lovelace") && name(nil) == nil
              && name(PersonNameComponents(givenName: " ", familyName: "")) == nil,
              "the learner's name goes to Zenbu only when Apple gave one")
        check(isCancel(CancellationError()) && !isCancel(TomoZenbuAPI.Failure.unreachable),
              "backing out of Apple's or Google's sheet is a cancel, not an error")
    }

    /// What's kept, at launch and as accounts come and go.
    private static func keeping(_ check: (Bool, String) -> Void) {
        let now = Date(timeIntervalSince1970: 1_800_000_000.123_456)
        let you = Saved.Account(userID: "u1", email: "learner@example.com", method: .email)
        var saved = Saved(account: you, ended: false, sync: .init(userID: "u1", included: true, checked: now, synced: now))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tomo-zenbu-\(UUID().uuidString)")
        write(saved, to: dir)
        check(load(from: dir) == saved, "the account and its sync state are kept, apart from Tomo, and read back as written")
        try? FileManager.default.removeItem(at: dir)

        let restored = atLaunch(saved, hasToken: false), reinstalled = atLaunch(Saved(), hasToken: true)
        check(restored.saved.account == nil && restored.saved.ended && !restored.dropToken
              && reinstalled.dropToken && reinstalled.saved == Saved()
              && atLaunch(saved, hasToken: true) == (saved, false),
              "at launch, an account with no token was signed out by Zenbu, and a token with no account is dropped")

        saved.account = nil
        let same = signingIn(saved, user: .init(id: "u1", email: you.email), method: .email)
        let other = signingIn(saved, user: .init(id: "u2", email: "other@example.com"), method: .email)
        check(same.sync == saved.sync && other.sync == .init(userID: "u2") && other.account?.userID == "u2"
              && !signingIn(Saved(ended: true), user: .init(id: "u1", email: you.email), method: .email).ended,
              "signing in again keeps the account's sync state, another account starts its own")

        let asked = Saved(account: you, sync: .init(userID: "u1", included: true, checked: now))
        check(needsCheck(Saved(account: you), now: now) && !needsCheck(asked, now: now.addingTimeInterval(checkAfter))
              && needsCheck(asked, now: now.addingTimeInterval(checkAfter + 1)) && !needsCheck(Saved(), now: now),
              "Settings asks about sync when it never has, or the last answer is over 15 minutes old; never signed out")
    }

    /// What the card shows, what Tomo says, and where the card is offered.
    private static func showing(_ check: (Bool, String) -> Void) {
        let you = Saved.Account(userID: "u1", email: "learner@example.com", method: .email)
        check(card(Saved()) == .signedOut && card(Saved(ended: true)) == .ended && card(Saved(account: you)) == .connected
              && card(Saved(account: you, sync: .init(userID: "u1", included: true))) == .connected
              && card(Saved(account: you, sync: .init(userID: "u1", included: false))) == .noSync,
              "the card: signed out, connected (until Zenbu says sync isn't included), no sync, or signed out by Zenbu")
        let service = URL(string: "https://api.zenbujapanese.com")!
        check(offered(target: "ja", service: service) && !offered(target: "en", service: service)
              && !offered(target: "ja", service: nil),
              "the card shows only while Tomo teaches Japanese, in a build with a service")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let minutes = synced(now.addingTimeInterval(-5 * 60), now: now, learner: "en")
        let earlier = synced(now.addingTimeInterval(-3 * 3600), now: now, learner: "en")
        check(synced(nil, now: now, learner: "en") == nil && synced(now, now: now, learner: "en")?.key == "zenbu.synced.now"
              && minutes?.key == "zenbu.synced.minutes" && minutes?.values["n"] == "5"
              && earlier?.key == "zenbu.synced.earlier" && earlier?.values["when"]?.isEmpty == false,
              "the last sync reads just now, minutes ago, then when: \(earlier?.values["when"] ?? "")")
    }

    /// Tomo's lines and the interface's words, in every pack.
    private static func words(_ check: (Bool, String) -> Void) {
        let lang = TomoLanguages.shared
        let missing = lang.learners.flatMap { ui in uiKeys.filter { ui.strings[$0] == nil }.map { "\(ui.id): \($0)" } }
        check(missing.isEmpty && lang.learners.count > 1,
              "every word of the Zenbu card is in every interface pack: \(missing.joined(separator: ", "))")
        let packs = lang.targets.filter { $0.zenbu != nil }.map(\.id)
        if let lines = lang.targets.first(where: { $0.id == language })?.zenbu {
            let said = [Card.signedOut, .connected, .noSync, .ended].map { line($0, farewell: nil, in: lines).say }
                + [Farewell.signedOut, .deleted].map { line(.signedOut, farewell: $0, in: lines).say }
            let all = [lines.invite, lines.linked, lines.noSync, lines.huh, lines.seeYou, lines.stillHere]
            check(Set(said).count == 6 && packs == [language]
                  && lang.learners.allSatisfy { ui in all.allSatisfy { !$0.translation(ui.id).isEmpty } },
                  "Tomo says its own line in each of the card's states, with what it means: \(said.joined(separator: " "))")
        } else {
            check(false, "the pack of the language Zenbu teaches has Tomo's Zenbu lines")
        }
    }
}
