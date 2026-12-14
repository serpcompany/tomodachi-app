import AuthenticationServices
import CryptoKit
import Foundation
import os

// MARK: - The learner's Zenbu account on this device (#294)
//
// Signing in to Zenbu (with Apple, Google, or an emailed code), signing out, and whether the account includes sync,
// for the card at the top of Settings (TomoZenbuCard). The rules, which the self-test checks:
//
// - **Apple and Google sign in with Zenbu's nonce** (#312), fetched when the learner taps, used once: Google's page
//   gets it as it is (with PKCE, TomoZenbuGoogle), Apple gets its SHA-256, and Zenbu gets the raw nonce back with the
//   provider's ID token. Apple's button shows only on the iPhone in a build with the product's bundle ID (Apple's
//   capability is the App ID's, and the Mac's Developer ID build can't have it until #108); elsewhere a note says so.
//   One way in runs at a time, and an answer for a sheet that was closed is dropped (`attempt`): Google's code isn't
//   exchanged, and nothing reaches Zenbu. A learner who backs out of Apple's or Google's sheet is back where they
//   were, with no message.
// - **The session token is a secret.** It's kept in the Keychain (`Keychain.Access.afterFirstUnlock`: this device
//   only, readable after the first unlock, in the data protection keychain on the Mac too), in an item for its data
//   folder (`TomoZenbuKeychainTokens.key`), so a TOMO_DATA_DIR run never drops the app's session, sent only to `/v1/auth`,
//   and never logged or printed. The 15-minute access token it buys stays in memory, used only for that session (one
//   that arrives after the session changed is dropped), and is asked for again a minute before it expires, or once
//   after a 401.
// - **What else is kept is apart from Tomo.** `zenbu-account.json` in the data folder (TomoStore.directory, so it
//   follows TOMO_DATA_DIR) says who's signed in and the account's sync state; Tomo's store and its iCloud sync
//   (TomoSync's `tomo` and `item` tables) never see it.
// - **The two agree at launch.** A token with no account beside it (the iPhone keeps the Keychain through a reinstall)
//   is signed out, as below; an account with no token (a backup restored on a new phone) is signed out by Zenbu.
// - **Signing out reaches Zenbu, sooner or later.** It signs out here at once, and the token moves to a Keychain item
//   of its own ("signing out") until Zenbu answers the sign-out with a 2xx, or refuses it with a status below 500
//   other than 429 (sending it again would be refused again), so a session never stays live there for its 60 days
//   because the learner was offline. It's sent again at the next launch and Settings visit.
// - **Zenbu can end the session.** A 401 from `/v1/auth/token` signs the learner out on this device ("Signed out of
//   Zenbu", sign in again); nothing of Tomo's is lost.
// - **Sync belongs to its account.** Its state is kept through signing out, so the same account signing in again
//   carries on, and dropped when a different account signs in on this device.
// - **Sync is asked, never timed.** A sync (TomoZenbuKnown's: Zenbu's changes, then the Known marks owed) runs after
//   signing in, on Sync now, when Settings shows if the last answer is over 15 minutes old, at launch if a mark is owed,
//   and when a word reaches "knows it" here or arrives from iCloud having reached it (#295). A 402
//   `subscription_required` means the account doesn't include sync: the card says so, plainly, and Tomodachi carries
//   on. Nothing is sold here.
// - **Deleting the account needs the learner twice** (#313, App Review 5.1.1(v)): they confirm, then sign in again,
//   their account's own way first; a code goes only to the account's own address. A fresh sign-in into another
//   account is refused, and its new session signed out at Zenbu; the account's own replaces this device's session,
//   whose token is signed out at Zenbu. Then `DELETE /v1/me`. An account that signs in with Apple sends the code of a
//   fresh Sign in with Apple (the fresh sign-in's, or one more when Zenbu asks), kept in memory for that request only
//   and never logged. Deleted: signed out here, the account's sync state and its Known-words state dropped, Tomo kept. An answer that never
//   came, a 2xx that doesn't say `deleted`, or a 5xx, is settled by `/v1/auth/token`: a 401 means the account is gone.
//   No answer to that either, and the deletion is unsettled: kept in the file, and asked about again before any
//   sign-in to delete, before signing out and when Settings shows (any token for the session settles it), so a learner
//   never signs in again to a deleted account (which makes a new one).
// - **Only while Tomo teaches Japanese**, the language Zenbu teaches, and only in a build with a service.

@MainActor
public final class TomoZenbuAccount: ObservableObject {
    public static let shared = TomoZenbuAccount.forThisApp()

    /// The language Zenbu teaches: the card shows only while Tomo teaches it.
    public nonisolated static let language = "ja"
    /// How old the last answer about sync may be before Settings asks again.
    public nonisolated static let checkAfter: TimeInterval = 15 * 60
    /// Wrong codes in a row before the code sheet asks for a new one (the service stops at 5 too).
    public nonisolated static let maxTries = 5

    /// How the account signed in (the account's rows say it: `zenbu.with.<method>`).
    public enum Method: String, Codable, Sendable { case email, apple, google }

    /// What the sign-in sheet has where Sign in with Apple goes: its button on the iPhone, in a build with the product's
    /// bundle ID; a note in a Debug build (`.debug`, an App ID without the capability) and in the Mac's beta (Developer
    /// ID, which Apple doesn't let sign in with Apple; #108).
    public enum Apple: Sendable, Equatable {
        case button, debugNote, macNote

        /// This build's: by its bundle ID, on this device.
        public static func here(bundleID: String = Bundle.main.bundleIdentifier ?? "") -> Apple {
            bundleID.hasSuffix(".debug") ? .debugNote : release
        }

        /// A Release build's, with the product's bundle ID: the button on the iPhone, the beta's note on the Mac.
        public static var release: Apple {
            #if os(iOS)
            .button
            #else
            .macNote
            #endif
        }
    }

