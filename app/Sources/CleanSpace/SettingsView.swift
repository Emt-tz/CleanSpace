import SwiftUI

struct SettingsView: View {
    @AppStorage("menuShowDisk") private var menuShowDisk = true
    @AppStorage("menuShowRAM") private var menuShowRAM = true
    @AppStorage("menuShowNetwork") private var menuShowNetwork = true
    @State private var launchAtLogin = LoginItem.isEnabled

    var body: some View {
        Form {
            Section("General") {
                Toggle("Launch CleanSpace at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { newValue in
                        _ = LoginItem.setEnabled(newValue)
                        // Reflect the real state (in case the toggle failed).
                        launchAtLogin = LoginItem.isEnabled
                    }
                Text("Keeps the menu-bar monitor available even after a restart.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Menu Bar") {
                Toggle("Show free disk space", isOn: $menuShowDisk)
                Toggle("Show RAM usage", isOn: $menuShowRAM)
                Toggle("Show network speed & top app", isOn: $menuShowNetwork)
                Text("Choose what appears next to the CleanSpace icon in the menu bar.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 320)
        .onAppear { launchAtLogin = LoginItem.isEnabled }
    }
}
