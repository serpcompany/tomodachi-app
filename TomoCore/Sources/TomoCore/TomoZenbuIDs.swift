import Foundation

// MARK: - Zenbu Language Reference IDs (#292)
//
// Tomo keeps its own item ids ("ja:wanwan") as the keys of the store and iCloud. A Japanese word's round carries the
// word's Zenbu Language Reference ID beside its id (`TargetPack.Round.zenbuId`), so Zenbu's apps can know it as the
// same word, with the card's headword and reading (`zenbuHeadword`, `zenbuReading`), which a mark in the learner's
// Zenbu account names (TomoZenbuKnown, #295). build-levels.py writes them from a pinned export of Zenbu's dictionary
// (docs/languages.md).

public enum TomoZenbuIDs {
    /// The one target whose words have Zenbu IDs: Zenbu's dictionary is Japanese.
    static let target = "ja"

    /// A word's Language Reference ID as the packs write it: 32 lowercase hex digits. (Zenbu's `kanji:` IDs name a
    /// kanji, not a word.)
    static func isWellFormed(_ id: String) -> Bool {
        id.utf8.count == 32 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// A pack file's Zenbu IDs, read from its JSON as written, since decoding drops an ID where none belongs: how many
    /// word rounds the pack has, how many have an ID and how many none (`null`), and each ID that's missing, misplaced
    /// or malformed. Each of the target's word rounds (`levels[].rounds[]`) has one, or `null` for a word Zenbu's
    /// dictionary doesn't have; no talking question has one, and no other language's word. A word with an ID has its
    /// headword (and a reading) beside it, and one without has neither.
    static func survey(_ data: Data, pack: String) -> (words: Int, withID: Int, none: Int, problems: [String]) {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return (0, 0, 0, ["\(pack): not JSON"]) }
        var words = 0, withID = 0, none = 0, problems: [String] = []
        func walk(_ node: Any, _ path: [String]) {
            if let object = node as? [String: Any] {
                let isWord = path.count == 4 && path[0] == "levels" && path[2] == "rounds"
                let name = "\(pack) \(object["id"] as? String ?? path.joined(separator: "."))"
                if isWord { words += 1 }
                if let value = object["zenbuId"] {
                    if !isWord || pack != target { problems.append("\(name): a Zenbu ID where none belongs") }
                    else if let id = value as? String, isWellFormed(id) { withID += 1 }
                    else if value is NSNull { none += 1 }
                    else { problems.append("\(name): \(value) isn't a Language Reference ID") }
                } else if isWord && pack == target {
                    problems.append("\(name): no Zenbu ID, nor null for none")
                }
                let headword = object["zenbuHeadword"], reading = object["zenbuReading"]
                if let id = object["zenbuId"] as? String, isWellFormed(id), isWord, pack == target {
                    if !((headword as? String).map { !$0.isEmpty && $0.count <= 200 } ?? false) || !(reading is String) {
                        problems.append("\(name): a Zenbu ID with no headword and reading")
                    }
                } else if (headword != nil || reading != nil) && !(object["zenbuId"] is String) {
                    problems.append("\(name): a Zenbu headword with no Zenbu ID")
                }
                for (key, child) in object { walk(child, path + [key]) }
            } else if let array = node as? [Any] {
                for (i, child) in array.enumerated() { walk(child, path + [String(i)]) }
            }
        }
        walk(root, [])
        return (words, withID, none, problems.sorted())
    }

    /// Every pack in this build: each Japanese word has a well-formed Zenbu ID or null, and nothing else has one. Then
    /// the survey, on packs written to break each rule, catches every one.
    public static func selfTest(_ check: (Bool, String) -> Void) {
        for file in TomoLanguages.packFiles().targets {
            guard let data = try? Data(contentsOf: file.url) else { check(false, "\(file.id): the pack reads"); continue }
            let s = survey(data, pack: file.id)
            check(s.problems.isEmpty && (s.withID > 0) == (file.id == target),
                  "\(file.id): \(s.withID) of \(s.words) words have a Zenbu ID, each well-formed"
                  + (file.id == target ? ", \(s.none) none (each settled by hand)" : "")
                  + (s.problems.isEmpty ? "" : " (\(s.problems.prefix(5).joined(separator: "; ")))"))
        }

        let id = "0123456789abcdef0123456789abcdef"
        let withID = #""zenbuId": "\#(id)", "zenbuHeadword": "\u72ac", "zenbuReading": "\u3044\u306c""#
        func problems(_ entry: String, at place: String = "rounds", in pack: String = target) -> [String] {
            survey(Data(#"{"id": "\#(pack)", "levels": [{"age": 1, "\#(place)": [{"id": "\#(pack):w", \#(entry)}]}]}"#.utf8),
                   pack: pack).problems
        }
        check(problems(withID).isEmpty && problems(#""zenbuId": null"#).isEmpty,
              "a Japanese word with a well-formed Zenbu ID, or null for none, passes")
        check(problems(#""say": "w""#).count == 1, "a Japanese word with neither fails")
        check(problems(#""zenbuId": "\#(id)""#).count == 1
              && problems(#""zenbuId": "\#(id)", "zenbuHeadword": "", "zenbuReading": """#).count == 1
              && problems(#""zenbuId": null, "zenbuHeadword": "\u72ac""#).count == 1,
              "a word with a Zenbu ID and no headword fails, and so does a headword with no ID")
        let malformed = [id.uppercased(), String(id.dropLast()), id + "0", "kanji:\u{4E00}", "", "17"]
        let caught = malformed.filter { value in
            problems(#""zenbuId": \#(value == "17" ? value : "\"\(value)\"")"#).count == 1
        }
        check(caught.count == malformed.count, "a malformed Zenbu ID fails: uppercase, too short, too long, a kanji's, "
              + "empty, a number (\(caught.count) of \(malformed.count) caught)")
        check(problems(withID, at: "starters").count == 1 && problems(#""zenbuId": null"#, at: "starters").count == 1,
              "a talking question with a Zenbu ID fails, even a null one")
        check(problems(withID, in: "en").count == 1 && problems(withID, in: "es").count == 1
              && problems(#""say": "w""#, in: "en").isEmpty,
              "an English or Spanish word with a Zenbu ID fails, and needs none")
    }
}
