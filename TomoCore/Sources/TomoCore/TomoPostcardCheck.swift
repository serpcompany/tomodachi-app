import SwiftUI

// MARK: - The postcard fits its words (#248)
//
// What one week's snapshot can't show for every interface and pack. On the back, the facts are set in one size and
// each fits its column at it, so the grid never mixes two sizes: for Tomo's weeks (`weeks`: three- and four-digit
// numbers) in every ui pack, standing up (the iPhone, from an SE with Display Zoom to a Pro Max) and lying down (the
// Mac's window, and the picture to share). Each is read from the back as SwiftUI draws it (`TomoTextProbe`), so a
// change to how a fact is set, its cell or the grid fails here. On the front, Tomo's sign-off is one piece of the word
// flow, in every target pack's words and in each of their translations, and fits the label as one; the sleepy line
// ends with it, so a quiet week's card breaks after "Zz…" and never inside "See ya!". Run by `swift test` and
// TOMO_SELFTEST.

@MainActor
public enum TomoPostcardCheck {
    /// The cards the checks lay out. Standing up, the iPhone's, inside Together's side padding: on an SE with Display
    /// Zoom (320 pt, the narrowest iPhone), an SE and a Pro Max (440 pt). Lying down, the Mac's window at its widest, the
    /// picture to share, and a narrow card (300 pt), below anything the Mac shows. On the Mac's window and the picture to
    /// share, every fact fits at full size (`atFull`), so the Mac's card looks as it did before the shared size.
    static var cards: [(name: String, size: CGSize, portrait: Bool, atFull: Bool)] {
        func card(_ name: String, _ width: CGFloat, portrait: Bool, atFull: Bool = false)
            -> (name: String, size: CGSize, portrait: Bool, atFull: Bool) {
            (name, CGSize(width: width, height: width / TomoPostcardView.ratio(portrait: portrait)), portrait, atFull)
        }
        let inside = { (phone: CGFloat) in phone - 2 * TomoTogetherScreen.phonePadding }
        return [
            card("an SE with Display Zoom", inside(320), portrait: true),
            card("an SE", inside(TomoLargeTextCheck.phone), portrait: true),
            card("a Pro Max", inside(440), portrait: true),
            card("a narrow card", 300, portrait: false),
            card("the Mac", TomoTogetherScreen.macPostcardWidth, portrait: false, atFull: true),
            card("the picture to share", TomoPostcardImage.width - 2 * TomoPostcardImage.margin, portrait: false,
                 atFull: true),
        ]
    }

    public static func selfTest(_ check: (Bool, String) -> Void) {
        facts(check)
        first(check)
        signOff(check)
    }

    /// Tomo's weeks for the checks, in `ui`, from a Tomo met 1,000 days before (so days together has four digits): a big
    /// week that grew (four-digit counts, Lv 98 → 100, its front asleep, as no word was answered most), a big week at a
    /// three-digit level alone with a favourite word (its front awake), and a quiet one (asleep, two facts).
    static func weeks(_ ui: LearnerPack, pack: TargetPack, directory: URL) -> [TomoPostcard] {
        let end = TomoStats.dayStart(of: TomoClock.now)
        TomoStore(learner: ui.id, target: pack.id, directory: directory)?
            .saveTomo(.init(metAt: end.addingTimeInterval(-1_000 * 86_400), level: 1, age: 1))
        let stats = TomoStats(TomoProgress(pack: pack, learner: ui.id, directory: directory))
        func week(_ ago: Int) -> TomoStats.Summary {
            TomoStats.Summary(from: end.addingTimeInterval(Double(-7 * (ago + 1)) * 86_400),
                              to: end.addingTimeInterval(Double(-7 * ago) * 86_400))
        }
        var big = week(0)
        big.answers = 2_400
        big.wins = 1_500
        big.practice = 600
        big.misses = 300
        big.newWords = (0..<120).map { "new\($0)" }
        big.stronger = (0..<1_000).map { "stronger\($0)" }
        big.longestRun = 7
        big.levelFrom = 98
        big.levelTo = 100
        var level = big
        level.levelFrom = 100
        if let word = pack.levels.first?.itemIDs.first { level.answered = [word: 40] }
        var quiet = week(1)
        quiet.levelFrom = 100
        quiet.levelTo = 100
        return [stats.postcard(big, ui), stats.postcard(level, ui), stats.postcard(quiet, ui)]
    }

