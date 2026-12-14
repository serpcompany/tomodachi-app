import CoreText
import SwiftUI

// MARK: - The first run shows its words whole (#322)
//
// What a step's snapshot can't show for every pack and phone. The ready step's first words each show whole, on one line
// at their full size, so a long word like イナイイナイバー！ is never smaller than the chips beside it, nor cut: read from the
// chips as SwiftUI draws them (`TomoTextProbe`), for every pair of packs, on an SE, a 17 Pro and a Pro Max, from the
// first run's smallest text to its largest (`TomoOnboardingView.textGrowth`). And every first-run text with Tomo's age
// in it (found in the packs: welcome back, hello, the ready step's eyebrow) never breaks inside the age, nor between it
// and its level ("1さい · Lv 1"), laid out by CoreText's line breaker (which SwiftUI's Text uses) at every width from
// well under an SE's column to a Pro Max's. Run by `swift test` and TOMO_SELFTEST.

@MainActor
public enum TomoFirstRunCheck {
    /// The first run's column on an SE, a 17 Pro and a Pro Max: the phone less its side padding.
    static let columns: [CGFloat] = [375, 402, 440].map { $0 - 2 * TomoOnboardingView.phonePadding }
    /// The first run's text scales: its smallest, the default and its largest.
    static let scales: [CGFloat] = [TomoOnboardingView.textGrowth.lowerBound, 1, TomoOnboardingView.textGrowth.upperBound]

    public static func selfTest(_ check: (Bool, String) -> Void) {
        firstWords(check)
        ages(check)
    }

    /// Every pair of packs a learner can have: the interface is never the target.
    static var pairs: [(ui: LearnerPack, target: TargetPack)] {
        let langs = TomoLanguages.shared
        return langs.targets.flatMap { target in langs.learners.filter { $0.id != target.id }.map { ($0, target) } }
    }

    /// The ready step's chips, as drawn in each column at each scale: each word as wide and as tall as it is on one line
    /// at its font (so it neither shrank nor wrapped), and each chip inside the column.
    static func firstWords(_ check: (Bool, String) -> Void) {
        var wrong: [String] = [], count = 0
        for (ui, target) in pairs {
            let words = FirstWordChips.words(target, learner: ui.id)
            if words.count < 3 { wrong.append("\(target.id) has \(words.count) first words") }
            for column in columns {
                for scale in scales {
                    let laid = TomoTextProbe.render(
                        FirstWordChips(words: words, scale: scale).frame(maxWidth: .infinity, alignment: .topLeading),
                        size: CGSize(width: column, height: 600))
                    let at = "\(target.id) for \(ui.id) in \(Int(column)) pt at " + String(format: "%.2fx", scale)
                    for (i, w) in words.enumerated() {
                        count += 1
                        guard let word = laid["word:\(i)"], let chip = laid["chip:\(i)"] else {
                            wrong.append("\"\(w.say)\" not drawn \(at)")
                            continue
                        }
                        if word.drawn.width < word.ideal.width - 0.5 || word.drawn.height > word.ideal.height + 0.5 {
                            wrong.append("\"\(w.say)\" " + String(format: "%.0f×%.0f of %.0f×%.0f pt ", word.drawn.width,
                                                                  word.drawn.height, word.ideal.width, word.ideal.height) + at)
                        }
                        if chip.frame.minX < -0.5 || chip.frame.maxX > column + 0.5 {
                            wrong.append("\"\(w.say)\"'s chip " + String(format: "%.0f to %.0f pt ", chip.frame.minX,
                                                                         chip.frame.maxX) + at)
                        }
                    }
                }
            }
        }
        check(count > 0 && wrong.isEmpty,
              "first run: every first word (\(count) chips, every pair of packs, an SE to a Pro Max, smallest to largest "
              + "text) shows whole on one line at its full size, inside the column: "
              + (wrong.isEmpty ? "all do" : "\(wrong.count) don't: " + wrong.prefix(6).joined(separator: ", ")))
    }

