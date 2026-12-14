import AVFoundation
import SwiftUI

// MARK: - Tomo: a small child who lives in the notch and speaks the language you're learning
//
// Age 1 speaks single baby words; age 2 speaks two-word phrases. Each round Tomo says something;
// the learner shows they understood by picking the right picture or doing what Tomo asks (feed / bed / hug).
// Age 3 talks: Tomo asks a question and you answer in your own words (TomoChat.swift).
// What Tomo asks, and how it grows (word stages, levels, ages), comes from TomoProgress.swift: a visit
// brings the items that are due, then at most one new one. All words and lines come from the language pack.

/// One answer to pick: a picture (emoji), an action (emoji + label), or a meaning (label only).
public struct TomoChoice: Identifiable, Hashable, Sendable {
    public let id: String
    public let emoji: String?
    public let label: String?
}

/// How a round is asked (issue #14): pick the picture, do what Tomo says, or pick the meaning.
/// A word without a picture or an action is asked by its meaning, so every word can be asked.
/// Talking questions (3さい) are asked by meaning or by `reply`: pick an answer that fits.
public enum TomoRoundKind: Sendable { case picture, need, meaning, reply }

public enum TomoNeed: String, CaseIterable, Sendable {
    case eat, sleep, hug
    public var emoji: String {
        switch self {
        case .eat:   "🍙"
        case .sleep: "😴"
        case .hug:   "🤗"
        }
    }
}

public struct TomoRound: Sendable {
    public let say: String          // what Tomo says (target language)
    public let romanization: String?
    public let meaning: String      // in the learner's language
    public let adult: String?       // what grown-ups say instead (target language)
    public let word: String         // item id counted toward growth ("ja:wanwan")
    public let answer: String       // id of the right choice
    public let choices: [TomoChoice]
    public let kind: TomoRoundKind
    public let need: TomoNeed?      // non-nil when the round is a need (feed / sleep / hug)
    public let praise: String       // what Tomo says when you get it

    public static let empty = TomoRound(say: "", romanization: nil, meaning: "", adult: nil, word: "",
                                 answer: "", choices: [], kind: .picture, need: nil, praise: "")
}

extension TomoRound {
    /// `otherMeanings`: two wrong meanings, for a round asked by meaning (TomoProgress.otherMeanings).
    public init(_ r: TargetPack.Round, learner: LearnerPack, otherMeanings: [String] = []) {
        let need = r.need.flatMap(TomoNeed.init(rawValue:))
        let meaning = r.meaning(learner.id)
        let kind: TomoRoundKind, answer: String, choices: [TomoChoice]
        if let need {
            kind = .need
            answer = need.emoji
            choices = TomoNeed.allCases.map { TomoChoice(id: $0.emoji, emoji: $0.emoji, label: learner("need.\($0.rawValue)")) }
        } else if let pic = r.answer, let pics = r.choices {
            kind = .picture
            answer = pic
            choices = pics.map { TomoChoice(id: $0, emoji: $0, label: nil) }
        } else {
            kind = .meaning
            answer = meaning
            choices = ([meaning] + otherMeanings.prefix(2)).shuffled().map { TomoChoice(id: $0, emoji: nil, label: $0) }
        }
        self.init(say: r.say, romanization: r.romanization, meaning: meaning, adult: r.grownUp, word: r.id,
                  answer: answer, choices: choices, kind: kind, need: need, praise: r.praise)
    }
}

extension TomoRound {
    /// A talking question asked with choices: what Tomo's line means (`.meaning`), or a reply that fits
    /// (`.reply`). The wrong choices come from the pack's other questions, never one of this question's own
    /// replies. Falls back to the meaning when there aren't enough replies to choose from.
    public init(_ s: TargetPack.Starter, kind: TomoRoundKind, others: [TargetPack.Starter], learner: LearnerPack,
                praise: String) {
        let meaning = s.translation(learner.id)
        let pool = others.filter { $0.say != s.say }
        let own = Set(s.examples.map(\.say))
        let replies = Array(Set(pool.flatMap { $0.examples.map(\.say) }).subtracting(own)).shuffled()
        let asReply = kind == .reply && !s.examples.isEmpty && replies.count >= 2
        let answer = asReply ? s.examples.randomElement()!.say : meaning
        let wrong = asReply ? Array(replies.prefix(2))
            : Array(Set(pool.map { $0.translation(learner.id) }).subtracting([meaning]).shuffled().prefix(2))
        self.init(say: s.say, romanization: s.romanization, meaning: meaning, adult: nil, word: s.id ?? "",
                  answer: answer, choices: ([answer] + wrong).shuffled().map { TomoChoice(id: $0, emoji: nil, label: $0) },
                  kind: asReply ? .reply : .meaning, need: nil, praise: praise)
    }
}

/// What an answer earned. Shown as a badge so it's always obvious (docs/concepts.md).
public enum TomoOutcome: Equatable, Sendable {
    case win(counted: Bool)     // understood / right picture. Not counted = practice (the item wasn't due)
    case loss                   // tried, Tomo didn't get it / wrong picture: no credit
    case neutral(String)        // "language" (not in the target language) or "help": no credit, no penalty
}

extension TomoOutcome {
    /// Why an answer got this result, in the learner's language ("Not in Japanese: no score, no penalty").
    @MainActor public func why(_ lang: TomoLanguages) -> String {
        switch self {
        case .win(let counted): lang.learner(counted ? "outcome.why.win" : "outcome.why.practice")
        case .loss:            lang.learner("outcome.why.loss")
        case .neutral(let r):  lang.learner("outcome.why.\(r)", ["language": lang.targetName])
        }
    }
}

/// What the help panel below Tomo's card shows (the island grows to fit it).
public enum TomoHelp: Equatable, Sendable {
    case hint                // reading, meaning, example answers
    case explain             // meaning, key parts, tip, ask about a part, say it simpler
    case word(String)        // word card for a clicked word
}

public enum TomoPhase: Equatable, Sendable {
    case asking
    case thinking            // talking stage: waiting for Tomo's reply
    case right
    case wrong(String)       // id of the choice picked
    case leveledUp
    case grew                // a new level that's also a birthday
    /// Nothing counts right now: Tomo rests, and the card says when it's back and what's left to grow, with Practice
    /// as a button. It holds until something counts or the learner picks Practice (TomoGame.rest).
    case resting
}

// MARK: - Drop-ins: Tomo visits now and then instead of asking for study sessions

public enum DropIn {
    /// Time between visits (Settings → General). 0 = only when you click Tomo.
    /// TOMO_DROPIN_EVERY (seconds) overrides it for testing.
    public static var every: TimeInterval {
        if let e = ProcessInfo.processInfo.environment["TOMO_DROPIN_EVERY"].flatMap(TimeInterval.init) { return e }
        return UserDefaults.standard.object(forKey: "tomoVisitEvery") as? Double ?? 20 * 60
    }
    public static func setEvery(_ seconds: TimeInterval) { UserDefaults.standard.set(seconds, forKey: "tomoVisitEvery") }
    /// How a visit starts on the Mac (Settings): a peek first, a bar by the notch that opens into the card when you
    /// point at it or click it, or the card itself (false, the default, so the owner can try both; #19). The shell
    /// asks through `TomoGame.peeksFirst`. TOMO_PEEK=1 (or 0) overrides it for testing.
    public static var peekFirst: Bool {
        if let e = ProcessInfo.processInfo.environment["TOMO_PEEK"] { return e == "1" }
        return UserDefaults.standard.bool(forKey: "tomoVisitPeeks")
    }
    public static func setPeekFirst(_ on: Bool) { UserDefaults.standard.set(on, forKey: "tomoVisitPeeks") }
    public static let choices: [(seconds: TimeInterval, key: String)] = [
        (10 * 60, "settings.visits.10m"), (20 * 60, "settings.visits.20m"), (45 * 60, "settings.visits.45m"),
        (2 * 3600, "settings.visits.2h"), (0, "settings.visits.off"),
    ]
    /// When the next visit is due, counting from now.
    public static func nextVisit() -> Date { every > 0 ? Date().addingTimeInterval(every) : .distantFuture }
    /// Quiet hours (the same setting as the iPhone's reminders): when they end, if it's quiet now. Tomo doesn't drop
    /// in or bounce then; clicking Tomo still plays.
    @MainActor public static func quietEnds(at now: Date = Date()) -> Date? {
        TomoReminders.quietEnds(after: now, TomoReminderCenter.shared.settings)
    }
    /// Tomo leaves when you haven't touched or hovered the island for this long.
    public static let ignoreAfter: TimeInterval = 10
    /// Answering in your own words takes longer than tapping a picture.
    public static let ignoreAfterChat: TimeInterval = 20
    /// Answers per visit before Tomo says bye.
    public static let roundsPerVisit = 3
    /// A scheduled visit with nothing due or new is skipped; Tomo checks again this often.
    public static let recheck: TimeInterval = 5 * 60
    /// After an unfinished visit (closed or ignored), small Tomo bounces this often until you check in.
    /// TOMO_NUDGE_EVERY (seconds) overrides it for testing.
    public static let nudgeEvery: TimeInterval = ProcessInfo.processInfo.environment["TOMO_NUDGE_EVERY"]
        .flatMap(TimeInterval.init) ?? 60
}

/// How long a visit has before it tucks Tomo back in, from when its deadline was last set (`from`) to the deadline
/// (`until`), for the countdown line on the Mac's island. `refillFrom` is how much of the line was left when the
/// deadline was set again, so a reset grows the line back over `refill` seconds instead of jumping.
public struct TomoCountdown: Equatable, Sendable {
    public let from: Date
    public let until: Date
    public let refillFrom: Double
    public static let refill: TimeInterval = 0.35

