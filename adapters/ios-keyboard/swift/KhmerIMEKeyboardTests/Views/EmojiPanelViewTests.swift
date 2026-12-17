import UIKit
import XCTest
@testable import KhmerIMEKeyboard

// The emoji panel over the key area: an 8-column grid in the top three key rows and a bottom row of
// ABC · 9 section buttons · ⌫. Its search bar (row 2) and search field (row 1) are tested below.
final class EmojiPanelViewTests: XCTestCase {

    private let metrics = KeyboardLayoutMetrics(device: .phone)

    private func makePanel(width: CGFloat = 390) -> EmojiPanelView {
        let panel = EmojiPanelView(metrics: metrics, isIPad: false)
        panel.frame = CGRect(x: 0, y: 0, width: width, height: metrics.idleKeyboardHeight)
        panel.layoutIfNeeded()
        return panel
    }

    private let sections = [
        EmojiSection(kind: .category(.smileys), emoji: ["😀", "😃", "😄", "😁", "😆", "😅", "🤣", "😂", "🙂"]),
        EmojiSection(kind: .category(.animals), emoji: ["🐻", "🐼"]),
        EmojiSection(kind: .category(.flags), emoji: ["🇰🇭"]),
    ]

    // MARK: - Layout

    func test_layout_rowsMatchTheKeyRows() {
        let layout = EmojiPanelLayout(metrics: metrics)
        // 216 key area − 8 top − 4 bottom − 3 × 8 gaps = 180, four rows of 45.
        XCTAssertEqual(layout.keyRowHeight, 45)
        XCTAssertEqual(layout.cellHeight, 53, "a grid row is a key row plus its gap")
        XCTAssertEqual(layout.gridHeight, 3 * 53)
        XCTAssertEqual(EmojiPanelLayout.columns, 8)
    }

    func test_layout_currentSectionIsTheLastOneStartedAtTheTop() {
        let tops: [CGFloat] = [0, 106, 212]
        XCTAssertEqual(EmojiPanelLayout.currentSection(sectionTops: tops, offset: 0), 0)
        XCTAssertEqual(EmojiPanelLayout.currentSection(sectionTops: tops, offset: 105), 0)
        XCTAssertEqual(EmojiPanelLayout.currentSection(sectionTops: tops, offset: 106), 1)
        XCTAssertEqual(EmojiPanelLayout.currentSection(sectionTops: tops, offset: 500), 2)
        XCTAssertNil(EmojiPanelLayout.currentSection(sectionTops: [], offset: 0))
    }

    // MARK: - Bottom row

    func test_bottomRow_isABC_nineSections_backspace_leftToRight() {
        let panel = makePanel()
        let abc = panel.abcKey.convert(panel.abcKey.bounds, to: panel)
        let backspace = panel.backspaceKey.convert(panel.backspaceKey.bounds, to: panel)
        let buttons = panel.sectionButtons.map { $0.convert($0.bounds, to: panel) }

        XCTAssertEqual(panel.abcKey.title(for: .normal), "ABC")
        XCTAssertEqual(panel.backspaceKey.title(for: .normal), "⌫")
        XCTAssertEqual(panel.sectionButtons.count, 9)
        XCTAssertLessThan(abc.maxX, buttons[0].minX)
        for (left, right) in zip(buttons, buttons.dropFirst()) {
            XCTAssertLessThanOrEqual(left.maxX, right.minX)
        }
        XCTAssertLessThan(buttons[8].maxX, backspace.minX)
        XCTAssertEqual(abc.midY, backspace.midY, accuracy: 0.5)
        XCTAssertEqual(abc.maxY, metrics.idleKeyboardHeight - metrics.keyBottomInset, accuracy: 0.5)
    }

    // ABC has the 123 key's frame; ⌫ the return key's.
    func test_bottomRow_sideKeysHaveTheLayerKeysWidth() {
        let panel = makePanel()
        XCTAssertEqual(panel.abcKey.bounds.width, metrics.specialKeyWidth, accuracy: 0.5)
        XCTAssertEqual(panel.backspaceKey.bounds.width, metrics.specialKeyWidth, accuracy: 0.5)
        XCTAssertEqual(panel.abcKey.bounds.height, EmojiPanelLayout(metrics: metrics).keyRowHeight, accuracy: 0.5)
    }

    func test_sectionButtons_showTheSectionGlyphsAndNames() {
        let panel = makePanel()
        XCTAssertEqual(
            panel.sectionButtons.map { $0.title(for: .normal) },
            ["🕘", "😀", "🐻", "🍔", "⚽", "🚗", "💡", "❤️", "🏳️"]
        )
        XCTAssertEqual(
            panel.sectionButtons.map(\.accessibilityLabel),
            ["Recent", "Smileys & People", "Animals", "Food", "Activities", "Travel", "Objects", "Symbols", "Flags"]
        )
        XCTAssertEqual(panel.sectionButtons.map(\.kind), EmojiSectionKind.all)
    }

