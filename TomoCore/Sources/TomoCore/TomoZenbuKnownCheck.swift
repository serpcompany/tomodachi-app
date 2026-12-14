import Foundation

// MARK: - The Known-words rules, checked (#295)
//
// The rules in TomoZenbuKnown.swift that need no service: what a moment needs from Zenbu's state of the word (rule 4
// included), which moments are owed (rule 2) and which words the first-link question is about (rule 3), how a mark is
// sent and a change read, and that the question's words are in every interface pack. Run by the Mac's self-test, through
// TomoZenbuAccount's, and by TomoCore's tests (TomoZenbuKnownTests, which also play whole syncs against the stand-in).

extension TomoZenbuKnown {
    /// Every interface key the first-link question uses: each must be in every ui pack.
    nonisolated static let uiKeys = [
        "zenbu.known.title.one", "zenbu.known.title", "zenbu.known.body", "zenbu.known.yes", "zenbu.known.notNow",
        "zenbu.known.askAgain",
    ]

    public static func selfTest(_ check: (Bool, String) -> Void) {
        let linked = Date(timeIntervalSince1970: 1_800_000_000), later = linked.addingTimeInterval(3600)
        let before = linked.addingTimeInterval(-3600)
        func entry(_ state: State, _ version: Int, _ at: Date? = nil) -> Entry { .init(version: version, state: state, changedAt: at) }

        check(decide(later, nil) == .mark(base: 0) && decide(later, entry(.unknown, 0)) == .mark(base: 0),
              "a word Zenbu doesn't have is marked at version 0")
        check(decide(later, entry(.learning, 3)) == .settle && decide(later, entry(.learning, 3, before)) == .settle,
              "a word that's Learning in Zenbu stays Learning: never marked (rule 4)")
        check(decide(later, entry(.known, 2)) == .settle, "a word Known in Zenbu needs no mark")
        check(decide(later, entry(.unknown, 4, before)) == .mark(base: 4) && decide(before, entry(.unknown, 4, later)) == .settle,
              "a word set back to Unknown is marked only by a moment after it, at its version")
        check(decide(later, entry(.unknown, 4)) == .mark(base: 4),
              "a word Unknown with no time (null stateChangedAt: before Zenbu kept it) is marked, at its version")

        var s = Saved(userID: "u", linkedAt: linked)
        func word(_ id: String, _ stage: Int, _ at: Date?) -> Word {
            Word(zenbuID: id, headword: "h" + id, reading: "r" + id, stage: stage, knowsAt: at)
        }
        let words = [word("a", TomoSRS.knows, later), word("b", TomoSRS.knows, before), word("c", TomoSRS.knows, nil),
                     word("d", TomoSRS.knows - 1, later), word("e", TomoSRS.knows + 1, later)]
        s.settled["e"] = later
        check(owed(words, in: s).map(\.0.zenbuID) == ["a"],
              "a moment since linking is owed, wherever it happened (rule 2); one before, none, below knows it, or settled isn't")
        check(earlier(words, in: s).map(\.zenbuID) == ["b", "c"],
              "the first-link question is about the words Tomo knew before linking (rule 3)")
        s.zenbu["c"] = entry(.learning, 2)
        s.queue = [mark(words[1], base: 0)]
        check(earlier(words, in: s).isEmpty, "the question leaves out a word Zenbu has, and one already queued")

        let sent = mark(word("a", TomoSRS.knows, Date(timeIntervalSince1970: 1_800_000_000.5)), base: 0).mutation
        check(sent.entity == "knownWord" && sent.operation == "mark" && sent.baseVersion == 0 && sent.fields.headword == "ha"
              && sent.fields.reading == "ra" && sent.fields.stateChangedAt == "2027-01-15T08:00:00Z",
              "a mark names the word by its headword and reading, at the moment, to the second: \(sent.fields.stateChangedAt ?? "")")

        let id = "0123456789abcdef0123456789abcdef"
        func change(_ json: String) -> TomoZenbuAPI.Change? { try? JSONDecoder().decode(TomoZenbuAPI.Change.self, from: Data(json.utf8)) }
        let put = change(#"{"entity":"knownWord","entityId":"\#(id)","operation":"put","version":3,"data":{"itemId":"\#(id)","#
                         + #""headword":"h","reading":"r","state":"learning","known":false,"stateChangedAt":"2026-12-14T01:02:03.456Z"}}"#)
        let old = change(#"{"entity":"knownWord","entityId":"\#(id)","operation":"put","version":1,"data":{"known":true}}"#)
        let kanji = change(#"{"entity":"knownWord","entityId":"kanji:\#(id)","operation":"put","version":1,"data":{"state":"known"}}"#)
        let list = change(#"{"entity":"list","entityId":"l1","operation":"put","version":1,"data":{"name":"x"}}"#)
        check(put?.entry == entry(.learning, 3, TomoZenbuAPI.date("2026-12-14T01:02:03.456Z"))
              && put?.entry?.changedAt != nil && old?.entry == entry(.known, 1),
              "a Known word's change is read with its state, version and time, or from `known` alone")
        check(kanji != nil && kanji?.entry == nil && list != nil && list?.entry == nil,
              "a kanji's state or a list is read and let go")

        let lang = TomoLanguages.shared
        let missing = lang.learners.flatMap { ui in uiKeys.filter { ui.strings[$0] == nil }.map { "\(ui.id): \($0)" } }
        let lines = lang.targets.first { $0.id == TomoZenbuAccount.language }?.zenbu
        check(missing.isEmpty && lines.map { ![$0.invite, $0.linked, $0.noSync, $0.huh, $0.seeYou].map(\.say).contains($0.knows.say) } == true,
              "the first-link question is in every interface pack, and Tomo says a line of its own on it: \(missing.joined(separator: ", "))")
    }
}
