import CryptoKit
import Foundation

// MARK: - Signing in with Google, with no SDK (#312)
//
// Google's OAuth for an iOS client, as Zenbu's own app does it (zenbujapanese-monorepo, GoogleSignIn.swift): the
// sign-in page opens in the system's web sign-in sheet (ASWebAuthenticationSession, which TomoZenbuSignIn drives), with
// PKCE (a random verifier, and its SHA-256 as the challenge), Zenbu's nonce, and a random state. Google comes back to
// the client's reversed ID as a custom scheme (`com.googleusercontent.apps.<id>:/oauthredirect`), which the web sheet
// catches itself, so no URL type is registered. The code it brings is exchanged at Google's token endpoint, with the
// verifier, for the ID token Zenbu signs in with. The iPhone and the Mac use the same iOS client (Google's iOS clients
// take a custom scheme; a desktop one would need a secret).
//
// The verifier, the state, the code and the tokens stay in memory, and are never logged.

struct TomoZenbuGoogle: Sendable {
    static let authorization = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    static let tokens = URL(string: "https://oauth2.googleapis.com/token")!

    /// Why Google didn't give a token: what its page or its token endpoint said, or a return that isn't this attempt's.
    enum Failure: Error, Equatable {
        case refused(String)
        case unexpectedReturn
    }

    /// One sign-in: the page to open, and what its return is checked and exchanged with.
    struct Attempt: Sendable, Equatable {
        let url: URL
        let verifier: String
        let state: String
    }

    let clientID: String
    let session: URLSession

    /// A Google iOS client ID, or nil: `<number>-<id>.apps.googleusercontent.com`.
    static func clientID(_ text: String?) -> String? {
        guard let id = text?.trimmingCharacters(in: .whitespaces), id.hasSuffix(".apps.googleusercontent.com"),
              id.count > ".apps.googleusercontent.com".count, !id.contains("/"), !id.contains(":") else { return nil }
        return id
    }

    /// The scheme Google comes back to: the client ID's parts reversed.
    var scheme: String { clientID.split(separator: ".").reversed().joined(separator: ".") }
    var redirect: String { "\(scheme):/oauthredirect" }

    func attempt(nonce: String) -> Attempt {
        let verifier = Self.random(bytes: 32), state = Self.random(bytes: 16)
        var page = URLComponents(url: Self.authorization, resolvingAgainstBaseURL: false)!
        page.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid email"),
            URLQueryItem(name: "code_challenge", value: Self.challenge(for: verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "nonce", value: nonce),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "prompt", value: "select_account"),
        ]
        return Attempt(url: page.url!, verifier: verifier, state: state)
    }

    /// Google's return, checked against the attempt and exchanged for the ID token. The learner turning Google down
    /// (`access_denied`) is a cancel: no message.
    func idToken(from back: URL, for attempt: Attempt) async throws -> String {
        let items = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let value = { (name: String) in items.first { $0.name == name }?.value }
        if let error = value("error") {
            if error == "access_denied" { throw CancellationError() }
            throw Failure.refused(error)
        }
        guard back.scheme?.lowercased() == scheme.lowercased(), value("state") == attempt.state,
              let code = value("code"), !code.isEmpty else { throw Failure.unexpectedReturn }
        var request = URLRequest(url: Self.tokens)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Self.form([
            ("code", code), ("client_id", clientID), ("redirect_uri", redirect),
            ("code_verifier", attempt.verifier), ("grant_type", "authorization_code"),
        ])
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) } catch { throw TomoZenbuAPI.Failure.unreachable }
        struct Tokens: Decodable { let id_token: String }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let tokens = try? JSONDecoder().decode(Tokens.self, from: data), !tokens.id_token.isEmpty
        else { throw Failure.refused("token_exchange_failed") }
        return tokens.id_token
    }

    /// PKCE's S256: the verifier's SHA-256, in base64url.
    static func challenge(for verifier: String) -> String { base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    static func random(bytes count: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        return base64URL(Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// A form body, every value escaped but the unreserved characters.
    static func form(_ fields: [(String, String)]) -> Data {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let escape = { (text: String) in text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "" }
        return Data(fields.map { "\(escape($0.0))=\(escape($0.1))" }.joined(separator: "&").utf8)
    }
}
