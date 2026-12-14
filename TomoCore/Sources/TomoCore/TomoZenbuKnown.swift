import Foundation
import os

// MARK: - Words Tomo knows, marked Known in the learner's Zenbu account (#295)
//
// When a word with a Zenbu ID (`TargetPack.Round.zenbuId`) reaches "knows it" (TomoSRS.knows), Tomodachi marks it
// Known in the learner's Zenbu account through `/v1/sync`: `knownWord`'s `mark`, the one change its `known:mark` scope
// allows, naming the word by its headword and reading on Zenbu's card (`zenbuHeadword`, `zenbuReading`). The owner's
// rules (#295), each with a test that fails without it (TomoZenbuKnownTests):
//
// 1. **A word already Known in Zenbu is still introduced**, and its first Win (a right answer that counts) takes it
//    straight to "knows it" (`TomoProgress.knownInZenbu`, asked by `answeredRight`), so its level still fills.
// 2. **A word learned on a device that isn't linked still gets marked.** The moment it reached "knows it"
//    (`ItemRow.knowsAt`) syncs through iCloud, so a linked device marks every moment since it linked, wherever it
//    happened.
// 3. **On first link, the learner is asked** once whether to mark the words Tomo knew before (at "knows it" now, reached
//    before linking) that Zenbu doesn't have. Only a yes marks them, and words like them that arrive later (iCloud
//    bringing another device's) are marked too; "Not now" leaves them, and the question comes back only when the
//    learner asks for it (the account's rows in Settings). Until it's answered it's asked whenever there's a word to ask
//    about, after a sync and when the card shows (a relaunch too). The answer is this device's, kept for each account
//    that linked here. Words the learner set in Zenbu keep their state either way: the marks go at version 0, so one
//    Zenbu has meanwhile is a conflict, and Zenbu's state stays.
// 4. **A word that's Learning in Zenbu stays Learning.** A mark goes only for a word Zenbu doesn't have, or has as
//    Unknown since before the moment, at the version Tomodachi last read, so a change in Zenbu meanwhile (Learning
//    included) comes back as a conflict, which Tomodachi takes and never sends again.
//
// One mark per moment: once Zenbu answers it (applied, a conflict, or a refusal), the moment is settled, and the word is
// marked again only if it reaches "knows it" again (the service's rule for Tomodachi). Marks wait in a queue with their
// mutation IDs, so one sent again after a lost answer is the same change. A sync reads Zenbu's changes from the cursor
// (keeping only the words Tomodachi teaches), then sends what's owed, by the service's rules for clients: 410 reads
// everything again; 400 and 413 halve the batch, as a 500 twice running does, and a mark refused alone is held (kept,
// sent again at a later sync after the others); `unknown_entity` waits for a later sync; at most 16 requests a sync;
// anything else stops until the next one. The state is `zenbu-known.json` beside `zenbu-account.json`: the account
// signed in's cursor, states and queue (another account signing in starts its own), and each account's link here (when
// it first linked, and its answer to the first-link question), kept through switching accounts. Never logged: words,
// tokens or the learner's address; only a refusal's code.

@MainActor
public final class TomoZenbuKnown: ObservableObject {
    /// A word's state in Zenbu.
    public enum State: String, Codable, Sendable { case unknown, learning, known }

    /// The learner's answer to the first-link question.
    public enum Answer: String, Codable, Sendable {
        /// Not answered yet: asked whenever there's a word to ask about, once Zenbu has been read through.
        case notAsked
        case yes, notNow
    }

    /// An account's link on this device, kept through switching accounts (only `forget` drops it).
    public struct Link: Codable, Equatable, Sendable {
        /// When it first linked here: a moment from then on is marked by itself (rules 2 and 3).
        public var linkedAt: Date
        public var answer: Answer = .notAsked
    }

    /// A word as Zenbu has it: its version (0: never had), state, and when it moved to that state.
    public struct Entry: Codable, Equatable, Sendable {
        public var version: Int
        public var state: State
        public var changedAt: Date?
    }

    /// A mark waiting for Zenbu's answer.
    public struct Mark: Codable, Equatable, Sendable {
        /// Its mutation ID: the same each time it's sent, so Zenbu applies it once.
        public var id: String
        public var zenbuID: String
        public var baseVersion: Int
        public var headword: String
        public var reading: String
        /// The moment it's for (its `stateChangedAt`), settled once Zenbu answers. Nil: a word Tomo knew before
        /// Tomodachi kept the moment, marked on the first-link yes.
        public var knowsAt: Date?
    }