    /// `refillFrom` 1: a countdown that starts full (it appears; it doesn't grow).
    public init(from: Date, until: Date, refillFrom: Double = 1) {
        self.from = from; self.until = until; self.refillFrom = min(max(refillFrom, 0), 1)
    }

    /// How much of the line is left at `t`, 0…1: 1 at `from`, 0 at `until`, shrinking steadily in between, except
    /// in the first `refill` seconds after a reset, when it grows back (eased) from `refillFrom` to meet that.
    public func fraction(at t: Date) -> Double {
        let total = until.timeIntervalSince(from)
        guard total > 0 else { return 0 }
        let left = min(max(until.timeIntervalSince(t) / total, 0), 1)
        let k = min(max(t.timeIntervalSince(from) / Self.refill, 0), 1)
        guard k < 1, refillFrom < left else { return left }
        return refillFrom + (left - refillFrom) * k * k * (3 - 2 * k)
    }

    /// The deadline set again at `t` (an answer, the next round), to `until`: the line grows back from where it is.
    public func reset(at t: Date, until: Date) -> TomoCountdown {
        TomoCountdown(from: t, until: until, refillFrom: fraction(at: t))
    }
}

// MARK: - Game

@MainActor
public final class TomoGame: ObservableObject {
    public static let shared = TomoGame()

    public static let chatStage = 3
    /// Talking questions are asked with choices (pick the meaning, pick the reply), not typed answers
    /// (decisions-content.md, 2026-10-06). The typed conversation below stays, switched off, for when it returns.
    public static let talkAsChoices = true

    /// Tomo's age (TomoProgress keeps it; it never goes down).
    @Published public private(set) var stage = 1
    @Published public private(set) var level = 1
    @Published public private(set) var levelKnown = 0
    @Published public private(set) var levelNeeded = 1
    @Published public private(set) var levelProgress = 0.0     // the experience bar (TomoProgress.levelProgress)
    @Published public private(set) var levelStanding = 0.0     // where its words stand now (TomoProgress.levelStanding)
    /// What's left before the next level (`whatsLeft()` says it in words).
    @Published public private(set) var levelLeft = TomoProgress.Left(words: 0, nextAt: nil)
    @Published public private(set) var levelIsLast = false
    @Published public private(set) var levelIsTalk = false
    /// Testing ages run on an in-memory Tomo (Settings → Try another age).
    @Published public private(set) var isScratch = false
    /// Bumped whenever saved progress changes, so views reading `progress` (Tomo's words) refresh.
    @Published public private(set) var progressVersion = 0
    /// The card's layout: talking (a starter or chat) or a picture round. Older Tomos still review baby words.
    @Published public private(set) var talking = false
    @Published public private(set) var round: TomoRound = .empty
    @Published public private(set) var phase: TomoPhase = .asking {
        didSet { if visitCountdown != nil { publishCountdown() } }   // a right answer or a level-up: the line goes now
    }
    @Published public var hintShown = false
    @Published public private(set) var outcome: TomoOutcome? {
        didSet { if let o = outcome { TomoSounds.shared.outcome(o) } }
    }
    /// A visit ended unfinished: small Tomo bounces now and then until you open it. Never a count (decisions.md).
    @Published public private(set) var pending = false
    /// The visit is offered, not asked yet: its first round shows in the shell's peek (`peekIsland`), and Tomo asks it,
    /// out loud, only once the card opens (`acceptOffer`). The peek counts as open (`isIslandOpen`), so the visit isn't
    /// "closed mid-visit", and its countdown runs: ignored, it leaves like any visit (`leave(ignored: true)`).
    @Published public private(set) var offered = false
    /// The offered round is in the peek (`present` showed it), so opening the card asks it.
    private var offerShown = false
    private var nextNudge = Date.distantFuture

    /// Whether anything counts now (`TomoProgress.somethingCounts`, the rule a visit uses) and, when nothing does, when
    /// something does again (`TomoProgress.nextCountsAt`, on Tomo's clock): the resting island's right side says
    /// あそぼ！ or that time. Kept current by `syncProgress` and the tick (`refreshCounts`).
    @Published public private(set) var somethingCounts = false
    @Published public private(set) var nextCountsAt: Date?
    private var countsCheckedAt = Date.distantPast

    /// Nothing counts right now (Tomo rests, or this round is practice): when answers count again. The card says so.
    @Published public private(set) var countsAgainAt: Date?
    @Published public private(set) var isPracticeRound = false
    /// Practice is a mode you pick, like WaniKani's Extra Study: until "Practice", Tomo rests instead of asking.
    private var practiceAccepted = false

    // Talking stage (age 3+)
    @Published public private(set) var line: TomoLine = .empty
    @Published public private(set) var lastAnswer: String?
    @Published public private(set) var aiLabel: String?   // nil = offline replies
    @Published public var draft = "" { didSet { if draft != oldValue { touch() } } }
    // Help panel below the card: one at a time; the shell makes room for it (`onHelpChange`)
    @Published public var help: TomoHelp? {
        didSet {
            onHelpChange?(help)
            if help != nil { touch() }
        }
    }
    @Published public private(set) var explanation: TomoExplanation?
    @Published public private(set) var explaining = false
    @Published public private(set) var simplifying = false
    // Word card (click a word in Tomo's line)
    @Published public private(set) var wordCard: TomoWordCard?
    @Published public private(set) var lookingUp = false
    /// Debug (TOMO_AUTOLOOKUP=<word index>): "click" a word in Tomo's line.
    @Published public var cardRequest: Int?
    public let listener = TomoListener()
    private var transcript: [String] = []
    private var starterIndex = 0

    // What Tomo is asking (TomoProgress.swift)
    public let progress = TomoProgress(pack: TomoLanguages.shared.target, learner: TomoLanguages.shared.learner.id)
    private var queue: [String] = []        // this visit's items, still to ask
    private var currentItem: String?        // the item being asked; nil = chat follow-up or testing-age opener
    private var lastItem: String?
    private var wrongTries = 0
    private var hintUsed = false
    private var itemCredited = false        // talking: the starter's first understood reply was recorded
    private var taughtNew = false           // this visit already brought its one new item
    private var token = 0

    /// A look Tomo shows over its own (#257, #258: droopy, sickly or mossy; nil is well), passed to every Tomo drawn. Only
    /// the Testing menu sets it for now, or TOMO_FEELING=droopy|sickly|mossy at launch (TOMO_WELL=<s>: well again that
    /// many seconds after launch): never saved or synced, and nothing in the game reads it, so a learner's level and age
    /// never change with it.
    @Published public var feeling: TomoFeeling? = ProcessInfo.processInfo.environment["TOMO_FEELING"].flatMap(TomoFeeling.init(rawValue:))

    /// Tomo back in its egg (#258, `TomoBlob.inEgg`), passed to every Tomo drawn; false again, it hatches as the first
    /// run's egg does, with its sounds and hello (`hatchSounds`, as the hatch starts), and comes out as it went in. Only
    /// the Testing menu sets it for now, or TOMO_EGG=<s> and TOMO_HATCH=<s> that many seconds after launch (TOMO_EGG=0:
    /// in its egg from launch). Never saved or synced, and nothing in the game reads it.
    @Published public var inEgg = ProcessInfo.processInfo.environment["TOMO_EGG"] == "0"

    /// The first run's hatch, heard: a boing, the crack's sound as the shell splits, and Tomo's hello as it comes out
    /// (`TomoOnboarding.hatch`, on `TomoBlob`'s hatch timing). The Tomo that hatches plays it as its hatch starts
    /// (`TomoBlob.onHatch`), so it's heard only when a hatch is seen, and with it.
    public func hatchSounds() {
        TomoSounds.shared.play(.boing)
        DispatchQueue.main.asyncAfter(deadline: .now() + TomoEgg.crackTime) {
            MainActor.assumeIsolated {
                TomoSounds.shared.play(.hatch)
                if let line = self.lang.target.lines.hello { self.speak(line.say, slow: false) }
            }
        }
    }

