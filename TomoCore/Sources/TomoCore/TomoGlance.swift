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
    /// When Tomo's back, in the app's own words and on the person's clock, and never "tomorrow" (`backLine`, #320):
    /// "Back at 04:58" within a day of when the app wrote it, else the weekday with the time, or the date. The reader
    /// shows it as it is and never formats `nextDue` itself, so it can't say another time (#192). Nil while Tomo wants
    /// to play, or with no time known (then `status`, "Tomo is resting").
    public var back: String?
    /// When Tomo's back, short enough for the Lock Screen's inline widget beside the date (#301), by the same rule as
    /// `back` (`inlineBack`): "Back 04:58", "Back Wed". Nil while Tomo wants to play, with no time known, or in a
    /// glance saved before it: then the inline widget says `status`, "Tomo is resting".
    public var backInline: String?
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
    /// known), saying when in the app's own words, and in a short line beside the date, never "tomorrow" (`backLine`).
    @MainActor public mutating func set(counts: Bool, until: Date?, _ lang: TomoLanguages) {
        set(counts: counts, until: until, lang.learner)
    }

    /// `set` in `ui`'s words, on a 12- or 24-hour clock (the device's unless a check or render picks one), as written
    /// at `written` (on Tomo's clock: now, unless a check or render sets the moment).
    @MainActor public mutating func set(counts: Bool, until: Date?, _ ui: LearnerPack,
                                        hourCycle: Locale.HourCycle = Locale.current.hourCycle,
                                        written: Date = TomoClock.now) {
        let state = Self.state(somethingCounts: counts)
        waiting = counts
        status = ui(state.status)
        moment = state.moment?.rawValue
        nextDue = counts ? nil : until.map(wallClock)
        back = counts ? nil : until.map { Self.backLine("rest.back", until: $0, written: written, ui, hourCycle: hourCycle) }
        backInline = counts ? nil : until.map { Self.inlineBack(until: $0, written: written, ui, hourCycle: hourCycle) }
    }

    /// When Tomo's back, as every widget, the Lock Screen card and the Dynamic Island say it (#320): never "tomorrow",
    /// so no line is wrong after midnight and nothing has to write it again then (iOS draws the card only when the app
    /// updates it, or at its stale date). Before the same time the next day as `written` (when the app writes the
    /// glance, on Tomo's clock), by the wall clock, so a clock change can't move it, the time alone, since it can only
    /// be the next one: "Back at 04:58" / "4:58にもどってきます". Further off,
    /// the short weekday with the time ("Back Wed 04:58"; the long one was cut on an SE's small widget). Once it's
    /// more than six days away, when a weekday would name this week's, the date alone, everywhere ("Back 12/24" /
    /// 「12/24にもどってきます」): with the time it was cut on an SE's small widget, and a week off the time matters
    /// least. `short`, beside the date, gives the day alone there too ("Back Wed"), as #301's "Back tomorrow" did:
    /// with the time it's too wide on an SE. In `key`'s words in `ui`, its `.later` variant for a day if it has one
    /// ("Back Wed", not "Back at Wed"), on the person's clock.
    @MainActor static func backLine(_ key: String, until: Date, written: Date, _ ui: LearnerPack,
                                    hourCycle: Locale.HourCycle, short: Bool = false) -> String {
        // Both on the wall clock by one reading of it (each `wallClock` reads it anew, a hair apart).
        let cal = Calendar.current, shift = wallClock(until).timeIntervalSince(until)
        let day = until.addingTimeInterval(shift), from = written.addingTimeInterval(shift)
        // Before the same time tomorrow on the wall clock, not 86,400 s on: into summer time, 23 h 30 min can reach
        // past it, and a time alone would read as tonight's.
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: from), day >= tomorrow else {
            return line(key, time: tomoTime(until, ui, hourCycle: hourCycle, withDay: false), ui)
        }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: from), to: cal.startOfDay(for: day))
        let f = DateFormatter()
        f.locale = tomoClockLocale(ui.id, hourCycle: hourCycle)
        f.formattingContext = .middleOfSentence
        let onADate = (days.day ?? 7) > 6
        f.setLocalizedDateFormatFromTemplate(onADate ? "Md" : "EEE" + (short ? "" : "jmm"))
        let later = "\(key).later"
        return Self.line(ui.strings[later] == nil ? key : later, time: f.string(from: day), ui)
    }

    /// `key`'s line in `ui` with `time` in it, without the pack's phrase marks; the time as the formatter wrote it, so
    /// 「水 午前4:58」 keeps its space. Where Japanese follows the time, the medium widget, which wraps the line, may
    /// break it only before the verb, never inside it (「もどってき / ます」 was, #320's fix check): the time's first
    /// phrase stays with it (「4:58に」) and the rest is one piece (「もどってきます」), through word joiners, as #326
    /// keeps an age whole. They're never drawn or read out. Spaced text (English) wraps at its spaces, as before.
    @MainActor private static func line(_ key: String, time: String, _ ui: LearnerPack) -> String {
        let words = ui(key)
        guard let at = words.range(of: "{time}"), words[at.upperBound...].contains(where: TomoLineBreaks.isWide) else {
            return TomoLineBreaks.spoken(words).replacingOccurrences(of: "{time}", with: time)
        }
        let after = TomoLineBreaks.phrases(String(words[at.upperBound...])), join = String(TomoLineBreaks.join)
        func whole(_ s: String) -> String { s.map(String.init).joined(separator: join) }
        return TomoLineBreaks.spoken(String(words[..<at.lowerBound])) + time + join + whole(after.first ?? "")
            + whole(after.dropFirst().joined())
    }

    /// When Tomo's back, for the inline widget beside the date (#301): `backLine` in its own short words, so it fits
    /// there on an SE: "Back 22:58" / "22:58にもどる" within a day, "Back Wed" / "水にもどる" further off.
    @MainActor public static func inlineBack(until: Date, written: Date = TomoClock.now, _ ui: LearnerPack,
                                             hourCycle: Locale.HourCycle = Locale.current.hourCycle) -> String {
        backLine("glance.inline.back", until: until, written: written, ui, hourCycle: hourCycle, short: true)
    }

    /// Now that its next words have come due (a widget's later timeline entry): Tomo wants to play.
    public var cameDue: TomoGlance {
        var g = self
        g.waiting = true
        g.status = statusLater
        g.back = nil
        g.backInline = nil
        g.moment = TomoMoment.waiting.rawValue
        return g
    }

    /// A widget's timeline from `now`, as WidgetKit's entries: the glance as it stands at `now`, then `cameDue` at
    /// `nextDue` (on the device's clock), if that's still to come. Nothing changes at midnight: no line says
    /// "tomorrow" (`backLine`). A timeline asked for after `nextDue` starts with `cameDue`, so a widget reloaded then
    /// never says Tomo's still resting.
    public func timeline(from now: Date) -> [(date: Date, glance: TomoGlance)] {
        guard let next = nextDue, cameDue != self else { return [(now, self)] }
        return next <= now ? [(now, cameDue)] : [(now, self), (next, cameDue)]
    }

    /// The glance as it stands at `date` (`timeline(from:)`'s first entry): what the app wrote, or `cameDue` from
    /// `nextDue` on. What a widget's placeholder and snapshot show (`forWidgets`) and the Lock Screen card draws
    /// (`onTheCard`).
    public func at(_ date: Date) -> TomoGlance { timeline(from: date)[0].glance }

    /// What the Lock Screen card and the Dynamic Island draw when iOS draws them at `now` (TomoVisitLiveActivity): the
    /// app's glance as it stands then (`at`), and whether the card is ready to play: Tomo wants to, or the card has
    /// gone stale with no round on it (its stale date is `nextDue`, TomoLiveVisit). Its line is the glance's `line`, as
    /// the app wrote it, so the card needs no redraw at midnight (#320). `check-swift-text.mjs` holds the card to it.
    public func onTheCard(at now: Date, stale: Bool, round: Bool) -> (glance: TomoGlance, ready: Bool) {
        let g = at(now)
        return (g, g.waiting || (stale && !round))
    }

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

    /// What a widget shows now: `forWidgets(saved:at:)` on what's saved in the App Group.
    public static var forWidgets: TomoGlance { forWidgets(saved: savedData, at: Date()) }

    /// What a widget shows at `now` from what's saved (`saved`, as stored): `shown`, as it stands then (`at`), so a
    /// placeholder or snapshot after `nextDue` has Tomo want to play.
    static func forWidgets(saved: Data?, at now: Date) -> TomoGlance { shown(saved: saved).at(now) }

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
        resting.back = "-"; resting.backInline = "-"
        let came = resting.cameDue
        check(came.waiting && came.light == .waiting && came.status == placeholder.statusLater && came.back == nil
              && came.backInline == nil && came.inlineLine == came.status,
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
                    "glance.inline.back"]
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
            $0.light == nil && $0.back == nil && $0.backInline == nil
        } ?? false
        check(unlit, "a glance saved before the light, the app's line and the inline widget's still reads, unlit")
        beforeTheApp(check)
        followsTheApp(check)
        followsTheClock(check)
        fitsBesideTheDate(check)
        fitsTheSmallWidget(check)
        wrapsWholeOnTheMedium(check)
        turnsWhenDue(check)
        neverSaysTomorrow(check)
        TomoGame.restLinesSelfTest(check)
    }

    /// `ui` has the inline widget's short line for when Tomo's back (#301), with the time, and no "tomorrow" line
    /// (#320).
    private static func saysWhenBesideTheDate(_ ui: LearnerPack) -> Bool {
        ui.strings["glance.inline.back"]?.contains("{time}") == true && ui.strings["glance.inline.tomorrow"] == nil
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
    /// the packs, so changing a pack's words fails the checks. When Tomo's back, the time (its day further off, #320)
    /// between `before` and `after`; with no time known, `resting`.
    private static let decidedBeside: [String: (before: String, after: String, resting: String)] = [
        "en": ("Back ", "", "Tomo is resting"),
        "ja": ("", "にもどる", "Tomoはひとやすみ中"),   // text-ok: the decided lines, the checks' expectation
    ]

    /// The time an inline line gives, as `decidedBeside` puts it in `ui`'s words ("Back 10:58 PM" → "10:58 PM"), with
    /// ICU's narrow no-break space before AM or PM as a plain one. Nil if the line isn't one that gives a time.
    private static func timeBeside(_ line: String?, _ ui: String) -> String? {
        guard let line = line.map({ String($0.filter { $0 != TomoLineBreaks.join }) }), let words = decidedBeside[ui], line.hasPrefix(words.before), line.hasSuffix(words.after),
              line.count > words.before.count + words.after.count else { return nil }
        return String(line.dropFirst(words.before.count).dropLast(words.after.count))
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    /// A moment the checks and the renders write lines at, on Tomo's clock: `days` after Monday 14 December 2026, at
    /// `hour`:`minute` on the device's clock. A set week, so the weekday and the date a line gives are the same
    /// whenever it runs.
    @MainActor public static func checkMoment(days: Int = 0, hour: Int, minute: Int) -> Date {
        let wall = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 14 + days, hour: hour,
                                                              minute: minute)) ?? Date()
        return wall.addingTimeInterval(TomoClock.now.timeIntervalSince(Date()))
    }

    /// The Lock Screen's inline widget (`inline`, as the widget draws it) says Tomo's line with no call before it (#247),
    /// and every line it can say keeps to `inlineMost`, under the room beside the date on an SE, in every ui pack: Tomo
    /// wants to play, resting with no time known, and back on a 24- or 12-hour clock (night, noon and morning), within
    /// a day, on each weekday of the week ahead, and on a date further off (#301, #320). Each says when in the words
    /// written out in `decidedBeside`: within a day the time written out here, further off its day alone. Measured with SwiftUI's own text layout, on the glance `set` makes, as the app makes it, written at
    /// a set moment (`checkMoment`), so it measures the same whenever it runs.
    @MainActor private static func fitsBesideTheDate(_ check: (Bool, String) -> Void) {
        let lang = TomoLanguages.shared, room = inlineRoom, written = checkMoment(hour: 22, minute: 0)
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
            if rests.inlineLine != words.resting { wrong.append("\(ui.id) resting says \"\(rests.inlineLine)\"") }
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
                // Written Monday at 22:00: back that night or the next day (within a day), on each day of the week
                // ahead, and on a date (from the next Monday on).
                for days in 0...9 {
                    let until = checkMoment(days: days, hour: hour, minute: 58)
                    guard until > written else { continue }
                    var back = rests
                    back.set(counts: false, until: until, ui, hourCycle: hourCycle, written: written)
                    let within = until.timeIntervalSince(written) < 24 * 3600
                    let what = "\(ui.id) \(time[ui.id] ?? "?") " + (within ? "within a day" : days > 6 ? "on a date" : "day \(days)")
                    measure(what, back)
                    let given = timeBeside(back.inlineLine, ui.id), t = time[ui.id] ?? "?"
                    let says = within ? given == t : given.map { !$0.isEmpty && !$0.contains(t) } == true
                    if !says || back.back == nil { wrong.append("\(what) says \"\(back.inlineLine)\"") }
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
        // A render that gives no image measures as infinitely wide (`TomoLargeTextCheck.width`): fail, never pass.
        check(!all.isEmpty && wrong.isEmpty && room.isFinite
              && widest.map { $0.value.w.isFinite && $0.value.w > 0 } == true,
              "the Lock Screen's inline widget says Tomo's line with no call before it, back within a day with the time, "
              + "further off its day, and all \(all.count) of its lines keep to \(pt(inlineMost)), under the "
              + "\(pt(room)) beside the English date on an SE: "
              + (wrong.isEmpty ? "the widest, " + (widest.map(said) ?? "none") : wrong.joined(separator: ", ")))
    }

    /// The room the small Home Screen widget leaves its one line (`TomoGlanceLine`, 12 pt semibold rounded, one line,
    /// down to 70 %): an SE's 148 pt small widget less the system's 16 pt margins, the smallest small widget there is.
    static let smallRoom: CGFloat = 148 - 2 * 16
    static let smallSize: CGFloat = 12, smallScale: CGFloat = 0.7

    /// The small Home Screen widget never cuts Tomo's line when it says the day (#320): written Monday at 22:00 and back
    /// more than a day later, on each day of the week ahead and on a date, at a long time of day on a 24- and a 12-hour
    /// clock, in every ui pack, each line `line` fits `smallRoom` at the smallest the widget draws it. The long weekday
    /// ("水曜日 午前4:58にもどってきます") and the date with the time ("12/21 午前10:58にもどってきます") were cut there.
    /// Measured with SwiftUI's own text layout, the widget's font.
    @MainActor private static func fitsTheSmallWidget(_ check: (Bool, String) -> Void) {
        let lang = TomoLanguages.shared, written = checkMoment(hour: 22, minute: 0), most = smallRoom / smallScale
        var widest: (line: String, w: CGFloat) = ("", 0), cut: [String] = [], count = 0
        for ui in lang.learners {
            for hourCycle: Locale.HourCycle in [.zeroToTwentyThree, .oneToTwelve] {
                for days in 1...9 {
                    for hour in [4, 10, 12, 22] {
                        let until = checkMoment(days: days, hour: hour, minute: 58)
                        guard until.timeIntervalSince(written) >= 24 * 3600 else { continue }
                        var g = placeholder
                        g.set(counts: false, until: until, ui, hourCycle: hourCycle, written: written)
                        let w = TomoLargeTextCheck.width(g.line, size: smallSize, weight: .semibold, design: .rounded)
                        count += 1
                        if w > widest.w || !w.isFinite { widest = (g.line, w) }
                        if g.back == nil || !w.isFinite || w > most {
                            cut.append("\(ui.id) \"\(g.line)\" (\(String(format: "%.0f", w)) pt)")
                        }
                    }
                }
            }
        }
        check(count > 0 && cut.isEmpty && widest.w > 0,
              "the small Home Screen widget says all \(count) lines naming a day whole, within "
              + String(format: "%.0f pt (%.0f pt at 70 %%)", most, smallRoom) + ": "
              + (cut.isEmpty ? "the widest, \"\(widest.line)\" (\(String(format: "%.0f", widest.w)) pt)"
                             : "cut: " + cut.joined(separator: ", ")))
    }

    /// The medium widget's text beside Tomo: the widget less its 16 pt margins, Tomo (120 pt) and the 14 pt between,
    /// on an SE (321 pt) up to a Pro Max (364 pt).
    static let mediumRooms: ClosedRange<CGFloat> = (321 - 166)...(364 - 166)
    /// The words each ui pack's lines keep whole, written out here: the verb Tomo comes back with.
    static let keptWhole = ["ja": ["もどってきます", "もどる"]]   // text-ok: the decided verbs, the check's expectation

    /// The medium Home Screen widget, the one that wraps Tomo's line (two lines at 14 pt), never breaks a word (#320's
    /// fix check): written Monday at 22:00 and back from that evening to nine days on, on a 24- and a 12-hour clock, in
    /// every ui pack, at every width the medium widget's text has, each break falls between words, and never inside
    /// a verb in `keptWhole` (「もどってき / ます」 was broken there on a 12-hour clock). Wrapped by CoreText's line
    /// breaker, which SwiftUI's Text uses (`TomoLargeTextCheck.lines`).
    @MainActor private static func wrapsWholeOnTheMedium(_ check: (Bool, String) -> Void) {
        let written = checkMoment(hour: 22, minute: 0)
        var broken: [String] = [], count = 0, wrapped = 0
        for ui in TomoLanguages.shared.learners {
            for hourCycle: Locale.HourCycle in [.zeroToTwentyThree, .oneToTwelve] {
                for days in 0...9 {
                    for hour in [4, 10, 12, 22] where days > 0 || hour == 22 {
                        var g = placeholder
                        g.set(counts: false, until: checkMoment(days: days, hour: hour, minute: 58), ui,
                              hourCycle: hourCycle, written: written)
                        let shown = String(g.line.filter { $0 != TomoLineBreaks.join })
                        let kept = (keptWhole[ui.id] ?? []).flatMap { word in
                            shown.ranges(of: word).map { shown.distance(from: shown.startIndex, to: $0.lowerBound)
                                ..< shown.distance(from: shown.startIndex, to: $0.upperBound) }
                        }
                        count += 1
                        for width in stride(from: mediumRooms.lowerBound, through: mediumRooms.upperBound, by: 1) {
                            let lines = TomoLargeTextCheck.lines(g.line, size: 14, weight: 0.3, width: width)
                                .map { String($0.filter { $0 != TomoLineBreaks.join }) }
                            guard lines.count > 1 else { continue }
                            wrapped += 1
                            var at = 0
                            for (line, next) in zip(lines, lines.dropFirst()) {
                                at += line.count
                                let mid = kept.contains { $0.lowerBound < at && at < $0.upperBound }
                                    || (line.last.map { !$0.isWhitespace && !TomoLineBreaks.isWide($0) } ?? false
                                        && next.first.map { !$0.isWhitespace && !TomoLineBreaks.isWide($0) } ?? false)
                                if mid {
                                    broken.append("\(ui.id) at \(Int(width)) pt: " + lines.map { "\"\($0)\"" }.joined(separator: " / "))
                                }
                            }
                        }
                    }
                }
            }
        }
        check(count > 0 && wrapped > 0 && broken.isEmpty,
              "the medium Home Screen widget wraps Tomo's \(count) lines only between words, at every width from an SE "
              + "to a Pro Max (\(wrapped) wrapped), never inside 「もどってきます」 or 「もどる」: "   // text-ok: names the kept verbs
              + (broken.isEmpty ? "none broken" : "broken: " + Array(Set(broken)).sorted().prefix(8).joined(separator: ", ")))
    }

    /// A widget's timeline (`timeline(from:)`) has Tomo want to play when its words come due, and changes nothing
    /// before then: no entry at midnight, since no line says "tomorrow" (#320). One asked for later starts with the
    /// glance as it stands then, which is what `at` gives; a glance with no time has one entry. At set moments, so
    /// whenever the check runs, it's the same.
    @MainActor private static func turnsWhenDue(_ check: (Bool, String) -> Void) {
        var g = placeholder
        g.set(counts: false, until: checkMoment(days: 1, hour: 4, minute: 58), TomoLanguages.shared.learner,
              written: checkMoment(hour: 22, minute: 0))
        guard let next = g.nextDue else { check(false, "resting until a time, a glance has it"); return }
        func gives(_ g: TomoGlance, from now: Date, _ expected: [(Date, TomoGlance)]) -> Bool {
            let t = g.timeline(from: now)
            return t.map(\.date) == expected.map(\.0) && t.map(\.glance) == expected.map(\.1) && g.at(now) == t[0].glance
        }
        let midnight = Calendar.current.startOfDay(for: next), came = g.cameDue
        let evening = midnight.addingTimeInterval(-3600), early = midnight.addingTimeInterval(60)
        check(gives(g, from: evening, [(evening, g), (next, came)]) && gives(g, from: early, [(early, g), (next, came)])
              && gives(g, from: next + 60, [(next + 60, came)]) && gives(placeholder, from: evening, [(evening, placeholder)])
              && came.waiting && !g.waiting,
              "resting, a widget's timeline says \"\(g.line)\" (inline \"\(g.inlineLine)\") with no change at midnight, "
              + "then Tomo wants to play when its words come due; one asked for later starts where it stands then, as `at` does")
    }

    /// No widget, the Lock Screen card or the Dynamic Island ever says "tomorrow" (#320). A glance the app writes on
    /// Monday at 22:00 says the time alone for a time within 24 hours, the weekday with it from exactly 24 hours on,
    /// and the date alone from the seventh calendar day (Sunday at 23:59 is still "Sun", Monday at 00:01 is "12/21"),
    /// and across New York's clock change by the hours that pass, in each ui pack's words and on each clock, written
    /// out here. Each line is read as each reader reads it: a widget's timeline, `at`, `forWidgets` from the glance as
    /// saved (a widget's placeholder and snapshot), and `onTheCard` (the card and the Dynamic Island), at 23:00 that
    /// evening, at 00:01 (when "tomorrow" would turn wrong), and at 00:01 on the day itself. Once Tomo's back, each reader has it want to play, and the
    /// card, gone stale, is ready.
    @MainActor private static func neverSaysTomorrow(_ check: (Bool, String) -> Void) {
        // Each case: when Tomo's back (days after Monday, hour, minute), then for each ui pack and clock the app's line
        // (the rectangular, small and medium widgets, the card) and the inline widget's.
        typealias Lines = [String: [Locale.HourCycle: (line: String, inline: String)]]
        let cases: [(what: String, days: Int, hour: Int, minute: Int, lines: Lines)] = [
            ("in 7 hours", 1, 4, 58, [
                "en": [.zeroToTwentyThree: ("Back at 04:58", "Back 04:58"), .oneToTwelve: ("Back at 4:58 AM", "Back 4:58 AM")],
                "ja": [.zeroToTwentyThree: ("4:58にもどってきます", "4:58にもどる"),   // text-ok: the decided lines
                       .oneToTwelve: ("午前4:58にもどってきます", "午前4:58にもどる")]]),   // text-ok: the decided lines
            ("in 23 hours 59 minutes", 1, 21, 59, [
                "en": [.zeroToTwentyThree: ("Back at 21:59", "Back 21:59"), .oneToTwelve: ("Back at 9:59 PM", "Back 9:59 PM")],
                "ja": [.zeroToTwentyThree: ("21:59にもどってきます", "21:59にもどる"),   // text-ok: the decided lines
                       .oneToTwelve: ("午後9:59にもどってきます", "午後9:59にもどる")]]),   // text-ok: the decided lines
            // The 24-hour line: exactly 24 hours off is a day off.
            ("in exactly 24 hours", 1, 22, 0, [
                "en": [.zeroToTwentyThree: ("Back Tue 22:00", "Back Tue"),
                       .oneToTwelve: ("Back Tue 10:00 PM", "Back Tue")],
                "ja": [.zeroToTwentyThree: ("火 22:00にもどってきます", "火にもどる"),   // text-ok: the decided lines
                       .oneToTwelve: ("火 午後10:00にもどってきます", "火にもどる")]]),   // text-ok: the decided lines
            ("in 24 hours 1 minute", 1, 22, 1, [
                "en": [.zeroToTwentyThree: ("Back Tue 22:01", "Back Tue"),
                       .oneToTwelve: ("Back Tue 10:01 PM", "Back Tue")],
                "ja": [.zeroToTwentyThree: ("火 22:01にもどってきます", "火にもどる"),   // text-ok: the decided lines
                       .oneToTwelve: ("火 午後10:01にもどってきます", "火にもどる")]]),   // text-ok: the decided lines
            ("in 31 hours", 2, 4, 58, [
                "en": [.zeroToTwentyThree: ("Back Wed 04:58", "Back Wed"),
                       .oneToTwelve: ("Back Wed 4:58 AM", "Back Wed")],
                "ja": [.zeroToTwentyThree: ("水 4:58にもどってきます", "水にもどる"),   // text-ok: the decided lines
                       .oneToTwelve: ("水 午前4:58にもどってきます", "水にもどる")]]),   // text-ok: the decided lines
            // The seven-day line, in calendar days from Monday: Sunday the 20th, even at its last minute, is the
            // weekday; Monday the 21st, even at its first, is the date.
            ("on day 6", 6, 4, 58, [
                "en": [.zeroToTwentyThree: ("Back Sun 04:58", "Back Sun"),
                       .oneToTwelve: ("Back Sun 4:58 AM", "Back Sun")],
                "ja": [.zeroToTwentyThree: ("日 4:58にもどってきます", "日にもどる"),   // text-ok: the decided lines
                       .oneToTwelve: ("日 午前4:58にもどってきます", "日にもどる")]]),   // text-ok: the decided lines
            ("on day 6 at 23:59", 6, 23, 59, [
                "en": [.zeroToTwentyThree: ("Back Sun 23:59", "Back Sun"),
                       .oneToTwelve: ("Back Sun 11:59 PM", "Back Sun")],
                "ja": [.zeroToTwentyThree: ("日 23:59にもどってきます", "日にもどる"),   // text-ok: the decided lines
                       .oneToTwelve: ("日 午後11:59にもどってきます", "日にもどる")]]),   // text-ok: the decided lines
            ("on day 7 at 00:01", 7, 0, 1, [
                "en": [.zeroToTwentyThree: ("Back 12/21", "Back 12/21"),
                       .oneToTwelve: ("Back 12/21", "Back 12/21")],
                "ja": [.zeroToTwentyThree: ("12/21にもどってきます", "12/21にもどる"),   // text-ok: the decided lines
                       .oneToTwelve: ("12/21にもどってきます", "12/21にもどる")]]),   // text-ok: the decided lines
            ("in 7 days", 7, 4, 58, [
                "en": [.zeroToTwentyThree: ("Back 12/21", "Back 12/21"),
                       .oneToTwelve: ("Back 12/21", "Back 12/21")],
                "ja": [.zeroToTwentyThree: ("12/21にもどってきます", "12/21にもどる"),   // text-ok: the decided lines
                       .oneToTwelve: ("12/21にもどってきます", "12/21にもどる")]]),   // text-ok: the decided lines
        ]
        func plain(_ line: String) -> String {
            String(line.filter { $0 != TomoLineBreaks.join }).replacingOccurrences(of: "\u{202F}", with: " ")
        }
        let written = checkMoment(hour: 22, minute: 0)
        // The reads, on the device's clock: 23:00 that evening, 00:01 the next day, 00:01 the day after.
        let reads = [("23:00", checkMoment(hour: 23, minute: 0)), ("00:01", checkMoment(days: 1, hour: 0, minute: 1)),
                     ("00:01 a day on", checkMoment(days: 2, hour: 0, minute: 1))].map { ($0.0, wallClock($0.1)) }
        var said: [String] = [], wrong: [String] = []
        for ui in TomoLanguages.shared.learners {
            for (what, days, hour, minute, lines) in cases {
                for hourCycle in [Locale.HourCycle.zeroToTwentyThree, .oneToTwelve] {
                    let name = "\(ui.id) \(hourCycle == .oneToTwelve ? "12" : "24") h, back \(what)"
                    guard let w = lines[ui.id]?[hourCycle] else {
                        wrong.append("\(name): what it says isn't written out here")
                        continue
                    }
                    // Whole minutes from `written`: each `checkMoment` reads the clock anew, so two of them can sit a
                    // hair off whole minutes apart, and "exactly 24 hours" must be exactly that.
                    let apart = checkMoment(days: days, hour: hour, minute: minute).timeIntervalSince(written)
                    var g = placeholder
                    g.statusLater = ui("glance.wants")
                    g.set(counts: false, until: written.addingTimeInterval((apart / 60).rounded() * 60), ui,
                          hourCycle: hourCycle, written: written)
                    guard let next = g.nextDue, let saved = try? JSONEncoder().encode(g) else {
                        wrong.append("\(name): resting, no time"); continue
                    }
                    let timeline = g.timeline(from: reads[0].1)
                    // What each reader shows at `t`: a widget's timeline (its last entry by then), `at`, a widget's
                    // placeholder and snapshot from the saved glance, and the card (not stale before `nextDue`).
                    func shown(_ t: Date, stale: Bool = false) -> [(String, TomoGlance)] {
                        [("timeline", timeline.last { $0.date <= t }?.glance ?? g), ("at", g.at(t)),
                         ("forWidgets", forWidgets(saved: saved, at: t)),
                         ("card", g.onTheCard(at: t, stale: stale, round: false).glance)]
                    }
                    for (when, t) in reads where t < next {
                        let seen = shown(t)
                        let off = seen.filter { plain($0.1.line) != w.line || plain($0.1.inlineLine) != w.inline || $0.1.waiting }
                        if !off.isEmpty || g.onTheCard(at: t, stale: false, round: false).ready {
                            wrong.append("\(name) at \(when): " + off.map { "\($0.0) \"\($0.1.line)\" / \"\($0.1.inlineLine)\"" }
                                .joined(separator: ", ") + ", not \"\(w.line)\" / \"\(w.inline)\"")
                        }
                    }
                    let back = shown(next + 60, stale: true)
                    if !back.allSatisfy({ $0.1.waiting && $0.1.line == ui("glance.wants") && $0.1.inlineLine == $0.1.line })
                        || !g.onTheCard(at: next + 60, stale: true, round: false).ready {
                        wrong.append("\(name), once Tomo's back: " + back.map { "\($0.0) \"\($0.1.line)\"" }.joined(separator: ", "))
                    }
                    if hourCycle == .zeroToTwentyThree { said.append("\(ui.id) \"\(g.line)\"") }
                }
            }
        }
        // Across New York's clock changes, written Saturday at 22:00: the time alone before 22:00 on Sunday, the weekday
        // from then, by the wall clock, however many hours pass. Back from summer time at 02:00 on 1 November 2026
        // (Sunday 20:30 is 23 h 30 min on, 22:30 is 25 h 30 min), and into it at 02:00 on 14 March 2027 (Sunday 21:30
        // is 22 h 30 min on, and 22:30 is 23 h 30 min: a time alone written then would read as that Saturday night).
        let zone = NSTimeZone.default
        if let york = TimeZone(identifier: "America/New_York") {
            NSTimeZone.default = york
            defer { NSTimeZone.default = zone }
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = york
            func moment(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
                (cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date())
                    .addingTimeInterval(TomoClock.now.timeIntervalSince(Date()))
            }
            let across: [(what: String, written: Date, until: Date, lines: Lines)] = [
                ("out of summer time, in 23 hours 30 minutes", moment(2026, 10, 31, 22, 0), moment(2026, 11, 1, 20, 30), [
                    "en": [.zeroToTwentyThree: ("Back at 20:30", "Back 20:30"), .oneToTwelve: ("Back at 8:30 PM", "Back 8:30 PM")],
                    "ja": [.zeroToTwentyThree: ("20:30にもどってきます", "20:30にもどる"),   // text-ok: the decided lines
                           .oneToTwelve: ("午後8:30にもどってきます", "午後8:30にもどる")]]),   // text-ok: the decided lines
                ("out of summer time, in 25 hours 30 minutes", moment(2026, 10, 31, 22, 0), moment(2026, 11, 1, 22, 30), [
                    "en": [.zeroToTwentyThree: ("Back Sun 22:30", "Back Sun"), .oneToTwelve: ("Back Sun 10:30 PM", "Back Sun")],
                    "ja": [.zeroToTwentyThree: ("日 22:30にもどってきます", "日にもどる"),   // text-ok: the decided lines
                           .oneToTwelve: ("日 午後10:30にもどってきます", "日にもどる")]]),   // text-ok: the decided lines
                ("into summer time, in 22 hours 30 minutes", moment(2027, 3, 13, 22, 0), moment(2027, 3, 14, 21, 30), [
                    "en": [.zeroToTwentyThree: ("Back at 21:30", "Back 21:30"), .oneToTwelve: ("Back at 9:30 PM", "Back 9:30 PM")],
                    "ja": [.zeroToTwentyThree: ("21:30にもどってきます", "21:30にもどる"),   // text-ok: the decided lines
                           .oneToTwelve: ("午後9:30にもどってきます", "午後9:30にもどる")]]),   // text-ok: the decided lines
                ("into summer time, in 23 hours 30 minutes", moment(2027, 3, 13, 22, 0), moment(2027, 3, 14, 22, 30), [
                    "en": [.zeroToTwentyThree: ("Back Sun 22:30", "Back Sun"), .oneToTwelve: ("Back Sun 10:30 PM", "Back Sun")],
                    "ja": [.zeroToTwentyThree: ("日 22:30にもどってきます", "日にもどる"),   // text-ok: the decided lines
                           .oneToTwelve: ("日 午後10:30にもどってきます", "日にもどる")]]),   // text-ok: the decided lines
            ]
            for ui in TomoLanguages.shared.learners {
                for (what, written, until, lines) in across {
                    for hourCycle in [Locale.HourCycle.zeroToTwentyThree, .oneToTwelve] {
                        let name = "\(ui.id) \(hourCycle == .oneToTwelve ? "12" : "24") h, back \(what)"
                        var g = placeholder
                        let until = written.addingTimeInterval((until.timeIntervalSince(written) / 60).rounded() * 60)
                        g.set(counts: false, until: until, ui, hourCycle: hourCycle, written: written)
                        guard let w = lines[ui.id]?[hourCycle] else { wrong.append("\(name): not written out here"); continue }
                        if plain(g.line) != w.line || plain(g.inlineLine) != w.inline {
                            wrong.append("\(name): \"\(g.line)\" / \"\(g.inlineLine)\", not \"\(w.line)\" / \"\(w.inline)\"")
                        }
                    }
                }
            }
        }
        check(!said.isEmpty && wrong.isEmpty,
              "no widget or the Lock Screen card says tomorrow: within a day the time alone, then the weekday, then the "
              + "date, the same before and after midnight in each language, on each clock and as each reader reads it: "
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

    /// The Lock Screen card, the Dynamic Island and the widgets give the app's own time (#192), by their rule for the day
    /// (`backLine`, #320), on a testing Tomo in a temporary folder that learned a whole level in one sitting: nothing
    /// counts until its words are halfway to due.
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
        // The app's time by the widgets' rule (`backLine`), beside the date too: written now, within a day the time
        // alone, else with its day (#320).
        let now = TomoClock.now, plainBack = (g.back ?? "").replacingOccurrences(of: "\u{202F}", with: " ")
        let rule = back.map { b in
            g.back == backLine("rest.back", until: b, written: now, lang.learner, hourCycle: Locale.current.hourCycle)
                && g.backInline == inlineBack(until: b, written: now, lang.learner)
                && plainBack.contains(tomoTime(b, lang.learner, withDay: false).replacingOccurrences(of: "\u{202F}", with: " "))
        } ?? false
        check(!p.somethingCounts && !g.waiting && g.light == nil && sameTime && rule
              && (firstDue ?? .distantPast) > (back ?? .distantFuture),
              "resting, the card gives the app's own time, by the widgets' rule (\(g.back ?? "none"); beside the date, "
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