    /// What's kept for the account, in `zenbu-known.json`.
    public struct Saved: Codable, Equatable, Sendable {
        public var userID: String
        /// Each account that linked on this device, by user ID; the one signed in has one.
        public var links: [String: Link]
        /// The cursor of the last answer applied; nil: read everything.
        public var cursor: String?
        /// A read from no cursor is under way, and whether one has reached the end: the first-link question waits for it.
        public var readingAll = false
        public var readAll = false
        /// Zenbu's state of the words Tomodachi teaches, by Zenbu ID.
        public var zenbu: [String: Entry] = [:]
        /// The last moment handled for each word: a moment after it is owed.
        public var settled: [String: Date] = [:]
        public var queue: [Mark] = []

        public init(userID: String, linkedAt: Date, links: [String: Link] = [:]) {
            self.userID = userID
            self.links = links
            self.links[userID] = links[userID] ?? Link(linkedAt: linkedAt)
        }

        /// The account signed in's link: when it first linked here, and its answer.
        public var linkedAt: Date { links[userID]?.linkedAt ?? .distantPast }
        public var answer: Answer {
            get { links[userID]?.answer ?? .notAsked }
            set { links[userID, default: Link(linkedAt: .distantPast)].answer = newValue }
        }
    }

    /// One of Tomo's words with a Zenbu ID, as Tomo knows it now.
    public struct Word: Equatable, Sendable {
        public var zenbuID: String
        public var headword: String
        public var reading: String
        public var stage: Int
        public var knowsAt: Date?

        public init(zenbuID: String, headword: String, reading: String, stage: Int, knowsAt: Date?) {
            self.zenbuID = zenbuID
            self.headword = headword
            self.reading = reading
            self.stage = stage
            self.knowsAt = knowsAt
        }
    }

    /// Sends one sync request with a fresh access token, and returns the answer (TomoZenbuAccount's).
    public typealias Send = @MainActor (TomoZenbuAPI.SyncRequest) async throws -> TomoZenbuAPI.SyncAnswer

    /// Changes read per request (the service's most), marks sent per request (its most), and requests per sync (its
    /// most: account-clients.md). A read cut short by the cap carries on from the saved cursor at the next sync.
    nonisolated static let limit = 500
    nonisolated static let batch = 50
    nonisolated static let maxRequests = 16

    @Published public private(set) var saved: Saved?
    /// The first-link question, with how many words it's about; nil while it isn't asked.
    @Published public private(set) var asking: Int?
    /// Tomo's words now: the store in the account's data folder by default; the tests give their own.
    public var words: () -> [Word]
    /// The wait before sending a request again after a 500 (the tests' is none).
    var pause: @MainActor () async -> Void = { try? await Task.sleep(nanoseconds: 2_000_000_000) }

    private let directory: URL
    private let now: () -> Date
    private static let log = Logger(subsystem: "com.zenbujapanese.tomo", category: "zenbu")

    public init(directory: URL, now: @escaping () -> Date = Date.init) {
        self.directory = directory
        self.now = now
        words = { Self.tomosWords(in: directory) }
        saved = Self.load(from: directory)
    }

    // MARK: The account

    /// An account signed in, or synced: the same one keeps its state; another starts its own cursor, states and queue,
    /// with its link here as it was (linked now, if it never linked here).
    public func start(user: String) {
        guard saved?.userID != user else { return }
        saved = Saved(userID: user, linkedAt: now(), links: saved?.links ?? [:])
        asking = nil
        save()
    }

    /// The account was deleted (#313): nothing of it stays. Its link and answer go, and if it's the account synced, its
    /// cursor, Zenbu's words, what's settled and the marks waiting too; other accounts keep their links.
    public func deleted(user: String) {
        guard var s = saved else { return }
        s.links[user] = nil
        if s.userID == user {
            asking = nil
            guard !s.links.isEmpty else {
                saved = nil
                try? FileManager.default.removeItem(at: Self.file(in: directory))
                return
            }
            s = Saved(userID: "", linkedAt: .distantPast, links: s.links)
            s.links[""] = nil
        }
        saved = s
        save()
    }

    /// Whether Zenbu has the word as Known, for the account signed in (rule 1).
    public func isKnown(_ zenbuID: String, user: String?) -> Bool {
        guard let user, let saved, saved.userID == user else { return false }
        return saved.zenbu[zenbuID]?.state == .known
    }

