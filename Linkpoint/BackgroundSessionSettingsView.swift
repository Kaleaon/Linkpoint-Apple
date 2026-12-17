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
                                Button(L10n.Shell.Common.done.key) { dismiss() }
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
                    Text(L10n.Shell.Notifications.notificationCategories.key)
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
                            #if os(macOS)
                                Text("macOS Notification Settings")
                                    .foregroundStyle(.primary)
                                Text("Manage banners, sounds, and badges in System Settings")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            #else
                                Text(L10n.Shell.Notifications.iosNotificationSettings.key)
                                    .foregroundStyle(.primary)
                                Text(L10n.Shell.Notifications.iosNotificationSettingsHint.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            #endif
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
                Text(L10n.Shell.Notifications.systemNotifications.key)
            } footer: {
                #if os(macOS)
                    Text("macOS manages alert presentation for Linkpoint in System Settings > Notifications.")
                #else
                    Text(L10n.Shell.Notifications.systemNotificationsBody.key)
                #endif
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.AppShell.notificationsTitle.key)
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
        PlatformBridge.openNotificationSettings()
    }
}

// MARK: - Top-level Connection & Background Panel (`settings_connection_panel`)

struct ConnectionBackgroundSettingsView: View {
    @Environment(\.locale) private var locale
    var embeddedInNavigationStack: Bool = false
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(NetworkDataSaverMonitor.self) private var dataSaverMonitor
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
        @Environment(\.openURL) private var openURL
    #endif
    @Environment(\.scenePhase) private var scenePhase

    @State private var powerStatus: IOSBackgroundPowerStatus = currentIOSBackgroundPowerStatus()

    private var subtitleText: String {
        NotificationsConnectionSettingsPolicy.connectionSubtitle(
            autoReconnect: lifecycleStore.backgroundSessionSettings.autoReconnect,
            power: powerStatus
        )
    }

    @AppStorage(PictureInPicturePolicy.settingKey) private var pipEnabled: Bool = PictureInPicturePolicy.settingDefaultEnabled

    var body: some View {
        Group {
            if embeddedInNavigationStack {
                formContent
            } else {
                NavigationStack {
                    formContent
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(L10n.Shell.Common.done.key) { dismiss() }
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
                    title: L10n.Shell.Ui.autoReconnectAfterNetworkChange.localized(in: locale),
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
                    title: L10n.Shell.Ui.requestBriefBackgroundGraceTime.localized(in: locale),
                    isOn: Binding(
                        get: { lifecycleStore.backgroundSessionSettings.keepConnection },
                        set: { lifecycleStore.setKeepConnection($0) }
                    ),
                    summary: lifecycleStore.backgroundSessionSettings.keepConnection
                        ? "Active — asks iOS for a short system-limited grace window during brief app switches before iOS suspends the app"
                        : "Off — lets iOS suspend immediately when you leave Linkpoint",
                    accessibilityIdentifier: SettingsControl.keepWifiOn.identifier
                )

                AccessibleSwitchRow(
                    title: PictureInPicturePolicy.toggleRow.title,
                    isOn: $pipEnabled,
                    summary: pipEnabled
                        ? PictureInPicturePolicy.toggleRow.summaryOn
                        : PictureInPicturePolicy.toggleRow.summaryOff,
                    accessibilityIdentifier: PictureInPicturePolicy.toggleRow.testTag
                )
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.Shell.AppShell.sectionConnectionBackground.key)
                    Text(subtitleText)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings_connection_subtitle")
                }
            }

            dataSaverSection

