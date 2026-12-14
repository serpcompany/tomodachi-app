import Foundation

// MARK: - The Zenbu account's rules, checked (#294)
//
// The rules in TomoZenbuAccount.swift that need no service: how an answer is read, what's kept and how it's made to
// agree with the Keychain at launch, whose sync state it is, what the card shows and Tomo says, when the card is
// offered, what each refusal tells the learner, and that every word of it is in every interface pack. Run by the Mac's
// self-test and by TomoCore's tests (TomoZenbuAccountTests, which also play whole sign-ins against recorded answers).

extension TomoZenbuAccount {
    /// Every interface key the card and its sheets use: each must be in every ui pack.
    nonisolated static let uiKeys = [
        "zenbu.section", "zenbu.card.signedOut.title", "zenbu.card.signedOut.body", "zenbu.card.connect",
        "zenbu.card.connected.title", "zenbu.card.noSync.title", "zenbu.card.noSync.body", "zenbu.card.ended.title",
        "zenbu.card.ended.body", "zenbu.signInAgain", "zenbu.signedInAs", "zenbu.signedInWith", "zenbu.with.email",
        "zenbu.synced.now", "zenbu.synced.minutes", "zenbu.synced.earlier", "zenbu.syncing", "zenbu.syncNow",
        "zenbu.promise", "zenbu.signOut", "zenbu.signOut.more", "zenbu.signOut.title", "zenbu.signOut.body",
        "zenbu.cancel", "zenbu.signIn.title", "zenbu.email.label", "zenbu.email.placeholder", "zenbu.email.send",
        "zenbu.code.title", "zenbu.code.sent", "zenbu.code.label", "zenbu.code.submit", "zenbu.code.resend",
        "zenbu.code.resent", "zenbu.code.otherEmail", "zenbu.signingIn", "zenbu.error.wrongCode",
        "zenbu.error.codeExpired", "zenbu.error.tooManyTries", "zenbu.error.wait", "zenbu.error.badEmail",
        "zenbu.error.offline", "zenbu.error.noEmail", "zenbu.error.otherWay", "zenbu.error.other",
    ]

    public static func selfTest(_ check: (Bool, String) -> Void) {
        answers(check)
        keeping(check)
        showing(check)
        words(check)
    }

    /// The service's answers, read by its rules.
    private static func answers(_ check: (Bool, String) -> Void) {
        let json = Data(#"{"error":{"code":"subscription_required","message":"Sync needs a plan."}}"#.utf8)
        check(TomoZenbuAPI.read(status: 200, body: Data(#"{"success":true}"#.utf8), retryAfter: nil) == nil
              && TomoZenbuAPI.read(status: 402, body: json, retryAfter: nil)
                == .refused(status: 402, code: "subscription_required", retryAfter: nil)
              && TomoZenbuAPI.read(status: 429, body: Data(#"{"error":{}}"#.utf8), retryAfter: " 30")
                == .refused(status: 429, code: "http_429", retryAfter: 30),
              "Zenbu's answers are read by their error code, with Retry-After, never by their message")
        check(TomoZenbuAPI.read(status: 200, body: Data("<html>Just a moment…</html>".utf8), retryAfter: nil) == .unreachable
              && TomoZenbuAPI.read(status: 403, body: Data(), retryAfter: nil) == .unreachable,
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
            ("account_not_linked", 403, "zenbu.error.otherWay"), ("oauth_link_error", 400, "zenbu.error.otherWay"),
            ("invalid_email", 400, "zenbu.error.badEmail"), ("validation_error", 400, "zenbu.error.badEmail"),
            ("http_429", 429, "zenbu.error.wait"), ("internal_error", 500, "zenbu.error.other"),
        ]
        let wrong = refusals.filter {
            message(for: TomoZenbuAPI.Failure.refused(status: $0.1, code: $0.0, retryAfter: nil)) != $0.2
        }
        check(wrong.isEmpty && message(for: TomoZenbuAPI.Failure.unreachable) == "zenbu.error.offline"
              && message(for: TomoZenbuAPI.Failure.missingSessionToken) == "zenbu.error.other",
              "each refusal tells the learner what to do: \(wrong.map(\.0).joined(separator: ", "))")
        check(isEmail("learner@example.com") && isEmail(" a@b.jp ") && !isEmail("learner@example")
              && !isEmail("learner example.com") && !isEmail("@example.com") && !isEmail(""),
              "a code is sent only to something that looks like an email address")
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
            let said = [Card.signedOut, .connected, .noSync, .ended].map { line($0, farewell: false, in: lines).say }
                + [line(.signedOut, farewell: true, in: lines).say]
            check(Set(said).count == 5 && packs == [language]
                  && lang.learners.allSatisfy { ui in [lines.invite, lines.seeYou].allSatisfy { !$0.translation(ui.id).isEmpty } },
                  "Tomo says its own line in each of the card's states, with what it means: \(said.joined(separator: " "))")
        } else {
            check(false, "the pack of the language Zenbu teaches has Tomo's Zenbu lines")
        }
    }
}
