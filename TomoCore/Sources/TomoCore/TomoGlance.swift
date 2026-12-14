import Foundation
import SwiftUI

// MARK: - Tomo at a glance: what a widget shows
//
// The app writes one of these whenever progress changes; a widget (or anything else that can't run the
// game) reads it. All text is already in the learner's language, so the reader needs no language packs.
// It says what Tomo is doing, never how many words are waiting (decisions.md, 2026-10-11: no growing count of things
// to review or do): Tomo wants to play, lit amber like small Tomo on the Mac (`moment`, TomoMoment), or it rests until
// a time. It says what the app says (#192): the same rule for whether Tomo wants to play, and the app's own line for
// when it's back, on the person's own clock (`follow`).

public struct TomoGlance: Codable, Sendable, Hashable {
    public var growth: Double           // age step: 0 = 1さい … 5 = 6さい (TomoBlob)
    public var age: String              // "3さい"
    public var level: String            // "Lv 61"
    public var progress: Double         // the experience bar, 0…1
    public var waiting: Bool            // something counts now: Tomo wants to play (its asking pose)
    public var status: String           // what Tomo is doing: "Tomo wants to play", "Tomo is resting"
    public var nextDue: Date?           // when something counts again, if nothing does now (on the device's clock)
    public var statusLater: String      // the status from `nextDue` on ("Tomo wants to play")
    public var about: String            // the widget's description in the widget gallery
    public var invite: String           // what Tomo calls out when something is waiting ("あそぼ！")
    /// When Tomo's back, in the app's own words and clock ("Back at 2:57 PM", or "Back at 14:57": `backText`). The
    /// reader shows it as it is and never formats `nextDue` itself, so it can't say another time. Nil while Tomo wants
    /// to play, or with no time known (then `status`, "Tomo is resting").
    public var back: String?
    /// `back` from midnight on, once the day Tomo's back is today: the app's line as it says it that day, the time alone
    /// ("Back at 4:58 AM"), where `back` said "Back tomorrow, 4:58 AM" the day before (`pastMidnight`, #320). Formatted
    /// when the app writes the glance, so no widget or the card formats a time itself (#192). Nil unless Tomo's back
    /// tomorrow, and in a glance saved before it.
    public var backOnTheDay: String?
    /// When Tomo's back, short enough for the Lock Screen's inline widget beside the date (#301): "Back 10:58 PM" later
    /// today, "Back tomorrow" the next day (`inlineBack`). Nil while Tomo wants to play, with no time known, further off
    /// than tomorrow, or in a glance saved before it: then the inline widget says `status`, "Tomo is resting".
    public var backInline: String?
    /// The inline widget's line from midnight on, once the date beside it is the day Tomo's back: the time, "Back 4:58
    /// AM", where `backInline` said "Back tomorrow" the day before (`pastMidnight`). Formatted when the app writes the
    /// glance, so the widget never formats a time itself (#192). Nil unless `backInline` is the tomorrow line, and in a
    /// glance saved before it.
    public var backPastMidnight: String?
    public var play: String             // the Lock Screen card's button that opens a round there ("Play")
    public var updated: Date
    /// The moment's light, as on the Mac (TomoMoment's raw value): "waiting" while Tomo wants to play, none while it
    /// rests. Optional, so a glance saved before it still reads.
    public var moment: String?

    /// The moment's light, if any (`moment`).
    public var light: TomoMoment? { moment.flatMap(TomoMoment.init(rawValue:)) }

    /// What Tomo is doing, in one short line, as every widget says it: "Tomo wants to play", or when it's back (the
    /// app's own line, "Back at 10:12"), else "Tomo is resting". The Lock Screen's inline widget says this alone beside
    /// the date: with Tomo's call before it ("あそぼ！ Tomo wants to…") iOS cut it off, even on a 17 Pro (#247).
    public var line: String { waiting ? status : back ?? status }

    /// The Lock Screen's rectangular widget's top line, "3さい · Lv 61", leaving out what's unknown (a saved glance the
    /// widget can't read has neither), so it never draws a lone dot.
    public var ageAndLevel: String { [age, level].filter { !$0.isEmpty }.joined(separator: " · ") }

    /// The Lock Screen's inline widget's line, beside the date: `line`, with its own short line for when Tomo's back
    /// (`backInline`, #301), and never Tomo's call before it (#247).
    public var inlineLine: String { waiting ? status : backInline ?? status }

    /// The Lock Screen's inline widget, beside the date: `inlineLine`, as one Text, so iOS can still cut a longer line.
    /// The widget draws exactly this (`check-swift-text.mjs` holds TomoWidgetFace's `.inline` case to it) and
    /// `fitsBesideTheDate` measures it, so what's checked is what the Lock Screen shows (#247, #301).
    public var inline: Text { Text(inlineLine) }

    public init(growth: Double, age: String, level: String, progress: Double, waiting: Bool, status: String,
                nextDue: Date?, statusLater: String, about: String, invite: String, back: String?, play: String,
                updated: Date, moment: TomoMoment? = nil, backInline: String? = nil) {
        self.growth = growth; self.age = age; self.level = level; self.progress = progress; self.waiting = waiting
        self.status = status; self.nextDue = nextDue; self.statusLater = statusLater; self.about = about
        self.invite = invite; self.back = back; self.play = play; self.updated = updated
        self.moment = moment?.rawValue; self.backInline = backInline
    }