    /// TOMO_EGG, TOMO_HATCH and TOMO_WELL, once a run (`start` runs again for another Tomo), for snapshots.
    private static var previewsScheduled = false
    private func schedulePreviews() {
        guard !Self.previewsScheduled else { return }
        Self.previewsScheduled = true
        let env = ProcessInfo.processInfo.environment
        func at(_ key: String, _ run: @escaping @MainActor () -> Void) {
            guard let s = env[key].flatMap(Double.init), s > 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + s) { MainActor.assumeIsolated { run() } }
        }
        at("TOMO_EGG") { self.inEgg = true }
        at("TOMO_HATCH") { self.inEgg = false }
        at("TOMO_WELL") { self.feeling = nil }
    }

    /// Tomo's voice and sound effects (the speaker button, Settings → General). A headless test run
    /// (TOMO_HEADLESS) starts silent without saving it.
    @Published public var soundEnabled = ProcessInfo.processInfo.environment["TOMO_HEADLESS"] == nil
        && (UserDefaults.standard.object(forKey: "soundEnabled") as? Bool ?? true) {
        didSet { UserDefaults.standard.set(soundEnabled, forKey: "soundEnabled") }
    }

    // Shell hooks: the Mac island sets them in AppDelegate; the iPhone app sets its own (issue #52)
    public var openIsland: (@MainActor () -> Void)?
    public var closeIsland: (@MainActor () -> Void)?
    /// Whether a visit peeks first (the learner's setting, `DropIn.peekFirst`). Nil: never (the iPhone).
    public var peeksFirst: (@MainActor () -> Bool)?
    /// Shows a visit as a peek (`offered`): the shell's bar, which opens into the card when the learner points at it
    /// or clicks it, and then calls `acceptOffer`.
    public var peekIsland: (@MainActor () -> Void)?
    /// Tomo is open: its card, or a peek (which counts as open).
    public var isIslandOpen: (@MainActor () -> Bool)?
    public var focusInput: (@MainActor () -> Void)?
    /// The pointer is over Tomo's card: a visit doesn't time out while you're there.
    public var isPointerInside: (@MainActor () -> Bool)?
    /// Tomo's state changed (asking, thinking, right, wrong…): the shell passes it to its TomoBlob.
    public var onBotState: (@MainActor (BotState) -> Void)?
    /// The help panel opened or closed: the shell makes room for it.
    public var onHelpChange: (@MainActor (TomoHelp?) -> Void)?
    /// The learner did something in Tomo's card.
    public var onActivity: (@MainActor () -> Void)?
    /// Seconds since the last key press (`typing`) or any input. Without it, a visit never waits.
    public var secondsSinceInput: (@MainActor (_ typing: Bool) -> TimeInterval)?

    // Visit state: nil = no visit (island closed, or opened by the user for free play)
    private var visitRoundsLeft: Int?
    private var visitDeadline = Date.distantFuture
    private var deadlineSetAt = Date.distantPast
    /// The visit's countdown while it runs (`countdownShows`): nil in free play, while the island is closed, while it's
    /// paused (the pointer in the island, listening, help open), and in the phases a deadline doesn't end. The Mac's
    /// island draws it as a line.
    @Published public private(set) var visitCountdown: TomoCountdown?
    private var visitStarted = Date.distantPast
    private var nextDropIn = Date.distantFuture
    private var wasOpen = false
    /// The visit log (`TomoVisit`, saved on this device through `progress`): the time Tomo and the learner are together
    /// now (a visit, or the learner opening Tomo), and the last one that ended, for the self-test. A testing Tomo saves
    /// none. The mood ladder will read "ignored in a row" from it.
    private(set) var visitNow: TomoVisit?
    private(set) var lastVisit: TomoVisit?
    private var lastTick = Date.distantPast
    private var ticker: Timer?
    /// The self-test's runs say nothing, whatever the sound setting (never saved).
    var silent = false

    private let speech = AVSpeechSynthesizer()
    private var voices: [String: VoiceBox] = [:]
    private var voicesLoading: Set<String> = []

    /// Best installed voice for the target language, once `loadVoice` has found it (nil until then).
    private var voice: AVSpeechSynthesisVoice? {
        let locale = lang.target.speechLocale
        if let box = voices[locale] { return box.voice }
        loadVoice(locale)
        return nil
    }

    /// Finds the best installed voice off the main thread: on iOS 27, `speechVoices()` on the main thread can
    /// wait forever on the speech service, freezing the app the first time Tomo speaks.
    private func loadVoice(_ locale: String) {
        guard voices[locale] == nil, voicesLoading.insert(locale).inserted else { return }
        Task.detached(priority: .userInitiated) {
            let found = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == locale }
                .max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: locale)
            let box = VoiceBox(found)
            await MainActor.run { [weak self] in
                self?.voices[locale] = box
                self?.voicesLoading.remove(locale)
            }
        }
    }

    private var lang: TomoLanguages { .shared }
    public var isChat: Bool { talking }
    public var age: String { lang.target.ageLabel(stage) }
    /// Tomo's age step for drawing: 0 = 1さい … 5 = 6さい (TomoBlob).
    public var growthStep: CGFloat { CGFloat(min(max(stage - 1, 0), TomoLook.ages - 1)) }
    private var ignoreAfter: TimeInterval { isChat ? DropIn.ignoreAfterChat : DropIn.ignoreAfter }

    private init() {
        NotificationCenter.default.addObserver(forName: .triggerSlap, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.speak(TomoLanguages.shared.target.lines.ouch, slow: false) }
        }
    }

    // MARK: Flow

    /// Loads the saved Tomo for the current language pair and starts the visit clock.
    /// Call `dropIn(force: true)` to open right away.
    public func start() {
        bump()
        endVisitLog(.closed)                       // before another Tomo (or the same one again) loads
        loadVoice(lang.target.speechLocale)        // ready before Tomo's first line
        TomoClock.offset = TomoClock.start         // the saved Tomo runs on real time (skipAhead moved a copy)
        progress.load(pack: lang.target, learner: lang.learner.id)
        syncProgress()
        TomoSync.shared.onArrived = { [weak self] pairs in self?.progressArrived(pairs) }
        TomoSync.shared.start()
        resetRound()
        visitRoundsLeft = nil
        NotificationCenter.default.post(name: .botSetGrowth, object: growthStep)
        nextDropIn = DropIn.nextVisit()
        if ticker == nil {
            ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        }
        if let s = ProcessInfo.processInfo.environment["TOMO_STAGE"].flatMap(Int.init), s > 1 {
            jump(toAge: s, open: false)
        }
        schedulePreviews()
    }

    /// Progress from another device was merged into the store (TomoSync): show it. A testing Tomo stays.
    private func progressArrived(_ pairs: Set<TomoSync.Pair>) {
        guard !progress.isScratch, pairs.contains(.init(learner: lang.learner.id, target: lang.target.id)) else { return }
        let age = stage
        progress.load(pack: lang.target, learner: lang.learner.id)
        syncProgress()
        // A birthday on the other device: Tomo evolves here too (the Mac's Tomo only hears it this way).
        if stage != age { NotificationCenter.default.post(name: .botGrow, object: growthStep) }
    }

    /// The visit at launch: right away, unless it's quiet hours (then the first visit waits for the morning). Opening
    /// Tomo yourself still plays.
    public func launchVisit() {
        if DropIn.quietEnds() != nil { rescheduleVisits() } else { dropIn(force: true) }
    }

    /// Testing: carry on with the learner's Tomo as a copy in memory (the first run's preview), until Back to my
    /// Tomo (`reload`). Nothing from here on is saved or synced.
    public func useCopy() {
        if !progress.isScratch { progress.detach() }
        syncProgress()
    }

    /// The language pair changed (or testing ended): bring that pair's saved Tomo.
    public func reload() {
        start()
        dropIn(force: true)
    }

    /// A new Tomo for this language pair. Ask first (TomoStartOver.confirm()).
    public func startOver() {
        progress.startOver()
        reload()
    }

    /// Testing: move Tomo's clock ahead, so due words come back without waiting. It only ever moves a testing
    /// Tomo: the saved one carries on as a copy in memory first, so no answer dated in the future is saved or
    /// synced. Back to my Tomo (`reload`) puts the clock back.
    public func skipAhead(days: Double) {
        if !progress.isScratch { progress.detach() }
        TomoClock.offset += days * 86400
        syncProgress()
        nextDropIn = Date()
    }

    /// Testing: how much to grow at once (the Mac menu's testing tools).
    public enum TestGrowth: String { case step, level, birthday }

    /// Testing: grow without waiting, on a copy in memory like `skipAhead`, so the saved Tomo never changes (Back
    /// to my Tomo returns to it). A step moves every word of this level up one stage; a level finishes it; a
    /// birthday finishes levels until Tomo's age changes. Level-ups and birthdays celebrate as usual.
    public func testGrow(_ how: TestGrowth) {
        if !progress.isScratch { progress.detach() }
        while true {
            progress.testRaise(by: how == .step ? 1 : TomoSRS.knows)
            guard let up = progress.levelUpIfReady() else { break }
            if how != .birthday || up.birthday || progress.isLastLevel { celebrate(up); return }
        }
        syncProgress()
    }

    private func resetRound() {
        queue = []
        currentItem = nil
        lastItem = nil
        wrongTries = 0
        hintUsed = false
        itemCredited = false
        round = .empty
        line = .empty
        talking = !Self.talkAsChoices && stage >= Self.chatStage
        phase = .asking
        transcript = []
        lastAnswer = nil
        outcome = nil
        help = nil
        isPracticeRound = false
        countsAgainAt = nil
        practiceAccepted = false
        offered = false
    }

    private func syncProgress() {
        TomoLook.current = TomoLook(seed: TomoLook.seed(learner: lang.learner.id, target: lang.target.id,
                                                        metAt: progress.metAt, saved: progress.lookSeed))
        stage = progress.age
        level = progress.level
        levelKnown = progress.levelKnown
        levelNeeded = progress.levelNeeded
        levelProgress = progress.levelProgress
        levelStanding = progress.levelStanding
        levelLeft = progress.levelLeft
        levelIsLast = progress.isLastLevel
        levelIsTalk = progress.isTalkLevel
        isScratch = progress.isScratch
        progressVersion += 1
        refreshCounts()
    }

    /// `somethingCounts` and `nextCountsAt`, again: after any change to progress, when that time comes, and every half
    /// minute for what changes without one (a new day, more new words a day in Settings).
    private func refreshCounts() {
        countsCheckedAt = Date()
        let counts = progress.somethingCounts
        let next = counts ? nil : progress.nextCountsAt
        if counts != somethingCounts { somethingCounts = counts }
        if next != nextCountsAt { nextCountsAt = next }
    }

    /// The visit frequency changed in Settings.
    public func rescheduleVisits() { nextDropIn = DropIn.nextVisit() }

    /// Demo shortcut: skip ahead to the talking stage.
    public func jumpToChat(open: Bool = true) { jump(toAge: Self.chatStage, open: open) }

    /// Testing: make Tomo any age (1–2 picture rounds, 3+ talking) on an in-memory Tomo; the saved one waits.
    public func jump(toAge age: Int, open: Bool = true) {
        bump()
        endVisitLog(.closed)
        progress.scratch(age: age)
        syncProgress()
        resetRound()
        NotificationCenter.default.post(name: .botGrow, object: growthStep)
        if open { visitRoundsLeft = nil; dropIn(force: true) }
    }

    /// Tomo pops open for a short visit. Without `force`, it waits for a natural break.
    public func dropIn(force: Bool) {
        if !force {
            if isIslandOpen?() == true || visitRoundsLeft != nil {   // already together
                nextDropIn = DropIn.nextVisit(); return
            }
            if secondsSinceInput?(true) ?? .infinity < 3 {            // mid-typing: try again soon
                nextDropIn = Date().addingTimeInterval(20); return
            }
            if secondsSinceInput?(false) ?? 0 > 5 * 60 {      // nobody at the Mac
                nextDropIn = Date().addingTimeInterval(60); return
            }
            if let end = DropIn.quietEnds() {                // quiet hours: Tomo waits for the morning
                nextDropIn = end; return
            }
        }
        // Due items first, then at most one new one. A scheduled visit with nothing to do is skipped;
        // a forced one (launch, "Drop in now") fills up with practice.
        queue = progress.visitItems(limit: DropIn.roundsPerVisit)
        taughtNew = false
        if !force && queue.isEmpty { nextDropIn = Date().addingTimeInterval(DropIn.recheck); return }
        let talks = queue.contains(where: progress.isStarter) || (queue.isEmpty && stage >= Self.chatStage)
        visitRoundsLeft = force || talks ? DropIn.roundsPerVisit : queue.count
        resetDeadline(after: ignoreAfter + 1.5)
        visitStarted = Date()
        pending = false
        // Peek first (the learner's setting, where the shell has a peek): the first round shows in the peek and is asked
        // once the card opens. An open card stays the card.
        offered = peeksFirst?() == true && peekIsland != nil && isIslandOpen?() != true
        offerShown = false
        beginVisit(offered ? .peek : .card)
        if !offered { openIsland?() }
        wasOpen = true
        NotificationCenter.default.post(name: .triggerEmote, object: BotEmote.happy)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            NotificationCenter.default.post(name: .botGreet, object: nil)
        }
        if offered {   // calling from the peek: its mouth opens once, with nothing said
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self] in
                MainActor.assumeIsolated {
                    if self?.offered == true { NotificationCenter.default.post(name: .botTalk, object: nil) }
                }
            }
        }
        transcript = []
        lastAnswer = nil
        nextItem(delay: offered ? 0 : 1.2)   // a peek shows its word as it appears
    }

    /// The learner opened the peek (pointing at it, or a click; the shell calls this whenever the card opens): Tomo
    /// asks the round it offered, in the card, as the word lands there. Nothing to do if nothing was offered.
    public func acceptOffer() {
        guard offered else { return }
        offered = false
        visitCardOpened()
        touch()
        guard offerShown else { return }   // the round is still coming: `present` asks it
        offerShown = false
        let tok = bump()
        after(0.35, tok) { [weak self] in self?.asked(tok) }
    }

    /// The visit was offered as a peek, but what comes first isn't a round to show there (Tomo rests or celebrates):
    /// the card opens, as it would without a peek.
    private func openOffered() {
        guard offered else { return }
        offered = false
        visitCardOpened()
        openIsland?()
    }

    /// What to ask next: this visit's items, then (free play) due or new ones, then practice.
    private func nextItem(delay: Double) {
        // The level was finished without a level up yet (say, its last word came from another device): celebrate first.
        if let up = progress.levelUpIfReady() { celebrate(up); return }
        if !queue.isEmpty { ask(queue.removeFirst(), delay: delay); return }
        let freePlay = visitRoundsLeft == nil
        if freePlay, let id = progress.nextFreePlayItem() { ask(id, delay: delay); return }
        // A visit that hasn't brought its new item yet (say, a level up just unlocked some) can still bring one.
        if !freePlay, !taughtNew, progress.canTeachNew, let id = progress.newItems.first { ask(id, delay: delay); return }
        practice(delay: delay)
    }

    private func ask(_ id: String, delay: Double) {
        let practice = !progress.counts(id)
        // Nothing counts, and the learner hasn't picked Practice: Tomo rests instead of asking.
        if practice && !practiceAccepted { rest(delay: delay); return }
        if !practice { practiceAccepted = false }
        isPracticeRound = practice
        countsAgainAt = practice ? progress.nextCountsAt : nil
        if progress.items[id] == nil { taughtNew = true }
        currentItem = id
        wrongTries = 0
        hintUsed = false
        itemCredited = false
        if let r = progress.round(id) {
            talking = false
            present(TomoRound(r, learner: lang.learner,
                              otherMeanings: progress.otherMeanings(for: id, learner: lang.learner.id)), delay: delay)
        } else if let s = progress.starter(id) {
            if Self.talkAsChoices {
                talking = false
                // New: what it means first (understanding before answering); then it alternates with replies.
                let kind: TomoRoundKind = (progress.items[id]?.stage ?? 0) % 2 == 0 ? .meaning : .reply
                present(starterRound(s, kind: kind), delay: delay)
            } else {
                talking = true
                say(TomoLine(s, learner: lang.learner), delay: delay)
            }
        }
    }

    /// Nothing counts right now: Tomo rests, happy, and the card says when it's back and what's left to grow, with
    /// Practice as a button (like WaniKani's "0 reviews" and its Extra Study: practice is a mode you choose, never
    /// something that looks like progress). Rest holds until something counts (`tick` notices, and Tomo asks it) or
    /// the learner picks Practice. Opening Tomo again, on any device, shows the rest again, never a new offer.
    private func rest(delay: Double) {
        let tok = bump()
        after(delay, tok) { [weak self] in
            guard let self else { return }
            self.openOffered()
            self.currentItem = nil
            self.help = nil
            self.outcome = nil
            self.isPracticeRound = false
            self.practiceAccepted = false
            self.syncProgress()
            self.countsAgainAt = self.progress.nextCountsAt
            self.phase = .resting
            self.setBot(.idle)
            self.emote(.happy)
            self.speak(self.lang.target.lines.rest ?? self.lang.target.lines.seeYou, slow: false)
            self.resetDeadline(after: self.ignoreAfter)
            if Self.autoplay { self.after(2.5, tok) { [weak self] in self?.startPractice() } }
        }
    }

    /// "Practice" on the resting card: practice rounds until something counts again. They never move the bar.
    public func startPractice() {
        guard phase == .resting else { return }
        touch()
        practiceAccepted = true
        nextItem(delay: 0.2)
    }

    /// A visit that found nothing to count was left alone: Tomo tucks back in, still resting. Nothing is waiting,
    /// so no bounces.
    private func tuckIn() {
        endVisit()
        endVisitLog(.rested)
        pending = false
        closeIsland?()
        wasOpen = false
    }

    /// Something counts again (a word's wait is half over, a new day's words, progress from another device, Tomo's
    /// clock): while Tomo rests or practices on screen, it notices and asks that instead.
    private func offerWhatCounts() {
        let practicing = phase == .asking && isPracticeRound && help == nil
        guard phase == .resting || practicing, let id = progress.nextFreePlayItem() else { return }
        ask(id, delay: 0.1)
    }

    /// Nothing due or new: something Tomo already heard. It doesn't count, and the card says so.
    private func practice(delay: Double) {
        let talk = stage >= Self.chatStage
        // Ages past the levels (testing): the age's own openers, as conversation.
        if talk && stage > (lang.target.levels.last?.age ?? Self.chatStage) { presentStarter(delay: delay); return }
        if visitRoundsLeft != nil {
            // In a visit, never the item that was just asked; with nothing else to practice, Tomo says bye.
            guard let id = progress.practiceItem(after: lastItem, talk: talk) else { leave(ignored: false); return }
            ask(id, delay: delay)
            return
        }
        if let id = progress.practiceItem(after: lastItem, talk: talk) ?? progress.practiceItem(after: nil, talk: talk)
            ?? progress.practiceItem(after: nil, talk: !talk) {
            ask(id, delay: delay)
        } else if talk {
            presentStarter(delay: delay)
        } else if let id = progress.levelItems.first {
            ask(id, delay: delay)
        }
    }

    /// Every half second: the visit's clock. `now` is for the self-test (TomoVisitCheck).
    func tick(at now: Date = Date()) {
        let open = isIslandOpen?() ?? false   // a peek counts as open: an offered visit isn't "closed mid-visit"
        defer { wasOpen = open; lastTick = now; publishCountdown(now) }
        // The app was suspended (the iPhone app left, the Mac asleep) while the learner had Tomo open: that time
        // together ended back then, and coming back is a new one.
        let away = now.timeIntervalSince(lastTick)
        if away > 60, visitNow?.opened == .learner {
            endVisitLog(.closed, at: TomoClock.now.addingTimeInterval(-away))
            if open && wasOpen { beginVisit(.learner) }
        }
        // "Next at 8:37" has come: say what's left again.
        if let at = levelLeft.nextAt, at <= TomoClock.now { levelLeft = progress.levelLeft }
        if now.timeIntervalSince(countsCheckedAt) >= 30 || (nextCountsAt.map { $0 <= TomoClock.now } ?? false) {
            refreshCounts()
        }
        if open && wasOpen && (phase == .resting || isPracticeRound) && progress.somethingCounts { offerWhatCounts() }
        debugReopen(open: open, now: now)

        guard visitRoundsLeft != nil else {
            // User opened Tomo themselves: free play, no time limit.
            if open && !wasOpen { pending = false; beginVisit(.learner); resumeFreePlay() }
            if !open && wasOpen { endVisitLog(.closed) }
            if !open && pending && now >= nextNudge && DropIn.quietEnds() == nil {   // no bounces in quiet hours
                NotificationCenter.default.post(name: .botNudge, object: nil)
                nextNudge = now.addingTimeInterval(DropIn.nudgeEvery)
            }
            if !open && now >= nextDropIn { dropIn(force: false) }
            return
        }
        // Closed mid-visit (Esc). A slow launch can take a moment to open the island, so not right after it opened.
        if !open {
            if now.timeIntervalSince(visitStarted) > 2 { markPending(); endVisit(); endVisitLog(.closed) }
            return
        }
        if isPointerInside?() == true || listener.isListening || help != nil {
            resetDeadline(after: ignoreAfter)
        } else if now > visitDeadline && phase == .asking {
            leave(ignored: true)
        } else if now > visitDeadline && phase == .resting {
            tuckIn()
        }
    }

    /// Tomo was opened (clicked on the Mac, the iPhone app came to the front): pick up where it was.
    private func resumeFreePlay() {
        let asked = talking ? line.say : round.say
        let counts = progress.somethingCounts
        switch phase {
        case .resting where !counts:
            rest(delay: 0.3)                    // still nothing counts: Tomo says hi and rests, never a new offer
        case .asking where isPracticeRound && !counts:
            rest(delay: 0.3)                    // practice was for that sitting; picking it again is a click away
        case .asking where !asked.isEmpty && !isPracticeRound:
            if !talking { setBot(.question) }
            speak(asked, slow: false)
        case .asking, .right, .resting:
            nextItem(delay: 0.3)                // something counts now (or nothing was asked yet): ask it
        default:
            break
        }
    }

    /// Ends the visit. Ignored: a quiet yawn. Finished: wave and say bye.
    private func leave(ignored: Bool) {
        let tok = bump()
        offered = false                        // an ignored peek leaves like an ignored card, never asking
        visitRoundsLeft = nil
        nextDropIn = DropIn.nextVisit()
        listener.stop()
        help = nil
        setBot(.idle)
        publishCountdown()                     // no more deadline: the line fades now, not at the next tick
        endVisitLog(ignored ? .ignored : .finished)
        if ignored {
            emote(.yawn)
            markPending()
        } else {
            NotificationCenter.default.post(name: .botGreet, object: nil)
            speak(isChat ? lang.target.lines.seeYou : lang.target.lines.bye, slow: false)
        }
        after(1.8, tok) { [weak self] in
            self?.closeIsland?()
            self?.wasOpen = false
        }
    }

    /// × button: put Tomo away. Mid-visit, it waits beside the notch, bouncing now and then.
    public func dismiss() {
        guard isIslandOpen?() == true else { return }
        if visitRoundsLeft != nil { markPending() }
        endVisit()
        endVisitLog(.closed)
        closeIsland?()
        wasOpen = false
    }

    /// An unfinished visit: small Tomo's bounces, if something is still waiting. A visit that was only resting or
    /// practicing leaves none, since nothing would count.
    private func markPending() {
        guard progress.somethingCounts else { return }
        pending = true
        nextNudge = Date().addingTimeInterval(8)   // first bounce soon after tucking in
    }

    private func endVisit() {
        bump()
        offered = false
        help = nil
        visitRoundsLeft = nil
        nextDropIn = DropIn.nextVisit()
        listener.stop()
        speech.stopSpeaking(at: .immediate)
        if phase == .thinking { phase = .asking }
        setBot(.idle)
        publishCountdown()
    }

    // MARK: The visit log (TomoVisit, this device only)

    /// A time together begins: a visit, as the card or as a peek, or the learner opening Tomo. One at a time.
    private func beginVisit(_ opened: TomoVisit.Opened) {
        if visitNow != nil { endVisitLog(.finished) }
        let now = TomoClock.now
        let v = TomoVisit(started: now, opened: opened, cardAt: opened == .peek ? nil : now)
        visitNow = v
        progress.logVisit(v)
    }

    /// A peek opened into the card.
    private func visitCardOpened() {
        guard var v = visitNow, v.cardAt == nil else { return }
        v.cardAt = TomoClock.now
        visitNow = v
        progress.logVisit(v)
    }

    /// The time together ended, and how.
    private func endVisitLog(_ how: TomoVisit.Ended, at: Date? = nil) {
        guard var v = visitNow else { return }
        v.endedAt = max(at ?? TomoClock.now, v.started)
        v.ended = how
        progress.logVisit(v)
        lastVisit = v
        visitNow = nil
    }

    /// Counts one answer toward the visit. Returns true when the visit is over.
    private func spendVisitRound() -> Bool {
        guard let left = visitRoundsLeft else { return false }
        visitRoundsLeft = left - 1
        return left - 1 <= 0
    }

    public func replay() {
        touch()
        speak(isChat ? line.say : round.say, slow: hintShown)
    }

    public func showHint() {
        touch()
        hintShown = true
        if currentItem != nil && !itemCredited { hintUsed = true }
        help = .hint
        speak(isChat ? line.say : round.say, slow: true)
    }

    // MARK: Ages 1–2: pick the picture / do what Tomo asks

    public func pick(_ choice: TomoChoice) {
        guard phase == .asking else { return }
        touch()
        help = nil
        let tok = bump()
        let mode = "\(round.kind)"                     // picture | need | meaning, for the answer log
        if choice.id == round.answer {
            let counted = currentItem.map {
                progress.answeredRight($0, mode: mode, wrongTries: wrongTries, hint: hintUsed)
            } ?? false
            outcome = .win(counted: counted)
            phase = .right
            if counted { syncProgress() }          // the experience bar moves right away
            react(to: round)
            after(2.2, tok) { [weak self] in self?.advance() }
        } else {
            wrongTries += 1
            progress.logTry(currentItem, mode: mode, result: "wrong")
            outcome = .loss
            phase = .wrong(choice.id)
            setBot(.error)
            speak(lang.target.lines.wrong, slow: false)
            after(1.2, tok) { [weak self] in
                guard let self else { return }
                self.setBot(.question)
                self.phase = .asking
                self.speak(self.round.say, slow: true)
            }
        }
    }

    private func react(to r: TomoRound) {
        switch r.need {
        case .eat:
            setBot(.finished)
            NotificationCenter.default.post(name: .botGulp, object: nil)
            emote(.happy)
            speak(r.praise, slow: false)
        case .sleep:
            setBot(.sleeping)
            speak(r.praise, slow: true)
        case .hug:
            setBot(.idle)
            emote(.love)
            speak(r.praise, slow: false)
        case nil:
            setBot(.finished)
            speak(r.praise, slow: false)
        }
    }

    private func advance() {
        lastItem = currentItem
        if let up = progress.levelUpIfReady() { celebrate(up); return }
        syncProgress()
        if spendVisitRound() { leave(ignored: false); return }
        nextItem(delay: 0.3)
    }

    /// A new level: a small celebration. A new level with a new age: Tomo grows up (it evolves).
    private func celebrate(_ up: (level: Int, birthday: Bool)) {
        let tok = bump()
        openOffered()
        syncProgress()
        help = nil
        phase = up.birthday ? .grew : .leveledUp
        setBot(.finished)
        emote(.proud)
        if up.birthday {
            NotificationCenter.default.post(name: .botGrow, object: growthStep)
            speak(lang.target.lines.grew, slow: false)
        } else {
            NotificationCenter.default.post(name: .botLevelUp, object: nil)
            speak(lang.target.lines.levelUp, slow: false)
        }
        after(4.2, tok) { [weak self] in
            guard let self else { return }
            self.phase = .asking
            self.outcome = nil
            if self.spendVisitRound() { self.leave(ignored: false); return }
            self.nextItem(delay: 0)
        }
    }

    private func present(_ r: TomoRound, delay: Double) {
        let tok = bump()
        after(delay, tok) { [weak self] in
            guard let self else { return }
            self.round = r
            self.hintShown = false
            self.help = nil
            self.outcome = nil
            self.phase = .asking
            // Offered: the word shows in the peek, with the visit's countdown running; asked when the card opens.
            if self.offered {
                self.offerShown = true
                self.peekIsland?()
                self.publishCountdown()   // the line shows with the peek
                return
            }
            self.asked(tok)
        }
    }

    /// Tomo asks the round on its card: the question face, the word out loud, and the round's time from now.
    private func asked(_ tok: Int) {
        setBot(.question)
        speak(round.say, slow: false)
        resetDeadline(after: ignoreAfter)
        if Self.autoplay { autoAnswer(tok) }
        if let i = ProcessInfo.processInfo.environment["TOMO_AUTOLOOKUP"].flatMap(Int.init), !Self.autoExplained {
            Self.autoExplained = true
            after(1.5, tok) { [weak self] in self?.cardRequest = i }
        }
    }

    // MARK: Age 3+: Tomo asks, you answer in your own words

    private func presentStarter(delay: Double) {
        let starters = lang.target.starters(age: stage)
        guard !starters.isEmpty else { return }
        let s = starters[starterIndex % starters.count]
        starterIndex += 1
        currentItem = nil
        itemCredited = false
        if Self.talkAsChoices {
            talking = false
            present(starterRound(s, kind: starterIndex % 2 == 0 ? .reply : .meaning), delay: delay)
            return
        }
        talking = true
        say(TomoLine(s, learner: lang.learner), delay: delay)
    }

    private func starterRound(_ s: TargetPack.Starter, kind: TomoRoundKind) -> TomoRound {
        TomoRound(s, kind: kind, others: lang.target.allStarters, learner: lang.learner, praise: lang.target.lines.levelUp)
    }

    private func say(_ l: TomoLine, delay: Double) {
        let tok = bump()
        after(delay, tok) { [weak self] in
            guard let self else { return }
            self.openOffered()
            self.line = l
            self.outcome = nil
            self.explanation = nil
            if self.help != .hint { self.help = nil }
            self.aiLabel = TomoAI.config.isUsable ? TomoAI.config.label : nil
            self.hintShown = false
            self.phase = .asking
            self.transcript.append("Tomo: \(l.say)")
            self.setBot(.question)
            self.speak(l.say, slow: false)
            self.resetDeadline(after: self.ignoreAfter)
            if let i = ProcessInfo.processInfo.environment["TOMO_AUTOLOOKUP"].flatMap(Int.init), !Self.autoExplained {
                Self.autoExplained = true
                self.after(1.5, tok) { [weak self] in self?.cardRequest = i }
            }
            if ProcessInfo.processInfo.environment["TOMO_AUTOHINT"] != nil, !Self.autoExplained {
                Self.autoExplained = true
                self.after(1.5, tok) { [weak self] in self?.showHint() }
            }
            if let focus = ProcessInfo.processInfo.environment["TOMO_AUTOEXPLAIN"], !Self.autoExplained {
                Self.autoExplained = true
                self.after(1.5, tok) { [weak self] in
                    self?.openExplain(focus: focus == "-" ? nil : focus)
                }
            }
            if let next = Self.autochat.first {
                Self.autochat.removeFirst()
                self.after(2.5, tok) { [weak self] in self?.answer(next) }
            }
        }
    }

    public func submitDraft() { answer(draft) }

    /// Explain the current line in the learner's language; `focus` is the part they're stuck on.
    public func explain(focus: String? = nil) {
        guard isChat, !explaining else { return }
        touch()
        explaining = true
        let ai = TomoAI.config, current = line
        var language = lang.context
        language.age = stage
        Task { @MainActor [weak self] in
            let e = await TomoBrain.explain(line: current, focus: focus, ai: ai, language: language)
            guard let self else { return }
            self.explaining = false
            if self.line == current { self.explanation = e }
        }
    }

    /// Click a word in Tomo's line: open its word card in the help panel.
    public func openWord(_ word: String) {
        guard !word.isEmpty else { return }
        // Looking a word up while it's asked shows its meaning: it counts like the hint (no step up).
        if phase == .asking, currentItem != nil, !itemCredited { hintUsed = true }
        help = .word(word)
        lookUp(word)
    }

    /// Open the explanation, optionally about one part ("I don't understand …").
    public func openExplain(focus: String? = nil) {
        help = .explain
        if focus != nil || explanation == nil { explain(focus: focus) }
    }

    /// Click an example answer in the hint: put it in the answer box.
    public func useExample(_ example: String) {
        draft = example.components(separatedBy: " (").first ?? example
    }

    /// Look a word up (AI meaning in context; the Mac Dictionary shows in the card).
    public func lookUp(_ word: String) {
        guard !word.isEmpty else { return }
        touch()
        lookingUp = true
        wordCard = nil
        let ai = TomoAI.config, said = isChat ? line.say : round.say, language = lang.context
        Task { @MainActor [weak self] in
            let card = await TomoBrain.define(word: word, line: said, ai: ai, language: language)
            guard let self else { return }
            self.lookingUp = false
            self.wordCard = card
        }
    }

    /// Tomo says the current line again in easier words (target language).
    public func sayItSimpler() {
        guard isChat, phase == .asking, !simplifying else { return }
        touch()
        simplifying = true
        let ai = TomoAI.config, current = line
        var language = lang.context
        language.age = stage
        Task { @MainActor [weak self] in
            let easier = await TomoBrain.simpler(line: current, ai: ai, language: language)
            guard let self else { return }
            self.simplifying = false
            guard self.line == current else { return }
            if let easier {
                self.line = easier
                self.explanation = nil
                self.transcript.append("Tomo (simpler): \(easier.say)")
                self.setBot(.question)
                self.speak(easier.say, slow: true)
            } else {
                self.speak(current.say, slow: true)   // offline: just slower
            }
        }
    }

    public func toggleMic() {
        touch()
        listener.toggle(onPartial: { [weak self] in self?.draft = $0 },
                        onDone: { [weak self] in self?.answer($0) })
    }

    public func answer(_ text: String) {
        let text = lang.target.normalizedAnswer(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard isChat, phase == .asking, !text.isEmpty else { return }
        if lang.isHelpRequest(text) {
            progress.logTry(itemCredited ? nil : currentItem, mode: "talk", result: "help")
            outcome = .neutral("help")
            lastAnswer = text
            draft = ""
            setBot(.question)
            showHint()          // repeats slowly and shows meaning + example answers
            return
        }
        touch()
        help = nil
        let tok = bump()
        lastAnswer = text
        draft = ""
        phase = .thinking
        setBot(.thinking)
        transcript.append("Learner: \(text)")
        let ai = TomoAI.config
        aiLabel = ai.isUsable ? ai.label : nil
        let history = transcript
        var language = lang.context
        language.age = stage
        Task { @MainActor [weak self] in
            let r = await TomoBrain.reply(to: history, ai: ai, language: language)
            guard let self, self.token == tok else { return }
            self.heard(r, tok: tok)
        }
    }

    private func heard(_ r: TomoReply, tok: Int) {
        let reply = TomoLine(say: r.say, romanization: r.romanization, translation: r.translation)
        line = reply
        explanation = nil
        hintShown = false
        phase = .asking
        transcript.append("Tomo: \(r.say)")
        speak(r.say, slow: false)
        resetDeadline(after: ignoreAfter)

        let item = itemCredited ? nil : currentItem     // after the starter is credited, it's conversation
        guard r.understood else {
            outcome = r.wrongLanguage ? .neutral("language") : .loss
            if item != nil && !r.wrongLanguage { wrongTries += 1 }
            progress.logTry(item, mode: "talk", result: r.wrongLanguage ? "language" : "wrong")
            setBot(.question)          // head tilt + "?" : say it again
            return
        }
        var counted = false
        if let item {
            counted = progress.answeredRight(item, mode: "talk", wrongTries: wrongTries, hint: hintUsed)
            itemCredited = true
            lastItem = item
        } else {
            progress.logTry(nil, mode: "talk", result: "right")
        }
        outcome = .win(counted: counted)
        setBot(.idle)
        switch r.mood {
        case "love":      emote(.love)
        case "surprised": emote(.surprised)
        case "proud":     emote(.proud)
        default:          emote(.happy)
        }
        if counted, let up = progress.levelUpIfReady() {
            after(2.6, tok) { [weak self] in self?.celebrate(up) }
            return
        }
        syncProgress()
        if spendVisitRound() {
            after(2.6, tok) { [weak self] in self?.leave(ignored: false) }
        } else if !(r.say.contains("？") || r.say.contains("?")) {  // text-ok: matches a full-width question mark
            nextItem(delay: 2.8)        // Tomo reacted without asking anything: ask the next thing
        } else {
            setBot(.question)
        }
    }

    // MARK: Debug autoplay (TOMO_AUTOPLAY=1, TOMO_AUTOCHAT="answer|answer|…")

    private static let autoplay = ProcessInfo.processInfo.environment["TOMO_AUTOPLAY"] != nil
    /// TOMO_AUTOPLAY=right: every round right the first time, so each answer counts in full (a level-up on cue).
    private static let autoplayRight = ProcessInfo.processInfo.environment["TOMO_AUTOPLAY"] == "right"
    private static var autochat: [String] = ProcessInfo.processInfo.environment["TOMO_AUTOCHAT"]?
        .split(separator: "|").map(String.init) ?? []
    private var autoMissed = false
    private static var autoExplained = false

    /// Debug (TOMO_AUTOREOPEN=<seconds>): that long after Tomo first tucks back in, it opens once, the way a click on
    /// small Tomo does (free play), so a test run can see what the learner gets then.
    private static let autoReopen = ProcessInfo.processInfo.environment["TOMO_AUTOREOPEN"].flatMap(TimeInterval.init)
    private var seenOpen = false
    private var closedAt: Date?
    private var autoReopened = false

    private func debugReopen(open: Bool, now: Date) {
        guard let wait = Self.autoReopen, !autoReopened else { return }
        if open { seenOpen = true; closedAt = nil; return }
        guard seenOpen else { return }
        let closed = closedAt ?? now
        closedAt = closed
        if now.timeIntervalSince(closed) >= wait {
            autoReopened = true
            openIsland?()
        }
    }

    private func autoAnswer(_ tok: Int) {
        after(2.5, tok) { [weak self] in
            guard let self else { return }
            let r = self.round
            if !self.autoMissed, !Self.autoplayRight, let wrong = r.choices.first(where: { $0.id != r.answer }) {
                self.autoMissed = true
                self.pick(wrong)
                self.after(2.0, self.token) { [weak self] in self?.autoAnswer(self?.token ?? 0) }
            } else if let right = r.choices.first(where: { $0.id == r.answer }) {
                self.pick(right)
            }
        }
    }

    // MARK: Helpers

    public func speak(_ text: String, slow: Bool) {
        guard soundEnabled, !silent else { return }
        guard let voice else { return }            // still being found (loadVoice): stay quiet, never guess a voice
        speech.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        u.pitchMultiplier = 1.6
        u.rate = AVSpeechUtteranceDefaultSpeechRate * (slow ? 0.6 : 0.85)
        speech.speak(u)
        NotificationCenter.default.post(name: .botTalk, object: nil)
    }

    private func setBot(_ s: BotState) {
        onBotState?(s)
    }

    private func emote(_ e: BotEmote) {
        NotificationCenter.default.post(name: .triggerEmote, object: e)
    }

    private func touch() {
        onActivity?()
        resetDeadline(after: ignoreAfter)
    }

    /// Tomo tucks back in `after` seconds from now, unless something sets the deadline again first.
    private func resetDeadline(after: TimeInterval) {
        let now = Date()
        deadlineSetAt = now
        visitDeadline = now.addingTimeInterval(after)
        publishCountdown(now)
    }

    /// `visitCountdown`, again: a new countdown when it shows, grown back from where the line is when the deadline moved.
    private func publishCountdown(_ now: Date = Date()) {
        let paused = isPointerInside?() == true || listener.isListening || help != nil
        guard Self.countdownShows(visit: visitRoundsLeft != nil, open: isIslandOpen?() == true, paused: paused,
                                  phase: phase) else {
            if visitCountdown != nil { visitCountdown = nil }
            return
        }
        if let c = visitCountdown {
            if c.until != visitDeadline { visitCountdown = c.reset(at: deadlineSetAt, until: visitDeadline) }
        } else {
            visitCountdown = TomoCountdown(from: deadlineSetAt, until: visitDeadline)
        }
    }

    /// Whether a visit's countdown shows: in a visit (not free play), with Tomo open, not paused (`tick` holds the
    /// deadline then), and while asking or resting, the phases the deadline ends (`leave`, `tuckIn`). A wrong pick's
    /// shake counts as asking: the round stays open and the pick's deadline keeps running through it.
    public nonisolated static func countdownShows(visit: Bool, open: Bool, paused: Bool, phase: TomoPhase) -> Bool {
        switch phase {
        case .asking, .resting, .wrong: visit && open && !paused
        default: false
        }
    }

    @discardableResult
    private func bump() -> Int { token += 1; return token }

    private func after(_ delay: Double, _ tok: Int, _ f: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.token == tok else { return }
                f()
            }
        }
    }
}

