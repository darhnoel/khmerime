import UIKit

// DashboardTabController — Iteration 3 of the intro flow (ADR-0011). The home
// shown once the keyboard is enabled: Settings, Tips, and Support tabs, styled
// in Silk Veil (ink bar, amber selection).
final class DashboardTabController: UITabBarController {

    // Shows where `link` points: the Settings tab, with the saved words list on top for ✎ or
    // the microphone page for the microphone. The stack is cleared first, so opening the same link
    // again never stacks screens.
    func show(_ link: AppLink) {
        let route = link.route
        presentedViewController?.dismiss(animated: false)
        navigationController?.popToRootViewController(animated: false)
        selectedIndex = route.tab.rawValue
        let page: UIViewController
        switch route.page {
        case .savedWords: page = SavedWordsViewController()
        case .microphone:
            guard let access = VoiceAccess.installed else { return }
            page = MicrophoneViewController(access: access)
        case nil: return
        }
        // The back button shows the arrow only (the dashboard has no title to show).
        navigationItem.backButtonDisplayMode = .minimal
        navigationController?.pushViewController(page, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Brand.ink
        // The order is DashboardTab's.
        viewControllers = [
            tab(SettingsViewController(), title: String(localized: "dashboard.tab.settings"), symbol: "gearshape"),
            tab(TipsViewController(), title: String(localized: "dashboard.tab.tips"), symbol: "lightbulb"),
            tab(CharacterTableViewController(), title: String(localized: "chars.tab"), symbol: "tablecells"),
            tab(SupportViewController(), title: String(localized: "dashboard.tab.support"), symbol: "heart"),
        ]
        styleTabBar()
    }

    private func tab(_ vc: UIViewController, title: String, symbol: String) -> UIViewController {
        vc.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: symbol), selectedImage: nil)
        return vc
    }

    private func styleTabBar() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = Brand.ink
        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
        tabBar.tintColor = Brand.amber
        tabBar.unselectedItemTintColor = Brand.ivoryDim
    }
}
