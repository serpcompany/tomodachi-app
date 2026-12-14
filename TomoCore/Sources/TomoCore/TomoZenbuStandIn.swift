#if DEBUG
import Foundation

// MARK: - A stand-in for Zenbu's service, inside the app (#294), Debug builds only
//
// Tests and screenshots never reach Zenbu's real service, staging included. With TOMO_ZENBU_STAND_IN, a Debug build
// talks to this instead, in its own process: TomoZenbuAPI's session hands every request for the stand-in's address
// (`.invalid`, which never resolves, so a request that got past it would go nowhere) to this URLProtocol, which
// answers the routes Tomodachi uses the way the service does (zenbujapanese-monorepo docs/api/account-api.md). Its
// tokens are made up and live in memory. TomoCore's tests use it too, with the service's recorded answers queued per
// route (`record`), and read what was sent (`requests`).
//
// TOMO_ZENBU_STAND_IN takes words, comma-separated (docs/debug-flags.md):
//   1         signed out; the code 123456 signs in (111111 has expired, any other is wrong)
//   signedIn  starts signed in as learner@example.com, with an email code
//   nosync    the account doesn't include sync: /v1/sync answers 402 subscription_required
//   ended     starts signed out by Zenbu ("Signed out of Zenbu")
//   expire    Zenbu ends every session it already gave: the next access token is a 401 sign_in_again
//   offline   no connection: every request fails as it does with no network
// An address starting "down" gets 503 email_unavailable, one starting "linked" 403 account_not_linked.

public final class TomoZenbuStandIn: URLProtocol, @unchecked Sendable {
    /// The stand-in's address: `.invalid` never resolves.
    public static let url = URL(string: "https://zenbu-stand-in.invalid")!
    /// The code that signs in.
    public static let code = "123456"
    /// Who `signedIn` starts as.
    public static let learner = "learner@example.com"

