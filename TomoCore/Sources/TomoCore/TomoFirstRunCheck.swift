import CoreText
import SwiftUI

// MARK: - The first run shows its words whole (#322)
//
// What a step's snapshot can't show for every pack and phone. The ready step's first words each show whole, on one line
// at their full size, so a long word like イナイイナイバー！ is never smaller than the chips beside it, nor cut: read from the
// chips as SwiftUI draws them (`TomoTextProbe`), for every pair of packs, on an SE, a 17 Pro and a Pro Max, from the
// first run's smallest text to its largest (`TomoOnboardingView.textGrowth`), and in the Mac's fixed window, which
// can't scroll, on one row. And every first-run text with Tomo's age in it (found in the packs: welcome back, hello,
// the ready step's eyebrow) never breaks inside the age, nor between it and its level ("1さい · Lv 1"), laid out by
// CoreText's line breaker (which SwiftUI's Text uses) at every width from well under an SE's column to a Pro Max's.
// Both reach the screens' own wiring: the real steps, drawn by TomoOnboardingView on the Mac and the iPhone, must draw
// those chips and exactly the age texts `TomoOnboardingView.ageText` makes. Run by `swift test` and TOMO_SELFTEST.

@MainActor
public enum TomoFirstRunCheck {
    /// The first run's column on an SE, a 17 Pro and a Pro Max: the phone less its side padding.
    static let columns: [CGFloat] = [375, 402, 440].map { $0 - 2 * TomoOnboardingView.phonePadding }
    /// The first run's column on the Mac: its fixed window less its side padding. Its text never scales.
    static let macColumn = TomoOnboardingView.macWindow.width - 2 * TomoOnboardingView.macPadding
    /// The first run's text scales: its smallest, the default and its largest.
    static let scales: [CGFloat] = [TomoOnboardingView.textGrowth.lowerBound, 1, TomoOnboardingView.textGrowth.upperBound]

    public static func selfTest(_ check: (Bool, String) -> Void) {
        firstWords(check)
        ages(check)
        realSteps(check)
    }

    /// Every pair of packs a learner can have: the interface is never the target.
    static var pairs: [(ui: LearnerPack, target: TargetPack)] {
        let langs = TomoLanguages.shared
        return langs.targets.flatMap { target in langs.learners.filter { $0.id != target.id }.map { ($0, target) } }
    }

    /// Where the chips are drawn: each phone's column at each scale, and the Mac's at 1, where they must fit one row.
    static var places: [(column: CGFloat, scale: CGFloat, oneRow: Bool)] {
        columns.flatMap { column in scales.map { (column, $0, false) } } + [(macColumn, 1, true)]
    }

