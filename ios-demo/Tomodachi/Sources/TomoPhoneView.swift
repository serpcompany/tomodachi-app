import SwiftUI
import TomoCore

// MARK: - Tomo's screen on the iPhone
//
// Top to bottom: header (age, level, sound) and the level bar · Tomo, big and alive · what Tomo says ·
// the result · the answers (picture tiles, meaning pills, or the answer box when Tomo talks).
// Every text that can grow is capped (line limits, scaling), so the layout never shifts between rounds.
// Tomo, the speech and the answers share what height there is: full size from about an iPhone 17's screen
// down to an iPhone SE's (`fit`). While the keyboard is up, Tomo and the text shrink so the header and the
// answer box stay in view. Text follows Dynamic Type up to a cap (`textScale`), and VoiceOver reads the bar,
// Tomo, its line and every choice. All text comes from the language packs.

struct TomoPhoneView: View {
    @ObservedObject var shell: TomoPhoneShell
    @ObservedObject var game = TomoGame.shared
    @ObservedObject var lang = TomoLanguages.shared
    @FocusState private var typing: Bool
    /// The screen's height inside the safe area.
    @State private var height: CGFloat = 780
    @ScaledMetric(relativeTo: .body) private var dynamicScale: CGFloat = 1
    /// A long press on Tomo shows its love at most once every 6 s (TomoLoveCooldown, shared with the Mac).
    @State private var love = TomoLoveCooldown()
    /// Tomo shows its love right now: VoiceOver (and the UI tests) hear it as Tomo's value until love may show again
    /// (6 s). A shorter moment (2.5 s) was often gone before XCUITest's long press returned on a busy simulator (#203).
    @State private var loving = false

    private var growth: CGFloat { game.growthStep }
    private var said: String { game.isChat ? game.line.say : game.round.say }
    private var ui: LearnerPack { lang.learner }

    /// How much of the flexible rows' full size fits: 1 on a regular iPhone, about 0.4 on an iPhone SE. The fixed
    /// rows (header, bar, what's left, margins) take about 108 pt; Tomo, the speech and the answers take 456 pt at
    /// their smallest and 640 pt at full size.
    private var fit: CGFloat { min(max((height - 108 - 456) / (640 - 456), 0), 1) }
    /// Row sizes: full, smaller on short screens, or compact while the keyboard is up.
    private var tomoSize: CGFloat { typing ? 110 : 120 + 100 * fit }
    private var speechHeight: CGFloat { typing ? 180 : 150 + 40 * fit }   // two lines, the result, one line of why
    private var answersHeight: CGFloat { 186 + 44 * fit }
    /// Dynamic Type, capped so text grows inside its row instead of pushing the others out (TomoPhoneHeader).
    private var textScale: CGFloat {
        min(max(dynamicScale, TomoPhoneHeader.textScale.lowerBound), TomoPhoneHeader.textScale.upperBound)
    }

