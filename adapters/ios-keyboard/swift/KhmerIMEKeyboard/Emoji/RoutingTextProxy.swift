import Foundation

// RoutingTextProxy
// ================
// The input handler's one TextProxy (its `proxy` is fixed at init). It points at the app's text
// field, or at the emoji search field while the person types a search, so the same handler and
// session spell the query. Learning is off while it points at the search.

final class RoutingTextProxy: TextProxy {
    enum Target {
        case app
        case search
    }

    let app: TextProxy
    let search = EmojiSearchBuffer()
    var target: Target = .app

    init(app: TextProxy) {
        self.app = app
    }

    private var current: TextProxy { target == .app ? app : search }

    func insertText(_ text: String) { current.insertText(text) }
    func deleteBackward() { current.deleteBackward() }
    var documentContextBeforeInput: String? { current.documentContextBeforeInput }
    var documentContextAfterInput: String? { current.documentContextAfterInput }
    func adjustTextPosition(byCharacterOffset offset: Int) { current.adjustTextPosition(byCharacterOffset: offset) }
    var allowsLearning: Bool { target == .app && app.allowsLearning }
}
