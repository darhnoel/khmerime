import UIKit

// SavedWordsViewController
// ========================
// The saved personal words, from Settings › ពាក្យផ្ទាល់ខ្លួន. One line per word, newest first.
// + adds a blank row at the top; tapping a row edits it in place (the Khmer with the spelling
// keyboard as the field's input view, the roman with the phone's keyboard); swipe left deletes,
// with Undo for 4 s; from 30 words a search field with the count shows; ⋯ › Export shares the
// file. Every change is written to personal_words.tsv in the App Group container at once
// (PersonalWordsStore, which reads the file before each write); the keyboard picks it up the
// next time it opens. A delete is written straight away and Undo puts the word back where it
// stood. A write that fails leaves the screen as it was and shows រក្សាទុកមិនបាន.
// Mirrors the Android SavedWordsActivity.

final class SavedWordsViewController: UIViewController {

    private let store = PersonalWordsStore.appGroup()

    // The saved words, oldest first (file order), and the rows on screen.
    private var words: [PersonalWord] = []
    private var matches: [SavedWordMatch] = []

    // The row being edited: `original` is nil for a word added with +.
    private final class Draft {
        let original: PersonalWord?
        var roman: String
        var khmer: String
        init(original: PersonalWord?, roman: String, khmer: String) {
            self.original = original
            self.roman = roman
            self.khmer = khmer
        }
    }
    private var draft: Draft?

    // The last delete, until its Undo window ends: the word and where it stood in the file.
    private var undo: (word: PersonalWord, index: Int)?
    private var endUndo: DispatchWorkItem?
    private var endMessage: DispatchWorkItem?

    // The spelling editor while the Khmer field is being edited; `before` is the Khmer it opened
    // on, for ✕.
    private final class Spelling {
        let editor: KhmerSpellEditor
        let before: String
        var snapshot: IosSpellSnapshot
        init(initial: String) {
            editor = KhmerSpellEditor(initial: initial)
            before = initial
            snapshot = editor.snapshot()
        }
    }
    private var spelling: Spelling?
    // Set while the Khmer field is filled from a snapshot, so its own callbacks skip the change.
    private var filling = false

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let searchBox = UIView()
    private let searchField = UITextField()
    private let countLabel = UILabel()
    private let emptyLabel = UILabel()
    private let undoBar = UIStackView()
    private let messageLabel = PaddedLabel()
    private var searchHeight: NSLayoutConstraint!

