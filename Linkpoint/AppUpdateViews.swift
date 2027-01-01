// Linkpoint for iOS — App Store update check: the UI.
//
// Mirrors Linkpoint-Android remote main 93fcd098 (mirror cycle 76,
// self-update) in iOS parameters. Android's `UpdateGate` is a
// root-level composable: the throttled auto check once per launch
// plus the Available / Downloading / NeedsInstallPermission /
// Failed dialogs, and `UpdateSettingsRow` is the Settings manual
// check. The iOS gate is the same shape minus the parts iOS cannot
// have: Available and Failed alerts only (no download progress,
// no install-permission detour — F76.5), presented with the
// platform `.alert` / sheet idiom inside the safe area, and the
// Settings sheet follows the ConnectedView sheet pattern (there is
// no unified Settings screen in the iOS shell yet).
//
// All colours, shapes, and type come from the active Linkpoint
// theme — nothing is hardcoded here.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build.

import SwiftUI

/// Root-level App Store update UI: runs the throttled automatic
/// check once per launch (via the view's first appearance) and pops
/// the update alert whenever the controller reports one. Attach to
/// the root content view so it pops on the login screen as well as
/// in session — the Android gate is root-level too.
struct AppUpdateGateModifier: ViewModifier {
    var controller: AppUpdateController
    var coordinator: LaunchModalCoordinator

    private var availableRelease: AppStoreRelease? {
        coordinator.activeUpdateAvailable?.release
    }

    private var availableCurrentVersion: String? {
        coordinator.activeUpdateAvailable?.currentVersion
    }

    private var failedMessage: String? {
        coordinator.activeUpdateFailedMessage
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                controller.checkAuto()
                syncUpdateState(controller.state)
            }
            .onChange(of: controller.state) { _, newState in
                syncUpdateState(newState)
            }
            // "Update available" (Android `UpdateGate` Available
            // dialog, iOS edition): Update now opens the App Store
            // page — the App Store downloads and installs; there
            // is no in-app download or installer on iOS.
            .alert(
                L10n.Shell.Ui.updateAvailable.key,
                isPresented: Binding(
                    get: { availableRelease != nil },
                    set: { showing in
                        if !showing {
                            controller.dismiss()
                            coordinator.cancelAll { modal in
                                if case .updateAvailable = modal { return true }
                                return false
                            }
                        }
                    }
                ),
                presenting: availableRelease
            ) { release in
                Button(L10n.Shell.Updates.updateNow.key) {
                    controller.openAppStore(userConfirmedInstall: true)
                }
                .accessibilityIdentifier("update_now_button")
                Button(L10n.Shell.Updates.skipThisVersion.key) {
                    controller.skip(release: release)
                }
                .accessibilityIdentifier("update_skip_button")
                Button(L10n.Shell.Common.later.key, role: .cancel) {
                    controller.dismiss()
                }
                .accessibilityIdentifier("update_later_button")
            } message: { release in
                Text(availableMessageText(for: release))
            }
            // "Update failed" (Android `UpdateGate` Failed dialog):
            // plain-language message, Retry re-runs the check.
            .alert(
                L10n.Shell.Ui.updateFailed.key,
                isPresented: Binding(
                    get: { failedMessage != nil },
                    set: { showing in
                        if !showing {
                            controller.dismiss()
                            coordinator.cancelAll { modal in
                                if case .updateFailed = modal { return true }
                                return false
                            }
                        }
                    }
                ),
                presenting: failedMessage
            ) { _ in
                Button(L10n.Common.retry.key) {
                    controller.retry()
                }
                .accessibilityIdentifier("update_retry_button")
                Button(L10n.Common.dismiss.key, role: .cancel) {
                    controller.dismiss()
                }
                .accessibilityIdentifier("update_dismiss_button")
            } message: { message in
                Text(message)
            }
    }

    private func syncUpdateState(_ state: AppUpdateState) {
        switch state {
        case .available(let release, let currentVersion):
            coordinator.cancelAll { modal in
                if case .updateFailed = modal { return true }
                return false
            }
            coordinator.enqueue(.updateAvailable(release: release, currentVersion: currentVersion))
        case .failed(let message, _):
            coordinator.cancelAll { modal in
                if case .updateAvailable = modal { return true }
                return false
            }
            coordinator.enqueue(.updateFailed(message: message))
        case .idle, .checking, .upToDate:
            coordinator.cancelAll { modal in
                switch modal {
                case .updateAvailable, .updateFailed:
                    return true
                case .crashReport, .firstRunWelcome:
                    return false
                }
            }
        }
    }

    private func availableMessageText(for release: AppStoreRelease) -> String {
        // Guard against Android sideload-install permission copy ever surfacing on iOS.
        let updateKeys = LocalizationRestoration486.updateEntries
            .map(\.key)
            .filter { !LocalizationRestoration486.androidOnlyKeys.contains($0) }
        var parts = ["Linkpoint \(release.version) is ready on the App Store."]
        if let name = release.name, name != release.version {
            parts.append(name)
        }
        if let current = availableCurrentVersion, !updateKeys.isEmpty {
            parts.append(
                "You're on \(current). The App Store downloads and installs the update — your settings are kept."
            )
        }
        return parts.joined(separator: "\n")
    }
}

