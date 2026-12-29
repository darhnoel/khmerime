import Foundation

// VoiceDictation
// ==============
// Puts spoken words into the app's field while the keyboard keeps working. Runs on the main
// thread. Mirrors the Android VoiceDictation.
//
// The words since the last settle are underlined in the field, so they can still change as the
// recognizer hears more. A key first settles them: the recognizer finishes what was said before
// the key, the words are committed, and then the key runs. That keeps "speak, press ។, speak" in
// order. While a word is being typed the sound is ignored.

protocol VoiceField: AnyObject {
    func compose(_ text: String)
    func commit(_ text: String)
    // Keeps the words. A key that follows at once may land before them; `commit` has no such gap.
    func finishComposing()
    var characterBeforeCaret: Character? { get }
    // False when the composed words are no longer just before the caret.
    var hasWords: Bool { get }
}

final class VoiceDictation {
    // With no new words and no key for this long, the microphone turns itself off.
    static let silenceLimit: TimeInterval = 30

    private(set) var isActive = false
    private(set) var loudness = Loudness()
    var isShowingWords: Bool { !shown.isEmpty }
    var elapsed: TimeInterval { isActive ? now() - startedAt : 0 }

    private let recognizer: VoiceRecognizer
    private let field: VoiceField
    // False while the keyboard has its own word in the field.
    private let canWrite: () -> Bool
    private let now: () -> TimeInterval
    private let onActiveChange: (Bool) -> Void

    private var startedAt: TimeInterval = 0
    private var lastActivityAt: TimeInterval = 0
    private var holdUntil: TimeInterval = 0

    // The underlined text in the field, and the character it follows.
    private var shown = ""
    private var before: Character?

    // Something was said since the last settle, maybe with no text yet.
    private var heardSpeech = false
    private var isSettling = false
    private var waiting: [() -> Void] = []

    init(
        recognizer: VoiceRecognizer,
        field: VoiceField,
        canWrite: @escaping () -> Bool,
        now: @escaping () -> TimeInterval,
        onActiveChange: @escaping (Bool) -> Void
    ) {
        self.recognizer = recognizer
        self.field = field
        self.canWrite = canWrite
        self.now = now
        self.onActiveChange = onActiveChange
    }

    func start() {
        guard !isActive else { return }
        shown = ""
        heardSpeech = false
        isSettling = false
        waiting = []
        loudness = Loudness()
        isActive = true
        startedAt = now()
        lastActivityAt = startedAt
        holdUntil = 0
        recognizer.listening = true
        recognizer.start()
        onActiveChange(true)
    }

    // The words said before the tap still land.
    func stop() {
        afterSettling { [weak self] in self?.end() }
    }

    // Voice typing makes way for something else that needs the rows or the field.
    func stopThen(_ action: @escaping () -> Void) {
        guard isActive else { return action() }
        afterSettling { [weak self] in
            self?.end()
            action()
        }
    }

    // ✕: takes back the underlined words, the ones said since the last key.
    func cancel() {
        guard isActive else { return }
        if !shown.isEmpty { field.commit("") }
        shown = ""
        end()
    }

    // The field or the keyboard is going away: the words on screen stay.
    func abandon() {
        guard isActive else { return }
        if !shown.isEmpty { field.finishComposing() }
        shown = ""
        waiting = []
        end()
    }

    // Every key goes through here.
    func beforeKey(_ key: @escaping () -> Void) {
        guard isActive else { return key() }
        afterSettling { [weak self] in
            guard let self else { return }
            lastActivityAt = now()
            key()
        }
    }

    func holdOff(_ seconds: TimeInterval) {
        holdUntil = now() + seconds
    }

    // The app changed the text or moved the caret. Words that are no longer before the caret are
    // done with: writing them again would bring back a message that was just sent.
    func fieldChanged() {
        guard isActive, !shown.isEmpty, !field.hasWords else { return }
        field.finishComposing()
        shown = ""
        heardSpeech = false
        recognizer.restart()
        runWaiting()
    }

    // MARK: - From the recognizer

    func heard(partial text: String) {
        guard isActive, canWrite() else { return }
        let next = joined(text)
        guard next != shown else { return }
        field.compose(next)
        shown = next
        lastActivityAt = now()
    }

    func heard(settled text: String) {
        guard isActive else { return }
        let last = joined(text)
        if !last.isEmpty || !shown.isEmpty { field.commit(last) }
        shown = ""
        runWaiting()
    }

    func heard(level: Float) {
        guard isActive else { return }
        loudness.add(level)
        followTyping()
        if recognizer.listening && loudness.isSpeech { heardSpeech = true }
        if !isSettling && now() - lastActivityAt > Self.silenceLimit { stop() }
    }

    func failed() {
        guard isActive else { return }
        // Keys that waited still come after the words.
        if !shown.isEmpty { if field.hasWords { field.commit(shown) } else { field.finishComposing() } }
        shown = ""
        end()
        runWaiting()
    }

    // MARK: - Private

    private func afterSettling(_ action: @escaping () -> Void) {
        guard isActive else { return }
        if isSettling {
            waiting.append(action)
        } else if !canWrite() || (shown.isEmpty && !heardSpeech) {
            action()
            followTyping()
        } else {
            isSettling = true
            heardSpeech = false
            waiting.append(action)
            recognizer.settle()
        }
    }

    private func runWaiting() {
        isSettling = false
        while !waiting.isEmpty { waiting.removeFirst()() }
        followTyping()
    }

    private func followTyping() {
        if isActive { recognizer.listening = canWrite() && now() >= holdUntil }
    }

    private func joined(_ text: String) -> String {
        guard let first = text.first else { return "" }
        if shown.isEmpty { before = field.characterBeforeCaret }
        return Self.needsSpace(before, first) ? " " + text : text
    }

    private func end() {
        isActive = false
        recognizer.stop()
        onActiveChange(false)
    }

    // Latin words need a space between them; Khmer does not.
    static func needsSpace(_ before: Character?, _ next: Character) -> Bool {
        guard let before else { return false }
        return isLatin(next) && (isLatin(before) || ".,?!".contains(before))
    }

    private static func isLatin(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) }
}
