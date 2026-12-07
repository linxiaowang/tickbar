import Foundation
import ServiceManagement

@MainActor
public final class LaunchAtLoginService: ObservableObject {
    @Published public private(set) var isEnabled: Bool = false
    public let isSupported: Bool

    public init() {
        // SMAppService requires running inside a real .app bundle
        self.isSupported = Bundle.main.bundleURL.pathExtension == "app"
        refresh()
    }

    public func refresh() {
        guard isSupported else {
            isEnabled = false
            return
        }
        isEnabled = (SMAppService.mainApp.status == .enabled)
    }

    public func setEnabled(_ enabled: Bool) {
        guard isSupported else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Keep UI synchronized with actual OS state if registration fails
        }
        refresh()
    }
}