    var body: some View {
        // The rows are sized from the space the screen offers, never from what they hold (no layout loop).
        GeometryReader { geo in
            VStack(spacing: 0) {
                header
                // The experience bar: its last tenth is the goal, which fills only when the level is done
                TomoGrowthBar(progress: game.levelProgress, standing: game.levelStanding, dimmed: game.isPracticeRound,
                              colors: [Color(hex: "#FFE68C"), Color(hex: "#34D399")], empty: Color.white.opacity(0.08))
                    .frame(height: 6)
                    .padding(.horizontal, TomoPhoneHeader.margin)
                    .padding(.top, 10)
                    .accessibilityElement()
                    .accessibilityLabel(ui("a11y.bar", ["next": "\(game.level + 1)"]))
                    .accessibilityValue("\(Int((game.levelProgress * 100).rounded()))%")
                // What's left before the next level, and when the next word is ready: one line, whose longest form
                // fits at the largest text on an iPhone SE: its size, the text's cap and its margins are
                // TomoPhoneHeader's, which TomoGame.restLinesSelfTest measures with
                if !typing {
                    Label { Text(game.phase == .resting ? game.restLines.left : game.whatsLeft()) } icon: {
                        Image(systemName: "flag.fill").foregroundStyle(Color(hex: "#34D399"))
                    }
                        .font(.system(size: TomoPhoneHeader.leftSize * textScale, weight: .medium))
                        .foregroundStyle(Color(hex: "#9EA3AC"))
                        .lineLimit(1).minimumScaleFactor(TomoGame.whatsLeftMinScale)
                        .padding(.horizontal, TomoPhoneHeader.margin)
                        .padding(.top, 8)
                }

                Spacer(minLength: 4)
                // Its frame's top is Tomo's ceiling, so an older, taller Tomo stands inside it, and a moment reaches into
                // the room above it (the what's-left line and the bar) for a moment (TomoBlobView.Stage.playTab, which
                // TomoBlob.phoneSelfTest checks, #287).
                TomoBlobView(state: shell.botState, growth: growth, material: .own, hello: true, feeling: game.feeling,
                             inEgg: game.inEgg, hatchWord: lang.target.lines.hello?.say, onHatch: { game.hatchSounds() },
                             stage: .playTab)
                    .frame(width: tomoSize, height: tomoSize)
                    .contentShape(Rectangle())
                    .onTapGesture { NotificationCenter.default.post(name: .triggerSlap, object: nil) }
                    .onLongPressGesture {   // resting a finger on Tomo: love, like resting the pointer on the Mac
                        if love.show(at: CACurrentMediaTime()) {
                            NotificationCenter.default.post(name: .triggerEmote, object: BotEmote.love)
                            loving = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + TomoLoveCooldown.seconds) { loving = false }
                        }
                    }
                    .accessibilityElement()
                    .accessibilityIdentifier("tomo")
                    .accessibilityLabel(ui("a11y.tomo", ["age": game.age]))
                    .accessibilityValue(loving ? ui("a11y.love") : "")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { NotificationCenter.default.post(name: .triggerSlap, object: nil) }
                speech
                    .frame(height: speechHeight, alignment: .top)
                    .padding(.horizontal, 24)
                Spacer(minLength: 4)

                answers
                    .frame(height: typing ? nil : answersHeight, alignment: .bottom)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .onChange(of: geo.size.height, initial: true) { _, h in height = h }
        }
        .foregroundStyle(Color(hex: "#F5F6F8"))
        .background(background.ignoresSafeArea().onTapGesture { typing = false })
        .animation(.easeInOut(duration: 0.35), value: game.phase)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: typing)
        .sheet(isPresented: wordCardShown) {
            if case .word(let w) = game.help { TomoWordSheet(word: w) }
        }
    }

    /// The word card is open: the game's help is a word (TomoGame.openWord).
    private var wordCardShown: Binding<Bool> {
        Binding(get: { if case .word = game.help { true } else { false } },
                set: { if !$0 { game.help = nil } })
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Text(TomoIdentity.appName)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .lineLimit(1).fixedSize()
            Text(game.age)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(Color(hex: "#FFD9A8"))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Color(hex: "#4A3424"), in: Capsule())
            Text(lang.learner("level", ["n": "\(game.level)"]))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(hex: "#C9CDD4"))
                .lineLimit(1).fixedSize()
            if game.isPracticeRound {
                Text(timeText("practice.chip", until: game.countsAgainAt, lang))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(hex: PhoneColors.practice))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer()
            Button { game.soundEnabled.toggle() } label: {
                Image(systemName: game.soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.08), in: Circle())
            }
            .accessibilityLabel(ui("a11y.sound"))
            .accessibilityValue(ui(game.soundEnabled ? "a11y.on" : "a11y.off"))
        }
        .padding(.horizontal, TomoPhoneHeader.margin)
        .padding(.top, 8)
    }

    // MARK: What Tomo says, and the result

    @ViewBuilder private var speech: some View {
        VStack(spacing: 10) {
            switch game.phase {
            case .grew:
                banner(lang.target.lines.grew,
                       lang.learner(game.stage > TomoGame.chatStage ? "grewOlder"
                                    : game.stage == TomoGame.chatStage ? "grewTalking" : "grewPhrases", ["age": game.age]))
            case .leveledUp:
                banner(lang.target.lines.levelUp, lang.learner("levelUp", ["level": "\(game.level)"]))
            case .resting:
                // Nothing counts right now: Tomo rests, and says when it's back (what's left is under the bar)
                banner(lang.target.lines.rest ?? lang.target.lines.seeYou, game.restLines.back)
            default:
                HStack(alignment: .center, spacing: 10) {
                    // Tap a word for its word card (TomoWordSheet)
                    TomoTappableLine(text: said, spacesOnly: !game.isChat)
                        .frame(maxHeight: 90)
                    if !said.isEmpty {
                        Button { game.replay() } label: {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(width: 38, height: 38)
                                .background(Color.white.opacity(0.1), in: Circle())
                        }
                        .accessibilityLabel(ui("a11y.replay"))
                    }
                }
                result
            }
        }
        .transaction { $0.animation = nil }      // a new round replaces the old one; no cross-fade
    }

    @ViewBuilder private var result: some View {
        let showMeaning = game.phase == .right || game.help == .hint
        HStack(spacing: 8) {
            if let o = game.outcome, game.phase != .thinking { PhoneOutcomeBadge(outcome: o) }
            if game.phase == .thinking { ProgressView().tint(.white) }
            if showMeaning {
                Text(meaningLine)
                    .font(.system(size: 15 * textScale))
                    .foregroundStyle(Color(hex: "#D5D8DE"))
                    .lineLimit(2).minimumScaleFactor(0.8)
            }
        }
        // Talking: why the answer got its result, and what Tomo read (romaji shows here as kana).
        if game.isChat, game.help != .hint, let you = game.lastAnswer, let o = game.outcome, game.phase != .thinking {
            Text("\(o.why(lang)) · \(lang.learner("you", ["x": you]))")
                .font(.system(size: 14 * textScale))
                .foregroundStyle(Color(hex: "#9EA3AC"))
                .multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.8)
        }
        if game.isChat, game.help == .hint, !game.line.examples.isEmpty {
            HStack(spacing: 6) {
                Text(lang.learner("hint.try")).font(.system(size: 11, weight: .bold)).foregroundStyle(Color(hex: "#9398A1"))
                ForEach(game.line.examples.prefix(2), id: \.self) { e in
                    Button { game.useExample(e) } label: {
                        Text(e).font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Color.white.opacity(0.1), in: Capsule())
                    }
                }
            }
        }
    }

    private var meaningLine: String {
        if game.isChat { return [game.line.romanization, game.line.translation].compactMap { $0 }.joined(separator: " · ") }
        return [game.round.romanization, game.round.meaning].compactMap { $0 }.joined(separator: " · ")
    }

    private func banner(_ title: String, _ subtitle: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 32, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
            Text(subtitle).font(.system(size: 15 * textScale)).foregroundStyle(Color(hex: "#C9CDD4"))
                .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.8)
        }
    }

    // MARK: Answers

    @ViewBuilder private var answers: some View {
        switch game.phase {
        case .resting:
            // Practice is a choice, so a quiet button; Tomo goes on resting otherwise
            VStack(spacing: 8) {
                PhonePill(title: lang.learner("practice.start"), icon: "arrow.triangle.2.circlepath",
                          color: PhoneColors.practice, scale: textScale) { game.startPractice() }
                Text(lang.learner("rest.practiceNote"))
                    .font(.system(size: 13 * textScale)).foregroundStyle(Color(hex: "#8E939C"))
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            }
        case .grew, .leveledUp:
            EmptyView()
        default:
            if game.isChat { chatInput }
            else if game.round.kind == .meaning || game.round.kind == .reply {
                VStack(spacing: 10) {
                    ForEach(game.round.choices) { c in
                        PhonePill(title: c.label ?? "", border: border(c), scale: textScale) { game.pick(c) }
                            .accessibilityValue(choiceState(c))
                    }
                }
            } else {
                HStack(spacing: 12) {
                    ForEach(game.round.choices) { c in
                        PhoneTile(choice: c, border: border(c), scale: textScale) { game.pick(c) }
                            .accessibilityValue(choiceState(c))
                    }
                }
            }
        }
    }

    private var chatInput: some View {
        HStack(spacing: 10) {
            Button { game.showHint() } label: {
                Image(systemName: "lightbulb").font(.system(size: 18, weight: .semibold))
                    .frame(width: 50, height: 50)
                    .background(Color.white.opacity(game.help == .hint ? 0.2 : 0.08), in: Circle())
            }
            .accessibilityLabel(lang.learner("hint"))
            TextField("\(lang.target.labels.answerPrompt) \(lang.learner("typeIn", ["language": lang.targetName]))",
                      text: $game.draft)
                .focused($typing)
                .submitLabel(.send)
                .onSubmit { game.submitDraft() }
                .font(.system(size: 17))
                .padding(.horizontal, 16).frame(height: 50)
                .background(Color.white.opacity(0.08), in: Capsule())
            Button { game.submitDraft() } label: {
                Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold))
                    .frame(width: 50, height: 50)
                    .background(Color(hex: game.draft.isEmpty ? "#3A3D44" : "#6366F1"), in: Circle())
            }
            .accessibilityLabel(ui("a11y.send"))
            .disabled(game.draft.isEmpty || game.phase != .asking)
        }
    }

    /// What VoiceOver adds about a choice once one is picked: the right one, or not that one.
    private func choiceState(_ c: TomoChoice) -> String {
        switch game.phase {
        case .right where c.id == game.round.answer: ui("a11y.right")
        case .wrong(let e) where e == c.id: ui("a11y.wrong")
        default: ""
        }
    }

    private func border(_ c: TomoChoice) -> Color {
        switch game.phase {
        case .right where c.id == game.round.answer: Color(hex: "#34D399")
        case .wrong(let e) where e == c.id: Color(hex: "#F4505E")
        default: Color.white.opacity(0.08)
        }
    }

    // MARK: Background: a soft wash that says how it went

    private var background: some View {
        ZStack {
            Color(hex: "#0E1014")
            RadialGradient(colors: [Color(hex: wash).opacity(0.45), .clear], center: .init(x: 0.5, y: 0.42),
                           startRadius: 10, endRadius: 420)
        }
    }

    private var wash: String {
        if game.isChat, let o = game.outcome, game.phase != .thinking {
            switch o {
            case .win(let counted): return counted ? "#2F8F6A" : "#3A3D44"
            case .loss: return "#9B2C3A"
            case .neutral: return "#3A3D44"
            }
        }
        switch game.phase {
        case .asking: return "#1F5C6E"
        case .thinking: return "#3B3F8F"
        case .right where game.outcome == .win(counted: false): return "#3A3D44"
        case .right: return game.round.need == .sleep ? "#3B3F8F" : "#2F8F6A"
        case .wrong: return "#9B2C3A"
        case .leveledUp, .grew: return "#9A6A1E"
        case .resting: return "#3A3D44"
        }
    }
}

