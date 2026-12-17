import XCTest
import UIKit
@testable import KhmerIMEKeyboard

// PhraseWheelViewTests
// ====================
// The Phrase Wheel (ADR-0015) renders the *alternative* whole-phrase hypotheses —
// the ones other than the selected reading, which the strip shows. Tapping a card
// selects that phrase.

final class PhraseWheelViewTests: XCTestCase {

    func test_render_showsTheAlternativesNotTheTopHypothesis() {
        let wheel = PhraseWheelView()

        wheel.render(makeState(phrases: ["ខ្ញុំទៅសាលា", "ខ្ញុំទៅសាលារៀន", "ខ្ញុំទៅ"]))

        // The top hypothesis (ខ្ញុំទៅសាលា) is the strip's; the wheel shows the rest.
        XCTAssertEqual(visibleLabelTexts(in: wheel), ["ខ្ញុំទៅសាលារៀន", "ខ្ញុំទៅ"])
    }

    func test_singleHypothesis_hasNoAlternativesAndRendersEmpty() {
        let wheel = PhraseWheelView()

        wheel.render(makeState(phrases: ["ខ្ញុំ"]))

        XCTAssertEqual(visibleLabelTexts(in: wheel), [], "one hypothesis → nothing to choose → empty wheel")
        XCTAssertFalse(wheel.hasAlternatives)
    }

    func test_render_excludesSelectedHypothesisNotAlwaysTheTopHypothesis() {
        let wheel = PhraseWheelView()

        wheel.render(makeState(
            phrases: ["ខ្ញុំទៅសាលា", "ខ្ញុំទៅសាលារៀន", "ខ្ញុំទៅ"],
            selectedPhraseIndex: 1
        ))

        XCTAssertEqual(visibleLabelTexts(in: wheel), ["ខ្ញុំទៅសាលា", "ខ្ញុំទៅ"])
        XCTAssertEqual(visibleLabelTags(in: wheel), [0, 2])
    }

    func test_clear_removesAllCards() {
        let wheel = PhraseWheelView()
        wheel.render(makeState(phrases: ["ខ្ញុំ", "ញ៉ម", "ញំ"]))

        wheel.clear()

        XCTAssertEqual(visibleLabelTexts(in: wheel), [])
        XCTAssertFalse(wheel.hasAlternatives)
    }

    func test_unverifiedModelPhrase_coloursOnlyTheStarRed() {
        let wheel = PhraseWheelView()
        let state = IosRenderState(
            candidates: [], selectedIndex: nil, preedit: "", segments: [],
            focusedSegmentIndex: nil, commitText: nil, segmentEditActive: false, segmentEditIndex: nil,
            phraseCandidates: [
                IosPhraseCandidate(text: "គហបតី", segments: [], fromModel: false, lexiconVerified: true),
                IosPhraseCandidate(text: "គហិបតី", segments: [], fromModel: true, lexiconVerified: false),
            ],
            selectedPhraseIndex: 0
        )

        wheel.render(state)

        let label = visibleLabels(in: wheel).first
        XCTAssertEqual(label?.attributedText?.string, "✦ គហិបតី")
        XCTAssertEqual(label?.attributedText?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor,
            .systemRed, "the unverified model marker must be red")
        XCTAssertEqual(label?.attributedText?.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? UIColor,
            .label, "the Khmer suggestion itself must keep the normal text colour")
    }

    // A long-press on a ★ card reports the saved word: the phrase's roman (its segments' roman
    // joined) and its Khmer. Other cards open no Forget card.
    func test_longPress_onAStarredCard_reportsTheSavedWord() {
        let wheel = PhraseWheelView()
        wheel.frame = CGRect(x: 0, y: 0, width: 300, height: 44)
        wheel.render(IosRenderState(
            candidates: [], selectedIndex: nil, preedit: "meyli", segments: [],
            focusedSegmentIndex: nil, commitText: nil, segmentEditActive: false, segmentEditIndex: nil,
            phraseCandidates: [
                IosPhraseCandidate(text: "មីលី", segments: [], fromModel: false, lexiconVerified: true),
                IosPhraseCandidate(text: "ម៉ីលិ",
                                   segments: [IosSegmentEntry(output: "ម៉ី", input: "mey", focused: false),
                                              IosSegmentEntry(output: "លិ", input: "li", focused: false)],
                                   fromModel: false, lexiconVerified: true, personal: true),
                IosPhraseCandidate(text: "មេលី", segments: [], fromModel: false, lexiconVerified: true),
            ],
            selectedPhraseIndex: 0
        ))
        wheel.layoutIfNeeded()
        var reported: [(PersonalWord, CGRect)] = []
        wheel.onSavedWordLongPress = { reported.append(($0, $1)) }

        let labels = visibleLabels(in: wheel)
        wheel.handleLongPress(at: CGPoint(x: labels[1].frame.midX, y: labels[1].frame.midY), in: labels[1].superview!)
        XCTAssertTrue(reported.isEmpty, "a plain card opens no Forget card")

        wheel.handleLongPress(at: CGPoint(x: labels[0].frame.midX, y: labels[0].frame.midY), in: labels[0].superview!)
        XCTAssertEqual(reported.map(\.0), [PersonalWord(roman: "meyli", khmer: "ម៉ីលិ")])
        XCTAssertEqual(reported.first?.1, labels[0].convert(labels[0].bounds, to: wheel))

    }

