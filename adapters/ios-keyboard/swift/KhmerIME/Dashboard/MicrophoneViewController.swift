import UIKit

// MicrophoneViewController
// ========================
// Where the keyboard's microphone leads until the microphone is allowed. iOS's question comes up
// at once, over a page that says the sound stays on the phone. Allowed: go back and speak.
// Refused: a button to the phone's Settings, the only place to change it. The answer is saved for
// the keyboard (MicrophonePreference).

final class MicrophoneViewController: UIViewController {

    private let access: VoiceAccess
    private let preference = MicrophonePreference()
    private var asked = false
    private let body = UILabel()
    private let settingsButton = UIButton(type: .system)

    init(access: VoiceAccess) {
        self.access = access
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Brand.ink
        build()
        // Back from the phone's Settings.
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: UIApplication.didBecomeActiveNotification, object: nil
        )
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        navigationController?.navigationBar.tintColor = Brand.ivory
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard access.microphone() == .notAsked, !asked else { return }
        asked = true
        access.ask { [weak self] in self?.refresh() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent { navigationController?.setNavigationBarHidden(true, animated: animated) }
    }

    @objc private func refresh() {
        let microphone = access.microphone()
        preference.set(allowed: microphone == .allowed)
        settingsButton.isHidden = microphone != .refused
        let text: String
        switch microphone {
        case .notAsked: text = String(localized: "voice.private")
        case .allowed: text = String(localized: "voice.ready")
        case .refused: text = String(localized: "voice.refused")
        }
        // Khmer signs reach far above and below the line.
        let lines = NSMutableParagraphStyle()
        lines.lineSpacing = 8
        lines.alignment = .center
        body.attributedText = NSAttributedString(string: text, attributes: [.paragraphStyle: lines])
    }

    private func build() {
        let icon = UIImageView(image: UIImage(
            systemName: "mic", withConfiguration: UIImage.SymbolConfiguration(pointSize: 52, weight: .regular)
        ))
        icon.tintColor = Brand.amber

        let heading = UILabel()
        heading.text = String(localized: "voice.title")
        heading.font = .systemFont(ofSize: 24, weight: .bold)
        heading.textColor = Brand.ivory
        body.font = .systemFont(ofSize: 17)
        body.textColor = Brand.ivoryDim
        for label in [heading, body] {
            label.numberOfLines = 0
            label.textAlignment = .center
        }

        settingsButton.setTitle(String(localized: "setup.openSettings"), for: .normal)
        settingsButton.setTitleColor(Brand.ink, for: .normal)
        settingsButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .semibold)
        settingsButton.backgroundColor = Brand.amber
        settingsButton.layer.cornerRadius = 26
        settingsButton.layer.cornerCurve = .continuous
        settingsButton.addAction(UIAction { _ in
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(url)
        }, for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [icon, heading, body, settingsButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 48),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
            settingsButton.widthAnchor.constraint(equalTo: stack.widthAnchor),
            settingsButton.heightAnchor.constraint(equalToConstant: 52),
        ])
    }
}
