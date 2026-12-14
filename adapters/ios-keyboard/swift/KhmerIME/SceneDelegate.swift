import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var nav: UINavigationController?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        let nav = UINavigationController(rootViewController: makeRootViewController())
        nav.isNavigationBarHidden = true
        window.rootViewController = nav
        window.makeKeyAndVisible()
        self.window = window
        self.nav = nav
        // Cold launch from the keyboard's ⚙ or ✎.
        if let url = connectionOptions.urlContexts.first?.url { handle(url) }
    }

    // The app is already running.
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let url = URLContexts.first?.url { handle(url) }
    }

    // Links land on the Dashboard. While the Welcome or Setup Guide is showing there is no
    // Dashboard yet, so the link is ignored and the intro flow runs as usual.
    private func handle(_ url: URL) {
        guard let link = AppLink(url: url),
              let dashboard = nav?.viewControllers.first as? DashboardTabController
        else { return }
        dashboard.show(link)
    }

    // Intro-flow state machine (docs/mobile-app-intro-flow.md):
    //   !hasSeenWelcome   -> Brand Landing -> Setup Guide -> Dashboard
    //   !keyboardEnabled  -> Setup Guide -> Dashboard
    //   else              -> Dashboard
    private func makeRootViewController() -> UIViewController {
        if !UserDefaults.standard.bool(forKey: WelcomeViewController.hasSeenWelcomeKey) {
            let welcome = WelcomeViewController()
            welcome.onGetStarted = { [weak self] in self?.advanceFromWelcome() }
            return welcome
        }
        return KeyboardStatus.isEnabled ? DashboardTabController() : makeSetupGuide()
    }

    // Get Started skips the Setup Guide when the keyboard is already enabled, so
    // it doesn't flash past on the way to the Dashboard.
    private func advanceFromWelcome() {
        if KeyboardStatus.isEnabled { showDashboard() } else { pushSetupGuide() }
    }

    private func pushSetupGuide() {
        nav?.pushViewController(makeSetupGuide(), animated: true)
    }

    private func makeSetupGuide() -> SetupGuideViewController {
        let guide = SetupGuideViewController()
        guide.onKeyboardEnabled = { [weak self] in self?.showDashboard() }
        return guide
    }

    private func showDashboard() {
        nav?.setViewControllers([DashboardTabController()], animated: true)
    }
}
