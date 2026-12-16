import SwiftUI

/// Mirror cycle 180 — Android PR #23 (merge b9b7629c):
/// the iOS "Your Local Region" settings panel, in iOS
/// parameters (SwiftUI form, safe-area aware, no Android
/// Compose copy).
///
/// Android's panel (MoreScreens.kt
/// `LocalRegionSettingsPanel`): a run toggle, Device-only /
/// Share-on-Wi-Fi/LAN radio, the login URL + Copy, the
/// invite code + Copy, and the trusted-network warning.
///
/// iOS differences, all deliberate:
/// - There is no Android foreground service on iOS, so
///   hosting runs only while the app is in the foreground.
///   The Run toggle is DISABLED until the embedded server
///   engine lands (BF-180-2) — the panel never shows a
///   Hosting state for a socket that is not listening.
/// - The invite code is generated and Keychain-persisted
///   now, so the LAN-visitor flow is real: a visitor adds
///   the login URL as a custom grid and enters the code as
///   the password.
/// - The login URL shown is the device-only address the
///   engine will host on; the LAN address appears once
///   hosting starts (the engine picks the private Wi-Fi
///   address then).
struct LocalRegionView: View {
    @Environment(\.locale) private var locale
    @State private var runtime = LocalRegionRuntime()
    @State private var shareable: Bool

    init() {
        _shareable = State(initialValue: LocalRegionSettings().shareable)
    }

    var body: some View {
        Form {
            Section {
                Text(L10n.Shell.LocalRegion.aCompactSingleRegionOpensim.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L10n.Shell.LocalRegion.yourLocalRegion.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                if runtime.status == .stopped {
                    Text(L10n.Shell.LocalRegion.onDeviceHostingArrivesIn.key)
                        .linkpointFont(.footnote)
                }
            }

            Section {
                switch runtime.status {
                case .stopped:
                    // Read-only status notice until BF-180-2
                    // (the embedded server engine) lands.
                    UnavailableCapabilityRow(
                        title: L10n.Shell.LocalRegion.runLocalRegion.localized(in: locale),
                        detail: "On-device hosting is not available in this build yet. When available, hosting runs only while the app is open in the foreground because iOS pauses background network listeners.",
                        systemImage: "server.rack"
                    )
                    .accessibilityIdentifier("settings_local_region_toggle")
                case .starting:
                    AccessibleLoadingRow(AppLocalization.string("local_region.starting", locale: locale))
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityIdentifier("settings_local_region_toggle")
                case .hosting:
                    LabeledContent(L10n.Shell.Ui.localRegion.key, value: "Hosting")
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityIdentifier("settings_local_region_toggle")
                case .failed(let message):
                    UnavailableCapabilityRow(
                        title: L10n.Shell.Ui.localRegionFailed.localized(in: locale),
                        detail: message,
                        systemImage: "exclamationmark.triangle",
                        statusLabel: "Failed"
                    )
                    .accessibilityIdentifier("settings_local_region_toggle")
                }
            } header: {
                Text(L10n.Shell.LocalRegion.hosting.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Picker(L10n.Shell.LocalRegion.access.key, selection: $shareable) {
                    Text(L10n.Shell.LocalRegion.deviceOnly.key).tag(false)
                    Text(L10n.Shell.LocalRegion.shareOnWiFiLan.key).tag(true)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityLabel(L10n.Shell.Ui.localRegionAccessMode.key)
                .accessibilityIdentifier("settings_local_region_access")
                .onChange(of: shareable) { _, newValue in
                    runtime.settings.shareable = newValue
                }
                Text(shareable
                    ? "Other Linkpoint viewers on the same local network can visit."
                    : "Only this app on this device can connect.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L10n.Shell.LocalRegion.access.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                if case .hosting(let loginURL, let hostingShareable, let inviteCode) = runtime.status {
                    HStack {
                        Text(loginURL)
                            .linkpointFont(.footnote)
                            .textSelection(.enabled)
                        Spacer()
                        TimedCopyButton(valueToCopy: loginURL, subject: "login URL")
                            .accessibilityIdentifier("settings_local_region_copy_url")
                    }
                    if hostingShareable {
                        let resolvedCode = inviteCode ?? runtime.settings.inviteCode
                        HStack {
                            Text(AppLocalization.string("local_region.invite_code_value", locale: locale, placeholders: ["code": resolvedCode]))
                                .linkpointFont(.footnote)
                                .textSelection(.enabled)
                            Spacer()
                            TimedCopyButton(valueToCopy: resolvedCode, subject: "invite code")
                                .accessibilityIdentifier("settings_local_region_copy_code")
                        }
                        Text(LocalizedStringKey("shell.local_region.add_this_login_url_as"))
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(LocalizedStringKey("local_region.device_only_hint"))
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    UnavailableCapabilityRow(
                        title: L10n.Shell.Ui.joinDetails.localized(in: locale),
                        detail: shareable
                            ? "The LAN login URL and invite code copy actions appear once on-device hosting is active."
                            : "The login URL copy action appears once on-device hosting is active.",
                        systemImage: "link"
                    )
                    .accessibilityIdentifier("settings_local_region_join_unavailable")
                }
            } header: {
                Text(LocalizedStringKey("shell.groups.join"))
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(title: L10n.Shell.Connected.localRegion)
    }
}
