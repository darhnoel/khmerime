package com.khmerime.input

// RoutingTextProxy
// ================
// The input handler's one TextProxy. It edits the app's field (`app`, an InputConnectionProxy in
// the service) or, while `searching`, the emoji search field (`buffer`). The handler never knows
// which: the same typing flow fills both.
class RoutingTextProxy(
    val app: TextProxy,
    val buffer: EmojiSearchBuffer = EmojiSearchBuffer(),
) : TextProxy {

    var searching = false

    private val target: TextProxy get() = if (searching) buffer else app

    override fun insertText(text: String) = target.insertText(text)
    override fun deleteBackward() = target.deleteBackward()
    override fun deleteBackward(count: Int) = target.deleteBackward(count)
    override fun deleteAround(before: Int, after: Int) = target.deleteAround(before, after)
    override val textBeforeCursor: String? get() = target.textBeforeCursor
    override val textAfterCursor: String? get() = target.textAfterCursor
    override fun moveCaret(offset: Int) = target.moveCaret(offset)
    override fun moveCaretOneCluster(offset: Int) = target.moveCaretOneCluster(offset)
    override val selectedText: String? get() = target.selectedText
    override fun deleteSelection() = target.deleteSelection()
    override fun performEditorAction(actionId: Int): Boolean = target.performEditorAction(actionId)
    override fun sendEnterKey() = target.sendEnterKey()
}
