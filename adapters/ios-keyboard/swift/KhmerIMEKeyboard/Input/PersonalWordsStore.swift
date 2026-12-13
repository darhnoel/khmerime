import Foundation

// PersonalWordsStore
// ==================
// The saved personal words on disk: `personal_words.tsv` in the App Group container
// (group.com.khmerime), so the keyboard and the app's saved-words list share one file. It lives
// in persistent storage, never a cache folder, and goes into the phone's backup.
//
// UTF-8, one `roman<TAB>khmer` line per word, `\n` line ends, oldest first. A bad line (blank, no
// tab) is skipped and a trailing `\r` is trimmed, the same rules as Rust
// `parse_personal_words_tsv` and the Android PersonalWordsStore.
//
// Writes are atomic (`Data.write(options: .atomic)`): a crash mid-write leaves the old list
// whole. `write` is the write step, a seam for tests.
//
// Compiled into both the keyboard and the app, so it uses its own PersonalWord, not the Rust
// IosPersonalWord: the app does not depend on the Rust types.

struct PersonalWord: Equatable, Hashable {
    let roman: String
    let khmer: String
}

// What a forget took out of the list: each removed word with the index it stood at, and the list
// left after it.
struct PersonalWordsRemoval: Equatable {
    struct Removed: Equatable {
        let index: Int
        let word: PersonalWord
    }

    let removed: [Removed]
    let words: [PersonalWord]
}

final class PersonalWordsStore {

    static let fileName = "personal_words.tsv"
    // The App Group shared by the app and the keyboard (see the targets' entitlements).
    static let appGroupIdentifier = "group.com.khmerime"

    private let directory: URL
    private let file: URL
    private let write: (Data, URL) throws -> Void

    // Modification date + size of the file at the last load or write; nil before the first look.
    private var seen: Signature?

    private struct Signature: Equatable {
        let modified: Date?
        let size: Int?
    }

    init(
        directory: URL,
        write: @escaping (Data, URL) throws -> Void = { data, url in try data.write(to: url, options: .atomic) }
    ) {
        self.directory = directory
        self.file = directory.appendingPathComponent(Self.fileName)
        self.write = write
    }

    // The words file itself (the app's Export shares a copy of it).
    var fileURL: URL { file }

    // The store in the shared App Group container; nil when the container is unavailable.
    static func appGroup() -> PersonalWordsStore? {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else { return nil }
        return PersonalWordsStore(directory: container)
    }

    // The saved words, oldest first. Empty when the file is missing or cannot be read.
    func load() -> [PersonalWord] {
        let words = (try? read()) ?? []
        seen = signature()
        return words
    }

    // The words when the file changed since the last load or write (for example the app's
    // saved-words list edited it), else nil.
    func loadIfChanged() -> [PersonalWord]? {
        signature() == seen ? nil : load()
    }

    // Saves a word as the newest. Saving a pair that is already there moves it to the end.
    // Returns the list as written.
    @discardableResult
    func add(roman: String, khmer: String) throws -> [PersonalWord] {
        let word = PersonalWord(roman: roman, khmer: khmer)
        return try save(try read().filter { $0 != word } + [word])
    }

    @discardableResult
    func remove(_ word: PersonalWord) throws -> [PersonalWord] {
        try save(try read().filter { $0 != word })
    }

    // Puts a word back at `index` in the file (Undo after a delete); past the end it goes last.
    // Nothing changes when the pair is already there.
    @discardableResult
    func insert(_ word: PersonalWord, at index: Int) throws -> [PersonalWord] {
        var words = try read()
        if words.contains(word) { return words }
        words.insert(word, at: min(max(index, 0), words.count))
        return try save(words)
    }

    // Edits a word where it stands in the list. Editing it into a pair that is already saved
    // keeps one copy (the first).
    @discardableResult
    func replace(_ old: PersonalWord, with new: PersonalWord) throws -> [PersonalWord] {
        var seen = Set<PersonalWord>()
        return try save(try read().map { $0 == old ? new : $0 }.filter { seen.insert($0).inserted })
    }

    // The keyboard's Forget on a ★ chip: removes the saved words that give `khmer` for `roman`,
    // matched as the keyboard matches them (case, symbols and spaces in the roman, and spaces in
    // the Khmer, are ignored). Writes nothing when none match.
    func forget(roman: String, khmer: String) throws -> PersonalWordsRemoval {
        let key = Self.romanKey(roman)
        let text = Self.khmerKey(khmer)
        let words = try read()
        let removed = words.enumerated()
            .filter { Self.romanKey($0.element.roman) == key && Self.khmerKey($0.element.khmer) == text }
            .map { PersonalWordsRemoval.Removed(index: $0.offset, word: $0.element) }
        guard !removed.isEmpty else { return PersonalWordsRemoval(removed: [], words: words) }
        let indices = Set(removed.map(\.index))
        let kept = words.enumerated().filter { !indices.contains($0.offset) }.map(\.element)
        return PersonalWordsRemoval(removed: removed, words: try save(kept))
    }

    // Undo for forget: puts each word back where it stood. Returns the list as written.
    @discardableResult
    func restore(_ removal: PersonalWordsRemoval) throws -> [PersonalWord] {
        var words = try read()
        for item in removal.removed.sorted(by: { $0.index < $1.index }) where !words.contains(item.word) {
            words.insert(item.word, at: min(max(item.index, 0), words.count))
        }
        return try save(words)
    }

    // Rust normalize_pack_key: ASCII letters, digits and `_`, lower-cased.
    private static func romanKey(_ roman: String) -> String {
        String(String.UnicodeScalarView(roman.unicodeScalars.filter {
            $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "_")
        })).lowercased()
    }

    // Rust normalized_suggestion_key: whitespace removed.
    private static func khmerKey(_ khmer: String) -> String {
        String(String.UnicodeScalarView(khmer.unicodeScalars.filter { !$0.properties.isWhitespace }))
    }

    static func parse(_ tsv: String) -> [PersonalWord] {
        // Split on scalars, not Characters: Swift reads "\r\n" as one Character.
        tsv.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).compactMap { line in
            guard let tab = line.firstIndex(of: "\t") else { return nil }
            var khmer = line[line.index(after: tab)...]
            if khmer.last == "\r" { khmer = khmer.dropLast() }
            return PersonalWord(roman: String(String.UnicodeScalarView(line[..<tab])),
                                khmer: String(String.UnicodeScalarView(khmer)))
        }
    }

    static func serialize(_ words: [PersonalWord]) -> String {
        words.map { "\($0.roman)\t\($0.khmer)\n" }.joined()
    }

    // MARK: - Private

    // Throws when the file exists but cannot be read, so a write never replaces a list it could
    // not see. A missing file is an empty list.
    private func read() throws -> [PersonalWord] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let data = try Data(contentsOf: file)
        return Self.parse(String(decoding: data, as: UTF8.self))
    }

    // Throws when the list could not be saved; the file on disk is then unchanged.
    private func save(_ words: [PersonalWord]) throws -> [PersonalWord] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try write(Data(Self.serialize(words).utf8), file)
        seen = signature()
        return words
    }

    private func signature() -> Signature {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        return Signature(
            modified: attributes?[.modificationDate] as? Date,
            size: (attributes?[.size] as? NSNumber)?.intValue
        )
    }
}
