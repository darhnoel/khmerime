import XCTest
import UIKit
@testable import KhmerIMEKeyboard

final class CandidateRowViewTests: XCTestCase {

    func test_showQuickAccess_displaysAppleShapedMarkButSelectsRawUnicode() {
        let row = CandidateRowView()
        row.frame = CGRect(x: 0, y: 0, width: 390, height: 44)
        var selected: String?

        row.showQuickAccess(QuickAccessSpec.keyMarks) { selected = $0.commitText }
        row.layoutIfNeeded()

        XCTAssertEqual(visibleLabelTexts(in: row), QuickAccessSpec.keyMarks.map(\.displayText))
        let combiningLabel = visibleLabels(in: row)[8]
        row.handleTap(at: combiningLabel.frame.center, in: combiningLabel.superview!)
        XCTAssertEqual(selected, "៊", "Apple's placeholder circle is display-only")
    }

    func test_quickAccessAndCandidatesUseReadableUnboxedLabelSpacing() {
        let row = CandidateRowView()

        row.showQuickAccess(QuickAccessSpec.keyMarks) { _ in }
        XCTAssertEqual(horizontalStack(in: row).spacing, 13)

        row.render(makeState(candidates: ["ខ្ញុំ", "ញុំ"], selectedIndex: 0))
        XCTAssertEqual(horizontalStack(in: row).spacing, 13)
    }

    func test_quickAccessTouch_usesTextKeyPressedAnimation() {
        let row = CandidateRowView()
        row.showQuickAccess(QuickAccessSpec.keyMarks) { _ in }
        let label = visibleLabels(in: row)[0]
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(true) }