extension View {
    /// Attach the App Store update gate (auto check + alerts) to a
    /// root view, serialized through `coordinator`.
    func appUpdateGate(
        _ controller: AppUpdateController,
        coordinator: LaunchModalCoordinator
    ) -> some View {
        modifier(AppUpdateGateModifier(controller: controller, coordinator: coordinator))
    }
}

/// Settings-sheet controls for the manual path: the installed
/// version line, a "Check for updates" button (ignores the
/// auto-check throttle), the inline up-to-date / checking line,
/// and — when an update is available — the release line with the
/// "Open App Store" hand-off. Lives as its own sheet from
/// ConnectedView until the iOS shell grows a unified Settings
/// screen, the same pattern as Camera and Text Mode.
struct UpdateSettingsView: View {
    var controller: AppUpdateController
    var embeddedInNavigationStack: Bool = false
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var body: some View {
        content
            .linkpointSheetChrome(
                title: theme.header("Updates"),
                dismissLabel: L10n.Common.close,
                dismissPlacement: .cancellationAction,
                embeddedInNavigationStack: embeddedInNavigationStack
            )
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(AppLocalization.string("updates.version_build", locale: locale, placeholders: ["version": installedAppVersion(), "build": installedBuildNumber()]))
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                // Not-Linden-Lab disclosure (TPV compliance,
                // mirror cycle 110, Android MoreScreens.kt,
                // 41e8d244 — same wording as the repo README).
                Text(TpvDisclosure.text)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // The App Store is the only update channel on iOS:
                // there is no in-app download, so there is no
                // progress UI and no install-permission step here.
                switch controller.state {
                case .available(let release, let current):
                    // Session 2079: ThemedInline
                    // adoption, update-available notice
                    // (one of the two remaining census
                    // .status banners in this file; the
                    // up-to-date banner below stays for
                    // its own slice). Status maps to
                    // neutral, never positive -- an
                    // available update is a notice, not
                    // a success claim -- polite with no
                    // announcement override, no bottom
                    // action (Open App Store / Skip stay
                    // separate siblings below), font
                    // .body preserved, no banner
                    // identifier existed to preserve.
                    let availablePlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .status,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message:
                            "Linkpoint \(release.version) is ready on the App Store — you're on \(current).",
                        tone: availablePlan.tone,
                        announcementOverride:
                            availablePlan
                            .announcementOverride,
                        font: .body
                    )
                    if let name = release.name, name != release.version {
                        Text(name)
                            .linkpointFont(.body)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button(L10n.Shell.Updates.openAppStore.key) {
                        controller.openAppStore(userConfirmedInstall: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityHint(L10n.Shell.Ui.opensTheAppStorePageTo.key)
                    .accessibilityIdentifier("update_now_button")
                    Button(L10n.Shell.Updates.skipThisVersion.key) {
                        controller.skip(release: release)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityHint(L10n.Shell.Ui.hidesPromptsForThisRelease.key)
                    .accessibilityIdentifier("update_skip_button")
                case .failed(let message, _):
                    // Mirror cycle 1152: ThemedInline
                    // adoption, update-failed error (c1151
                    // spec). Error stays assertive via the
                    // adoption plan, font .body passes
                    // through (s2071 host font/colourblind
                    // parity), no bottom action (Retry
                    // stays a separate sibling below), no
                    // banner identifier existed to preserve.
                    let plan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: message,
                        tone: plan.tone,
                        announcementOverride:
                            plan.announcementOverride,
                        font: .body
                    )
                    Button(L10n.Common.retry.key) {
                        controller.retry()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityHint(L10n.Shell.Ui.checksTheAppStoreForUpdates.key)
                    .accessibilityIdentifier("update_retry_button")
                default:
                    Button(L10n.Shell.Updates.checkForUpdates.key) {
                        controller.checkManual()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .disabled(controller.state == .checking)
                    .accessibilityHint(L10n.Shell.Ui.checksTheAppStoreForA.key)
                    .accessibilityIdentifier("settings_check_updates")
                    if controller.state == .checking {
                        AccessibleLoadingRow(L10n.Shell.Updates.checkingForUpdates.localized(in: locale), font: .footnote)
                        // Enabled Cancel while checking (Android
                        // 8041a326 replaced the disabled
                        // Please-wait button the same way).
                        Button(L10n.Shell.Updates.cancelCheck.key) {
                            controller.cancelCheck()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityIdentifier("update_cancel_check_button")
                    } else if case .upToDate(let version) = controller.state {
                        // Session 2080: ThemedInline
                        // adoption, up-to-date notice
                        // (last AccessibleStatusBanner
                        // in this file). Status maps to
                        // neutral, never positive, per
                        // the adoption table -- polite
                        // with no announcement override,
                        // no bottom action. Incumbent
                        // default font .footnote made
                        // explicit (host default is
                        // .subheadline); the
                        // settings_up_to_date identifier
                        // below is preserved.
                        let upToDatePlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .status,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message:
                                "You're on the latest version — \(version)",
                            tone: upToDatePlan.tone,
                            announcementOverride:
                                upToDatePlan
                                .announcementOverride,
                            font: .footnote
                        )
                        .accessibilityIdentifier("settings_up_to_date")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(theme.scheme.background.color)
        .navigationTitle(theme.header("Updates"))
    }
}
