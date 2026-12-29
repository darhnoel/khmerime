import UIKit

// SettingsViewController — Iteration 3 (ADR-0011). The Standard/Smart toggle persists a shared
// preference the keyboard extension reads (see SmartModePreference); it's inert without a registered
// provider, so in the OSS build it has no visible effect. The next-word switch turns the idle
// keyboard's next-word row on or off (NextWordPreference, default on). ពាក្យរក្សាទុក shows how many
// personal words are saved and opens the saved-words list. Clear word history asks first, then
// empties the Learned History file; the keyboard picks up the empty file the next time it appears.
final class SettingsViewController: UITableViewController {

    private struct Item {
        // What sits at the trailing edge of the row.
        enum Kind { case detail, smartModeSwitch, nextWordSwitch, appearanceChoice, savedWords, clearHistory, licences }

        let title: String
        let detail: String
        let isMuted: Bool
        let kind: Kind

        init(title: String, detail: String, isMuted: Bool, kind: Kind = .detail) {
            self.title = title
            self.detail = detail
            self.isMuted = isMuted
            self.kind = kind
        }
    }
    private struct Section {
        let header: String
        let items: [Item]
    }

    private let smartMode = SmartModePreference()
    private let nextWord = NextWordPreference()
    private let appearance = KeyboardAppearancePreference()
    // Segment order of the appearance control.
    private static let appearances: [KeyboardAppearance] = [.system, .light, .dark]

    // The saved personal words, counted again each time Settings appears.
    private let personalWords = PersonalWordsStore.appGroup()
    private var savedWordCount = 0

    private var sections: [Section] { [
        Section(header: "",
                items: [Item(title: String(localized: "settings.item.appearance"), detail: "", isMuted: false, kind: .appearanceChoice)]),
        Section(header: String(localized: "settings.section.prediction"),
                items: [
                    Item(title: String(localized: "settings.item.smartMode"), detail: "", isMuted: false, kind: .smartModeSwitch),
                    Item(title: String(localized: "settings.item.nextWord"), detail: "", isMuted: false, kind: .nextWordSwitch),
                ]),
        Section(header: String(localized: "settings.section.words"),
                items: [Item(title: String(localized: "settings.item.customWords"), detail: "\(savedWordCount)", isMuted: false, kind: .savedWords)]),
        Section(header: String(localized: "settings.section.data"),
                items: [Item(title: String(localized: "settings.item.clearHistory"), detail: "", isMuted: false, kind: .clearHistory)]),
        Section(header: String(localized: "settings.section.about"),
                items: [Item(title: String(localized: "settings.item.version"), detail: SettingsViewController.versionString, isMuted: false)]
                    + (VoiceAccess.installed.map { [Item(title: String(localized: "voice.title"), detail: $0.engine, isMuted: false)] } ?? [])
                    + [Item(title: String(localized: "settings.item.licences"), detail: "", isMuted: false, kind: .licences)]),
    ] }

    init() { super.init(style: .insetGrouped) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "settings.title")
        view.backgroundColor = Brand.ink
        tableView.backgroundColor = Brand.ink
        tableView.separatorColor = UIColor.white.withAlphaComponent(0.08)
    }

    // The list may have changed in the saved-words screen or from the keyboard.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        savedWordCount = personalWords?.load().count ?? 0
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].items.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].header.isEmpty ? nil : sections[section].header
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = sections[indexPath.section].items[indexPath.row]
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.backgroundColor = UIColor.white.withAlphaComponent(0.05)
        cell.textLabel?.text = item.title
        cell.textLabel?.textColor = item.isMuted ? Brand.ivoryDim : Brand.ivory
        cell.detailTextLabel?.text = item.detail
        cell.detailTextLabel?.textColor = Brand.ivoryDim
        cell.selectionStyle = .none
        switch item.kind {
        case .detail:
            break
        case .savedWords, .licences:
            cell.selectionStyle = .default
            cell.accessoryType = .disclosureIndicator
        case .clearHistory:
            cell.selectionStyle = .default
        case .smartModeSwitch:
            let toggle = UISwitch()
            toggle.isOn = smartMode.isEnabled
            toggle.addTarget(self, action: #selector(smartModeToggled(_:)), for: .valueChanged)
            cell.accessoryView = toggle
        case .nextWordSwitch:
            let toggle = UISwitch()
            toggle.isOn = nextWord.isEnabled
            toggle.addTarget(self, action: #selector(nextWordToggled(_:)), for: .valueChanged)
            cell.accessoryView = toggle
        case .appearanceChoice:
            let choice = UISegmentedControl(items: [
                String(localized: "settings.appearance.system"),
                String(localized: "settings.appearance.light"),
                String(localized: "settings.appearance.dark"),
            ])
            choice.selectedSegmentIndex = Self.appearances.firstIndex(of: appearance.appearance) ?? 0
            choice.addTarget(self, action: #selector(appearanceChanged(_:)), for: .valueChanged)
            choice.sizeToFit()
            cell.accessoryView = choice
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch sections[indexPath.section].items[indexPath.row].kind {
        case .savedWords:
            // The back button shows the arrow only (the dashboard has no title to show).
            tabBarController?.navigationItem.backButtonDisplayMode = .minimal
            navigationController?.pushViewController(SavedWordsViewController(), animated: true)
        case .clearHistory:
            confirmClearHistory()
        case .licences:
            tabBarController?.navigationItem.backButtonDisplayMode = .minimal
            navigationController?.pushViewController(LicencesViewController(), animated: true)
        default:
            break
        }
    }

    // Asks first; on confirm the Learned History file is emptied off the main thread. Saved words
    // stay.
    private func confirmClearHistory() {
        let alert = UIAlertController(
            title: String(localized: "settings.clearHistory.title"),
            message: String(localized: "settings.clearHistory.message"),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: String(localized: "settings.clearHistory.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "settings.clearHistory.confirm"), style: .destructive) { _ in
            DispatchQueue.global(qos: .utility).async {
                LearnedWordsStore.appGroup()?.clear()
            }
        })
        present(alert, animated: true)
    }

    // Saved for the keyboard, which reads it the next time it appears.
    @objc private func appearanceChanged(_ sender: UISegmentedControl) {
        guard Self.appearances.indices.contains(sender.selectedSegmentIndex) else { return }
        appearance.set(Self.appearances[sender.selectedSegmentIndex])
    }

    @objc private func smartModeToggled(_ sender: UISwitch) {
        smartMode.setEnabled(sender.isOn)
    }

    // Read by the keyboard each time it appears.
    @objc private func nextWordToggled(_ sender: UISwitch) {
        nextWord.setEnabled(sender.isOn)
    }

    private static var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}