    /// Every fact of Tomo's weeks, in every ui pack, on every card, read from the back as drawn: each is set in the one
    /// size the layout gives the facts and fits its cell at it (so none shrinks alone), each cell is a column wide, and
    /// the cells sit in the layout's columns, on the card.
    static func facts(_ check: (Bool, String) -> Void) {
        let lang = TomoLanguages.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tomo-postcard-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        var count = 0, worst: (scale: CGFloat, what: String) = (1, ""), wrong: [String] = []
        var spare = CGFloat.infinity
        for ui in lang.learners {
            guard let pack = lang.targets.first(where: { $0.id != ui.id }) else { continue }
            for card in weeks(ui, pack: pack, directory: dir.appendingPathComponent(ui.id)) {
                for place in cards {
                for bold in [false, true] {
                    let what = "\(ui.id) on \(place.name)" + (bold ? " in Bold Text" : "")
                    let layout = TomoPostcardBack.FactsLayout(card: card, size: place.size, portrait: place.portrait, bold: bold)
                    let scale = layout.size / layout.full
                    if scale < worst.scale { worst = (scale, what) }
                    if place.atFull && layout.size < layout.full {
                        wrong.append("\(what): the facts are at " + String(format: "%.2f", scale) + " of full, not full size")
                    }
                    let laid = TomoTextProbe.render(TomoPostcardBack(card: card, portrait: place.portrait), size: place.size,
                                                    bold: bold)
                    let edge = place.size.width * TomoPostcardBack.FactsLayout.padding(place.portrait)
                    var columns = Set<Int>()
                    for fact in card.facts {
                        count += 1
                        guard let text = laid["fact:\(fact.id)"], let cell = laid["cell:\(fact.id)"] else {
                            wrong.append("\(what): \"\(fact.text)\" isn't drawn")
                            continue
                        }
                        let room = layout.column - (fact.dot == nil ? 0 : layout.dot)
                        spare = min(spare, text.offered - text.ideal.width)
                        let set = TomoTextProbe.ideal(fact.text, size: layout.size, bold: bold).width
                        let f = { (x: CGFloat) in String(format: "%.1f", x) }
                        if abs(text.ideal.width - set) > 0.5 {
                            wrong.append("\(what): \"\(fact.text)\" isn't set at the facts' size (\(f(text.ideal.width)) pt "
                                         + "wide, \(f(set)) at \(f(layout.size)) pt)")
                        }
                        if text.ideal.width > text.offered {
                            wrong.append("\(what): \"\(fact.text)\" shrinks alone (" + String(format: "%.2f pt in %.2f", text.ideal.width, text.offered) + ")")
                        }
                        if abs(cell.drawn.width - layout.column) > 0.5 || abs(text.offered - room) > 0.5 {
                            wrong.append("\(what): \"\(fact.text)\" isn't a column wide (its cell \(f(cell.drawn.width)) pt, "
                                         + "its text given \(f(text.offered)); the column \(f(layout.column)), its text \(f(room)))")
                        }
                        if cell.frame.minX < edge - 0.5 || cell.frame.maxX > place.size.width - edge + 0.5
                            || cell.frame.maxY > place.size.height + 0.5 {
                            wrong.append("\(what): \"\(fact.text)\" is off the card (\(cell.frame.integral))")
                        }
                        columns.insert(Int(cell.frame.minX.rounded()))
                    }
                    if columns.count != layout.columns {
                        wrong.append("\(what): the facts sit in \(columns.count) columns, not \(layout.columns)")
                    }
                }
                }
            }
        }
        check(count > 0 && wrong.isEmpty && worst.scale > TomoPostcardBack.FactsLayout.minScale,
              "postcard: the back as drawn sets every fact in one size, a column wide, and none shrinks alone, in every "
              + "interface on the iPhone and the Mac (at full size on the Mac and the picture to share), with Bold Text on and off "
              + "(\(count)); the smallest is " + String(format: "%.2f", worst.scale)
              + " of full" + (worst.what.isEmpty ? "" : " (\(worst.what))") + ", and the tightest fact has "
              + String(format: "%.1f", spare) + " pt to spare"
              + (wrong.isEmpty ? "" : ": " + wrong.prefix(4).joined(separator: ", ")))
    }

