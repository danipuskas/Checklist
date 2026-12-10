import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?
    private let web = WebViewController()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: windowScene)
        w.backgroundColor = web.backgroundColor
        w.rootViewController = web
        w.makeKeyAndVisible()
        window = w
        WebFiles.shared.onUpdateReady = { [weak self] in self?.web.updateReady() }
        // a PDF that started the app, e.g. shared from Lido
        for context in connectionOptions.urlContexts { web.open(fileURL: context.url) }
        // the app icon's quick actions; one may have started the app
        QuickActions.updateFromSaved()
        if let item = connectionOptions.shortcutItem { web.quickAction(item.type) }
    }

    // a quick action from the app icon while the app was running in the background
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        web.quickAction(shortcutItem.type)
        completionHandler(true)
    }

    // a PDF shared to the app while it's running
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        for context in URLContexts { web.open(fileURL: context.url) }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        WebFiles.shared.checkForUpdate()
    }
}