    private lazy var addItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(weight: .medium)),
            style: .plain, target: self, action: #selector(addTapped)
        )
        item.tintColor = Brand.amber
        item.accessibilityLabel = String(localized: "savedWords.add")
        return item
    }()

    private lazy var moreItem: UIBarButtonItem = {
        let export = UIAction(title: String(localized: "savedWords.export"), image: UIImage(systemName: "square.and.arrow.up")) {
            [weak self] _ in self?.export()
        }
        let item = UIBarButtonItem(title: nil, image: UIImage(systemName: "ellipsis"), primaryAction: nil, menu: UIMenu(children: [export]))
        item.tintColor = Brand.ivoryDim
        item.accessibilityLabel = String(localized: "savedWords.more")
        return item
    }()

    // The spelling keyboard, shown as the Khmer field's input view: the spelling strip above
    // the spelling keys, the same heights as the keyboard's spell mode.
    private let metrics = KeyboardLayoutMetrics(device: .phone)
    private lazy var spellStrip = SpellStripView()
    private lazy var spellKeys = SpellKeyAreaView(tabRowHeight: metrics.candidateRowHeight)
    private lazy var spellPanel: UIInputView = {
        let panel = UIInputView(
            frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: metrics.baseKeyboardHeight),
            inputViewStyle: .keyboard
        )
        panel.allowsSelfSizing = true
        panel.overrideUserInterfaceStyle = .dark
        for view in [spellStrip, spellKeys] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            panel.addSubview(view)
        }
        NSLayoutConstraint.activate([
            panel.heightAnchor.constraint(equalToConstant: metrics.baseKeyboardHeight),
            spellStrip.topAnchor.constraint(equalTo: panel.topAnchor),
            spellStrip.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            spellStrip.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            spellStrip.heightAnchor.constraint(equalToConstant: metrics.stripHeight),
            spellKeys.topAnchor.constraint(equalTo: spellStrip.bottomAnchor),
            spellKeys.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            spellKeys.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            spellKeys.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
        ])
        spellStrip.onCancel = { [weak self] in self?.closeSpelling(keep: false) }
        spellStrip.onSave = { [weak self] in self?.saveFromStrip() }
        spellStrip.onSetCursor = { [weak self] index in self?.spellEdit { $0.setCursor(index: UInt32(index)) } }
        spellStrip.onSelectSyllable = { [weak self] index in self?.spellEdit { $0.selectSyllable(index: UInt32(index)) } }
        spellKeys.onTab = { [weak self] tab in self?.spellEdit { $0.setTab(tab: tab) } }
        spellKeys.onPart = { [weak self] index in self?.spellEdit { SpellKeyRowSpec.selectPart($0, index: index) } }
        spellKeys.onText = { [weak self] text in self?.spellEdit { $0.press(text: text) } }
        spellKeys.onCoeng = { [weak self] in self?.spellEdit { $0.toggleCoeng() } }
        spellKeys.onBackspace = { [weak self] in self?.spellEdit { $0.backspace() } }
        return panel
    }()

    private static let undoSeconds: TimeInterval = 4
    private static let exportFolderPrefix = "export-"
    private static let dimmed: CGFloat = 0.35

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = Brand.ink
        title = String(localized: "settings.item.customWords")
        navigationItem.rightBarButtonItems = [addItem]
        styleNavigationBar()
        buildSearch()
        buildList()
        buildEmptyAndBars()
        layout()
    }

    // The dashboard hides the navigation bar; this screen shows it while it is on top.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        navigationController?.navigationBar.tintColor = Brand.ivory
        reload()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        tableView.flashScrollIndicators()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent {
            view.endEditing(true)
            navigationController?.setNavigationBarHidden(true, animated: animated)
        }
    }

    // MARK: - Building

    private func styleNavigationBar() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = Brand.ink
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [.foregroundColor: Brand.ivory, .font: UIFont.systemFont(ofSize: 20, weight: .semibold)]
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.compactAppearance = appearance
    }

    private func buildSearch() {
        searchBox.backgroundColor = UIColor.white.withAlphaComponent(0.07)
        searchBox.layer.cornerRadius = 20
        searchBox.clipsToBounds = true

        let icon = UIImageView(image: UIImage(systemName: "magnifyingglass"))
        icon.tintColor = Brand.ivoryDim
        icon.contentMode = .scaleAspectFit

        searchField.textColor = Brand.ivory
        searchField.font = .systemFont(ofSize: 17)
        searchField.attributedPlaceholder = NSAttributedString(
            string: String(localized: "savedWords.search"), attributes: [.foregroundColor: Brand.ivoryDim]
        )
        searchField.autocapitalizationType = .none
        searchField.autocorrectionType = .no
        searchField.spellCheckingType = .no
        searchField.returnKeyType = .search
        searchField.clearButtonMode = .never
        searchField.delegate = self
        searchField.addTarget(self, action: #selector(searchChanged), for: .editingChanged)

        countLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
        countLabel.textColor = Brand.ivoryDim
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        for view in [icon, searchField, countLabel] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            searchBox.addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: searchBox.leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: searchBox.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            searchField.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            searchField.topAnchor.constraint(equalTo: searchBox.topAnchor),
            searchField.bottomAnchor.constraint(equalTo: searchBox.bottomAnchor),
            countLabel.leadingAnchor.constraint(equalTo: searchField.trailingAnchor, constant: 8),
            countLabel.trailingAnchor.constraint(equalTo: searchBox.trailingAnchor, constant: -16),
            countLabel.centerYAnchor.constraint(equalTo: searchBox.centerYAnchor),
        ])
    }

    private func buildList() {
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.indicatorStyle = .white
        tableView.keyboardDismissMode = .none
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(SavedWordLineCell.self, forCellReuseIdentifier: SavedWordLineCell.reuseID)
        tableView.register(SavedWordEditCell.self, forCellReuseIdentifier: SavedWordEditCell.reuseID)
    }

    private func buildEmptyAndBars() {
        emptyLabel.text = String(localized: "savedWords.empty")
        emptyLabel.textColor = Brand.ivoryDim
        emptyLabel.font = .systemFont(ofSize: 17)
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center

        let deleted = UILabel()
        deleted.text = String(localized: "savedWords.deleted")
        deleted.textColor = Brand.ivoryDim
        deleted.font = .systemFont(ofSize: 15)
        let dot = UILabel()
        dot.text = "·"
        dot.textColor = Brand.ivoryDim
        let undoButton = UIButton(type: .system)
        undoButton.setTitle(String(localized: "savedWords.undo"), for: .normal)
        undoButton.setTitleColor(Brand.amber, for: .normal)
        undoButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        undoButton.addTarget(self, action: #selector(undoTapped), for: .touchUpInside)
        for view in [deleted, dot, undoButton] { undoBar.addArrangedSubview(view) }
        undoBar.axis = .horizontal
        undoBar.spacing = 8
        undoBar.alignment = .center
        undoBar.isHidden = true

        messageLabel.text = String(localized: "savedWords.saveFailed")
        messageLabel.textColor = Brand.ivory
        messageLabel.font = .systemFont(ofSize: 15)
        messageLabel.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        messageLabel.layer.cornerRadius = 16
        messageLabel.clipsToBounds = true
        messageLabel.isHidden = true
    }

    private func layout() {
        for view in [searchBox, tableView, emptyLabel, undoBar, messageLabel] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            self.view.addSubview(view)
        }
        let safe = view.safeAreaLayoutGuide
        // The keyboard guide covers both the phone's keyboard and the spelling panel.
        let keyboard = view.keyboardLayoutGuide
        searchHeight = searchBox.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            searchBox.topAnchor.constraint(equalTo: safe.topAnchor, constant: 4),
            searchBox.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            searchBox.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            searchHeight,

            tableView.topAnchor.constraint(equalTo: searchBox.bottomAnchor, constant: 4),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: keyboard.topAnchor),

            emptyLabel.centerYAnchor.constraint(equalTo: safe.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 40),
            emptyLabel.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -40),

            undoBar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            undoBar.bottomAnchor.constraint(equalTo: keyboard.topAnchor, constant: -20),

            messageLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            messageLabel.bottomAnchor.constraint(equalTo: keyboard.topAnchor, constant: -64),
        ])
    }

    // MARK: - Rendering

    private func reload() {
        words = store?.load() ?? []
        render()
    }

    private func render() {
        let query = searchField.text ?? ""
        matches = SavedWordsFilter.visible(words, query: query)
        let long = SavedWordsFilter.showsSearch(total: words.count)
        searchHeight.constant = long ? 40 : 0
        searchBox.isHidden = !long
        tableView.showsVerticalScrollIndicator = long
        countLabel.text = SavedWordsFilter.countLabel(shown: matches.count, total: words.count, query: query)
        emptyLabel.isHidden = !(words.isEmpty && draft == nil)
        let items = words.isEmpty ? [addItem] : [addItem, moreItem]
        if navigationItem.rightBarButtonItems != items { navigationItem.rightBarButtonItems = items }
        tableView.reloadData()
    }

    // Rows top to bottom; nil is the blank row of a word being added.
    private var rows: [SavedWordMatch?] {
        draft != nil && draft?.original == nil ? [nil] + matches : matches
    }

    private func isEditing(_ row: SavedWordMatch?) -> Bool {
        guard let draft else { return false }
        return row == nil ? draft.original == nil : row?.word == draft.original
    }

    private var editCell: SavedWordEditCell? {
        tableView.visibleCells.lazy.compactMap { $0 as? SavedWordEditCell }.first
    }

    private var editIndexPath: IndexPath? {
        rows.firstIndex { isEditing($0) }.map { IndexPath(row: $0, section: 0) }
    }

    // MARK: - Editing

    @objc private func addTapped() {
        stopEditing()
        draft = Draft(original: nil, roman: "", khmer: "")
        render()
        tableView.scrollToRow(at: IndexPath(row: 0, section: 0), at: .top, animated: false)
        DispatchQueue.main.async { self.editCell?.romanField.becomeFirstResponder() }
    }

    private func startEditing(_ word: PersonalWord) {
        stopEditing()
        draft = Draft(original: word, roman: word.roman, khmer: word.khmer)
        render()
        // The Khmer opens straight into the spelling keyboard.
        DispatchQueue.main.async {
            if let path = self.editIndexPath { self.tableView.scrollToRow(at: path, at: .none, animated: false) }
            self.editCell?.khmerField.becomeFirstResponder()
        }
    }

    // Ends the edit; `keepKeyboard` leaves the search field's keyboard up.
    private func stopEditing(keepKeyboard: Bool = false) {
        spelling = nil
        if keepKeyboard { editCell?.endEditing(true) } else { view.endEditing(true) }
        guard draft != nil else { return }
        draft = nil
        render()
    }

    private func done() {
        guard let draft else { return }
        let roman = SavedWordsFilter.clean(draft.roman)
        let khmer = SavedWordsFilter.clean(draft.khmer)
        guard SavedWordsFilter.canSave(roman: roman, khmer: khmer), let store else { return }
        let word = PersonalWord(roman: roman, khmer: khmer)
        do {
            if let original = draft.original {
                if original != word { try store.replace(original, with: word) }
            } else {
                try store.add(roman: roman, khmer: khmer)
            }
        } catch {
            showFailure()
            return
        }
        words = store.load()
        stopEditing()
    }

    private func deleteFromCard() {
        guard let original = draft?.original else { stopEditing(); return }
        spelling = nil
        view.endEditing(true)
        if delete(original) { stopEditing() }
    }

    // MARK: - Spelling (the Khmer field)

    private func openSpelling() {
        let initial = draft?.khmer ?? ""
        let spell = Spelling(initial: initial)
        spelling = spell
        showSpelling(spell)
    }

    private func spellEdit(_ change: (KhmerSpellEditor) -> IosSpellSnapshot) {
        guard let spell = spelling else { return }
        spell.snapshot = change(spell.editor)
        showSpelling(spell)
    }

    private func showSpelling(_ spell: Spelling) {
        spellStrip.render(roman: draft?.roman ?? "", snapshot: spell.snapshot, notice: nil)
        spellKeys.render(spell.snapshot)
        draft?.khmer = spell.snapshot.text
        guard let cell = editCell else { return }
        filling = true
        cell.showKhmer(spell.snapshot.text, cursor: Int(spell.snapshot.cursor))
        filling = false
        refreshDone()
    }

    // The strip's រក្សាទុក: keep the spelling and, when the roman is there too, save the row.
    private func saveFromStrip() {
        closeSpelling(keep: true)
        guard let draft else { return }
        if SavedWordsFilter.canSave(roman: draft.roman, khmer: draft.khmer) {
            done()
        } else {
            editCell?.romanField.becomeFirstResponder()
        }
    }

    // Closes the panel; `keep` false puts back the Khmer it opened on (✕).
    private func closeSpelling(keep: Bool) {
        guard let spell = spelling else { return }
        spelling = nil
        if !keep {
            draft?.khmer = spell.before
            filling = true
            editCell?.showKhmer(spell.before, cursor: (spell.before as NSString).length)
            filling = false
            refreshDone()
        }
        editCell?.khmerField.resignFirstResponder()
    }

    private func refreshDone() {
        guard let draft else { return }
        editCell?.setDoneEnabled(SavedWordsFilter.canSave(roman: draft.roman, khmer: draft.khmer))
    }

    // MARK: - Delete and Undo

    // Writes the delete now and offers Undo; false (and a message) when it could not be saved.
    @discardableResult
    private func delete(_ word: PersonalWord) -> Bool {
        guard let store else { showFailure(); return false }
        // Where the word stands in the file now, for Undo: read fresh, not from the screen.
        let index = store.load().firstIndex(of: word)
        do {
            try store.remove(word)
        } catch {
            showFailure()
            render()
            return false
        }
        words = store.load()
        if let index {
            undo = (word, index)
            showUndo()
        }
        render()
        return true
    }

    @objc private func undoTapped() {
        guard let undo, let store else { return }
        do {
            try store.insert(undo.word, at: undo.index)
        } catch {
            showFailure()
            return
        }
        words = store.load()
        hideUndo()
        render()
    }

    private func showUndo() {
        endUndo?.cancel()
        undoBar.isHidden = false
        let end = DispatchWorkItem { [weak self] in self?.hideUndo() }
        endUndo = end
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.undoSeconds, execute: end)
    }

    private func hideUndo() {
        endUndo?.cancel()
        endUndo = nil
        undo = nil
        undoBar.isHidden = true
    }

    private func showFailure() {
        endMessage?.cancel()
        messageLabel.isHidden = false
        let end = DispatchWorkItem { [weak self] in self?.messageLabel.isHidden = true }
        endMessage = end
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: end)
    }

    // MARK: - Search

    @objc private func searchChanged() {
        // Typing a search ends an edit of a saved word; the search keeps the keyboard.
        if draft?.original != nil { stopEditing(keepKeyboard: true) }
        render()
    }

    // MARK: - Export

    // Shares personal_words.tsv as it is, named khmerime-words.tsv. The share sheet gets a
    // temporary copy, deleted when the sheet closes; the list itself stays in the App Group.
    private func export() {
        guard let store else { showFailure(); return }
        let temporary = FileManager.default.temporaryDirectory
        // A copy left behind when the app was closed with the sheet open.
        for old in (try? FileManager.default.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil)) ?? []
        where old.lastPathComponent.hasPrefix(Self.exportFolderPrefix) {
            try? FileManager.default.removeItem(at: old)
        }
        let folder = temporary.appendingPathComponent("\(Self.exportFolderPrefix)\(UUID().uuidString)", isDirectory: true)
        let copy = folder.appendingPathComponent("khmerime-words.tsv")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: store.fileURL, to: copy)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            showFailure()
            return
        }
        let sheet = UIActivityViewController(activityItems: [copy], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: folder)
        }
        sheet.popoverPresentationController?.barButtonItem = moreItem
        present(sheet, animated: true)
    }
}

