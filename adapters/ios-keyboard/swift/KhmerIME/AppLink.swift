import Foundation

// AppLink
// =======
// The khmerime:// links the keyboard's ⚙, ✎ and microphone open in the KhmerIME app, and where
// each one lands on the Dashboard. Compiled into the app (which parses the link) and the keyboard
// (which builds it). Mirrors the Android AppLink.
//
//   khmerime://settings      the Settings tab
//   khmerime://saved-words   the Settings tab with the saved words list on top
//   khmerime://microphone    the Settings tab, asking for the microphone (builds with voice typing)
//
// Any other scheme or host is not ours and parses to nil.

enum AppLink: Equatable {
    case settings
    case savedWords
    case microphone

    static let scheme = "khmerime"

    var url: URL {
        switch self {
        case .settings: return URL(string: "\(Self.scheme)://settings")!
        case .savedWords: return URL(string: "\(Self.scheme)://saved-words")!
        case .microphone: return URL(string: "\(Self.scheme)://microphone")!
        }
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        switch url.host {
        case "settings": self = .settings
        case "saved-words": self = .savedWords
        case "microphone": self = .microphone
        default: return nil
        }
    }

    var route: AppLinkRoute {
        switch self {
        case .settings: return AppLinkRoute(tab: .settings, page: nil)
        case .savedWords: return AppLinkRoute(tab: .settings, page: .savedWords)
        case .microphone: return AppLinkRoute(tab: .settings, page: .microphone)
        }
    }
}

// The Dashboard's tabs, in tab bar order.
enum DashboardTab: Int {
    case settings, tips, characters, support
}

// Where a link lands: the tab to select and the page that goes on top of it, if any. The
// Dashboard always pops back to its root before pushing, so repeated links never stack screens.
struct AppLinkRoute: Equatable {
    let tab: DashboardTab
    let page: Page?

    enum Page { case savedWords, microphone }
}