    /// A brand-new Tomo's first postcard, in every ui pack, on every card, read from the back as drawn: its one fact
    /// (when the first real one comes) is set at the layout's size in a cell a column wide, and wraps to 5 lines at most
    /// there, so its 5-line limit never shrinks or cuts it.
    static func first(_ check: (Bool, String) -> Void) {
        let lang = TomoLanguages.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tomo-postcard-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        var count = 0, most = (lines: 0, what: ""), wrong: [String] = []
        let f = { (x: CGFloat) in String(format: "%.1f", x) }
        for ui in lang.learners {
            guard let pack = lang.targets.first(where: { $0.id != ui.id }) else { continue }
            let card = TomoStats(TomoProgress(pack: pack, learner: ui.id, directory: dir.appendingPathComponent(ui.id)))
                .firstPostcard(ui)
            for place in cards {
            for bold in [false, true] {
                let what = "\(ui.id) on \(place.name)" + (bold ? " in Bold Text" : "")
                let layout = TomoPostcardBack.FactsLayout(card: card, size: place.size, portrait: place.portrait, bold: bold)
                let laid = TomoTextProbe.render(TomoPostcardBack(card: card, portrait: place.portrait), size: place.size,
                                                bold: bold)
                for fact in card.facts {
                    count += 1
                    guard let text = laid["fact:\(fact.id)"], let cell = laid["cell:\(fact.id)"] else {
                        wrong.append("\(what): \"\(fact.text)\" isn't drawn")
                        continue
                    }
                    let one = TomoTextProbe.ideal(fact.text, size: layout.size, bold: bold)
                    let all = TomoTextProbe.wrapped(fact.text, size: layout.size, width: text.offered, bold: bold)
                    let lines = Int((all.height / max(one.height, 1)).rounded())
                    if lines > most.lines { most = (lines, what) }
                    if abs(text.ideal.width - one.width) > 0.5 {
                        wrong.append("\(what): \"\(fact.text)\" isn't set at the layout's size (\(f(text.ideal.width)) pt wide, "
                                     + "\(f(one.width)) at \(f(layout.size)) pt)")
                    }
                    if abs(cell.drawn.width - layout.column) > 0.5 || abs(text.offered - layout.column) > 0.5 {
                        wrong.append("\(what): \"\(fact.text)\" isn't a column wide (its cell \(f(cell.drawn.width)) pt, its text "
                                     + "given \(f(text.offered)); the column \(f(layout.column)))")
                    }
                    if lines > 5 || abs(text.drawn.height - all.height) > 0.5 {
                        wrong.append("\(what): \"\(fact.text)\" takes \(lines) lines in \(f(text.offered)) pt and is drawn "
                                     + "\(f(text.drawn.height)) pt tall, not \(f(all.height))")
                    }
                    if cell.frame.maxY > place.size.height + 0.5 {
                        wrong.append("\(what): \"\(fact.text)\" is off the card (\(cell.frame.integral))")
                    }
                }
            }
            }
        }
        check(count > 0 && wrong.isEmpty,
              "postcard: a brand-new Tomo's first postcard sets its fact at the layout's size, a column wide, in 5 lines "
              + "at most, in every interface on the iPhone and the Mac, with Bold Text on and off (\(count)); the most is \(most.lines) "
              + "(\(most.what))" + (wrong.isEmpty ? "" : ": " + wrong.prefix(4).joined(separator: ", ")))
    }

    /// The least a piece of the front's label may shrink to fit it: below this it stops reading as the label's size.
    static let readable: CGFloat = 0.8
    /// The target packs the iPhone app leaves out of its bundle: on an iPhone's card, the check reports how far their
    /// label shrinks instead of holding it to `readable`. The same packs as ios-demo/scripts/strip-packs.sh strips;
    /// change both.
    static let notOnThePhone: Set<String> = ["es"]