// MARK: - Table

extension SavedWordsViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = rows[indexPath.row]
        if isEditing(row), let draft {
            let cell = tableView.dequeueReusableCell(withIdentifier: SavedWordEditCell.reuseID, for: indexPath) as! SavedWordEditCell
            cell.bind(roman: draft.roman, khmer: draft.khmer, spellPanel: spellPanel)
            cell.khmerField.delegate = self
            cell.romanField.delegate = self
            cell.onRomanChanged = { [weak self] text in
                self?.draft?.roman = text
                self?.refreshDone()
            }
            cell.onKhmerChanged = { [weak self] text in self?.khmerTypedDirectly(text) }
            cell.onDelete = { [weak self] in self?.deleteFromCard() }
            cell.onDone = { [weak self] in self?.done() }
            cell.setDoneEnabled(SavedWordsFilter.canSave(roman: draft.roman, khmer: draft.khmer))
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: SavedWordLineCell.reuseID, for: indexPath) as! SavedWordLineCell
        if let row { cell.bind(row, dimmed: draft != nil) }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard let row = rows[indexPath.row], !isEditing(row) else { return }
        startEditing(row.word)
    }

    func tableView(_ tableView: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool {
        !isEditing(rows[indexPath.row])
    }

    // Swipe left deletes; off while a row is being edited.
    func tableView(
        _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard draft == nil, let word = rows[indexPath.row]?.word else { return nil }
        let action = UIContextualAction(style: .destructive, title: String(localized: "savedWords.delete")) {
            [weak self] _, _, completion in
            completion(true)
            DispatchQueue.main.async { self?.delete(word) }
        }
        let configuration = UISwipeActionsConfiguration(actions: [action])
        configuration.performsFirstActionWithFullSwipe = true
        return configuration
    }
}

