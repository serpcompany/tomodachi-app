import AuthenticationServices
import SwiftUI

// MARK: - Tomo's Zenbu card, at the top of Settings (#294, design C: "Tomo introduces it")
//
// Tomo asks the learner to connect their Zenbu account, in its own words from the target pack (`TargetPack.zenbu`),
// and reacts as they go: glad once it's connected, fine when the account has no sync, puzzled when Zenbu signed them
// out, waving when they sign out, still here when they delete the account. Sync isn't mentioned until they've signed
// in. Once they have, the account's rows sit under the card (who, how, Sync now) with Sign out and Delete Zenbu
// account (#313). The same card on the iPhone (centred, a section of its own) and the Mac (two columns). The sheet
// signs in with Apple (its button, or the note in its place), Google, or an emailed code, in that order (#312); when
// deleting, the account's own way first (its other steps: TomoZenbuDelete.swift). Once Zenbu has been read the first
// time, the card asks once whether to mark the words Tomo already knew as Known in Zenbu too, with Tomo saying it knows
// them (#295, TomoZenbuKnown). What the card shows and what it does are TomoZenbuAccount's; these files only draw them,
// and hand the account the system's sheets for Apple and Google.

/// The card and the account's rows, for the top of `TomoSettingsScreen`: nothing unless Zenbu is offered here.
struct TomoZenbuSettings: View {
    @ObservedObject var account = TomoZenbuAccount.shared
    @ObservedObject var lang = TomoLanguages.shared

    var body: some View {
        if let lines = TomoZenbuAccount.lines(for: lang.target, service: account.service) {
            Section { TomoZenbuCard(account: account, known: account.known, lines: lines) }
            if let signedIn = account.saved.account { rows(signedIn) }
        }
    }

    private func ui(_ key: String, _ args: [String: String] = [:]) -> String { lang.learner(key, args) }
    private var includesSync: Bool { account.saved.sync?.included != false }

    @ViewBuilder private func rows(_ signedIn: TomoZenbuAccount.Saved.Account) -> some View {
        Section {
            LabeledContent(ui("zenbu.signedInAs"), value: signedIn.email)
            LabeledContent(ui("zenbu.signedInWith"), value: ui("zenbu.with.\(signedIn.method.rawValue)"))
            if includesSync {
                #if os(macOS)
                LabeledContent { syncButton } label: { TomoZenbuSynced(account: account) }
                #else
                Button { Task { await account.syncNow() } } label: {
                    LabeledContent { TomoZenbuSynced(account: account) } label: { Text(ui("zenbu.syncNow")) }
                }
                .disabled(account.syncing)
                .accessibilityIdentifier("zenbu.syncNow")
                #endif
            }
            if includesSync { TomoZenbuAskAgain(account: account, known: account.known) }
            #if os(macOS)
            Button(ui("zenbu.signOut.more")) { account.confirmingSignOut = true }
                .buttonStyle(.link)
                .accessibilityIdentifier("zenbu.signOut")
            Button(ui("zenbu.delete")) { account.askToDelete() }
                .buttonStyle(.link).foregroundStyle(.red)
                .accessibilityIdentifier("zenbu.delete")
            #endif
        } header: {
            Text(ui("zenbu.section"))
        } footer: {
            if includesSync { Text(ui("zenbu.promise")).font(.caption).foregroundStyle(.secondary) }
        }
        #if os(iOS)
        Section {
            Button(ui("zenbu.signOut")) { account.confirmingSignOut = true }
                .accessibilityIdentifier("zenbu.signOut")
        }
        Section {
            Button(ui("zenbu.delete"), role: .destructive) { account.askToDelete() }
                .accessibilityIdentifier("zenbu.delete")
        }
        #endif
    }

    private var syncButton: some View {
        Button(ui("zenbu.syncNow")) { Task { await account.syncNow() } }
            .disabled(account.syncing)
            .accessibilityIdentifier("zenbu.syncNow")
    }
}

