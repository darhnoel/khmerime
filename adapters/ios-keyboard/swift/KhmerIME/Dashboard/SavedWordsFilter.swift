import Foundation

// SavedWordsFilter
// ================
// What the saved-words list shows: the words newest first (the file keeps them oldest first),
// narrowed by the search text. The query matches the roman ignoring case, or the Khmer as a
// plain substring; each match carries the matched range (UTF-16 offsets, as NSAttributedString
// counts) so the row can colour it. Same rules and threshold as the Android SavedWordsFilter.

struct SavedWordMatch: Equatable {
    let word: PersonalWord
    let romanRange: Range<Int>?
    let khmerRange: Range<Int>?
}

enum SavedWordsFilter {

    // From this many words the search field (with the count) and the scroll thumb show.
    static let searchThreshold = 30

    static func visible(_ words: [PersonalWord], query: String) -> [SavedWordMatch] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let newestFirst = words.reversed()
        if q.isEmpty { return newestFirst.map { SavedWordMatch(word: $0, romanRange: nil, khmerRange: nil) } }
        return newestFirst.compactMap { word in
            let roman = range(of: q, in: word.roman, options: [.caseInsensitive, .literal])
            let khmer = range(of: q, in: word.khmer, options: .literal)
            if roman == nil && khmer == nil { return nil }
            return SavedWordMatch(word: word, romanRange: roman, khmerRange: khmer)
        }
    }

    static func showsSearch(total: Int) -> Bool { total >= searchThreshold }

    // The count inside the search field: "512", or "4 / 512" while searching.
    static func countLabel(shown: Int, total: Int, query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "\(total)" : "\(shown) / \(total)"
    }

    // The message of the delete confirm box: the word as the row shows it, "មីលី · meyli".
    // Same text as the Android SavedWordsFilter.deleteMessage.
    static func deleteMessage(_ word: PersonalWord) -> String { "\(word.khmer) · \(word.roman)" }

    // Done needs both halves of the pair, and a roman with at least one ASCII letter or digit:
    // the keyboard looks a word up by those alone (Rust normalize_pack_key), so a roman without
    // any could never match. Same rule as the Android SavedWordsFilter.canSave.
    static func canSave(roman: String, khmer: String) -> Bool {
        clean(roman).unicodeScalars.contains { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) }
            && !clean(khmer).isEmpty
    }

    // A field as it goes into the file: what was typed, minus every space. A saved word never
    // holds a space (Khmer has none between words, and the file uses tab and line breaks as
    // separators). Same rule as the Android SavedWordsFilter.clean.
    static func clean(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !isSpace($0) }))
    }

    // Space separators (U+0020, no-break, ideographic, …), line and paragraph separators, tab and
    // the other C0/C1 space controls, and the zero-width space. Zero-width joiner and non-joiner
    // shape Khmer and stay.
    static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .spaceSeparator, .lineSeparator, .paragraphSeparator: return true
        default: break
        }
        let value = scalar.value
        return (0x09...0x0D).contains(value) || (0x1C...0x1F).contains(value) || value == 0x85 || value == 0x200B
    }

    private static func range(of query: String, in text: String, options: NSString.CompareOptions) -> Range<Int>? {
        let found = (text as NSString).range(of: query, options: options)
        return found.location == NSNotFound ? nil : found.location..<(found.location + found.length)
    }
}