    /// Opens a provider's sign-in page in the system's web sign-in sheet, and gives back the address it returned to,
    /// whose scheme is `scheme` (WebAuthenticationSession in the app).
    public typealias Browser = @MainActor (_ page: URL, _ scheme: String) async throws -> URL
    /// Asks Apple to sign the learner in, for the nonce's SHA-256: Apple's identity token, the learner's name the first
    /// time they sign in to the app, and the authorization code, which only deleting the account uses
    /// (AuthorizationController in the app).
    public typealias Authorize = @MainActor (_ hashedNonce: String) async throws
        -> (token: String, name: TomoZenbuAPI.Name?, code: String?)

    /// What this device keeps: `zenbu-account.json` in the data folder.
    public struct Saved: Codable, Equatable, Sendable {
        public struct Account: Codable, Equatable, Sendable {
            public var userID: String
            public var email: String
            public var method: Method
            /// A deletion was sent, its answer never came, and Zenbu couldn't be asked whether the account is gone.
            public var unsettled: Bool?
        }
        /// An account's sync: whether it's included (nil: not asked yet), when that was last asked, and when it last
        /// synced.
        public struct Sync: Codable, Equatable, Sendable {
            public var userID: String
            public var included: Bool?
            public var checked: Date?
            public var synced: Date?
        }
        /// Who's signed in on this device; nil when nobody is.
        public var account: Account?
        /// Zenbu ended the session: the card asks the learner to sign in again.
        public var ended = false
        /// The last account's sync state, kept through signing out.
        public var sync: Sync?
    }

    /// What the card shows.
    public enum Card: Equatable, Sendable { case signedOut, connected, noSync, ended }

    /// The sheet: its step, and what it says. It signs in (`email`, `code`, `checking`), or deletes the account
    /// (`deletes`): the question first (`confirm`), the same steps to sign in again, Apple once more when Zenbu asks
    /// (`apple`), then `deleting` and `deleted`.
    public struct Flow: Equatable, Sendable {
        public enum Step: Equatable, Sendable { case email, code, checking, confirm, apple, deleting, deleted }
        public var step: Step = .email
        /// The address the code went to.
        public var email = ""
        /// A ui key: what went wrong (red), or what happened (`info`).
        public var error: String?
        public var info: String?
        public var tries = 0
        /// A request is out: its button waits.
        public var busy = false
        /// Apple or Google is signing the learner in: its button waits, and the others with it.
        public var waiting: Method?
        /// The sheet deletes the account: its sign-in is the fresh one deleting needs.
        public var deletes = false
        /// Deleting: the email step offers every way in, not only the account's own first.
        public var everyWay = false
        /// Deleted, and Apple keeps billing the account's App Store subscription until the learner cancels it.
        public var appStore = false
        public var locked: Bool { tries >= TomoZenbuAccount.maxTries }

        /// The same sheet at another step, for the same purpose, with nothing else carried over.
        func moved(to step: Step, email: String? = nil) -> Flow {
            Flow(step: step, email: email ?? self.email, deletes: deletes, everyWay: everyWay)
        }
    }

    /// What Tomo says on the card just after the account went: see you after signing out, still here after deleting.
    public enum Farewell: Sendable { case signedOut, deleted }

    /// A moment Tomo reacts to on the card; `count` makes each one new.
    public struct Moment: Equatable, Sendable {
        public enum Kind: Sendable { case linked, noSync, ended, farewell, marked, notNow }
        public var kind: Kind?
        public var count = 0
    }

    @Published public private(set) var saved: Saved
    @Published public private(set) var syncing = false
    @Published public private(set) var flow: Flow?
    @Published public var confirmingSignOut = false
    /// Just signed out, or deleted the account: Tomo waves and says so, until Settings is left.
    @Published public private(set) var farewell: Farewell?
    @Published public private(set) var moment = Moment()
    /// The words Tomo knows, marked Known in this account (#295).
    public let known: TomoZenbuKnown

    /// The service, or nil in a build without one.
    public let service: URL?
    /// The Google client ID to sign in with, or nil: no Google button.
    public let google: String?
    /// Sign in with Apple's button, or the note in its place.
    public let apple: Apple
    private let session: URLSession
    private let tokens: TomoZenbuTokenStore
    /// Sessions signed out here that Zenbu hasn't heard about yet, one per line.
    private let signingOut: TomoZenbuTokenStore
    /// A run of `finishSigningOut` is under way: it picks up a sign-out added meanwhile.
    private var finishing = false
    private let directory: URL
    private let now: () -> Date
    private let learnerLanguage: () -> String
    /// The session token, as the Keychain gave it (or kept here for this run if the Keychain refused it).
    private var sessionToken: String?
    /// The access token in memory, and the session it was bought with: it's used only while that session is this one.
    private var access: (session: String, token: String, expires: Date)?
    /// Something asked for a sync while one ran: it runs once more after.
    private var syncAgain = false
    private static let log = Logger(subsystem: "com.zenbujapanese.tomo", category: "zenbu")

    public init(service: URL?, tokens: TomoZenbuTokenStore, signingOut: TomoZenbuTokenStore, directory: URL,
                session: URLSession? = nil, google: String? = TomoZenbuService.googleClientID, apple: Apple = .here(),
                language: @escaping () -> String = { TomoLanguages.shared.learner.id },
                now: @escaping () -> Date = Date.init) {
        self.service = service
        self.google = google
        self.apple = apple
        self.session = session ?? TomoZenbuAPI.session()
        self.tokens = tokens
        self.signingOut = signingOut
        self.directory = directory
        self.now = now
        self.learnerLanguage = language
        known = TomoZenbuKnown(directory: directory, now: now)
        let file = Self.load(from: directory)
        let token = tokens.load()
        let launch = Self.atLaunch(file, hasToken: token != nil)
        saved = launch.saved
        sessionToken = launch.dropToken ? nil : token
        if launch.dropToken, let token {
            waitingToSignOut.append(token)
            tokens.delete()
        }
        if launch.saved != file { save() }
    }

