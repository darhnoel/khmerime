import XCTest
@testable import KhmerIMEKeyboard

// Recent emoji: most recent first, no duplicates, at most 24 (three grid rows), kept in the
// keyboard's own UserDefaults (a throwaway suite here).
final class EmojiRecentsTests: XCTestCase {

    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suite = "test.emoji-recents.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func test_adding_putsTheEmojiFirst() {
        XCTAssertEqual(EmojiRecents.adding("😀", to: []), ["😀"])
        XCTAssertEqual(EmojiRecents.adding("🔥", to: ["😀", "❤️"]), ["🔥", "😀", "❤️"])
    }

    func test_adding_movesAnEmojiAlreadyThereToTheFront() {
        XCTAssertEqual(EmojiRecents.adding("❤️", to: ["😀", "❤️", "🔥"]), ["❤️", "😀", "🔥"])
    }

    func test_adding_keepsAtMost24() {
        let full = (0..<24).map { String(UnicodeScalar(0x1F600 + $0)!) }
        let next = EmojiRecents.adding("🔥", to: full)
        XCTAssertEqual(EmojiRecents.limit, 24)
        XCTAssertEqual(next.count, 24)
        XCTAssertEqual(next.first, "🔥")
        XCTAssertEqual(Array(next.dropFirst()), Array(full.prefix(23)))
    }

    func test_store_startsEmptyAndRoundTrips() {
        let store = EmojiRecentsStore(defaults: defaults)
        XCTAssertEqual(store.load(), [])
        store.save(["🔥", "😀"])
        XCTAssertEqual(EmojiRecentsStore(defaults: defaults).load(), ["🔥", "😀"])
    }

    func test_store_capsAnOversizedList() {
        defaults.set((0..<30).map { String(UnicodeScalar(0x1F600 + $0)!) }, forKey: EmojiRecentsStore.key)
        XCTAssertEqual(EmojiRecentsStore(defaults: defaults).load().count, 24)
    }
}
