import XCTest
@testable import KhmerIMEKeyboard

// The emoji panel's data: parsing, hiding what the phone cannot draw, the grid's sections and
// the Khmer search. The search cases run against the bundled data/emoji/emoji-km.tsv; every
// Khmer word here is copied from that file.
final class EmojiCatalogTests: XCTestCase {

    // Words from the file's P lines and the 🇰🇭 entry.
    private static let love = "ស្រឡាញ់"
    private static let laugh = "សើច"
    private static let fire = "ភ្លើង"
    private static let cambodia = "កម្ពុជា"
    // The engine's first spelling of "srolanh" (data/roman_lookup.csv); it is not in the emoji data.
    private static let loveVariant = "ស្រលាញ់"
    // The first word (the name) of 😀.
    private static let grinningName = "មុខសើច"

    private static let bundled: EmojiCatalog = {
        let url = Bundle(for: EmojiCatalogTests.self).url(forResource: "emoji-km", withExtension: "tsv")!
        return EmojiCatalog(tsv: try! String(contentsOf: url, encoding: .utf8))
    }()

    private let sample = """
    # a comment
    E\t😀\tsmileys\t1.0\tមុខសើច|មុខ|សើច
    E\t🫠\tsmileys\t14.0\tសញ្ញាមុខរលាយ|មុខរលាយ
    E\t🐻\tanimals\t0.6\tខ្លាឃ្មុំ|មុខ
    E\t🫎\tanimals\t15.0\tប្រើសមុស|ថនិកសត្វ|ប្រើស|សត្វ|ស្នែង
    E\t🇰🇭\tflags\t2.0\tទីង់: កម្ពុជា|ទីង់

    P\tសើច\t😀 🫎
    """

    // MARK: - Parse

    func test_parse_readsEntriesInPanelOrderAndSkipsComments() {
        let catalog = EmojiCatalog(tsv: sample)
        XCTAssertEqual(catalog.entries.map(\.emoji), ["😀", "🫠", "🐻", "🫎", "🇰🇭"])
        XCTAssertEqual(catalog.entries[0].category, .smileys)
        XCTAssertEqual(catalog.entries[0].version, EmojiVersion(1, 0))
        XCTAssertEqual(catalog.entries[0].words, ["មុខសើច", "មុខ", "សើច"])
        XCTAssertEqual(catalog.entries[4].category, .flags)
    }

    func test_parse_readsPinsSeparatedBySpaces() {
        XCTAssertEqual(EmojiCatalog(tsv: sample).pins[Self.laugh], ["😀", "🫎"])
    }

    func test_parse_bundledFileHasEveryCategoryAndThePins() {
        let catalog = Self.bundled
        XCTAssertGreaterThan(catalog.entries.count, 1800)
        XCTAssertEqual(Set(catalog.entries.map(\.category)), Set(EmojiCategory.allCases))
        XCTAssertEqual(catalog.pins[Self.love], ["❤️", "🥰", "😍"])
        XCTAssertEqual(catalog.entries.first?.emoji, "😀")
        XCTAssertEqual(catalog.entries.first?.words.first, Self.grinningName)
    }

    func test_version_parsesAndOrders() {
        XCTAssertEqual(EmojiVersion("15.1"), EmojiVersion(15, 1))
        XCTAssertEqual(EmojiVersion("0.6"), EmojiVersion(0, 6))
        XCTAssertNil(EmojiVersion("x"))
        XCTAssertLessThan(EmojiVersion(0, 7), EmojiVersion(1, 0))
        XCTAssertLessThan(EmojiVersion(12, 0), EmojiVersion(12, 1))
        XCTAssertLessThan(EmojiVersion(2, 0), EmojiVersion(11, 0))
    }

    // MARK: - Supported

    func test_supported_hidesEmojiNewerThanTheMaxVersion() {
        let catalog = EmojiCatalog(tsv: sample).supported(maxVersion: EmojiVersion(14, 0))
        XCTAssertEqual(catalog.entries.map(\.emoji), ["😀", "🫠", "🐻", "🇰🇭"])
        XCTAssertEqual(catalog.pins[Self.laugh], ["😀"], "a pin the phone cannot draw goes too")
    }