    // Holding a plain card puts that phrase in at once: it reports the card's Phrase Candidate
    // index (the tap selects it, the hold commits it). A ★ card keeps its Forget card.
    func test_longPress_onAPlainCard_commitsThatPhrase() {
        let wheel = PhraseWheelView()
        wheel.frame = CGRect(x: 0, y: 0, width: 300, height: 44)
        wheel.render(IosRenderState(
            candidates: [], selectedIndex: nil, preedit: "meyli", segments: [],
            focusedSegmentIndex: nil, commitText: nil, segmentEditActive: false, segmentEditIndex: nil,
            phraseCandidates: [
                IosPhraseCandidate(text: "មីលី", segments: [], fromModel: false, lexiconVerified: true),
                IosPhraseCandidate(text: "ម៉ីលិ", segments: [], fromModel: false, lexiconVerified: true, personal: true),
                IosPhraseCandidate(text: "មេលី", segments: [], fromModel: false, lexiconVerified: true),
            ],
            selectedPhraseIndex: 0
        ))
        wheel.layoutIfNeeded()
        var committed: [Int] = []
        var forgotten: [PersonalWord] = []
        wheel.onPhraseCommitted = { committed.append($0) }
        wheel.onSavedWordLongPress = { word, _ in forgotten.append(word) }

        let labels = visibleLabels(in: wheel)
        let plain = CGPoint(x: labels[1].frame.midX, y: labels[1].frame.midY)
        let starred = CGPoint(x: labels[0].frame.midX, y: labels[0].frame.midY)

        XCTAssertTrue(wheel.longPressBegins(at: plain, in: labels[1].superview!), "a hold on any card begins")
        wheel.handleLongPress(at: plain, in: labels[1].superview!)
        XCTAssertEqual(committed, [2], "the hold commits that card's phrase (index 2: មេលី)")
        XCTAssertTrue(forgotten.isEmpty)

        wheel.handleLongPress(at: starred, in: labels[0].superview!)
        XCTAssertEqual(committed, [2], "a ★ card does not commit")
        XCTAssertEqual(forgotten.map(\.khmer), ["ម៉ីលិ"], "a ★ card keeps its Forget card")
    }

    // MARK: - Helpers

    private func makeState(phrases: [String], selectedPhraseIndex: UInt64 = 0) -> IosRenderState {
        IosRenderState(
            candidates: [],
            selectedIndex: nil,
            preedit: "",
            segments: [],
            focusedSegmentIndex: nil,
            commitText: nil,
            segmentEditActive: false,
            segmentEditIndex: nil,
            phraseCandidates: phrases.map {
                IosPhraseCandidate(text: $0, segments: [], fromModel: false, lexiconVerified: true)
            },
            selectedPhraseIndex: selectedPhraseIndex
        )
    }

    private func visibleLabelTexts(in view: UIView) -> [String?] {
        var result: [String?] = []
        for sub in view.subviews {
            if let label = sub as? UILabel, !label.isHidden { result.append(label.text) }
            result += visibleLabelTexts(in: sub)
        }
        return result
    }

    private func visibleLabels(in view: UIView) -> [UILabel] {
        var result: [UILabel] = []
        for sub in view.subviews {
            if let label = sub as? UILabel, !label.isHidden { result.append(label) }
            result += visibleLabels(in: sub)
        }
        return result
    }

    private func visibleLabelTags(in view: UIView) -> [Int] {
        var result: [Int] = []
        for sub in view.subviews {
            if let label = sub as? UILabel, !label.isHidden { result.append(label.tag) }
            result += visibleLabelTags(in: sub)
        }
        return result
    }
}
