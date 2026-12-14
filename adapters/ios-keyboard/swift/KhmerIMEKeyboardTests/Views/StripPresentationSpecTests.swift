import XCTest
@testable import KhmerIMEKeyboard

final class StripPresentationSpecTests: XCTestCase {

    // MARK: - romanRowText — no segments

    func test_romanRowText_noSegments_returnsRomanBuffer() {
        let state = makeState(segments: [])
        XCTAssertEqual(StripPresentationSpec.romanRowText(state: state, romanBuffer: "nhom"), "nhom")
    }

    func test_romanRowText_withSegments_joinsInputsWithDot() {
        let state = makeState(segments: [
            seg(input: "nhom", output: "ខ្ញុំ", focused: false),
            seg(input: "ttov", output: "ទៅ", focused: false),
        ])
        XCTAssertEqual(
            StripPresentationSpec.romanRowText(state: state, romanBuffer: ""),
            "nhom · ttov"
        )
    }

    func test_romanRowText_inEditMode_wrapsEditedSegmentInBrackets() {
        let state = makeState(
            segments: [
                seg(input: "nhom", output: "ខ្ញុំ", focused: false),
                seg(input: "ttov", output: "ទៅ", focused: true),
            ],
            segmentEditActive: true,
            segmentEditIndex: 1
        )
        XCTAssertEqual(
            StripPresentationSpec.romanRowText(state: state, romanBuffer: ""),
            "✏ nhom · [ttov]"
        )
    }

    // MARK: - romanRowCaretOffset

    func test_romanRowCaretOffset_flatRoman() {
        XCTAssertEqual(
            StripPresentationSpec.romanRowCaretOffset(state: makeState(segments: []), romanBuffer: "knhomtouphsar", cursor: 8),
            8
        )
    }

    func test_romanRowCaretOffset_skipsTheSeparator() {
        XCTAssertEqual(
            StripPresentationSpec.romanRowCaretOffset(state: segs("knhom", "touphsar"), romanBuffer: "knhomtouphsar", cursor: 8),
            11
        )
    }

    func test_romanRowCaretOffset_onABoundarySitsAfterTheLetter() {
        XCTAssertEqual(
            StripPresentationSpec.romanRowCaretOffset(state: segs("knhom", "touphsar"), romanBuffer: "knhomtouphsar", cursor: 5),
            5
        )
        XCTAssertEqual(
            StripPresentationSpec.romanRowCaretOffset(state: segs("knhom", "tov", "phsar"), romanBuffer: "knhomtovphsar", cursor: 8),
            11
        )
    }

    func test_romanRowCaretOffset_atTheStart() {
        XCTAssertEqual(
            StripPresentationSpec.romanRowCaretOffset(state: segs("knhom", "tov"), romanBuffer: "knhomtov", cursor: 0),
            0
        )
    }

    func test_romanRowCaretOffset_noCaret() {
        XCTAssertNil(StripPresentationSpec.romanRowCaretOffset(state: makeState(segments: []), romanBuffer: "abc", cursor: nil))
        XCTAssertNil(StripPresentationSpec.romanRowCaretOffset(
            state: segs("ab", "c", segmentEditActive: true, segmentEditIndex: 0), romanBuffer: "abc", cursor: 1))
        XCTAssertNil(StripPresentationSpec.romanRowCaretOffset(state: segs("ab"), romanBuffer: "abcd", cursor: 3),
            "a stale, shorter state has no place for the caret")
    }

    // MARK: - segmentKhmerTexts

    func test_segmentKhmerTexts_noSegments_returnsEmpty() {
        let state = makeState(segments: [])
        XCTAssertEqual(StripPresentationSpec.segmentKhmerTexts(state: state), [])
    }

    func test_segmentKhmerTexts_returnsOutputsInOrder() {
        let state = makeState(segments: [
            seg(input: "nhom", output: "ខ្ញុំ", focused: false),
            seg(input: "ttov", output: "ទៅ", focused: true),
        ])
        XCTAssertEqual(StripPresentationSpec.segmentKhmerTexts(state: state), ["ខ្ញុំ", "ទៅ"])
    }

    // MARK: - focusedSegmentIndex

    func test_focusedSegmentIndex_noSegments_returnsNil() {
        let state = makeState(segments: [])
        XCTAssertNil(StripPresentationSpec.focusedSegmentIndex(state: state))
    }

    func test_focusedSegmentIndex_returnsIndexOfFocusedSegment() {
        let state = makeState(segments: [
            seg(input: "nhom", output: "ខ្ញុំ", focused: false),
            seg(input: "ttov", output: "ទៅ", focused: true),
            seg(input: "salarien", output: "សាលារៀន", focused: false),
        ])
        XCTAssertEqual(StripPresentationSpec.focusedSegmentIndex(state: state), 1)
    }

