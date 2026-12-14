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
    /// The cards the checks lay out: the iPhone's, 16 pt in from each side of an SE and a Pro Max (100 × 132), and
    /// the Mac's window and the picture to share (148 × 100).
    static let cards: [(name: String, size: CGSize, portrait: Bool)] = [
        ("an SE", CGSize(width: 343, height: 343 * 1.32), true),
        ("a Pro Max", CGSize(width: 408, height: 408 * 1.32), true),
        ("the Mac", CGSize(width: 460, height: 460 / 1.48), false),
        ("the picture to share", CGSize(width: 656, height: 656 / 1.48), false),
    ]

    public static func selfTest(_ check: (Bool, String) -> Void) {
        facts(check)
        signOff(check)
    }

    /// Every fact of a big week, in every ui pack, at the one size the back gives them, fits its column.
    static func facts(_ check: (Bool, String) -> Void) {
        let lang = TomoLanguages.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tomo-postcard-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        var count = 0, worst: (scale: CGFloat, what: String) = (1, ""), wrong: [String] = []
        for ui in lang.learners {
            guard let pack = lang.targets.first(where: { $0.id != ui.id }) else { continue }
            let p = TomoProgress(pack: pack, learner: ui.id, directory: dir.appendingPathComponent(ui.id))
            let end = TomoStats.dayStart(of: TomoClock.now)
            var week = TomoStats.Summary(from: end.addingTimeInterval(-7 * 86_400), to: end)
            week.answers = 2_400
            week.wins = 1_500
            week.practice = 600
            week.misses = 300
            week.newWords = (0..<120).map { "new\($0)" }
            week.stronger = (0..<1_000).map { "stronger\($0)" }
            week.longestRun = 7
            week.levelFrom = 98
            week.levelTo = 100
            let card = TomoStats(p).postcard(week, ui)
            for place in cards {
                let layout = TomoPostcardBack.FactsLayout(card: card, size: place.size, portrait: place.portrait)
                let scale = layout.size / layout.full
                if scale < worst.scale { worst = (scale, "\(ui.id) on \(place.name)") }
                for fact in card.facts {
                    count += 1
                    let room = layout.column - (fact.dot == nil ? 0 : layout.dot)
                    let width = rendered(fact.text, size: layout.size, weight: .regular, design: .default)
                    if width > room + 0.5 {
                        wrong.append("\(ui.id) on \(place.name): \"\(fact.text)\" " + String(format: "%.0f in %.0f pt", width, room))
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
                let width = rendered(lines.bye.say, size: label.size, weight: .semibold, design: .rounded)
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

    /// How wide `s` is on one line, measured by SwiftUI's own text layout (at 2×, to the half point).
    static func rendered(_ s: String, size: CGFloat, weight: Font.Weight, design: Font.Design) -> CGFloat {
        let r = ImageRenderer(content: Text(s).font(.system(size: size, weight: weight, design: design)).lineLimit(1).fixedSize())
        r.scale = 2
        return r.cgImage.map { CGFloat($0.width) / 2 } ?? .infinity
    }
}