    /// The app's account: this build's service, the Keychain, the data folder. In a Debug build with
    /// TOMO_ZENBU_STAND_IN, the stand-in (Apple and Google too), a token in memory, and the state its words ask for
    /// (TomoZenbuStandIn).
    private static func forThisApp() -> TomoZenbuAccount {
        #if DEBUG
        if let words = TomoZenbuStandIn.words {
            TomoZenbuStandIn.startFromEnvironment()
            let tokens = TomoZenbuMemoryTokens(), signingOut = TomoZenbuMemoryTokens()
            var seed = Saved()
            if words.contains("signedin") || words.contains("withapple") {
                let apple = words.contains("withapple"), refused = words.contains("nosync")
                let email = apple ? TomoZenbuStandIn.relay : TomoZenbuStandIn.learner, id = "stand-in-" + email
                seed.account = .init(userID: id, email: email, method: apple ? .apple : .email)
                seed.sync = .init(userID: id, included: !refused, checked: Date(), synced: refused ? nil : Date())
                tokens.save(TomoZenbuStandIn.seededSession)
            }
            seed.ended = words.contains("ended")
            Self.write(seed, to: TomoStore.directory)
            let account = TomoZenbuAccount(service: TomoZenbuStandIn.url, tokens: tokens, signingOut: signingOut,
                                           directory: TomoStore.directory,
                                           google: TomoZenbuService.googleClientID ?? TomoZenbuStandIn.googleClient,
                                           apple: words.contains("apple") ? .release : .here())
            account.standInProviders = true
            account.openFromEnvironment()
            return account
        }
        #endif
        let key = TomoZenbuKeychainTokens.key(for: TomoStore.directory)
        return TomoZenbuAccount(service: TomoZenbuService.url, tokens: TomoZenbuKeychainTokens(key: key),
                                signingOut: TomoZenbuKeychainTokens(key: key + "-signing-out"),
                                directory: TomoStore.directory)
    }

    /// The app launched: a sign-out Zenbu hasn't heard about is sent again, a Known mark owed is sent, and Tomo learns
    /// which words Zenbu has as Known (#295). Nothing at all in a build without a service.
    public static func launched() {
        #if DEBUG
        let standIn = TomoZenbuStandIn.words != nil
        #else
        let standIn = false
        #endif
        launched(shared, hasService: TomoZenbuService.url != nil || standIn)
    }

    /// `launched` for an account (the app's, or a test's): its work, returned to wait on, when the build has a service.
    @discardableResult
    static func launched(_ account: TomoZenbuAccount, hasService: Bool) -> Task<Void, Never>? {
        guard hasService else { return nil }
        account.wireProgress()
        return Task {
            await account.finishSigningOut()
            await account.reachedKnowsIt()
        }
    }

    /// Tomo's progress asks this account whether Zenbu has a word as Known (rule 1 of TomoZenbuKnown) and tells it when
    /// a word reaches "knows it" (here, or arriving from iCloud): `launched` wires the app's account.
    func wireProgress() {
        TomoProgress.knownInZenbu = { [weak self] in self?.isKnownInZenbu($0) ?? false }
        TomoProgress.reachedKnowsIt = { [weak self] in Task { await self?.reachedKnowsIt() } }
    }

    /// Whether Zenbu has the word as Known, for the account signed in with sync.
    func isKnownInZenbu(_ zenbuID: String) -> Bool {
        card == .connected && known.isKnown(zenbuID, user: saved.account?.userID)
    }

    /// A word reached "knows it" (or the app launched): a sync, if the account includes it and a mark is owed.
    func reachedKnowsIt() async {
        guard card == .connected, let user = saved.account?.userID, known.owes(user: user) else { return }
        await check()
    }

    #if DEBUG
    /// Apple and Google are the stand-in's (TomoZenbuStandIn), whatever the sheet passes: the app run with
    /// TOMO_ZENBU_STAND_IN never opens their real pages.
    private var standInProviders = false

    /// TOMO_ZENBU_OPEN opens a sheet for screenshots: `signIn`, `code`, `codeError` (a wrong code), `checking`,
    /// `checkingGoogle` (back from Google), `googleError` (Zenbu refused Google's account), `signOut`, or `known` (the
    /// first-link question about the words Tomo knows, #295); deleting, signed in: `delete` (the question),
    /// `deleteSignIn`, `deleteOther` (another account refused), `deleteApple` (Apple once more), `deleting`, `deleted` or
    /// `deletedAppStore` (docs/debug-flags.md).
    private func openFromEnvironment() {
        let open = ProcessInfo.processInfo.environment["TOMO_ZENBU_OPEN"] ?? ""
        if open.hasPrefix("delet"), let account = saved.account {
            var f = Flow(step: .confirm, email: account.email, deletes: true)
            switch open {
            case "deleteSignIn": f.step = .email
            case "deleteOther": f.step = .email; f.error = "zenbu.delete.otherAccount"
            case "deleteApple": f.step = .apple
            case "deleting": f.step = .deleting
            case "deleted", "deletedAppStore": f.step = .deleted; f.appStore = open == "deletedAppStore"
            default: break
            }
            flow = f
            return
        }
        switch open {
        case "signIn": flow = Flow()
        case "code": flow = Flow(step: .code, email: TomoZenbuStandIn.learner)
        case "codeError": flow = Flow(step: .code, email: TomoZenbuStandIn.learner, error: "zenbu.error.wrongCode", tries: 1)
        case "checking": flow = Flow(step: .checking, email: TomoZenbuStandIn.learner)
        case "checkingGoogle": flow = Flow(step: .checking, waiting: .google)
        case "googleError": flow = Flow(error: "zenbu.error.unverified")
        case "signOut": confirmingSignOut = saved.account != nil
        case "known": if let user = saved.account?.userID { known.openForScreenshot(user: user) }
        default: break
        }
    }
    #endif

    // MARK: What the card shows

    public var card: Card { Self.card(saved) }

    /// Whether Settings shows the card: only while Tomo teaches the language Zenbu teaches, in a build with a service.
    public static func offered(target: String, service: URL?) -> Bool { target == language && service != nil }

    /// Tomo's lines for the card in Settings, or nil when it shows none: not `offered` here, or a pack with no `zenbu`
    /// block. The card's only gate (TomoZenbuSettings).
    public static func lines(for target: TargetPack, service: URL?) -> TargetPack.ZenbuLines? {
        offered(target: target.id, service: service) ? target.zenbu : nil
    }

    public static func card(_ saved: Saved) -> Card {
        if saved.account != nil { return saved.sync?.included == false ? .noSync : .connected }
        return saved.ended ? .ended : .signedOut
    }