    /// What a widget says Tomo is doing, and its light: while something counts, Tomo wants to play, lit amber (the rule
    /// small Tomo's glow uses on the Mac); otherwise it rests. However many words are due, the same words: never a count.
    public static func state(somethingCounts: Bool) -> (status: String, moment: TomoMoment?) {
        (somethingCounts ? "glance.wants" : "glance.resting", TomoMoment.resting(somethingCounts: somethingCounts))
    }

    /// Tomo's state by the app's own rule and clock: while something counts (`TomoProgress.somethingCounts`, the rule
    /// the game asks or rests by: a due word, a new one, or one far enough along to review early), Tomo wants to play;
    /// otherwise it rests until something counts again (`nextCountsAt`, the time the app's resting card gives).
    @MainActor public mutating func follow(_ progress: TomoProgress, _ lang: TomoLanguages) {
        let counts = progress.somethingCounts
        set(counts: counts, until: counts ? nil : progress.nextCountsAt, lang)
    }

    /// Tomo wants to play (`counts`), lit amber; or it rests, unlit, until `until` (on Tomo's clock; nil: no time
    /// known), saying when in the app's own line, and in a short one beside the date; back tomorrow, each also as it
    /// reads from that day's midnight on (`pastMidnight`).
    @MainActor public mutating func set(counts: Bool, until: Date?, _ lang: TomoLanguages) {
        set(counts: counts, until: until, lang.learner)
    }

    /// `set` in `ui`'s words, on a 12- or 24-hour clock (the device's unless a check or render picks one).
    @MainActor public mutating func set(counts: Bool, until: Date?, _ ui: LearnerPack,
                                        hourCycle: Locale.HourCycle = Locale.current.hourCycle) {
        let state = Self.state(somethingCounts: counts)
        waiting = counts
        status = ui(state.status)
        moment = state.moment?.rawValue
        nextDue = counts ? nil : until.map(wallClock)
        back = counts ? nil : until.map { timeText("rest.back", until: $0, ui, hourCycle: hourCycle) }
        backOnTheDay = counts ? nil : until.flatMap {
            Calendar.current.isDateInTomorrow(wallClock($0))
                ? timeText("rest.back", until: $0, ui, hourCycle: hourCycle, onTheDay: true) : nil
        }
        let inline = counts ? nil : until.flatMap { Self.inlineBack(until: $0, ui, hourCycle: hourCycle) }
        backInline = inline?.line
        backPastMidnight = inline?.pastMidnight
    }

    /// When Tomo's back, for the inline widget beside the date (#301), shorter than the app's line so it fits there on
    /// an SE: "Back 10:58 PM" / "午後10:58にもどる" later today (`glance.inline.back`), and "Back tomorrow" / "あしたもどる"
    /// the next day, with no time (`glance.inline.tomorrow`: the date is right beside it, and the app and the
    /// rectangular widget say when), then from that day's midnight on, the time as later today (`pastMidnight`, once
    /// the date beside it is that day). Nil further off: the line would need a date, so the widget says Tomo's resting.
    @MainActor public static func inlineBack(until: Date, _ ui: LearnerPack,
                                             hourCycle: Locale.HourCycle = Locale.current.hourCycle)
        -> (line: String, pastMidnight: String?)? {
        let day = wallClock(until)
        let time = TomoLineBreaks.spoken(ui("glance.inline.back",
                                            ["time": tomoTime(until, ui, hourCycle: hourCycle, withDay: false)]))
        if Calendar.current.isDateInToday(day) { return (time, nil) }
        return Calendar.current.isDateInTomorrow(day) ? (TomoLineBreaks.spoken(ui("glance.inline.tomorrow")), time) : nil
    }

    /// Now that its next words have come due (a widget's later timeline entry): Tomo wants to play.
    public var cameDue: TomoGlance {
        var g = self
        g.waiting = true
        g.status = statusLater
        g.back = nil
        g.backOnTheDay = nil
        g.backInline = nil
        g.backPastMidnight = nil
        g.moment = TomoMoment.waiting.rawValue
        return g
    }

    /// From midnight on, once the day Tomo's back is today (a widget's midnight entry): the app's "Back tomorrow, 4:58
    /// AM" turns into "Back at 4:58 AM" (`backOnTheDay`, #320), and the inline widget's "Back tomorrow" into the time
    /// (`backPastMidnight`, #301). The same glance when there's no such line.
    public var pastMidnight: TomoGlance {
        guard backOnTheDay != nil || backPastMidnight != nil else { return self }
        var g = self
        g.back = backOnTheDay ?? back
        g.backInline = backPastMidnight ?? backInline
        g.backOnTheDay = nil
        g.backPastMidnight = nil
        return g
    }

    /// A widget's timeline from `now`, as WidgetKit's entries: the glance as it stands at `now`, then each change still
    /// to come, `pastMidnight` at the start of `nextDue`'s day and `cameDue` at `nextDue` (both on the device's clock;
    /// a rest that ends at midnight itself has no midnight entry, only `cameDue`).
    /// A timeline asked for after one of them starts with it, so a widget reloaded after midnight never says "Back
    /// tomorrow" on the day itself, nor one reloaded after `nextDue` that Tomo is still resting.
    public func timeline(from now: Date) -> [(date: Date, glance: TomoGlance)] {
        guard let next = nextDue else { return [(now, self)] }
        var shown = self, later: [(date: Date, glance: TomoGlance)] = []
        let midnight = Calendar.current.startOfDay(for: next)
        let changes = (midnight < next ? [(date: midnight, glance: pastMidnight)] : []) + [(date: next, glance: cameDue)]
        for change in changes where change.glance != self {
            if change.date <= now { shown = change.glance } else { later.append(change) }
        }
        return [(now, shown)] + later
    }

