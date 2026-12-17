import Foundation

// EmojiRecents
// ============
// The emoji typed last, most recent first, no repeats, at most three grid rows. Kept in the
// keyboard extension's own UserDefaults (not the App Group: the app never reads them).

enum EmojiRecents {
    static let limit = 24

    static func adding(_ emoji: String, to list: [String]) -> [String] {
        [emoji] + list.filter { $0 != emoji }.prefix(limit - 1)
    }
}

struct EmojiRecentsStore {
    static let key = "emoji_recents"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> [String] {
        Array((defaults.stringArray(forKey: Self.key) ?? []).prefix(EmojiRecents.limit))
    }

    func save(_ list: [String]) {
        defaults.set(Array(list.prefix(EmojiRecents.limit)), forKey: Self.key)
    }
}