    /// Tomo's sign-off never wraps inside itself, and the sleepy line ends with it; on the front as drawn, each piece
    /// of the label (a quiet week's "Zz…" and the sign-off, an awake week's word) fits it on one line, at `readable` of
    /// its size or more.
    static func signOff(_ check: (Bool, String) -> Void) {
        let lang = TomoLanguages.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tomo-postcard-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        var count = 0, worst: (scale: CGFloat, what: String) = (1, ""), wrong: [String] = []
        var off: (scale: CGFloat, what: String) = (1, "")
        for pack in lang.targets {
            guard let lines = pack.postcard else { continue }
            // Its words (the front and the message on the back) and what they mean in each interface (the gloss under
            // the message), as the postcard takes them.
            let pairs = [(lines.bye.say, lines.asleep.say)] + lang.learners.map { ui in
                (TomoStats.spoken(lines.bye, or: "", ui.id).gloss, TomoStats.spoken(lines.asleep, or: "", ui.id).gloss)
            }
            for (bye, asleep) in pairs {
                count += 1
                let words = TomoWordFlow.words(asleep)
                if TomoWordFlow.words(bye).count != 1 || words.last.map(String.init) != bye {
                    wrong.append("\(pack.id): \"\(asleep)\" wraps as " + words.joined(separator: " / "))
                }
            }
            // The front shows the target pack's own words, on an awake week's card and a quiet one's.
            guard let ui = lang.learners.first(where: { $0.id != pack.id }) ?? lang.learners.first else { continue }
            let fronts = weeks(ui, pack: pack, directory: dir.appendingPathComponent(pack.id)).dropFirst()
            for card in fronts {
                for place in cards {
                for bold in [false, true] {
                    let label = TomoPostcardFront.label(place.size, portrait: place.portrait)
                    let laid = TomoTextProbe.render(TomoPostcardFront(card: card, look: .mascot, material: .own,
                                                                      portrait: place.portrait, live: false),
                                                    size: place.size, bold: bold)
                    for (i, word) in TomoWordFlow.words(card.word).enumerated() {
                        count += 1
                        let what = "\(pack.id) on \(place.name)" + (bold ? " in Bold Text" : "")
                        guard let piece = laid["word:\(i)"] else {
                            wrong.append("\(what): \"\(word)\" isn't drawn")
                            continue
                        }
                        let scale = min(1, piece.drawn.width / max(piece.ideal.width, 1))
                        if place.portrait && notOnThePhone.contains(pack.id) {
                            if scale < off.scale { off = (scale, "\"\(word)\", \(what)") }
                            continue
                        }
                        if scale < worst.scale { worst = (scale, "\"\(word)\", \(what)") }
                        if scale < readable || piece.drawn.width > label.width + 0.5 {
                            wrong.append("\(what): \"\(word)\" " + String(format: "%.0f pt in %.0f, at %.2f of its size",
                                                                         piece.ideal.width, label.width, scale))
                        }
                    }
                }
                }
            }
        }
        check(count > 0 && wrong.isEmpty,
              "postcard: Tomo's sign-off is one piece in every pack and translation and ends the sleepy line, which "
              + "breaks only before it; on the front as drawn, each piece of the label fits it on one line at "
              + String(format: "%.1f", readable) + " of its size or more, with Bold Text on and off (\(count)); the smallest is "
              + String(format: "%.2f", worst.scale) + (worst.what.isEmpty ? "" : " (\(worst.what))")
              + (off.what.isEmpty ? "" : "; not on the iPhone, so only reported: " + String(format: "%.2f", off.scale)
                 + " (\(off.what))")
              + (wrong.isEmpty ? "" : ": " + wrong.prefix(4).joined(separator: ", ")))
    }
}

// MARK: - Reading the postcard as drawn

