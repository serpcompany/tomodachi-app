import CryptoKit
import XCTest
@testable import TomoCore

// MARK: - The Zenbu IDs against their sources (#292)
//
// build-levels.py writes each Japanese word's Zenbu ID into ja.json from three committed files: the curation's hand
// pins (`zenbu` in ja-curation.json), the JMdict entry each NINJAL word was matched to (ja-ninjal-entries.json, which
// the build writes) and the pinned word-card export (ja-zenbu-cards.json, its SHA-256 in zenbu-word-cards.source.json).
// The full build needs JMdict, which CI doesn't have; these tests need only those files, read from the repository, so
// a pin changed without a rebuild, or a cards file that isn't the pinned export, fails in CI.

final class TomoZenbuSourceTests: XCTestCase {
    /// The repository's root, from this file's place in it (TomoCore/Tests/TomoCoreTests/).
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    struct Sources {
        var curation: Data, entries: Data, cards: Data, source: Data, pack: Data

        static func committed() throws -> Sources {
            let scripts = root.appendingPathComponent("mac-demo/scripts")
            let pack = try XCTUnwrap(TomoLanguages.packFiles().targets.first { $0.id == TomoZenbuIDs.target }?.url)
            return Sources(curation: try Data(contentsOf: scripts.appendingPathComponent("data/ja-curation.json")),
                           entries: try Data(contentsOf: scripts.appendingPathComponent("data/ja-ninjal-entries.json")),
                           cards: try Data(contentsOf: scripts.appendingPathComponent("data/ja-zenbu-cards.json")),
                           source: try Data(contentsOf: scripts
                               .appendingPathComponent("sources/zenbu-word-cards.source.json")),
                           pack: try Data(contentsOf: pack))
        }
    }