// MARK: - Fields

extension SavedWordsViewController: UITextFieldDelegate {

    func textFieldDidBeginEditing(_ textField: UITextField) {
        guard let cell = editCell else { return }
        if textField === cell.khmerField { openSpelling() }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        // Leaving the Khmer field keeps the spelling (✕ is the way back).
        if textField === editCell?.khmerField { spelling = nil }
    }

    // Taps in the Khmer field move the spelling cursor.
    func textFieldDidChangeSelection(_ textField: UITextField) {
        guard !filling, let spell = spelling, textField === editCell?.khmerField,
              let range = textField.selectedTextRange else { return }
        let offset = textField.offset(from: textField.beginningOfDocument, to: range.start)
        if offset != Int(spell.snapshot.cursor) || spell.snapshot.selectedSyllable != nil {
            spellEdit { $0.setCursor(index: UInt32(max(offset, 0))) }
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === editCell?.romanField {
            done()
        } else if textField === searchField {
            textField.resignFirstResponder()
        }
        return false
    }

    // Khmer that arrives without the spelling keys (paste, a hardware keyboard): the draft takes
    // it and the editor starts again from it.
    private func khmerTypedDirectly(_ text: String) {
        guard !filling else { return }
        draft?.khmer = text
        if spelling != nil {
            let spell = Spelling(initial: text)
            spelling = spell
            showSpelling(spell)
        }
        refreshDone()
    }
}

// MARK: - Cells

// One saved word: the Khmer on the left, the roman muted on the right, the matched part amber.
final class SavedWordLineCell: UITableViewCell {