    /// What Tomo says on the card.
    public static func line(_ card: Card, farewell: Farewell?, in lines: TargetPack.ZenbuLines) -> TargetPack.SpokenLine {
        switch card {
        case .signedOut:
            switch farewell {
            case .signedOut: lines.seeYou
            case .deleted: lines.stillHere
            case nil: lines.invite
            }
        case .connected: lines.linked
        case .noSync: lines.noSync
        case .ended: lines.huh
        }
    }

    /// "Synced just now", "Synced 4 min ago", "Synced yesterday"; nil before the first. As a ui key and its values.
    public static func synced(_ date: Date?, now: Date, learner: String) -> (key: String, values: [String: String])? {
        guard let date else { return nil }
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        if minutes < 1 { return ("zenbu.synced.now", [:]) }
        if minutes < 60 { return ("zenbu.synced.minutes", ["n": String(minutes)]) }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: learner)
        formatter.dateTimeStyle = .named
        return ("zenbu.synced.earlier", ["when": formatter.localizedString(for: date, relativeTo: now)])
    }

    // MARK: Signing in with an emailed code

    /// Opens the sign-in sheet.
    public func connect() {
        farewell = nil
        attempt += 1
        flow = Flow()
    }

    /// Closes the sheet. Not while the sign-in is being checked or the account deleted: those steps have no Cancel.
    /// Closing it once the account is deleted is its Done: Tomo waves, still here.
    public func cancel() {
        guard let f = flow, f.step != .checking, f.step != .deleting else { return }
        attempt += 1
        applesCode = nil
        flow = nil
        if f.step == .deleted {
            farewell = .deleted
            react(.farewell)
        }
    }

    /// An address the service could send to: something@something.something, nothing blank.
    public nonisolated static func isEmail(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespaces).range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil
    }

    /// Asks Zenbu to email a code, then shows the code step. When deleting, only to the account's own address: another
    /// would sign in to another account, or make one.
    public func sendCode(to text: String) async {
        let email = text.trimmingCharacters(in: .whitespaces)
        guard let api, var f = flow, f.step == .email, !f.busy, f.waiting == nil, Self.isEmail(email) else { return }
        if f.deletes, email.lowercased() != saved.account?.email.lowercased() { return }
        f.busy = true
        f.error = nil
        flow = f
        do {
            try await api.sendCode(email: email)
            guard let now = flow else { return }
            flow = now.moved(to: .code, email: email)
        } catch {
            guard var f = flow else { return }
            f.busy = false
            f.error = Self.message(for: error)
            flow = f
        }
    }

    /// A new code to the same address: the count of wrong ones starts again.
    public func resend() async {
        guard let api, var f = flow, f.step == .code, !f.busy else { return }
        f.busy = true
        flow = f
        do {
            try await api.sendCode(email: f.email)
            guard var next = flow?.moved(to: .code) else { return }
            next.info = "zenbu.code.resent"
            flow = next
        } catch {
            guard var f = flow else { return }
            f.busy = false
            f.info = nil
            f.error = Self.message(for: error)
            flow = f
        }
    }

    /// Back to the email step: when deleting, with every way in.
    public func useAnotherEmail() {
        guard let f = flow, f.step == .code, !f.busy else { return }
        var back = f.moved(to: .email)
        back.everyWay = f.deletes
        flow = back
    }

    /// Signs in with the code (`finish`).
    public func submit(code text: String) async {
        let code = text.filter(\.isNumber)
        guard let api, var f = flow, f.step == .code, !f.busy, !f.locked, code.count == 6 else { return }
        f.step = .checking
        f.error = nil
        f.info = nil
        flow = f
        do {
            await finish(try await api.signIn(email: f.email, code: code), method: .email)
        } catch {
            var back = f
            back.step = .code
            if case .refused(_, let reason)? = error as? TomoZenbuAPI.Failure {
                if reason == "invalid_otp" { back.tries += 1 }
                if reason == "too_many_attempts" { back.tries = Self.maxTries }
            }
            back.error = back.locked ? "zenbu.error.tooManyTries" : Self.message(for: error)
            flow = back
        }
    }

    // MARK: Signing in with Apple or Google

    /// Signs in with Google: Zenbu's nonce, Google's page in `browser` (the stand-in's, with TOMO_ZENBU_STAND_IN), the
    /// code it returns exchanged for Google's ID token, and that token to Zenbu.
    public func signInWithGoogle(browser: @escaping Browser) async {
        guard let google else { return }
        var browser = browser
        #if DEBUG
        if standInProviders { browser = TomoZenbuStandIn.google }
        #endif
        let sign = TomoZenbuGoogle(clientID: google, session: session)
        await signIn(with: .google) { nonce, checking in
            let attempt = sign.attempt(nonce: nonce)
            let back = try await browser(attempt.url, sign.scheme)
            try checking()
            return (try await sign.idToken(from: back, for: attempt), nil)
        }
    }

    /// Signs in with Apple: Zenbu's nonce, its SHA-256 to Apple through `authorize` (the stand-in's, with
    /// TOMO_ZENBU_STAND_IN), and Apple's identity token to Zenbu with the raw nonce, and the learner's name the first
    /// time.
    public func signInWithApple(authorize: @escaping Authorize) async {
        guard apple == .button else { return }
        var authorize = authorize
        #if DEBUG
        if standInProviders { authorize = TomoZenbuStandIn.apple }
        #endif
        await signIn(with: .apple) { [weak self] nonce, _ in
            let given = try await authorize(Self.hashed(nonce))
            // Kept before the sheet is checked, so an answer dropped for a closed sheet keeps it too.
            let user = TomoZenbuAPI.claims(ofJWT: given.token)["sub"] as? String
            if let name = given.name, let user { self?.applesName = (user, name) }
            let kept = self?.applesName.flatMap { $0.user == user ? $0.name : nil }
            if self?.flow?.deletes == true { self?.applesCode = given.code }
            return (given.token, given.name ?? kept)
        }
    }

    /// The name Apple gave, which it gives only on the learner's first sign-in to the app, with the Apple account it
    /// belongs to (the identity token's `sub`): kept in memory, never on disk, and sent only with that account's token,
    /// until someone signs in or out, so a refused or interrupted sign-in doesn't lose it for good.
    private var applesName: (user: String, name: TomoZenbuAPI.Name)?

    /// Apple's nonce: the SHA-256 of Zenbu's, in lower-case hex, which Apple puts in its token for Zenbu to check.
    public nonisolated static func hashed(_ nonce: String) -> String {
        SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The name Apple gave, or nil when it gave none (every sign-in after the first).
    public nonisolated static func name(_ parts: PersonNameComponents?) -> TomoZenbuAPI.Name? {
        let first = parts?.givenName?.trimmingCharacters(in: .whitespaces)
        let last = parts?.familyName?.trimmingCharacters(in: .whitespaces)
        let name = TomoZenbuAPI.Name(firstName: first?.isEmpty == false ? first : nil,
                                     lastName: last?.isEmpty == false ? last : nil)
        return name.firstName == nil && name.lastName == nil ? nil : name
    }

    /// One sheet's sign-in, counted so an answer for a sheet that was closed (or closed and opened again) is dropped.
    private var attempt = 0

    /// A sign-in with a provider, from the email step: the nonce, the provider's token (`token` calls `checking` once
    /// its own sheet is done: the step is "Signing in…" from then on, or it throws if this sheet was closed meanwhile),
    /// then Zenbu. Backing out of Apple's or Google's sheet goes back to the email step without a word; anything else
    /// says what went wrong there.
    private func signIn(with method: Method,
                        token: @MainActor (_ nonce: String, _ checking: @escaping @MainActor () throws -> Void)
                            async throws -> (token: String, name: TomoZenbuAPI.Name?)) async {
        guard let api, var f = flow, f.step == .email, !f.busy, f.waiting == nil,
              let provider = TomoZenbuAPI.Provider(rawValue: method.rawValue) else { return }
        attempt += 1
        let mine = attempt
        f.waiting = method
        f.error = nil
        f.info = nil
        flow = f
        func current() -> Bool { attempt == mine && flow != nil }
        let checking: @MainActor () throws -> Void = { [weak self] in
            guard let self, self.attempt == mine, self.flow != nil else { throw CancellationError() }
            self.flow?.step = .checking
        }
        do {
            let nonce = try await api.nonce()
            guard current() else { return }
            let given = try await token(nonce, checking)
            try checking()
            await finish(try await api.signIn(provider: provider, idToken: given.token, nonce: nonce, name: given.name),
                         method: method)
        } catch {
            guard current() else { return }
            var back = f.moved(to: .email)
            if !Self.isCancel(error) { back.error = Self.message(for: error, method: method) }
            flow = back
        }
    }

    /// The learner backed out: of Apple's sheet, Google's web sheet, or Google's own page.
    public nonisolated static func isCancel(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { return true }
        return (error as? ASAuthorizationError)?.code == .canceled
    }

    // MARK: Signed in

    /// What the learner reads when signing in fails: a ui key, by the service's `error.code`. Apple and Google failing
    /// on their side ask to try again.
    public static func message(for error: Error, method: Method = .email) -> String {
        guard let failure = error as? TomoZenbuAPI.Failure else {
            return method == .email ? "zenbu.error.other" : "zenbu.error.tryAgain"
        }
        switch failure {
        case .unreachable: return "zenbu.error.offline"
        case .refused(let status, let code):
            switch code {
            case "invalid_otp": return "zenbu.error.wrongCode"
            case "otp_expired": return "zenbu.error.codeExpired"
            case "too_many_attempts": return "zenbu.error.tooManyTries"
            case "email_unavailable": return "zenbu.error.noEmail"
            case "account_not_linked", "oauth_link_error": return "zenbu.error.otherWay"
            case "provider_not_found" where method != .email: return "zenbu.error.otherWay"
            case "invalid_email": return "zenbu.error.badEmail"
            case "validation_error": return method == .email ? "zenbu.error.badEmail" : "zenbu.error.update"
            case "invalid_nonce", "invalid_token": return "zenbu.error.tryAgain"
            case "email_not_verified": return "zenbu.error.unverified"
            case "unknown_client", "client_mismatch", "nonce_required": return "zenbu.error.update"
            default: return status == 429 ? "zenbu.error.wait" : "zenbu.error.other"
            }
        case .unreadable: return "zenbu.error.other"
        }
    }

    /// Signed in: kept, then asked once whether the account includes sync, still on "Signing in…", so the card and
    /// Tomo's reaction are right the first time. When deleting, the fresh sign-in deleting needs (`signedInToDelete`).
    private func finish(_ answer: (session: String, user: TomoZenbuAPI.User), method: Method) async {
        if flow?.deletes == true { return await signedInToDelete(answer, method: method) }
        signedIn(session: answer.session, user: answer.user, method: method)
        await check()
        flow = nil
        react(card == .noSync ? .noSync : .linked)
    }

    private func signedIn(session token: String, user: TomoZenbuAPI.User, method: Method) {
        if !tokens.save(token) {
            // Never the token itself: the learner stays signed in until Tomodachi quits, then is asked to sign in again.
            Self.log.error("The Keychain didn't keep the Zenbu session; it lasts until Tomodachi quits.")
        }
        sessionToken = token
        access = nil
        applesName = nil
        farewell = nil
        saved = Self.signingIn(saved, user: user, method: method)
        save()
        known.start(user: user.id)
    }

    /// Who's signed in now. Another account than the last one gets a fresh sync state; the same one keeps its own.
    public static func signingIn(_ saved: Saved, user: TomoZenbuAPI.User, method: Method) -> Saved {
        var s = saved
        s.account = .init(userID: user.id, email: user.email, method: method)
        s.ended = false
        if s.sync?.userID != user.id { s.sync = .init(userID: user.id) }
        return s
    }

    /// The saved state and the Keychain, made to agree at launch: a token with no account is signed out, an account
    /// with no token was signed out by Zenbu.
    public static func atLaunch(_ saved: Saved, hasToken: Bool) -> (saved: Saved, dropToken: Bool) {
        var s = saved
        if s.account != nil, !hasToken {
            s.account = nil
            s.ended = true
        }
        return (s, s.account == nil && hasToken)
    }

    // MARK: Signing out, and Zenbu ending the session

    /// Signs out on this device first, whatever the service says, then tells the service. Tomo waves. A deletion that
    /// wasn't settled is asked about first (signing in again after a deletion makes a new account): gone, the sheet says
    /// deleted; there, it signs out; no answer, it stays signed in and the delete sheet says it couldn't tell.
    public func signOut() async {
        confirmingSignOut = false
        applesName = nil
        guard let account = saved.account else { return }
        if account.unsettled == true {
            switch await isGone() {
            case .gone: return deleted(appStore: false)
            case .there: settled()
            case .unknown:
                var f = Flow(step: .confirm, email: account.email, deletes: true)
                f.error = "zenbu.delete.unsettled"
                flow = f
                return
            }
        }
        if let sessionToken { waitingToSignOut.append(sessionToken) }
        forget()
        saved.account = nil
        saved.ended = false
        save()
        farewell = .signedOut
        react(.farewell)
        await finishSigningOut()
    }

    /// Tells Zenbu about each sign-out it hasn't heard yet. A token is let go after a 2xx, or a refusal below 500 other
    /// than 429 (a 401: the session is over anyway; any other: sending it again gets the same answer); no connection,
    /// a 429 or a 5xx keeps it for the next launch or Settings visit.
    public func finishSigningOut() async {
        guard let api, !finishing else { return }
        finishing = true
        defer { finishing = false }
        var sent: Set<String> = []
        while let token = waitingToSignOut.first(where: { !sent.contains($0) }) {
            sent.insert(token)
            do { try await api.signOut(session: token) }
            catch TomoZenbuAPI.Failure.refused(let status, _) where status < 500 && status != 429 {}
            catch { continue }
            waitingToSignOut.removeAll { $0 == token }
        }
    }

    /// The sessions waiting to be signed out at Zenbu, read from and written to their own token item each time.
    private var waitingToSignOut: [String] {
        get { signingOut.load()?.split(separator: "\n").map(String.init) ?? [] }
        set {
            if newValue.isEmpty { signingOut.delete() }
            else if !signingOut.save(newValue.joined(separator: "\n")) { Self.log.error("A sign-out couldn't be kept") }
        }
    }

    /// Zenbu said the session is over: signed out here, with the card asking to sign in again. After a deletion that
    /// wasn't settled, the account is gone.
    private func ended() {
        if saved.account?.unsettled == true { return deleted(appStore: false) }
        forget()
        saved.account = nil
        saved.ended = true
        save()
        react(.ended)
    }

    private func forget() {
        tokens.delete()
        sessionToken = nil
        access = nil
    }

    // MARK: Deleting the account (#313)

    /// Opens the sheet at the question: delete the account, after signing in again.
    public func askToDelete() {
        guard let account = saved.account else { return }
        farewell = nil
        attempt += 1
        applesCode = nil
        flow = Flow(step: .confirm, email: account.email, deletes: true)
    }

    /// The learner said yes: the sheet signs them in again, the account's own way first, its address filled in. After
    /// a deletion that wasn't settled, Zenbu is asked first: gone, the sheet says so and nothing is sent to sign in.
    public func confirmDelete() async {
        guard var f = flow, f.deletes, f.step == .confirm, !f.busy, saved.account != nil else { return }
        if saved.account?.unsettled == true {
            f.busy = true
            f.error = nil
            flow = f
            let gone = await isGone()
            if gone == .gone { return deleted(appStore: false) }
            if gone == .there { settled() }
            guard var now = flow, now.deletes, now.step == .confirm else { return }
            if gone == .unknown {
                now.busy = false
                now.error = "zenbu.delete.unsettled"
                flow = now
                return
            }
            f = now
        }
        guard let account = saved.account else { return }
        var next = f.moved(to: .email, email: account.email)
        next.everyWay = false
        flow = next
    }

    /// "Use another way": the email step shows every way in.
    public func showEveryWay() {
        guard flow?.deletes == true, flow?.step == .email else { return }
        flow?.everyWay = true
    }

    /// The ways in when signing in again to delete: the account's own first, and the others (`more`) only when asked
    /// for, or at once when the account's own can't be here (Apple's note in its button's place, no Google client).
    public nonisolated static func ways(own: Method, apple: Apple, google: Bool, everyWay: Bool)
        -> (shown: [Method], more: Bool) {
        let all = [own] + [Method.apple, .google, .email].filter { $0 != own && ($0 != .google || google) }
        let ownHere = own == .email || (own == .apple && apple == .button) || (own == .google && google)
        return everyWay || !ownHere ? (all, false) : ([own], all.count > 1)
    }

    /// The code of a fresh Sign in with Apple, for `DELETE /v1/me` only: in memory, while deleting, never logged.
    private var applesCode: String?

    /// The fresh sign-in deleting needs. Another account's is refused, and its new session signed out at Zenbu. The
    /// account's own replaces this device's session, which is signed out at Zenbu, and the account is deleted, with
    /// Apple's code at once if this sign-in was Apple's.
    private func signedInToDelete(_ answer: (session: String, user: TomoZenbuAPI.User), method: Method) async {
        let code = method == .apple ? applesCode : nil
        applesCode = nil
        guard flow != nil, let account = saved.account, answer.user.id == account.userID else {
            waitingToSignOut.append(answer.session)
            if let f = flow, let account = saved.account {
                var back = f.moved(to: .email, email: account.email)
                back.error = "zenbu.delete.otherAccount"
                flow = back
            } else {
                flow = nil
            }
            await finishSigningOut()
            return
        }
        if let earlier = sessionToken, earlier != answer.session { waitingToSignOut.append(earlier) }
        signedIn(session: answer.session, user: answer.user, method: method)
        await delete(appleCode: code)
        await finishSigningOut()
    }

    /// Zenbu asked for a fresh Sign in with Apple: Apple's sheet, then `DELETE /v1/me` with its code. Backing out, or
    /// Apple failing, deletes nothing and says so.
    public func deleteWithApple(authorize: @escaping Authorize) async {
        guard apple == .button, var f = flow, f.deletes, f.step == .apple, f.waiting == nil else { return }
        var authorize = authorize
        #if DEBUG
        if standInProviders { authorize = TomoZenbuStandIn.apple }
        #endif
        attempt += 1
        let mine = attempt
        f.waiting = .apple
        f.error = nil
        flow = f
        do {
            // Apple's token isn't sent anywhere here, so its nonce is only this device's.
            let code = try await authorize(Self.hashed(UUID().uuidString)).code
            guard attempt == mine, flow != nil else { return }
            guard let code, !code.isEmpty else { throw ASAuthorizationError(.invalidResponse) }
            await delete(appleCode: code)
        } catch {
            guard attempt == mine, flow != nil else { return }
            var back = f.moved(to: .apple)
            back.error = "zenbu.delete.apple.cancelled"
            flow = back
        }
    }

    /// `DELETE /v1/me` with the learner's yes, and Apple's code when there is one, then what the answer asks for. Each
    /// refusal deletes nothing: Apple's ask for Apple once more, a stale sign-in for signing in again, and the rest go
    /// back to the question, saying what went wrong. An answer that never came, or one that doesn't say `deleted`, is
    /// asked about (`isGone`); with no answer to that either, the deletion is kept as unsettled. Zenbu ending the
    /// session signs out here, as it does anywhere.
    private func delete(appleCode: String?) async {
        guard let api, let f = flow, f.deletes else { return }
        flow = f.moved(to: .deleting)
        var back = f.moved(to: .confirm)
        var sent = false
        do {
            var token = try await accessToken()
            sent = true
            var appStore = false
            do {
                appStore = try await api.deleteAccount(access: token, appleCode: appleCode)
            } catch TomoZenbuAPI.Failure.refused(401, _) {
                access = nil
                token = try await accessToken()
                appStore = try await api.deleteAccount(access: token, appleCode: appleCode)
            }
            return deleted(appStore: appStore)
        } catch TomoZenbuAPI.Failure.refused(_, "apple_authorization_needed") {
            back = f.moved(to: .apple)
        } catch TomoZenbuAPI.Failure.refused(_, "apple_account_mismatch") {
            back = f.moved(to: .apple)
            back.error = "zenbu.delete.otherAccount"
        } catch TomoZenbuAPI.Failure.refused(_, let code) where code == "apple_authorization_invalid"
                    || code == "apple_unavailable" {
            back = f.moved(to: .apple)
            back.error = "zenbu.delete.apple.cancelled"
        } catch TomoZenbuAPI.Failure.refused(403, "sign_in_again") {
            back = f.moved(to: .email, email: saved.account?.email)
            back.error = "zenbu.delete.nothing"
        } catch TomoZenbuAPI.Failure.refused(503, "billing_unavailable") {
            back.error = "zenbu.delete.billing"
        } catch let failure as TomoZenbuAPI.Failure where sent && Self.mayHaveDeleted(failure) {
            switch await isGone() {
            case .gone: return deleted(appStore: false)
            case .there: back.error = failure == .unreachable ? "zenbu.error.offline" : "zenbu.error.other"
            case .unknown:
                access = nil   // a token from before can't say the account is still there
                saved.account?.unsettled = true
                save()
                back.error = "zenbu.delete.unsettled"
            }
        } catch TomoZenbuAPI.Failure.unreachable {
            back.error = "zenbu.error.offline"
        } catch is SessionEnded {
            flow = nil
            return ended()
        } catch {
            back.error = Self.message(for: error)
        }
        flow = back
    }

    /// A failure that may have come after the account was deleted: no answer, one that can't be read, or a 5xx
    /// (Zenbu's API doesn't say a 500 deleted nothing). `apple_unavailable` and `billing_unavailable` say nothing was
    /// deleted, and are caught before this.
    static func mayHaveDeleted(_ failure: TomoZenbuAPI.Failure) -> Bool {
        switch failure {
        case .unreachable, .unreadable: return true
        case .refused(let status, _): return status >= 500
        }
    }

    /// Whether a deletion went through, when its answer didn't say.
    enum Gone: Equatable { case gone, there, unknown }

    /// Whether the account is gone, by asking for an access token for this session: a 401, the account and its
    /// sessions are gone; a token, it's there; anything else (no connection, a 429 or 5xx), unknown.
    private func isGone() async -> Gone {
        guard let api, let session = sessionToken else { return .unknown }
        do {
            _ = try await api.accessToken(session: session)
            return .there
        } catch TomoZenbuAPI.Failure.refused(401, _) {
            return .gone
        } catch {
            return .unknown
        }
    }

    /// The account turned out to be there: nothing was deleted.
    private func settled() {
        guard saved.account?.unsettled != nil else { return }
        saved.account?.unsettled = nil
        save()
    }

    /// Zenbu deleted the account: signed out on this device, its sync and Known-words state dropped with it (signing in again makes a
    /// new account), and Tomo's data kept. The sheet says so, and that Apple keeps billing an App Store subscription.
    private func deleted(appStore: Bool) {
        applesCode = nil
        applesName = nil
        if let user = saved.account?.userID { known.deleted(user: user) }
        forget()
        saved = Saved()
        save()
        var done = (flow ?? Flow(deletes: true)).moved(to: .deleted)
        done.appStore = appStore
        flow = done
        react(.farewell)
    }

    // MARK: Sync

    /// Settings showed: a sign-out Zenbu hasn't heard about is sent again, a deletion that wasn't settled is asked about
    /// (gone: the sheet says the account is deleted), and sync is asked about if the last answer is old.
    public func settingsAppeared() async {
        await finishSigningOut()
        if saved.account?.unsettled == true {
            switch await isGone() {
            case .gone: return deleted(appStore: false)
            case .there: settled()
            case .unknown: return
            }
        }
        // The first-link question, while it's unanswered: asked again here after a relaunch (#295).
        if card == .connected, let user = saved.account?.userID { known.askIfReady(user: user) }
        guard Self.needsCheck(saved, now: now()) else { return }
        await check()
    }

    /// The learner pressed Sync now.
    public func syncNow() async { await check() }

    /// The first-link question's yes: Tomo's earlier words are marked Known, now (#295).
    public func markEarlier() async {
        known.markEarlier()
        react(.marked)
        await check()
    }

    /// The first-link question's "Not now": nothing is marked, and it's asked again only from the account's rows.
    public func notNow() {
        known.notNow()
        react(.notNow)
    }

    /// Whether to ask about sync: signed in, and never asked, or over `checkAfter` ago.
    public static func needsCheck(_ saved: Saved, now: Date) -> Bool {
        guard saved.account != nil else { return false }
        guard let checked = saved.sync?.checked else { return true }
        return now.timeIntervalSince(checked) > checkAfter
    }

    /// A sync (TomoZenbuKnown's), with one more after it if something asked meanwhile. Its answers count only for the
    /// account that asked, and its requests go only with that account's session: each send (a 401's retry too) checks
    /// that the account and session are still the ones it started with, so one account's marks never reach another's.
    func check() async {
        guard !syncing else {
            syncAgain = true
            return
        }
        repeat {
            syncAgain = false
            await checkOnce()
        } while syncAgain
    }

    private func checkOnce() async {
        guard let api, let user = saved.account?.userID else { return }
        let session = sessionToken
        syncing = true
        defer { syncing = false }
        var included: Bool?
        /// The access token for this sync's account and session, or CancellationError once either changed.
        func accessForThisSync() async throws -> String {
            let token = try await accessToken()
            guard saved.account?.userID == user, sessionToken == session else { throw CancellationError() }
            settled()   // Zenbu gave this session a token: the account is there
            return token
        }
        do {
            try await known.sync(user: user) { request in
                do {
                    return try await api.sync(access: try await accessForThisSync(), request)
                } catch TomoZenbuAPI.Failure.refused(401, _) {
                    self.access = nil
                    return try await api.sync(access: try await accessForThisSync(), request)
                }
            }
            included = true
        } catch TomoZenbuAPI.Failure.refused(402, "subscription_required") {
            included = false
        } catch is SessionEnded {
            if saved.account?.userID == user { ended() }
            return
        } catch {
            return   // no connection, a refusal, or the session changed while asking: the card stays as it was
        }
        guard saved.account?.userID == user, let included else { return }
        var sync = saved.sync?.userID == user ? saved.sync! : .init(userID: user)
        sync.included = included
        sync.checked = now()
        if included { sync.synced = now() }
        saved.sync = sync
        save()
    }

    private struct SessionEnded: Error {}

    /// The access token: the one in memory while it's this session's and has over a minute left, else a new one for the
    /// session. An answer that comes back after the session changed (signed out, or another account signed in while it
    /// was asked for) is dropped, never kept or used: `check` lets the cancellation go without a word.
    private func accessToken() async throws -> String {
        guard let api, let session = sessionToken else { throw SessionEnded() }
        if let access, access.session == session, access.expires.timeIntervalSince(now()) > 60 { return access.token }
        let fresh: (token: String, expires: Date)
        do {
            fresh = try await api.accessToken(session: session)
        } catch TomoZenbuAPI.Failure.refused(401, _) {
            guard sessionToken == session else { throw CancellationError() }
            throw SessionEnded()
        }
        guard sessionToken == session else { throw CancellationError() }
        access = (session, fresh.token, fresh.expires)
        return fresh.token
    }

    private var api: TomoZenbuAPI? {
        service.map { TomoZenbuAPI(baseURL: $0, language: learnerLanguage(), session: session) }
    }

    private func react(_ kind: Moment.Kind) {
        moment = Moment(kind: kind, count: moment.count + 1)
    }

    /// Leaving Settings: Tomo's goodbye is over.
    public func settingsLeft() { farewell = nil }

    // MARK: The file

    static func file(in directory: URL) -> URL { directory.appendingPathComponent("zenbu-account.json") }

    // Dates are written as Date holds them (Foundation's default), seconds since 2001, so what's read back equals what
    // was written to the last bit. Seconds since 1970 add 978,307,200 and can round the last bit away; ISO 8601 drops
    // the fraction.
    static func load(from directory: URL) -> Saved {
        guard let data = try? Data(contentsOf: file(in: directory)),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return Saved() }
        return saved
    }

    static func write(_ saved: Saved, to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: file(in: directory), options: .atomic)
    }

    private func save() { Self.write(saved, to: directory) }
}

