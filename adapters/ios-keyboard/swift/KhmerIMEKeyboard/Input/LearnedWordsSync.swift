import Foundation

// LearnedWordsSync
// ================
// Moves the learned words between the session and LearnedWordsStore. The session is read and
// written on the session queue (KeyboardDispatcher.onSession); the file is read and written on
// `io`, one serial queue that keeps every store call in order and off the main thread (an atomic
// write syncs the file to flash). Same contract as Android's LearnedWordsSync.
//
// The keyboard drops its session whenever it hides and builds a new one when it shows again (see
// KeyboardViewController). `kept` holds the session's learned words as of the last load or save,
// and `carry` starts the new session from them, so learning survives the rebuild even when the
// file cannot be written (no Full Access).
//
// Saves wait for the first load: until the session has read the file, its learned words lack
// the file's, and writing them would replace the file.

final class LearnedWordsSync {

    // One queue for the learned-words file, shared by every keyboard controller in the process.
    static let fileQueue = DispatchQueue(label: "com.khmerime.learned-words", qos: .utility)

    private let store: LearnedWordsStore
    private let io: (@escaping () -> Void) -> Void
    private let lock = NSLock()
    private var kept: String?
    // The first load has finished (the file adopted, or found unchanged).
    private var loaded = false

    init(
        store: LearnedWordsStore,
        io: @escaping (@escaping () -> Void) -> Void = { LearnedWordsSync.fileQueue.async(execute: $0) }
    ) {
        self.store = store
        self.io = io
    }

    // Starts a newly built session from the learned words the previous one had. Call before the
    // session is shared with a handler.
    func carry(into session: KeyboardSession) {
        guard let words = keptWords() else { return }
        session.setLearnedWords(words)
    }

    // Hands the session the file when it changed since the store last looked (the first look
    // included; the app's Forget card may have cleared it). `adopted` runs on main once the session
    // holds the file's words; an unchanged file adopts nothing and `adopted` does not run.
    func load(
        into session: KeyboardSession,
        dispatcher: KeyboardDispatcher,
        adopted: (() -> Void)? = nil
    ) {
        io {
            guard let words = self.store.loadIfChanged() else {
                self.markLoaded()
                return
            }
            dispatcher.onSession {
                self.adopt(words, into: session)
                self.markLoaded()
                guard let adopted else { return }
                dispatcher.onMain(adopted)
            }
        }
    }

    // Writes the learned words when they changed since the last save. A file changed on disk since
    // the last look wins: the session takes its contents instead.
    func save(from session: KeyboardSession, dispatcher: KeyboardDispatcher) {
        dispatcher.onSession {
            // Before the first load the change stays flagged; the next save after it writes.
            guard self.isLoaded(), session.takeLearnedChanged() else { return }
            let words = session.learnedWordsTsv()
            self.keep(words)
            self.io {
                guard let current = self.store.save(words) else { return }
                dispatcher.onSession { self.adopt(current, into: session) }
            }
        }
    }

    // MARK: - Private

    private func adopt(_ words: String, into session: KeyboardSession) {
        session.setLearnedWords(words)
        keep(words)
    }

    private func keep(_ words: String) {
        lock.lock()
        kept = words
        lock.unlock()
    }

    private func markLoaded() {
        lock.lock()
        loaded = true
        lock.unlock()
    }

    private func isLoaded() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return loaded
    }

    private func keptWords() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return kept
    }
}
