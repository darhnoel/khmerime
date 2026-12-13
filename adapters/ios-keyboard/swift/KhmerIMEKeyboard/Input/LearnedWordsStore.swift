import Foundation

// LearnedWordsStore
// =================
// The learned words on disk: `learned_words.tsv` in the App Group container
// (group.com.khmerime), so the keyboard and the app's Forget card share one file. The session's
// TSV body is kept whole (`h<TAB>word<TAB>count` history lines, `p<TAB>previous<TAB>word<TAB>count`
// pair lines). The file is excluded from backup and device transfer; every write sets that flag
// again because an atomic write replaces the file.
//
// Writes are atomic (`Data.write(options: .atomic)`): a crash mid-write leaves the old file whole.
// `write` is the write step, a seam for tests.
//
// Another process (the app's Forget card) can change the file while the keyboard runs. `save`
// compares the file's modification date and size with the last look; a changed file is handed
// back for the session to adopt and the write is skipped, so the keyboard never overwrites a clear.
//
// A failed write (for example the keyboard has no Full Access) is quiet: the learned words stay
// in the session's memory and the keyboard keeps working. The file on disk is then unchanged.
//
// Compiled into both the keyboard and the app; it has no dependency on the Rust bindings.

final class LearnedWordsStore {

    static let fileName = "learned_words.tsv"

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

    // The words file itself (the app's Forget card reads its size and clears it through the store).
    var fileURL: URL { file }

    // The store in the shared App Group container; nil when the container is unavailable.
    static func appGroup() -> LearnedWordsStore? {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: PersonalWordsStore.appGroupIdentifier
        ) else { return nil }
        return LearnedWordsStore(directory: container)
    }

    // The file body; empty when the file is missing or cannot be read.
    func load() -> String {
        let tsv = (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        seen = signature()
        return tsv
    }

    // The file body when it changed since the last load or save, else nil.
    func loadIfChanged() -> String? {
        signature() == seen ? nil : load()
    }

    // Writes `tsv` and returns nil. When the file changed since the last load or save (or was never
    // loaded), nothing is written and the file's current body is returned for
    // KeyboardSession.setLearnedWords. A failed write also returns nil; the words stay in the session.
    func save(_ tsv: String) -> String? {
        if signature() != seen { return load() }
        _ = put(tsv)
        return nil
    }

    // Empties the file. Returns false when the write failed.
    @discardableResult
    func clear() -> Bool {
        put("")
    }

    // MARK: - Private

    private func put(_ tsv: String) -> Bool {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try write(Data(tsv.utf8), file)
        } catch {
            return false
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = file
        try? url.setResourceValues(values)
        seen = signature()
        return true
    }

    private func signature() -> Signature {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        return Signature(
            modified: attributes?[.modificationDate] as? Date,
            size: (attributes?[.size] as? NSNumber)?.intValue
        )
    }
}