// MARK: - Resting, practice and what's left, in words (the card, the header and Settings, on every device)

extension TomoGame {
    /// What's left before the next level: "1 more word to Lv 2 · ready now", or "· next one at 8:37", when the next
    /// of those words counts (`when: false` leaves the time out). On the last level, how many words finish it.
    public func whatsLeft(when: Bool = true) -> String {
        Self.whatsLeft(levelLeft, level: level, last: levelIsLast, when: when, lang.learner)
    }

    /// The resting card's lines: when Tomo's back ("Back at 10:12"), and what's left to grow (`restLines(back:…)`).
    public var restLines: (back: String, left: String) {
        Self.restLines(back: countsAgainAt, levelLeft, level: level, last: levelIsLast, lang.learner)
    }

    /// What's left, and when a resting Tomo's back, as the Tomo screen wraps them (#233): `whatsLeft()`, or
    /// `restLines.left` while Tomo rests, as its phrases ("9 more words to Lv 15", "ready now"), and `restLines.back`
    /// (nil while Tomo's awake), each keeping the pack's marks where it may wrap (`TomoLineBreaks`).
    public var leftPhrases: (left: [String], back: String?) {
        guard phase == .resting else { return (Self.whatsLeftParts(levelLeft, level: level, last: levelIsLast, lang.learner), nil) }
        let rest = Self.restParts(back: countsAgainAt, levelLeft, level: level, last: levelIsLast, lang.learner)
        return (rest.left, rest.back)
    }

