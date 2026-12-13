import UIKit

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

extension CandidateMarker {
    // The accent orange of ★ (#e8894e), the same as Android.
    static let personalColor = UIColor(red: 0xE8 / 255, green: 0x89 / 255, blue: 0x4E / 255, alpha: 1)

    // The glyph's colour; nil keeps the text colour.
    var color: UIColor? {
        switch self {
        case .personal: return Self.personalColor
        case .modelUnverified: return .systemRed
        case .model: return nil
        }
    }
}