    func test_maxEmojiVersion_followsTheOSTable() {
        XCTAssertEqual(EmojiSupport.maxEmojiVersion(osMajor: 16, osMinor: 0), EmojiVersion(14, 0))
        XCTAssertEqual(EmojiSupport.maxEmojiVersion(osMajor: 16, osMinor: 3), EmojiVersion(14, 0))
        XCTAssertEqual(EmojiSupport.maxEmojiVersion(osMajor: 16, osMinor: 4), EmojiVersion(15, 0))
        XCTAssertEqual(EmojiSupport.maxEmojiVersion(osMajor: 17, osMinor: 0), EmojiVersion(15, 0))
        XCTAssertEqual(EmojiSupport.maxEmojiVersion(osMajor: 17, osMinor: 4), EmojiVersion(15, 1))
        XCTAssertEqual(EmojiSupport.maxEmojiVersion(osMajor: 18, osMinor: 0), EmojiVersion(15, 1))
        XCTAssertEqual(EmojiSupport.maxEmojiVersion(osMajor: 18, osMinor: 4), EmojiVersion(16, 0))
        XCTAssertEqual(EmojiSupport.maxEmojiVersion(osMajor: 26, osMinor: 0), EmojiVersion(16, 0))
        XCTAssertEqual(EmojiSupport.maxEmojiVersion(osMajor: 26, osMinor: 4), EmojiVersion(17, 0))
        XCTAssertEqual(EmojiSupport.maxEmojiVersion(osMajor: 27, osMinor: 0), EmojiVersion(17, 0))
        XCTAssertEqual(EmojiSupport.maxEmojiVersion(osMajor: 15, osMinor: 0), EmojiVersion(14, 0))
    }

    // MARK: - Sections

    func test_sections_categoriesInPanelOrderWithoutRecentWhenEmpty() {
        let sections = EmojiCatalog(tsv: sample).sections(recents: [])
        XCTAssertEqual(sections.map(\.kind), [.category(.smileys), .category(.animals), .category(.flags)])
        XCTAssertEqual(sections[0].emoji, ["😀", "🫠"])
        XCTAssertEqual(sections[1].emoji, ["🐻", "🫎"])
    }

    func test_sections_recentComesFirstWhenNonEmpty() {
        let sections = EmojiCatalog(tsv: sample).sections(recents: ["🐻", "😀"])
        XCTAssertEqual(sections.first, EmojiSection(kind: .recent, emoji: ["🐻", "😀"]))
        XCTAssertEqual(sections.count, 4)
    }

    func test_sections_bundledFileFollowsTheButtonOrder() {
        let kinds = Self.bundled.sections(recents: ["😀"]).map(\.kind)
        XCTAssertEqual(kinds, EmojiSectionKind.all)
    }

    // MARK: - Search (the shared cases, against the real data)

    func test_search_pinnedLoveComesFirst() {
        XCTAssertEqual(Array(Self.bundled.search(Self.love).prefix(3)), ["❤️", "🥰", "😍"])
    }

    func test_search_pinnedLaughComesFirst() {
        XCTAssertEqual(Array(Self.bundled.search(Self.laugh).prefix(3)), ["😂", "🤣", "😆"])
    }

    func test_search_pinnedFireComesFirst() {
        XCTAssertEqual(Self.bundled.search(Self.fire).first, "🔥")
    }

    func test_search_wordContainingTheQueryMatches() {
        XCTAssertTrue(Self.bundled.search(Self.cambodia).contains("🇰🇭"))
    }

    func test_search_blankQueryFindsNothing() {
        XCTAssertEqual(Self.bundled.search("  "), [])
        XCTAssertEqual(Self.bundled.search(""), [])
    }

    func test_search_ignoresZeroWidthCharacters() {
        let plain = Self.bundled.search(Self.love)
        var withSpace = Self.love
        withSpace.insert("\u{200B}", at: withSpace.index(withSpace.startIndex, offsetBy: 2))
        XCTAssertEqual(Self.bundled.search(withSpace), plain)
        XCTAssertEqual(Self.bundled.search("\u{FEFF}" + Self.love + "\u{200D}"), plain)
    }

    func test_search_trimsAndKeepsTheLimit() {
        XCTAssertEqual(Self.bundled.search(" " + Self.love + " "), Self.bundled.search(Self.love))
        XCTAssertLessThanOrEqual(Self.bundled.search(Self.laugh).count, 40)
        XCTAssertEqual(Self.bundled.search(Self.laugh, limit: 2).count, 2)
    }

    func test_search_noDuplicates() {
        let results = Self.bundled.search(Self.love)
        XCTAssertEqual(results.count, Set(results).count)
    }

    // MARK: - Search over several queries (each candidate spelling of a word being typed)

    func test_searchQueries_findsTheSpellingThatIsInTheData() {
        let results = Self.bundled.search([Self.loveVariant, Self.love])
        XCTAssertEqual(Array(results.prefix(3)), ["❤️", "🥰", "😍"])
    }

    func test_searchQueries_aSpellingMissingFromTheDataFindsNothing() {
        XCTAssertEqual(Self.bundled.search([Self.loveVariant]), [])
    }

