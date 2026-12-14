// Linkpoint for iOS — Split Notifications and Connection & Background
// settings views (Mirror Cycle 545 / G-545-1 wiring over
// `NotificationsConnectionSettingsPolicy` and `BackgroundSessionPolicy`).
//
// iOS parameters honoured:
// - Touch-first: every interactive control enforces the >= 44 pt minimum
//   touch target floor (`BackgroundSessionPolicy.minTouchTargetPt`).
// - Honest iOS limits: never shows Android per-channel buttons, never
//   promises indefinite Android-style background survival, WifiLock, or
//   battery-exemption claims; explains iOS's finite `beginBackgroundTask`
//   grace window, suspension, Low Power Mode, Background App Refresh, and
//   deferred relogin.
// - Live persistence: each toggle immediately persists to `UserDefaults`
//   and updates runtime policy on `SessionLifecycleStore` / `SessionBridge`.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// Resolves the live iOS background power status (`Low Power Mode` /
/// `Background Refresh Off` / `Background Unrestricted`).
@MainActor
func currentIOSBackgroundPowerStatus() -> IOSBackgroundPowerStatus {
    let lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    #if canImport(UIKit)
        let backgroundRefreshEnabled = UIApplication.shared.backgroundRefreshStatus == .available
    #else
        let backgroundRefreshEnabled = true
    #endif
    return IOSBackgroundPowerStatus.resolve(
        lowPowerMode: lowPowerMode,
        backgroundRefreshEnabled: backgroundRefreshEnabled
    )
}

// MARK: - Top-level Notifications Panel (`settings_notifications_panel`)

struct NotificationsSettingsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var activeCount: Int {
        NotificationsConnectionSettingsPolicy.activeCategoryCount(
            lifecycleStore.notificationCategoryStates
        )
    }

    private var subtitleText: String {
        NotificationsConnectionSettingsPolicy.notificationsSubtitle(active: activeCount)
    }

    var body: some View {
        Group {
            if embeddedInNavigationStack {
                formContent
            } else {
                NavigationStack {
                    formContent
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { dismiss() }
                                    .frame(
                                        minWidth: BackgroundSessionPolicy.minTouchTargetPt,
                                        minHeight: BackgroundSessionPolicy.minTouchTargetPt
                                    )
                            }
                        }
                }
            }
        }
        .accessibilityIdentifier(SettingsPanelKey.notifications.rawValue)
    }

    private var formContent: some View {
        Form {
            Section {
                ForEach(NotificationCategorySetting.allCases, id: \.self) { category in
                    AccessibleSwitchRow(
                        title: title(for: category),
                        isOn: Binding(
                            get: { lifecycleStore.isNotificationCategoryEnabled(category) },
                            set: { lifecycleStore.setNotificationCategory(category, enabled: $0) }
                        ),
                        summary: summary(
                            for: category,
                            isOn: lifecycleStore.isNotificationCategoryEnabled(category)
                        ),
                        accessibilityIdentifier: category.toggleIdentifier
                    )
                }
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Notification Categories")
                    Text(subtitleText)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings_notifications_subtitle")
                }
            }

            Section {
                Button {
                    openSystemNotificationSettings()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("iOS Notification Settings")
                                .foregroundStyle(.primary)
                            Text("Manage banners, sounds, and badges in system Settings")
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.forward.app")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: BackgroundSessionPolicy.minTouchTargetPt)
                }
                .accessibilityIdentifier(
                    NotificationsConnectionSettingsPolicy.systemNotificationSettingsIdentifier
                )
            } header: {
                Text("System Notifications")
            } footer: {
                Text("iOS manages alert presentation for Linkpoint through one app-level notification setting. Local alerts deliver only while Linkpoint remains active during iOS's brief background grace window.")
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func title(for category: NotificationCategorySetting) -> String {
        switch category {
        case .privateIM:
            return "Private IMs"
        case .groupChat:
            return "Group Chat"
        case .localChat:
            return "Local Chat"
        case .worldAlerts:
            return "World Alerts"
        }
    }

    private func summary(for category: NotificationCategorySetting, isOn: Bool) -> String {
        switch category {
        case .privateIM:
            return isOn
                ? "Active — incoming private instant messages notify while Linkpoint is in its background grace window"
                : "Off — private instant messages stay quiet while backgrounded"
        case .groupChat:
            return isOn
                ? "Active — incoming group chat messages notify while Linkpoint is in its background grace window"
                : "Off — group chat stays quiet while backgrounded"
        case .localChat:
            return isOn
                ? "Active — nearby local chat notifies while backgrounded"
                : "Off — nearby chat stays quiet in the background"
        case .worldAlerts:
            return isOn
                ? "Active — teleport offers, script prompts, and region alerts notify while backgrounded"
                : "Off — world alerts stay quiet while backgrounded"
        }
    }

    private func openSystemNotificationSettings() {
        #if canImport(UIKit)
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                openURL(url)
            } else if let fallback = URL(string: UIApplication.openSettingsURLString) {
                openURL(fallback)
            }
        #endif
    }
}

