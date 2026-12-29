// The idle pill's ⚙ and ✎ open the app; ◐ changes the look in place and opens nothing.
// Lives here, not in AppLink.swift, because AppLink is compiled into the app and IdleTool is
// keyboard-only.

extension AppLink {
    init?(tool: IdleTool) {
        switch tool {
        case .settings: self = .settings
        case .savedWords: self = .savedWords
        case .appearance, .globe, .voice: return nil
        }
    }
}
