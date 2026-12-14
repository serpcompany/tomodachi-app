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
        /// The service said no: its status, `error.code` (or "http_<status>" without one) and Retry-After seconds.
        case refused(status: Int, code: String, retryAfter: Int?)
        /// JSON, but not the answer's shape.
        case unreadable
        /// Signed in, but the answer had no session token in `set-auth-token`.
        case missingSessionToken
    }

    /// Who signed in: the sign-in answer's `user`. Tomodachi asks for no `profile` scope, so this is the only place it
    /// learns the address it shows, and the ID that tells one account from another.
    public struct User: Codable, Equatable, Sendable {
        public let id: String
        public let email: String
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
        let (data, response) = try await send("POST", "/v1/auth/sign-in/email-otp", body: ["email": email, "otp": code])
        guard let token = response.value(forHTTPHeaderField: "set-auth-token"), !token.isEmpty else {
            throw Failure.missingSessionToken
        }
        struct Answer: Decodable { let user: User }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw Failure.unreadable }
        return (token, answer.user)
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
    /// 1, no cursor, no changes): a 402 `subscription_required` says it doesn't. The Known-words sync (#295) sends its
    /// cursor and changes in this same call.
    public func sync(access token: String, body: [String: Int] = ["limit": 1]) async throws -> Data {
        try await send("POST", "/v1/sync", body: body, bearer: token).data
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
        let answer = Self.read(status: http.statusCode, body: data,
                               retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
        if let failure = answer { throw failure }
        return (data, http)
    }

    /// The service's rules for an answer: nil when it's a JSON answer to use; else why not. Anything but JSON is no
    /// connection, whatever its status.
    public static func read(status: Int, body: Data, retryAfter: String?) -> Failure? {
        guard let json = try? JSONSerialization.jsonObject(with: body) else { return .unreachable }
        if (200..<300).contains(status) { return nil }
        let code = ((json as? [String: Any])?["error"] as? [String: Any])?["code"] as? String
        return .refused(status: status, code: code ?? "http_\(status)",
                        retryAfter: retryAfter.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) })
    }

    /// A JWT's `exp`, read without checking its signature: only to know when to ask for the next one.
    public static func expiry(ofJWT token: String) -> Date? {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exp = claims["exp"] as? Double else { return nil }
        return Date(timeIntervalSince1970: exp)
    }
}