    /// The line shrinks no further than this on the Mac card's goal row and the iPhone header, where it's one line in
    /// a fixed row (`whatsLeftFitSelfTest`).
    public static let whatsLeftMinScale: CGFloat = 0.75

    /// What's left as one line, for a row that never wraps: its phrases (`whatsLeftParts`) joined, without their marks.
    public static func whatsLeft(_ left: TomoProgress.Left, level: Int, last: Bool, when: Bool = true,
                                 _ ui: LearnerPack, hourCycle: Locale.HourCycle = Locale.current.hourCycle) -> String {
        TomoLineBreaks.spoken(whatsLeftParts(left, level: level, last: last, when: when, ui, hourCycle: hourCycle)
            .joined(separator: " · "))
    }

    /// What's left as its phrases: the words to go, then when the next of them counts. Each keeps the pack's marks
    /// ("Lv\u{00A0}15まで あと9語"), for a view that wraps between phrases and never inside one (the Tomo screen).
    public static func whatsLeftParts(_ left: TomoProgress.Left, level: Int, last: Bool, when: Bool = true,
                                      _ ui: LearnerPack, hourCycle: Locale.HourCycle = Locale.current.hourCycle) -> [String] {
        let next = "\(level + 1)"
        guard left.words > 0 else { return [ui(last ? "left.lastDone" : "left.done", ["next": next])] }
        let n = "\(left.words)", one = left.words == 1
        let words = last ? ui(one ? "left.last.one" : "left.last", ["n": n])
            : ui(one ? "left.one" : "left.many", ["n": n, "next": next])
        guard when else { return [words] }
        return [words, left.nextAt.map { nextText($0, ui, hourCycle) } ?? ui("left.ready")]
    }

