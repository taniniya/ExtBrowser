import UIKit
@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ app: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = UINavigationController(rootViewController: BrowserViewController())
        w.makeKeyAndVisible(); window = w
        AdBlockEngine.shared.bootstrapBundledRules() // 起動直後から効かせる
        AdBlockEngine.shared.updateFiltersIfStale()  // 裏で完全版へ更新
        ExtensionManager.shared.loadInstalled()
        return true
    }
}
