import Foundation

// MARK: - Zenbu's account service: where it is, and what Tomodachi asks it (#294)
//
// The learner's Zenbu account lives on Zenbu's service (zenbujapanese-monorepo, docs/agents/account-clients.md and
// docs/api/account-api.md there). Tomodachi is one of its clients, `tomodachi`: every request says so in
// `X-Zenbu-Client`, and asks for emails in the learner's language (`Content-Language`). This file only asks and reads
// answers; what the learner sees and keeps is TomoZenbuAccount's.
//
// Answers are read by the service's rules: a JSON body is the answer (`{ "error": { "code", "message" } }` when it's
// refused, and the code is what counts, never the message); anything that isn't JSON (Cloudflare's challenge page, a
// proxy's error) counts as no connection, like a request that never arrived. The session token goes only to
// `/v1/auth`; the 15-minute access token it buys goes to everything else.

/// Where Zenbu's service is: Info.plist's `TomoZenbuServiceURL`, from the build setting `TOMO_ZENBU_SERVICE_URL`
/// (both project.yml files): staging in Debug builds, and none in Release until 1.2 (#297 sets production), so a Release
/// build shows no card and never asks Zenbu (1.1 ships with no account, #290). A Debug build can point elsewhere with
/// TOMO_ZENBU_SERVICE_URL in its environment, and runs against the stand-in (TomoZenbuStandIn) with TOMO_ZENBU_STAND_IN.
public enum TomoZenbuService {
    /// This build's service, or nil when it has none (`swift test`, whose bundle is the test runner's): then Settings
    /// shows no Zenbu card.
    public static var url: URL? {
        #if DEBUG
        if TomoZenbuStandIn.isOn { return TomoZenbuStandIn.url }
        if let text = ProcessInfo.processInfo.environment["TOMO_ZENBU_SERVICE_URL"] { return resolve(text) }
        #endif
        return built
    }

    /// The service this build was made for, from its Info.plist alone (TomoIdentity's self-test checks it).
    public static var built: URL? { resolve(Bundle.main.object(forInfoDictionaryKey: "TomoZenbuServiceURL") as? String) }

    /// This build's Google client ID, for signing in with Google (#312): Info.plist's `TomoGoogleClientID`, from the
    /// build setting `TOMO_GOOGLE_CLIENT_ID` (both project.yml files), one iOS client per bundle ID, Release's and
    /// Debug's, each listed in the service's `GOOGLE_CLIENT_IDS`. Nil without one (`swift test`): no Google button.
    public static var googleClientID: String? {
        TomoZenbuGoogle.clientID(Bundle.main.object(forInfoDictionaryKey: "TomoGoogleClientID") as? String)
    }

    /// A service address: http or https with a host, and nothing after it (the routes add their own path).
    public static func resolve(_ text: String?) -> URL? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty, url.path.isEmpty || url.path == "/" else { return nil }
        return url
    }
}

/// One request to the service and its answer, read by the rules above.
public struct TomoZenbuAPI: Sendable {
    public let baseURL: URL
    let session: URLSession
    /// The learner's language, for Zenbu's emails ("en", "ja").
    let language: String

    /// Why a request didn't get the answer it asked for.
    public enum Failure: Error, Equatable, Sendable {
        /// No answer, or one that isn't JSON: the network, or something in front of the service.
        case unreachable
        /// The service said no: its status, and its `error.code` (or "http_<status>" without one).
        case refused(status: Int, code: String)
        /// JSON, but not the answer's shape (a sign-in with no session token in `set-auth-token` too).
        case unreadable
    }

    /// Who signed in: the sign-in answer's `user`. Tomodachi asks for no `profile` scope, so this is the only place it
    /// learns the address it shows, and the ID that tells one account from another.
    public struct User: Codable, Equatable, Sendable {
        public let id: String
        public let email: String
    }

    /// Who gave the token a social sign-in sends.
    public enum Provider: String, Codable, Sendable { case apple, google }

    /// The learner's name, which Apple gives only on their first sign-in to the app: it names a new account.
    public struct Name: Codable, Equatable, Sendable {
        public var firstName: String?
        public var lastName: String?
        public init(firstName: String?, lastName: String?) {
            self.firstName = firstName
            self.lastName = lastName
        }
    }

    public init(baseURL: URL, language: String, session: URLSession? = nil) {
        self.baseURL = baseURL
        self.language = language
        self.session = session ?? Self.session()
    }