    static let reuseID = "line"

    private let khmerLabel = UILabel()
    private let romanLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        let selected = UIView()
        selected.backgroundColor = UIColor.white.withAlphaComponent(0.05)
        selectedBackgroundView = selected

        khmerLabel.font = .systemFont(ofSize: 24)
        romanLabel.font = .systemFont(ofSize: 15)
        romanLabel.textAlignment = .right
        romanLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        khmerLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        for view in [khmerLabel, romanLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(view)
        }
        NSLayoutConstraint.activate([
            contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 60),
            khmerLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
            khmerLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            khmerLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            romanLabel.leadingAnchor.constraint(greaterThanOrEqualTo: khmerLabel.trailingAnchor, constant: 16),
            romanLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
            romanLabel.centerYAnchor.constraint(equalTo: khmerLabel.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func bind(_ match: SavedWordMatch, dimmed: Bool) {
        khmerLabel.attributedText = Self.highlight(match.word.khmer, match.khmerRange, color: Brand.ivory)
        romanLabel.attributedText = Self.highlight(match.word.roman, match.romanRange, color: Brand.ivoryDim)
        contentView.alpha = dimmed ? 0.35 : 1
        accessibilityLabel = "\(match.word.khmer), \(match.word.roman)"
    }

    private static func highlight(_ text: String, _ range: Range<Int>?, color: UIColor) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: [.foregroundColor: color])
        if let range {
            result.addAttribute(.foregroundColor, value: Brand.amber, range: NSRange(location: range.lowerBound, length: range.count))
        }
        return result
    }
}

// The row being edited: the Khmer and roman fields, then លុប and រួចរាល់.
final class SavedWordEditCell: UITableViewCell {

