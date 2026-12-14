import Foundation

// AppLink
// =======
// The khmerime:// links the keyboard's ⚙ and ✎ open in the KhmerIME app, and where each one
// lands on the Dashboard. Compiled into the app (which parses the link) and the keyboard (which
// builds it). Mirrors the Android AppLink.
//
//   khmerime://settings      the Settings tab
//   khmerime://saved-words   the Settings tab with the saved words list on top
//
// Any other scheme or host is not ours and parses to nil.

enum AppLink: Equatable {
    case settings
    case savedWords

    static let scheme = "khmerime"

    var url: URL {
        switch self {
        case .settings: return URL(string: "\(Self.scheme)://settings")!
        case .savedWords: return URL(string: "\(Self.scheme)://saved-words")!
        }
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        switch url.host {
        case "settings": self = .settings
        case "saved-words": self = .savedWords
        default: return nil
        }
    }

    var route: AppLinkRoute {
        switch self {
        case .settings: return AppLinkRoute(tab: .settings, pushesSavedWords: false)
        case .savedWords: return AppLinkRoute(tab: .settings, pushesSavedWords: true)
        }
    }
}

// The Dashboard's tabs, in tab bar order.
enum DashboardTab: Int {
    case settings, tips, characters, support
}

// Where a link lands: the tab to select and whether the saved words list goes on top of it. The
// Dashboard always pops back to its root before pushing, so repeated links never stack screens.
struct AppLinkRoute: Equatable {
    let tab: DashboardTab
    let pushesSavedWords: Bool
}
