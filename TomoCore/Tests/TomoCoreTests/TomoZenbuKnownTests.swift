import XCTest
@testable import TomoCore

// MARK: - Words Tomo knows, marked Known in Zenbu, against recorded answers (#295)
//
// Whole syncs played against the stand-in service (TomoZenbuStandIn): its Known-words journal, or the service's answers
// recorded in the shapes zenbujapanese-monorepo's docs/api/account-api.md gives. Each of the owner's four rules has a
// test that fails without it (named for the rule), and each reads back what was sent. The rules without a service are
// the self-test's (TomoZenbuKnownCheck.swift).

final class TomoZenbuKnownTests: TomoCheckCase {
    typealias Answer = TomoZenbuStandIn.Answer
    typealias Word = TomoZenbuKnown.Word
    private let sync = "POST /v1/sync"
    private let user = "stand-in-learner@example.com"
    private var folder: URL!
    private var linked = Date()
    /// Japanese words with Zenbu IDs, one per ID: changes for any other word are let go.
    private static let words: [TargetPack.Round] = {
        let pack = TomoLanguages.shared.targets.first { $0.id == "ja" }!
        var seen = Set<String>()
        return pack.levels.flatMap { $0.rounds ?? [] }.filter { r in r.zenbuId.map { seen.insert($0).inserted } ?? false }
    }()

    func testRules() { expect(TomoZenbuKnown.selfTest) }

    // MARK: Marks

    /// A word that reaches "knows it" after linking is marked at version 0, named by its headword and reading, at the
    /// moment; Zenbu applies it, and it's never sent again.
    func testAWordTomoKnowsIsMarkedKnownOnce() async throws {
        let account = signedIn()
        let word = self.word(0, at: linked.addingTimeInterval(60))
        account.known.words = { [word] }
        await account.syncNow()

        let marks = sentMarks()
        XCTAssertEqual(marks.count, 1)
        XCTAssertEqual(marks.first?["entity"] as? String, "knownWord")
        XCTAssertEqual(marks.first?["operation"] as? String, "mark")
        XCTAssertEqual(marks.first?["entityId"] as? String, word.zenbuID)
        XCTAssertEqual(marks.first?["baseVersion"] as? Int, 0)
        XCTAssertEqual(marks.first?["fields"] as? NSDictionary,
                       ["headword": word.headword, "reading": word.reading, "stateChangedAt": TomoZenbuAPI.text(word.knowsAt!)])
        XCTAssertEqual(TomoZenbuStandIn.word(word.zenbuID)?.state, "known")
        XCTAssertEqual(account.known.saved?.queue, [])
        XCTAssertEqual(account.known.saved?.zenbu[word.zenbuID]?.state, .known)
        XCTAssertNotNil(account.saved.sync?.synced)

        await account.syncNow()
        XCTAssertEqual(sentMarks().count, 1, "a moment Zenbu answered is never sent again")
    }

    /// The request is the service's: every change from the start (no cursor), 500 at a time, then from the cursor it gave.
    func testASyncReadsFromTheCursorItWasGiven() async throws {
        let account = signedIn()
        await account.syncNow()
        await account.syncNow()
        let bodies = TomoZenbuStandIn.requests.filter { $0.route == sync }.map(\.json)
        XCTAssertEqual(bodies.count, 2)
        XCTAssertEqual(bodies.first as NSDictionary?, ["limit": 500])
        XCTAssertEqual(bodies.last as NSDictionary?, ["limit": 500, "cursor": "stand-in-cursor-0"])
    }

