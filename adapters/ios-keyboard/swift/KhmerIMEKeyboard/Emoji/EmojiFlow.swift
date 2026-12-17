import Foundation

// EmojiFlow
// =========
// The emoji panel's states and what each step does. No UIKit: the controller draws `mode`,
// `sections`, `query` and `results` whenever `onChange` fires.
//
//   closed ──☺──▶ panel ──search bar──▶ search
//     ▲             │  ◀────── ‹ or ☺ ──────┘
//     └──── ABC, the keyboard hiding, another field ────┘
//
// While searching, the input handler's RoutingTextProxy points at the search buffer, so every key
// edits the query; leaving search commits a word being typed into the buffer first, then points
// back at the app and clears the query. Emoji taps always go to the app. The data is read on the
// first ☺ tap, off the main thread.

/// What the search field shows: the Khmer (committed text + the first spelling of the word being
/// typed), then that word's roman, drawn small and grey ("" with nothing composing).
struct EmojiQueryDisplay: Equatable {
    let khmer: String
    let roman: String
}

enum EmojiMode: Equatable {
    case closed
    case panel
    case search
}

final class EmojiFlow {
    typealias CatalogLoader = (@escaping (EmojiCatalog?) -> Void) -> Void

    let router: RoutingTextProxy
    weak var handler: KeyboardInputHandler?
    /// The app field's identity, to close when another field takes the keyboard.
    var currentDocument: () -> AnyHashable? = { nil }
    var onChange: (() -> Void)?

    private(set) var mode: EmojiMode = .closed
    private(set) var catalog: EmojiCatalog?
    private(set) var recents: [String] = []
    private(set) var sections: [EmojiSection] = []

    private let recentsStore: EmojiRecentsStore
    private let loader: CatalogLoader
    private let schedule: (@escaping () -> Void) -> Void
    private var isLoading = false
    private var openedDocument: AnyHashable?
    private var redrawPending = false
    private var cachedResults: (queries: [String], results: [String])?
    // The word being typed into the query: its roman and the engine's spellings for it.
    private var romanHint = ""
    private(set) var spellings: [String] = []

