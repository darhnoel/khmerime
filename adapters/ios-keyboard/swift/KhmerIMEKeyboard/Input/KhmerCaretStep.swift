import Foundation

// KhmerCaretStep
// ==============
// How far one slide step moves the app's text caret: one grapheme cluster, so the caret never
// lands inside an emoji or a combining sequence. Swift's Character also splits a Khmer consonant
// from its coeng subscript (ខ្ញុំ comes out as ខ្ + ញុំ), so a cluster that ends in COENG joins
// the cluster after it. Lengths are UTF-16 units, 0 at the edge.

enum KhmerCaretStep {
    private static let coeng: Unicode.Scalar = "\u{17D2}"

    // Length of the cluster just before the caret; `before` is the text before it.
    static func left(_ before: String) -> Int {
        var cluster = before.endIndex
        guard cluster > before.startIndex else { return 0 }
        cluster = before.index(before: cluster)
        // The cluster ahead of this one ends in COENG: it belongs with the one just taken.
        while cluster > before.startIndex {
            let previous = before.index(before: cluster)
            guard before[previous].unicodeScalars.last == coeng else { break }
            cluster = previous
        }
        return before[cluster...].utf16.count
    }

    // Length of the cluster just after the caret; `after` is the text after it.
    static func right(_ after: String) -> Int {
        var end = after.startIndex
        guard end < after.endIndex else { return 0 }
        repeat {
            let cluster = after[end]
            end = after.index(after: end)
            if cluster.unicodeScalars.last != coeng { break }
        } while end < after.endIndex
        return after[..<end].utf16.count
    }
}