    func test_searchQueries_concatenatesInOrderWithoutDuplicates() {
        let love = Self.bundled.search(Self.love)
        let laugh = Self.bundled.search(Self.laugh)
        let both = Self.bundled.search([Self.laugh, Self.love, Self.laugh], limit: 1000)
        var expected = laugh
        for emoji in love where !expected.contains(emoji) { expected.append(emoji) }
        XCTAssertEqual(both, expected)
        XCTAssertEqual(both.count, Set(both).count)
        XCTAssertEqual(Self.bundled.search([Self.laugh, Self.love], limit: laugh.count + 2),
                       Array(expected.prefix(laugh.count + 2)), "cut at the limit")
        XCTAssertEqual(Self.bundled.search([String]()), [])
    }

    // MARK: - English words (6th column, lower case)

    func test_parse_readsTheEnglishColumn_andAnEmptyKhmerColumn() {
        let catalog = EmojiCatalog(tsv: "E\t🅰\tsymbols\t1.0\t\tblood type|a button\nE\t🅱\tsymbols\t1.0\t\t")
        XCTAssertEqual(catalog.entries.map(\.emoji), ["🅰", "🅱"])
        XCTAssertEqual(catalog.entries[0].words, [])
        XCTAssertEqual(catalog.entries[0].englishWords, ["blood type", "a button"])
        XCTAssertEqual(catalog.entries[1].englishWords, [])
        XCTAssertEqual(Self.bundled.entries.first?.englishWords.first, "grinning face",
                       "the real lines carry English words")
    }

    func test_searchEnglish_findsLoveInTheRealData_whateverTheCase() {
        XCTAssertTrue(Self.bundled.entries.first { $0.emoji == "❤️" }?.englishWords.contains("love") ?? false)
        XCTAssertTrue(Self.bundled.searchEnglish("love").contains("❤️"))
        XCTAssertEqual(Self.bundled.searchEnglish("LOVE"), Self.bundled.searchEnglish("love"))
        XCTAssertEqual(Self.bundled.searchEnglish("  "), [])
        XCTAssertLessThanOrEqual(Self.bundled.searchEnglish("e").count, 40)
    }

    func test_searchEnglish_ranksEqualThenPrefixThenContains() {
        let catalog = EmojiCatalog(tsv: """
        E\t🅰\tsymbols\t1.0\t\tglove
        E\t🅱\tsymbols\t1.0\t\tlovely
        E\t🆎\tsymbols\t1.0\t\tlove
        E\t🆑\tsymbols\t1.0\t\tcat
        """)
        XCTAssertEqual(catalog.searchEnglish("love"), ["🆎", "🅱", "🅰"])
    }

    // Khmer results first, then the English ones for the roman; no repeats, one limit.
    func test_searchCombined_khmerFirstThenEnglish() {
        let combined = Self.bundled.search([Self.loveVariant, Self.love], english: "srolanh")
        XCTAssertEqual(Array(combined.prefix(3)), ["❤️", "🥰", "😍"])

        let english = Self.bundled.search([String](), english: "love")
        XCTAssertTrue(english.contains("❤️"))

        let both = Self.bundled.search([Self.love], english: "love", limit: 1000)
        let khmer = Self.bundled.search(Self.love, limit: 1000)
        XCTAssertEqual(Array(both.prefix(khmer.count)), khmer)
        XCTAssertEqual(both.count, Set(both).count)
        XCTAssertEqual(Self.bundled.search([Self.love], english: "love").count, 40)
        XCTAssertEqual(Self.bundled.search([Self.love], english: nil), Self.bundled.search([Self.love]))
    }

    // Tiers: pins, then a word equal to the query, then a word starting with it, then containing it.
    func test_search_ranksEqualThenPrefixThenContains() {
        let catalog = EmojiCatalog(tsv: """
        E\t🅰\tsymbols\t1.0\tមុខសើច
        E\t🅱\tsymbols\t1.0\tសើចរមាលលើដី
        E\t🆎\tsymbols\t1.0\tសើច
        E\t🆑\tsymbols\t1.0\tទីង់
        """)
        XCTAssertEqual(catalog.search(Self.laugh), ["🆎", "🅱", "🅰"])
    }

    // A query can stop inside a Khmer cluster (before a subscript): the match is by code point.
    func test_search_prefixMatchesInsideAKhmerCluster() {
        let first = String(Self.love.unicodeScalars.prefix(1))
        XCTAssertFalse(Self.bundled.search(first).isEmpty)
        let catalog = EmojiCatalog(tsv: "E\t❤️\tsymbols\t0.6\t\(Self.love)")
        XCTAssertEqual(catalog.search(first), ["❤️"])
    }
}
