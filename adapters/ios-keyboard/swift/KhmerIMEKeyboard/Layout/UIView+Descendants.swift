import UIKit

// Depth-first view lookups shared by the controller and KeyboardLayerFactory
// (English Shift redraws keys found by tag).
extension UIView {
    func allDescendants(tag: Int) -> [UIView] {
        var result: [UIView] = []
        for sv in subviews {
            if sv.tag == tag { result.append(sv) }
            result += sv.allDescendants(tag: tag)
        }
        return result
    }

    func allDescendants<T: UIView>(ofType _: T.Type) -> [T] {
        var result: [T] = []
        for sv in subviews {
            if let typed = sv as? T { result.append(typed) }
            result += sv.allDescendants(ofType: T.self)
        }
        return result
    }
}