    static func object(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// What doesn't hold between the sources and the pack, as build-levels.py's `assign_zenbu` works each ID out: the
    /// cards are the pinned export from the pinned language data; a word's pin wins (null for none), and a NINJAL
    /// word's pin names the entry it was matched to; else a NINJAL word takes the card of its entry; and every word's
    /// ID in the pack is the one worked out.
    static func problems(_ s: Sources) -> [String] {
        var problems: [String] = []
        let source = object(s.source), cardsFile = object(s.cards)
        let pinnedSHA = (source["cards"] as? [String: Any])?["sha256"] as? String
        let sha = SHA256.hash(data: s.cards).map { String(format: "%02x", $0) }.joined()
        if sha != pinnedSHA { problems.append("ja-zenbu-cards.json: SHA-256 \(sha), not the pinned \(pinnedSHA ?? "-")") }
        let pinnedData: [String: Any] = ["release": source["release"] ?? "", "files": source["languageData"] ?? [:]]
        if !NSDictionary(dictionary: pinnedData).isEqual(to: cardsFile["languageData"] as? [String: Any] ?? [:]) {
            problems.append("ja-zenbu-cards.json: from other language data than the source record pins")
        }

        var byID: [String: Int] = [:], bySeq: [Int: String] = [:], text: [String: [String]] = [:]
        for card in cardsFile["cards"] as? [[String: Any]] ?? [] {
            guard let id = card["languageReferenceID"] as? String, let seq = card["entSeq"] as? Int else { continue }
            byID[id] = seq
            bySeq[seq] = id
            text[id] = [card["headword"] as? String ?? "", card["reading"] as? String ?? ""]
        }
        let pins = object(s.curation)["zenbu"] as? [String: Any] ?? [:]
        let entries = object(s.entries)["entries"] as? [String: Int] ?? [:]

        var words = Set<String>()
        for level in object(s.pack)["levels"] as? [[String: Any]] ?? [] {
            for round in level["rounds"] as? [[String: Any]] ?? [] {
                guard let id = round["id"] as? String else { continue }
                words.insert(id)
                let expected: String?
                if let pin = pins[id] {
                    if pin is NSNull {
                        expected = nil
                    } else if let pin = pin as? String, let seq = byID[pin] {
                        expected = pin
                        if let entry = entries[id], entry != seq {
                            problems.append("\(id): pinned \(pin), entry \(seq), but the word is entry \(entry)")
                        }
                    } else {
                        problems.append("\(id): pinned \(pin), not in the export")
                        continue
                    }
                } else if let entry = entries[id] {
                    guard let card = bySeq[entry] else {
                        problems.append("\(id): entry \(entry) isn't in the export")
                        continue
                    }
                    expected = card
                } else {
                    problems.append("\(id): neither a pin nor a NINJAL entry")
                    continue
                }
                let written = round["zenbuId"] as? String
                if written != expected {
                    problems.append("\(id): ja.json has \(written ?? "null"), its sources give \(expected ?? "null")")
                }
                let words = [round["zenbuHeadword"], round["zenbuReading"]].compactMap { $0 as? String }
                if words != (expected.flatMap { text[$0] } ?? []) {      // what a mark in Zenbu names (#295)
                    problems.append("\(id): ja.json's headword and reading aren't its card's")
                }
            }
        }
        problems += Set(pins.keys).subtracting(words).sorted().map { "\($0): a pin for no word" }
        problems += Set(entries.keys).subtracting(words).sorted().map { "\($0): a NINJAL entry for no word" }
        return problems
    }

    /// The committed sources give every word the ID ja.json carries.
    func testEachWordsZenbuIDIsTheOneItsSourcesGive() throws {
        let problems = Self.problems(try Sources.committed())
        XCTAssertEqual(problems, [], problems.prefix(10).joined(separator: "\n"))
    }

    /// The check can't pass a drifted source: a pin changed without a rebuild, a pin on a NINJAL word naming another
    /// entry, a cards file one byte off, and a word with no source each fail.
    func testTheSourceCheckCatchesDrift() throws {
        let committed = try Sources.committed()
        func replacing(_ data: Data, _ old: String, _ new: String) throws -> Data {
            let text = try XCTUnwrap(String(data: data, encoding: .utf8))
            XCTAssertTrue(text.contains(old), "\(old) is in the file")
            return Data(text.replacingOccurrences(of: old, with: new).utf8)
        }
        let cards = Self.object(committed.cards)["cards"] as? [[String: Any]] ?? []
        let other = try XCTUnwrap(cards.first { ($0["entSeq"] as? Int) == 1260670 }?["languageReferenceID"] as? String)
        let pins = try XCTUnwrap(Self.object(committed.curation)["zenbu"] as? [String: Any])
        func repinning(_ word: String) throws -> Sources {
            var s = committed
            let pin = try XCTUnwrap(pins[word] as? String)
            s.curation = try replacing(s.curation, #""\#(word)": "\#(pin)""#, #""\#(word)": "\#(other)""#)
            return s
        }

        // ja:inu's pin moved to another card, and ja.json not rebuilt
        XCTAssertTrue(Self.problems(try repinning("ja:inu")).contains { $0.hasPrefix("ja:inu: ja.json has ") },
                      "a changed pin")
        // a NINJAL word pinned to another entry's card (1260670, moto), as koshi's pin could be
        let koshi = Self.problems(try repinning("ja:koshi"))
        XCTAssertTrue(koshi.contains { $0.hasPrefix("ja:koshi: pinned \(other), entry 1260670") }, "a NINJAL pin naming another entry")

        var byte = committed     // the cards file, one byte off
        byte.cards[byte.cards.count / 2] ^= 1
        XCTAssertTrue(Self.problems(byte).contains { $0.hasPrefix("ja-zenbu-cards.json: SHA-256") }, "a changed byte")

        var reworded = committed   // a word's headword no longer its card's (a mark would name another word)
        reworded.pack = try replacing(reworded.pack, "\"zenbuHeadword\": \"\u{72AC}\"",      // inu's card says dog
                                      "\"zenbuHeadword\": \"\u{72AC}\u{3060}\"")
        XCTAssertTrue(Self.problems(reworded).contains("ja:inu: ja.json's headword and reading aren't its card's"),
                      "a changed headword")

        var unsourced = committed  // a word with neither a pin nor an entry
        unsourced.entries = try replacing(unsourced.entries, #""ja:koto": "#, #""ja:was-koto": "#)
        XCTAssertTrue(Self.problems(unsourced).contains("ja:koto: neither a pin nor a NINJAL entry"), "a lost entry")
    }

    /// The words Zenbu's dictionary doesn't have (null), settled one by one in #292. A new null is a word to settle,
    /// not one to let through: a pin, or a reason here.
    static let settledNone: Set<String> = [
        "ja:kukku", "ja:taitai", "ja:atta", "ja:nureta",       // child forms and inflections with no entry
        "ja:bokuno", "ja:watashino", "ja:hokano",              // a word with の, which the dictionary keeps apart
        "ja:sasu",                // NINJAL's children mean 刺す or 差す and its picture books don't say: no one sense
        "ja:pitto",               // NINJAL's child means pizzicato, which no ピット entry is
    ]

    /// The bundled pack, decoded as the app decodes it: each word has a well-formed Zenbu ID, nil only for the settled
    /// words, and the words #321's reviews fixed carry their right IDs and meanings.
    func testTheDecodedPackCarriesEachWordsZenbuID() throws {
        let url = try XCTUnwrap(TomoLanguages.packFiles().targets.first { $0.id == TomoZenbuIDs.target }?.url)
        let pack = try JSONDecoder().decode(TargetPack.self, from: Data(contentsOf: url))
        let rounds = pack.levels.flatMap { $0.rounds ?? [] }
        XCTAssertGreaterThan(rounds.count, 2_000)
        let none = Set(rounds.filter { $0.zenbuId == nil }.map(\.id))
        XCTAssertTrue(none.isSubset(of: Self.settledNone), "unsettled nulls: \(none.subtracting(Self.settledNone).sorted())")
        let malformed = rounds.compactMap(\.zenbuId).filter { !TomoZenbuIDs.isWellFormed($0) }
        XCTAssertEqual(malformed, [])

        let byID = Dictionary(rounds.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (word, id, meaning) in Self.reviewed {
            XCTAssertEqual(byID[word]?.zenbuId, id, "\(word) is \(meaning)")
            XCTAssertEqual(byID[word]?.meaning("en"), meaning, word)
        }
    }

    /// Words #321's reviews found on another word's entry (a homophone, or a sense no child means), with the entry
    /// each was moved to.
    static let reviewed: [(word: String, zenbuID: String, meaning: String)] = [
        ("ja:sori", "d36c346ecbc39cd82a9814979d44bfe1", "sled"),
        ("ja:moo", "7274871a49a2ade9163ab0ab3b3a981f", "moo"),
        ("ja:jaa", "3dbd2e6505f2c890fec53915de84a361", "splash"),
        ("ja:osouji", "0344cb6357b4eb16c5c18e81be6eec38", "cleaning"),                // not the slow cow
        ("ja:shto", "08f138732446bfc9ce9cb5c3e3f1557c", "shot (at goal)"),            // not a chute
        ("ja:burokku", "16137b629ead4ac8f9cf4c8f01631440", "block"),                  // not a political bloc
        ("ja:daiya", "5860f5c66c646ae0cfc03ccb6c37da02", "diamond (cards)"),          // not a train timetable
        ("ja:tousan", "3dcc6be324093675a97b47068c685e00", "dad"),                     // not bankruptcy
        ("ja:koto", "64fe9ec2d25c902f29eb0ad2b6d29245", "thing"),
        ("ja:jibun", "7669931783fe46a882af7435ebcec82f", "oneself"),
        ("ja:hokori", "f4329184dd1fb619fa32195d863612ab", "dust"),                    // not pride
        ("ja:saku", "485ea2970b59c0a1fd8a9641bd89a56f", "to bloom"),                 // not to tear
        ("ja:haru2", "3b7c019c45068697053f580cf3d6f7b3", "to stick"),                 // the verb, not the season
        ("ja:shinsetsu2", "42949ac2a4031eaa2fc22fb8a61bce77", "kind"),                // kept beside the noun on its entry
    ]
}