    /// Whether a sync would send something: a mark waiting, or a moment not handled yet.
    public func owes(user: String) -> Bool {
        guard let saved, saved.userID == user else { return false }
        if !saved.queue.isEmpty { return true }
        let words = words()
        return !Self.owed(words, in: saved).isEmpty || (saved.answer == .yes && !Self.earlier(words, in: saved).isEmpty)
    }

    // MARK: Syncing

    /// One sync for `user`: Zenbu's changes from the cursor, then the marks owed, until there's nothing more (or the
    /// request cap). Throws what `send` throws, and stops: the account reads a 402 and the session ending, and the
    /// queue and cursor wait for the next sync. Throws CancellationError if another account signed in meanwhile.
    public func sync(user: String, send: Send) async throws {
        start(user: user)
        var batch = Self.batch, more = true, lookedForOwed = false, holding = false, failedOnce = false
        for _ in 0..<Self.maxRequests {
            guard var s = saved, s.userID == user else { throw CancellationError() }
            let marks = holding ? [] : Array(s.queue.prefix(batch))
            if !more && marks.isEmpty {
                if lookedForOwed || holding { break }
                lookedForOwed = true
                enqueueOwed()
                continue
            }
            if s.cursor == nil, !s.readingAll {
                s.readingAll = true
                saved = s
                save()
            }
            let request = TomoZenbuAPI.SyncRequest(cursor: s.cursor, limit: Self.limit,
                                                   mutations: marks.isEmpty ? nil : marks.map(\.mutation))
            let answer: TomoZenbuAPI.SyncAnswer
            do {
                answer = try await send(request)
            } catch TomoZenbuAPI.Failure.refused(410, "invalid_cursor") where request.cursor != nil {
                // The cursor is past what Zenbu holds: read everything again, and send the marks with it.
                guard saved?.userID == user else { throw CancellationError() }
                saved?.cursor = nil
                saved?.readAll = false
                saved?.readingAll = false
                save()
                more = true
                continue
            } catch TomoZenbuAPI.Failure.refused(let status, let code)
                        where (status == 400 || status == 413 || status == 500) && !marks.isEmpty {
                // Too much at once, or a mark Zenbu can't read: halve (a 500 is sent once more first, as it may have
                // applied). A mark refused alone is held: kept, behind the others, for a later sync (account-clients.md).
                guard saved?.userID == user else { throw CancellationError() }
                if status == 500, !failedOnce {
                    failedOnce = true
                    await pause()
                    continue
                }
                failedOnce = false
                if marks.count > 1 {
                    batch = max(1, marks.count / 2)
                    continue
                }
                Self.log.error("Zenbu refused a Known mark alone: \(code, privacy: .public)")
                hold(marks[0])
                break
            }
            failedOnce = false
            guard saved?.userID == user else { throw CancellationError() }
            if apply(answer, sent: marks) { holding = true }
            more = answer.hasMore
            save()
        }
        askIfReady(user: user)
    }