    /// The glance as it stands at `date` (`timeline(from:)`'s first entry): what the app wrote, `pastMidnight` from the
    /// start of `nextDue`'s day, `cameDue` from `nextDue`. What the Lock Screen card draws whenever iOS draws it, and
    /// what a widget's placeholder and snapshot show (`forWidgets`), so neither says "tomorrow" on the day itself.
    public func at(_ date: Date) -> TomoGlance { timeline(from: date)[0].glance }

    /// Nothing at all, a base for checks to fill in. No widget shows it: before the app has written a glance, a widget
    /// shows a new Tomo (`neverOpened`).
    public static let placeholder = TomoGlance(growth: 0, age: "", level: "", progress: 0, waiting: false,
                                               status: "", nextDue: nil, statusLater: "", about: "",
                                               invite: "", back: nil, play: "", updated: .distantPast)

    /// A glance's words in `ui`, for a Tomo at `level` (the app's, `TomoGame.glance`, and a new Tomo's), before it
    /// follows the app's rule for whether Tomo wants to play.
    static func made(growth: Double, age: String, level: Int, progress: Double, _ ui: LearnerPack,
                     invite: String) -> TomoGlance {
        TomoGlance(growth: growth, age: age, level: ui("level", ["n": "\(level)"]), progress: progress, waiting: false,
                   status: "", nextDue: nil, statusLater: ui(state(somethingCounts: true).status),
                   about: ui("glance.about"), invite: invite, back: nil, play: ui("glance.play"), updated: Date())
    }

    /// A brand-new Tomo, as the app would write it: 1さい at Lv 1 with an empty bar, wanting to play (a new Tomo has new
    /// words to learn), lit amber, in `ui`'s words and the target's (its age and call).
    public static func newTomo(_ ui: LearnerPack, age: TargetPack.AgeFormat, lines: TargetPack.Lines) -> TomoGlance {
        made(growth: 0, age: age.label(1), level: 1, progress: 0, ui, invite: lines.glanceInvite).cameDue
    }

    /// What a widget shows before the app has ever run, so nothing is in the App Group yet (#249): a new Tomo in the
    /// pair the app starts on (`TomoLanguages.firstPair`, English learning Japanese), read from the packs' files. The
    /// app's own pair isn't known until it runs (it's in the app's settings, not the App Group). Never blank: blank only
    /// if this build had no packs, and then the app wouldn't run either.
    public static let neverOpened = TomoLanguages.firstWords().map { newTomo($0.ui, age: $0.age, lines: $0.lines) }
        ?? placeholder

    /// What a widget shows, from what the app saved to the App Group (`saved`, as stored): the app's last glance, or a
    /// new Tomo while there's none (`neverOpened`). A saved glance it can't read (written by a build whose glance had
    /// other fields) is logged, and the widget says a new Tomo's line with no age or level, since the real ones are
    /// unknown, until the app writes again. The one place a widget's glance comes from (#249): the provider's
    /// placeholder, snapshot, timeline and gallery text all read `forWidgets`, and `check-swift-text.mjs` holds
    /// TomoWidgets.swift to it.
    public static func shown(saved: Data?) -> TomoGlance {
        guard let saved else { return neverOpened }
        do { return try JSONDecoder().decode(TomoGlance.self, from: saved) } catch {
            NSLog("Tomo: the widget couldn't read the app's saved glance, so it says Tomo's line alone: \(error)")
            var unread = neverOpened
            unread.age = ""; unread.level = ""
            return unread
        }
    }

    /// What a widget shows now: `shown` on what's saved in the App Group, as it stands now (`at`).
    public static var forWidgets: TomoGlance { shown(saved: savedData).at(Date()) }

    // Shared between the app and its widgets through an App Group, which each of them names in its Info.plist
    // (`TomoAppGroup`): the host app's identity, never TomoCore's. Nil where there's none (the Mac).
    public static let appGroup = Bundle.main.object(forInfoDictionaryKey: "TomoAppGroup") as? String
    private static var shared: UserDefaults? { appGroup.flatMap { UserDefaults(suiteName: $0) } }
    private static let key = "tomoGlance"

    /// The glance the app last saved, as stored; nil before it has saved one (and on the Mac, with no App Group).
    static var savedData: Data? { shared?.data(forKey: key) }

