import UIKit

// TextProxy
// =========
// The UITextDocumentProxy operations KeyboardInputHandler needs.
// Keeping this to a minimal protocol lets tests inject a MockTextProxy
// instead of a real UITextDocumentProxy (which requires a running
// keyboard extension process).

protocol TextProxy: AnyObject {
    func insertText(_ text: String)
    func deleteBackward()
    var documentContextBeforeInput: String? { get }
    var documentContextAfterInput: String? { get }
    // Moves the app's text caret; the offset counts UTF-16 units, negative = left.
    func adjustTextPosition(byCharacterOffset offset: Int)
}

// UITextDocumentProxy is itself a protocol, so we can't conform it directly.
// DocumentProxyWrapper bridges the real proxy to TextProxy for the handler.
final class DocumentProxyWrapper: TextProxy {
    private let inner: UITextDocumentProxy
    init(_ proxy: UITextDocumentProxy) { inner = proxy }
    func insertText(_ text: String) { inner.insertText(text) }
    func deleteBackward() { inner.deleteBackward() }
    var documentContextBeforeInput: String? { inner.documentContextBeforeInput }
    var documentContextAfterInput: String? { inner.documentContextAfterInput }
    func adjustTextPosition(byCharacterOffset offset: Int) {
        inner.adjustTextPosition(byCharacterOffset: offset)
    }
}