    /// Applies an answer: each mark's result, then Zenbu's changes (a word with a mark still waiting keeps this
    /// device's copy until its result), then the cursor. True when the marks left wait for the next sync: Zenbu
    /// doesn't know `knownWord` yet, or answered none of them.
    private func apply(_ answer: TomoZenbuAPI.SyncAnswer, sent: [Mark]) -> Bool {
        guard var s = saved else { return true }
        var later = false
        let byID = Dictionary(sent.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var done: [Mark] = []
        for result in answer.results {
            guard let mark = byID[result.id] else { continue }
            switch result.status {
            case "applied":
                let had = s.zenbu[mark.zenbuID]
                s.zenbu[mark.zenbuID] = Entry(version: result.version ?? had?.version ?? mark.baseVersion, state: .known,
                                              changedAt: had?.state == .known ? had?.changedAt : mark.knowsAt)
                done.append(mark)
            case "conflict":
                // Zenbu's state since wins, and the mark isn't sent again (rules 3 and 4).
                if let current = result.current, let entry = current.entry { s.zenbu[mark.zenbuID] = entry }
                done.append(mark)
            case "rejected" where result.error?.code == "unknown_entity":
                later = true                                // a service that doesn't know knownWord yet: later
            default:
                Self.log.error("Zenbu refused a Known mark: \(result.error?.code ?? result.status, privacy: .public)")
                done.append(mark)
            }
        }
        for mark in done {
            s.queue.removeAll { $0.id == mark.id }
            // A word with no moment kept settles at the earliest one, so the first-link yes never sends it again.
            let at = mark.knowsAt ?? .distantPast
            s.settled[mark.zenbuID] = max(s.settled[mark.zenbuID] ?? at, at)
        }
        let waiting = Set(s.queue.map(\.zenbuID)), taught = Self.vocabulary
        for change in answer.changes {
            guard let id = change.entityId, let entry = change.entry, taught.contains(id), !waiting.contains(id) else {
                continue
            }
            s.zenbu[id] = entry
        }
        s.cursor = answer.cursor
        if !answer.hasMore, s.readingAll {
            s.readingAll = false
            s.readAll = true
        }
        saved = s
        return !sent.isEmpty && (later || done.isEmpty)
    }

    /// A mark refused alone: kept, with its mutation ID, behind the others, so they go first at the next sync.
    private func hold(_ mark: Mark) {
        guard var s = saved, let i = s.queue.firstIndex(where: { $0.id == mark.id }) else { return }
        s.queue.append(s.queue.remove(at: i))
        saved = s
        save()
    }

    /// Queues a mark for each moment owed, and settles the ones Zenbu needs none for (Known, Learning, or cleared since).
    /// After the first-link yes, the words like the ones it was about that arrived since (iCloud bringing another
    /// device's) are marked too, at version 0.
    private func enqueueOwed() {
        guard var s = saved else { return }
        let words = words()
        for (word, decision) in Self.owed(words, in: s) {
            switch decision {
            case .mark(let base): s.queue.append(Self.mark(word, base: base))
            case .settle: s.settled[word.zenbuID] = word.knowsAt
            }
        }
        if s.answer == .yes { s.queue += Self.earlier(words, in: s).map { Self.mark($0, base: 0) } }
        saved = s
        save()
    }

    // MARK: The rules

    /// What a moment needs, from Zenbu's state of the word.
    public enum Decision: Equatable, Sendable {
        case mark(base: Int)
        case settle
    }

    /// A moment `at`, against what Zenbu has: a word it doesn't have is marked (at version 0); one Known or Learning is
    /// left as it is (rule 4); one Unknown is marked only if it went back to Unknown before the moment, at its version.
    /// An Unknown with no time (`stateChangedAt` null: before the service kept it) went back before any moment.
    public nonisolated static func decide(_ at: Date, _ entry: Entry?) -> Decision {
        guard let entry, entry.version > 0 else { return .mark(base: 0) }
        switch entry.state {
        case .known, .learning: return .settle
        case .unknown:
            guard entry.changedAt ?? .distantPast < at else { return .settle }
            return .mark(base: entry.version)
        }
    }

    /// The moments owed: words at "knows it" now that reached it since linking (rule 2: on any device), after the last
    /// moment settled, with no mark waiting.
    public nonisolated static func owed(_ words: [Word], in s: Saved) -> [(Word, Decision)] {
        let waiting = Set(s.queue.map(\.zenbuID))
        return words.compactMap { word in
            guard word.stage >= TomoSRS.knows, let at = word.knowsAt, at >= s.linkedAt,
                  at > s.settled[word.zenbuID] ?? .distantPast, !waiting.contains(word.zenbuID) else { return nil }
            return (word, decide(at, s.zenbu[word.zenbuID]))
        }
    }

    /// The words the first-link question is about (rule 3): at "knows it" now, reached before linking (or before
    /// Tomodachi kept the moment), that Zenbu has never had, with no mark waiting and the moment not handled yet.
    public nonisolated static func earlier(_ words: [Word], in s: Saved) -> [Word] {
        let waiting = Set(s.queue.map(\.zenbuID))
        return words.filter { word in
            let at = word.knowsAt ?? .distantPast
            return word.stage >= TomoSRS.knows && at < s.linkedAt && s.settled[word.zenbuID].map({ $0 < at }) ?? true
                && (s.zenbu[word.zenbuID]?.version ?? 0) == 0 && !waiting.contains(word.zenbuID)
        }
    }

    nonisolated static func mark(_ word: Word, base: Int) -> Mark {
        Mark(id: UUID().uuidString, zenbuID: word.zenbuID, baseVersion: base, headword: word.headword,
             reading: word.reading, knowsAt: word.knowsAt)
    }

    // MARK: The first-link question (rule 3)

    /// Until the learner answers, once Zenbu has been read through for `user`, the question is asked while Tomo knew
    /// words Zenbu doesn't have; with none yet, it waits (iCloud may bring them), and nothing is kept. After a sync, and
    /// when the card shows (`TomoZenbuAccount.settingsAppeared`), so a relaunch asks again.
    func askIfReady(user: String) {
        guard let s = saved, s.userID == user, s.answer == .notAsked, s.readAll else { return }
        let count = Self.earlier(words(), in: s).count
        asking = count > 0 ? count : nil
    }

    /// Yes: a mark for each of those words, at version 0, so a word the learner set in Zenbu meanwhile keeps its state.
    /// The account syncs next.
    public func markEarlier() {
        guard var s = saved else { return }
        s.queue += Self.earlier(words(), in: s).map { Self.mark($0, base: 0) }
        s.answer = .yes
        saved = s
        asking = nil
        save()
    }

    /// Not now (or the sheet closed): nothing is marked, and the question doesn't come back by itself.
    public func notNow() {
        guard saved != nil else { return }
        saved?.answer = .notNow
        asking = nil
        save()
    }

    /// Whether the account's rows offer the question again: after "Not now", for the account signed in.
    public func canAskAgain(user: String?) -> Bool {
        user != nil && saved?.userID == user && saved?.answer == .notNow
    }

    /// The learner asked for the question again: it's unanswered again, and shows if there's still a word to ask about
    /// (or once there is).
    public func askAgain() {
        guard let s = saved, s.answer == .notNow else { return }
        saved?.answer = .notAsked
        save()
        askIfReady(user: s.userID)
    }

    #if DEBUG
    /// TOMO_ZENBU_OPEN=known: the question, as after a first read of an account with none of Tomo's words.
    func openForScreenshot(user: String) {
        start(user: user)
        saved?.readAll = true
        saved?.answer = .notAsked
        askIfReady(user: user)
    }
    #endif

    // MARK: Tomo's words

    /// Every Zenbu ID the language Zenbu teaches has: the only words whose Zenbu state is kept.
    static let vocabulary: Set<String> = {
        guard let pack = TomoLanguages.shared.targets.first(where: { $0.id == TomoZenbuAccount.language }) else { return [] }
        return Set(pack.levels.flatMap { $0.rounds ?? [] }.compactMap(\.zenbuId))
    }()

    /// Tomo's words with a Zenbu ID, from the store in `directory`: the Japanese Tomo of each interface language there
    /// is, merged as iCloud merges them (usually one: a Tomo moves with its interface, TomoStore.move).
    static func tomosWords(in directory: URL) -> [Word] {
        let lang = TomoLanguages.shared
        guard let pack = lang.targets.first(where: { $0.id == TomoZenbuAccount.language }) else { return [] }
        var items: [String: TomoStore.ItemRow] = [:]
        for learner in lang.learners.map(\.id) where TomoLanguages.allows(learner: learner, target: pack.id) {
            guard let store = TomoStore(learner: learner, target: pack.id, directory: directory) else { continue }
            for (id, row) in store.loadItems() { items[id] = TomoSync.mergeItem(local: items[id], remote: row) }
        }
        return words(pack: pack, items: items)
    }

    /// The pack's words Tomo has met, one per Zenbu ID: rounds that share one (a word taught twice) count as one, at
    /// the higher stage, and since the earliest moment among the rounds at "knows it" now: the word has known it since
    /// then, so a second round reaching it later is no new moment. One of them there with no moment (from before
    /// Tomodachi kept it) leaves the word with none: an earlier word, asked about (rule 3), never marked by itself.
    nonisolated static func words(pack: TargetPack, items: [String: TomoStore.ItemRow]) -> [Word] {
        var byID: [String: Word] = [:], undated: Set<String> = []
        for round in pack.levels.flatMap({ $0.rounds ?? [] }) {
            guard let id = round.zenbuId, let headword = round.zenbuHeadword, let item = items[round.id] else { continue }
            var word = byID[id] ?? Word(zenbuID: id, headword: headword, reading: round.zenbuReading ?? "", stage: 0,
                                        knowsAt: nil)
            word.stage = max(word.stage, item.stage)
            if item.stage >= TomoSRS.knows {
                if item.knowsAt == nil { undated.insert(id) }
                word.knowsAt = [word.knowsAt, item.knowsAt].compactMap { $0 }.min()
            }
            byID[id] = word
        }
        for id in undated { byID[id]?.knowsAt = nil }
        return byID.values.sorted { $0.zenbuID < $1.zenbuID }
    }

    // MARK: The file

    static func file(in directory: URL) -> URL { directory.appendingPathComponent("zenbu-known.json") }

    /// Dates as Date holds them, as zenbu-account.json keeps them.
    static func load(from directory: URL) -> Saved? {
        guard let data = try? Data(contentsOf: file(in: directory)) else { return nil }
        return try? JSONDecoder().decode(Saved.self, from: data)
    }

    private func save() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let saved, let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: Self.file(in: directory), options: .atomic)
    }
}