    /// When the level's next word counts: "next one at 6:59 PM" today, and "next one tomorrow" without the time, so
    /// the line fits its one row (#211). A word counts within a day of its last answer (half of a 47 h wait at most)
    /// or with the next day's new words, so another day is tomorrow; a later one (only in made-up data) gets its date.
    private static func nextText(_ at: Date, _ ui: LearnerPack, _ hourCycle: Locale.HourCycle) -> String {
        Calendar.current.isDateInTomorrow(wallClock(at)) ? ui("left.next.tomorrow")
            : timeText("left.next", until: at, ui, hourCycle: hourCycle, marked: true)
    }

    /// A resting Tomo's two lines give one time when they're one event: what's left to grow drops its time when its
    /// next word counts when Tomo's back anyway. When that's later (Tomo comes back to a word that won't move the bar:
    /// one of an earlier level, or one it knows), the line says its time is the next of those words' ("next one at
    /// 2:45 PM"), so the header's two times never read as two answers to "when's Tomo back" (#197). Both are
    /// `tomoTime`'s, so they're written alike. Checked by `restLinesSelfTest`.
    public static func restLines(back: Date?, _ left: TomoProgress.Left, level: Int, last: Bool,
                                 _ ui: LearnerPack) -> (back: String, left: String) {
        let rest = restParts(back: back, left, level: level, last: last, ui)
        return (TomoLineBreaks.spoken(rest.back), TomoLineBreaks.spoken(rest.left.joined(separator: " · ")))
    }