    /// Changes come a page at a time: Tomodachi reads to the end, keeping only its own words, before it sends a mark.
    func testChangesAreReadToTheEndBeforeAnythingIsSent() async throws {
        let account = signedIn()
        let learning = Self.words[0].zenbuId!, known = Self.words[1].zenbuId!
        TomoZenbuStandIn.record(sync,
            Answer(200, #"{"results":[],"changes":[\#(change(learning, "learning", 2)),"#
                   + #"{"entity":"list","entityId":"l1","operation":"put","version":1,"data":{"name":"x"}}],"#
                   + #""cursor":"c1","hasMore":true}"#),
            Answer(200, #"{"results":[],"changes":[\#(change(known, "known", 1)),"#
                   + #"\#(change("kanji:" + known, "known", 1)),\#(change("ffffffffffffffffffffffffffffffff", "known", 1))],"#
                   + #""cursor":"stand-in-cursor-0","hasMore":false}"#))
        account.known.words = { [self.word(2, at: self.linked.addingTimeInterval(60))] }
        await account.syncNow()

        let bodies = TomoZenbuStandIn.requests.filter { $0.route == sync }.map(\.json)
        XCTAssertEqual(bodies.count, 3)
        XCTAssertNil(bodies[0]["mutations"])
        XCTAssertEqual(bodies[1]["cursor"] as? String, "c1")
        XCTAssertNil(bodies[1]["mutations"], "no mark before the last page")
        XCTAssertEqual(bodies[2]["cursor"] as? String, "stand-in-cursor-0")
        XCTAssertEqual((bodies[2]["mutations"] as? [[String: Any]])?.count, 1)
        let zenbu = try XCTUnwrap(account.known.saved?.zenbu)
        XCTAssertEqual(zenbu[learning], .init(version: 2, state: .learning, changedAt: TomoZenbuAPI.date("2026-12-01T00:00:00Z")))
        XCTAssertEqual(zenbu[known]?.state, .known)
        XCTAssertEqual(Set(zenbu.keys).count, 3, "kanji, lists and words Tomo doesn't teach are let go")
        XCTAssertTrue(account.known.saved?.readAll == true)
    }

    // MARK: The owner's rules

    /// Rule 1: a word Known in Zenbu is still introduced, and its first Win takes it to "knows it". Through the hooks
    /// `launched` installs (`wireProgress`), the app's own: Tomo's progress asks the account, and a word reaching
    /// "knows it" syncs.
    func testRule1AWordKnownInZenbuIsStillIntroducedAndOneRightAnswerKnowsIt() async throws {
        let account = signedIn()
        let known = Self.words[0], other = Self.words[1]
        TomoZenbuStandIn.setWord(known.zenbuId!, .init(state: "known", version: 3, stateChangedAt: "2026-12-01T00:00:00Z"))
        await account.syncNow()
        XCTAssertTrue(account.known.isKnown(known.zenbuId!, user: user))

        account.wireProgress()
        let progress = TomoProgress(pack: Self.pack, learner: "en", directory: folder)
        XCTAssertTrue(progress.answeredRight(known.id, mode: "picture", wrongTries: 0, hint: false), "introduced as any word")
        XCTAssertEqual(progress.items[known.id]?.stage, TomoSRS.knows, "one right answer: knows it")
        XCTAssertNotNil(progress.items[known.id]?.knowsAt)
        try await waitFor(syncs: 2, "reaching knows it syncs")
        progress.answeredRight(other.id, mode: "picture", wrongTries: 0, hint: false)
        XCTAssertEqual(progress.items[other.id]?.stage, 1, "a word Zenbu doesn't have as Known climbs as before")

        await account.syncNow()
        XCTAssertEqual(sentMarks().count, 0, "a word Known in Zenbu needs no mark")
    }

    /// Launching wires Tomo's progress to this account, and only in a build with a service: rule 1 asks it, and a word
    /// reaching "knows it" syncs it.
    func testLaunchingWiresTomosProgressToTheAccount() async throws {
        let account = signedIn()
        let known = Self.words[0]
        TomoZenbuStandIn.setWord(known.zenbuId!, .init(state: "known", version: 3, stateChangedAt: "2026-12-01T00:00:00Z"))
        await account.syncNow()
        TomoProgress.knownInZenbu = nil
        TomoProgress.reachedKnowsIt = nil

        XCTAssertNil(TomoZenbuAccount.launched(account, hasService: false))
        XCTAssertNil(TomoProgress.knownInZenbu, "no service: nothing wired")
        XCTAssertNil(TomoProgress.reachedKnowsIt)

        await TomoZenbuAccount.launched(account, hasService: true)?.value
        let knownInZenbu = try XCTUnwrap(TomoProgress.knownInZenbu, "rule 1 asks the account")
        XCTAssertTrue(knownInZenbu(known.zenbuId!), "this account's Known word")
        XCTAssertFalse(knownInZenbu(Self.words[1].zenbuId!))
        let reached = try XCTUnwrap(TomoProgress.reachedKnowsIt, "a word reaching knows it tells the account")
        let before = TomoZenbuStandIn.requests.filter { $0.route == sync }.count
        account.known.words = { [self.word(1, at: self.linked.addingTimeInterval(60))] }
        reached()
        try await waitFor(syncs: before + 1, "the account's sync")
        try await waitFor(marks: 1)
        XCTAssertEqual(sentMarks().first?["entityId"] as? String, Self.words[1].zenbuId)
    }

    /// Rule 1 takes any Win, as Tomodachi counts one: after a wrong try or the hint too. Practice (a right answer that
    /// doesn't count) moves nothing, as for any word.
    func testRule1TakesAnyWin() async throws {
        let known = Self.words[0], also = Self.words[1], practised = Self.words[2]
        var inZenbu = false
        TomoProgress.knownInZenbu = { _ in inZenbu }
        let progress = TomoProgress(pack: Self.pack, learner: "en", directory: folder)
        progress.answeredRight(practised.id, mode: "picture", wrongTries: 0, hint: false)
        inZenbu = true
        progress.answeredRight(known.id, mode: "picture", wrongTries: 1, hint: false)
        progress.answeredRight(also.id, mode: "picture", wrongTries: 0, hint: true)
        XCTAssertEqual(progress.items[known.id]?.stage, TomoSRS.knows, "a Win after a wrong try")
        XCTAssertEqual(progress.items[also.id]?.stage, TomoSRS.knows, "a Win after the hint")
        XCTAssertFalse(progress.answeredRight(practised.id, mode: "picture", wrongTries: 0, hint: false))
        XCTAssertEqual(progress.items[practised.id]?.stage, 1, "practice isn't a Win")
    }

    /// Rule 2: a word that reached "knows it" on a device that isn't linked arrives through iCloud, moment and all, and
    /// the linked device marks it.
    func testRule2AWordLearnedOnAnotherDeviceIsMarked() async throws {
        let account = signedIn()
        await account.syncNow()                                    // linked here
        let round = Self.words[0], moment = Date().addingTimeInterval(1)
        let elsewhere = TomoStore.ItemRow(id: round.id, stage: TomoSRS.knows, due: nil, introduced: linked,
                                          answered: moment, right: 5, wrong: 0, knowsAt: moment)
        // This device's copy was answered later, by a build that kept no moment: the moment still comes through.
        let here = TomoStore.ItemRow(id: round.id, stage: TomoSRS.knows, due: nil, introduced: linked,
                                     answered: moment.addingTimeInterval(5), right: 6, wrong: 0)
        let store = try XCTUnwrap(TomoStore(learner: "en", target: "ja", directory: folder))
        store.syncWriteItem(here)
        let (before, merged) = TomoSync.mergeWord(elsewhere, into: store)     // as iCloud merges it in
        XCTAssertEqual(merged.knowsAt, moment)
        XCTAssertNotNil(store.loadItems()[round.id]?.knowsAt, "saved")
        XCTAssertTrue(TomoSync.bringsKnowsIt(before: before, merged: merged), "arriving, it syncs")
        await account.syncNow()

        let marks = sentMarks()
        XCTAssertEqual(marks.map { $0["entityId"] as? String }, [round.zenbuId])
        XCTAssertEqual((marks.first?["fields"] as? [String: Any])?["headword"] as? String, round.zenbuHeadword)
    }

    /// Rule 3: on first link, Tomodachi asks once about the words Tomo knew; a yes marks them at version 0, so a word
    /// the learner set in Zenbu meanwhile keeps its own state.
    func testRule3TheFirstLinkAsksAndAYesMarksTheWordsTomoKnew() async throws {
        let account = signedIn()
        let before = linked.addingTimeInterval(-86400)
        let words = [word(0, at: before), word(1, at: nil), word(2, at: before), word(3, at: before)]
        TomoZenbuStandIn.setWord(words[2].zenbuID, .init(state: "learning", version: 1))
        TomoZenbuStandIn.setWord(words[3].zenbuID, .init(state: "known", version: 4))
        account.known.words = { words }
        await account.syncNow()
        XCTAssertEqual(account.known.asking, 2, "the words Zenbu doesn't have")
        XCTAssertEqual(sentMarks().count, 0, "nothing marked before the learner says yes")

        TomoZenbuStandIn.setWord(words[1].zenbuID, .init(state: "unknown", version: 2))   // set in Zenbu meanwhile
        await account.markEarlier()
        XCTAssertNil(account.known.asking)
        XCTAssertEqual(account.known.saved?.answer, .yes)
        XCTAssertEqual(account.moment.kind, .marked)
        let marks = sentMarks()
        XCTAssertEqual(Set(marks.compactMap { $0["entityId"] as? String }), [words[0].zenbuID, words[1].zenbuID])
        XCTAssertTrue(marks.allSatisfy { $0["baseVersion"] as? Int == 0 })
        let noMoment = marks.first { $0["entityId"] as? String == words[1].zenbuID }?["fields"] as? [String: Any]
        XCTAssertNotNil(noMoment)
        XCTAssertNil(noMoment?["stateChangedAt"], "a word with no moment kept sends none")
        XCTAssertEqual(TomoZenbuStandIn.word(words[0].zenbuID)?.state, "known")
        XCTAssertEqual(TomoZenbuStandIn.word(words[1].zenbuID)?.state, "unknown", "the learner's own state stays")
        XCTAssertEqual(TomoZenbuStandIn.word(words[2].zenbuID)?.state, "learning")
        XCTAssertEqual(account.known.saved?.queue, [])

        await account.syncNow()
        XCTAssertNil(account.known.asking, "asked once")
        XCTAssertEqual(sentMarks().count, 2, "nothing more is sent")
    }

    /// Rule 3: "Not now" marks nothing, and the question comes back only when the learner asks for it, not at the next
    /// sync or launch.
    func testRule3NotNowMarksNothingAndTheQuestionDoesntComeBackBySurprise() async throws {
        let account = signedIn()
        let words = [word(0, at: linked.addingTimeInterval(-60))]
        account.known.words = { words }
        await account.syncNow()
        XCTAssertEqual(account.known.asking, 1)

        account.notNow()
        XCTAssertNil(account.known.asking)
        XCTAssertEqual(account.known.saved?.answer, .notNow)
        XCTAssertEqual(account.moment.kind, .notNow)
        await account.syncNow()
        XCTAssertNil(account.known.asking, "not asked again at the next sync")
        let relaunched = make()
        relaunched.known.words = { words }
        await relaunched.syncNow()
        XCTAssertNil(relaunched.known.asking, "nor after a launch")
        XCTAssertEqual(sentMarks().count, 0)

        XCTAssertTrue(relaunched.known.canAskAgain(user: user))
        relaunched.known.askAgain()
        XCTAssertEqual(relaunched.known.asking, 1, "the learner asked for it")
        await relaunched.markEarlier()
        XCTAssertEqual(sentMarks().count, 1)
        XCTAssertFalse(relaunched.known.canAskAgain(user: user))
    }

    /// Rule 3: with no word to ask about yet, nothing is asked or kept; words iCloud brings after the first read (another
    /// device's) are asked about at the next sync.
    func testRule3WordsThatArriveAfterTheFirstReadAreAskedAbout() async throws {
        let account = signedIn()
        var words: [Word] = []
        account.known.words = { words }
        await account.syncNow()
        XCTAssertNil(account.known.asking)
        XCTAssertEqual(account.known.saved?.answer, .notAsked, "nothing to ask yet: still unanswered")
        words = [word(0, at: linked.addingTimeInterval(-60))]
        await account.syncNow()
        XCTAssertEqual(account.known.asking, 1)
    }

    /// Rule 3: after a yes, words like the ones it was about that arrive later (iCloud) are marked too, once each.
    func testRule3AfterAYesWordsThatArriveLaterAreMarked() async throws {
        let account = signedIn()
        let first = word(0, at: linked.addingTimeInterval(-60)), later = word(1, at: nil)
        var words = [first]
        account.known.words = { words }
        await account.syncNow()
        await account.markEarlier()
        XCTAssertEqual(sentMarks().compactMap { $0["entityId"] as? String }, [first.zenbuID])

        words = [first, later]
        XCTAssertTrue(account.known.owes(user: user), "a word arriving after the yes is owed")
        await account.syncNow()
        XCTAssertEqual(sentMarks().compactMap { $0["entityId"] as? String }, [first.zenbuID, later.zenbuID])
        XCTAssertEqual(TomoZenbuStandIn.word(later.zenbuID)?.state, "known")
        await account.syncNow()
        XCTAssertEqual(sentMarks().count, 2, "each once")
        XCTAssertFalse(account.known.owes(user: user))
    }

    /// Rule 3: a question not answered yet is asked again when the card shows after a relaunch, with no sync.
    func testRule3AnUnansweredQuestionIsAskedAgainAfterARelaunch() async throws {
        let account = signedIn()
        let words = [word(0, at: linked.addingTimeInterval(-60))]
        account.known.words = { words }
        await account.syncNow()
        XCTAssertEqual(account.known.asking, 1)

        let relaunched = make()
        relaunched.known.words = { words }
        XCTAssertNil(relaunched.known.asking)
        let before = TomoZenbuStandIn.requests.count
        await relaunched.settingsAppeared()
        XCTAssertEqual(relaunched.known.asking, 1, "asked again")
        XCTAssertEqual(TomoZenbuStandIn.requests.count, before, "the last sync is recent: none was needed")
    }

    /// Each account keeps its own link through switching: A says Not now, B links and is asked, and A back again is
    /// still at Not now, linked when it first linked.
    func testEachAccountKeepsItsAnswerThroughSwitchingAccounts() async throws {
        var clock = linked
        let known = TomoZenbuKnown(directory: folder, now: { clock })
        known.words = { [self.word(0, at: self.linked.addingTimeInterval(-60))] }
        let empty: TomoZenbuKnown.Send = { _ in
            try JSONDecoder().decode(TomoZenbuAPI.SyncAnswer.self,
                                     from: Data(#"{"results":[],"changes":[],"cursor":"c","hasMore":false}"#.utf8))
        }
        try await known.sync(user: "a", send: empty)
        XCTAssertEqual(known.asking, 1)
        known.notNow()

        clock = linked.addingTimeInterval(3600)
        try await known.sync(user: "b", send: empty)
        XCTAssertEqual(known.asking, 1, "B's own question")
        XCTAssertEqual(known.saved?.linkedAt, clock)

        clock = linked.addingTimeInterval(7200)
        try await known.sync(user: "a", send: empty)
        XCTAssertNil(known.asking, "A's Not now stands")
        XCTAssertEqual(known.saved?.answer, .notNow)
        XCTAssertEqual(known.saved?.linkedAt, linked, "linked when A first linked")
        XCTAssertTrue(known.canAskAgain(user: "a"))
        XCTAssertEqual(TomoZenbuKnown.load(from: folder)?.links.keys.sorted(), ["a", "b"])
    }

    /// The question waits for Zenbu to be read through: a failed read asks nothing.
    func testRule3WaitsForZenbuToBeReadThrough() async throws {
        let account = signedIn()
        account.known.words = { [self.word(0, at: self.linked.addingTimeInterval(-60))] }
        TomoZenbuStandIn.record(sync, Answer(200, #"{"results":[],"changes":[],"cursor":"stand-in-cursor-0","hasMore":true}"#),
                                TomoZenbuStandIn.refusal(500, "internal"))
        await account.syncNow()
        XCTAssertNil(account.known.asking)
        XCTAssertEqual(account.known.saved?.answer, .notAsked)
        XCTAssertEqual(account.known.saved?.readingAll, true)
        await account.syncNow()                  // the read carries on from where it stopped, and reaches the end
        XCTAssertEqual(TomoZenbuStandIn.requests.filter { $0.route == sync }.last?.json["cursor"] as? String,
                       "stand-in-cursor-0")
        XCTAssertEqual(account.known.asking, 1)
    }

    /// Rule 4: a word that's Learning in Zenbu stays Learning when Tomo reaches "knows it": no mark is sent.
    func testRule4AWordLearningInZenbuStaysLearning() async throws {
        let account = signedIn()
        let word = self.word(0, at: linked.addingTimeInterval(60))
        TomoZenbuStandIn.setWord(word.zenbuID, .init(state: "learning", version: 2))
        account.known.words = { [word] }
        await account.syncNow()
        XCTAssertEqual(sentMarks().count, 0)
        XCTAssertEqual(TomoZenbuStandIn.word(word.zenbuID)?.state, "learning")
        XCTAssertEqual(account.known.saved?.settled[word.zenbuID], word.knowsAt, "settled: never sent later")
    }

    /// Rule 4, when the learner sets the word to Learning just after Tomodachi read it: the mark is a conflict, Zenbu's
    /// state is kept, and the mark isn't sent again.
    func testRule4AConflictWithLearningIsTakenAndNeverSentAgain() async throws {
        let account = signedIn()
        let word = self.word(0, at: linked.addingTimeInterval(60))
        account.known.words = { [word] }
        TomoZenbuStandIn.setWord(word.zenbuID, .init(state: "learning", version: 1))
        TomoZenbuStandIn.record(sync, Answer(200, #"{"results":[],"changes":[],"cursor":"stand-in-cursor-0","hasMore":false}"#))
        await account.syncNow()                  // the read misses it: the mark goes at version 0
        let marks = sentMarks()
        XCTAssertEqual(marks.count, 1)
        XCTAssertEqual(marks.first?["baseVersion"] as? Int, 0)
        XCTAssertEqual(account.known.saved?.zenbu[word.zenbuID]?.state, .learning, "the conflict's current state is kept")
        XCTAssertEqual(TomoZenbuStandIn.word(word.zenbuID)?.state, "learning")
        XCTAssertEqual(account.known.saved?.queue, [])
        await account.syncNow()
        XCTAssertEqual(sentMarks().count, 1, "a conflict is never sent again")
    }

    /// A word the learner un-marked in Zenbu isn't marked again for the same moment; only once Tomo reaches "knows it"
    /// again, at the version Tomodachi last read (the service's rule for Tomodachi).
    func testAWordUnmarkedInZenbuIsMarkedAgainOnlyWhenTomoKnowsItAgain() async throws {
        let account = signedIn()
        let first = self.word(0, at: linked.addingTimeInterval(60))
        account.known.words = { [first] }
        await account.syncNow()
        XCTAssertEqual(TomoZenbuStandIn.word(first.zenbuID)?.version, 1)

        TomoZenbuStandIn.setWord(first.zenbuID, .init(state: "unknown", version: 2, stateChangedAt: TomoZenbuAPI.text(linked.addingTimeInterval(90))))
        await account.syncNow()
        XCTAssertEqual(sentMarks().count, 1, "the same moment isn't sent again")
        XCTAssertEqual(account.known.saved?.zenbu[first.zenbuID]?.state, .unknown)

        let again = self.word(0, at: linked.addingTimeInterval(180))
        account.known.words = { [again] }
        await account.syncNow()
        let marks = sentMarks()
        XCTAssertEqual(marks.count, 2)
        XCTAssertEqual(marks.last?["baseVersion"] as? Int, 2)
        XCTAssertEqual(TomoZenbuStandIn.word(first.zenbuID)?.state, "known")
    }

    /// A word Unknown in Zenbu with no time (`stateChangedAt` null: set before the service kept it) is marked, at its
    /// version.
    func testAWordUnknownInZenbuWithNoTimeIsMarked() async throws {
        let account = signedIn()
        let word = self.word(0, at: linked.addingTimeInterval(60))
        TomoZenbuStandIn.setWord(word.zenbuID, .init(state: "unknown", version: 2))
        account.known.words = { [word] }
        await account.syncNow()
        XCTAssertEqual(sentMarks().map { $0["baseVersion"] as? Int }, [2])
        XCTAssertEqual(TomoZenbuStandIn.word(word.zenbuID)?.state, "known")
    }

    /// Rounds that share a Zenbu ID are one word, at "knows it" since the earliest of them that's there now: a second
    /// round reaching it later is no new moment, so a word un-marked in Zenbu meanwhile isn't marked again.
    func testRoundsSharingAZenbuIDKnowItSinceTheEarliest() async throws {
        let rounds = Self.pack.levels.flatMap { $0.rounds ?? [] }
        let byID = Dictionary(grouping: rounds.filter { $0.zenbuId != nil && $0.zenbuHeadword != nil }, by: { $0.zenbuId! })
        let pair = try XCTUnwrap(byID.values.first { $0.count > 1 })
        let first = linked.addingTimeInterval(60), second = linked.addingTimeInterval(600)
        func item(_ r: TargetPack.Round, _ stage: Int, _ at: Date?) -> TomoStore.ItemRow {
            .init(id: r.id, stage: stage, due: nil, introduced: linked, answered: second, right: 3, wrong: 0, knowsAt: at)
        }
        let both = TomoZenbuKnown.words(pack: Self.pack, items: [pair[0].id: item(pair[0], TomoSRS.knows, first),
                                                                 pair[1].id: item(pair[1], TomoSRS.knows, second)])
        XCTAssertEqual(both.map(\.knowsAt), [first], "since the earliest")
        let one = TomoZenbuKnown.words(pack: Self.pack, items: [pair[0].id: item(pair[0], TomoSRS.knows - 1, first),
                                                                pair[1].id: item(pair[1], TomoSRS.knows, second)])
        XCTAssertEqual(one.map(\.knowsAt), [second], "a round that has slipped below knows it gives no moment")

        let undated = TomoZenbuKnown.words(pack: Self.pack, items: [pair[0].id: item(pair[0], TomoSRS.knows, nil),
                                                                    pair[1].id: item(pair[1], TomoSRS.knows, second)])
        XCTAssertEqual(undated.map(\.knowsAt), [nil], "a round there with no moment: an earlier word")
        XCTAssertEqual(TomoZenbuKnown.earlier(undated, in: .init(userID: "u", linkedAt: linked)).count, 1, "asked about")
        XCTAssertTrue(TomoZenbuKnown.owed(undated, in: .init(userID: "u", linkedAt: linked)).isEmpty, "never marked by itself")

        var s = TomoZenbuKnown.Saved(userID: "u", linkedAt: linked)
        s.settled[pair[0].zenbuId!] = first
        s.zenbu[pair[0].zenbuId!] = .init(version: 2, state: .unknown, changedAt: linked.addingTimeInterval(300))
        XCTAssertTrue(TomoZenbuKnown.owed(both, in: s).isEmpty, "un-marked in Zenbu: not marked again")
    }

    // MARK: The service's other answers

    /// A refusal settles the mark (only its code is logged); `unknown_entity` keeps it, with its ID, for a later sync.
    func testARefusedMarkIsLetGoAndAnUnknownEntityWaits() async throws {
        let known = TomoZenbuKnown(directory: folder, now: { self.linked })
        let a = word(0, at: linked.addingTimeInterval(60)), b = word(1, at: linked.addingTimeInterval(60))
        known.words = { [a, b] }
        var sent: [TomoZenbuAPI.SyncRequest] = []
        let answer: TomoZenbuKnown.Send = { request in
            sent.append(request)
            let results = (request.mutations ?? []).map { m in
                #"{"id":"\#(m.id)","status":"rejected","error":{"code":"\#(m.entityId == a.zenbuID ? "validation_error" : "unknown_entity")","message":"m"}}"#
            }
            return try JSONDecoder().decode(TomoZenbuAPI.SyncAnswer.self, from: Data(
                #"{"results":[\#(results.joined(separator: ","))],"changes":[],"cursor":"c","hasMore":false}"#.utf8))
        }
        try await known.sync(user: "u", send: answer)
        XCTAssertEqual(sent.map { $0.mutations?.count ?? 0 }, [0, 2], "the waiting mark isn't sent again in the same sync")
        XCTAssertEqual(known.saved?.queue.map(\.zenbuID), [b.zenbuID], "unknown_entity waits")
        XCTAssertEqual(known.saved?.settled[a.zenbuID], a.knowsAt, "a refusal is final")
        XCTAssertNil(known.saved?.settled[b.zenbuID])

        try await known.sync(user: "u", send: answer)
        XCTAssertEqual(sent.last?.mutations?.map(\.id), [sent[1].mutations![1].id], "sent again as the same change")
    }

    /// A 410 reads everything again from no cursor before the marks go.
    func testAnInvalidCursorReadsEverythingAgain() async throws {
        let account = signedIn()
        await account.syncNow()
        account.known.words = { [self.word(0, at: self.linked.addingTimeInterval(60))] }
        TomoZenbuStandIn.record(sync, TomoZenbuStandIn.refusal(410, "invalid_cursor"))
        await account.syncNow()
        let bodies = TomoZenbuStandIn.requests.filter { $0.route == sync }.map(\.json)
        XCTAssertEqual(bodies.count, 4)
        XCTAssertEqual(bodies[1]["cursor"] as? String, "stand-in-cursor-0")
        XCTAssertNil(bodies[2]["cursor"], "read again from the start")
        XCTAssertEqual((bodies[3]["mutations"] as? [Any])?.count, 1, "then the mark")
        XCTAssertEqual(account.known.saved?.queue, [])
        XCTAssertEqual(account.known.saved?.readAll, true)
    }

    /// A 400 or 413 halves the batch, and a 500 does when it comes twice running (the same request is sent once more
    /// first). A mark refused alone is held: the sync stops, and it waits behind the others for the next one.
    func testATooLargeBatchIsHalvedAndAMarkRefusedAloneIsHeld() async throws {
        let account = signedIn()
        account.known.pause = {}
        let words = (0..<4).map { word($0, at: linked.addingTimeInterval(60)) }
        account.known.words = { words }
        TomoZenbuStandIn.record(sync, Answer(200, #"{"results":[],"changes":[],"cursor":"stand-in-cursor-0","hasMore":false}"#),
                                TomoZenbuStandIn.refusal(413, "too_large"), TomoZenbuStandIn.refusal(500, "internal"),
                                TomoZenbuStandIn.refusal(500, "internal"), TomoZenbuStandIn.refusal(400, "bad_request"))
        await account.syncNow()
        let bodies = TomoZenbuStandIn.requests.filter { $0.route == sync }.map(\.json)
        XCTAssertEqual(bodies.map { ($0["mutations"] as? [Any])?.count ?? 0 }, [0, 4, 2, 2, 1])
        XCTAssertEqual(bodies[2]["mutations"] as? NSArray, bodies[3]["mutations"] as? NSArray, "a 500: the same request again")
        let held = try XCTUnwrap((bodies[4]["mutations"] as? [[String: Any]])?.first?["id"] as? String)
        XCTAssertEqual(account.known.saved?.queue.count, 4, "nothing dropped")
        XCTAssertEqual(account.known.saved?.queue.last?.id, held, "the held mark waits behind the others")
        XCTAssertEqual(account.known.saved?.settled, [:])

        await account.syncNow()
        XCTAssertEqual(account.known.saved?.queue, [], "the next sync sends them all")
        XCTAssertEqual(words.filter { TomoZenbuStandIn.word($0.zenbuID)?.state == "known" }.count, 4)
    }

    /// Zenbu answering 400 to every mark keeps the queue as it was: nothing is let go or settled.
    func testA400ToEveryMarkKeepsTheQueue() async throws {
        let account = signedIn()
        let words = (0..<3).map { word($0, at: linked.addingTimeInterval(60)) }
        account.known.words = { words }
        TomoZenbuStandIn.record(sync, Answer(200, #"{"results":[],"changes":[],"cursor":"stand-in-cursor-0","hasMore":false}"#))
        for _ in 0..<20 { TomoZenbuStandIn.record(sync, TomoZenbuStandIn.refusal(400, "bad_request")) }
        await account.syncNow()
        let queued = try XCTUnwrap(account.known.saved?.queue)
        XCTAssertEqual(Set(queued.map(\.zenbuID)), Set(words.map(\.zenbuID)))
        await account.syncNow()
        XCTAssertEqual(Set(account.known.saved?.queue.map(\.id) ?? []), Set(queued.map(\.id)), "the same marks, kept")
        XCTAssertEqual(account.known.saved?.settled, [:])
        XCTAssertTrue(words.allSatisfy { TomoZenbuStandIn.word($0.zenbuID) == nil })
    }

    /// A sync makes 16 requests at most (account-clients.md); a read cut short carries on from its cursor next time.
    func testASyncMakesSixteenRequestsAtMost() async throws {
        let account = signedIn()
        for _ in 0..<30 {
            TomoZenbuStandIn.record(sync, Answer(200, #"{"results":[],"changes":[],"cursor":"stand-in-cursor-0","hasMore":true}"#))
        }
        await account.syncNow()
        XCTAssertEqual(TomoZenbuStandIn.requests.filter { $0.route == sync }.count, 16)
        XCTAssertEqual(account.known.saved?.cursor, "stand-in-cursor-0")
        XCTAssertEqual(account.known.saved?.readAll, false)
    }

    /// A 402 says the account doesn't include sync: nothing is asked or marked.
    func testWithoutSyncNothingIsAskedOrMarked() async throws {
        TomoZenbuStandIn.reset(refusesSync: true)
        let account = signedIn()
        account.known.words = { [self.word(0, at: self.linked.addingTimeInterval(60))] }
        await account.syncNow()
        XCTAssertEqual(account.card, .noSync)
        XCTAssertNil(account.known.asking)
        XCTAssertEqual(sentMarks().count, 0)
    }

    /// An answer that comes after another account signed in is dropped: it never reaches that account's state.
    func testAnAnswerForTheLastAccountIsDropped() async throws {
        let known = TomoZenbuKnown(directory: folder, now: { self.linked })
        known.words = { [self.word(0, at: self.linked.addingTimeInterval(60))] }
        do {
            try await known.sync(user: "a") { _ in
                known.start(user: "b")
                return try JSONDecoder().decode(TomoZenbuAPI.SyncAnswer.self, from: Data(
                    #"{"results":[],"changes":[\#(self.change(Self.words[0].zenbuId!, "known", 1))],"cursor":"c","hasMore":false}"#.utf8))
            }
            XCTFail("the sync goes on for an account that's gone")
        } catch is CancellationError {}
        XCTAssertEqual(known.saved?.userID, "b")
        XCTAssertEqual(known.saved?.zenbu, [:])
        XCTAssertNil(known.saved?.cursor)
    }

    /// A deleted account's link and answer go; another account's stay, and the one synced starts afresh.
    func testADeletedAccountsLinkGoesAndOthersStay() async throws {
        let known = TomoZenbuKnown(directory: folder, now: { self.linked })
        known.words = { [] }
        let empty: TomoZenbuKnown.Send = { _ in
            try JSONDecoder().decode(TomoZenbuAPI.SyncAnswer.self,
                                     from: Data(#"{"results":[],"changes":[],"cursor":"c","hasMore":false}"#.utf8))
        }
        try await known.sync(user: "a", send: empty)
        known.notNow()
        try await known.sync(user: "b", send: empty)
        known.deleted(user: "b")
        XCTAssertEqual(TomoZenbuKnown.load(from: folder)?.links.keys.sorted(), ["a"])
        XCTAssertNil(known.saved?.cursor, "the deleted account's sync state goes")
        XCTAssertFalse(known.owes(user: "b"))
        try await known.sync(user: "a", send: empty)
        XCTAssertEqual(known.saved?.answer, .notNow, "the other account's answer stands")
        known.deleted(user: "a")
        XCTAssertNil(known.saved)
        XCTAssertNil(TomoZenbuKnown.load(from: folder))
    }

    /// One account's marks never go with another's token: a 401 held while the learner signs out and in as someone else
    /// isn't retried with the new account's session.
    func testOneAccountsMarksNeverGoWithAnotherAccountsToken() async throws {
        let account = signedIn()
        account.known.words = { [self.word(0, at: self.linked.addingTimeInterval(60))] }
        let none = Answer(200, #"{"results":[],"changes":[],"cursor":"stand-in-cursor-0","hasMore":false}"#)
        TomoZenbuStandIn.record(sync, none, none)                  // Zenbu answers none of the marks: they wait
        await account.syncNow()
        let mine = Set(try XCTUnwrap(account.known.saved?.queue.map(\.id)))
        XCTAssertEqual(mine.count, 1)

        TomoZenbuStandIn.record(sync, TomoZenbuStandIn.refusal(401, "unauthorized"))
        TomoZenbuStandIn.hold(sync)
        let syncing = Task { await account.syncNow() }
        try await waitFor(syncs: 3, "the marks' request")
        await account.signOut()
        account.connect()
        await account.sendCode(to: "other@example.com")
        await account.submit(code: TomoZenbuStandIn.code)
        XCTAssertEqual(account.saved.account?.userID, "stand-in-other@example.com")
        TomoZenbuStandIn.release(sync)
        await syncing.value

        for request in TomoZenbuStandIn.requests where request.route == sync {
            let ids = Set((request.json["mutations"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
            let access = String(request.headers["authorization"]?.dropFirst("Bearer ".count) ?? "")
            if !ids.isDisjoint(with: mine) {
                XCTAssertEqual(TomoZenbuStandIn.session(ofAccess: access), TomoZenbuStandIn.seededSession,
                               "the first account's marks went with another session")
            }
        }
    }

    /// A sync asked for while one runs (a word reaching "knows it" mid-sync) runs once more after it, from its cursor.
    func testASyncAskedForDuringOneRunsOnceMoreAfterIt() async throws {
        let account = signedIn()
        TomoZenbuStandIn.hold(sync)
        let first = Task { await account.syncNow() }
        try await waitFor(syncs: 1, "the first sync")
        await account.syncNow()                                    // returns at once: one is running
        XCTAssertEqual(TomoZenbuStandIn.requests.filter { $0.route == sync }.count, 1)
        TomoZenbuStandIn.release(sync)
        await first.value
        let bodies = TomoZenbuStandIn.requests.filter { $0.route == sync }.map(\.json)
        XCTAssertEqual(bodies.count, 2, "once more")
        XCTAssertEqual(bodies.last?["cursor"] as? String, "stand-in-cursor-0")
    }

    /// What's kept is apart from Tomo, and read back as written.
    func testTheStateIsKeptBesideTheAccount() async throws {
        let account = signedIn()
        account.known.words = { [self.word(0, at: self.linked.addingTimeInterval(60))] }
        await account.syncNow()
        XCTAssertEqual(TomoZenbuKnown.load(from: folder), account.known.saved)
        XCTAssertTrue(FileManager.default.fileExists(atPath: TomoZenbuKnown.file(in: folder).path))
    }

    // MARK: Helpers

    private static var pack: TargetPack { TomoLanguages.shared.targets.first { $0.id == "ja" }! }

    override func setUp() async throws {
        TomoZenbuStandIn.reset()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tomo-known-\(UUID().uuidString)")
        linked = Date()
    }

    override func tearDown() async throws {
        TomoProgress.knownInZenbu = nil
        TomoProgress.reachedKnowsIt = nil
        try? FileManager.default.removeItem(at: folder)
    }

    /// Waits until `marks` marks have been sent.
    private func waitFor(marks: Int) async throws {
        let deadline = Date().addingTimeInterval(10)
        while sentMarks().count < marks {
            guard Date() < deadline else { return XCTFail("\(marks) marks never went") }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    /// Waits until the stand-in has seen `syncs` sync requests.
    private func waitFor(syncs: Int, _ what: String) async throws {
        let deadline = Date().addingTimeInterval(10)
        while TomoZenbuStandIn.requests.filter({ $0.route == sync }).count < syncs {
            guard Date() < deadline else { return XCTFail("\(what) never came") }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    /// The marks sent so far, in order.
    private func sentMarks() -> [[String: Any]] {
        TomoZenbuStandIn.requests.filter { $0.route == sync }.flatMap { $0.json["mutations"] as? [[String: Any]] ?? [] }
    }

    /// The nth word with a Zenbu ID, at "knows it" since `at`.
    private func word(_ n: Int, at: Date?) -> Word {
        let r = Self.words[n]
        return Word(zenbuID: r.zenbuId!, headword: r.zenbuHeadword!, reading: r.zenbuReading ?? "", stage: TomoSRS.knows,
                    knowsAt: at)
    }

    /// A Known word's change, as the service sends it.
    private func change(_ id: String, _ state: String, _ version: Int) -> String {
        #"{"entity":"knownWord","entityId":"\#(id)","operation":"put","version":\#(version),"#
            + #""data":{"itemId":"\#(id)","headword":"h","reading":"r","state":"\#(state)","known":\#(state == "known"),"#
            + #""stateChangedAt":"2026-12-01T00:00:00Z"}}"#
    }

    /// An account on the stand-in, in this test's folder; its clock is the moment it linked, so moments after it are
    /// owed and ones before are the first-link question's.
    private func make() -> TomoZenbuAccount {
        TomoZenbuAccount(service: TomoZenbuStandIn.url, tokens: tokens, signingOut: TomoZenbuMemoryTokens(),
                         directory: folder, session: TomoZenbuStandIn.session(), google: nil, apple: .debugNote,
                         language: { "en" }, now: { self.linked })
    }
    private let tokens = TomoZenbuMemoryTokens()

    /// Signed in as learner@example.com, with sync included, and a session the stand-in knows.
    private func signedIn() -> TomoZenbuAccount {
        tokens.save(TomoZenbuStandIn.seededSession)
        TomoZenbuAccount.write(.init(account: .init(userID: user, email: "learner@example.com", method: .email),
                                     sync: .init(userID: user, included: true, checked: linked)), to: folder)
        return make()
    }
}
