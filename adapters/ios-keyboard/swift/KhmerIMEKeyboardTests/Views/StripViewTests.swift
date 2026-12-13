import XCTest
import UIKit
@testable import KhmerIMEKeyboard

final class StripViewTests: XCTestCase {

    func test_showQuickAccess_displaysAllKhmerDigitsWithUniformRegularTypography() {
        let strip = StripView()

        strip.showQuickAccess(QuickAccessSpec.digits) { _ in }

        let digitLabels = visibleLabels(in: strip).filter { QuickAccessSpec.digits.map(\.displayText).contains($0.text ?? "") }
        let regularFontName = UIFont.systemFont(ofSize: 20, weight: .regular).fontName
        XCTAssertEqual(digitLabels.map(\.text), QuickAccessSpec.digits.map(\.displayText))
        XCTAssertEqual(digitLabels.map { $0.font.fontName }, Array(repeating: regularFontName, count: 10))
        XCTAssertEqual(digitLabels.map { $0.font.pointSize }, Array(repeating: 20, count: 10))
    }

    // MARK: - segmentIndex(at:labelFrames:)

    func test_segmentIndex_pointInsideALabelFrame_returnsThatIndex() {
        let frames = [
            CGRect(x: 0, y: 0, width: 40, height: 30),
            CGRect(x: 50, y: 0, width: 40, height: 30),
        ]

        let idx = StripView.segmentIndex(at: CGPoint(x: 60, y: 10), labelFrames: frames)

        XCTAssertEqual(idx, 1, "point inside the second frame must resolve to index 1")
    }

    func test_segmentIndex_pointOutsideAllFrames_returnsNil() {
        let frames = [CGRect(x: 0, y: 0, width: 40, height: 30)]

        let idx = StripView.segmentIndex(at: CGPoint(x: 200, y: 200), labelFrames: frames)

        XCTAssertNil(idx, "a point that misses every label must mean 'tapped empty row space'")
    }

    func test_segmentIndex_noLabels_returnsNil() {
        let idx = StripView.segmentIndex(at: CGPoint(x: 10, y: 10), labelFrames: [])

        XCTAssertNil(idx, "no segments visible — any tap must fall through to the row handler")
    }

    func test_selectedUnverifiedModelPhrase_coloursOnlyTheStripStarRed() {
        let strip = StripView()
        let state = IosRenderState(
            candidates: [], selectedIndex: nil, preedit: "gahebbadei",
            segments: [IosSegmentEntry(output: "គហិបតី", input: "gahebbadei", focused: false)],
            focusedSegmentIndex: nil, commitText: nil, segmentEditActive: false, segmentEditIndex: nil,
            phraseCandidates: [
                IosPhraseCandidate(text: "គហិបតី", segments: [], fromModel: true, lexiconVerified: false),
                IosPhraseCandidate(text: "គហបតី", segments: [], fromModel: true, lexiconVerified: true),
            ],
            selectedPhraseIndex: 0
        )

        strip.render(state, romanBuffer: "gahebbadei")

        let label = visibleLabels(in: strip).first { $0.attributedText?.string == "✦ គហិបតី" }
        XCTAssertEqual(label?.attributedText?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor,
            .systemRed, "the selected unverified Phrase Candidate needs the same red marker in the Strip")
        XCTAssertEqual(label?.attributedText?.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? UIColor,
            .secondaryLabel, "the Khmer text itself must retain the Strip's normal colour")
    }

    func test_cursor_drawsAmberCaretInTheRomanLine() {
        let strip = StripView()
        let state = IosRenderState(
            candidates: [], selectedIndex: nil, preedit: "knhomtov",
            segments: [IosSegmentEntry(output: "", input: "knhom", focused: false),
                       IosSegmentEntry(output: "", input: "tov", focused: false)],
            focusedSegmentIndex: nil, commitText: nil, segmentEditActive: false, segmentEditIndex: nil,
            phraseCandidates: [], selectedPhraseIndex: 0
        )

        strip.render(state, romanBuffer: "knhomtov", cursor: 7)

        let label = visibleLabels(in: strip).first { $0.attributedText?.string == "knhom · to|v" }
        XCTAssertNotNil(label)
        XCTAssertEqual(label?.attributedText?.attribute(.foregroundColor, at: 10, effectiveRange: nil) as? UIColor,
            GlassColorSpec.romanCaretColor())
        XCTAssertEqual(label?.attributedText?.attribute(.foregroundColor, at: 9, effectiveRange: nil) as? UIColor,
            .secondaryLabel)
    }

    // MARK: - next-word row

    private let nextWords = ["ខ្ញុំ", "សួស្តី", "អរគុណ", "ទៅ", "មក", "បាន", "មាន", "ជា"]

    private func makeWordStrip(width: CGFloat = 320) -> StripView {
        let strip = StripView(frame: CGRect(x: 0, y: 0, width: width, height: 56))
        return strip
    }

