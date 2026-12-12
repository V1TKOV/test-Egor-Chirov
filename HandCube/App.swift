import UIKit
import SwiftUI

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        let root = UIViewController()
        let launcher = UIHostingController(rootView: StudioHome { [weak root] route, stereo in
            guard let root, root.presentedViewController == nil else { return }
            let launch: (StudioRoute) -> Void = { [weak root] mode in
                let controller = StudioSession()
                controller.singleView = !stereo
                controller.pendingRoute = mode
                controller.modalPresentationStyle = .fullScreen
                root?.present(controller, animated: true)
            }
            switch route {
            case .controller:
                let tester = ControllerTestController()
                tester.modalPresentationStyle = .fullScreen
                root.present(tester, animated: true)
            case .youtube, .spotify:
                MediaHub.shared.presentPhone(route == .youtube ? .youtube : .spotify, from: root) { enter in
                    if enter { launch(route) }
                }
            default: launch(route)
            }
        })
        root.overrideUserInterfaceStyle = .dark
        root.addChild(launcher)
        launcher.view.frame = root.view.bounds
        launcher.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        root.view.addSubview(launcher.view)
        launcher.didMove(toParent: root)
        window.rootViewController = root
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}