    /// The ready step's chips, as drawn in each place: each word as wide and as tall as it is on one line at its font
    /// (so it neither shrank nor wrapped), each chip inside the column, and on the Mac every chip on the first row.
    static func firstWords(_ check: (Bool, String) -> Void) {
        var wrong: [String] = [], count = 0
        for (ui, target) in pairs {
            let words = FirstWordChips.words(target, learner: ui.id)
            if words.count < 3 { wrong.append("\(target.id) has \(words.count) first words") }
            for (column, scale, oneRow) in places {
                let laid = TomoTextProbe.render(
                    FirstWordChips(words: words, scale: scale)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading),
                    size: CGSize(width: column, height: 600))
                let at = "\(target.id) for \(ui.id) in \(Int(column)) pt" + (oneRow ? " (the Mac)" : "") + " at "
                    + String(format: "%.2fx", scale)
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
                    if oneRow && chip.frame.minY > 0.5 {
                        wrong.append("\"\(w.say)\"'s chip on a second row, "
                                     + String(format: "%.0f pt down, ", chip.frame.minY) + at)
                    }
                }
            }
        }
        check(count > 0 && wrong.isEmpty,
              "first run: every first word (\(count) chips, every pair of packs, an SE to a Pro Max, smallest to largest "
              + "text, and the Mac's window on one row) shows whole on one line at its full size, inside the column: "
              + (wrong.isEmpty ? "all do" : "\(wrong.count) don't: " + wrong.prefix(6).joined(separator: ", ")))
    }

    /// Every first-run text in the packs with `{age}` in it, as a step draws it (`TomoOnboardingView.ageText`), for every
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
                        let text = TomoOnboardingView.ageText(key, ui: ui, age: target.ageLabel(age),
                                                              level: level) as NSString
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

    /// The real steps with Tomo's age or its first words (hello, the ready step, welcome back), drawn by
    /// TomoOnboardingView for this Tomo and its packs, in the Mac's column and an SE's: every body text or eyebrow that
    /// shows the age is one `TomoOnboardingView.ageText` makes (so the sweep above covers it), and the ready step draws
    /// its first words in `FirstWordChips`, whole, on one row on the Mac. A step that goes around either fails here.
    static func realSteps(_ check: (Bool, String) -> Void) {
        let game = TomoGame.shared, langs = TomoLanguages.shared, ui = langs.learner
        let keys = ui.strings.keys.filter { $0.hasPrefix("onboarding.") && ui.strings[$0]?.contains("{age}") == true }
        let made = Set(keys.flatMap { key in
            let s = TomoOnboardingView.ageText(key, ui: ui, age: game.age, level: game.level)
            return [s, s.uppercased()]   // an eyebrow is drawn in capitals
        })
        /// `s` as a learner reads it: without the joiners and no-break spaces that hold it together, in capitals.
        func read(_ s: String) -> String {
            String(s.filter { $0 != TomoLineBreaks.join }).replacingOccurrences(of: String(TomoLineBreaks.keep), with: " ")
                .uppercased()
        }
        let words = FirstWordChips.words(langs.target, learner: ui.id)
        var wrong: [String] = [], ages = 0, chips = 0
        for shell in [TomoOnboarding.Shell.mac, .phone] {
            // Opened at the round: hatched, with nothing answered, saved or said.
            let model = TomoOnboarding(kind: .firstRun, shell: shell, start: .round, preview: true)
            let column = shell == .mac ? macColumn : columns[0]
            for step in [TomoOnboarding.Step.hatch, .ready, .welcomeBack] {
                let at = "\(shell) \(step)"
                let drawn = TomoTextProbe.draw(TomoOnboardingView(model: model, only: step),
                                               size: CGSize(width: column, height: 1_000))
                let showing = drawn.texts.filter { read($0).contains(read(game.age)) }
                if showing.isEmpty { wrong.append("\(at) shows no age") }
                for s in showing.sorted() {
                    ages += 1
                    if !made.contains(s) { wrong.append("\(at) draws its age without ageText") }
                }
                guard step == .ready else { continue }
                for (i, w) in words.enumerated() {
                    chips += 1
                    guard let word = drawn.laid["word:\(i)"], let chip = drawn.laid["chip:\(i)"] else {
                        wrong.append("\(at) draws \"\(w.say)\" without FirstWordChips")
                        continue
                    }
                    if word.drawn.width < word.ideal.width - 0.5 || word.drawn.height > word.ideal.height + 0.5 {
                        wrong.append("\(at) shrinks or wraps \"\(w.say)\"")
                    }
                    if shell == .mac, let first = drawn.laid["chip:0"], abs(chip.frame.minY - first.frame.minY) > 0.5 {
                        wrong.append("\(at) puts \"\(w.say)\" on a second row")
                    }
                }
            }
        }
        check(ages > 0 && chips > 0 && wrong.isEmpty,
              "first run: the real hello, ready and welcome back steps, on the Mac and the iPhone, draw Tomo's age only "
              + "through ageText (\(ages) texts) and their first words in whole chips (\(chips)): "
              + (wrong.isEmpty ? "they do" : "\(wrong.count) don't: " + wrong.prefix(6).joined(separator: ", ")))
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