// MARK: - `/v1/sync`: what Tomodachi sends and reads

extension TomoZenbuAPI {
    /// A sync request (the service's `SyncRequest`): no cursor reads everything; no mutations sends nothing.
    public struct SyncRequest: Encodable, Equatable, Sendable {
        public var cursor: String?
        public var limit: Int
        public var mutations: [Mutation]?
    }

    /// A `knownWord` `mark`: the only change Tomodachi sends.
    public struct Mutation: Codable, Equatable, Sendable {
        public struct Fields: Codable, Equatable, Sendable {
            public var headword: String
            public var reading: String
            public var stateChangedAt: String?
        }
        public var id: String
        public var entity = "knownWord"
        public var operation = "mark"
        public var entityId: String
        public var baseVersion: Int
        public var fields: Fields
    }

    /// The answer: each mutation's result, the changes since the cursor, the next cursor, and whether more wait.
    public struct SyncAnswer: Decodable, Sendable {
        public var results: [Result]
        public var changes: [Change]
        public var cursor: String
        public var hasMore: Bool
    }

    /// `applied` (at `version`), `conflict` (with `current`), or `rejected` (with `error.code`).
    public struct Result: Decodable, Sendable {
        public struct Problem: Decodable, Sendable { public var code: String }
        public var id: String
        public var status: String
        public var version: Int?
        public var current: Change?
        public var error: Problem?
    }

