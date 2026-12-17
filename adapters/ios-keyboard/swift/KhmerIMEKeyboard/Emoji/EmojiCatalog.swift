import Foundation

// EmojiCatalog
// ============
// The emoji panel's data (data/emoji/emoji-km.tsv, bundled with the keyboard): every emoji in
// panel order with its category, the Unicode emoji version that brought it and its Khmer words
// (the first is its name), plus pinned results for a few common words. Pure logic: parse, hide
// what the phone cannot draw, group into the grid's sections, and search by Khmer word.
//
// Line formats (tab-separated; `#` starts a comment):
//   E <emoji> <category> <version> <Khmer word>|… <English word>|…   (either list may be empty;
//                                                                     English is lower case)
//   P <Khmer word> <emoji> <emoji> …        (the emoji separated by spaces)

enum EmojiCategory: String, CaseIterable {
    case smileys, animals, food, activities, travel, objects, symbols, flags
}

/// A Unicode emoji version such as 15.1.
struct EmojiVersion: Comparable, Hashable {
    let major: Int
    let minor: Int

    init(_ major: Int, _ minor: Int = 0) {
        self.major = major
        self.minor = minor
    }

    init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let major = Int(parts[0]) else { return nil }
        let minor = parts.count == 2 ? Int(parts[1]) : 0
        guard let minor else { return nil }
        self.init(major, minor)
    }

    static func < (lhs: EmojiVersion, rhs: EmojiVersion) -> Bool {
        (lhs.major, lhs.minor) < (rhs.major, rhs.minor)
    }
}

struct EmojiEntry: Equatable {
    let emoji: String
    let category: EmojiCategory
    let version: EmojiVersion
    let words: [String]
    var englishWords: [String] = []
}

/// A run of the grid: Recent, or one category. `all` is the order of the panel's section buttons.
enum EmojiSectionKind: Hashable {
    case recent
    case category(EmojiCategory)

    static let all: [EmojiSectionKind] = [.recent] + EmojiCategory.allCases.map { .category($0) }
}

struct EmojiSection: Equatable {
    let kind: EmojiSectionKind
    let emoji: [String]
}

struct EmojiCatalog {
    let entries: [EmojiEntry]
    let pins: [String: [String]]
    // Each entry's words as UTF-8 bytes, for code-point matching (a query may stop inside a
    // Khmer cluster, which Character comparison would not match).
    private let searchWords: [[[UInt8]]]
    private let englishSearchWords: [[[UInt8]]]

    init(entries: [EmojiEntry], pins: [String: [String]]) {
        self.entries = entries
        self.pins = pins
        searchWords = entries.map { $0.words.map { Array($0.utf8) } }
        englishSearchWords = entries.map { $0.englishWords.map { Array($0.utf8) } }
    }

