// Linkpoint for iOS — Background session & notifications settings sheet
// (gap G-426-3 wiring over BackgroundSessionPolicy.toggleRows).
//
// iOS parameters honoured:
// - Touch-first: every interactive Toggle enforces the 44 pt minimum
//   touch target floor (`BackgroundSessionPolicy.minTouchTargetPt`).
// - Honest iOS limits: never promises indefinite Android-style background
//   survival, WifiLock, or swipe-kill survival; explains iOS's finite
//   `beginBackgroundTask` grace window, suspension, and deferred relogin.
// - Live persistence: each toggle immediately persists to `UserDefaults`
//   (`auto_reconnect`, `notify_im_group`, `notify_local_chat`,
//   `keep_wifi_on`) and updates runtime policy on `SessionBridge`.

import SwiftUI

struct BackgroundSessionSettingsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if embeddedInNavigationStack {
            formContent
        } else {
            NavigationStack {
                formContent
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                                .frame(minWidth: BackgroundSessionPolicy.minTouchTargetPt,
                                       minHeight: BackgroundSessionPolicy.minTouchTargetPt)
                        }
                    }
            }
        }
    }

    private var formContent: some View {
        Form {
            Section {
                ForEach(BackgroundSessionPolicy.toggleRows, id: \.key) { row in
                    Toggle(isOn: binding(for: row.key)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.title)
                            Text(isOn(for: row.key) ? row.summaryOn : row.summaryOff)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .frame(minHeight: BackgroundSessionPolicy.minTouchTargetPt)
                    .accessibilityIdentifier(row.testTag)
                }
            } header: {
                Text("Reconnect & Message Alerts")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { lifecycleStore.backgroundSessionSettings.keepConnection },
                    set: { lifecycleStore.setKeepConnection($0) }
                )) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Request Brief Background Grace Time")
                        Text(
                            lifecycleStore.backgroundSessionSettings.keepConnection
                                ? "Active — asks iOS for a short system-limited grace window during brief app switches before iOS suspends the app"
                                : "Off — lets iOS suspend immediately when you leave Linkpoint"
                        )
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .frame(minHeight: BackgroundSessionPolicy.minTouchTargetPt)
                .accessibilityIdentifier("settings_keep_connection_toggle")
            } header: {
                Text("iOS Background Limits")
            } footer: {
                Text("iOS does not allow indefinite background connections or fake audio/VoIP modes. Linkpoint can only stay connected during a short, system-determined grace window when you switch apps, and local message alerts deliver only while the app is still alive in that window. After iOS suspends the app, auto-reconnect waits until you return to Linkpoint and restores your session at your last location. Swiping the app closed ends the session.")
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle("Background & Notifications")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func isOn(for key: String) -> Bool {
        switch key {
        case BackgroundSessionSettingsStore.Keys.autoReconnect:
            return lifecycleStore.backgroundSessionSettings.autoReconnect
        case BackgroundSessionSettingsStore.Keys.notifyImGroup:
            return lifecycleStore.backgroundSessionSettings.notifyImGroup
        case BackgroundSessionSettingsStore.Keys.notifyLocalChat:
            return lifecycleStore.backgroundSessionSettings.notifyLocalChat
        default:
            return false
        }
    }

    private func binding(for key: String) -> Binding<Bool> {
        Binding(
            get: { isOn(for: key) },
            set: { value in
                switch key {
                case BackgroundSessionSettingsStore.Keys.autoReconnect:
                    lifecycleStore.setAutoReconnect(value)
                case BackgroundSessionSettingsStore.Keys.notifyImGroup:
                    lifecycleStore.setNotifyImGroup(value)
                case BackgroundSessionSettingsStore.Keys.notifyLocalChat:
                    lifecycleStore.setNotifyLocalChat(value)
                default:
                    break
                }
            }
        )
    }
}