/// "Synced 4 min ago": the time since the last sync, kept current while it shows.
struct TomoZenbuSynced: View {
    @ObservedObject var account: TomoZenbuAccount
    @ObservedObject var lang = TomoLanguages.shared

    var body: some View {
        TimelineView(.everyMinute) { context in
            Text(Self.text(account, now: context.date, lang: lang) ?? "")
        }
    }

    static func text(_ account: TomoZenbuAccount, now: Date, lang: TomoLanguages) -> String? {
        if account.syncing { return lang.learner("zenbu.syncing") }
        guard let synced = TomoZenbuAccount.synced(account.saved.sync?.synced, now: now, learner: lang.learner.id)
        else { return nil }
        return lang.learner(synced.key, synced.values)
    }
}

/// After "Not now", the first-link question again, when the learner asks for it (#295).
struct TomoZenbuAskAgain: View {
    @ObservedObject var account: TomoZenbuAccount
    @ObservedObject var known: TomoZenbuKnown
    @ObservedObject var lang = TomoLanguages.shared

    var body: some View {
        if known.canAskAgain(user: account.saved.account?.userID) {
            Button(lang.learner("zenbu.known.askAgain")) { known.askAgain() }
                #if os(macOS)
                .buttonStyle(.link)
                #endif
                .accessibilityIdentifier("zenbu.known.askAgain")
        }
    }
}

/// The card: Tomo saying its line, a title, a sentence, and the button for what comes next.
struct TomoZenbuCard: View {
    @ObservedObject var account: TomoZenbuAccount
    @ObservedObject var known: TomoZenbuKnown
    @ObservedObject var lang = TomoLanguages.shared
    let lines: TargetPack.ZenbuLines

    private func ui(_ key: String) -> String { lang.learner(key) }
    private var card: TomoZenbuAccount.Card { account.card }
    /// The first-link question, while it's asked: how many words Tomo knew that Zenbu doesn't have.
    private var asking: Int? { card == .connected ? known.asking : nil }

    var body: some View {
        content
            .task { await account.settingsAppeared() }
            .onDisappear { account.settingsLeft() }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("zenbu.card")
    }