    /// `restLines` with the pack's marks kept, what's left as its phrases (`whatsLeftParts`).
    static func restParts(back: Date?, _ left: TomoProgress.Left, level: Int, last: Bool,
                          _ ui: LearnerPack) -> (back: String, left: [String]) {
        let same = left.nextAt.map { abs($0.timeIntervalSince(back ?? .distantPast)) < 60 } ?? true
        return (timeText("rest.back", until: back, ui, marked: true),
                whatsLeftParts(left, level: level, last: last, when: !same, ui))
    }

    /// The resting header's times in every ui pack, and the iPhone header's room for what's left (TOMO_SELFTEST and
    /// `swift test`, via `TomoGlance.selfTest`).
    public static func restLinesSelfTest(_ check: (Bool, String) -> Void) {
        // On the wall clock (which `tomoTime` writes), whatever the time of day the check runs: 10:58 PM today, a
        // minute later, and 9:15 AM tomorrow.
        let back = wallDate(hour: 22, minute: 58), later = back.addingTimeInterval(24 * 60)
        let tomorrow = wallDate(hour: 9, minute: 15, days: 1)
        for ui in TomoLanguages.shared.learners {
            let one = restLines(back: back, .init(words: 9, nextAt: back.addingTimeInterval(20)), level: 62, last: false, ui)
            let two = restLines(back: back, .init(words: 9, nextAt: later), level: 62, last: false, ui)
            let next = restLines(back: back, .init(words: 9, nextAt: tomorrow), level: 62, last: false, ui)
            check(one.back == timeText("rest.back", until: back, ui) && one.back.contains(tomoTime(back, ui))
                  && one.left == TomoLineBreaks.spoken(ui("left.many", ["n": "9", "next": "63"]))
                  && two.back == one.back && two.left.contains(tomoTime(later, ui))
                  && two.left.hasSuffix(timeText("left.next", until: later, ui))
                  && ui("left.next", ["time": ""]).trimmingCharacters(in: .whitespaces).count > 1
                  && next.left == one.left + " · " + TomoLineBreaks.spoken(ui("left.next.tomorrow"))
                  && !next.left.contains(tomoTime(tomorrow, ui)),
                  "\(ui.id): resting, the header gives one time when Tomo's back as the level's next word counts "
                  + "(\"\(one.back)\", \"\(one.left)\"), says what a later one is (\"\(two.left)\"), and names the day "
                  + "alone for tomorrow's (\"\(next.left)\")")
        }
        // What's left on one line (the Mac card's goal row, the iPhone header, Settings) is its phrases joined, without
        // the pack's phrase marks, and awake it reads as resting does (#233). Some pack marks them, so this can fail.
        var shown: [String] = [], marked = false
        for ui in TomoLanguages.shared.learners {
            for left in [TomoProgress.Left(words: 9, nextAt: nil), .init(words: 9, nextAt: later), .init(words: 1, nextAt: tomorrow),
                         .init(words: 0, nextAt: nil)] {
                for (level, last) in [(62, false), (63, true)] {
                    let parts = whatsLeftParts(left, level: level, last: last, ui)
                    let line = whatsLeft(left, level: level, last: last, ui)
                    marked = marked || parts.contains(where: TomoLineBreaks.isMarked)
                    let bare = !line.contains { [TomoLineBreaks.join, TomoLineBreaks.phraseBreak, TomoLineBreaks.keep].contains($0) }
                    if line != TomoLineBreaks.spoken(parts.joined(separator: " · ")) || !bare || TomoLineBreaks.isMarked(line) {
                        shown.append("\(ui.id) \"\(line)\"")
                    }
                }
            }
            let awake = whatsLeft(.init(words: 9, nextAt: later), level: 62, last: false, ui)
            let resting = restLines(back: back, .init(words: 9, nextAt: later), level: 62, last: false, ui).left
            if awake != resting { shown.append("\(ui.id) awake \"\(awake)\", resting \"\(resting)\"") }
        }
        check(marked && shown.isEmpty,
              "what's left on one line shows none of the pack's phrase marks, in every ui pack, awake as resting: "
              + (shown.isEmpty ? "none shows" : shown.prefix(4).joined(separator: ", ")))
        // The iPhone header (TomoPhoneView), from the numbers its view draws with (TomoPhoneHeader): what's left at
        // its size, grown by Dynamic Type to the cap, between the margins on the narrowest iPhone (an SE, 375 pt),
        // less the flag and the label's gap (about 1.6 em).
        let phone = TomoPhoneHeader.leftSize * TomoPhoneHeader.textScale.upperBound
        whatsLeftFitSelfTest(check, place: "the iPhone header at its largest text", size: phone,
                             width: 375 - 2 * TomoPhoneHeader.margin - 1.6 * phone)
    }

