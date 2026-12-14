import XCTest
import UIKit
@testable import KhmerIMEKeyboard

// CandidateSurfaceViewTests
// =========================
// The candidate-row slot hosts BOTH the Phrase Wheel (composition) and the
// word-level CandidateRowView (CharPick). ADR-0014 makes the wheel the default;
// the candidate row returns for CharPick character candidates.

final class CandidateSurfaceViewTests: XCTestCase {

    func test_compositionShowsWheelAndHidesCandidateRow() {
        let surface = CandidateSurfaceView()

        surface.render(makeState(phrases: ["ខ្ញុំ", "ញ៉ម"], candidates: ["ក"]), presentation: .composition)

        XCTAssertFalse(surface.wheel.isHidden, "the wheel is the default composition surface")
        XCTAssertTrue(surface.candidateRow.isHidden, "the word candidate row is hidden during composition")
    }

    func test_compositionWithNoAlternativesHidesTheWheel() {
        // ADR-0015: one hypothesis → the strip already shows it → the wheel hides so the
        // strip stands alone (no redundant single card).
        let surface = CandidateSurfaceView()

        surface.render(makeState(phrases: ["ខ្ញុំ"], candidates: ["ក"]), presentation: .composition)

        XCTAssertTrue(surface.wheel.isHidden, "with no alternatives the wheel is hidden")
    }

    func test_charPickShowsCandidateRowAndHidesWheel() {
        let surface = CandidateSurfaceView()

        surface.render(makeState(phrases: ["ខ្ញុំ"], candidates: ["ក", "្ក", "ខ"]), presentation: .charPick)

        XCTAssertTrue(surface.wheel.isHidden, "the wheel is hidden in CharPick")
        XCTAssertFalse(surface.candidateRow.isHidden, "CharPick character candidates use the candidate row")
    }

    func test_segmentEditActiveShowsWordCandidatesNotWheel() {
        // ADR-0014 Level 2: double-touch a card → edit one word. While editing, the
        // focused segment's word candidates show (in the candidate row), not the wheel.
        let surface = CandidateSurfaceView()

        surface.render(
            makeState(phrases: ["ខ្ញុំទៅ"], candidates: ["ខ្ញុំ", "ញ៉ម"], segmentEditActive: true),
            presentation: .composition)

        XCTAssertTrue(surface.wheel.isHidden, "the wheel is hidden while editing a word (Level 2)")
        XCTAssertFalse(surface.candidateRow.isHidden, "the focused segment's word candidates show during edit")
    }

    func test_idleWordsAndDigitsShowTheCandidateRowAndHideTheWheel() {
        let surface = CandidateSurfaceView()

        surface.showIdleWords([IosNextWordItem(text: "ទៅ", learned: false)], onTap: { _ in }, onLongPress: { _, _ in })
        XCTAssertTrue(surface.wheel.isHidden)
        XCTAssertFalse(surface.candidateRow.isHidden)
        XCTAssertFalse(surface.candidateRow.idleWordScroll.isHidden)

        surface.showIdleDigits { _ in }
        XCTAssertTrue(surface.wheel.isHidden)
        XCTAssertFalse(surface.candidateRow.isHidden)
        XCTAssertFalse(surface.candidateRow.idleDigitRow.isHidden)
    }

    // The chip frame leaves the surface in the surface's own space.
    func test_idleWordLongPress_reportsTheChipFrameInSurfaceSpace() {
        let surface = CandidateSurfaceView(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        var reported: [(IosNextWordItem, CGRect)] = []
        let item = IosNextWordItem(text: "ទៅ", learned: true)
        surface.showIdleWords([item], onTap: { _ in }, onLongPress: { reported.append(($0, $1)) })
        surface.layoutIfNeeded()
        let chip = surface.candidateRow.idleWordChips[0]
        let center = chip.convert(CGPoint(x: chip.bounds.midX, y: chip.bounds.midY), to: surface.candidateRow)

        surface.candidateRow.idleWordLongPressed(at: center)

        XCTAssertEqual(reported.map(\.0), [item])
        XCTAssertEqual(reported.first?.1, chip.convert(chip.bounds, to: surface))
    }

    func test_idleRowLongPress_forwardsFromTheCandidateRow() {
        let surface = CandidateSurfaceView(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        var toggles = 0
        surface.onIdleRowLongPressed = { toggles += 1 }
        surface.showIdleWords([IosNextWordItem(text: "ទៅ", learned: false)], onTap: { _ in }, onLongPress: { _, _ in })
        surface.layoutIfNeeded()
        let chip = surface.candidateRow.idleWordChips[0]

        surface.candidateRow.idleWordLongPressed(
            at: chip.convert(CGPoint(x: chip.bounds.midX, y: chip.bounds.midY), to: surface.candidateRow)
        )

        XCTAssertEqual(toggles, 1)
    }

    private func makeState(phrases: [String], candidates: [String], segmentEditActive: Bool = false) -> IosRenderState {
        IosRenderState(
            candidates: candidates, selectedIndex: nil, preedit: "", segments: [],
            focusedSegmentIndex: nil, commitText: nil, segmentEditActive: segmentEditActive, segmentEditIndex: nil,
            phraseCandidates: phrases.map {
                IosPhraseCandidate(text: $0, segments: [], fromModel: false, lexiconVerified: true)
            },
            selectedPhraseIndex: 0
        )
    }
}
