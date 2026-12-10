import UIKit
import WebKit

/// The whole app: the Checklists page, full screen, served from the app's own files.
final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {

    private var webView: WKWebView?
    private var loaded = false
    private var pending: [String] = [] // scripts waiting for the page to finish loading
    private var dark: Bool
    private(set) var backgroundColor: UIColor

    init() {
        // the last colours the page asked for, so the first frame already matches its theme
        let d = UserDefaults.standard
        dark = d.bool(forKey: "themeDark")
        let system = UIColor(dynamicProvider: { traits in
            traits.userInterfaceStyle == .dark ? UIColor(red: 0.102, green: 0.122, blue: 0.149, alpha: 1)
                                               : UIColor(red: 0.910, green: 0.925, blue: 0.941, alpha: 1)
        })
        backgroundColor = UIColor(hex: d.string(forKey: "themeBg") ?? "") ?? system
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var preferredStatusBarStyle: UIStatusBarStyle { dark ? .lightContent : .darkContent }

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(SchemeHandler(), forURLScheme: WebFiles.scheme)
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let content = WKUserContentController()
        // tells the page it runs in the app, before any of its own scripts
        content.addUserScript(WKUserScript(source: "window.NATIVE_APP=true;window.NATIVE_FEATURES={live:true,widgets:true,haptics:true,nobar:true,maps:true,quick:true};document.documentElement.classList.add('native');",
                                           injectionTime: .atDocumentStart, forMainFrameOnly: true))
        content.add(MessageProxy(self), name: "native")
        // iCloud sync and the roster from the Calendar: the page's calls, each answered when the work is done
        content.addScriptMessageHandler(ReplyProxy(), contentWorld: .page, name: "cloud")
        content.addScriptMessageHandler(ReplyProxy(), contentWorld: .page, name: "calendar")
        // Apple Maps: the picture of the map, the full-screen map, search, picking a spot
        content.addScriptMessageHandler(ReplyProxy(), contentWorld: .page, name: "maps")
        config.userContentController = content

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.isOpaque = false
        wv.backgroundColor = backgroundColor
        wv.scrollView.backgroundColor = backgroundColor
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.allowsLinkPreview = false
        if #available(iOS 16.4, *) { wv.isInspectable = true }
        hideEdgeBlur(wv.scrollView)
        wv.hideFormAccessoryBar()                     // no ‹ › Done bar above the keyboard
        wv.scrollView.keyboardDismissMode = .interactive // drag down to put the keyboard away
        webView = wv
        view = wv
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        MapsBridge.shared.host = self
        webView?.load(URLRequest(url: WebFiles.startURL))
    }

    /// iOS 26 blurs the top and bottom edges of scrolling views; the page has its own bars, so not here.
    private func hideEdgeBlur(_ sv: UIScrollView) {
        for key in ["topEdgeEffect", "bottomEdgeEffect"] where sv.responds(to: NSSelectorFromString(key)) {
            if let effect = sv.value(forKey: key) as? NSObject, effect.responds(to: NSSelectorFromString("setHidden:")) {
                effect.setValue(true, forKey: "hidden")
            }
        }
    }

    // MARK: - From the app to the page

    private func run(_ script: String) {
        if loaded, let wv = webView { wv.evaluateJavaScript(script, completionHandler: nil) } else { pending.append(script) }
    }

    /// A PDF shared to the app (e.g. the LIDO package from Lido): the page reads it like a dropped file.
    func open(fileURL url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        let data = try? Data(contentsOf: url)
        if scoped { url.stopAccessingSecurityScopedResource() }
        if url.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: url) } // iOS's copy, no longer needed
        guard let pdf = data else { return }
        let address = WebFiles.shared.addIncoming(pdf)
        guard let json = try? JSONSerialization.data(withJSONObject: [address, url.lastPathComponent]),
              let args = String(data: json, encoding: .utf8) else { return }
        run("window.nativeOpenFile&&window.nativeOpenFile.apply(null,\(args))")
    }

    /// One of the app icon's quick actions: "next", "paste", "rest" or "timers"
    func quickAction(_ type: String) {
        guard let json = try? JSONSerialization.data(withJSONObject: [type]),
              let args = String(data: json, encoding: .utf8) else { return }
        run("window.nativeQuick&&window.nativeQuick.apply(null,\(args))")
    }

    /// A new version of the page has been downloaded: the page shows its Update button.
    func updateReady() {
        run("window.nativeUpdateReady&&window.nativeUpdateReady()")
    }

    // MARK: - From the page to the app

    fileprivate func received(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "alerts":
            Alerts.update(body["list"] as? [[String: Any]] ?? [], sound: body["sound"] as? Bool ?? true,
                          alarms: body["alarms"] as? Bool ?? true)
        case "haptic":
            Haptics.play(body["kind"] as? String ?? "light")
        case "live":
            if #available(iOS 16.2, *) {
                LiveFlight.update(route: body["route"] as? String ?? "", items: body["items"] as? [[String: Any]] ?? [])
            }
        case "widgets":
            WidgetData.save(body["trips"] as? [[String: Any]] ?? [])
            QuickActions.update(trips: body["trips"] as? [[String: Any]] ?? [])
        case "theme":
            dark = body["dark"] as? Bool ?? false
            let d = UserDefaults.standard
            d.set(dark, forKey: "themeDark")
            if let hex = body["bg"] as? String, let color = UIColor(hex: hex) {
                d.set(hex, forKey: "themeBg")
                backgroundColor = color
                webView?.backgroundColor = color
                webView?.scrollView.backgroundColor = color
                view.window?.backgroundColor = color
            }
            setNeedsStatusBarAppearanceUpdate()
        default:
            break
        }
    }

    // MARK: - Navigation: the app's own pages stay here, every other link opens outside

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.cancel)
            return
        }
        if [WebFiles.scheme, "about", "blob", "data"].contains(scheme) {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        if navigationAction.targetFrame?.isMainFrame ?? true { UIApplication.shared.open(url) }
    }

    // links that open a new window (target=_blank)
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, url.scheme?.lowercased() != WebFiles.scheme {
            UIApplication.shared.open(url)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        let scripts = pending
        pending.removeAll()
        scripts.forEach { webView.evaluateJavaScript($0, completionHandler: nil) }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loaded = false
    }

    // if iOS stops the page's process to free memory, start it again
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loaded = false
        webView.load(URLRequest(url: WebFiles.startURL))
    }
}

/// Holds the controller weakly, so the page's message handler doesn't keep it alive forever.
private final class MessageProxy: NSObject, WKScriptMessageHandler {
    private weak var target: WebViewController?
    init(_ target: WebViewController) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.received(message)
    }
}

/// Passes the page's calls to iCloud sync ("cloud"), the Calendar ("calendar") or Apple Maps ("maps") and sends each answer back to the page.
@MainActor
private final class ReplyProxy: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard let body = message.body as? [String: Any] else {
            replyHandler(nil, "Not a call")
            return
        }
        let name = message.name
        Task { @MainActor in
            if name == "calendar" {
                replyHandler(await RosterCalendar.shared.handle(body), nil)
            } else if name == "maps" {
                replyHandler(await MapsBridge.shared.handle(body), nil)
            } else {
                replyHandler(await CloudSync.shared.handle(body), nil)
            }
        }
    }
}

extension UIColor {
    /// #rrggbb, as the page's colours are written
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                  blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
}