            #if os(iOS)
                Section {
                    Button {
                        openSystemAppSettings()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.Shell.Notifications.iosBackgroundPowerStatus.key)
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
                    Text(LocalizedStringKey("settings.background.ios_limits_title"))
                } footer: {
                    Text(LocalizedStringKey("settings.background.ios_limits_body"))
                }
            #endif
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.AppShell.sectionConnectionBackground.key)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var dataSaverSection: some View {
        Section {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.Shell.Ui.dataSaverStatus.key)
                        .linkpointFont(.body)
                    Text(dataSaverMonitor.preferences.mode.summary)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(dataSaverMonitor.triggerReason.badgeLabel)
                    .linkpointFont(.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(
                                dataSaverMonitor.isDataSaverActive
                                    ? Color.orange.opacity(0.18)
                                    : Color.green.opacity(0.16)
                            )
                    )
                    .foregroundStyle(
                        dataSaverMonitor.isDataSaverActive ? Color.orange : Color.green
                    )
            }
            .frame(minHeight: CellularDataSaverPolicy.minTouchTargetPt)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                L10n.Shell.Ui.dataSaverStatusSummary.formatted(
                    in: locale,
                    [
                        "v1": dataSaverMonitor.triggerReason.badgeLabel,
                        "v2": dataSaverMonitor.preferences.mode.summary,
                    ]
                )
            )
            .accessibilityIdentifier("settings_data_saver_status_badge")

            Picker(L10n.Shell.Camera.mode.key, selection: Binding(
                get: { dataSaverMonitor.preferences.mode },
                set: { dataSaverMonitor.setMode($0) }
            )) {
                ForEach(CellularDataSaverMode.allCases, id: \.self) { mode in
                    Text(mode.label)
                        .linkpointFont(.body)
                        .tag(mode)
                }
            }
            .frame(minHeight: CellularDataSaverPolicy.minTouchTargetPt)
            .accessibilityLabel(L10n.Shell.Ui.dataSaverMode.key)
            .accessibilityIdentifier("settings_data_saver_mode_picker")

            Picker(L10n.Shell.Ui.textureCapPreset.key, selection: Binding(
                get: { dataSaverMonitor.preferences.preset },
                set: { dataSaverMonitor.setPreset($0) }
            )) {
                ForEach(CellularDataSaverPreset.allCases, id: \.self) { preset in
                    Text(preset.label)
                        .linkpointFont(.body)
                        .tag(preset)
                }
            }
            .frame(minHeight: CellularDataSaverPolicy.minTouchTargetPt)
            .accessibilityLabel(L10n.Shell.Ui.dataSaverTextureCapPreset.key)
            .accessibilityIdentifier("settings_data_saver_preset_picker")

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.Shell.Ui.sessionMeteredData.key)
                        .linkpointFont(.body)
                    Text(dataSaverMonitor.formattedSessionMegabytes)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings_data_saver_session_mb")
                }
                Spacer()
                Button(L10n.Shell.Ui.resetCounter.key) {
                    dataSaverMonitor.resetSessionTrafficCounter()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: CellularDataSaverPolicy.minTouchTargetPt)
                .accessibilityLabel(L10n.Shell.Ui.resetSessionMeteredDataCounter.key)
                .accessibilityIdentifier("settings_data_saver_reset_counter")
            }
            .frame(minHeight: CellularDataSaverPolicy.minTouchTargetPt)

            Picker(L10n.Shell.Ui.sessionBudgetWarning.key, selection: Binding(
                get: { dataSaverMonitor.preferences.budgetWarningMb },
                set: { dataSaverMonitor.setBudgetWarningMb($0) }
            )) {
                ForEach(CellularDataBudgetThreshold.presetOptionsMb, id: \.self) { option in
                    Text(CellularDataBudgetThreshold.label(for: option))
                        .linkpointFont(.body)
                        .tag(option)
                }
            }
            .frame(minHeight: CellularDataSaverPolicy.minTouchTargetPt)
            .accessibilityLabel(L10n.Shell.Ui.sessionDataBudgetWarningThreshold.key)
            .accessibilityIdentifier("settings_data_saver_budget_picker")

            if let warningMessage = dataSaverMonitor.budgetWarningMessage {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(warningMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.primary)
                }
                .padding(.vertical, 6)
                .frame(minHeight: CellularDataSaverPolicy.minTouchTargetPt, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(
                    L10n.Shell.Ui.meteredDataBudgetWarning.formatted(in: locale, ["v1": warningMessage])
                )
                .accessibilityIdentifier("settings_data_saver_budget_warning_banner")
            }
        } header: {
            Text(L10n.Shell.Ui.adaptiveDataSaver.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(
                L10n.Shell.Ui.adaptiveDataSaverFooter.formatted(
                    in: locale,
                    ["v1": dataSaverMonitor.preferences.preset.label]
                )
            )
            .linkpointFont(.footnote)
        }
    }

    #if os(iOS)
        private func openSystemAppSettings() {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
            }
        }
    #endif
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
