import AppKit
import ApplicationServices
import NotchDrawerCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var store: TrayStore
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var accessibilityTrusted = AXIsProcessTrusted()

    var body: some View {
        Form {
            Section("Tray Lifecycle") {
                HStack {
                    Text("Auto-clear delay")
                    Spacer()
                    Text("\(Int(store.settings.autoClearDelaySeconds))s")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: $store.settings.autoClearDelaySeconds, in: 3...15, step: 1)

                HStack {
                    Text("Idle timeout")
                    Spacer()
                    Text("\(Int(store.settings.idleTimeoutMinutes)) min")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: $store.settings.idleTimeoutMinutes, in: 5...60, step: 5)

                Toggle("Clear tray when Mac sleeps", isOn: $store.settings.clearOnSleep)
            }

            Section("Interaction") {
                HStack {
                    Text("Hover dwell")
                    Spacer()
                    Text("\(store.settings.hoverDwellMilliseconds) ms")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(store.settings.hoverDwellMilliseconds) },
                        set: { store.settings.hoverDwellMilliseconds = Int($0) }
                    ),
                    in: 100...500,
                    step: 25
                )

                Toggle("Subtle Force Touch haptics", isOn: $store.settings.enableHaptics)

                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }

            Section("Shortcuts & Permissions") {
                LabeledContent("Summon at cursor", value: "⌥Space")
                LabeledContent("Mid-drag summon", value: "Double-tap ⌥")
                LabeledContent("Global paste to tray", value: "⌥⇧V")

                HStack {
                    Text("Accessibility (optional, helps global Option summon)")
                        .font(.caption)
                    Spacer()
                    if accessibilityTrusted {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.caption)
                    } else {
                        Button("Open Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 420)
        .onAppear {
            refreshSystemStatuses()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshSystemStatuses()
        }
    }

    private func refreshSystemStatuses() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
        accessibilityTrusted = AXIsProcessTrusted()
    }
}
