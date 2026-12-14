import SwiftUI

// MARK: - Tomo's Zenbu card, at the top of Settings (#294, design C: "Tomo introduces it")
//
// Tomo asks the learner to connect their Zenbu account, in its own words from the target pack (`TargetPack.zenbu`),
// and reacts as they go: glad once it's connected, fine when the account has no sync, puzzled when Zenbu signed them
// out, waving when they sign out. Sync isn't mentioned until they've signed in. Once they have, the account's rows sit
// under the card (who, how, Sync now) with Sign out. The same card on the iPhone (centred, a section of its own) and
// the Mac (two columns). The sheets sign in with an emailed code; Google and Apple are #312. What the card shows and
// what it does are TomoZenbuAccount's; this file only draws them.

/// The card and the account's rows, for the top of `TomoSettingsScreen`: nothing unless Zenbu is offered here.
struct TomoZenbuSettings: View {
    @ObservedObject var account = TomoZenbuAccount.shared
    @ObservedObject var lang = TomoLanguages.shared

    var body: some View {
        if TomoZenbuAccount.offered(target: lang.target.id, service: account.service), let lines = lang.target.zenbu {
            Section { TomoZenbuCard(account: account, lines: lines) }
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
                    LabeledContent { TomoZenbuSynced(account: account, alone: true) } label: { Text(ui("zenbu.syncNow")) }
                }
                .disabled(account.syncing)
                .accessibilityIdentifier("zenbu.syncNow")
                #endif
            }
            #if os(macOS)
            Button(ui("zenbu.signOut.more")) { account.confirmingSignOut = true }
                .buttonStyle(.link)
                .accessibilityIdentifier("zenbu.signOut")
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
        #endif
    }

    private var syncButton: some View {
        Button(ui("zenbu.syncNow")) { Task { await account.syncNow() } }
            .disabled(account.syncing)
            .accessibilityIdentifier("zenbu.syncNow")
    }
}

/// "Synced 4 min ago": the time since the last sync, kept current while it shows. `alone`: as a row's value, where
/// "Syncing…" or nothing stands in for it.
struct TomoZenbuSynced: View {
    @ObservedObject var account: TomoZenbuAccount
    @ObservedObject var lang = TomoLanguages.shared
    var alone = false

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

/// The card: Tomo saying its line, a title, a sentence, and the button for what comes next.
struct TomoZenbuCard: View {
    @ObservedObject var account: TomoZenbuAccount
    @ObservedObject var lang = TomoLanguages.shared
    let lines: TargetPack.ZenbuLines

    private func ui(_ key: String) -> String { lang.learner(key) }
    private var card: TomoZenbuAccount.Card { account.card }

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
                if let action {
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
            if let action {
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
            TomoZenbuSays(line: TomoZenbuAccount.line(card, farewell: account.farewell, in: lines)).zIndex(1)
            TomoZenbuTomo(moment: account.moment, card: card).frame(width: size, height: size)
        }
        .frame(minWidth: 150)
    }

    private var title: String {
        switch card {
        case .signedOut: ui("zenbu.card.signedOut.title")
        case .connected: ui("zenbu.card.connected.title")
        case .noSync: ui("zenbu.card.noSync.title")
        case .ended: ui("zenbu.card.ended.title")
        }
    }

    @ViewBuilder private var bodyText: some View {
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
            blob.talk()
        }
        .onChange(of: card) { _, now in settle(now) }
        .onChange(of: moment) { _, now in react(now.kind) }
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

/// The sign-in sheet: an email address, then the code Zenbu sent to it, then "Signing in…".
struct TomoZenbuSignIn: View {
    @ObservedObject var account: TomoZenbuAccount
    @ObservedObject var lang = TomoLanguages.shared
    @State private var email = ""
    @State private var code = ""
    @FocusState private var focused: Bool

    private func ui(_ key: String, _ args: [String: String] = [:]) -> String { lang.learner(key, args) }
    private var flow: TomoZenbuAccount.Flow { account.flow ?? .init() }

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if flow.step != .checking {
                    Button(ui("zenbu.cancel")) { account.cancel() }.keyboardShortcut(.cancelAction)
                }
            }
            .padding([.horizontal, .top], 20)
            ScrollView { steps.padding(20) }
        }
        .frame(width: 400, height: 420)
        .interactiveDismissDisabled(flow.step == .checking)
        #else
        NavigationStack {
            ScrollView { steps.padding(20) }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if flow.step != .checking {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(ui("zenbu.cancel")) { account.cancel() }
                        }
                    }
                }
        }
        .interactiveDismissDisabled(flow.step == .checking)
        #endif
    }

    private var title: String { ui(flow.step == .email ? "zenbu.signIn.title" : "zenbu.code.title") }

    @ViewBuilder private var steps: some View {
        switch flow.step {
        case .email: emailStep
        case .code: codeStep
        case .checking: checking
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
                    .accessibilityIdentifier("zenbu.email")
            }
            big(ui("zenbu.email.send"), busy: flow.busy, disabled: !TomoZenbuAccount.isEmail(email)) { send() }
                .accessibilityIdentifier("zenbu.send")
            messages
        }
        .onAppear {
            if email.isEmpty { email = flow.email }
            focused = true
        }
    }

    private func send() {
        guard TomoZenbuAccount.isEmail(email), !flow.busy else { return }
        Task { await account.sendCode(to: email) }
    }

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
                Button(ui("zenbu.code.otherEmail")) { code = ""; account.useAnotherEmail() }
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

    private var checking: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(ui("zenbu.signingIn")).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var messages: some View {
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

    private func big(_ label: String, busy: Bool, disabled: Bool, run: @escaping () -> Void) -> some View {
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