    /// TOMO_ZENBU_STAND_IN's words, or nil when it's off.
    static let words: Set<String>? = {
        guard let value = ProcessInfo.processInfo.environment["TOMO_ZENBU_STAND_IN"], !value.isEmpty, value != "0"
        else { return nil }
        return Set(value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
    }()
    static var isOn: Bool { words != nil }

    /// A request as the stand-in saw it: header names in lower case.
    public struct Request: Sendable {
        public let method: String
        public let path: String
        public let headers: [String: String]
        public let body: Data
        public var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
    }

    /// An answer: a status, headers and a body, as the service sends them; or none at all (`noConnection`).
    public struct Answer: Sendable {
        public var status: Int
        public var headers: [String: String]
        public var body: Data
        /// The load fails with this, as URLSession's does with no network: no status, no body.
        public var failure: URLError.Code?
        public init(_ status: Int, _ body: String, headers: [String: String] = ["Content-Type": "application/json"]) {
            self.status = status
            self.headers = headers
            self.body = Data(body.utf8)
        }
        /// No connection: the request never reaches the service.
        public static var noConnection: Answer {
            var answer = Answer(0, "")
            answer.failure = .notConnectedToInternet
            return answer
        }
    }

    private struct State {
        var log: [Request] = []
        var recorded: [String: [Answer]] = [:]
        var sessions = 0
        var signedOut: Set<String> = []
        /// Each access token given, and the session it was given for.
        var access: [String: String] = [:]
        /// Routes whose next answer waits until `release`, and that request's answer once it has come.
        var held: [String: Parked?] = [:]
        var refusesSync = false, expires = false, offline = false
        /// The stand-in's time, for a test that sets it; else the real time.
        var clock: Date?
    }
    /// A held request: its answer, sent on the thread that asked once the test releases it.
    private struct Parked: @unchecked Sendable {
        let request: TomoZenbuStandIn
        let answer: Answer
        let loop: CFRunLoop
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var state = State()
    private static func with<T>(_ body: (inout State) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&state)
    }

    // MARK: For tests

    /// A fresh service: no requests seen, nothing recorded, and how it behaves.
    public static func reset(refusesSync: Bool = false, expires: Bool = false, offline: Bool = false) {
        with { $0 = State(refusesSync: refusesSync, expires: expires, offline: offline) }
    }

    /// Queues recorded answers for a route ("POST /v1/sync"), answered in order before the stand-in's own.
    public static func record(_ route: String, _ answers: Answer...) {
        with { $0.recorded[route, default: []] += answers }
    }

    /// Every request so far, in order.
    public static var requests: [Request] { with { $0.log } }

    /// The time the stand-in gives access tokens by (15 minutes from it); nil, the real time. `reset` clears it.
    public static var clock: Date? {
        get { with { $0.clock } }
        set { with { $0.clock = newValue } }
    }

    /// The session an access token was given for, or nil if the stand-in never gave it.
    public static func session(ofAccess token: String) -> String? { with { $0.access[token] } }

    /// Holds the route's next answer, decided when its request arrives, until `release`: a slow service.
    public static func hold(_ route: String) {
        with { $0.held[route] = .some(nil) }
    }

    /// Sends the held answer.
    public static func release(_ route: String) {
        guard let parked = with({ $0.held.removeValue(forKey: route) }) ?? nil else { return }
        CFRunLoopPerformBlock(parked.loop, CFRunLoopMode.commonModes.rawValue) { parked.request.send(parked.answer) }
        CFRunLoopWakeUp(parked.loop)
    }

    /// A session that talks only to the stand-in.
    public static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TomoZenbuStandIn.self]
        return URLSession(configuration: config)
    }

    /// The app's stand-in, set up from TOMO_ZENBU_STAND_IN's words.
    static func startFromEnvironment() {
        guard let words else { return }
        reset(refusesSync: words.contains("nosync"), expires: words.contains("expire"), offline: words.contains("offline"))
    }

    /// A session token the stand-in accepts, for a learner who starts signed in.
    static let seededSession = "stand-in-session-seeded"

    // MARK: URLProtocol

    public override class func canInit(with request: URLRequest) -> Bool { request.url?.host == url.host }
    public override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    public override func stopLoading() {}

    public override func startLoading() {
        var headers: [String: String] = [:]
        for (name, value) in request.allHTTPHeaderFields ?? [:] { headers[name.lowercased()] = value }
        let seen = Request(method: request.httpMethod ?? "GET", path: request.url?.path ?? "", headers: headers,
                           body: request.httpBody ?? Self.read(request.httpBodyStream))
        let answer = Self.answer(seen)
        let route = "\(seen.method) \(seen.path)"
        let parked = Self.with { s -> Bool in
            guard case .some(nil) = s.held[route] else { return false }
            s.held[route] = Parked(request: self, answer: answer, loop: CFRunLoopGetCurrent())
            return true
        }
        if !parked { send(answer) }
    }

    /// Sends an answer to URLSession, on the thread that asked.
    private func send(_ answer: Answer) {
        if let failure = answer.failure { return client?.urlProtocol(self, didFailWithError: URLError(failure)) ?? () }
        guard let address = request.url,
              let response = HTTPURLResponse(url: address, statusCode: answer.status, httpVersion: "HTTP/1.1",
                                             headerFields: answer.headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: answer.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// URLSession hands a body to a URLProtocol as a stream.
    private static func read(_ stream: InputStream?) -> Data {
        guard let stream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }

    // MARK: The service

    private static func answer(_ request: Request) -> Answer {
        with { s in
            s.log.append(request)
            let route = "\(request.method) \(request.path)"
            if var queue = s.recorded[route], !queue.isEmpty {
                let next = queue.removeFirst()
                s.recorded[route] = queue
                return next
            }
            if s.offline { return .noConnection }
            return serve(request, &s)
        }
    }

    private static func serve(_ request: Request, _ s: inout State) -> Answer {
        let body = request.json
        let bearer = request.headers["authorization"].map { String($0.dropFirst("Bearer ".count)) }
        let email = (body["email"] as? String ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        switch (request.method, request.path) {
        case ("POST", "/v1/auth/email-otp/send-verification-otp"):
            if !TomoZenbuAccount.isEmail(email) { return refusal(400, "invalid_email") }
            if email.hasPrefix("down") { return refusal(503, "email_unavailable") }
            return Answer(200, #"{"success":true}"#)
        case ("POST", "/v1/auth/sign-in/email-otp"):
            if email.hasPrefix("linked") { return refusal(403, "account_not_linked") }
            let code = body["otp"] as? String ?? ""
            if code == "111111" { return refusal(400, "otp_expired") }
            guard code == Self.code else { return refusal(400, "invalid_otp") }
            s.sessions += 1
            let token = "stand-in-session-\(s.sessions)"
            let user = #"{"id":"stand-in-\#(email)","name":"","email":"\#(email)","emailVerified":true,"image":null,"#
                + #""createdAt":"2026-12-14T00:00:00.000Z","updatedAt":"2026-12-14T00:00:00.000Z"}"#
            return Answer(200, #"{"token":"raw-\#(token)","user":\#(user)}"#,
                          headers: ["Content-Type": "application/json", "set-auth-token": token])
        case ("GET", "/v1/auth/token"):
            guard let bearer, bearer.hasPrefix("stand-in-session"), !s.signedOut.contains(bearer) else {
                return refusal(401, "unauthorized")
            }
            if s.expires { return refusal(401, "sign_in_again") }
            let token = jwt(expires: (s.clock ?? Date()).addingTimeInterval(15 * 60), id: s.access.count)
            s.access[token] = bearer
            return Answer(200, #"{"token":"\#(token)"}"#)
        case ("POST", "/v1/auth/sign-out"):
            if let bearer { s.signedOut.insert(bearer) }
            return Answer(200, #"{"success":true}"#)
        case ("POST", "/v1/sync"):
            guard let bearer, s.access[bearer] != nil else { return refusal(401, "unauthorized") }
            if s.refusesSync { return refusal(402, "subscription_required") }
            return Answer(200, #"{"results":[],"changes":[],"cursor":"stand-in-cursor","hasMore":false}"#)
        default:
            return refusal(404, "not_found")
        }
    }

    /// The service's refusal: `{ "error": { "code", "message" } }`.
    public static func refusal(_ status: Int, _ code: String) -> Answer {
        Answer(status, #"{"error":{"code":"\#(code)","message":"The stand-in says \#(code)."}}"#)
    }

    /// An unsigned JWT with an `exp`, like the service's access token.
    public static func jwt(expires: Date, id: Int = 0) -> String {
        func part(_ json: String) -> String {
            Data(json.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }
        return part(#"{"alg":"none","typ":"JWT"}"#) + "."
            + part(#"{"sub":"stand-in","jti":"\#(id)","exp":\#(Int(expires.timeIntervalSince1970))}"#) + ".stand-in"
    }
}
#endif