    /// An entity as it is now. Only a `knownWord`'s `put` is read (`entry`); the rest (lists, which Tomodachi's
    /// `lists:read` brings too, or a kanji's state) is let go.
    public struct Change: Decodable, Sendable {
        public var entity: String
        public var entityId: String?
        public var operation: String
        public var version: Int?
        /// The word's state in Zenbu, for a `knownWord` named by a Language Reference ID.
        public var entry: TomoZenbuKnown.Entry?

        private enum Keys: String, CodingKey { case entity, entityId, operation, version, data }
        private struct Word: Decodable {
            var state: TomoZenbuKnown.State?
            var known: Bool?
            var stateChangedAt: String?
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            entity = try c.decode(String.self, forKey: .entity)
            entityId = try c.decodeIfPresent(String.self, forKey: .entityId)
            operation = try c.decode(String.self, forKey: .operation)
            version = try c.decodeIfPresent(Int.self, forKey: .version)
            guard entity == "knownWord", operation == "put", let id = entityId, TomoZenbuIDs.isWellFormed(id),
                  let version, let word = try? c.decode(Word.self, forKey: .data) else { return }
            // `state` from a service that knows Learning; `known` alone from one before it.
            guard let state = word.state ?? word.known.map({ $0 ? .known : .unknown }) else { return }
            entry = .init(version: version, state: state, changedAt: word.stateChangedAt.flatMap(TomoZenbuAPI.date))
        }
    }

    /// Sends one sync request, and reads its answer.
    public func sync(access token: String, _ request: SyncRequest) async throws -> SyncAnswer {
        let (data, _) = try await send("POST", "/v1/sync", body: request, bearer: token)
        guard let answer = try? JSONDecoder().decode(SyncAnswer.self, from: data) else { throw Failure.unreadable }
        return answer
    }

    /// An ISO 8601 time from the service, with or without its fraction of a second.
    nonisolated static func date(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter(), fraction = ISO8601DateFormatter()
        fraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return plain.date(from: text) ?? fraction.date(from: text)
    }

    /// A time for the service: ISO 8601 in UTC, to the second.
    nonisolated static func text(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }
}

extension TomoZenbuKnown.Mark {
    /// The mark as Zenbu reads it.
    var mutation: TomoZenbuAPI.Mutation {
        .init(id: id, entityId: zenbuID, baseVersion: baseVersion,
              fields: .init(headword: headword, reading: reading, stateChangedAt: knowsAt.map(TomoZenbuAPI.text)))
    }
}