    /// No cookies and no cache: the service is reached with tokens only, and nothing it says is kept by the system.
    /// The stand-in, when it's on, answers in this process (TomoZenbuStandIn).
    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        #if DEBUG
        if TomoZenbuStandIn.isOn { config.protocolClasses = [TomoZenbuStandIn.self] + (config.protocolClasses ?? []) }
        #endif
        return URLSession(configuration: config)
    }

    // MARK: The routes

    /// Asks Zenbu to email a sign-in code. The answer is the same whether or not the address has an account.
    public func sendCode(email: String) async throws {
        _ = try await send("POST", "/v1/auth/email-otp/send-verification-otp", body: ["email": email, "type": "sign-in"])
    }

    /// Signs in with the emailed code: the session token (from `set-auth-token`) and who signed in.
    public func signIn(email: String, code: String) async throws -> (session: String, user: User) {
        try Self.signedIn(try await send("POST", "/v1/auth/sign-in/email-otp", body: ["email": email, "otp": code]))
    }

    /// A nonce for one sign-in with Apple or Google: it goes to the provider (Apple's hashed), then back to Zenbu with
    /// the provider's token, once, within its few minutes.
    public func nonce() async throws -> String {
        let (data, _) = try await send("POST", "/v1/auth/sign-in/nonce", body: [String: String]())
        struct Answer: Decodable { let nonce: String }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data), !answer.nonce.isEmpty else {
            throw Failure.unreadable
        }
        return answer.nonce
    }

    /// Signs in with the ID token Apple or Google gave this device, and the nonce it was made for (the raw one, Apple's
    /// too): the session token and who signed in, as with a code. Zenbu makes the account on the first sign-in.
    public func signIn(provider: Provider, idToken: String, nonce: String,
                       name: Name? = nil) async throws -> (session: String, user: User) {
        struct Body: Encodable, Sendable {
            struct IDToken: Encodable, Sendable { let token: String, nonce: String, user: Person? }
            struct Person: Encodable, Sendable { let name: Name }
            let provider: Provider
            let idToken: IDToken
        }
        let body = Body(provider: provider, idToken: .init(token: idToken, nonce: nonce, user: name.map(Body.Person.init)))
        return try Self.signedIn(try await send("POST", "/v1/auth/sign-in/social", body: body))
    }

    /// A sign-in's answer: the signed session token in `set-auth-token` (the body's own is bare, and signs nothing in),
    /// and who signed in.
    static func signedIn(_ answer: (data: Data, response: HTTPURLResponse)) throws -> (session: String, user: User) {
        guard let token = answer.response.value(forHTTPHeaderField: "set-auth-token"), !token.isEmpty else {
            throw Failure.unreadable
        }
        struct Answer: Decodable { let user: User }
        guard let read = try? JSONDecoder().decode(Answer.self, from: answer.data) else { throw Failure.unreadable }
        return (token, read.user)
    }

    /// A 15-minute access token for the session, and when it expires (its `exp`; unreadable: now, so it's used once).
    public func accessToken(session token: String) async throws -> (token: String, expires: Date) {
        let (data, _) = try await send("GET", "/v1/auth/token", bearer: token)
        struct Answer: Decodable { let token: String }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data), !answer.token.isEmpty else {
            throw Failure.unreadable
        }
        return (answer.token, Self.expiry(ofJWT: answer.token) ?? Date())
    }

    /// Ends the session on the service.
    public func signOut(session token: String) async throws {
        _ = try await send("POST", "/v1/auth/sign-out", body: [String: String](), bearer: token)
    }

    /// One call to sync with the access token. Today Tomodachi only asks whether this account includes sync (`limit`
    /// 1, no cursor, no changes): a 402 `subscription_required` says it doesn't. The Known-words sync (#295) will send
    /// its cursor and changes in this same call, and read the answer.
    public func sync(access token: String) async throws {
        _ = try await send("POST", "/v1/sync", body: ["limit": 1], bearer: token)
    }

    /// Deletes the account, with the learner's confirmation, and for an account that signs in with Apple the
    /// authorization code of a fresh Sign in with Apple (#313). True when Zenbu says the account's App Store
    /// subscription carries on: Apple bills until the learner cancels it there.
    public func deleteAccount(access token: String, appleCode: String?) async throws -> Bool {
        struct Body: Encodable, Sendable {
            let confirm = true
            let appleAuthorizationCode: String?
        }
        let (data, _) = try await send("DELETE", "/v1/me", body: Body(appleAuthorizationCode: appleCode), bearer: token)
        struct Answer: Decodable { let status: String, appStoreSubscriptionContinues: Bool? }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data), answer.status == "deleted" else {
            throw Failure.unreadable
        }
        return answer.appStoreSubscriptionContinues == true
    }

    // MARK: Sending, and reading the answer

    func send(_ method: String, _ path: String, body: (any Encodable & Sendable)? = nil,
              bearer: String? = nil) async throws -> (data: Data, response: HTTPURLResponse) {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("tomodachi", forHTTPHeaderField: "X-Zenbu-Client")
        request.setValue(language, forHTTPHeaderField: "Content-Language")
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) } catch { throw Failure.unreachable }
        guard let http = response as? HTTPURLResponse else { throw Failure.unreachable }
        if let failure = Self.read(status: http.statusCode, body: data) { throw failure }
        return (data, http)
    }

    /// The service's rules for an answer: nil when it's a JSON answer to use; else why not. Anything but JSON is no
    /// connection, whatever its status.
    public static func read(status: Int, body: Data) -> Failure? {
        guard let json = try? JSONSerialization.jsonObject(with: body) else { return .unreachable }
        if (200..<300).contains(status) { return nil }
        let code = ((json as? [String: Any])?["error"] as? [String: Any])?["code"] as? String
        return .refused(status: status, code: code ?? "http_\(status)")
    }

    /// A JWT's `exp`, read without checking its signature: only to know when to ask for the next one.
    public static func expiry(ofJWT token: String) -> Date? {
        guard let exp = claims(ofJWT: token)["exp"] as? Double else { return nil }
        return Date(timeIntervalSince1970: exp)
    }

    /// A JWT's claims, read without checking its signature (the service checks it): empty when it isn't one.
    public static func claims(ofJWT token: String) -> [String: Any] {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return [:] }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}
