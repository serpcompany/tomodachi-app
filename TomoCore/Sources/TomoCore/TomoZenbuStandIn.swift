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
// Apple and Google are stood in too (#312): Google's sign-in page (`google`, in place of the web sign-in sheet) and its
// token endpoint (oauth2.googleapis.com, answered here like Zenbu's routes), and Sign in with Apple (`apple`). Each
// checks what the real one does: the client and its scheme, PKCE's verifier against its challenge, and the nonce in
// the ID token, which Zenbu's social sign-in checks here against the nonces it gave out, once each.
//
// TOMO_ZENBU_STAND_IN takes words, comma-separated (docs/debug-flags.md):
//   1         signed out; the code 123456 signs in (any other is wrong), and Google signs in as learner@example.com
//   signedIn  starts signed in as learner@example.com, with an email code
//   nosync    the account doesn't include sync: /v1/sync answers 402 subscription_required
//   ended     starts signed out by Zenbu ("Signed out of Zenbu")
//   offline   no connection: every request fails as it does with no network
//   apple     the sheet as a Release build has it: Apple's button on the iPhone (signing in with a private relay
//             address), the beta's note on the Mac
//   withApple starts signed in with Apple, as the private relay address
//   appStore  deleting the account says its App Store subscription carries on
// An address starting "linked" gets 403 account_not_linked: it signs in another way. A sign-in that doesn't name the
// app in `X-Zenbu-Client: tomodachi` gets 400 unknown_client, as the service's does.
//
// `/v1/sync` keeps a journal of the account's Known words (#295), by the service's rules: a `mark` applies only at the
// word's version (0 for a word it never had) and makes it Known, a Known word's mark is applied and changes nothing,
// and any other is a conflict with the word as it is; a mutation ID answers the same each time. Its changes are the
// words changed since the cursor (`stand-in-cursor-<n>`), `limit` at a time; another cursor is 410 invalid_cursor.
// A test sets a word's state as the learner would in the Zenbu app (`setWord`) and reads it back (`word`).
// Deleting the account (`DELETE /v1/me`, #313) checks what the service does: the learner's yes, a sign-in from the
// last 10 minutes (the session a learner starts with is older), and for an account that signed in with Apple a code
// Apple's stand-in gave, once. Then the account's sessions are over: `/v1/auth/token` answers 401.