    private func items(learned: Set<Int> = []) -> [IosNextWordItem] {
        nextWords.enumerated().map { IosNextWordItem(text: $0.element, learned: learned.contains($0.offset)) }
    }

    // Each chip holds its word alone and is as wide as the word needs; the row scrolls sideways
    // when the chips overflow the strip.
    func test_showIdleWords_chipsFitTheirWordsAndTheRowScrolls() {
        let strip = makeWordStrip()
        strip.showIdleWords(items(), onTap: { _ in }, onLongPress: { _, _ in })
        strip.layoutIfNeeded()

        let chips = strip.idleWordChips
        XCTAssertEqual(chips.map(\.text), nextWords)
        for chip in chips {
            let textWidth = (chip.text! as NSString).size(withAttributes: [.font: chip.font!]).width
            XCTAssertGreaterThanOrEqual(chip.bounds.width, textWidth + 2 * StripView.wordChipPadding - 0.5,
                "\(chip.text!) must show in full with its padding")
        }
        let scroll = strip.idleWordScroll
        XCTAssertFalse(scroll.isHidden)
        XCTAssertFalse(scroll.showsHorizontalScrollIndicator)
        XCTAssertGreaterThan(scroll.contentSize.width, scroll.bounds.width, "eight words overflow 320 pt")
    }

    func test_showIdleWords_resetsScrollToTheStart() {
        let strip = makeWordStrip()
        strip.showIdleWords(items(), onTap: { _ in }, onLongPress: { _, _ in })
        strip.layoutIfNeeded()
        strip.idleWordScroll.contentOffset = CGPoint(x: 120, y: 0)

        strip.showIdleWords(items(), onTap: { _ in }, onLongPress: { _, _ in })

        XCTAssertEqual(strip.idleWordScroll.contentOffset.x, 0)
    }

    func test_idleWordTap_sendsTheWord() {
        let strip = makeWordStrip()
        var tapped: [String] = []
        strip.showIdleWords(items(), onTap: { tapped.append($0) }, onLongPress: { _, _ in })
        strip.layoutIfNeeded()

        strip.idleWordTapped(at: center(of: strip.idleWordChips[1], in: strip))

        XCTAssertEqual(tapped, [nextWords[1]])
    }

    // The frame is in the strip's space, so a scrolled row reports where the chip is on screen.
    func test_longPressOnLearnedChip_requestsForgetWithItsFrame() {
        let strip = makeWordStrip()
        var requests: [(IosNextWordItem, CGRect)] = []
        var charPickToggles = 0
        strip.onKhmerRowLongPressed = { charPickToggles += 1 }
        strip.showIdleWords(items(learned: [5]), onTap: { _ in }, onLongPress: { requests.append(($0, $1)) })
        strip.layoutIfNeeded()
        strip.idleWordScroll.contentOffset = CGPoint(x: 60, y: 0)
        let chip = strip.idleWordChips[5]
        let expected = chip.convert(chip.bounds, to: strip)

        strip.idleWordLongPressed(at: center(of: chip, in: strip))

        XCTAssertEqual(requests.map(\.0), [IosNextWordItem(text: nextWords[5], learned: true)])
        XCTAssertEqual(requests.first?.1, expected)
        XCTAssertEqual(charPickToggles, 0)
    }

    func test_longPressOnBuiltinChip_keepsTheCharPickToggle() {
        let strip = makeWordStrip()
        var requests = 0
        var charPickToggles = 0
        strip.onKhmerRowLongPressed = { charPickToggles += 1 }
        strip.showIdleWords(items(learned: [5]), onTap: { _ in }, onLongPress: { _, _ in requests += 1 })
        strip.layoutIfNeeded()

        strip.idleWordLongPressed(at: center(of: strip.idleWordChips[0], in: strip))

        XCTAssertEqual(requests, 0)
        XCTAssertEqual(charPickToggles, 1)
    }

    func test_digitsAndComposition_hideTheWordRow() {
        let strip = makeWordStrip()
        strip.showIdleWords(items(), onTap: { _ in }, onLongPress: { _, _ in })

        strip.showQuickAccess(QuickAccessSpec.digits) { _ in }
        XCTAssertTrue(strip.idleWordScroll.isHidden)

        strip.showIdleWords(items(), onTap: { _ in }, onLongPress: { _, _ in })
        strip.clear()
        XCTAssertTrue(strip.idleWordScroll.isHidden)
    }

    private func center(of view: UIView, in strip: StripView) -> CGPoint {
        let frame = view.convert(view.bounds, to: strip)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func visibleLabels(in view: UIView) -> [UILabel] {
        view.subviews.flatMap { subview -> [UILabel] in
            let current = (subview as? UILabel).map { [$0] } ?? []
            return current + visibleLabels(in: subview)
        }
    }
}