    public func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.shared?.set(data, forKey: Self.key)
    }

    /// What the widgets and reminders say, checked by TOMO_SELFTEST (run by the Mac's TomoIslandSelfTest): Tomo's
    /// state and light, never a count, in every ui pack; the app's own rule and time; the person's own clock.
    @MainActor public static func selfTest(_ check: (Bool, String) -> Void) {
        let wants = state(somethingCounts: true), rests = state(somethingCounts: false)
        check(wants.status == "glance.wants" && wants.moment == .waiting && rests.status == "glance.resting"
              && rests.moment == nil,
              "a widget says Tomo wants to play, lit amber like small Tomo on the Mac, or that it rests, unlit")
        var resting = placeholder
        resting.back = "-"; resting.backOnTheDay = "-"; resting.backInline = "-"; resting.backPastMidnight = "-"
        let came = resting.cameDue
        check(came.waiting && came.light == .waiting && came.status == placeholder.statusLater && came.back == nil
              && came.backOnTheDay == nil && came.backInline == nil && came.backPastMidnight == nil
              && came.inlineLine == came.status
              && came.pastMidnight == came,
              "when its next words come due, a widget's later entry has Tomo want to play, lit amber")
        var playing = placeholder
        playing.status = "+"; playing.backInline = "-"; playing.waiting = true
        var rested = playing
        rested.waiting = false
        check(playing.inlineLine == "+" && rested.inlineLine == "-",
              "beside the date, Tomo wanting to play says so, never a time it's back left in its glance; resting, it "
              + "says when it's back")
        check(TomoReminders.statusKey(due: 1) == TomoReminders.statusKey(due: 40)
              && TomoReminders.statusKey(due: 1) != TomoReminders.statusKey(due: 0),
              "a reminder says some words are back, the same words for one or forty: never how many")
        let keys = ["glance.wants", "glance.resting", "glance.back", "glance.new", "glance.about", "rest.back",
                    "glance.inline.back", "glance.inline.tomorrow"]
        let packs = TomoLanguages.shared.learners
        check(packs.allSatisfy { p in keys.allSatisfy { p.strings[$0] != nil } }
              && packs.allSatisfy { p in p.strings.filter { $0.key.hasPrefix("glance.") }.values.allSatisfy { !$0.contains("{n}") } }
              && packs.allSatisfy { $0.strings["rest.back"]?.contains("{time}") == true }
              && packs.allSatisfy(Self.saysWhenBesideTheDate),
              "every ui pack (\(packs.count)) says Tomo's state for the widgets, with no count in any of it")
        let old = #"{"growth":0,"age":"","level":"","progress":0,"waiting":true,"status":"","statusLater":"","about":"","#
            + #""invite":"","nextLabel":"","play":"","updated":0}"#
        let read: TomoGlance? = try? JSONDecoder().decode(TomoGlance.self, from: Data(old.utf8))
        let unlit = read.map {
            $0.light == nil && $0.back == nil && $0.backOnTheDay == nil && $0.backInline == nil && $0.backPastMidnight == nil
        } ?? false
        check(unlit, "a glance saved before the light, the app's line and the inline widget's still reads, unlit")
        beforeTheApp(check)
        followsTheApp(check)
        followsTheClock(check)
        fitsBesideTheDate(check)
        turnsAtMidnight(check)
        saysTodayFromMidnight(check)
        TomoGame.restLinesSelfTest(check)
    }

    /// `ui` has the inline widget's short lines for when Tomo's back (#301): today's with the time, tomorrow's without.
    private static func saysWhenBesideTheDate(_ ui: LearnerPack) -> Bool {
        let today: String? = ui.strings["glance.inline.back"], tomorrow: String? = ui.strings["glance.inline.tomorrow"]
        return today?.contains("{time}") == true && tomorrow.map { !$0.isEmpty && !$0.contains("{") } == true
    }

    /// The room an SE's Lock Screen leaves the inline widget beside the date, at `inlineSize` pt semibold: as wide as
    /// what it showed there before iOS cut it off (#247). The 17 Pro showed one more letter. Measured beside the English
    /// date "Mon 12" (#247's simulator had an English region): a Japanese-region iPhone draws a wider date ("14日(月)"),
    /// so its room may be smaller. Unmeasured; every line keeps to `inlineMost` instead, well under this room (#301).
    static let inlineSize: CGFloat = 17
    @MainActor static var inlineRoom: CGFloat {
        TomoLargeTextCheck.width("あそぼ！ Tomo wants t…", size: inlineSize, weight: .semibold)   // text-ok: what an SE showed beside the date (#247), a measuring stick
    }
    /// The widest an inline line may be (#301): 28 pt under `inlineRoom`, room for a wider date than the English one.
    static let inlineMost: CGFloat = 160

    /// What the inline widget says resting, in each ui pack, as #301 decided it: written out here rather than read from
    /// the packs, so changing a pack's words fails the checks. Later today, the time between `before` and `after`;
    /// tomorrow, `tomorrow` with no time; further off, `resting`.
    private static let decidedBeside: [String: (before: String, after: String, tomorrow: String, resting: String)] = [
        "en": ("Back ", "", "Back tomorrow", "Tomo is resting"),
        "ja": ("", "にもどる", "あしたもどる", "Tomoはひとやすみ中"),   // text-ok: the decided lines, the checks' expectation
    ]

    /// The time an inline line gives, as `decidedBeside` puts it in `ui`'s words ("Back 10:58 PM" → "10:58 PM"), with
    /// ICU's narrow no-break space before AM or PM as a plain one. Nil if the line isn't one that gives a time.
    private static func timeBeside(_ line: String?, _ ui: String) -> String? {
        guard let line, let words = decidedBeside[ui], line.hasPrefix(words.before), line.hasSuffix(words.after),
              line != words.tomorrow, line.count > words.before.count + words.after.count else { return nil }
        return String(line.dropFirst(words.before.count).dropLast(words.after.count))
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    /// The Lock Screen's inline widget (`inline`, as the widget draws it) says Tomo's line with no call before it (#247),
    /// and every line it can say keeps to `inlineMost`, under the room beside the date on an SE, in every ui pack: Tomo
    /// wants to play, resting, back later today on a 24- or 12-hour clock (night, noon and morning), back tomorrow, and
    /// back further off (#301).
    /// Each says what was decided, in the words written out in `decidedBeside` and at the times written out here: today's
    /// gives the time, tomorrow's gives none and then the time from midnight on (`pastMidnight`), further off says Tomo's
    /// resting. Measured with SwiftUI's own text layout, on
    /// the glance `set` makes, as the app makes it.
    @MainActor private static func fitsBesideTheDate(_ check: (Bool, String) -> Void) {
        // Which day a line says is the device's (`isDateInToday`), not Tomo's clock, so `TomoClock` can't hold it still:
        // a run that crossed midnight set some lines on the day after, and measures once more, all on one day.
        let day = Calendar.current.startOfDay(for: Date())
        let lang = TomoLanguages.shared, room = inlineRoom
        // Each line once, by what it is ("en wants"), at its widest as drawn: with every allowed target's call set, so
        // a call drawn before the line would be measured.
        var measured: [String: (line: String, w: CGFloat)] = [:], wrong: [String] = []
        func measure(_ what: String, _ g: TomoGlance) {
            let w = TomoLargeTextCheck.width(g.inline, size: inlineSize, weight: .semibold)
            if w > measured[what]?.w ?? -1 { measured[what] = (g.inlineLine, w) }
        }
        for ui in lang.learners {
            var rests = placeholder
            rests.set(counts: false, until: nil, ui)
            measure("\(ui.id) resting", rests)
            for target in lang.targets where TomoLanguages.allows(learner: ui.id, target: target.id) {
                var wants = placeholder
                wants.invite = target.lines.glanceInvite
                wants.set(counts: true, until: nil, ui)
                measure("\(ui.id) wants", wants)
            }
            guard let words = decidedBeside[ui.id] else {
                wrong.append("\(ui.id): what its inline widget says isn't written out in `decidedBeside`")
                continue
            }
            // The time of day each clock gives, written out in each ui pack's words: night, noon and morning, each with a
            // two-digit hour (a one-digit hour is narrower), before and after noon on the 12-hour clock.
            let clocks: [(Locale.HourCycle, hour: Int, time: [String: String])] = [
                (.zeroToTwentyThree, 22, ["en": "22:58", "ja": "22:58"]),
                (.zeroToTwentyThree, 12, ["en": "12:58", "ja": "12:58"]),
                (.zeroToTwentyThree, 10, ["en": "10:58", "ja": "10:58"]),
                (.oneToTwelve, 22, ["en": "10:58 PM", "ja": "午後10:58"]),   // text-ok: the time the check expects
                (.oneToTwelve, 12, ["en": "12:58 PM", "ja": "午後12:58"]),   // text-ok: the time the check expects
                (.oneToTwelve, 10, ["en": "10:58 AM", "ja": "午前10:58"]),   // text-ok: the time the check expects
            ]
            for (hourCycle, hour, time) in clocks {
                for (day, days) in [("today", 0), ("tomorrow", 1), ("in 3 days", 3)] {
                    var back = rests
                    back.set(counts: false, until: TomoGame.wallDate(hour: hour, minute: 58, days: days), ui,
                             hourCycle: hourCycle)
                    let what = "\(ui.id) \(time[ui.id] ?? "?") \(day)", night = back.pastMidnight
                    measure(what, back)
                    if days == 1 { measure("\(what), from midnight", night) }
                    // From midnight on, tomorrow's line gives the time as today's does; the others have no such line.
                    let says = days == 0 ? timeBeside(back.inlineLine, ui.id) == time[ui.id] && night == back
                        : days == 1 ? back.inlineLine == words.tomorrow && timeBeside(night.inlineLine, ui.id) == time[ui.id]
                        : back.inlineLine == words.resting && night == back
                    if !says || back.back == nil {
                        wrong.append("\(what) says \"\(back.inlineLine)\", from midnight \"\(night.inlineLine)\"")
                    }
                }
            }
        }
        func pt(_ w: CGFloat) -> String { String(format: "%.0f pt", w) }
        func said(_ e: (key: String, value: (line: String, w: CGFloat))) -> String {
            "\(e.key) \"\(e.value.line)\" (\(pt(e.value.w)))"
        }
        let all = measured.sorted { $0.key < $1.key }
        wrong += all.filter { $0.value.line.isEmpty || !$0.value.w.isFinite || $0.value.w > inlineMost }.map(said)
        let widest = all.max { $0.value.w < $1.value.w }
        if Calendar.current.startOfDay(for: Date()) != day { return fitsBesideTheDate(check) }
        // A render that gives no image measures as infinitely wide (`TomoLargeTextCheck.width`): fail, never pass.
        check(!all.isEmpty && wrong.isEmpty && room.isFinite
              && widest.map { $0.value.w.isFinite && $0.value.w > 0 } == true,
              "the Lock Screen's inline widget says Tomo's line with no call before it, back later today with the time, "
              + "back tomorrow without and with it from midnight on, and all \(all.count) of its lines keep to \(pt(inlineMost)), under the "
              + "\(pt(room)) beside the English date on an SE: "
              + (wrong.isEmpty ? "the widest, " + (widest.map(said) ?? "none") : wrong.joined(separator: ", ")))
    }

    /// A widget's timeline (`timeline(from:)`) turns "Back tomorrow" into the time at midnight, as the date beside it
    /// turns to the day Tomo's back, then has Tomo want to play when its words come due; one asked for later starts with
    /// the glance as it stands then, which is what `at` gives. Back later today or further off, there's no midnight
    /// entry, nor for a rest that ends at midnight itself (one entry at a moment, never two). At set moments, so
    /// whenever the check runs, it's the same.
    @MainActor private static func turnsAtMidnight(_ check: (Bool, String) -> Void) {
        let ui = TomoLanguages.shared.learner
        func resting(days: Int) -> TomoGlance {
            var g = placeholder
            g.set(counts: false, until: TomoGame.wallDate(hour: 22, minute: 58, days: days), ui)
            return g
        }
        func gives(_ g: TomoGlance, from now: Date, _ expected: [(Date, TomoGlance)]) -> Bool {
            let t = g.timeline(from: now)
            return t.map(\.date) == expected.map(\.0) && t.map(\.glance) == expected.map(\.1) && g.at(now) == t[0].glance
        }
        let tomorrow = resting(days: 1), others = [resting(days: 0), resting(days: 3)]
        guard let next = tomorrow.nextDue else { check(false, "resting until tomorrow, a glance has a time"); return }
        let midnight = Calendar.current.startOfDay(for: next), night = tomorrow.pastMidnight, came = tomorrow.cameDue
        // Resting until midnight itself, to the instant (Tomo's clock and the wall clock differ by a few microseconds).
        var atMidnight = tomorrow
        atMidnight.nextDue = midnight
        let evening = midnight.addingTimeInterval(-3600), early = midnight.addingTimeInterval(60)
        check(gives(tomorrow, from: evening, [(evening, tomorrow), (midnight, night), (next, came)])
              && gives(tomorrow, from: early, [(early, night), (next, came)])
              && gives(tomorrow, from: next + 60, [(next + 60, came)])
              && night.inlineLine != tomorrow.inlineLine && night.backInline == tomorrow.backPastMidnight
              && night.line != tomorrow.line && night.back == tomorrow.backOnTheDay && !night.waiting
              && others.allSatisfy { g in
                  g.nextDue.map { gives(g, from: $0 - 60, [($0 - 60, g), ($0, g.cameDue)]) } == true
              }
              && atMidnight.pastMidnight != atMidnight
              && gives(atMidnight, from: evening, [(evening, atMidnight), (midnight, atMidnight.cameDue)])
              && gives(placeholder, from: evening, [(evening, placeholder)]),
              "resting until tomorrow, the widgets say \"\(tomorrow.line)\" (inline \"\(tomorrow.inlineLine)\") until "
              + "midnight, then \"\(night.line)\" (\"\(night.inlineLine)\"), then Tomo wants to play; a timeline asked for "
              + "later starts where it stands then, as `at` does, and back later today, further off or at midnight itself "
              + "has no midnight entry")
    }

    /// Every place a resting Tomo says when it's back, the evening before and from midnight on (#320): resting until
    /// 4:58 tomorrow, as the app writes it now, the app's line (the rectangular and Home Screen widgets and the Lock
    /// Screen card: `line`) and the inline widget's (`inlineLine`) say tomorrow until midnight, then the time as today
    /// does, in each ui pack's words and on each clock, written out here. Each is read as a widget's timeline shows it
    /// and as `at` gives it (the card, and a widget's placeholder and snapshot), at set moments: 23:00 the evening
    /// before, 00:01, and once Tomo's back, when it wants to play.
    @MainActor private static func saysTodayFromMidnight(_ check: (Bool, String) -> Void) {
        // Which day a line says is the device's (`isDateInTomorrow`): a run that crossed midnight measures once more.
        let day = Calendar.current.startOfDay(for: Date())
        // Each clock's lines in each ui pack's words: the app's line the day before and from midnight on, then the
        // inline widget's.
        let decided: [(Locale.HourCycle, [String: [String]])] = [
            (.zeroToTwentyThree, ["en": ["Back tomorrow, 04:58", "Back at 04:58", "Back tomorrow", "Back 04:58"],
                                  "ja": ["明日 4:58にもどってきます", "4:58にもどってきます", "あしたもどる", "4:58にもどる"]]),   // text-ok: the decided lines
            (.oneToTwelve, ["en": ["Back tomorrow, 4:58 AM", "Back at 4:58 AM", "Back tomorrow", "Back 4:58 AM"],
                            "ja": ["明日午前4:58にもどってきます", "午前4:58にもどってきます", "あしたもどる", "午前4:58にもどる"]]),   // text-ok: the decided lines
        ]
        func plain(_ line: String) -> String { line.replacingOccurrences(of: "\u{202F}", with: " ") }
        var said: [String] = [], wrong: [String] = []
        for ui in TomoLanguages.shared.learners {
            for (hourCycle, words) in decided {
                guard let w = words[ui.id], w.count == 4 else {
                    wrong.append("\(ui.id): what it says the day before and from midnight isn't written out here")
                    continue
                }
                var g = placeholder
                g.statusLater = ui("glance.wants")
                g.set(counts: false, until: TomoGame.wallDate(hour: 4, minute: 58, days: 1), ui, hourCycle: hourCycle)
                guard let next = g.nextDue else { wrong.append("\(ui.id): resting, no time"); continue }
                let midnight = Calendar.current.startOfDay(for: next), timeline = g.timeline(from: midnight - 3600)
                // What a widget's timeline shows at `t` (its last entry by then), and what `at` gives there.
                func shown(_ t: Date) -> [TomoGlance] { [timeline.last { $0.date <= t }?.glance ?? g, g.at(t)] }
                for (t, when, line, inline) in [(midnight - 3600, "23:00", w[0], w[2]), (midnight + 60, "00:01", w[1], w[3])] {
                    let seen = shown(t)
                    if seen.contains(where: { plain($0.line) != line || plain($0.inlineLine) != inline || $0.waiting }) {
                        wrong.append("\(ui.id) at \(when) says " + seen.map { "\"\($0.line)\" / \"\($0.inlineLine)\"" }
                            .joined(separator: ", ") + ", not \"\(line)\" / \"\(inline)\"")
                    }
                }
                let back = shown(next + 60)
                if !back.allSatisfy({ $0.waiting && $0.line == ui("glance.wants") && $0.inlineLine == $0.line }) {
                    wrong.append("\(ui.id) once Tomo's back says \"\(back.map(\.line))\"")
                }
                said.append("\(ui.id) \"\(g.line)\" → \"\(g.at(midnight + 60).line)\"")
            }
        }
        if Calendar.current.startOfDay(for: Date()) != day { return saysTodayFromMidnight(check) }
        check(!said.isEmpty && wrong.isEmpty,
              "resting until tomorrow, every widget and the Lock Screen card say tomorrow until midnight, then the time "
              + "as today, in each language and on each clock: "
              + (wrong.isEmpty ? said.joined(separator: ", ") : wrong.joined(separator: "; ")))
    }

    /// Before the app has ever run, a widget shows a new Tomo, never a blank (#249): in every ui pack, with each target it
    /// may learn, 1さい at Lv 1 with an empty bar, wanting to play, lit amber, and every word a widget draws is real (none
    /// empty, none a key the pack lacks). It's what the app writes for a new Tomo: the app's rule, followed on a new
    /// Tomo's words, changes nothing. The widget's own (`neverOpened`, read from the packs' files alone) is the first
    /// pair's, and it's what a widget shows while nothing is saved (`shown`); once the app has saved a glance, the
    /// widget shows that one, and one it can't read gets that new Tomo's line with no age or level.
    @MainActor private static func beforeTheApp(_ check: (Bool, String) -> Void) {
        let lang = TomoLanguages.shared
        // What a new Tomo's age and level say, written out rather than worked out by the code under test; a pack
        // added later is held to its words having a 1 and no placeholder left.
        let ages = ["ja": "1さい", "en": "age 1", "es": "1 año"]   // text-ok: the packs' age 1, the check's expectation
        let levels = ["en": "Lv 1", "ja": "Lv 1"]
        func says(_ word: String, _ expected: String?) -> Bool {
            expected.map { word == $0 } ?? (word.contains("1") && !word.contains("{"))
        }
        var said: [String] = [], wrong: [String] = []
        for ui in lang.learners {
            for target in lang.targets where TomoLanguages.allows(learner: ui.id, target: target.id) {
                let g = newTomo(ui, age: target.age, lines: target.lines)
                let keys = ["level", "glance.wants", "glance.about", "glance.play"].filter { ui.strings[$0] == nil }
                let words: KeyValuePairs = ["age": g.age, "level": g.level, "line": g.line, "about": g.about,
                                            "play": g.play, "call": g.invite]
                let blank = words.filter { $0.value.trimmingCharacters(in: .whitespaces).isEmpty }.map(\.key)
                let pair = "\(ui.id) learning \(target.id)"
                said.append("\(pair) \"\(g.age) · \(g.level) · \(g.line)\"")
                if !keys.isEmpty || !blank.isEmpty { wrong.append("\(pair) lacks \((keys + blank).joined(separator: ", "))") }
                if !(g.waiting && g.light == .waiting && g.status == ui("glance.wants") && g.back == nil
                     && g.nextDue == nil && g.progress == 0 && g.growth == 0 && says(g.age, ages[target.id])
                     && says(g.level, levels[ui.id])) {
                    wrong.append("\(pair) isn't a new Tomo wanting to play")
                }
            }
        }
        check(!said.isEmpty && wrong.isEmpty,
              "before the app has run, a widget shows a new Tomo wanting to play, lit amber, never a blank: "
              + (wrong.isEmpty ? said.joined(separator: ", ") : wrong.joined(separator: "; ")))

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tomo-glance-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let new = newTomo(lang.learner, age: lang.target.age, lines: lang.target.lines)
        var followed = new
        followed.follow(TomoProgress(pack: lang.target, learner: lang.learner.id, directory: dir), lang)
        check(followed == new, "a new Tomo's glance is what the app writes for one: its rule, on a new Tomo's words, "
              + "has it want to play too")

        let first = TomoLanguages.firstPair(targets: lang.targets.map(\.id), learners: lang.learners.map(\.id))
        var widget = neverOpened, expected = lang.learners.first { $0.id == first.learner }.flatMap { ui in
            lang.targets.first { $0.id == first.target }.map { newTomo(ui, age: $0.age, lines: $0.lines) }
        }
        widget.updated = .distantPast; expected?.updated = .distantPast
        var saved = made(growth: 2, age: "-", level: 7, progress: 0.5, lang.learner, invite: "-")
        saved.updated = Date(timeIntervalSinceReferenceDate: 0)
        let kept = (try? JSONEncoder().encode(saved)).map { shown(saved: $0) }
        check(widget == expected && shown(saved: nil) == neverOpened && saved != neverOpened && kept == saved,
              "the widget's own new Tomo, read from the packs' files alone, is the \(first.learner) learning "
              + "\(first.target) one; a widget shows it while nothing is saved (\"\(neverOpened.age) · "
              + "\(neverOpened.level) · \(neverOpened.line)\", gallery text \"\(neverOpened.about)\"), and the app's "
              + "glance as saved once there's one")

        var fields = (try? JSONEncoder().encode(saved)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        fields?["about"] = nil
        let unread = fields.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.map { shown(saved: $0) }
        check(unread?.line == neverOpened.line && unread?.age == "" && unread?.level == "" && unread?.ageAndLevel == ""
              && unread?.about == neverOpened.about && unread?.progress == 0 && neverOpened.ageAndLevel.contains(" · "),
              "a saved glance a widget can't read (one missing its gallery text) says a new Tomo's line, \""
              + "\(neverOpened.line)\", with no age or level, rather than a new Tomo's 1 or a blank")
    }

    /// The Lock Screen card, the Dynamic Island and the widgets say what the app says (#192), on a testing Tomo in a
    /// temporary folder that learned a whole level in one sitting: nothing counts until its words are halfway to due.
    @MainActor private static func followsTheApp(_ check: (Bool, String) -> Void) {
        let lang = TomoLanguages.shared
        guard let pack = lang.targets.first(where: { $0.id == "ja" }) else { check(false, "the Japanese pack loads"); return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tomo-glance-\(UUID().uuidString)")
        let savedOffset = TomoClock.offset
        defer { TomoClock.offset = savedOffset; try? FileManager.default.removeItem(at: dir) }
        let p = TomoProgress(pack: pack, learner: "en", directory: dir)
        for id in pack.levels[0].itemIDs { p.answeredRight(id, mode: "picture", wrongTries: 0, hint: false) }
        var g = placeholder
        g.follow(p, lang)
        let back = p.nextCountsAt, firstDue = p.items.values.compactMap(\.due).min()
        let sameTime = g.nextDue.flatMap { n in back.map { abs(n.timeIntervalSince(wallClock($0))) < 1 } } ?? false
        // Beside the date, its own short line (`decidedBeside`) with the app's time: later today the time the app's
        // line gives, the next day "Back tomorrow" and that time from midnight on, further off none.
        let said = (g.back ?? "").replacingOccurrences(of: "\u{202F}", with: " "), cal = Calendar.current
        func hasTheTime(_ line: String?) -> Bool { timeBeside(line, lang.learner.id).map { said.contains($0) } == true }
        // From midnight on, the app's line as today's, the day before Tomo's back alone (#320).
        let beside = back.map(wallClock).map { day in
            cal.isDateInToday(day) ? hasTheTime(g.backInline) && g.backPastMidnight == nil && g.backOnTheDay == nil
                : cal.isDateInTomorrow(day) ? g.backInline == decidedBeside[lang.learner.id]?.tomorrow
                    && hasTheTime(g.backPastMidnight) && g.backOnTheDay == timeText("rest.back", until: back, lang.learner,
                                                                                     onTheDay: true)
                    && g.backOnTheDay != g.back
                : g.backInline == nil && g.backPastMidnight == nil && g.backOnTheDay == nil
        } ?? false
        check(!p.somethingCounts && !g.waiting && g.light == nil && sameTime && g.back == backText(until: back, lang)
              && beside && (firstDue ?? .distantPast) > (back ?? .distantFuture),
              "resting, the card gives the app's own time and line (\(g.back ?? "none"); beside the date, "
              + "\(g.inlineLine)): when answers count again, not when the first word is due, later")
        guard let back else { return }
        TomoClock.offset += back.timeIntervalSince(TomoClock.now) + 60
        g.follow(p, lang)
        check(p.dueItems.isEmpty && !p.canTeachNew && p.somethingCounts && g.waiting && g.light == .waiting
              && g.status == lang.learner("glance.wants") && g.back == nil && g.backInline == nil && g.nextDue == nil,
              "a word far enough along to review early, none due: the card says Tomo wants to play, lit amber, as the "
              + "app asks it")
    }

    /// Every time Tomo shows is on the person's own 12- or 24-hour clock, in either language (`tomoClockLocale`).
    @MainActor private static func followsTheClock(_ check: (Bool, String) -> Void) {
        let lang = TomoLanguages.shared
        let wall = Calendar.current.date(bySettingHour: 15, minute: 7, second: 30, of: Date()) ?? Date()
        func time(_ language: String, _ hourCycle: Locale.HourCycle) -> String {
            let f = DateFormatter()
            f.locale = tomoClockLocale(language, hourCycle: hourCycle)
            f.timeStyle = .short
            return f.string(from: wall)
        }
        let en12 = time("en", .oneToTwelve), en24 = time("en", .zeroToTwentyThree)
        let ja12 = time("ja", .oneToTwelve), ja24 = time("ja", .zeroToTwentyThree)
        check(en24.contains("15:07") && ja24.contains("15:07") && en12.contains("3:07") && !en12.contains("15")
              && ja12.contains("3:07") && !ja12.contains("15"),
              "a time follows the person's 12- or 24-hour clock in either language: \(en12), \(en24), \(ja12), \(ja24)")
        let mine = time(lang.learner.id, Locale.current.hourCycle)
        let onTomosClock = wall.addingTimeInterval(TomoClock.now.timeIntervalSince(Date()))
        check(tomoTime(onTomosClock, lang) == mine && TomoReminders.clock(15 * 60 + 7) == mine,
              "the card's times and the reminders' are on this device's clock: \(mine)")
    }
}

extension TomoGame {
    /// Tomo right now, for a widget: what the app says (`TomoGlance.follow`).
    public var glance: TomoGlance {
        let lang = TomoLanguages.shared
        var g = TomoGlance.made(growth: Double(min(max(stage - 1, 0), TomoLook.ages - 1)), age: age, level: level,
                                progress: levelProgress, lang.learner, invite: lang.target.lines.glanceInvite)
        g.follow(progress, lang)
        return g
    }
}