public final class TomoZenbuStandIn: URLProtocol, @unchecked Sendable {
    /// The stand-in's address: `.invalid` never resolves.
    public static let url = URL(string: "https://zenbu-stand-in.invalid")!
    /// The code that signs in.
    public static let code = "123456"
    /// Who `signedIn` starts as, and who Google signs in.
    public static let learner = "learner@example.com"
    /// Who Apple signs in: a private relay address, as when the learner hides their email from the app.
    public static let relay = "stand-in@privaterelay.appleid.com"
    /// A Google client ID for a build without one (`swift test`).
    public static let googleClient = "000000000000-standin.apps.googleusercontent.com"
    /// Google's token endpoint, answered here.
    static let googleTokens = TomoZenbuGoogle.tokens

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
        public let host: String
        public let path: String
        public let headers: [String: String]
        public let body: Data
        /// The address's query, for Google's page.
        public var query: [String: String] = [:]
        public var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
        /// A form body's fields, for Google's token endpoint.
        public var form: [String: String] {
            var fields: [String: String] = [:]
            for pair in String(decoding: body, as: UTF8.self).split(separator: "&") {
                let parts = pair.split(separator: "=", maxSplits: 1).map { String($0).removingPercentEncoding ?? "" }
                fields[parts[0]] = parts.count > 1 ? parts[1] : ""
            }
            return fields
        }
        /// "POST /v1/sync" for Zenbu; with the host for Apple's and Google's ("POST oauth2.googleapis.com/token").
        public var route: String { host == TomoZenbuStandIn.url.host ? "\(method) \(path)" : "\(method) \(host)\(path)" }
    }

    /// An answer: a status, headers and a body, as the service sends them; or none at all (`noConnection`).
    public struct Answer: Sendable {
        public var status: Int
        public var headers: [String: String]
        public var body: Data
        /// The load fails with this, as URLSession's does with no network: no status, no body.
        public var failure: URLError.Code?
        /// Not a recorded answer: the stand-in answers this request itself (`served`).
        var serve = false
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
        /// The connection dropped before the answer came back.
        public static var lost: Answer {
            var answer = Answer(0, "")
            answer.failure = .networkConnectionLost
            return answer
        }
        /// The stand-in's own answer, in a queue of recorded ones: a later request gets the next recorded one.
        public static var served: Answer {
            var answer = Answer(0, "")
            answer.serve = true
            return answer
        }
    }

    private struct State {
        var log: [Request] = []
        var recorded: [String: [Answer]] = [:]
        var sessions = 0
        /// Each access token given, and the session it was given for.
        var access: [String: String] = [:]
        /// Routes whose next answer waits until `release`, and that request's answer once it has come.
        var held: [String: Parked?] = [:]
        /// Routes whose next request is served and its answer lost on the way back.
        var lost: Set<String> = []
        var refusesSync = false, offline = false
        /// The stand-in's time, for a test that sets it; else the real time.
        var clock: Date?
        /// The nonces given out and not used yet, and how many were given.
        var nonces: Set<String> = []
        var given = 0
        /// The codes Google's page gave, each good once at the token endpoint, with what its page was asked for.
        var codes: [String: GoogleCode] = [:]
        /// Whose each session is, and when it signed in (none for the session a learner starts with: not fresh).
        var owners: [String: String] = [TomoZenbuStandIn.seededSession: TomoZenbuStandIn.learner]
        var made: [String: Date] = [:]
        /// The accounts that sign in with Apple, the codes Apple's stand-in gave (each good once), and the accounts
        /// deleted.
        var appleAccounts: Set<String> = []
        var appleCodes: Set<String> = []
        var appleGiven = 0
        var deleted: Set<String> = []
        var appStore = false
        /// The account's Known words, by Language Reference ID, each with the journal's count when it last changed;
        /// and each mutation's result, by its ID.
        var words: [String: (word: Word, seq: Int)] = [:]
        var seq = 0
        var results: [String: String] = [:]
    }
    /// A word in the stand-in's Known-words journal.
    public struct Word: Equatable, Sendable {
        public var state: String
        public var version: Int
        public var headword: String
        public var reading: String
        public var stateChangedAt: String?
        public init(state: String, version: Int, headword: String = "", reading: String = "", stateChangedAt: String? = nil) {
            self.state = state
            self.version = version
            self.headword = headword
            self.reading = reading
            self.stateChangedAt = stateChangedAt
        }
    }
    private struct GoogleCode {
        let challenge: String, nonce: String, client: String, redirect: String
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

    /// A fresh service: no requests seen, nothing recorded, and how it behaves. `seededWithApple`: the session a learner
    /// starts with is the private relay address's, an account that signs in with Apple.
    public static func reset(refusesSync: Bool = false, offline: Bool = false, appStore: Bool = false,
                             seededWithApple: Bool = false) {
        with {
            $0 = State(refusesSync: refusesSync, offline: offline)
            $0.appStore = appStore
            if seededWithApple {
                $0.owners[seededSession] = relay
                $0.appleAccounts.insert(relay)
            }
        }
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

    /// Sets a word in the account's Known-words journal, as the learner would in the Zenbu app: a change at the next
    /// read.
    public static func setWord(_ id: String, _ word: Word) {
        with { s in
            s.seq += 1
            s.words[id] = (word, s.seq)
        }
    }

    /// A word as the journal has it, or nil if the account never had it.
    public static func word(_ id: String) -> Word? { with { $0.words[id]?.word } }

    /// The session an access token was given for, or nil if the stand-in never gave it.
    public static func session(ofAccess token: String) -> String? { with { $0.access[token] } }

    /// Serves the route's next request, then loses its answer: the connection drops after the service acted.
    public static func lose(_ route: String) {
        with { _ = $0.lost.insert(route) }
    }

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
        reset(refusesSync: words.contains("nosync"), offline: words.contains("offline"), appStore: words.contains("appstore"),
              seededWithApple: words.contains("withapple"))
    }

    /// A session token the stand-in accepts, for a learner who starts signed in.
    static let seededSession = "stand-in-session-seeded"

    // MARK: Apple and Google

    /// Google's sign-in page in the web sign-in sheet, stood in: the learner picks their account at once, and the page
    /// returns a code to the app's scheme, as Google's does, or `error=invalid_request` for a page Google would refuse.
    /// It's in `requests` as `GET accounts.google.com/o/oauth2/v2/auth`.
    @MainActor public static func google(_ page: URL, _ scheme: String) async throws -> URL {
        var query: [String: String] = [:]
        for item in URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            query[item.name] = item.value ?? ""
        }
        let seen = Request(method: "GET", host: page.host ?? "", path: page.path, headers: [:], body: Data(), query: query)
        let client = query["client_id"] ?? "", redirect = scheme + ":/oauthredirect"
        var back = URLComponents(string: redirect)!
        back.queryItems = with { s -> [URLQueryItem] in
            s.log.append(seen)
            guard page.host == "accounts.google.com", page.path == "/o/oauth2/v2/auth",
                  TomoZenbuGoogle.clientID(client) != nil,
                  scheme == client.split(separator: ".").reversed().joined(separator: "."),
                  query["redirect_uri"] == redirect, query["response_type"] == "code",
                  query["scope"]?.split(separator: " ").contains("openid") == true,
                  query["code_challenge_method"] == "S256", let challenge = query["code_challenge"], !challenge.isEmpty,
                  let nonce = query["nonce"], !nonce.isEmpty, let state = query["state"], !state.isEmpty
            else { return [URLQueryItem(name: "error", value: "invalid_request")] }
            let code = "stand-in-google-code-\(s.codes.count + 1)"
            s.codes[code] = GoogleCode(challenge: challenge, nonce: nonce, client: client, redirect: redirect)
            return [URLQueryItem(name: "state", value: state), URLQueryItem(name: "code", value: code)]
        }
        return back.url!
    }

    /// Sign in with Apple, stood in: Apple's identity token for the hashed nonce, for a private relay address, the
    /// learner's name, as Apple gives on the first sign-in, and an authorization code, good once for deleting.
    @MainActor public static func apple(_ hashedNonce: String) async throws
        -> (token: String, name: TomoZenbuAPI.Name?, code: String?) {
        let code = with { s -> String in
            s.appleGiven += 1
            let code = "stand-in-apple-code-\(s.appleGiven)"
            s.appleCodes.insert(code)
            return code
        }
        return (idToken(issuer: "https://appleid.apple.com", audience: "com.zenbujapanese.tomo", email: relay,
                        nonce: hashedNonce),
                TomoZenbuAPI.Name(firstName: "Stand-in", lastName: "Learner"), code)
    }

    /// An unsigned ID token, like Apple's and Google's.
    public static func idToken(issuer: String, audience: String, email: String, nonce: String) -> String {
        let claims: [String: Any] = ["iss": issuer, "aud": audience, "sub": "stand-in-" + email, "email": email,
                                     "email_verified": true, "nonce": nonce,
                                     "exp": Int(Date().addingTimeInterval(3600).timeIntervalSince1970)]
        let json = (try? JSONSerialization.data(withJSONObject: claims, options: .sortedKeys)) ?? Data()
        return part(Data(#"{"alg":"none","typ":"JWT"}"#.utf8)) + "." + part(json) + ".stand-in"
    }

    /// An ID token's claims, read without checking a signature.
    public static func claims(of token: String) -> [String: Any] {
        TomoZenbuAPI.claims(ofJWT: token)
    }

    private static func part(_ data: Data) -> String { TomoZenbuGoogle.base64URL(data) }

    // MARK: URLProtocol

    public override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == url.host || request.url?.host == googleTokens.host
    }
    public override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    public override func stopLoading() {}

    public override func startLoading() {
        var headers: [String: String] = [:]
        for (name, value) in request.allHTTPHeaderFields ?? [:] { headers[name.lowercased()] = value }
        let seen = Request(method: request.httpMethod ?? "GET", host: request.url?.host ?? "",
                           path: request.url?.path ?? "", headers: headers,
                           body: request.httpBody ?? Self.read(request.httpBodyStream))
        let answer = Self.answer(seen)
        let route = seen.route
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
            let route = request.route
            if var queue = s.recorded[route], !queue.isEmpty {
                let next = queue.removeFirst()
                s.recorded[route] = queue
                if !next.serve { return next }
            }
            if s.offline { return .noConnection }
            if s.lost.remove(route) != nil {
                _ = serve(request, &s)
                return Answer.lost
            }
            return serve(request, &s)
        }
    }

    private static func serve(_ request: Request, _ s: inout State) -> Answer {
        let body = request.json
        let bearer = request.headers["authorization"].map { String($0.dropFirst("Bearer ".count)) }
        let email = (body["email"] as? String ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        switch request.route {
        case "POST /v1/auth/email-otp/send-verification-otp":
            if !TomoZenbuAccount.isEmail(email) { return refusal(400, "invalid_email") }
            return Answer(200, #"{"success":true}"#)
        case "POST /v1/auth/sign-in/email-otp":
            if request.headers["x-zenbu-client"] != "tomodachi" { return refusal(400, "unknown_client") }
            if email.hasPrefix("linked") { return refusal(403, "account_not_linked") }
            let code = body["otp"] as? String ?? ""
            guard code == Self.code else { return refusal(400, "invalid_otp") }
            return signedIn(email, &s)
        case "POST /v1/auth/sign-in/nonce":
            s.given += 1
            let nonce = "stand-in-nonce-\(s.given)"
            s.nonces.insert(nonce)
            return Answer(200, #"{"nonce":"\#(nonce)","expiresIn":600}"#)
        case "POST /v1/auth/sign-in/social":
            if request.headers["x-zenbu-client"] != "tomodachi" { return refusal(400, "unknown_client") }
            let provider = body["provider"] as? String ?? ""
            guard let issuer = ["apple": "https://appleid.apple.com", "google": "https://accounts.google.com"][provider]
            else { return refusal(404, "provider_not_found") }
            guard let id = body["idToken"] as? [String: Any], let token = id["token"] as? String
            else { return refusal(400, "validation_error") }
            guard let nonce = id["nonce"] as? String, !nonce.isEmpty else { return refusal(400, "nonce_required") }
            guard s.nonces.remove(nonce) != nil else { return refusal(401, "invalid_nonce") }
            // Apple's token carries the nonce's SHA-256, Google's the nonce itself.
            let claims = claims(of: token), expected = provider == "apple" ? TomoZenbuAccount.hashed(nonce) : nonce
            guard claims["iss"] as? String == issuer, claims["nonce"] as? String == expected,
                  let address = (claims["email"] as? String)?.lowercased() else { return refusal(401, "invalid_token") }
            if address.hasPrefix("linked") { return refusal(401, "oauth_link_error") }
            return signedIn(address, apple: provider == "apple", &s)
        case "POST oauth2.googleapis.com/token":
            // Google's token endpoint: a code its page gave, once, with the verifier whose S256 was the challenge.
            let form = request.form
            guard let code = form["code"], let given = s.codes.removeValue(forKey: code),
                  form["grant_type"] == "authorization_code", form["client_id"] == given.client,
                  form["redirect_uri"] == given.redirect,
                  TomoZenbuGoogle.challenge(for: form["code_verifier"] ?? "") == given.challenge
            else { return Answer(400, #"{"error":"invalid_grant","error_description":"Bad Request"}"#) }
            let token = idToken(issuer: "https://accounts.google.com", audience: given.client, email: learner,
                                nonce: given.nonce)
            return Answer(200, #"{"access_token":"stand-in","expires_in":3599,"token_type":"Bearer","id_token":"\#(token)"}"#)
        case "GET /v1/auth/token":
            guard let bearer, bearer.hasPrefix("stand-in-session"), !s.deleted.contains(s.owners[bearer] ?? "")
            else { return refusal(401, "unauthorized") }
            let token = jwt(expires: (s.clock ?? Date()).addingTimeInterval(15 * 60), id: s.access.count)
            s.access[token] = bearer
            return Answer(200, #"{"token":"\#(token)"}"#)
        case "POST /v1/auth/sign-out":
            return Answer(200, #"{"success":true}"#)
        case "POST /v1/sync":
            guard let bearer, let session = s.access[bearer], !s.deleted.contains(s.owners[session] ?? "")
            else { return refusal(401, "unauthorized") }
            if s.refusesSync { return refusal(402, "subscription_required") }
            return sync(body, &s)
        case "DELETE /v1/me":
            guard let bearer, let session = s.access[bearer], let owner = s.owners[session], !s.deleted.contains(owner)
            else { return refusal(401, "unauthorized") }
            guard body["confirm"] as? Bool == true else { return refusal(400, "bad_request") }
            guard let made = s.made[session], (s.clock ?? Date()).timeIntervalSince(made) <= 10 * 60
            else { return refusal(403, "sign_in_again") }
            if s.appleAccounts.contains(owner) {
                guard let code = body["appleAuthorizationCode"] as? String
                else { return refusal(400, "apple_authorization_needed") }
                guard s.appleCodes.remove(code) != nil else { return refusal(400, "apple_authorization_invalid") }
            }
            s.deleted.insert(owner)
            s.appleAccounts.remove(owner)
            return Answer(200, #"{"status":"deleted","appStoreSubscriptionContinues":\#(s.appStore)}"#)
        default:
            return refusal(404, "not_found")
        }
    }

    /// `/v1/sync`: each mark's result by the journal, then the words changed since the cursor.
    private static func sync(_ body: [String: Any], _ s: inout State) -> Answer {
        let prefix = "stand-in-cursor-", limit = body["limit"] as? Int ?? 100
        var after = 0
        if let cursor = body["cursor"] as? String {
            guard cursor.hasPrefix(prefix), let n = Int(cursor.dropFirst(prefix.count)), n <= s.seq
            else { return refusal(410, "invalid_cursor") }
            after = n
        }
        var results: [String] = []
        for m in body["mutations"] as? [[String: Any]] ?? [] {
            let id = m["id"] as? String ?? ""
            if let known = s.results[id] {
                results.append(known)
                continue
            }
            let result: String
            if m["entity"] as? String != "knownWord" {
                result = #"{"id":"\#(id)","status":"rejected","error":{"code":"unknown_entity","message":"stand-in"}}"#
            } else {
                let word = m["entityId"] as? String ?? "", base = m["baseVersion"] as? Int ?? -1
                let fields = m["fields"] as? [String: Any] ?? [:], had = s.words[word]?.word
                if had?.state == "known" {
                    result = #"{"id":"\#(id)","status":"applied","version":\#(had!.version)}"#
                } else if base == (had?.version ?? 0) {
                    s.seq += 1
                    let now = Word(state: "known", version: base + 1, headword: fields["headword"] as? String ?? "",
                                   reading: fields["reading"] as? String ?? "",
                                   stateChangedAt: fields["stateChangedAt"] as? String ?? "2026-12-14T00:00:00Z")
                    s.words[word] = (now, s.seq)
                    result = #"{"id":"\#(id)","status":"applied","version":\#(base + 1)}"#
                } else {
                    result = #"{"id":"\#(id)","status":"conflict","version":\#(had?.version ?? 0),"current":\#(change(word, had))}"#
                }
            }
            s.results[id] = result
            results.append(result)
        }
        let since = s.words.filter { $0.value.seq > after }.sorted { $0.value.seq < $1.value.seq }
        let page = since.prefix(max(1, limit))
        let cursor = page.last?.value.seq ?? max(after, s.seq)
        let changes = page.map { change($0.key, $0.value.word) }
        return Answer(200, #"{"results":[\#(results.joined(separator: ","))],"changes":[\#(changes.joined(separator: ","))],"#
                      + #""cursor":"\#(prefix)\#(cursor)","hasMore":\#(since.count > page.count)}"#)
    }

    /// A Known word as the service sends it in a change.
    private static func change(_ id: String, _ word: Word?) -> String {
        let w = word ?? Word(state: "unknown", version: 0)
        let data: [String: Any] = ["itemId": id, "headword": w.headword, "reading": w.reading, "state": w.state,
                                   "known": w.state == "known", "stateChangedAt": w.stateChangedAt ?? NSNull()]
        let json = (try? JSONSerialization.data(withJSONObject: data, options: .sortedKeys)) ?? Data()
        return #"{"entity":"knownWord","entityId":"\#(id)","operation":"put","version":\#(w.version),"data":"#
            + String(decoding: json, as: UTF8.self) + "}"
    }

    /// A sign-in's answer: a new session for the address, in `set-auth-token`. A deleted account's address makes a new
    /// account.
    private static func signedIn(_ email: String, apple: Bool = false, _ s: inout State) -> Answer {
        s.sessions += 1
        let token = "stand-in-session-\(s.sessions)"
        s.owners[token] = email
        s.made[token] = s.clock ?? Date()
        if s.deleted.remove(email) != nil { s.appleAccounts.remove(email) }
        if apple { s.appleAccounts.insert(email) }
        let user = #"{"id":"stand-in-\#(email)","name":"","email":"\#(email)","emailVerified":true,"image":null,"#
            + #""createdAt":"2026-12-14T00:00:00.000Z","updatedAt":"2026-12-14T00:00:00.000Z"}"#
        return Answer(200, #"{"token":"raw-\#(token)","user":\#(user)}"#,
                      headers: ["Content-Type": "application/json", "set-auth-token": token])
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
