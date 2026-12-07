import AppKit

@main
@MainActor
enum TickBarMain {
    private static var appDelegate: AppDelegate?

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let delegate = AppDelegate()
        self.appDelegate = delegate
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = TickerStore()
    private let launchAtLogin = LaunchAtLoginService()
    private let updateService = UpdateService()
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusBarController = StatusBarController(
            store: store,
            launchAtLogin: launchAtLogin,
            updateService: updateService
        )
        store.start()
        updateService.startBackgroundChecks()
    }

    func applicationWillTerminate(_ notification: Notification) {
        updateService.stop()
        store.stop()
    }
}