    init(tsv: String) {
        var entries: [EmojiEntry] = []
        var pins: [String: [String]] = [:]
        for line in tsv.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            switch fields.first {
            case "E" where fields.count >= 5:
                guard let category = EmojiCategory(rawValue: fields[2]),
                      let version = EmojiVersion(fields[3]) else { continue }
                let words = Self.wordList(fields[4])
                let english = fields.count >= 6 ? Self.wordList(fields[5]).map { $0.lowercased() } : []
                entries.append(EmojiEntry(
                    emoji: fields[1], category: category, version: version, words: words, englishWords: english
                ))
            case "P" where fields.count >= 3:
                let emoji = fields[2...].flatMap { $0.split(separator: " ").map(String.init) }
                pins[Self.normalize(fields[1]), default: []] += emoji
            default:
                continue
            }
        }
        self.init(entries: entries, pins: pins)
    }

    /// The catalog bundled with the keyboard; nil when the file is missing.
    static func bundled(in bundle: Bundle) -> EmojiCatalog? {
        guard let url = bundle.url(forResource: "emoji-km", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return EmojiCatalog(tsv: text)
    }

    /// Only the emoji the phone can draw: those no newer than `maxVersion` (pins included).
    func supported(maxVersion: EmojiVersion) -> EmojiCatalog {
        let kept = entries.filter { $0.version <= maxVersion }
        let drawable = Set(kept.map(\.emoji))
        return EmojiCatalog(entries: kept, pins: pins.mapValues { $0.filter(drawable.contains) })
    }

    /// The grid's sections: Recent first when there are recents, then each category in panel order.
    func sections(recents: [String]) -> [EmojiSection] {
        var byCategory: [EmojiCategory: [String]] = [:]
        for entry in entries { byCategory[entry.category, default: []].append(entry.emoji) }
        let categories = EmojiCategory.allCases.compactMap { category in
            byCategory[category].map { EmojiSection(kind: .category(category), emoji: $0) }
        }
        return recents.isEmpty ? categories : [EmojiSection(kind: .recent, emoji: recents)] + categories
    }

    /// Emoji for `query`, best first, at most `limit`: the pins for the exact query, then emoji with
    /// a word equal to it, starting with it, containing it; each tier in panel order, no repeats.
    func search(_ query: String, limit: Int = 40) -> [String] {
        let query = Self.normalize(query)
        guard !query.isEmpty, limit > 0 else { return [] }
        return Self.ranked(Array(query.utf8), in: searchWords, entries: entries, first: pins[query] ?? [], limit: limit)
    }

    // `first` (the pins), then the entries with a word equal to, starting with, containing `needle`.
    private static func ranked(
        _ needle: [UInt8], in words: [[[UInt8]]], entries: [EmojiEntry], first: [String], limit: Int
    ) -> [String] {
        var tiers: [[String]] = [first, [], [], []]
        for (index, entryWords) in words.enumerated() {
            guard let tier = entryWords.compactMap({ Self.tier(of: $0, for: needle) }).min() else { continue }
            tiers[tier].append(entries[index].emoji)
        }
        var seen = Set<String>()
        var results: [String] = []
        for emoji in tiers.joined() where seen.insert(emoji).inserted {
            results.append(emoji)
            if results.count == limit { break }
        }
        return results
    }

    private static func wordList(_ field: String) -> [String] {
        field.split(separator: "|").map { normalize(String($0)) }.filter { !$0.isEmpty }
    }

    /// Emoji whose English words match `query` (lower-cased): equal, then starting with it, then
    /// containing it; each tier in panel order.
    func searchEnglish(_ query: String, limit: Int = 40) -> [String] {
        let query = Self.normalize(query).lowercased()
        guard !query.isEmpty, limit > 0 else { return [] }
        return Self.ranked(Array(query.utf8), in: englishSearchWords, entries: entries, first: [], limit: limit)
    }

    /// The Khmer queries' results, then the English results for `english` (the roman typed);
    /// no repeats, cut at `limit`.
    func search(_ queries: [String], english: String?, limit: Int = 40) -> [String] {
        var results = search(queries, limit: limit)
        guard let english, results.count < limit else { return results }
        var seen = Set(results)
        for emoji in searchEnglish(english, limit: limit) where seen.insert(emoji).inserted {
            results.append(emoji)
            if results.count == limit { break }
        }
        return results
    }

    /// Several queries (each spelling of a word being typed): each query's results in order,
    /// concatenated, no repeats, cut at `limit`.
    func search(_ queries: [String], limit: Int = 40) -> [String] {
        var seen = Set<String>()
        var results: [String] = []
        for query in queries {
            for emoji in search(query, limit: limit) where seen.insert(emoji).inserted {
                results.append(emoji)
                if results.count == limit { return results }
            }
        }
        return results
    }

    // 1 = the word equals the query, 2 = it starts with it, 3 = it contains it, nil = no match.
    private static func tier(of word: [UInt8], for needle: [UInt8]) -> Int? {
        if word == needle { return 1 }
        if word.starts(with: needle) { return 2 }
        return contains(word, needle) ? 3 : nil
    }

    private static func contains(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
        guard needle.count <= haystack.count else { return false }
        for start in 0...(haystack.count - needle.count)
        where haystack[start] == needle[0] && haystack[start..<(start + needle.count)].elementsEqual(needle) {
            return true
        }
        return false
    }

    private static let invisible: Set<Unicode.Scalar> = ["\u{200B}", "\u{200C}", "\u{200D}", "\u{FEFF}"]

    /// Trimmed, NFC, without zero-width spaces and joiners.
    static func normalize(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: text.unicodeScalars.filter { !invisible.contains($0) })
        return String(scalars).precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
