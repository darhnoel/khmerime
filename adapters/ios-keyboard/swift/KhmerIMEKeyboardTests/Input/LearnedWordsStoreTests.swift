import XCTest
@testable import KhmerIMEKeyboard

// LearnedWordsStoreTests
// ======================
// The learned-words file: the session's TSV body kept whole in the App Group container. Same
// contract as the Android LearnedWordsStoreTest: a save never overwrites a file that changed on
// disk since the last look, and a failed write leaves the keyboard working.

final class LearnedWordsStoreTests: XCTestCase {

    private let learned = "h\tខ្ញុំ\t2\np\tខ្ញុំ\tទៅ\t3\n"
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("learned-words-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func store() -> LearnedWordsStore { LearnedWordsStore(directory: dir) }
    private var file: URL { dir.appendingPathComponent("learned_words.tsv") }
    private func fileText() throws -> String { try String(contentsOf: file, encoding: .utf8) }

    func test_saveThenLoad_roundTrips() throws {
        let store = store()
        XCTAssertEqual(store.load(), "", "a missing file loads empty")

        XCTAssertNil(store.save(learned), "a save that wrote returns nil")

        XCTAssertEqual(self.store().load(), learned)
        XCTAssertEqual(try fileText(), learned)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(names, ["learned_words.tsv"], "no temp file is left beside the words")
    }

    func test_save_afterExternalClear_reloadsInsteadOfOverwriting() throws {
        let keyboard = store()
        _ = keyboard.load()
        XCTAssertNil(keyboard.save(learned))

        // The app's Forget card clears the file while the keyboard runs.
        self.store().clear()

        XCTAssertEqual(keyboard.save("h\tថ្មី\t1\n"), "", "the cleared file's body comes back for the session to adopt")
        XCTAssertEqual(try fileText(), "", "the keyboard's save did not overwrite the clear")
        XCTAssertNil(keyboard.save("h\tថ្មី\t1\n"), "after adopting, the next save writes")
        XCTAssertEqual(try fileText(), "h\tថ្មី\t1\n")
    }

    func test_save_beforeAnyLoad_returnsTheFileBodyWithoutWriting() throws {
        try learned.write(to: file, atomically: false, encoding: .utf8)

        XCTAssertEqual(store().save("h\tថ្មី\t1\n"), learned)
        XCTAssertEqual(try fileText(), learned)
    }

    func test_loadIfChanged_returnsNilWhenUntouchedAndTheBodyAfterAnExternalWrite() throws {
        let keyboard = store()
        _ = keyboard.load()
        XCTAssertNil(keyboard.save(learned))
        XCTAssertNil(keyboard.loadIfChanged(), "the keyboard's own write is not a change")

        self.store().clear()

        XCTAssertEqual(keyboard.loadIfChanged(), "")
        XCTAssertNil(keyboard.loadIfChanged())
    }

    func test_clear_writesAnEmptyFile() throws {
        let store = store()
        _ = store.load()
        XCTAssertNil(store.save(learned))

        store.clear()

        XCTAssertEqual(try fileText(), "")
        XCTAssertNil(store.loadIfChanged(), "its own clear is not a change")
    }

    func test_save_marksFileExcludedFromBackup() throws {
        let store = store()
        _ = store.load()
        XCTAssertNil(store.save(learned))
        XCTAssertEqual(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)

        // An atomic write replaces the file, so every write sets the flag again.
        XCTAssertNil(store.save("h\tថ្មី\t1\n"))
        XCTAssertEqual(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)

        store.clear()
        XCTAssertEqual(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func test_unwritableDirectory_saveFailsQuietly() throws {
        // A directory path under a regular file cannot be created, so every write fails.
        let blocker = dir.appendingPathComponent("blocker")
        try "x".write(to: blocker, atomically: false, encoding: .utf8)
        let store = LearnedWordsStore(directory: blocker.appendingPathComponent("group", isDirectory: true))

        XCTAssertEqual(store.load(), "")
        XCTAssertNil(store.save(learned), "a failed write does not crash or hand back a body")
        XCTAssertFalse(store.clear(), "clear reports the failed write")
        XCTAssertEqual(store.load(), "", "nothing was written")
    }
}