// MARK: - Top-level Connection & Background Panel (`settings_connection_panel`)

struct ConnectionBackgroundSettingsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var powerStatus: IOSBackgroundPowerStatus = currentIOSBackgroundPowerStatus()

    private var subtitleText: String {
        NotificationsConnectionSettingsPolicy.connectionSubtitle(
            autoReconnect: lifecycleStore.backgroundSessionSettings.autoReconnect,
            power: powerStatus
        )
    }

    var body: some View {
        Group {
            if embeddedInNavigationStack {
                formContent
            } else {
                NavigationStack {
                    formContent
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { dismiss() }
                                    .frame(
                                        minWidth: BackgroundSessionPolicy.minTouchTargetPt,
                                        minHeight: BackgroundSessionPolicy.minTouchTargetPt
                                    )
                            }
                        }
                }
            }
        }
        .accessibilityIdentifier(SettingsPanelKey.connection.rawValue)
        .onAppear {
            powerStatus = currentIOSBackgroundPowerStatus()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if NotificationsConnectionSettingsPolicy.shouldRefreshPowerStatus(
                sceneBecameActive: newPhase == .active
            ) {
                powerStatus = currentIOSBackgroundPowerStatus()
            }
        }
    }

    private var formContent: some View {
        Form {
            Section {
                AccessibleSwitchRow(
                    title: "Auto-Reconnect After Network Change",
                    isOn: Binding(
                        get: { lifecycleStore.backgroundSessionSettings.autoReconnect },
                        set: { lifecycleStore.setAutoReconnect($0) }
                    ),
                    summary: lifecycleStore.backgroundSessionSettings.autoReconnect
                        ? "Active — if the connection drops or you switch networks, Linkpoint logs back in at your last location automatically when you return"
                        : "Off — a dropped connection stays logged out until you sign in again",
                    accessibilityIdentifier: SettingsControl.autoReconnect.identifier
                )

                AccessibleSwitchRow(
                    title: "Request Brief Background Grace Time",
                    isOn: Binding(
                        get: { lifecycleStore.backgroundSessionSettings.keepConnection },
                        set: { lifecycleStore.setKeepConnection($0) }
                    ),
                    summary: lifecycleStore.backgroundSessionSettings.keepConnection
                        ? "Active — asks iOS for a short system-limited grace window during brief app switches before iOS suspends the app"
                        : "Off — lets iOS suspend immediately when you leave Linkpoint",
                    accessibilityIdentifier: SettingsControl.keepWifiOn.identifier
                )
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Connection & Background")
                    Text(subtitleText)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings_connection_subtitle")
                }
            }

            Section {
                Button {
                    openSystemAppSettings()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("iOS Background & Power Status")
                                .foregroundStyle(.primary)
                            Text(powerStatus.subtitle)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.forward.app")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: BackgroundSessionPolicy.minTouchTargetPt)
                }
                .accessibilityIdentifier(SettingsControl.batteryOptimization.identifier)
            } header: {
                Text("iOS Background Limits")
            } footer: {
                Text("iOS does not allow indefinite background connections, Wi-Fi locks, or battery-optimization exemptions. Linkpoint can only stay connected during a short, system-determined grace window when you switch apps. After iOS suspends the app, auto-reconnect waits until you return to Linkpoint and restores your session at your last location. Swiping the app closed ends the session.")
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle("Connection & Background")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func openSystemAppSettings() {
        #if canImport(UIKit)
            if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
            }
        #endif
    }
}

/// Compatibility wrapper retained for any direct modal presentation of
/// background session settings; delegates to `ConnectionBackgroundSettingsView`.
struct BackgroundSessionSettingsView: View {
    var embeddedInNavigationStack: Bool = false

    var body: some View {
        ConnectionBackgroundSettingsView(
            embeddedInNavigationStack: embeddedInNavigationStack
        )
    }
}
