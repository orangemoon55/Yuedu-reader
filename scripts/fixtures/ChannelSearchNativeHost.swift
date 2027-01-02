import UIKit

/// A real UIApplicationMain lifecycle for the isolated, dependency-free UIKit gate.
@main
final class ChannelSearchNativeHostDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
        // The evidence parser requires this runtime marker, not just TEST_HOST settings.
        print("CHANNEL_SEARCH_NATIVE_HOST_LAUNCHED: org.readcc.ChannelSearchNativeHost")
        return true
    }
}
