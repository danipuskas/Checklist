import ObjectiveC
import UIKit
import WebKit

extension WKWebView {
    /// Takes away the bar iOS puts above the keyboard in web pages (‹ › Done). The page has its own buttons, and a tap
    /// beside the field or a drag down puts the keyboard away. (The same approach Cordova's keyboard plugin uses.)
    func hideFormAccessoryBar() {
        guard let content = scrollView.subviews.first(where: { String(describing: type(of: $0)).hasPrefix("WKContent") }),
              let base: AnyClass = object_getClass(content) else { return }
        let name = NSStringFromClass(base) + "_NoAccessoryBar"
        var noBar: AnyClass? = NSClassFromString(name)
        if noBar == nil, let made = objc_allocateClassPair(base, name, 0) {
            let none: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
            class_addMethod(made, #selector(getter: UIResponder.inputAccessoryView), imp_implementationWithBlock(none), "@@:")
            objc_registerClassPair(made)
            noBar = made
        }
        if let noBar { object_setClass(content, noBar) }
    }
}