    /// Every first-run text in the packs with `{age}` in it, as a step draws it (`TomoOnboardingView.ageArgs`), for every
    /// age each target has, at a one- and a three-digit level, in the body's font at each scale: no line breaks inside
    /// the age, or between it and the level when the text has one. Each ui pack's ages must start a line at some width,
    /// so the widths reach the age.
    static func ages(_ check: (Bool, String) -> Void) {
        var wrong: [String: String] = [:], count = 0, starts: [String: Int] = [:]   // each break, at its first size and width
        let widths = Array(stride(from: CGFloat(200), through: columns.max() ?? 392, by: 1))
        for (ui, target) in pairs {
            let keys = ui.strings.filter { $0.key.hasPrefix("onboarding.") && $0.value.contains("{age}") }.keys.sorted()
            if keys.isEmpty { wrong["\(ui.id) has no first-run text with {age}"] = "" }
            for key in keys {
                for age in Set(target.levels.map(\.age)).sorted() {
                    for level in [1, 100] {
                        let args = TomoOnboardingView.ageArgs(target.ageLabel(age), level: level)
                        let text = ui(key, args) as NSString
                        let shown = text.range(of: args["age"] ?? "")
                        guard shown.location != NSNotFound else { wrong["\(ui.id) \(key) shows no age"] = ""; continue }
                        var piece = shown
                        if ui.strings[key]?.contains("{level}") == true {
                            let after = NSRange(location: NSMaxRange(shown), length: text.length - NSMaxRange(shown))
                            let lv = text.range(of: "\(level)", range: after)
                            guard lv.location != NSNotFound else { wrong["\(ui.id) \(key): no level after the age"] = ""; continue }
                            piece = NSRange(location: shown.location, length: NSMaxRange(lv) - shown.location)
                        }
                        for scale in scales {
                            let typesetter = typesetter(text as String, size: 15 * scale)
                            for width in widths {
                                count += 1
                                let breaks = lineBreaks(typesetter, length: text.length, width: width)
                                if breaks.contains(piece.location) { starts[ui.id, default: 0] += 1 }
                                if let b = breaks.first(where: { $0 > piece.location && $0 < NSMaxRange(piece) }) {
                                    let cut = text.substring(with: piece) as NSString
                                    let at = "\(ui.id) \(key) \"" + cut.substring(to: b - piece.location) + " / "
                                        + cut.substring(from: b - piece.location) + "\""
                                    let shown = String(at.filter { $0 != TomoLineBreaks.join })
                                    if wrong[shown] == nil { wrong[shown] = String(format: "at %.0f pt in %.0f", 15 * scale, width) }
                                }
                            }
                        }
                    }
                }
            }
        }
        let unreached = TomoLanguages.shared.learners.map(\.id).filter { (starts[$0] ?? 0) == 0 }
        check(count > 0 && wrong.isEmpty && unreached.isEmpty,
              "first run: every text with Tomo's age in every ui pack (\(count) layouts, every age, from 200 pt to a Pro "
              + "Max's column) keeps the age and its level whole, breaking before the age instead ("
              + starts.keys.sorted().map { "\($0) \(starts[$0] ?? 0)" }.joined(separator: ", ") + " times): "
              + (wrong.isEmpty ? (unreached.isEmpty ? "never inside" : "never reached in " + unreached.joined(separator: ", "))
                 : "\(wrong.count) break inside: " + wrong.keys.sorted().prefix(8).map { "\($0) \(wrong[$0] ?? "")" }
                    .joined(separator: ", ")))
    }

    /// CoreText's typesetter for `s` in the system font at `size` pt, as a step's body text draws it.
    static func typesetter(_ s: String, size: CGFloat) -> CTTypesetter {
        let font = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let text = NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        return CTTypesetterCreateWithAttributedString(text)
    }

    /// Where CoreText's line breaker starts each line after the first, in UTF-16 offsets, for a text `length` long laid
    /// out `width` wide.
    static func lineBreaks(_ typesetter: CTTypesetter, length: Int, width: CGFloat) -> [Int] {
        var out: [Int] = [], start = 0
        while start < length {
            start += max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(width)))
            if start < length { out.append(start) }
        }
        return out
    }
}
