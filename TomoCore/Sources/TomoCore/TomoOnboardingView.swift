import SwiftUI

// MARK: - The first run's screens (TomoOnboarding.swift has the flow and who sees it)
//
// A portrait page like the reference app's (#83): Tomo at the top, a short title and text, the action at the
// bottom. One Tomo stays on screen the whole way and moves between steps (it never re-appears from nothing);
// the egg it hatches from is drawn and animated live too (TomoEggView). Shared by every shell: the Mac shows it in
// a window, and the iPhone full screen, with its own steps (TomoOnboardingPhone.swift), sized down on short screens
// (`fit`). On the iPhone its text follows Dynamic Type up to a cap (`textScale`), and a step's text scrolls above its
// pinned buttons when it doesn't fit (#246); the Mac's window has none. All text comes from ui.<id>.json and the target
// pack.

public struct TomoOnboardingView: View {
    @ObservedObject var model: TomoOnboarding
    @ObservedObject var game = TomoGame.shared
    @ObservedObject var lang = TomoLanguages.shared
    var gaze: (() -> CGPoint)?
    /// iPhone: the height the first run has, inside the safe area.
    @State private var height: CGFloat = 780
    /// The learner's text size (Dynamic Type) as a scale of the default's; capped in `textScale`.
    @ScaledMetric(relativeTo: .body) var dynamicScale: CGFloat = 1

    /// TomoFirstRunCheck: draw only this step's page (its text, as the flow shows it), nothing around it.
    var only: TomoOnboarding.Step?

    /// `gaze`: where the pointer is relative to Tomo, −1…1 (positive y = above), for shells that know.
    public init(model: TomoOnboarding, gaze: (() -> CGPoint)? = nil) {
        self.model = model
        self.gaze = gaze
    }

    /// TomoFirstRunCheck: `step`'s page alone, as the flow draws it for `model`.
    init(model: TomoOnboarding, only step: TomoOnboarding.Step) {
        self.model = model
        self.only = step
    }

    /// How long a step's page takes to fade out, and the next one to fade in, which starts only then.
    /// TOMO_SLOW_MOTION=<n> (snapshots) makes both n times longer.
    static let pageOut: Double = 0.15 * slowMotion
    static let pageIn: Double = 0.25 * slowMotion
    private static let slowMotion = max(1, ProcessInfo.processInfo.environment["TOMO_SLOW_MOTION"].flatMap(Double.init) ?? 1)

    var step: TomoOnboarding.Step { model.step }
    var isPhone: Bool { model.shell == .phone }

