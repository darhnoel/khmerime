import Foundation

enum StripPresentationSpec {

    static func romanRowText(state: IosRenderState, romanBuffer: String) -> String {
        if state.segmentEditActive {
            return editModeText(state)
        } else if state.segments.isEmpty {
            return romanBuffer
        } else {
            return state.segments.map { $0.input }.joined(separator: " · ")
        }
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

// CandidateMarker
// ===============
// The glyph in front of a suggestion: ★ for a saved personal word (accent orange), ✦ for a
// phrase from the optional model provider (red while the Lexicon has not verified it). ★ wins.
enum CandidateMarker: Equatable {
    case personal
    case modelUnverified
    case model

    static func forChip(personal: Bool, fromModel: Bool, lexiconVerified: Bool) -> CandidateMarker? {
        if personal { return .personal }
        if fromModel { return lexiconVerified ? .model : .modelUnverified }
        return nil
    }

    var glyph: String {
        switch self {
        case .personal: return "★ "
        case .modelUnverified, .model: return "✦ "
        }
    }

    // The marked chip text: the glyph, then the suggestion.
    static func marked(_ text: String, _ marker: CandidateMarker?) -> String {
        (marker?.glyph ?? "") + text
    }
}
