import Foundation

// EmojiSearchBuffer
// =================
// The emoji search field's text: a one-line TextProxy the input handler types into while the
// person searches, so the query is spelled with the normal keys and the normal Khmer typing
// (roman while it is typed, Khmer once committed). The caret counts UTF-16 units, as
// UITextDocumentProxy does. Nothing typed here is learned.

final class EmojiSearchBuffer: TextProxy {
    private(set) var text = ""
    /// UTF-16 offset of the caret.
    private(set) var caret = 0
    /// Called after every edit or caret move.
    var onChange: (() -> Void)?

    func insertText(_ inserted: String) {
        let inserted = inserted.filter { !$0.isNewline }
        guard !inserted.isEmpty else { return }
        let at = index(atUTF16: caret)
        text.insert(contentsOf: inserted, at: at)
        caret += inserted.utf16.count
        onChange?()
    }

    func deleteBackward() {
        guard caret > 0 else { return }
        let end = index(atUTF16: caret)
        let start = text.index(before: end)
        caret -= text[start..<end].utf16.count
        text.removeSubrange(start..<end)
        onChange?()
    }

    var documentContextBeforeInput: String? { String(text[..<index(atUTF16: caret)]) }
    var documentContextAfterInput: String? { String(text[index(atUTF16: caret)...]) }

    func adjustTextPosition(byCharacterOffset offset: Int) {
        let moved = min(max(caret + offset, 0), text.utf16.count)
        guard moved != caret else { return }
        caret = moved
        onChange?()
    }

    var allowsLearning: Bool { false }

    func clear() {
        guard !text.isEmpty || caret != 0 else { return }
        text = ""
        caret = 0
        onChange?()
    }

    private func index(atUTF16 offset: Int) -> String.Index {
        String.Index(utf16Offset: offset, in: text)
    }
}