    /// iPhone: how far the first run's text follows Dynamic Type (#246), as on the play screen (`TomoPhoneHeader`): from
    /// a little smaller than the default up to the size `largestType` gives body text (28 pt for 17), so each step
    /// still fits an iPhone SE's screen; past it the text stays that size. TomoLargeTextCheck measures with these.
    public static let textGrowth: ClosedRange<CGFloat> = 0.85...(28 / 17)
    /// The largest Dynamic Type size the first run follows: its text (`textGrowth`) and the system's controls in it
    /// (the quiet hours' times and switch), so the times never outgrow their labels.
    public static let largestType: DynamicTypeSize = .accessibility1
    /// A heading, and the other big words (the word Tomo says, its hello, the year's count), grow less, up to this, so
    /// each of a heading's phrases still fits an iPhone SE's line (TomoOnboarding.selfTest).
    public static let headingGrowth: CGFloat = 1.15
    /// The text's scale: Dynamic Type on the iPhone, capped (`textGrowth`); always 1 on the Mac, whose window is fixed.
    var textScale: CGFloat {
        isPhone ? min(max(dynamicScale, Self.textGrowth.lowerBound), Self.textGrowth.upperBound) : 1
    }
    /// The headings' and the big words' scale (`headingGrowth`).
    var headingScale: CGFloat { min(textScale, Self.headingGrowth) }
    /// iPhone: how much of their full size Tomo and the sketches take. They fill the height there is (about 1.2 on an
    /// iPhone 17, 780 pt inside the safe area; 0.87 on an SE, 647 pt, and no less than 0.7), and give larger text room
    /// to grow: 0.06 less for each tenth the text grows, down to 0.55 (an SE at the largest text). 1 on the Mac's
    /// fixed window.
    var fit: CGFloat {
        guard isPhone else { return 1 }
        let byHeight = 0.7 + 0.5 * min(max((height - 580) / 200, 0), 1)
        return max(0.55, byHeight - 0.6 * max(textScale - 1, 0))
    }
    /// The system font at `size` pt (the default text size's), grown with the learner's text (`textScale`).
    func font(_ size: CGFloat, _ weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: size * textScale, weight: weight, design: design)
    }

    @ViewBuilder public var body: some View {
        if let only {
            page(only).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            flow
        }
    }

    private var flow: some View {
        // Sized from the space offered, never from what the steps hold (GeometryReader: no layout loop).
        GeometryReader { geo in
            VStack(spacing: 0) {
                dots.frame(height: 22)
                hero
                    .frame(height: heroHeight * fit)
                    .padding(.top, 10)
                // One step's text at a time: the old page fades out before the new one fades in, so the two never
                // show at once. Tomo, in the hero, moves on its own meanwhile.
                ZStack(alignment: .top) {
                    scrolling(page(step)).id(step).transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 12))
                            .animation(.easeOut(duration: Self.pageIn).delay(Self.pageOut)),
                        removal: .opacity.animation(.easeIn(duration: Self.pageOut))))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 14)
                buttons
            }
            .padding(.horizontal, isPhone ? Self.phonePadding : Self.macPadding)
            .padding(.top, 10)
            .padding(.bottom, isPhone ? 12 : 22)
            .frame(width: geo.size.width, height: geo.size.height)
            .onChange(of: geo.size.height, initial: true) { _, h in height = h }
        }
        .foregroundStyle(Paint.text)
        .dynamicTypeSize(...Self.largestType)
        .background(background.ignoresSafeArea())
        .animation(.spring(response: 0.5, dampingFraction: 0.82), value: step)
        .animation(.easeInOut(duration: 0.3), value: model.phase)
        .onAppear { model.begin() }
    }

    /// iPhone: a step's text in a scroll view, so text that grows past the space above the buttons scrolls under the
    /// hero instead of pushing the buttons off the screen; it only moves when it doesn't fit, and its scroll bar shows
    /// once when it doesn't. A scroll view cuts off what's outside it, so it reaches `pageInset` into the side padding:
    /// a selected row's outline, and a wrong answer's tile at the far side as it shakes, stay whole. The Mac's fixed
    /// window shows the page as it is.
    @ViewBuilder private func scrolling(_ page: some View) -> some View {
        if isPhone { ScrollingPage(page: page) } else { page }
    }

    // MARK: Tomo, the egg, the notch

    private var heroHeight: CGFloat {
        switch step {
        case .hatch, .welcomeBack: 236
        case .round, .result: 150
        case .visits: isPhone ? PhoneSketches.notificationHero : 132
        case .rhythm: isPhone ? 64 : 96
        case .quiet, .notify, .login: 120
        case .widget: PhoneSketches.phoneHero
        case .lockScreen: PhoneSketches.cardHero
        case .ready: 116
        }
    }

    private var tomoSize: CGFloat {
        switch step {
        case .hatch, .welcomeBack: 220
        case .round, .result: 150
        case .visits: isPhone ? PhoneSketches.notificationTomo : 58
        case .rhythm: isPhone ? 64 : 96
        case .quiet: 104
        case .notify, .login: 100
        case .widget: 76
        case .lockScreen: PhoneSketches.cardTomo
        case .ready: 116
        }
    }

    /// Where Tomo sits in the hero, from its centre: by the notch (Mac), or in a sketch of the iPhone's screens.
    private func tomoOffset(in size: CGSize) -> CGSize {
        switch step {
        case .visits where !isPhone:
            CGSize(width: NotchSketch.notch.width / 2 + 30, height: -size.height / 2 + NotchSketch.notch.height / 2 + 2)
        case .visits: PhoneSketches.notificationSlot(width: size.width, fit: fit)
        case .widget: PhoneSketches.besidePhone(fit: fit)
        case .lockScreen: PhoneSketches.cardSlot(width: size.width, fit: fit)
        default: .zero
        }
    }

    private var hero: some View {
        GeometryReader { geo in
            ZStack {
                if step == .visits && !isPhone {
                    NotchSketch(invite: lang.target.lines.invite ?? "").transition(.opacity)
                }
                if isPhone || step == .quiet || step == .login { phoneSketch(in: geo.size).transition(.opacity) }
                // The egg stays until its halves have flown off (it draws nothing after); not when opened past it.
                if step == .hatch && model.hatchStarted != .distantPast {
                    TomoEggView(look: TomoLook.current, crackedAt: model.hatchStarted)
                        .frame(width: 220 * fit, height: 236 * fit)
                        .contentShape(Rectangle())
                        .onTapGesture { model.hatch() }
                        .transition(.identity)
                }
                TomoBlobView(state: model.botState, growth: game.growthStep, material: .own, gaze: gaze)
                    .frame(width: tomoSize * fit, height: tomoSize * fit)
                    .scaleEffect(model.hatched ? 1 : 0.2)
                    .opacity(model.hatched ? 1 : 0)
                    .offset(tomoOffset(in: geo.size))
                    .animation(.spring(response: 0.45, dampingFraction: 0.55), value: model.hatched)
                    .onTapGesture { NotificationCenter.default.post(name: .triggerSlap, object: nil) }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // MARK: Pages

    @ViewBuilder private func page(_ step: TomoOnboarding.Step) -> some View {
        switch step {
        case .hatch: hatchPage
        case .round: roundPage
        case .result: resultPage
        case .visits: if isPhone { phoneVisitsPage } else { visitsPage }
        case .rhythm: if isPhone { phoneRhythmPage } else { rhythmPage }
        case .quiet: quietPage
        case .notify: notifyPage
        case .login: loginPage
        case .widget: widgetPage
        case .lockScreen: lockScreenPage
        case .ready: readyPage
        case .welcomeBack: welcomeBackPage
        }
    }

    @ViewBuilder private var hatchPage: some View {
        if model.hatched {
            VStack(alignment: .leading, spacing: 12) {
                if let line = lang.target.lines.hello { spoken(line) }
                title("onboarding.hello.title")
                bodyText(ageText("onboarding.hello.body"))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                eyebrow(ui("onboarding.hatch.eyebrow"))
                title("onboarding.hatch.title")
                bodyText(ui("onboarding.hatch.body", ["language": lang.targetName]))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var roundPage: some View {
        if let r = model.round {
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    Text(r.say)
                        .font(.system(size: 34 * headingScale, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Button { model.replay() } label: {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 13 * headingScale, weight: .bold))
                            .frame(width: 32 * headingScale, height: 32 * headingScale)
                            .background(Color.white.opacity(0.1), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(lang.target.labels.again)
                }
                .frame(height: 44 * headingScale)
                ZStack {
                    // iPhone: as tall as the tallest it can show (its text grows), so the choices never move.
                    if isPhone {
                        coach(r, missed: false).hidden()
                        coach(r, missed: true).hidden()
                    }
                    if model.phase == .right {
                        answerLine(r).transition(.opacity)
                    } else {
                        coach(r, missed: model.outcome == .loss).transition(.opacity)
                    }
                }
                .frame(height: isPhone ? nil : 96)
                choices(r)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var resultPage: some View {
        VStack(spacing: 12) {
            if let r = model.round { answerLine(r) }
            title("onboarding.result.title", ["language": lang.targetName])
                .multilineTextAlignment(.center)
            Text(ui("onboarding.result.sub"))
                .font(font(14)).foregroundStyle(Paint.soft)
                .multilineTextAlignment(.center)
            panel(icon: "arrow.triangle.2.circlepath", title: ui("onboarding.result.stick.title"), text: stickText)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
    }

    private var stickText: String {
        guard let r = model.round else { return ui("onboarding.result.stick.later") }
        let word = TomoWords.bare(r.say)
        guard let back = model.comesBack else { return ui("onboarding.result.stick.later", ["word": word]) }
        let f = DateFormatter()
        f.locale = tomoClockLocale(lang.learner.id)
        f.timeStyle = .short
        return ui("onboarding.result.stick.body", ["word": word, "time": f.string(from: back)])
    }

    private var visitsPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("onboarding.visits.title")
            bodyText(ui("onboarding.visits.body"))
            VStack(alignment: .leading, spacing: 10) {
                row(icon: "keyboard", ui("onboarding.visits.typing"))
                row(icon: "cursorarrow.click.2", ui("onboarding.visits.click"))
                row(icon: "moon.zzz.fill", ui("onboarding.visits.ignore"))
                row(icon: "dock.rectangle", ui("onboarding.visits.dock"))
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rhythmPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("onboarding.rhythm.title")
            bodyText(ui("onboarding.rhythm.body"))
            VStack(spacing: 7) {
                ForEach(DropIn.choices.indices, id: \.self) { i in
                    let c = DropIn.choices[i]
                    RhythmRow(title: ui(c.key), tag: ui("onboarding.rhythm." + (c.key.split(separator: ".").last.map(String.init) ?? "")),
                              selected: model.visitEvery == c.seconds, scale: textScale) { model.visitEvery = c.seconds }
                }
            }
            .padding(.top, 2)
            Text(ui("onboarding.rhythm.note", ["n": "\(TomoProgress.newPerDay)"]))
                .font(font(12)).foregroundStyle(Paint.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var readyPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            eyebrow(ageText("onboarding.ready.eyebrow"))
            title("onboarding.ready.title")
            VStack(alignment: .leading, spacing: 9) {
                ForEach(1...3, id: \.self) { n in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(lang.target.ageLabel(n))
                            .font(font(12, .bold, design: .rounded))
                            .foregroundStyle(Color(hex: "#FFD9A8"))
                            .lineLimit(1).fixedSize()
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color(hex: "#4A3424"), in: Capsule())
                            .frame(width: 58 * textScale, alignment: .leading)
                        Text(ui("growth.age.\(n)"))
                            .font(font(13.5)).foregroundStyle(Paint.soft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            let first = FirstWordChips.words(lang.target, learner: lang.learner.id)
            if !first.isEmpty {
                Text(ui("onboarding.ready.firstWords")).font(font(11, .bold)).foregroundStyle(Paint.faint)
                    .padding(.top, 4)
                FirstWordChips(words: first, scale: textScale)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var welcomeBackPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let line = lang.target.lines.welcomeBack { spoken(line) }
            title("onboarding.back.title")
            bodyText(ageText(isPhone ? "onboarding.back.body.phone" : "onboarding.back.body"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: The guided round's parts

    /// The reference's coach mark: what to do, and "Try it now". After a miss (`missed`): try another.
    private func coach(_ r: TomoRound, missed: Bool) -> some View {
        let kind: String = switch r.kind { case .picture: "picture"; case .need: "need"; default: "meaning" }
        return VStack(alignment: .leading, spacing: 5) {
            Text(ui(missed ? "onboarding.round.again.title" : "onboarding.round.coach.\(kind)"))
                .font(font(15, .bold))
                .fixedSize(horizontal: false, vertical: true)
            Text(ui(missed ? "onboarding.round.again.body" : "onboarding.round.coach.body", ["language": lang.targetName]))
                .font(font(13)).foregroundStyle(Paint.soft)
                .fixedSize(horizontal: false, vertical: true)
            Label(ui("onboarding.round.coach.try"), systemImage: "hand.point.down.fill")
                .font(font(12, .bold)).foregroundStyle(Paint.accent)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Paint.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(missed ? Paint.red.opacity(0.5) : Color.white.opacity(0.08)))
    }

    /// The word's reading and meaning, with what the answer earned.
    private func answerLine(_ r: TomoRound) -> some View {
        HStack(spacing: 8) {
            if let o = model.outcome { OnboardingBadge(outcome: o, scale: textScale) }
            Text([r.romanization, r.meaning].compactMap { $0 }.joined(separator: " · "))
                .font(font(15, .medium)).foregroundStyle(Paint.soft)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder private func choices(_ r: TomoRound) -> some View {
        if r.kind == .meaning || r.kind == .reply {
            VStack(spacing: 8) {
                ForEach(r.choices) { c in
                    OnboardingChoice(choice: c, phase: model.phase, isAnswer: c.id == r.answer, pill: true, scale: textScale) {
                        model.pick(c)
                    }
                }
            }
        } else {
            HStack(spacing: 12) {
                ForEach(r.choices) { c in
                    OnboardingChoice(choice: c, phase: model.phase, isAnswer: c.id == r.answer, pill: false, scale: textScale) {
                        model.pick(c)
                    }
                }
            }
        }
    }

    // MARK: Buttons

    /// The ui pack's keys for a step's buttons' titles: the primary one, and the quiet one under it if the step has one
    /// (`hatched`: Tomo is out of its egg; `more`: steps follow welcome back). The buttons are drawn from these, and
    /// TomoLargeTextCheck measures every title they can show.
    static func buttonKeys(_ step: TomoOnboarding.Step, hatched: Bool, more: Bool) -> (primary: String, quiet: String?) {
        switch step {
        case .hatch: (hatched ? "onboarding.hello.button" : "onboarding.hatch.button", nil)
        case .result: ("onboarding.result.button", nil)
        case .round, .visits, .rhythm, .quiet, .login: ("onboarding.continue", nil)
        case .notify: ("onboarding.notify.button", "onboarding.notify.later")
        case .widget: ("onboarding.widget.done", "onboarding.widget.later")
        case .lockScreen: ("onboarding.lock.yes", "onboarding.lock.no")
        case .welcomeBack where more: ("onboarding.continue", nil)
        case .ready, .welcomeBack: ("onboarding.ready.go", nil)
        }
    }

    /// A button's height when the text is `scale` times the default (its title's line grows, its margins don't): the
    /// primary one's, or the quiet one's under it. The first run's UI journey measures the buttons against it.
    public static func buttonHeight(quiet: Bool, scale: CGFloat) -> CGFloat {
        quiet ? SecondaryButton.height(scale) : PrimaryButton.height(scale)
    }

    private var buttonKeys: (primary: String, quiet: String?) {
        Self.buttonKeys(step, hatched: model.hatched, more: model.steps.count > 1)
    }

    private var buttons: some View {
        let primary = ui(buttonKeys.primary), quiet = buttonKeys.quiet.map { ui($0) } ?? ""
        return VStack(spacing: 8) {
            switch step {
            case .hatch:
                PrimaryButton(title: primary, enabled: model.hatchStarted == nil || model.hatched, scale: textScale) {
                    model.next()
                }
            case .round:
                PrimaryButton(title: primary, enabled: model.phase == .right, scale: textScale) { model.next() }
            case .result, .visits, .rhythm, .quiet, .login:
                PrimaryButton(title: primary, scale: textScale) { model.next() }
            case .notify:
                PrimaryButton(title: primary, enabled: !model.askingPermission, scale: textScale) {
                    model.turnOnNotifications()
                }
                SecondaryButton(title: quiet, scale: textScale) { model.notificationsLater() }
            case .widget:
                PrimaryButton(title: primary, scale: textScale) { model.next() }
                SecondaryButton(title: quiet, scale: textScale) { model.next() }
            case .lockScreen:
                PrimaryButton(title: primary, scale: textScale) { model.chooseLockScreen(true) }
                SecondaryButton(title: quiet, scale: textScale) { model.chooseLockScreen(false) }
            case .welcomeBack where model.steps.count > 1:
                PrimaryButton(title: primary, scale: textScale) { model.next() }
            case .ready, .welcomeBack:
                PrimaryButton(title: primary, scale: textScale) { model.next() }
                Text(ui(isPhone ? "onboarding.ready.note.phone" : "onboarding.ready.note"))
                    .font(font(12)).foregroundStyle(Paint.faint)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // Their place at the default size, grown with the text: the buttons' heights, and the ready note's line. The
        // iPhone's may take more (that note on two lines); the page above takes what's left.
        .frame(minHeight: isPhone ? buttonsHeight : nil, alignment: .top)
        .frame(height: isPhone ? nil : buttonsHeight, alignment: .top)
    }

    private var buttonsHeight: CGFloat {
        twoButtons ? PrimaryButton.height(textScale) + 8 + SecondaryButton.height(textScale) + 4
            : PrimaryButton.height(textScale) + 28 * textScale
    }

    private var twoButtons: Bool { buttonKeys.quiet != nil }

    // MARK: Pieces

    private var dots: some View {
        HStack(spacing: 6) {
            if model.steps.count > 1 {
                ForEach(Array(model.steps.enumerated()), id: \.offset) { i, _ in
                    Capsule()
                        .fill(i == model.index ? Paint.accent : Color.white.opacity(i < model.index ? 0.35 : 0.12))
                        .frame(width: i == model.index ? 18 : 6, height: 6)
                }
            }
        }
    }

    private var background: some View {
        ZStack {
            Paint.page
            RadialGradient(colors: [wash.opacity(0.32), .clear], center: .init(x: 0.5, y: 0.22),
                           startRadius: 0, endRadius: 380)
                .animation(.easeInOut(duration: 0.5), value: step)
        }
    }

    private var wash: Color {
        switch step {
        case .hatch, .welcomeBack: model.hatched ? TomoLook.current.body : Color(hex: "#F5A524")
        case .round:
            switch model.phase {
            case .right: Paint.green
            case .wrong: Paint.red
            default: Color(hex: "#22D3EE")
            }
        case .result: Paint.green
        case .visits, .quiet: Color(hex: "#6366F1")
        case .rhythm, .ready, .widget: Color(hex: "#22D3EE")
        case .notify, .login: Color(hex: "#F5A524")
        case .lockScreen: Color(hex: "#A78BFA")
        }
    }

    func ui(_ key: String, _ args: [String: String] = [:]) -> String { lang.learner(key, args) }

    /// A step's text with Tomo's age in it, `key` in the learner's pack, for this Tomo: hello, the ready step's eyebrow
    /// and welcome back all draw theirs through this (`ageText(_:ui:age:level:)`).
    func ageText(_ key: String) -> String { Self.ageText(key, ui: lang.learner, age: game.age, level: game.level) }

    /// `key` in `ui` with Tomo's age (`{age}`, the target pack's label) and level (`{level}`): the age as one piece
    /// (`TomoLineBreaks.whole`), so 「1さい」 never breaks as 「1さ / い」 (#322); the packs keep it with "· Lv {level}"
    /// through no-break spaces. TomoFirstRunCheck lays out every first-run text with an age through this, for every age,
    /// and checks the real steps draw what it makes.
    static func ageText(_ key: String, ui: LearnerPack, age: String, level: Int) -> String {
        ui(key, ageArgs(age, level: level))
    }

    /// `ageText`'s arguments.
    static func ageArgs(_ age: String, level: Int) -> [String: String] {
        ["age": TomoLineBreaks.whole(age), "level": "\(level)"]
    }

    func eyebrow(_ s: String) -> some View {
        Text(s.uppercased()).font(font(11, .heavy)).kerning(1.2).foregroundStyle(Color(hex: "#22D3EE"))
            .fixedSize(horizontal: false, vertical: true)
            .tomoProbeText(s.uppercased())
    }

    /// The first run's side padding on the iPhone; its heading check measures an iPhone SE's line with it.
    static let phonePadding: CGFloat = 24
    /// The Mac's first-run window (TomoOnboardingWindow), a fixed page that never scrolls, and its side padding: the
    /// page's column is the width less both. TomoFirstRunCheck holds the ready step's first words to one row in it.
    public static let macWindow = CGSize(width: 460, height: 690)
    static let macPadding: CGFloat = 28
    /// How far a step's scroll view reaches into that padding on each side (`scrolling`), so nothing the page draws
    /// past its edge is cut off: a wrong answer's shake swings a tile about 11 pt out (`OnboardingChoice.shakeReach`,
    /// checked by TomoOnboarding.selfTest).
    static let pageInset: CGFloat = 12

    /// The size a step's heading is drawn at, at the default text size: 28 pt, the result's (under the word just
    /// answered) 25; on the iPhone it grows with the text up to `headingGrowth`. A step's heading is its
    /// `onboarding.<step>.title`, so the self-test finds every one in the packs and checks it at its largest.
    static func headingSize(_ key: String) -> CGFloat { key == "onboarding.result.title" ? 25 : 28 }

    /// A step's heading, `key` in the learner's pack: two lines at most, wrapping only between its phrases
    /// (`TomoLineBreaks`), else shrinking. Every step's heading is drawn here, so the self-test's size is the real one.
    func title(_ key: String, _ args: [String: String] = [:]) -> some View {
        let s = ui(key, args)
        return Text(TomoLineBreaks.phrased(s))
            .font(.system(size: Self.headingSize(key) * headingScale, weight: .heavy, design: .rounded))
            .lineLimit(2).minimumScaleFactor(0.7)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(TomoLineBreaks.spoken(s))
    }

    func bodyText(_ s: String) -> some View {
        Text(s).font(font(15)).foregroundStyle(Paint.soft)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .tomoProbeText(s)
    }

    /// Something Tomo says, in the target language, with its reading and translation.
    func spoken(_ line: TargetPack.SpokenLine) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(line.say).font(.system(size: 26 * headingScale, weight: .bold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            Text([line.romanization, line.translation(lang.learner.id)].compactMap { $0 }.joined(separator: " · "))
                .font(font(13)).foregroundStyle(Paint.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    func row(icon: String, _ s: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(font(14, .semibold)).foregroundStyle(Paint.accent)
                .frame(width: 22 * textScale)
            Text(s).font(font(14)).foregroundStyle(Paint.soft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    func panel(icon: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(font(15, .bold)).foregroundStyle(Paint.green)
                .frame(width: 22 * textScale).padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(font(15, .bold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(text).font(font(13)).foregroundStyle(Paint.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Paint.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Colours (the card's own: dark page, soft text, green right, red wrong)

enum Paint {
    static let page = Color(hex: "#0E1014")
    static let card = Color(hex: "#1A1D23")
    static let text = Color(hex: "#F5F6F8")
    static let soft = Color(hex: "#C9CDD4")
    static let faint = Color(hex: "#9398A1")
    static let accent = Color(hex: "#FFD45C")      // the mascot's yellow
    static let green = Color(hex: "#34D399")
    static let red = Color(hex: "#F4505E")
}

// MARK: - Controls

/// iPhone: a step's text, scrolling when it's taller than its space (`TomoOnboardingView.scrolling`). While more of it
/// is below, its last lines fade into the buttons, so it reads as more to scroll rather than cut off.
private struct ScrollingPage<Page: View>: View {
    let page: Page
    @State private var moreBelow = false

    var body: some View {
        ScrollView(.vertical) {
            page.padding(.horizontal, TomoOnboardingView.pageInset)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicatorsFlash(onAppear: true)
        .onScrollGeometryChange(for: Bool.self) { g in
            g.contentOffset.y + g.containerSize.height < g.contentSize.height - 1
        } action: { _, more in
            withAnimation(.easeInOut(duration: 0.2)) { moreBelow = more }
        }
        // The fade masks the scroll view at its full width. After the negative padding it would be sized to the
        // page and cut the tile off at the page's edge again.
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .black.opacity(moreBelow ? 0 : 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 32)
            }
        }
        .padding(.horizontal, -TomoOnboardingView.pageInset)
    }
}

/// A label the first run draws on one line: its font at the default text size, grown with the learner's text
/// (`TomoOnboardingView.textScale`), and how far it may shrink to stay on its line. The views draw with these and
/// TomoLargeTextCheck measures with them, so the check follows the views (#246).
struct OneLineLabel {
    let size: CGFloat
    let weight: Font.Weight
    var design: Font.Design = .default
    /// The smallest it shrinks to (`minimumScaleFactor`).
    var minScale: CGFloat = 0.7
    /// Drawn in capitals (the quiet hours' FROM and UNTIL), with this much space after each letter.
    var capitals = false
    var kerning: CGFloat = 0

    /// `s` as it's drawn.
    func text(_ s: String) -> String { capitals ? s.uppercased() : s }

    /// `s` drawn as this label, its text grown by `scale`.
    func line(_ s: String, scale: CGFloat) -> some View {
        Text(text(s)).font(.system(size: size * scale, weight: weight, design: design)).kerning(kerning)
            .lineLimit(1).minimumScaleFactor(minScale)
    }
}

/// The quiet choice under the primary one ("Not now").
struct SecondaryButton: View {
    let title: String
    /// The text's scale (TomoOnboardingView.textScale): the title and the button grow with it, on one line.
    var scale: CGFloat = 1
    let action: () -> Void

    /// 40 pt at the default text size: the title's line grows, its margins don't.
    static func height(_ scale: CGFloat) -> CGFloat { 20 + 20 * scale }
    /// The title, which spans the column.
    static let label = OneLineLabel(size: 15, weight: .semibold, design: .rounded)

    var body: some View {
        Button(action: action) {
            Self.label.line(title, scale: scale)
                .foregroundStyle(Paint.soft)
                .frame(maxWidth: .infinity).frame(height: Self.height(scale))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct PrimaryButton: View {
    let title: String
    var enabled = true
    /// The text's scale (TomoOnboardingView.textScale): the title and the button grow with it, on one line.
    var scale: CGFloat = 1
    let action: () -> Void
    @State private var hovered = false

    /// 46 pt at the default text size: the title's line grows, its margins don't.
    static func height(_ scale: CGFloat) -> CGFloat { 26 + 20 * scale }
    /// The title, inset `inset` from the button's edges each side.
    static let label = OneLineLabel(size: 16, weight: .bold, design: .rounded)
    static let inset: CGFloat = 12

    var body: some View {
        Button(action: action) {
            Self.label.line(title, scale: scale)
                .padding(.horizontal, Self.inset)
                .foregroundStyle(enabled ? Color(hex: "#211A05") : Paint.faint)
                .frame(maxWidth: .infinity)
                .frame(height: Self.height(scale))
                .background(enabled ? Paint.accent.opacity(hovered ? 1 : 0.92) : Color.white.opacity(0.07), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .keyboardShortcut(.defaultAction)
        .onHover { hovered = $0 }
    }
}

/// The ready step's first words (#322): a chip for each of the first level's first three, as wide as its word and
/// meaning, wrapping to another row when they don't fit one (`TomoFlowLayout`). Every word shows whole at one size: none
/// shrinks or is cut, and one wider than the column (none in today's packs) wraps inside its chip. TomoFirstRunCheck
/// reads them as drawn.
struct FirstWordChips: View {
    struct Word: Identifiable { let id: String, say: String, meaning: String }
    let words: [Word]
    var scale: CGFloat = 1      // the text's (TomoOnboardingView.textScale)

    static func words(_ target: TargetPack, learner: String) -> [Word] {
        (target.levels.first?.rounds ?? []).prefix(3).map { Word(id: $0.id, say: $0.say, meaning: $0.meaning(learner)) }
    }

    var body: some View {
        TomoFlowLayout(spacing: 8, lineSpacing: 8) {
            ForEach(Array(words.enumerated()), id: \.element.id) { i, w in
                VStack(spacing: 1) {
                    Text(w.say).font(.system(size: 15 * scale, weight: .bold, design: .rounded)).tomoProbe("word:\(i)")
                    Text(w.meaning).font(.system(size: 11 * scale)).foregroundStyle(Paint.faint)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                .tomoProbe("chip:\(i)")
            }
        }
    }
}

struct OnboardingChoice: View {
    let choice: TomoChoice
    let phase: TomoPhase
    let isAnswer: Bool
    let pill: Bool
    var scale: CGFloat = 1      // the text's (TomoOnboardingView.textScale)
    let action: () -> Void
    @State private var hovered = false
    @State private var shake: CGFloat = 0

    /// A wrong answer's shake: toward `shakeBy` on a lively spring, then back after `shakeTurn` s on a calmer one.
    static let shakeBy: CGFloat = 7
    static let shakeOut = Spring(response: 0.08, dampingRatio: 0.2)
    static let shakeTurn: TimeInterval = 0.15
    static let shakeBack = Spring(response: 0.25, dampingRatio: 0.4)

    /// How far the shake swings the tile each way from its place, its springs' overshoot included, sampled every
    /// millisecond as SwiftUI runs them (the second spring starts where the first is, at its speed). A step's scroll
    /// view must hold it (`TomoOnboardingView.pageInset`, TomoOnboarding.selfTest).
    static var shakeReach: (left: CGFloat, right: CGFloat) {
        let turn = shakeOut.value(target: shakeBy, time: shakeTurn)
        let speed = shakeOut.velocity(target: shakeBy, time: shakeTurn)
        var left: CGFloat = 0, right: CGFloat = 0
        for ms in 0...2000 {
            let t = Double(ms) / 1000
            let x = t <= shakeTurn ? shakeOut.value(target: shakeBy, time: t)
                : turn + shakeBack.value(target: -turn, initialVelocity: speed, time: t - shakeTurn)
            left = max(left, -x)
            right = max(right, x)
        }
        return (left, right)
    }

    private var border: Color {
        switch phase {
        case .right where isAnswer: Paint.green
        case .wrong(let e) where e == choice.id: Paint.red
        default: Color.white.opacity(hovered ? 0.24 : 0.07)
        }
    }

    var body: some View {
        Button(action: action) {
            Group {
                if pill {
                    Text(choice.label ?? "")
                        .font(.system(size: 15 * scale, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity).frame(height: 22 + 18 * scale)
                } else {
                    // The picture stays a picture's size; its word grows with the text.
                    VStack(spacing: 3) {
                        Text(choice.emoji ?? "").font(.system(size: 44))
                        if let label = choice.label {
                            Text(label).font(.system(size: 11 * scale, weight: .medium)).foregroundStyle(Paint.faint)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .padding(.horizontal, 4)
                        }
                    }
                    .frame(maxWidth: .infinity).frame(height: 83 + 13 * scale)
                }
            }
            .background(Color.white.opacity(hovered ? 0.1 : 0.05))
            .overlay(RoundedRectangle(cornerRadius: pill ? 20 : 18).stroke(border, lineWidth: 2))
            .clipShape(RoundedRectangle(cornerRadius: pill ? 20 : 18))
            .scaleEffect(hovered && phase == .asking ? 1.04 : 1)
            .offset(x: shake)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovered)
        .onChange(of: phase) { _, p in
            guard case .wrong(let e) = p, e == choice.id else { return }
            withAnimation(.spring(Self.shakeOut)) { shake = Self.shakeBy }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.shakeTurn) {
                withAnimation(.spring(Self.shakeBack)) { shake = 0 }
            }
        }
    }
}

/// Win +1 / Miss, like the card's badge.
private struct OnboardingBadge: View {
    let outcome: TomoOutcome
    var scale: CGFloat = 1      // the text's (TomoOnboardingView.textScale)
    @ObservedObject var lang = TomoLanguages.shared

    var body: some View {
        let (icon, key, color): (String, String, Color) = switch outcome {
        case .win(true): ("checkmark.circle.fill", "outcome.win", Paint.green)
        case .win(false): ("checkmark.circle.fill", "outcome.practice", Color(hex: "#8FB8DE"))
        case .loss: ("xmark.circle.fill", "outcome.loss", Paint.red)
        case .neutral: ("minus.circle.fill", "outcome.neutral", Paint.faint)
        }
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 11 * scale, weight: .bold))
            Text(lang.learner(key)).font(.system(size: 12 * scale, weight: .bold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(color.opacity(0.16), in: Capsule())
        .fixedSize()
    }
}

struct RhythmRow: View {
    let title: String
    let tag: String
    let selected: Bool
    /// The row's height at the default text size; it grows to hold its text when that grows.
    var height: CGFloat = 44
    var scale: CGFloat = 1      // the text's (TomoOnboardingView.textScale)
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17 * scale, weight: .semibold))
                    .foregroundStyle(selected ? Paint.accent : Paint.faint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 14 * scale, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(tag).font(.system(size: 12 * scale)).foregroundStyle(Paint.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 4).frame(minHeight: height)
            .background(Color.white.opacity(hovered ? 0.09 : 0.05), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Paint.accent.opacity(0.8) : Color.white.opacity(0.06),
                                                                lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

// MARK: - The notch, sketched: where Tomo lives on the Mac

private struct NotchSketch: View {
    static let notch = CGSize(width: 132, height: 30)
    var invite: String           // what Tomo calls out ("あそぼ！")
    @State private var pulse = false

    var body: some View {
        ZStack(alignment: .top) {
            // The top of a screen: a soft wallpaper glow under the menu bar.
            UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 6, bottomTrailingRadius: 6,
                                   topTrailingRadius: 18)
                .fill(LinearGradient(colors: [Color(hex: "#2B3350"), Color(hex: "#151821")], startPoint: .top, endPoint: .bottom))
                .overlay(UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 6, bottomTrailingRadius: 6,
                                                topTrailingRadius: 18).stroke(Color.white.opacity(0.08)))
            UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 12, bottomTrailingRadius: 12,
                                   topTrailingRadius: 0)
                .fill(Color.black)
                .frame(width: Self.notch.width, height: Self.notch.height)
            if !invite.isEmpty {
                Text(invite)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Paint.page)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Paint.text, in: RoundedRectangle(cornerRadius: 12))
                    .offset(x: Self.notch.width / 2 + 34, y: Self.notch.height + 28)
                    .scaleEffect(pulse ? 1.04 : 0.98)
                    .onAppear {
                        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
                    }
            }
        }
    }
}

// MARK: - The egg Tomo hatches from (drawn live, like Tomo; the egg itself is `TomoEgg`'s)

/// A speckled egg in the colours of the Tomo inside it. It rocks while it waits, now and then with a wiggle;
/// once `crackedAt` is set it shakes, cracks across, and the halves fly apart.
struct TomoEggView: View {
    let look: TomoLook
    let crackedAt: Date?

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in draw(context, size: size, now: timeline.date) }
        }
    }

    private func draw(_ context: GraphicsContext, size: CGSize, now: Date) {
        let t = now.timeIntervalSinceReferenceDate
        let w = size.width * 0.58, h = w * 1.28
        let cx = size.width / 2, base = size.height * 0.86          // where the egg sits
        let e = crackedAt.map { now.timeIntervalSince($0) } ?? -1   // seconds since the first tap
        let split = e - TomoEgg.crackTime                           // > 0: the halves are flying apart
        if split > 0.7 { return }

        // Rocking: a slow sway, a wiggle every few seconds, a hard shake while it cracks.
        var rot = sin(t * 2.1) * 0.035
        let beat = t.truncatingRemainder(dividingBy: 2.8)
        if beat < 0.5 { rot += sin(beat * 38) * 0.09 * (1 - beat / 0.5) }
        if e >= 0 && split < 0 { rot += sin(e * 60) * 0.12 * min(1, e * 3) }
        let hop = e >= 0 && split < 0 ? abs(sin(e * 14)) * 4 : 0

        // Shadow
        let shadowW = w * (0.95 - abs(rot) * 1.5)
        context.fill(Path(ellipseIn: CGRect(x: cx - shadowW / 2, y: base - 7, width: shadowW, height: 14)),
                     with: .color(.black.opacity(0.35 * (split > 0 ? max(0, 1 - split / 0.4) : 1))))

        let egg = TomoEgg.path(width: w, height: h)                 // centred on (0, 0)
        let crackShown = e < 0 ? 0 : min(1, e / TomoEgg.crackTime)
        let shell = { (ctx: GraphicsContext) in TomoEgg.drawShell(ctx, egg, width: w, height: h, look: look, outline: 1.5) }

        var ctx = context
        ctx.translateBy(x: cx, y: base - h / 2 - hop)
        if split <= 0 {
            ctx.rotate(by: .radians(rot))
            shell(ctx)
            TomoEgg.drawCrack(ctx, egg, width: w, y: TomoEgg.crackY(height: h), shown: crackShown, lineWidth: 2.5)
            return
        }
        TomoEgg.drawSplit(ctx, k: split / 0.7, width: w, height: h, shell: shell)
    }
}
