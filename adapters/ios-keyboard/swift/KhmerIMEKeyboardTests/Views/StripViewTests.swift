import XCTest
import UIKit
@testable import KhmerIMEKeyboard

final class StripViewTests: XCTestCase {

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

    private func makeToolStrip(width: CGFloat = 390) -> StripView {
        StripView(frame: CGRect(x: 0, y: 0, width: width, height: 56))
    }

    // Row 1 of the idle Khmer keyboard: one centred pill, three icon segments split by thin
    // dividers, each segment its own touch target of at least 44 pt.
    func test_showIdleTools_drawsOneCenteredPillWithThreeSegments_andHidesTheSpellButton() {
        let strip = makeToolStrip()
        strip.showIdleTools(appearance: .system, active: nil) { _ in }
        strip.layoutIfNeeded()

        let pill = strip.idleToolPill
        XCTAssertFalse(pill.isHidden)
        XCTAssertTrue(strip.spellButton.isHidden)
        XCTAssertEqual(pill.frame.midX, strip.bounds.midX, accuracy: 0.5)
        XCTAssertEqual(pill.layer.cornerRadius, pill.bounds.height / 2, accuracy: 0.5,
            "the pill's radius is half its height")
        XCTAssertEqual(strip.idleToolButtons.count, 4)
        XCTAssertEqual(strip.idleToolDividers.count, 3)
        for button in strip.idleToolButtons {
            XCTAssertTrue(button.isDescendant(of: pill))
            XCTAssertGreaterThanOrEqual(button.bounds.width, 44)
            XCTAssertGreaterThanOrEqual(button.bounds.height, 44)
        }
        XCTAssertEqual(strip.idleToolButtons.map(\.accessibilityLabel),
                       ["Next Keyboard", "រូបរាង", "ការកំណត់", "ពាក្យរក្សាទុក"])
        XCTAssertEqual(strip.idleToolSymbolNames, ["globe", "circle.lefthalf.filled", "gearshape", "pencil"])
        // The globe segment carries the globe tag, so the controller wires it to UIKit's
        // next-keyboard handling like the old globe key.
        XCTAssertEqual(strip.idleToolButtons.first?.tag, globeKeyViewTag)
        let frames = strip.idleToolButtons.map { $0.convert($0.bounds, to: strip) }
        XCTAssertTrue(zip(frames, frames.dropFirst()).allSatisfy { $0.maxX <= $1.minX },
            "segments sit side by side without overlapping")
        XCTAssertTrue(strip.idleToolButtons.allSatisfy { strip.bounds.contains($0.convert($0.bounds, to: strip)) })
    }

    func test_idleToolTap_reportsTheTool() {
        let strip = makeToolStrip()
        var tapped: [IdleTool] = []
        strip.showIdleTools(appearance: .light, active: nil) { tapped.append($0) }

        strip.idleToolButtons.forEach { $0.sendActions(for: .touchUpInside) }

        // The globe's tap reaches the callback too; the controller ignores it (UIKit switches).
        XCTAssertEqual(tapped, [.globe, .appearance, .settings, .savedWords])
        XCTAssertEqual(strip.idleToolSymbolNames[1], "sun.max")
    }

    // Rebuilding the pill on every next-word update drops a touch that is mid-press (seen on
    // Android). A second call keeps the buttons and only swaps the symbol and the callback.
    func test_showIdleTools_whilePillShowing_updatesInPlaceAndKeepsTheButtons() {
        let strip = makeToolStrip()
        var first: [IdleTool] = []
        var second: [IdleTool] = []
        strip.showIdleTools(appearance: .system, active: nil) { first.append($0) }
        strip.layoutIfNeeded()
        let pill = strip.idleToolPill
        let buttons = strip.idleToolButtons
        let dividers = strip.idleToolDividers
        let subviewCount = pill.subviews.count

        strip.showIdleTools(appearance: .dark, active: nil) { second.append($0) }
        strip.layoutIfNeeded()

        XCTAssertTrue(strip.idleToolPill === pill)
        XCTAssertEqual(strip.idleToolButtons.map(ObjectIdentifier.init), buttons.map(ObjectIdentifier.init))
        XCTAssertEqual(strip.idleToolDividers.map(ObjectIdentifier.init), dividers.map(ObjectIdentifier.init))
        XCTAssertEqual(pill.subviews.count, subviewCount)
        XCTAssertTrue(buttons.allSatisfy { $0.superview != nil && $0.isDescendant(of: pill) })
        XCTAssertEqual(strip.idleToolSymbolNames, ["globe", "moon", "gearshape", "pencil"])
        buttons[2].sendActions(for: .touchUpInside)
        XCTAssertEqual(first, [])
        XCTAssertEqual(second, [.settings])
    }

    func test_showIdleTools_marksTheActiveTool() {
        let strip = makeToolStrip()
        strip.showIdleTools(appearance: .system, active: .settings) { _ in }
        XCTAssertEqual(strip.idleToolButtons.map(\.isSelected), [false, false, true, false])

        strip.showIdleTools(appearance: .system, active: nil) { _ in }
        XCTAssertEqual(strip.idleToolButtons.map(\.isSelected), [false, false, false, false])
    }

    func test_compositionAndClear_hideThePill() {
        let strip = makeToolStrip()
        strip.showIdleTools(appearance: .system, active: nil) { _ in }
        XCTAssertFalse(strip.idleToolPill.isHidden)

        strip.render(IosRenderState(
            candidates: ["ខ្ញុំ"], selectedIndex: nil, preedit: "khnhom", segments: [],
            focusedSegmentIndex: nil, commitText: nil, segmentEditActive: false,
            segmentEditIndex: nil, phraseCandidates: [], selectedPhraseIndex: 0
        ), romanBuffer: "khnhom")
        XCTAssertTrue(strip.idleToolPill.isHidden)
        XCTAssertFalse(strip.spellButton.isHidden, "typing shows ✎ at the end of the row as before")

        strip.showIdleTools(appearance: .system, active: nil) { _ in }
        strip.clear()
        XCTAssertTrue(strip.idleToolPill.isHidden)
    }

    private func visibleLabels(in view: UIView) -> [UILabel] {
        view.subviews.flatMap { subview -> [UILabel] in
            let current = (subview as? UILabel).map { [$0] } ?? []
            return current + visibleLabels(in: subview)
        }
    }
}
