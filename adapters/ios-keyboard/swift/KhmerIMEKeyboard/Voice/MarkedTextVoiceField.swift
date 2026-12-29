import UIKit

// MarkedTextVoiceField
// ====================
// The app's text field for spoken words. Words that can still change are marked text, which the
// app underlines.
//
// The app reports its text late, so a report can show the field as it was before the newest
// words. Every state sent is kept until a later one has arrived; a report that matches none of
// them means that the app changed the text or moved the caret.

final class MarkedTextVoiceField: VoiceField {
    private enum State {
        case start(String)
        case words(String)
    }

    private let context: () -> String?
    private let mark: (String) -> Void
    private let insert: (String) -> Void
    private let unmark: () -> Void
    private var sent: [State] = []
    private static let limit = 64

    init(context: @escaping () -> String?, mark: @escaping (String) -> Void,
         insert: @escaping (String) -> Void, unmark: @escaping () -> Void) {
        self.context = context
        self.mark = mark
        self.insert = insert
        self.unmark = unmark
    }

    convenience init(_ proxy: UITextDocumentProxy) {
        self.init(
            context: { proxy.documentContextBeforeInput },
            mark: { proxy.setMarkedText($0, selectedRange: NSRange(location: $0.utf16.count, length: 0)) },
            insert: { proxy.insertText($0) },
            unmark: { proxy.unmarkText() }
        )
    }

    var characterBeforeCaret: Character? { context()?.last }

    func compose(_ text: String) {
        if sent.isEmpty { sent = [.start(context() ?? "")] }
        sent.append(.words(text))
        if sent.count > Self.limit { sent.removeFirst() }
        mark(text)
    }

    // Inserting replaces the marked text and leaves the caret after it. New marked text that is
    // unmarked at once can vanish, or end up behind the next key.
    func commit(_ text: String) {
        guard !text.isEmpty else {
            mark("")
            return finishComposing()
        }
        insert(text)
        sent = []
    }

    func finishComposing() {
        unmark()
        sent = []
    }

    var hasWords: Bool {
        let now = context() ?? ""
        guard let arrived = sent.lastIndex(where: { Self.matches($0, now) }) else { return false }
        sent.removeFirst(arrived)
        return true
    }

    private static func matches(_ state: State, _ now: String) -> Bool {
        switch state {
        case .start(let text): return now == text
        // A long text is reported from somewhere in the middle.
        case .words(let text): return now.hasSuffix(text) || (!now.isEmpty && text.hasSuffix(now))
        }
    }
}