    @ViewBuilder private var content: some View {
        #if os(macOS)
        HStack(alignment: .center, spacing: 14) {
            tomo(size: 120)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                bodyText.font(.callout).foregroundStyle(.secondary)
                if asking != nil {
                    HStack(spacing: 8) {
                        markButton
                        notNowButton.controlSize(.large)
                    }
                    .padding(.top, 4)
                } else if let action {
                    Button(ui(action.key)) { action.run() }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .padding(.top, 4)
                        .accessibilityIdentifier("zenbu.connect")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        #else
        VStack(spacing: 6) {
            tomo(size: 150)
            Text(title).font(.title3.bold())
            bodyText.font(.subheadline).foregroundStyle(.secondary)
            if asking != nil {
                markButton.padding(.top, 6)
                notNowButton.buttonStyle(.borderless)
            } else if let action {
                Button { action.run() } label: { Text(ui(action.key)).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .padding(.top, 6)
                    .accessibilityIdentifier("zenbu.connect")
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        #endif
    }

    /// Tomo under its bubble, on a square canvas, as every host of Tomo draws it (docs/character.md). The canvas keeps
    /// room above Tomo for its hops and toppers, so the bubble reaches down into it (`TomoZenbuSays.overlap`).
    private func tomo(size: CGFloat) -> some View {
        VStack(spacing: -size * TomoZenbuSays.overlap) {
            TomoZenbuSays(line: asking != nil ? lines.knows : TomoZenbuAccount.line(card, farewell: account.farewell, in: lines))
                .zIndex(1)
            TomoZenbuTomo(moment: account.moment, card: card, asking: asking != nil).frame(width: size, height: size)
        }
        .frame(minWidth: 150)
    }

    /// The question's yes: Tomo's earlier words are marked Known in Zenbu.
    private var markButton: some View {
        Button { Task { await account.markEarlier() } } label: {
            Text(ui("zenbu.known.yes"))
                #if os(iOS)
                .frame(maxWidth: .infinity)
                #endif
        }
        .buttonStyle(.borderedProminent).controlSize(.large)
        .accessibilityIdentifier("zenbu.known.yes")
    }

    private var notNowButton: some View {
        Button(ui("zenbu.known.notNow")) { account.notNow() }
            .accessibilityIdentifier("zenbu.known.notNow")
    }

    private var title: String {
        if let asking { return lang.learner.counted("zenbu.known.title", asking) }
        return switch card {
        case .signedOut: ui("zenbu.card.signedOut.title")
        case .connected: ui("zenbu.card.connected.title")
        case .noSync: ui("zenbu.card.noSync.title")
        case .ended: ui("zenbu.card.ended.title")
        }
    }

    @ViewBuilder private var bodyText: some View {
        if asking != nil {
            Text(ui("zenbu.known.body"))
        } else {
            cardText
        }
    }

    @ViewBuilder private var cardText: some View {
        switch card {
        case .signedOut: Text(ui("zenbu.card.signedOut.body"))
        case .noSync: Text(ui("zenbu.card.noSync.body"))
        case .ended: Text(ui("zenbu.card.ended.body"))
        case .connected:
            TimelineView(.everyMinute) { context in
                let email = account.saved.account?.email ?? ""
                let synced = TomoZenbuSynced.text(account, now: context.date, lang: lang)
                Text([email, synced].compactMap { $0 }.joined(separator: " · "))
            }
        }
    }

    private var action: (key: String, run: () -> Void)? {
        switch card {
        case .signedOut: ("zenbu.card.connect", { account.connect() })
        case .ended: ("zenbu.signInAgain", { account.connect() })
        case .connected, .noSync: nil
        }
    }
}

/// Tomo's words in a speech bubble: what it says, in the language it speaks, with what it means under it.
struct TomoZenbuSays: View {
    @ObservedObject var lang = TomoLanguages.shared
    let line: TargetPack.SpokenLine

    /// How far into Tomo's canvas the bubble reaches, as a share of its side: about the room kept above Tomo's head.
    static let overlap: CGFloat = 0.2

    var body: some View {
        VStack(spacing: 0) {
            Text(line.say).font(.system(.headline, design: .rounded).bold())
            Text(line.translation(lang.learner.id)).font(.caption2)
                .foregroundStyle(Color(red: 0.42, green: 0.42, blue: 0.47))
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .foregroundStyle(Color(red: 0.1, green: 0.1, blue: 0.13))
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 16).fill(.white)
                RoundedRectangle(cornerRadius: 2).fill(.white).frame(width: 12, height: 12)
                    .rotationEffect(.degrees(45)).offset(y: 6)
            }
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        }
        .padding(.bottom, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(line.say), \(line.translation(lang.learner.id))")
    }
}

/// The learner's own Tomo, live, reacting to what just happened on the card.
struct TomoZenbuTomo: View {
    let moment: TomoZenbuAccount.Moment
    let card: TomoZenbuAccount.Card
    /// The first-link question shows: Tomo is proud of the words it knows.
    var asking = false
    /// Tomo waves as it appears (the sheet that says the account is deleted).
    var greets = false
    @ObservedObject var game = TomoGame.shared
    @State private var blob = TomoBlob(look: nil, material: .own, motion: .shared)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
            Canvas { ctx, size in
                blob.frameDate = timeline.date
                blob.step()
                blob.draw(ctx, size: size)
            }
        }
        .onAppear {
            blob.setGrowth(game.growthStep)
            settle(card)
            if greets { blob.greet() }
            blob.talk()
        }
        .onChange(of: card) { _, now in settle(now) }
        .onChange(of: moment) { _, now in react(now.kind) }
        .onChange(of: asking) { _, now in if now { blob.emote(.proud); blob.talk() } }
        .accessibilityHidden(true)
    }

    /// How Tomo looks while the card stays as it is: puzzled while Zenbu has signed the learner out.
    private func settle(_ card: TomoZenbuAccount.Card) {
        blob.setState(card == .ended ? .question : .idle)
    }

    private func react(_ kind: TomoZenbuAccount.Moment.Kind?) {
        switch kind {
        case .linked: blob.setState(.finished, force: true); blob.emote(.proud)
        case .noSync: blob.emote(.wink)
        case .ended: blob.setState(.question, force: true)
        case .farewell: blob.greet()
        case .marked: blob.setState(.finished, force: true); blob.emote(.happy)
        case .notNow: blob.emote(.wink)
        case nil: return
        }
        blob.talk()
    }
}

// MARK: - The sheets: signing in, and the sign-out question

extension View {
    /// The Zenbu sheets and the sign-out question, for the screen that shows `TomoZenbuSettings`.
    func tomoZenbuSheets() -> some View { modifier(TomoZenbuSheets()) }
}

private struct TomoZenbuSheets: ViewModifier {
    @ObservedObject var account = TomoZenbuAccount.shared
    @ObservedObject var lang = TomoLanguages.shared

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(get: { account.flow != nil }, set: { if !$0 { account.cancel() } })) {
                TomoZenbuSignIn(account: account)
            }
            .alert(lang.learner("zenbu.signOut.title"), isPresented: $account.confirmingSignOut) {
                Button(lang.learner("zenbu.signOut"), role: .destructive) { Task { await account.signOut() } }
                Button(lang.learner("zenbu.cancel"), role: .cancel) {}
            } message: {
                Text(lang.learner("zenbu.signOut.body"))
            }
    }
}

