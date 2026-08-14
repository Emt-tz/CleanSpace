import SwiftUI
import AppKit

@main
struct CleanSpaceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()
    @StateObject private var monitor = Monitor.shared
    @AppStorage("menuShowDisk") private var menuShowDisk = true
    @AppStorage("menuShowRAM") private var menuShowRAM = true
    @AppStorage("menuShowNetwork") private var menuShowNetwork = true

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView()
                .environmentObject(state)
                .environmentObject(monitor)
                .onAppear { monitor.setMenuNetworkEnabled(menuShowNetwork) }
                .onChange(of: menuShowNetwork) { monitor.setMenuNetworkEnabled($0) }
        }
        .defaultSize(width: 1200, height: 760)

        Settings {
            SettingsView()
        }

        MenuBarExtra {
            MenuBarView()
                .environmentObject(state)
                .environmentObject(monitor)
        } label: {
            // Live disk-free + RAM + network readout in the menu bar (configurable).
            Image(systemName: menuBarSymbol)
            if menuShowDisk, let free = monitor.bootDisk?.free {
                Text(formatBytes(free))
            }
            if menuShowRAM {
                Image(systemName: "memorychip")
                if let mem = monitor.memory {
                    Text("\(mem.pressure)%")
                }
            }
            if menuShowNetwork {
                Text("↓\(shortRate(monitor.totalDownRate)) ↑\(shortRate(monitor.totalUpRate))")
                if let top = monitor.topNetworkApp {
                    Text("· \(top.name)")
                }
            }
        }
        .menuBarExtraStyle(.window)
    }

    /// Drive icon whose fill reflects how full the boot disk is.
    private var menuBarSymbol: String {
        guard let f = monitor.bootDisk?.usedFraction else { return "internaldrive" }
        return f >= 0.9 ? "internaldrive.fill" : "internaldrive"
    }
}

/// Ensures the app becomes a normal foreground app with a Dock icon and grabs
/// focus even when launched from the terminal / `open`.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Keep running in the menu bar after the window is closed so it can keep
    /// monitoring. The user quits explicitly from the menu-bar panel.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Reopen the main window when the Dock icon is clicked and no window exists.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows {
            NSApp.activate(ignoringOtherApps: true)
            for window in NSApp.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }
}