    func test_focusedSegmentIndex_noFocusedSegment_returnsNil() {
        let state = makeState(segments: [
            seg(input: "nhom", output: "ខ្ញុំ", focused: false),
            seg(input: "ttov", output: "ទៅ", focused: false),
        ])
        XCTAssertNil(StripPresentationSpec.focusedSegmentIndex(state: state))
    }

    // MARK: - Helpers

    // MARK: - ★ personal words

    func test_personalFlagsReadSafely() {
        let state = IosRenderState(
            candidates: ["ម៉ីលិ", "ម៉ែលី"], candidatePersonal: [true, false], selectedIndex: 0,
            preedit: "meyli", segments: [], focusedSegmentIndex: nil, commitText: nil,
            segmentEditActive: false, segmentEditIndex: nil, phraseCandidates: [], selectedPhraseIndex: 0
        )
        XCTAssertTrue(StripPresentationSpec.isPersonalCandidate(state: state, index: 0))
        XCTAssertFalse(StripPresentationSpec.isPersonalCandidate(state: state, index: 1))
        XCTAssertFalse(StripPresentationSpec.isPersonalCandidate(state: state, index: 5), "missing flags read as not personal")
        XCTAssertFalse(StripPresentationSpec.isPersonalCandidate(state: makeState(segments: []), index: 0),
            "a fixture without candidatePersonal never traps")
    }

    // The Phrase Wheel leaves out the selected reading, so its ★ shows in the strip.
    func test_stripStarsTheReadingItShowsWhenSaved() {
        var saved = makeState(segments: [seg(input: "meyli", output: "ម៉ីលិ", focused: true)])
        saved.phraseCandidates = [
            IosPhraseCandidate(text: "ម៉ីលិ", segments: [], fromModel: false, lexiconVerified: true, personal: true),
            IosPhraseCandidate(text: "ម៉ែលី", segments: [], fromModel: false, lexiconVerified: true),
        ]
        XCTAssertTrue(StripPresentationSpec.stripShowsPersonal(state: saved))
        saved.selectedPhraseIndex = 1
        XCTAssertFalse(StripPresentationSpec.stripShowsPersonal(state: saved))

        var flat = makeState(segments: [])
        flat.candidates = ["ម៉ីលិ"]
        flat.candidatePersonal = [true]
        flat.selectedIndex = 0
        XCTAssertTrue(StripPresentationSpec.stripShowsPersonal(state: flat), "a flat word reads its candidate flag")
        XCTAssertFalse(StripPresentationSpec.stripShowsPersonal(state: makeState(segments: [])))
    }

    func test_personalMarkerWinsOverTheModelMarker() {
        XCTAssertEqual(CandidateMarker.forChip(personal: true, fromModel: true, lexiconVerified: false), .personal)
        XCTAssertEqual(CandidateMarker.personal.glyph, "★ ")
        XCTAssertEqual(CandidateMarker.forChip(personal: false, fromModel: true, lexiconVerified: false), .modelUnverified)
        XCTAssertEqual(CandidateMarker.forChip(personal: false, fromModel: true, lexiconVerified: true), .model)
        XCTAssertNil(CandidateMarker.forChip(personal: false, fromModel: false, lexiconVerified: true))
        XCTAssertEqual(CandidateMarker.marked("ម៉ីលិ", .personal), "★ ម៉ីលិ")
    }

    private func makeState(
        segments: [IosSegmentEntry],
        segmentEditActive: Bool = false,
        segmentEditIndex: Int? = nil
    ) -> IosRenderState {
        IosRenderState(
            candidates: [],
            selectedIndex: nil,
            preedit: "",
            segments: segments,
            focusedSegmentIndex: segments.firstIndex(where: { $0.focused }).map { UInt64($0) },
            commitText: nil,
            segmentEditActive: segmentEditActive,
            segmentEditIndex: segmentEditIndex.map { UInt64($0) },
            phraseCandidates: [],
            selectedPhraseIndex: 0
        )
    }

    private func segs(_ inputs: String..., segmentEditActive: Bool = false, segmentEditIndex: Int? = nil) -> IosRenderState {
        makeState(
            segments: inputs.map { seg(input: $0, output: "", focused: false) },
            segmentEditActive: segmentEditActive,
            segmentEditIndex: segmentEditIndex
        )
    }

    private func seg(input: String, output: String, focused: Bool) -> IosSegmentEntry {
        IosSegmentEntry(output: output, input: input, focused: focused)
    }
}