/// The sign-in sheet: Apple, Google, or an email address and then the code Zenbu sent to it; then "Signing in…". The
/// same sheet deletes the account: the question, signing in again, and what Zenbu said (TomoZenbuDelete.swift).
struct TomoZenbuSignIn: View {
    @ObservedObject var account: TomoZenbuAccount
    @ObservedObject var lang = TomoLanguages.shared
    @State private var email = ""
    @State private var code = ""
    @FocusState private var focused: Bool
    @Environment(\.webAuthenticationSession) private var web
    @Environment(\.authorizationController) var authorization
    @Environment(\.colorScheme) private var colorScheme

    func ui(_ key: String, _ args: [String: String] = [:]) -> String { lang.learner(key, args) }
    var flow: TomoZenbuAccount.Flow { account.flow ?? .init() }
    /// A request or a provider is out: nothing else starts meanwhile.
    var working: Bool { flow.busy || flow.waiting != nil }
    /// The steps with no Cancel: a request that has to finish.
    private var bare: Bool { [.checking, .deleting, .deleted].contains(flow.step) }
    /// Apple's or Google's button shows above the email.
    private var providers: Bool { account.apple == .button || account.google != nil }

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if !bare {
                    Button(ui("zenbu.cancel")) { account.cancel() }.keyboardShortcut(.cancelAction)
                }
            }
            .padding([.horizontal, .top], 20)
            ScrollView { steps.padding(20) }
        }
        .frame(width: 400, height: 500)   // Apple's note, Google and the email, with no scrolling
        .interactiveDismissDisabled(flow.step == .checking || flow.step == .deleting)
        #else
        NavigationStack {
            ScrollView { steps.padding(20) }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if !bare {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(ui("zenbu.cancel")) { account.cancel() }
                        }
                    }
                }
        }
        .interactiveDismissDisabled(flow.step == .checking || flow.step == .deleting)
        #endif
    }

    private var title: String {
        switch flow.step {
        case .email, .apple: ui(flow.deletes ? "zenbu.delete.signIn.title" : "zenbu.signIn.title")
        case .code: ui("zenbu.code.title")
        case .checking where flow.deletes: ui("zenbu.delete.signIn.title")
        case .checking: ui(flow.waiting == nil ? "zenbu.code.title" : "zenbu.signIn.title")
        case .confirm, .deleting, .deleted: ui("zenbu.section")
        }
    }

    @ViewBuilder private var steps: some View {
        switch flow.step {
        case .email: if flow.deletes { signInToDelete } else { emailStep }
        case .code: codeStep
        case .checking: waiting("zenbu.signingIn")
        case .confirm: confirmStep
        case .apple: appleStep
        case .deleting: waiting("zenbu.deleting")
        case .deleted: deletedStep
        }
    }

    private var emailStep: some View {
        VStack(spacing: 14) {
            if let lines = lang.target.zenbu {
                VStack(spacing: -110 * TomoZenbuSays.overlap) {
                    TomoZenbuSays(line: lines.invite).zIndex(1)
                    TomoZenbuTomo(moment: account.moment, card: .signedOut).frame(width: 110, height: 110)
                }
            }
            way(.apple)
            way(.google)
            if providers { or }
            emailWay
            messages
        }
        .onAppear {
            if email.isEmpty { email = flow.email }
            // On the iPhone the keyboard would cover Apple's and Google's buttons: it waits for a tap on the field.
            #if os(macOS)
            focused = true
            #else
            focused = !providers
            #endif
        }
    }

    /// Signing in again to delete: the account's own way first, and the others only when asked for
    /// (`TomoZenbuAccount.ways`). The address is the account's, filled in and read-only.
    private var signInToDelete: some View {
        let ways = TomoZenbuAccount.ways(own: account.saved.account?.method ?? .email, apple: account.apple,
                                         google: account.google != nil, everyWay: flow.everyWay)
        return VStack(spacing: 14) {
            Text(ui("zenbu.delete.signIn.body", ["email": account.saved.account?.email ?? flow.email]))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            messages.frame(maxWidth: .infinity, alignment: .leading)
            ForEach(ways.shown, id: \.self) { way($0) }
            if ways.more {
                Button(ui("zenbu.delete.otherWays")) { account.showEveryWay() }
                    .buttonStyle(.borderless)
                    .font(.subheadline)
                    .disabled(working)
                    .accessibilityIdentifier("zenbu.otherWays")
            }
        }
        .onAppear { email = account.saved.account?.email ?? flow.email }
    }

    /// One way in: Apple's button (or the note in its place), Google's, or the email and its button.
    @ViewBuilder private func way(_ method: TomoZenbuAccount.Method) -> some View {
        switch method {
        case .apple:
            switch account.apple {
            case .button: appleButton(action: signInWithApple)
            case .debugNote: note("zenbu.signIn.debugNote")
            case .macNote: note("zenbu.signIn.macNote")
            }
        case .google: if account.google != nil { googleButton }
        case .email: emailWay
        }
    }

    private var emailWay: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(ui("zenbu.email.label")).font(.subheadline.weight(.semibold))
                TextField(ui("zenbu.email.placeholder"), text: $email)
                    .textContentType(.emailAddress)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.send)
                    #endif
                    .focused($focused)
                    .onSubmit { send() }
                    .textFieldStyle(.roundedBorder)
                    .disabled(flow.deletes)   // deleting: the code goes only to the account's own address
                    .accessibilityIdentifier("zenbu.email")
            }
            big(ui("zenbu.email.send"), busy: flow.busy, disabled: !TomoZenbuAccount.isEmail(email) || flow.waiting != nil) {
                send()
            }
            .accessibilityIdentifier("zenbu.send")
        }
    }

    private func send() {
        guard TomoZenbuAccount.isEmail(email), !working else { return }
        Task { await account.sendCode(to: email) }
    }

    // MARK: Apple and Google

    /// Apple's own button, drawn by Apple in the learner's language; the tap is this button's, which asks Zenbu for a
    /// nonce first (Apple's button wants its request at once). VoiceOver reads it as this one button.
    func appleButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            TomoAppleButtonFace(dark: colorScheme == .dark)
                .id(colorScheme)   // Apple's style is fixed when the button is made
                .frame(maxWidth: .infinity)
                .frame(height: Self.height)
                .opacity(flow.waiting == .apple ? 0.6 : 1)
                .overlay { if flow.waiting == .apple { ProgressView() } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(working)
        // VoiceOver gets this one button: the system control inside would answer it too, whatever it's told.
        .accessibilityRepresentation {
            Button(ui("zenbu.signIn.apple"), action: action).disabled(working)
        }
        .accessibilityIdentifier("zenbu.apple")
    }

    private func signInWithApple() {
        guard !working else { return }
        let authorize = appleSheet
        Task { await account.signInWithApple(authorize: authorize) }
    }

    /// Apple's sheet, for the nonce's SHA-256: its identity token, the learner's name when Apple gives it, and the
    /// authorization code, which only deleting the account keeps.
    var appleSheet: TomoZenbuAccount.Authorize {
        let authorization = authorization
        return { hashed in
            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.requestedScopes = [.email, .fullName]
            request.nonce = hashed
            guard case .appleID(let credential) = try await authorization.performRequest(request),
                  let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }), !token.isEmpty
            else { throw ASAuthorizationError(.invalidResponse) }
            return (token, TomoZenbuAccount.name(credential.fullName),
                    credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) })
        }
    }

    /// Sign in with Google: an outlined button in the card's colour, as the mockups draw it (the Mac's standard one).
    private var googleButton: some View {
        let waiting = flow.waiting == .google
        return Button(action: signInWithGoogle) {
            ZStack {
                Text(ui("zenbu.signIn.google")).opacity(waiting ? 0 : 1)
                if waiting { ProgressView().controlSize(.small) }
            }
            .frame(maxWidth: .infinity)
            #if os(iOS)
            .font(.body.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(minHeight: Self.height)
            .background(.background.secondary, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
            .contentShape(.rect)
            .opacity(working && !waiting ? 0.4 : 1)
            #endif
        }
        #if os(iOS)
        .buttonStyle(.plain)
        #else
        .buttonStyle(.bordered).controlSize(.large)
        #endif
        .disabled(working)
        .accessibilityIdentifier("zenbu.google")
    }

    private func signInWithGoogle() {
        guard !working else { return }
        let web = web
        Task {
            await account.signInWithGoogle { page, scheme in
                try await web.authenticate(using: page, callback: .customScheme(scheme), preferredBrowserSession: nil,
                                           additionalHeaderFields: [:])
            }
        }
    }

    /// What's in Apple's place where it can't be: a quiet note in the card's colour.
    func note(_ key: String, id: String = "zenbu.appleNote") -> some View {
        #if os(macOS)
        let radius: CGFloat = 7
        #else
        let radius: CGFloat = 12
        #endif
        return Text(ui(key))
            #if os(macOS)
            .font(.callout)
            .padding(.horizontal, 10).padding(.vertical, 8)
            #else
            .font(.subheadline)
            .padding(.horizontal, 14).padding(.vertical, 12)
            #endif
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.separator))
            .accessibilityIdentifier(id)
    }

    /// "or get a code by email", between hairlines.
    private var or: some View {
        HStack(spacing: 10) {
            Rectangle().fill(.separator).frame(height: 0.5)
            Text(ui("zenbu.signIn.or"))
                #if os(macOS)
                .font(.subheadline)
                #else
                .font(.footnote)
                #endif
                .foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
                .layoutPriority(1)
            Rectangle().fill(.separator).frame(height: 0.5)
        }
        .accessibilityElement(children: .combine)
    }

    /// The big buttons' height: the mockups' 50 points on the iPhone, a large control's on the Mac.
    #if os(macOS)
    static let height: CGFloat = 32
    #else
    static let height: CGFloat = 50
    #endif

    private var codeStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(ui("zenbu.code.sent", ["email": flow.email])).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text(ui("zenbu.code.label")).font(.subheadline.weight(.semibold))
                TextField("", text: $code)
                    .textContentType(.oneTimeCode)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .font(.title2.monospacedDigit())
                    .focused($focused)
                    .onChange(of: code) { _, typed in
                        let digits = String(typed.filter(\.isNumber).prefix(6))
                        if digits != typed { code = digits }
                    }
                    .onSubmit { submit() }
                    .textFieldStyle(.roundedBorder)
                    .disabled(flow.locked)
                    .accessibilityLabel(ui("zenbu.code.label"))
                    .accessibilityIdentifier("zenbu.code")
            }
            big(ui("zenbu.code.submit"), busy: false, disabled: code.count < 6 || flow.locked) { submit() }
                .accessibilityIdentifier("zenbu.submit")
            messages
            HStack(spacing: 18) {
                Button(ui("zenbu.code.resend")) { code = ""; Task { await account.resend() } }
                Button(ui(flow.deletes ? "zenbu.delete.otherWays" : "zenbu.code.otherEmail")) {   // deleting: the address is fixed
                    code = ""
                    account.useAnotherEmail()
                }
            }
            .buttonStyle(.borderless)
            .font(.subheadline)
            .disabled(flow.busy)
        }
        .onAppear { focused = true }
    }

    private func submit() {
        guard code.count == 6, !flow.locked else { return }
        let typed = code
        Task {
            await account.submit(code: typed)
            if account.flow?.step == .code { code = "" }
        }
    }

    /// A request that has to finish, with no Cancel: "Signing in…", "Deleting…".
    private func waiting(_ key: String) -> some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(ui(key)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder var messages: some View {
        if let error = flow.error {
            Text(ui(error)).font(.subheadline).foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("zenbu.error")
                .onAppear { announce(ui(error)) }
                .id(error + String(flow.tries))
        }
        if let info = flow.info {
            Text(ui(info)).font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// What went wrong is read out at once, as an alert would be.
    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    func big(_ label: String, busy: Bool, disabled: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            ZStack {
                Text(label).opacity(busy ? 0 : 1)
                if busy { ProgressView().controlSize(.small) }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).controlSize(.large)
        .disabled(disabled || busy)
    }
}

/// Apple's Sign in with Apple button, only drawn (#312): it takes no touch, so it never starts a request of its own,
/// which would have no Zenbu nonce; the button around it takes the tap, and gives VoiceOver its one element. SwiftUI's
/// `SignInWithAppleButton` can't be drawn alone: `allowsHitTesting(false)` doesn't reach the system control inside it.
#if os(iOS)
private struct TomoAppleButtonFace: UIViewRepresentable {
    let dark: Bool

    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let face = ASAuthorizationAppleIDButton(authorizationButtonType: .signIn,
                                                authorizationButtonStyle: dark ? .white : .black)
        face.cornerRadius = 12   // as Google's button beside it
        face.isUserInteractionEnabled = false
        return face
    }

    func updateUIView(_ face: ASAuthorizationAppleIDButton, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ASAuthorizationAppleIDButton, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 280, height: proposal.height ?? TomoZenbuSignIn.height)
    }
}
#else
/// The Mac never shows Apple's button (a note stands in its place until #108), so its face is SwiftUI's own.
private struct TomoAppleButtonFace: View {
    let dark: Bool
    var body: some View {
        SignInWithAppleButton(.signIn, onRequest: { _ in }, onCompletion: { _ in })
            .signInWithAppleButtonStyle(dark ? .white : .black)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
#endif