    /// What's left fits its one line (#211): in every ui pack, on a 12- and a 24-hour clock, its longest forms (the
    /// most words any level needs, the highest level and the last one, with a time today, tomorrow, or ready now)
    /// shrink to no less than `whatsLeftMinScale` to fit `width` at `size` pt, medium, measured by SwiftUI's own text
    /// layout. The Mac card's goal row (TomoIslandSelfTest) and the iPhone header (`restLinesSelfTest`) pass theirs.
    public static func whatsLeftFitSelfTest(_ check: (Bool, String) -> Void, place: String, size: CGFloat,
                                            width: CGFloat) {
        let packs = TomoLanguages.shared.targets
        let words = packs.flatMap { $0.levels.map { TomoProgress.needed(of: $0.itemIDs.count) } }.max() ?? 10
        let top = packs.map(\.levels.count).max() ?? 1
        let times: [Date?] = [nil, wallDate(hour: 22, minute: 58), wallDate(hour: 22, minute: 58, days: 1)]
        var worst = (scale: CGFloat(1), line: "")
        for ui in TomoLanguages.shared.learners {
            for hourCycle in [Locale.HourCycle.oneToTwelve, .zeroToTwentyThree] {
                for n in [1, words] {
                    for (level, last) in [(top - 1, false), (top, true)] {
                        for at in times {
                            let line = whatsLeft(.init(words: n, nextAt: at), level: level, last: last, ui,
                                                 hourCycle: hourCycle)
                            let scale = shrinkToFit(line, size: size, width: width)
                            if scale < worst.scale { worst = (scale, line) }
                        }
                    }
                }
            }
        }
        check(worst.scale >= whatsLeftMinScale,
              "what's left fits \(place) in every language (" + String(format: "%.0f pt at %.1f pt", width, size)
              + "): the longest line shrinks to " + String(format: "%.2f", worst.scale) + " (no less than \(whatsLeftMinScale))"
              + (worst.line.isEmpty ? "" : ": \"\(worst.line)\""))
    }

    /// How far a line at `size` pt, medium (as the what's-left lines set it), has to shrink to fit `width`: 1 if it
    /// fits as it is.
    private static func shrinkToFit(_ text: String, size: CGFloat, width: CGFloat) -> CGFloat {
        let w = TomoCheck.textWidth(text, size: size, weight: .medium, scale: 2)
        return w > 0 ? min(1, width / w) : 0
    }

    /// A time on Tomo's clock that's `hour`:`minute` on the wall clock, `days` from today.
    static func wallDate(hour: Int, minute: Int, days: Int = 0) -> Date {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: days, to: Date()) ?? Date()
        let wall = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        return wall.addingTimeInterval(TomoClock.now.timeIntervalSince(Date()))
    }
}

/// The iPhone screen's header rows (TomoPhoneView) in numbers its view draws with and the check that what's left
/// fits its one line (`TomoGame.restLinesSelfTest`) measures with, so changing one changes both. The Mac's goal row
/// keeps its own (`GoalLine`).
public enum TomoPhoneHeader {
    /// Dynamic Type on the iPhone screen, capped so text grows inside its row instead of pushing the others out.
    public static let textScale: ClosedRange<CGFloat> = 0.85...1.3
    /// What's left's size at the default text size, before Dynamic Type.
    public static let leftSize: CGFloat = 13
    /// The header rows' side margins.
    public static let margin: CGFloat = 20
}

/// When Tomo's back, as its resting card says it: "Back at 10:12" (`until` on Tomo's clock). The iPhone's Lock Screen
/// card, Dynamic Island and widgets get this same line in their TomoGlance, so none of them can say another time.
@MainActor public func backText(until: Date?, _ lang: TomoLanguages) -> String {
    timeText("rest.back", until: until, lang.learner)
}

@MainActor public func timeText(_ key: String, until: Date?, _ lang: TomoLanguages) -> String {
    timeText(key, until: until, lang.learner)
}

/// "Back at 10:12" (`key`, with `{time}`), or the `key.now` variant when there's no time to give. A time on
/// another day uses the `key.later` variant if the language has one ("Back tomorrow, 4:00 AM", not "at tomorrow").
/// `onTheDay` says it as it reads once `until`'s day has come, whatever day it is now: the time alone, as today's
/// ("Back at 4:00 AM"), for a line written now and read from that day's midnight on (`TomoGlance.backOnTheDay`).
/// One line, without the pack's phrase marks; `marked` keeps them, for a view that wraps between phrases (#233).
@MainActor public func timeText(_ key: String, until: Date?, _ ui: LearnerPack,
                                hourCycle: Locale.HourCycle = Locale.current.hourCycle, marked: Bool = false,
                                onTheDay: Bool = false) -> String {
    let line: String
    if let until {
        let later = "\(key).later"
        let today = onTheDay || Calendar.current.isDateInToday(wallClock(until)) || ui.strings[later] == nil
        line = ui(today ? key : later, ["time": tomoTime(until, ui, hourCycle: hourCycle, withDay: !onTheDay)])
    } else {
        line = ui("\(key).now")
    }
    return marked ? line : TomoLineBreaks.spoken(line)
}

/// The locale every time of day Tomo shows is written in: the learner's language, on the person's own 12- or 24-hour
/// clock (the device's setting, the one its Lock Screen and menu bar clocks use), so it's "2:57 PM" or "14:57" as the
/// person chose, in English or Japanese. A locale made from the language alone would bring the language's habit
/// instead (12-hour for English), and the iPhone's Lock Screen card, which iOS draws on the device's clock, said
/// another time than the app (#192).
public func tomoClockLocale(_ language: String, hourCycle: Locale.HourCycle = Locale.current.hourCycle) -> Locale {
    var c = Locale.Components(identifier: language)
    c.hourCycle = hourCycle
    return Locale(components: c)
}

/// A time on Tomo's clock, short and for the middle of a sentence: "8:37 AM", or "tomorrow, 4:00 AM" (the time alone
/// with `withDay` false, for a line read only on that day).
@MainActor public func tomoTime(_ date: Date, _ lang: TomoLanguages) -> String { tomoTime(date, lang.learner) }

@MainActor public func tomoTime(_ date: Date, _ ui: LearnerPack,
                                hourCycle: Locale.HourCycle = Locale.current.hourCycle, withDay: Bool = true) -> String {
    let f = DateFormatter()
    f.locale = tomoClockLocale(ui.id, hourCycle: hourCycle)
    f.timeStyle = .short
    f.formattingContext = .middleOfSentence
    if withDay && !Calendar.current.isDateInToday(wallClock(date)) {
        f.dateStyle = .short; f.doesRelativeDateFormatting = true
    }
    return f.string(from: wallClock(date))
}

/// When something comes next on Tomo's clock, as short as `tomoTime` can be, for the resting island's narrow right
/// side: the time alone while it's less than a day away, since it can only be the next one ("4:00 AM", not
/// "tomorrow, 4:00 AM"); further off, the day ("10/14").
@MainActor public func tomoNextTime(_ date: Date, _ lang: TomoLanguages) -> String {
    let f = DateFormatter()
    f.locale = tomoClockLocale(lang.learner.id)
    if date.timeIntervalSince(TomoClock.now) < 86400 { f.timeStyle = .short } else { f.setLocalizedDateFormatFromTemplate("Md") }
    return f.string(from: wallClock(date))
}

/// A time on Tomo's clock (which testing can move ahead, TomoClock) on the device's clock.
@MainActor public func wallClock(_ d: Date) -> Date { d.addingTimeInterval(Date().timeIntervalSince(TomoClock.now)) }

/// A voice handed from the background lookup to the main actor (AVSpeechSynthesisVoice isn't marked Sendable;
/// it's read-only once found).
private final class VoiceBox: @unchecked Sendable {
    let voice: AVSpeechSynthesisVoice?
    init(_ voice: AVSpeechSynthesisVoice?) { self.voice = voice }
}
