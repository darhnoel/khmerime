import XCTest
@testable import KhmerIMEKeyboard

// PersonalWordsStoreTests
// =======================
// The saved-words file: UTF-8 `roman<TAB>khmer` lines, oldest first, in the App Group
// container. Same cases and fixture as the Android PersonalWordsStoreTest.

final class PersonalWordsStoreTests: XCTestCase {

    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("personal-words-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func store() -> PersonalWordsStore { PersonalWordsStore(directory: dir) }
    private var file: URL { dir.appendingPathComponent("personal_words.tsv") }
    private func fileText() throws -> String { try String(contentsOf: file, encoding: .utf8) }
    private func writeFile(_ text: String) throws { try text.write(to: file, atomically: false, encoding: .utf8) }

    func testAddThenLoadKeepsOrder() throws {
        let store = store()
        try store.add(roman: "meyli", khmer: "ម៉ីលិ")
        try store.add(roman: "sorali", khmer: "សុរាលិ")

        XCTAssertEqual(
            self.store().load(),
            [PersonalWord(roman: "meyli", khmer: "ម៉ីលិ"), PersonalWord(roman: "sorali", khmer: "សុរាលិ")]
        )
        XCTAssertEqual(try fileText(), "meyli\tម៉ីលិ\nsorali\tសុរាលិ\n")
    }

    func testIdenticalPairMovesToEnd() throws {
        let store = store()
        try store.add(roman: "meyli", khmer: "ម៉ីលិ")
        try store.add(roman: "sorali", khmer: "សុរាលិ")
        try store.add(roman: "meyli", khmer: "ម៉ីលិ")

        XCTAssertEqual(
            store.load(),
            [PersonalWord(roman: "sorali", khmer: "សុរាលិ"), PersonalWord(roman: "meyli", khmer: "ម៉ីលិ")]
        )
    }

    func testLoadsSharedFixtureSkippingBadLines() throws {
        try writeFile("meyli\tម៉ីលិ\r\n\nbroken line\nsorali\tសុរាលិ\n")

        XCTAssertEqual(
            store().load(),
            [PersonalWord(roman: "meyli", khmer: "ម៉ីលិ"), PersonalWord(roman: "sorali", khmer: "សុរាលិ")]
        )
    }

    func testLoadIfChangedReturnsNilWhenUntouched() throws {
        let store = store()
        try writeFile("meyli\tម៉ីលិ\n")
        XCTAssertNotNil(store.loadIfChanged(), "first look reads the file")
        XCTAssertNil(store.loadIfChanged(), "nothing changed since")

        try writeFile("meyli\tម៉ីលិ\nsorali\tសុរាលិ\n")
        XCTAssertEqual(store.loadIfChanged()?.count, 2)
    }

    func testMissingFileLoadsEmpty() {
        XCTAssertEqual(store().load(), [])
    }

    func testWriteIsAtomic() throws {
        let store = store()
        try store.add(roman: "meyli", khmer: "ម៉ីលិ")

        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(names, ["personal_words.tsv"], "no temp file is left beside the list")
        XCTAssertEqual(try fileText(), "meyli\tម៉ីលិ\n")
    }

    func testRemoveAndReplaceKeepTheOthersInPlace() throws {
        let store = store()
        try store.add(roman: "a", khmer: "ក")
        try store.add(roman: "b", khmer: "ខ")
        try store.add(roman: "c", khmer: "គ")

        try store.replace(PersonalWord(roman: "b", khmer: "ខ"), with: PersonalWord(roman: "bb", khmer: "ខខ"))
        try store.remove(PersonalWord(roman: "a", khmer: "ក"))

        XCTAssertEqual(store.load(), [PersonalWord(roman: "bb", khmer: "ខខ"), PersonalWord(roman: "c", khmer: "គ")])
    }

    func testFailedWriteKeepsTheSavedListAndThrows() throws {
        try writeFile("meyli\tម៉ីលិ\n")
        struct DiskFull: Error {}
        let store = PersonalWordsStore(directory: dir, write: { _, _ in throw DiskFull() })

        XCTAssertThrowsError(try store.add(roman: "sorali", khmer: "សុរាលិ"))

        XCTAssertEqual(try fileText(), "meyli\tម៉ីលិ\n", "the live file is untouched")
        XCTAssertEqual(store.load(), [PersonalWord(roman: "meyli", khmer: "ម៉ីលិ")])
    }

    func testAddReturnsTheListItWrote() throws {
        let store = store()
        try store.add(roman: "meyli", khmer: "ម៉ីលិ")
        let words = try store.add(roman: "sorali", khmer: "សុរាលិ")
        XCTAssertEqual(words, store.load())
    }

    // Undo after a delete in the saved-words list puts the word back where it stood.
    func testInsertPutsAWordBackWhereItWas() throws {
        let store = store()
        try store.add(roman: "a", khmer: "ក")
        try store.add(roman: "b", khmer: "ខ")
        try store.add(roman: "c", khmer: "គ")
        try store.remove(PersonalWord(roman: "b", khmer: "ខ"))

        try store.insert(PersonalWord(roman: "b", khmer: "ខ"), at: 1)

        XCTAssertEqual(store.load().map(\.roman), ["a", "b", "c"])
    }

    func testInsertPastTheEndAppendsAndSkipsAPairAlreadyThere() throws {
        let store = store()
        try store.add(roman: "a", khmer: "ក")

        try store.insert(PersonalWord(roman: "b", khmer: "ខ"), at: 5)
        try store.insert(PersonalWord(roman: "b", khmer: "ខ"), at: 0)

        XCTAssertEqual(store.load().map(\.roman), ["a", "b"])
    }

    func testReplaceOntoAnExistingPairKeepsOneCopy() throws {
        let store = store()
        try store.add(roman: "a", khmer: "ក")
        try store.add(roman: "b", khmer: "ខ")

        try store.replace(PersonalWord(roman: "a", khmer: "ក"), with: PersonalWord(roman: "b", khmer: "ខ"))

        XCTAssertEqual(store.load(), [PersonalWord(roman: "b", khmer: "ខ")])
    }

    // The keyboard's Forget on a ★ chip matches as the keyboard does: case, symbols and spaces in
    // the roman, and spaces in the Khmer, are ignored.
    func testForgetRemovesTheMatchingWords_andRestorePutsThemBackWhereTheyStood() throws {
        let store = store()
        try store.add(roman: "a", khmer: "ក")
        try store.add(roman: "Mey-li", khmer: "ម៉ី លិ")
        try store.add(roman: "b", khmer: "ខ")
        try store.add(roman: "meyli", khmer: "ម៉ីលិ")

        let removal = try store.forget(roman: "meyli", khmer: "ម៉ីលិ")

        XCTAssertEqual(removal.words, [PersonalWord(roman: "a", khmer: "ក"), PersonalWord(roman: "b", khmer: "ខ")])
        XCTAssertEqual(self.store().load(), removal.words)

        let restored = try store.restore(removal)

        XCTAssertEqual(restored.map(\.roman), ["a", "Mey-li", "b", "meyli"])
        XCTAssertEqual(self.store().load(), restored)
    }

    func testForgetWithNoMatch_writesNothing() throws {
        let store = store()
        try store.add(roman: "a", khmer: "ក")
        let before = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date

        let removal = try store.forget(roman: "a", khmer: "ខ")

        XCTAssertTrue(removal.removed.isEmpty)
        XCTAssertEqual(removal.words, [PersonalWord(roman: "a", khmer: "ក")])
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date, before)
    }

    func testForgetWhenTheWriteFails_throws_andLeavesTheFile() throws {
        try store().add(roman: "a", khmer: "ក")
        let failing = PersonalWordsStore(directory: dir) { _, _ in throw CocoaError(.fileWriteNoPermission) }

        XCTAssertThrowsError(try failing.forget(roman: "a", khmer: "ក"))
        XCTAssertEqual(try fileText(), "a\tក\n")
    }
}
