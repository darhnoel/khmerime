import Foundation

// SuggestionRowSpec
// =================
// What the word row (row 2) of the idle Khmer keyboard shows: the next-word row's words, or the
// digits when there is no row, the row is the digits row or has no words, or next-word is
// turned off.
// Mirrors the Android SuggestionRowSpec.

enum RowContent: Equatable {
    case digits
    case words([IosNextWordItem])
}

enum SuggestionRowSpec {
    // The session caps a row at 8 words; the row scrolls sideways, so all of them show.
    static let maxItems = 8

    static func content(row: IosNextWordRow?, nextWordEnabled: Bool, maxItems: Int = maxItems) -> RowContent {
        guard let row, nextWordEnabled, row.kind != .digits, !row.items.isEmpty else { return .digits }
        return .words(Array(row.items.prefix(maxItems)))
    }
}