    static let reuseID = "edit"

    let khmerField = UITextField()
    let romanField = UITextField()
    private let deleteButton = UIButton(type: .system)
    private let doneButton = UIButton(type: .system)

    var onRomanChanged: ((String) -> Void)?
    var onKhmerChanged: ((String) -> Void)?
    var onDelete: (() -> Void)?
    var onDone: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none

        let card = UIView()
        card.backgroundColor = UIColor.white.withAlphaComponent(0.07)
        card.layer.cornerRadius = 16

        khmerField.font = .systemFont(ofSize: 24)
        khmerField.textColor = Brand.ivory
        khmerField.tintColor = Brand.amber
        khmerField.attributedPlaceholder = NSAttributedString(
            string: String(localized: "savedWords.hint.khmer"), attributes: [.foregroundColor: Brand.ivoryDim]
        )
        khmerField.autocorrectionType = .no
        khmerField.spellCheckingType = .no
        khmerField.addTarget(self, action: #selector(khmerChanged), for: .editingChanged)

        romanField.font = .systemFont(ofSize: 17)
        romanField.textColor = Brand.ivory
        romanField.tintColor = Brand.amber
        romanField.textAlignment = .right
        romanField.attributedPlaceholder = NSAttributedString(
            string: String(localized: "savedWords.hint.roman"), attributes: [.foregroundColor: Brand.ivoryDim]
        )
        romanField.autocapitalizationType = .none
        romanField.autocorrectionType = .no
        romanField.spellCheckingType = .no
        romanField.smartQuotesType = .no
        romanField.keyboardType = .asciiCapable
        romanField.returnKeyType = .done
        romanField.addTarget(self, action: #selector(romanChanged), for: .editingChanged)

        let line = UIView()
        line.backgroundColor = UIColor.white.withAlphaComponent(0.1)

        deleteButton.setTitle(String(localized: "savedWords.delete"), for: .normal)
        deleteButton.setTitleColor(UIColor(hex: 0xE5645A), for: .normal)
        deleteButton.titleLabel?.font = .systemFont(ofSize: 16)
        deleteButton.addTarget(self, action: #selector(deleteTapped), for: .touchUpInside)

        doneButton.setTitle(String(localized: "savedWords.done"), for: .normal)
        doneButton.setTitleColor(Brand.amber, for: .normal)
        doneButton.setTitleColor(Brand.amber.withAlphaComponent(0.35), for: .disabled)
        doneButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        doneButton.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)

        card.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(card)
        for view in [khmerField, romanField, line, deleteButton, doneButton] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(view)
        }
        romanField.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
            card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),