/// Test runs only: with one in the environment, the views marked `tomoProbe(_:)` (the back's facts and their cells, the
/// word flow's words, the first run's first words) or `tomoProbeText(_:)` (the first run's body text and eyebrows) report
/// how they were laid out, so a check reads the card as SwiftUI draws it, not the numbers that went into it.
final class TomoTextProbe: @unchecked Sendable {
    struct Laid {
        /// Its size with nothing proposed (one line of text at its font), the width it was offered, and the size it was
        /// drawn at (smaller than `ideal` when its text shrank).
        var ideal = CGSize.zero, offered: CGFloat = 0, drawn = CGSize.zero
        /// Where it was drawn on the card.
        var frame = CGRect.zero
    }
    fileprivate(set) var laid: [String: Laid] = [:]
    /// The strings the views marked `tomoProbeText(_:)` drew, as drawn (a step's body text and eyebrow).
    fileprivate(set) var texts: Set<String> = []
    static let space = "tomo.probe"

    /// What `view`, drawn `size` big as the screens draw it (2×, light; `bold`: with Bold Text on), reports, by key:
    /// the last of SwiftUI's passes.
    @MainActor static func render(_ view: some View, size: CGSize, bold: Bool = false) -> [String: Laid] {
        draw(view, size: size, bold: bold).laid
    }

    /// `render`, with the texts drawn too.
    @MainActor static func draw(_ view: some View, size: CGSize, bold: Bool = false) -> TomoTextProbe {
        let probe = TomoTextProbe()
        let r = ImageRenderer(content: view.frame(width: size.width, height: size.height)
            .coordinateSpace(.named(space))
            .environment(\.tomoTextProbe, probe)
            .environment(\.legibilityWeight, bold ? .bold : .regular)
            .environment(\.colorScheme, .light))
        r.scale = 2
        _ = r.cgImage
        return probe
    }

    /// The size of `text` on one line in the system font at `size` pt, as the probe reads a fact: to compare a fact's
    /// own with.
    @MainActor static func ideal(_ text: String, size: CGFloat, bold: Bool = false) -> CGSize {
        render(Text(text).font(.system(size: size)).lineLimit(1).tomoProbe("text").fixedSize(),
               size: CGSize(width: 2_000, height: 200), bold: bold)["text"]?.ideal ?? .zero
    }

    /// The size of `text` wrapped to `width` in the system font at `size` pt, with no line limit.
    @MainActor static func wrapped(_ text: String, size: CGFloat, width: CGFloat, bold: Bool = false) -> CGSize {
        render(Text(text).font(.system(size: size)).fixedSize(horizontal: false, vertical: true).tomoProbe("text")
                   .frame(width: width),
               size: CGSize(width: width, height: 2_000), bold: bold)["text"]?.drawn ?? .zero
    }
}

extension EnvironmentValues {
    @Entry var tomoTextProbe: TomoTextProbe? = nil
}

extension View {
    /// Reports how this view is laid out to the environment's `TomoTextProbe`, as `key`; without one (outside the checks),
    /// it adds nothing.
    func tomoProbe(_ key: String) -> some View { modifier(TomoProbed(key: key)) }

    /// Reports `text`, the string this view draws, to the environment's `TomoTextProbe`; without one, it adds nothing.
    func tomoProbeText(_ text: String) -> some View { modifier(TomoProbedText(text: text)) }
}

private struct TomoProbedText: ViewModifier {
    let text: String
    @Environment(\.tomoTextProbe) private var probe

    func body(content: Content) -> some View {
        if let probe {
            content.background(GeometryReader { _ in
                let _ = probe.texts.insert(text)
                Color.clear
            })
        } else {
            content
        }
    }
}

private struct TomoProbed: ViewModifier {
    let key: String
    @Environment(\.tomoTextProbe) private var probe

    func body(content: Content) -> some View {
        if let probe {
            Measure(key: key, probe: probe) { content }
                .background(GeometryReader { g in
                    let _ = probe.laid[key, default: .init()].frame = g.frame(in: .named(TomoTextProbe.space))
                    Color.clear
                })
        } else {
            content
        }
    }

    /// Passes its one view's proposal and place through, noting its ideal size, its offer and its size.
    private struct Measure: Layout {
        let key: String
        let probe: TomoTextProbe

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            subviews[0].sizeThatFits(proposal)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            var laid = probe.laid[key, default: .init()]
            laid.ideal = subviews[0].sizeThatFits(.unspecified)
            laid.offered = proposal.width ?? .infinity
            laid.drawn = bounds.size
            probe.laid[key] = laid
            subviews[0].place(at: bounds.origin, proposal: proposal)
        }
    }
}