        label.touchesBegan(Set(), with: nil)
        XCTAssertEqual(label.transform.a, 0.92, accuracy: 0.01)
        label.touchesEnded(Set(), with: nil)
        XCTAssertEqual(label.transform.a, 1, accuracy: 0.01)
    }

    // MARK: - Idle words (row 2)

    private let nextWords = ["ខ្ញុំ", "សួស្តី", "អរគុណ", "ទៅ", "មក", "បាន", "មាន", "ជា"]

    private func makeIdleRow(width: CGFloat = 320) -> CandidateRowView {
        CandidateRowView(frame: CGRect(x: 0, y: 0, width: width, height: 44))
    }

    private func items(learned: Set<Int> = []) -> [IosNextWordItem] {
        nextWords.enumerated().map { IosNextWordItem(text: $0.element, learned: learned.contains($0.offset)) }
    }

    private func center(of view: UIView, in row: UIView) -> CGPoint {
        let frame = view.convert(view.bounds, to: row)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    // Each chip holds its word alone and is as wide as the word needs; the row scrolls sideways
    // when the chips overflow.
    func test_candidateRow_showIdleWords_chipsFitTheirWordsAndTheRowScrolls() {
        let row = makeIdleRow()
        row.showIdleWords(items(), onTap: { _ in }, onLongPress: { _, _ in })
        row.layoutIfNeeded()

        let chips = row.idleWordChips
        XCTAssertEqual(chips.map(\.text), nextWords)
        for chip in chips {
            let textWidth = (chip.text! as NSString).size(withAttributes: [.font: chip.font!]).width
            XCTAssertGreaterThanOrEqual(chip.bounds.width, textWidth + 2 * CandidateRowView.wordChipPadding - 0.5,
                "\(chip.text!) must show in full with its padding")
        }
        let scroll = row.idleWordScroll
        XCTAssertFalse(scroll.isHidden)
        XCTAssertFalse(scroll.showsHorizontalScrollIndicator)
        XCTAssertGreaterThan(scroll.contentSize.width, scroll.bounds.width, "eight words overflow 320 pt")
    }

    func test_showIdleWords_resetsScrollToTheStart() {
        let row = makeIdleRow()
        row.showIdleWords(items(), onTap: { _ in }, onLongPress: { _, _ in })
        row.layoutIfNeeded()
        row.idleWordScroll.contentOffset = CGPoint(x: 120, y: 0)

        row.showIdleWords(items(), onTap: { _ in }, onLongPress: { _, _ in })

        XCTAssertEqual(row.idleWordScroll.contentOffset.x, 0)
    }

    func test_idleWordTap_sendsTheWord() {
        let row = makeIdleRow()
        var tapped: [String] = []
        row.showIdleWords(items(), onTap: { tapped.append($0) }, onLongPress: { _, _ in })
        row.layoutIfNeeded()

        row.idleWordTapped(at: center(of: row.idleWordChips[1], in: row))

        XCTAssertEqual(tapped, [nextWords[1]])
    }

    // The frame is in the row's space, so a scrolled row reports where the chip is on screen.
    func test_longPressOnLearnedChip_requestsForgetWithItsFrame() {
        let row = makeIdleRow()
        var requests: [(IosNextWordItem, CGRect)] = []
        var charPickToggles = 0
        row.onIdleRowLongPressed = { charPickToggles += 1 }
        row.showIdleWords(items(learned: [5]), onTap: { _ in }, onLongPress: { requests.append(($0, $1)) })
        row.layoutIfNeeded()
        row.idleWordScroll.contentOffset = CGPoint(x: 60, y: 0)
        let chip = row.idleWordChips[5]
        let expected = chip.convert(chip.bounds, to: row)

        row.idleWordLongPressed(at: center(of: chip, in: row))

        XCTAssertEqual(requests.map(\.0), [IosNextWordItem(text: nextWords[5], learned: true)])
        XCTAssertEqual(requests.first?.1, expected)
        XCTAssertEqual(charPickToggles, 0)
    }

    func test_longPressOnBuiltinChip_keepsTheCharPickToggle() {
        let row = makeIdleRow()
        var requests = 0
        var charPickToggles = 0
        row.onIdleRowLongPressed = { charPickToggles += 1 }
        row.showIdleWords(items(learned: [5]), onTap: { _ in }, onLongPress: { _, _ in requests += 1 })
        row.layoutIfNeeded()

        row.idleWordLongPressed(at: center(of: row.idleWordChips[0], in: row))

        XCTAssertEqual(requests, 0)
        XCTAssertEqual(charPickToggles, 1)
    }

    func test_otherContent_hidesTheIdleWordsAndDigits() {
        let row = makeIdleRow()
        row.showIdleWords(items(), onTap: { _ in }, onLongPress: { _, _ in })
        row.showQuickAccess(QuickAccessSpec.keyMarks) { _ in }
        XCTAssertTrue(row.idleWordScroll.isHidden)

        row.showIdleDigits { _ in }
        XCTAssertTrue(row.idleWordScroll.isHidden)
        row.render(makeState(candidates: ["ក"], selectedIndex: 0))
        XCTAssertTrue(row.idleDigitRow.isHidden)
        XCTAssertEqual(visibleLabelTexts(in: row), ["ក"])

        row.showIdleWords(items(), onTap: { _ in }, onLongPress: { _, _ in })
        row.clear()
        XCTAssertTrue(row.idleWordScroll.isHidden)
        XCTAssertTrue(row.idleDigitRow.isHidden)
        XCTAssertEqual(visibleLabelTexts(in: row), [])
    }

    // MARK: - Idle digits (row 2)

    // Ten digits take the whole visible row at 375 pt and wider, side by side, with no scrolling.
    // (On Android the digits' minimum chip width times ten overflowed the screen.)
    func test_showIdleDigits_tenDigitsShareTheRowWidthAt375AndWider_noScrolling() {
        for width in [375, 390, 428] as [CGFloat] {
            let row = makeIdleRow(width: width)
            row.showIdleDigits { _ in }
            row.layoutIfNeeded()

            let digits = row.idleDigitLabels
            XCTAssertEqual(digits.map(\.text), QuickAccessSpec.digits.map(\.displayText))
            let frames = digits.map { $0.convert($0.bounds, to: row) }
            XCTAssertEqual(frames.count, 10)
            for frame in frames {
                XCTAssertTrue(row.bounds.contains(frame), "\(frame) sits inside the \(width) pt row")
            }
            for (left, right) in zip(frames, frames.dropFirst()) {
                XCTAssertLessThanOrEqual(left.maxX, right.minX + 0.5, "digits sit side by side")
            }
            XCTAssertEqual(frames.map(\.width).reduce(0, +), width, accuracy: 1,
                "the ten digits share the row's whole width")
            let widths = frames.map(\.width)
            XCTAssertLessThanOrEqual(widths.max()! - widths.min()!, 1, "equal shares, to the pixel")
            XCTAssertFalse(row.idleDigitRow.isHidden)
            XCTAssertTrue(row.idleWordScroll.isHidden)
            XCTAssertEqual(row.idleDigitRow.frame, row.bounds)
        }
    }

    func test_showIdleDigits_usesRegular20ptDigitsAndTapSelectsTheDigit() {
        let row = makeIdleRow(width: 375)
        var selected: [String] = []
        row.showIdleDigits { selected.append($0.commitText) }
        row.layoutIfNeeded()

        let regular = UIFont.systemFont(ofSize: 20, weight: .regular)
        XCTAssertEqual(row.idleDigitLabels.map { $0.font.fontName }, Array(repeating: regular.fontName, count: 10))
        XCTAssertEqual(row.idleDigitLabels.map { $0.font.pointSize }, Array(repeating: 20, count: 10))
        let third = row.idleDigitLabels[2]
        row.handleTap(at: third.frame.center, in: third.superview!)
        XCTAssertEqual(selected, ["៣"])
    }

    func test_render_showsOneLabelPerCandidateInOrder() {
        let row = CandidateRowView()

        row.render(makeState(candidates: ["ខ្ញុំ", "ញុំ", "ណុំ"], selectedIndex: 0))

        XCTAssertEqual(visibleLabelTexts(in: row), ["ខ្ញុំ", "ញុំ", "ណុំ"])
    }

    func test_render_prefixesCoengCandidateWithDottedCircleForVisibility() {
        let row = CandidateRowView()

        row.render(makeState(candidates: ["្ក"], selectedIndex: 0))

        XCTAssertEqual(visibleLabelTexts(in: row), ["◌្ក"],
            "candidate row should make leading coeng signs visible without changing the inserted candidate")
    }

    func test_render_highlightsSelectedIndexOnly() {
        let row = CandidateRowView()

        row.render(makeState(candidates: ["ខ្ញុំ", "ញុំ", "ណុំ"], selectedIndex: 1))

        let labels = visibleLabels(in: row)
        XCTAssertEqual(labels.map { $0.textColor }, [.secondaryLabel, .label, .secondaryLabel],
            "only the selected candidate's label should use the highlighted (.label) color")
    }

    func test_render_charPickPresentationUsesUniformRegularLabels() {
        let row = CandidateRowView()

        row.render(makeState(candidates: ["ក", "្ក", "ខ"], selectedIndex: 0), presentation: .charPick)

        let labels = visibleLabels(in: row)
        let regularFontName = UIFont.systemFont(ofSize: 18, weight: .regular).fontName
        XCTAssertEqual(labels.map { $0.textColor }, [.label, .label, .label],
            "CharPick candidates are equally tappable and should not look disabled or lower confidence")
        XCTAssertEqual(labels.map { $0.font.fontName }, [regularFontName, regularFontName, regularFontName],
            "CharPick candidates should not imply a default candidate with semibold text")
    }

    func test_render_reservesVerticalGlyphClearanceForCoengCandidates() {
        let row = CandidateRowView()
        row.frame = CGRect(x: 0, y: 0, width: 300, height: 44)

        row.render(makeState(candidates: ["្ង"], selectedIndex: 0), presentation: .charPick)
        row.layoutIfNeeded()

        let label = visibleLabels(in: row)[0]
        XCTAssertGreaterThanOrEqual(label.bounds.height, label.font.lineHeight + 12,
            "Khmer labels need clearance beyond the nominal font line box for below-base marks")
        XCTAssertGreaterThanOrEqual(label.frame.minY, row.bounds.minY)
        XCTAssertLessThanOrEqual(label.frame.maxY, row.bounds.maxY)
    }

    func test_tapAtPoint_onACandidateLabel_invokesOnCandidateSelected() {
        let row = CandidateRowView()
        row.frame = CGRect(x: 0, y: 0, width: 300, height: 44)
        row.render(makeState(candidates: ["ខ្ញុំ", "ញុំ", "ណុំ"], selectedIndex: 0))
        row.layoutIfNeeded()

        var selected: Int?
        row.onCandidateSelected = { selected = $0 }

        let label = visibleLabels(in: row)[1]
        row.handleTap(at: label.frame.center, in: label.superview!)

        XCTAssertEqual(selected, 1, "tapping the second candidate's label must report index 1")
    }

    func test_tapAtPoint_onEmptyRowSpace_doesNotInvokeOnCandidateSelected() {
        let row = CandidateRowView()
        row.frame = CGRect(x: 0, y: 0, width: 300, height: 44)
        row.render(makeState(candidates: ["ខ្ញុំ"], selectedIndex: 0))
        row.layoutIfNeeded()

        var selected: Int?
        row.onCandidateSelected = { selected = $0 }

        row.handleTap(at: CGPoint(x: 290, y: 22), in: row)

        XCTAssertNil(selected, "tapping empty row space (past the last chip) must not select anything")
    }

    // A long-press on a ★ word candidate reports the saved word: the focused segment's roman and
    // the candidate, with the chip's frame in the row's space.
    func test_longPress_onAStarredCandidate_reportsTheSavedWord() {
        let row = CandidateRowView()
        row.frame = CGRect(x: 0, y: 0, width: 300, height: 44)
        row.render(IosRenderState(
            candidates: ["ម៉ីលិ", "មីលី"], candidatePersonal: [true, false], selectedIndex: 0, preedit: "meylisok",
            segments: [IosSegmentEntry(output: "ម៉ីលិ", input: "meyli", focused: true),
                       IosSegmentEntry(output: "សុខ", input: "sok", focused: false)],
            focusedSegmentIndex: 0, commitText: nil, segmentEditActive: true, segmentEditIndex: 0,
            phraseCandidates: [], selectedPhraseIndex: 0
        ))
        row.layoutIfNeeded()
        var reported: [(PersonalWord, CGRect)] = []
        row.onSavedWordLongPress = { reported.append(($0, $1)) }

        let labels = visibleLabels(in: row)
        row.handleLongPress(at: labels[1].frame.center, in: labels[1].superview!)
        XCTAssertTrue(reported.isEmpty, "a word that is not saved opens no card")

        row.handleLongPress(at: labels[0].frame.center, in: labels[0].superview!)
        XCTAssertEqual(reported.map(\.0), [PersonalWord(roman: "meyli", khmer: "ម៉ីលិ")])
        XCTAssertEqual(reported.first?.1, labels[0].convert(labels[0].bounds, to: row))
    }

    // The long-press begins only on a ★ chip, so a slow press on a plain chip stays a tap and
    // still selects it.
    func test_longPress_beginsOnlyOnAStarredCandidate() {
        let row = CandidateRowView()
        row.frame = CGRect(x: 0, y: 0, width: 300, height: 44)
        row.render(IosRenderState(
            candidates: ["ម៉ីលិ", "មីលី"], candidatePersonal: [true, false], selectedIndex: 0, preedit: "meyli",
            segments: [], focusedSegmentIndex: nil, commitText: nil, segmentEditActive: true, segmentEditIndex: 0,
            phraseCandidates: [], selectedPhraseIndex: 0
        ))
        row.layoutIfNeeded()
        let labels = visibleLabels(in: row)

        XCTAssertTrue(row.savedWordLongPressBegins(at: labels[0].frame.center, in: labels[0].superview!))
        XCTAssertFalse(row.savedWordLongPressBegins(at: labels[1].frame.center, in: labels[1].superview!))
        XCTAssertFalse(row.savedWordLongPressBegins(at: CGPoint(x: 299, y: 22), in: row))
        // The idle word row has its own long-press (a learned word, or the Suggest Character toggle).
        let chipRowPresses = longPresses(in: row).filter { $0.view?.isDescendant(of: row.idleWordScroll) == false }
        XCTAssertTrue(chipRowPresses.allSatisfy { $0.delegate != nil }, "the gate decides where it begins")
        XCTAssertFalse(chipRowPresses.isEmpty)
    }

    private func longPresses(in view: UIView) -> [UILongPressGestureRecognizer] {
        (view.gestureRecognizers ?? []).compactMap { $0 as? UILongPressGestureRecognizer }
            + view.subviews.flatMap { longPresses(in: $0) }
    }

    func test_clear_hidesAllPreviouslyShownLabels() {
        let row = CandidateRowView()
        row.render(makeState(candidates: ["ខ្ញុំ", "ញុំ"], selectedIndex: 0))

        row.clear()

        XCTAssertEqual(visibleLabelTexts(in: row), [],
            "clear() must hide every candidate label that was previously shown")
    }

    func test_render_fewCandidates_centersContentSymmetrically() {
        let row = CandidateRowView()
        row.frame = CGRect(x: 0, y: 0, width: 300, height: 44)
        row.render(makeState(candidates: ["ក"], selectedIndex: 0))
        row.layoutIfNeeded()

        let scroll = scrollView(in: row)
        XCTAssertGreaterThan(scroll.contentInset.left, 8,
            "a single candidate must be centered, not pinned to the left edge")
        XCTAssertEqual(scroll.contentInset.left, scroll.contentInset.right, accuracy: 0.5,
            "the centering inset must be symmetric so the chips sit in the middle")
    }

    func test_render_manyCandidates_usesEdgeInsetForLeftAlignedScroll() {
        let row = CandidateRowView()
        row.frame = CGRect(x: 0, y: 0, width: 300, height: 44)
        let many = (0..<20).map { "ខ្ញុំ\($0)" }
        row.render(makeState(candidates: many, selectedIndex: 0))
        row.layoutIfNeeded()

        let scroll = scrollView(in: row)
        XCTAssertEqual(scroll.contentInset.left, 8, accuracy: 0.5,
            "candidates that overflow the row must use the normal edge inset (left-aligned + scrollable)")
    }

    private func scrollView(in view: UIView) -> UIScrollView {
        for sv in view.subviews {
            if let scroll = sv as? UIScrollView { return scroll }
        }
        fatalError("CandidateRowView must contain a UIScrollView")
    }

    private func horizontalStack(in view: UIView) -> UIStackView {
        guard let stack = findHorizontalStack(in: view) else {
            fatalError("CandidateRowView must contain a horizontal UIStackView")
        }
        return stack
    }

    private func findHorizontalStack(in view: UIView) -> UIStackView? {
        for subview in view.subviews {
            if let stack = subview as? UIStackView, stack.axis == .horizontal { return stack }
            if let stack = findHorizontalStack(in: subview) { return stack }
        }
        return nil
    }

    private func visibleLabels(in view: UIView) -> [UILabel] {
        var result: [UILabel] = []
        for sv in view.subviews {
            if let lbl = sv as? UILabel, !lbl.isHidden { result.append(lbl) }
            result += visibleLabels(in: sv)
        }
        return result
    }

    private func visibleLabelTexts(in view: UIView) -> [String?] {
        var result: [String?] = []
        for sv in view.subviews {
            if let lbl = sv as? UILabel, !lbl.isHidden { result.append(lbl.text) }
            result += visibleLabelTexts(in: sv)
        }
        return result
    }

    private func makeState(candidates: [String], selectedIndex: Int?) -> IosRenderState {
        IosRenderState(
            candidates: candidates,
            selectedIndex: selectedIndex.map { UInt64($0) },
            preedit: "",
            segments: [],
            focusedSegmentIndex: nil,
            commitText: nil,
            segmentEditActive: false,
            segmentEditIndex: nil,
            phraseCandidates: [],
            selectedPhraseIndex: 0
        )
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
