import SwiftUI

// MARK: - The postcard fits its words (#248)
//
// What one week's snapshot can't show for every interface and pack. On the back, the facts are set in one size and
// each fits its column at it, so the grid never mixes two sizes: for a big week (three- and four-digit numbers) in
// every ui pack, standing up (the iPhone, as wide as an SE and a Pro Max show it) and lying down (the Mac's window,
// and the picture to share). On the front, Tomo's sign-off is one piece of the word flow, in every target pack's words
// and in each of their translations, and fits the label as one; the sleepy line ends with it, so a quiet week's card
// breaks after "Zz…" and never inside "See ya!". Measured with SwiftUI's own text layout. Run by `swift test` and
// TOMO_SELFTEST.

@MainActor
public enum TomoPostcardCheck {
    /// The cards the checks lay out. Standing up, the iPhone's, inside Together's side padding: on an SE with Display
    /// Zoom (320 pt, the narrowest iPhone), an SE and a Pro Max (440 pt). Lying down, the Mac's window at its widest, the
    /// picture to share, and a narrow card (300 pt), below anything the Mac shows.
    static var cards: [(name: String, size: CGSize, portrait: Bool)] {
        func card(_ name: String, _ width: CGFloat, portrait: Bool) -> (name: String, size: CGSize, portrait: Bool) {
            (name, CGSize(width: width, height: width / TomoPostcardView.ratio(portrait: portrait)), portrait)
        }
        let inside = { (phone: CGFloat) in phone - 2 * TomoTogetherScreen.phonePadding }
        return [
            card("an SE with Display Zoom", inside(320), portrait: true),
            card("an SE", inside(TomoLargeTextCheck.phone), portrait: true),
            card("a Pro Max", inside(440), portrait: true),
            card("a narrow card", 300, portrait: false),
            card("the Mac", TomoTogetherScreen.macPostcardWidth, portrait: false),
            card("the picture to share", TomoPostcardImage.width - 2 * TomoPostcardImage.margin, portrait: false),
        ]
    }

    public static func selfTest(_ check: (Bool, String) -> Void) {
        facts(check)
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

    /// Every fact of Tomo's weeks, in every ui pack, at the one size the back gives them, fits its column.
    static func facts(_ check: (Bool, String) -> Void) {
        let lang = TomoLanguages.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tomo-postcard-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        var count = 0, worst: (scale: CGFloat, what: String) = (1, ""), wrong: [String] = []
        for ui in lang.learners {
            guard let pack = lang.targets.first(where: { $0.id != ui.id }) else { continue }
            for card in weeks(ui, pack: pack, directory: dir.appendingPathComponent(ui.id)) {
            for place in cards {
                let layout = TomoPostcardBack.FactsLayout(card: card, size: place.size, portrait: place.portrait)
                let scale = layout.size / layout.full
                if scale < worst.scale { worst = (scale, "\(ui.id) on \(place.name)") }
                for fact in card.facts {
                    count += 1
                    let room = layout.column - (fact.dot == nil ? 0 : layout.dot)
                    let width = TomoCheck.textWidth(fact.text, size: layout.size, scale: 2)
                    if width > room + 0.5 {
                        wrong.append("\(ui.id) on \(place.name): \"\(fact.text)\" " + String(format: "%.0f in %.0f pt", width, room))
                    }
                }
            }
            }
        }
        check(count > 0 && wrong.isEmpty && worst.scale > TomoPostcardBack.FactsLayout.minScale,
              "postcard: a big week's facts share one size and each fits its column, in every interface on the iPhone "
              + "and the Mac (\(count)); the smallest is " + String(format: "%.2f", worst.scale) + " of full"
              + (worst.what.isEmpty ? "" : " (\(worst.what))")
              + (wrong.isEmpty ? "" : ": " + wrong.prefix(4).joined(separator: ", ")))
    }

    /// Tomo's sign-off never wraps inside itself, and the sleepy line ends with it.
    static func signOff(_ check: (Bool, String) -> Void) {
        let lang = TomoLanguages.shared
        var count = 0, wrong: [String] = []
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
            // The front shows the target pack's own words: as one piece, the sign-off fits the narrowest label with
            // no more shrinking than the flow allows a word, so it's never cut.
            for place in cards {
                let label = TomoPostcardFront.label(place.size, portrait: place.portrait)
                let width = TomoCheck.textWidth(lines.bye.say, size: label.size, weight: .semibold, design: .rounded, scale: 2)
                if width * TomoWordFlow.minScale > label.width {
                    wrong.append("\(pack.id) on \(place.name): \"\(lines.bye.say)\" " + String(format: "%.0f in %.0f pt", width, label.width))
                }
            }
        }
        check(count > 0 && wrong.isEmpty,
              "postcard: Tomo's sign-off is one piece in every pack and translation, fits the front's label, and ends the "
              + "sleepy line, which breaks only before it (\(count))"
              + (wrong.isEmpty ? "" : ": " + wrong.prefix(4).joined(separator: ", ")))
    }
}