            khmerField.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
            khmerField.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            khmerField.heightAnchor.constraint(equalToConstant: 48),
            romanField.leadingAnchor.constraint(equalTo: khmerField.trailingAnchor, constant: 12),
            romanField.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            romanField.centerYAnchor.constraint(equalTo: khmerField.centerYAnchor),
            romanField.heightAnchor.constraint(equalTo: khmerField.heightAnchor),
            romanField.widthAnchor.constraint(greaterThanOrEqualTo: card.widthAnchor, multiplier: 0.35),

            line.topAnchor.constraint(equalTo: khmerField.bottomAnchor, constant: 4),
            line.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            line.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            line.heightAnchor.constraint(equalToConstant: 0.5),

            deleteButton.topAnchor.constraint(equalTo: line.bottomAnchor, constant: 2),
            deleteButton.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            deleteButton.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -4),
            doneButton.centerYAnchor.constraint(equalTo: deleteButton.centerYAnchor),
            doneButton.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // The Khmer is typed on the spelling keyboard (the field's input view), never the phone's.
    func bind(roman: String, khmer: String, spellPanel: UIView) {
        khmerField.inputView = spellPanel
        if khmerField.text != khmer { khmerField.text = khmer }
        if romanField.text != roman { romanField.text = roman }
    }

    // The spelling editor's text and cursor, shown in the Khmer field.
    func showKhmer(_ text: String, cursor: Int) {
        if khmerField.text != text { khmerField.text = text }
        guard khmerField.isFirstResponder else { return }
        let offset = min(max(cursor, 0), (text as NSString).length)
        if let position = khmerField.position(from: khmerField.beginningOfDocument, offset: offset) {
            khmerField.selectedTextRange = khmerField.textRange(from: position, to: position)
        }
    }

    func setDoneEnabled(_ enabled: Bool) { doneButton.isEnabled = enabled }

    @objc private func romanChanged() { onRomanChanged?(romanField.text ?? "") }
    @objc private func khmerChanged() { onKhmerChanged?(khmerField.text ?? "") }
    @objc private func deleteTapped() { onDelete?() }
    @objc private func doneTapped() { onDone?() }
}

// A label with room around its text, for the short failure message.
final class PaddedLabel: UILabel {
    private let insets = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)

    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: insets)) }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: size.height + insets.top + insets.bottom)
    }
}
