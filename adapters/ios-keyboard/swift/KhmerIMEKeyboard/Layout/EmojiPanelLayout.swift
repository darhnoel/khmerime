import CoreGraphics

// EmojiPanelLayout
// ================
// The emoji panel sits where the four key rows are: its bottom row has a key row's frame, and the
// grid above it fills the other three rows, eight emoji across, one grid row per key row (the key
// plus its gap), so exactly three grid rows show.

struct EmojiPanelLayout {
    static let columns = 8

    let keyRowHeight: CGFloat
    let cellHeight: CGFloat

    init(metrics: KeyboardLayoutMetrics) {
        let keys = metrics.idleKeyboardHeight - metrics.keyTopInset - metrics.keyBottomInset - 3 * metrics.rowSpacing
        keyRowHeight = keys / 4
        cellHeight = keyRowHeight + metrics.rowSpacing
    }

    var gridHeight: CGFloat { 3 * cellHeight }

    /// The section showing at the top of the grid: the last one whose first row has reached the top.
    static func currentSection(sectionTops: [CGFloat], offset: CGFloat) -> Int? {
        guard !sectionTops.isEmpty else { return nil }
        return sectionTops.lastIndex { $0 <= offset + 0.5 } ?? 0
    }
}
