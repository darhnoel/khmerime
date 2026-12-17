import Foundation

// EmojiSupport
// ============
// The newest emoji version the phone's emoji font draws, by iOS version: newer emoji would show as
// empty boxes, so the panel and the search hide them.

enum EmojiSupport {
    // (iOS major, minor) → the emoji version that release brought. Below the first row: its value.
    private static let table: [(os: (Int, Int), emoji: EmojiVersion)] = [
        ((16, 0), EmojiVersion(14, 0)),
        ((16, 4), EmojiVersion(15, 0)),
        ((17, 4), EmojiVersion(15, 1)),
        ((18, 4), EmojiVersion(16, 0)),
        ((26, 4), EmojiVersion(17, 0)),
    ]

    static func maxEmojiVersion(osMajor: Int, osMinor: Int) -> EmojiVersion {
        table.last { $0.os <= (osMajor, osMinor) }?.emoji ?? table[0].emoji
    }

    /// The running phone's.
    static var current: EmojiVersion {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return maxEmojiVersion(osMajor: os.majorVersion, osMinor: os.minorVersion)
    }
}