    func test_abc_callsBack() {
        let panel = makePanel()
        var tapped = false
        panel.onABC = { tapped = true }
        panel.abcKey.sendActions(for: .touchUpInside)
        XCTAssertTrue(tapped)
    }

    // MARK: - Grid

    func test_grid_showsEachSectionInEightColumns() {
        let panel = makePanel()
        panel.show(sections)
        panel.layoutIfNeeded()
        let grid = panel.collectionView
        XCTAssertEqual(grid.numberOfSections, 3)
        XCTAssertEqual(grid.numberOfItems(inSection: 0), 9)
        let first = grid.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))!.frame
        let eighth = grid.layoutAttributesForItem(at: IndexPath(item: 7, section: 0))!.frame
        let ninth = grid.layoutAttributesForItem(at: IndexPath(item: 8, section: 0))!.frame
        XCTAssertEqual(first.minY, eighth.minY, "eight emoji share a row")
        XCTAssertGreaterThan(ninth.minY, first.minY, "the ninth starts the next row")
        XCTAssertEqual(first.height, EmojiPanelLayout(metrics: metrics).cellHeight, accuracy: 0.5)
        let animals = grid.layoutAttributesForItem(at: IndexPath(item: 0, section: 1))!.frame
        XCTAssertGreaterThan(animals.minY, ninth.minY, "a section starts on its own row")
    }

    func test_grid_tapTypesTheEmoji() {
        let panel = makePanel()
        panel.show(sections)
        var typed: [String] = []
        panel.onEmoji = { typed.append($0) }
        panel.collectionView.delegate?.collectionView?(panel.collectionView, didSelectItemAt: IndexPath(item: 0, section: 1))
        XCTAssertEqual(typed, ["🐻"])
    }

    // MARK: - Section buttons

    func test_sections_highlightTheFirstAndDisableRecentWhenEmpty() {
        let panel = makePanel()
        panel.show(sections)
        XCTAssertEqual(panel.currentSection, .category(.smileys))
        XCTAssertTrue(panel.sectionButtons[1].isCurrent)
        XCTAssertFalse(panel.sectionButtons[2].isCurrent)
        XCTAssertFalse(panel.sectionButtons[0].isEnabled, "no Recent section to go to")
        XCTAssertFalse(panel.sectionButtons[3].isEnabled, "no Food section in this data")
    }

    func test_sectionTap_jumpsAndHighlights() {
        let panel = makePanel()
        panel.show(sections)
        panel.sectionButtons[2].sendActions(for: .touchUpInside)
        XCTAssertEqual(panel.currentSection, .category(.animals))
        XCTAssertTrue(panel.sectionButtons[2].isCurrent)
        XCTAssertFalse(panel.sectionButtons[1].isCurrent)
    }

    func test_recentSection_enablesItsButton() {
        let panel = makePanel()
        panel.show([EmojiSection(kind: .recent, emoji: ["🔥"])] + sections)
        XCTAssertTrue(panel.sectionButtons[0].isEnabled)
        XCTAssertEqual(panel.currentSection, .recent)
    }

    // MARK: - Search bar and field

    func test_searchBar_isLabelledAndCallsBack() {
        let bar = EmojiSearchBarView()
        var tapped = false
        bar.onTap = { tapped = true }
        XCTAssertEqual(bar.accessibilityLabel, "Search emoji")
        XCTAssertTrue(bar.isAccessibilityElement)
        XCTAssertTrue(bar.accessibilityActivate())
        XCTAssertTrue(tapped)
    }

    func test_searchField_showsTheQuery_andBackCallsBack() {
        let field = EmojiSearchFieldView()
        var back = false
        field.onBack = { back = true }
        field.show(EmojiQueryDisplay(khmer: "សើច", roman: "srolanh"))
        XCTAssertEqual(field.text, "សើច srolanh")
        // The roman is small and grey after the Khmer.
        let shown = field.attributedText!
        let khmerFont = shown.attribute(.font, at: 0, effectiveRange: nil) as! UIFont
        let romanAt = (shown.string as NSString).range(of: "srolanh").location
        let romanFont = shown.attribute(.font, at: romanAt, effectiveRange: nil) as! UIFont
        XCTAssertLessThan(romanFont.pointSize, khmerFont.pointSize)
        XCTAssertEqual(shown.attribute(.foregroundColor, at: romanAt, effectiveRange: nil) as? UIColor, .secondaryLabel)
        XCTAssertEqual(field.caretOffset, "សើច".utf16.count, "the caret sits after the Khmer")

        field.show(EmojiQueryDisplay(khmer: "សើច", roman: ""))
        XCTAssertEqual(field.text, "សើច")
        XCTAssertEqual(field.backButton.accessibilityLabel, "Back")
        field.backButton.sendActions(for: .touchUpInside)
        XCTAssertTrue(back)
    }
}
