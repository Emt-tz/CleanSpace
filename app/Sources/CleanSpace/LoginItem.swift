import Foundation
import ServiceManagement

/// Manages the "launch at login" login item using the modern SMAppService API.
enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Returns true on success.
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            NSLog("CleanSpace login item toggle failed: \(error)")
            return false
        }
    }
}
