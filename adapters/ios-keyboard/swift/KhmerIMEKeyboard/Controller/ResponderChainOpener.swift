import UIKit

// ResponderChainOpener
// ====================
// A keyboard extension cannot reach UIApplication.shared, but the UIApplication instance sits at
// the end of every view's responder chain. Walking to it and calling open(_:options:) is the way
// the extension opens its container app. (perform(#selector(openURL:)) on the chain no longer
// opens anything from iOS 18.)

// What the walk looks for: UIApplication, or a fake in tests.
protocol URLOpening {
    func open(
        _ url: URL,
        options: [UIApplication.OpenExternalURLOptionsKey: Any],
        completionHandler completion: (@Sendable (Bool) -> Void)?
    )
}

extension UIApplication: URLOpening {}

enum ResponderChainOpener {

    // Opens `url` on the nearest opener up the chain from `start`. False when the chain has none.
    @discardableResult
    static func open(_ url: URL, from start: UIResponder?) -> Bool {
        var responder = start
        while let current = responder {
            if let opener = current as? URLOpening {
                opener.open(url, options: [:], completionHandler: nil)
                return true
            }
            responder = current.next
        }
        return false
    }
}