    init(
        router: RoutingTextProxy,
        recentsStore: EmojiRecentsStore = EmojiRecentsStore(),
        loader: @escaping CatalogLoader = EmojiFlow.bundledLoader(),
        schedule: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }
    ) {
        self.router = router
        self.recentsStore = recentsStore
        self.loader = loader
        self.schedule = schedule
        // Each edit of the query redraws once, after the handler's run of edits (a commit deletes
        // the roman letter by letter, then inserts the Khmer).
        router.search.onChange = { [weak self] in self?.queryChanged() }
    }

    /// Reads the bundled data off the main thread, keeping only what this phone can draw.
    static func bundledLoader(bundle: Bundle = Bundle(for: EmojiFlow.self)) -> CatalogLoader {
        { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let catalog = EmojiCatalog.bundled(in: bundle)?.supported(maxVersion: EmojiSupport.current)
                DispatchQueue.main.async { done(catalog) }
            }
        }
    }

    var query: String { router.search.text }

    /// The emoji matching the query (empty outside search).
    var results: [String] {
        guard mode == .search, let catalog else { return [] }
        let queries = Self.queries(text: query, romanHint: romanHint, spellings: spellings)
        let english = Self.englishQuery(text: query, romanHint: romanHint)
        let key = queries + [english ?? ""]
        if let cachedResults, cachedResults.queries == key { return cachedResults.results }
        let results = catalog.search(queries, english: english)
        cachedResults = (key, results)
        return results
    }

    /// The handler's latest render while searching: the roman of the word being typed ("" when
    /// none) and its spellings, best first.
    func compositionChanged(romanHint: String, spellings: [String]) {
        self.romanHint = romanHint
        self.spellings = romanHint.isEmpty ? [] : spellings
    }

    /// What to search. While a word is typed, the engine's first spelling is often a variant the
    /// emoji words lack (ស្រលាញ់ before ស្រឡាញ់), so each of its top 5 spellings is searched after the
    /// committed text before it. Otherwise the text as it is.
    static func queries(text: String, romanHint: String, spellings: [String]) -> [String] {
        guard !romanHint.isEmpty, !spellings.isEmpty, text.hasSuffix(romanHint) else { return [text] }
        let committed = String(text.dropLast(romanHint.count))
        return spellings.prefix(5).map { committed + $0 }
    }

    /// What the search field shows now.
    var display: EmojiQueryDisplay {
        Self.display(text: query, romanHint: romanHint, spellings: spellings)
    }

    /// Composing: the committed text plus the word's first Khmer spelling (none yet: the committed
    /// text alone), and the word's roman. Otherwise the buffer text.
    static func display(text: String, romanHint: String, spellings: [String]) -> EmojiQueryDisplay {
        guard !romanHint.isEmpty, text.hasSuffix(romanHint) else { return EmojiQueryDisplay(khmer: text, roman: "") }
        let committed = String(text.dropLast(romanHint.count))
        return EmojiQueryDisplay(khmer: committed + (spellings.first ?? ""), roman: romanHint)
    }

    /// The roman searched in English: the word being typed, or with nothing composing the buffer
    /// text when it is plain letters and spaces (typed in English mode). The committed Khmer keeps
    /// no roman.
    static func englishQuery(text: String, romanHint: String) -> String? {
        if !romanHint.isEmpty { return romanHint }
        let plain = text.allSatisfy { ($0.isASCII && $0.isLetter) || $0 == " " }
        guard plain, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return text
    }

    /// The spellings a render offers for the word being typed, best first, no repeats: the phrase
    /// candidates, then the word candidates, then the preview.
    static func spellings(of state: IosRenderState) -> [String] {
        let all = state.phraseCandidates.map(\.text) + state.candidates + [state.preedit]
        var seen = Set<String>()
        return all.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    // MARK: - Steps

    /// ☺: opens the panel; in search, goes back to it.
    func emojiKeyTapped() {
        switch mode {
        case .closed: open()
        case .search: leaveSearch(to: .panel)
        case .panel: break
        }
    }

    func searchTapped() {
        guard mode == .panel else { return }
        router.search.clear()
        router.target = .search
        compositionChanged(romanHint: "", spellings: [])
        handler?.textTargetChanged()
        mode = .search
        onChange?()
    }

    /// ‹ in the search field.
    func backTapped() {
        guard mode == .search else { return }
        leaveSearch(to: .panel)
    }

    func abcTapped() { close() }

    /// ABC, the keyboard hiding, or another field: back to the keys.
    func close() {
        switch mode {
        case .closed: return
        case .search: leaveSearch(to: .closed)
        case .panel:
            mode = .closed
            onChange?()
        }
    }

    /// The app's text changed: an emoji went in (stay), or another field has the keyboard (close).
    func textDidChange() {
        guard mode != .closed, currentDocument() != openedDocument else { return }
        close()
    }

    /// An emoji from the grid or the results: typed into the app, first in Recent. The grid keeps
    /// its order until it is shown again, so nothing moves under the finger.
    func select(_ emoji: String) {
        if router.target == .app, let handler {
            handler.insertQuickAccess(emoji)
        } else {
            router.app.insertText(emoji)
        }
        recents = EmojiRecents.adding(emoji, to: recents)
        recentsStore.save(recents)
    }

    // MARK: - Private

    private func open() {
        openedDocument = currentDocument()
        recents = recentsStore.load()
        bringLetterKeysBack()
        mode = .panel
        refreshSections()
        loadCatalogIfNeeded()
        onChange?()
    }

    private func leaveSearch(to next: EmojiMode) {
        mode = next
        cachedResults = nil
        compositionChanged(romanHint: "", spellings: [])
        if next == .panel { refreshSections() }
        let giveTheAppBack = { [weak self] in
            guard let self, self.mode != .search else { return }
            self.router.target = .app
            self.router.search.clear()
            self.handler?.textTargetChanged()
            self.onChange?()
        }
        if let handler {
            handler.commitPendingComposition(then: giveTheAppBack)
            bringLetterKeysBack()
        } else {
            giveTheAppBack()
        }
        onChange?()
    }

    // The panel replaces the keys and search types with the letters, so another layer (123, #+=,
    // Suggest Character) gives way to the letter keys.
    private func bringLetterKeysBack() {
        guard let handler, [.numeric, .symbols, .charPick].contains(handler.keyboardState) else { return }
        handler.dismissPanel()
    }

    private func refreshSections() {
        sections = catalog?.sections(recents: recents) ?? []
    }

    private func loadCatalogIfNeeded() {
        guard catalog == nil, !isLoading else { return }
        isLoading = true
        loader { [weak self] catalog in
            guard let self else { return }
            self.isLoading = false
            self.catalog = catalog
            self.cachedResults = nil
            self.refreshSections()
            self.onChange?()
        }
    }

    private func queryChanged() {
        guard mode == .search, !redrawPending else { return }
        redrawPending = true
        schedule { [weak self] in
            guard let self else { return }
            self.redrawPending = false
            self.onChange?()
        }
    }
}
