import UIKit

// LicencesViewController
// ======================
// The licences of the other people's work inside the app, from Settings: every LICENSE-NAME.txt
// in the app, under its name. A build that adds something adds its file.

final class LicencesViewController: UIViewController {

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "settings.item.licences")
        view.backgroundColor = Brand.ink
        let text = UITextView()
        text.isEditable = false
        text.backgroundColor = .clear
        text.textContainerInset = UIEdgeInsets(top: 16, left: 14, bottom: 32, right: 14)
        text.attributedText = Self.licences()
        text.frame = view.bounds
        text.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(text)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        navigationController?.navigationBar.tintColor = Brand.ivory
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = Brand.ink
        appearance.titleTextAttributes = [.foregroundColor: Brand.ivory]
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent { navigationController?.setNavigationBarHidden(true, animated: animated) }
    }

    private static func licences() -> NSAttributedString {
        let result = NSMutableAttributedString()
        let files = (Bundle.main.urls(forResourcesWithExtension: "txt", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("LICENSE-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let name = file.deletingPathExtension().lastPathComponent.dropFirst("LICENSE-".count)
            result.append(NSAttributedString(string: "\(name)\n\n", attributes: [
                .font: UIFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: Brand.ivory,
            ]))
            result.append(NSAttributedString(string: text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n\n", attributes: [
                .font: UIFont.systemFont(ofSize: 13), .foregroundColor: Brand.ivoryDim,
            ]))
        }
        return result
    }
}
