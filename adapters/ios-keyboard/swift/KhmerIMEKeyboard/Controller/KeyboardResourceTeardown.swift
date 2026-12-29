import UIKit

// Tag identifying the next-keyboard globe button, shared by the layer factory,
// the controller (visibility + wiring), and teardown. A top-level constant so
// it is reachable from the test target too (which compiles teardown without the
// controller).
let globeKeyViewTag = 999

enum KeyboardResourceTeardown {
    // Drops every UI callback the controller gave the handler, so queued session work that lands
    // after teardown reaches no view.
    static func releaseCallbacks(of handler: KeyboardInputHandler) {
        handler.onTransition = nil
        handler.onRender = nil
        handler.onStripClear = nil
        handler.onEnglishModeChanged = nil
        handler.onShiftChanged = nil
        handler.onEnglishSuggestions = nil
        handler.onSpellChanged = nil
        handler.onNextWordRow = nil
    }

    // Drops the emoji flow's links to the controller.
    static func releaseCallbacks(of flow: EmojiFlow) {
        flow.onChange = nil
        flow.currentDocument = { nil }
    }

    static func releaseInteractions(in view: UIView) {
        releaseInteraction(on: view)
        view.subviews.forEach { releaseInteractions(in: $0) }
    }

    private static func releaseInteraction(on view: UIView) {
        view.gestureRecognizers?.forEach { view.removeGestureRecognizer($0) }

        if let control = view as? UIControl {
            control.removeTarget(nil, action: nil, for: .allEvents)
        }

        if let key = view as? GlassKeyButton {
            key.onPress = nil
            key.onPreviewChanged = nil
            key.onHintLongPress = nil
        }

        if let backspace = view as? BackspaceButton {
            backspace.onTap = nil
            backspace.onHoldFire = nil
            backspace.onHoldEnd = nil
        }

        // The globe is a plain button wired via addTarget for .allTouchEvents
        // (next-keyboard handling); drop that target so nothing retains the
        // controller after teardown.
        if let globe = view as? UIButton, globe.tag == globeKeyViewTag {
            globe.removeTarget(nil, action: nil, for: .allTouchEvents)
        }

        if let strip = view as? StripView {
            strip.onKhmerRowTapped = nil
            strip.onKhmerRowLongPressed = nil
            strip.onSegmentFocused = nil
        }

        if let root = view as? KeyboardRootView {
            root.onSavedForgetRequest = nil
        }

        if let card = view as? ForgetCardView {
            card.onForget = nil
            card.onDismiss = nil
            card.onUndo = nil
        }

        if let surface = view as? CandidateSurfaceView {
            surface.onSavedWordLongPress = nil
            surface.onIdleRowLongPressed = nil
        }

        if let candidateRow = view as? CandidateRowView {
            candidateRow.onCandidateSelected = nil
            candidateRow.onSavedWordLongPress = nil
            candidateRow.onIdleRowLongPressed = nil
        }

        if let panel = view as? EmojiPanelView {
            panel.onEmoji = nil
            panel.onABC = nil
        }

        if let searchBar = view as? EmojiSearchBarView {
            searchBar.onTap = nil
        }

        if let searchField = view as? EmojiSearchFieldView {
            searchField.onBack = nil
        }

        if let recorder = view as? VoiceRecorderView {
            recorder.onCancel = nil
            recorder.onStop = nil
        }

        if let wheel = view as? PhraseWheelView {
            wheel.onPhraseSelected = nil
            wheel.onPhraseCommitted = nil
            wheel.onSavedWordLongPress = nil
        }
    }
}
