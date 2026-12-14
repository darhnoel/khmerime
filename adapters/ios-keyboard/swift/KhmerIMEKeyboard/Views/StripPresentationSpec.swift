import UIKit

enum StripPresentationSpec {

    private static let romanRowSeparator = " · "

    static func romanRowText(state: IosRenderState, romanBuffer: String) -> String {
        if state.segmentEditActive {
            return editModeText(state)
        } else if state.segments.isEmpty {
            return romanBuffer
        } else {
            return state.segments.map { $0.input }.joined(separator: romanRowSeparator)
        }
    }

    // The character offset into `romanRowText` where the caret goes. The cursor counts roman
    // letters only, so each " · " before it adds to the offset; a cursor on a segment boundary
    // sits after the letter it follows. Nil when there is no cursor, in Segment Edit Mode, or
    // when the cursor is past the roman the row shows.
    static func romanRowCaretOffset(state: IosRenderState, romanBuffer: String, cursor: Int?) -> Int? {
        guard let cursor, cursor >= 0, !state.segmentEditActive else { return nil }
        if state.segments.isEmpty { return cursor <= romanBuffer.count ? cursor : nil }
        var start = 0
        for (index, segment) in state.segments.enumerated() {
            let end = start + segment.input.count
            if cursor <= end { return cursor + index * romanRowSeparator.count }
            start = end
        }
        return nil
    }

    // The roman row text, in `attributes`, with a `|` in `caretColor` at `caretOffset`; no `|`
    // when there is no caret.
    static func romanRowAttributed(
        text: String,
        caretOffset: Int?,
        caretColor: UIColor,
        attributes: [NSAttributedString.Key: Any]
    ) -> NSAttributedString {
        guard let caretOffset, caretOffset <= text.count else {
            return NSAttributedString(string: text, attributes: attributes)
        }
        let split = text.index(text.startIndex, offsetBy: caretOffset)
        var caretAttributes = attributes
        caretAttributes[.foregroundColor] = caretColor
        let result = NSMutableAttributedString(string: String(text[..<split]), attributes: attributes)
        result.append(NSAttributedString(string: "|", attributes: caretAttributes))
        result.append(NSAttributedString(string: String(text[split...]), attributes: attributes))
        return result
    }

    static func segmentKhmerTexts(state: IosRenderState) -> [String] {
        state.segments.map { $0.output }
    }

    static func focusedSegmentIndex(state: IosRenderState) -> Int? {
        state.segments.firstIndex(where: { $0.focused })
    }

    // True when word candidate `index` is a saved personal word (★). Tolerates a render state
    // without the parallel flags.
    static func isPersonalCandidate(state: IosRenderState, index: Int) -> Bool {
        state.candidatePersonal.indices.contains(index) && state.candidatePersonal[index]
    }

    // The roman a word candidate was matched on: the focused segment's roman, else the whole
    // composition. Forget on a ★ chip removes the saved word for this roman.
    static func candidateRoman(state: IosRenderState) -> String {
        guard let focused = state.focusedSegmentIndex.map({ Int($0) }), state.segments.indices.contains(focused) else {
            return state.preedit
        }
        return state.segments[focused].input
    }

    // The roman of phrase candidate `index` (its segments' roman joined); empty when there is none.
    static func phraseRoman(state: IosRenderState, index: Int) -> String {
        guard state.phraseCandidates.indices.contains(index) else { return "" }
        return state.phraseCandidates[index].segments.map(\.input).joined()
    }

    // True when the reading the strip shows is a saved personal word, so the strip draws its ★
    // (the Phrase Wheel leaves the selected reading out). Segment Edit Mode marks its word
    // candidates instead.
    static func stripShowsPersonal(state: IosRenderState) -> Bool {
        if state.segmentEditActive { return false }
        if !state.segments.isEmpty {
            let selected = Int(state.selectedPhraseIndex)
            return state.phraseCandidates.indices.contains(selected) && state.phraseCandidates[selected].personal
        }
        guard !state.candidates.isEmpty else { return false }
        return isPersonalCandidate(state: state, index: state.selectedIndex.map { Int($0) } ?? 0)
    }

    private static func editModeText(_ state: IosRenderState) -> String {
        let editIdx = state.segmentEditIndex.map { Int($0) } ?? 0
        let parts = state.segments.enumerated().map { i, seg in
            i == editIdx ? "[\(seg.input)]" : seg.input
        }
        return "✏ " + parts.joined(separator: " · ")
    }
}