// MARK: - Pieces

enum PhoneColors {
    static let practice = "#8FB8DE"   // the Mac card's practice tint
}

private struct PhoneTile: View {
    let choice: TomoChoice
    let border: Color
    var scale: CGFloat = 1      // Dynamic Type, capped (TomoPhoneView.textScale)
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                TomoPictureView(choice.emoji ?? "", size: 52, darkCard: true)   // a dark one on a light disc (#195)
                    .accessibilityHidden(choice.label != nil)   // "feed", not the emoji's name
                if let label = choice.label {
                    Text(label).font(.system(size: 13 * scale, weight: .medium)).foregroundStyle(Color(hex: "#9398A1"))
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 120)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(border, lineWidth: 2.5))
        }
        .buttonStyle(PressStyle())
    }
}

private struct PhonePill: View {
    let title: String
    var icon: String?
    var tint: String?
    var color: String?          // the text's color (a quiet button: the tint on a plain pill)
    var border: Color = Color.white.opacity(0.08)
    var scale: CGFloat = 1      // Dynamic Type, capped (TomoPhoneView.textScale)
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).accessibilityHidden(true) }
                Text(title).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(color.map { Color(hex: $0) } ?? Color(hex: "#F5F6F8"))
            .font(.system(size: 17 * scale, weight: .semibold))
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(tint.map { Color(hex: $0).opacity(0.3) } ?? Color.white.opacity(0.06), in: Capsule())
            .overlay(Capsule().stroke(border, lineWidth: 2))
        }
        .buttonStyle(PressStyle())
    }
}

private struct PhoneOutcomeBadge: View {
    let outcome: TomoOutcome
    @ObservedObject var lang = TomoLanguages.shared

    private var style: (icon: String, key: String, color: String) {
        switch outcome {
        case .win(true): ("checkmark.circle.fill", "outcome.win", "#34D399")
        case .win(false): ("checkmark.circle.fill", "outcome.practice", PhoneColors.practice)
        case .loss: ("xmark.circle.fill", "outcome.loss", "#F4505E")
        case .neutral: ("minus.circle.fill", "outcome.neutral", "#B0B5BE")
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: style.icon)
            Text(lang.learner(style.key))
        }
        .font(.system(size: 14, weight: .bold))
        .foregroundStyle(Color(hex: style.color))
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Color(hex: style.color).opacity(0.16), in: Capsule())
        .fixedSize()
    }
}

/// Buttons sink a little under the finger.
private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

extension Color {
    init(hex: String) {
        let v = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
