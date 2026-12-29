import Foundation

// ForgetFlow
// ==========
// The Forget card and its Undo notice as pure state (the Android ForgetFlow). A long-press on a
// learned word in the next-word row, or on a ★ chip while composing, opens the card (⊘ បំភ្លេច).
// Forget runs `forget`; once it reports what puts the word back, the row shows
// "បានបំភ្លេច X · មិនធ្វើវិញ" for `forgetUndoInterval`, and Undo runs that restore once. Built-in
// words open no card. The views draw what `onChange` reports.
//
// The card forgets from the context it opened in, so anything that may move that context closes
// it: a key or a tap elsewhere on the keyboard (`reset`), a new next-word row (`rowChanged`), and
// a field whose text before the caret changed (`textChanged`). `reset` and `textChanged` end the
// notice and its Undo too.

// How long Undo stays on offer after a forget.
let forgetUndoInterval: TimeInterval = 4

// What the card forgets: the learned pair from the row's context to `word`, or a saved personal
// word.
enum ForgetTarget: Equatable {
    case learned(word: String)
    case saved(PersonalWord)

    var word: String {
        switch self {
        case .learned(let word): return word
        case .saved(let saved): return saved.khmer
        }
    }
}

enum ForgetUi: Equatable {
    case hidden
    case card(ForgetTarget)
    // `target` was forgotten; Undo puts it back.
    case notice(ForgetTarget)
    // A sentence with no Undo, from another part of the keyboard.
    case message(String)
}

final class ForgetFlow {

    typealias Restore = () -> Void
    // Runs `block` on main after `delay`; the returned closure cancels it.
    typealias Schedule = (_ delay: TimeInterval, _ block: @escaping () -> Void) -> () -> Void
    // Forgets `target`, then calls `done` on main with what puts it back, or nil when nothing was
    // forgotten.
    typealias Forget = (_ target: ForgetTarget, _ done: @escaping (Restore?) -> Void) -> Void

    private(set) var ui: ForgetUi = .hidden

    private let schedule: Schedule
    private let forget: Forget
    private let context: () -> String?
    private let onChange: (ForgetUi) -> Void

    private var restore: Restore?
    private var cancelExpiry: (() -> Void)?
    // The text before the caret when the card opened.
    private var openedContext: String?
    // Moves on every open, confirm, Undo and reset. A forget that reports back after it moved
    // shows no notice: the person has moved on.
    private var generation = 0

    init(
        schedule: @escaping Schedule,
        forget: @escaping Forget,
        context: @escaping () -> String?,
        onChange: @escaping (ForgetUi) -> Void
    ) {
        self.schedule = schedule
        self.forget = forget
        self.context = context
        self.onChange = onChange
    }

    // A long-press on a next-word item. A learned word opens the card; true when it did.
    @discardableResult
    func longPress(_ item: IosNextWordItem) -> Bool {
        guard item.learned else { return false }
        open(.learned(word: item.text))
        return true
    }

    // A long-press on a ★ chip.
    func longPressSaved(_ word: PersonalWord) {
        open(.saved(word))
    }

    // A tap outside the card closes it.
    func dismiss() {
        if case .card = ui { show(.hidden) }
    }

    // ⊘ បំភ្លេច on the card. The card closes at once; the notice follows when the forget reports.
    func confirm() {
        guard case .card(let target) = ui else { return }
        generation += 1
        let token = generation
        show(.hidden)
        forget(target) { [weak self] undo in
            guard let self, token == self.generation, let undo else { return }
            self.restore = undo
            self.show(.notice(target))
            self.expire(token)
        }
    }

    // Shows `text` where the notice goes, for as long; a key or a changed field ends it too.
    func tell(_ text: String) {
        reset()
        openedContext = context()
        show(.message(text))
        expire(generation)
    }

    // មិនធ្វើវិញ on the notice.
    func undo() {
        guard let undo = restore else { return }
        reset()
        undo()
    }

    // Closes the card, or ends the notice and its Undo.
    func reset() {
        generation += 1
        cancelExpiry?()
        cancelExpiry = nil
        restore = nil
        show(.hidden)
    }

    // A new next-word row landed. An open card closes; the notice stays (the forget's own row
    // lands while it shows).
    func rowChanged() {
        dismiss()
    }

    // The field changed. Different text before the caret ends the card or the notice.
    func textChanged() {
        guard ui != .hidden, context() != openedContext else { return }
        reset()
    }

    private func open(_ target: ForgetTarget) {
        reset()
        openedContext = context()
        show(.card(target))
    }

    private func expire(_ token: Int) {
        cancelExpiry = schedule(forgetUndoInterval) { [weak self] in
            guard let self, token == self.generation else { return }
            self.reset()
        }
    }

    private func show(_ next: ForgetUi) {
        guard next != ui else { return }
        ui = next
        onChange(next)
    }
}