// MARK: - Where the session token is kept

/// The session token's home: the Keychain in the app, memory for the stand-in and the tests.
@MainActor
public protocol TomoZenbuTokenStore: AnyObject {
    func load() -> String?
    /// False if it couldn't be kept.
    @discardableResult func save(_ token: String) -> Bool
    func delete()
}

/// The Keychain: this device only, after the first unlock, in the data protection keychain (Keychain.Access).
public final class TomoZenbuKeychainTokens: TomoZenbuTokenStore {
    let key: String
    public init(key: String) { self.key = key }

    /// The item for the session that goes with a data folder's `zenbu-account.json`: `zenbu-session` for the app's own
    /// folder, and an item of its own for any other (TOMO_DATA_DIR), named by its path. The file and the token are
    /// made to agree at launch, so a run on a temporary folder would otherwise drop this build's real session.
    public static func key(for directory: URL, appFolder: URL = TomoStore.defaultDirectory) -> String {
        let path = directory.standardizedFileURL.path
        guard path != appFolder.standardizedFileURL.path else { return "zenbu-session" }
        let hash = SHA256.hash(data: Data(path.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return "zenbu-session-" + hash
    }

    public func load() -> String? { Keychain.load(key: key, access: .afterFirstUnlock) }
    @discardableResult public func save(_ token: String) -> Bool { Keychain.save(key: key, value: token, access: .afterFirstUnlock) }
    public func delete() { Keychain.delete(key: key, access: .afterFirstUnlock) }
}

/// Memory only: gone when the app quits.
public final class TomoZenbuMemoryTokens: TomoZenbuTokenStore {
    public private(set) var token: String?
    public init(_ token: String? = nil) { self.token = token }
    public func load() -> String? { token }
    @discardableResult public func save(_ token: String) -> Bool { self.token = token; return true }
    public func delete() { token = nil }
}
