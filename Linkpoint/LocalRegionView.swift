import SwiftUI
import UIKit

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
    @StateObject private var runtime = LocalRegionRuntime()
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
                            detail: "On-device hosting is not available in this build yet. Hosting runs only while the app is in the foreground — iOS has no Android-style foreground service to keep a region listening in the background.",
                            systemImage: "server.rack"
                        )
                        .accessibilityIdentifier("settings_local_region_toggle")
                    case .starting:
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Starting local region…")
                        }
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityIdentifier("settings_local_region_toggle")
                    case .hosting:
                        LabeledContent("Local region", value: "Hosting")
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityIdentifier("settings_local_region_toggle")
                    case .failed(let message):
                        UnavailableCapabilityRow(
                            title: "Local region failed",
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
                    .accessibilityLabel("Local region access mode")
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
                                Text("Invite code: \(resolvedCode)")
                                    .linkpointFont(.footnote)
                                    .textSelection(.enabled)
                                Spacer()
                                TimedCopyButton(valueToCopy: resolvedCode, subject: "invite code")
                                    .accessibilityIdentifier("settings_local_region_copy_code")
                            }
                            Text("Add this login URL as a custom grid on the visiting Linkpoint, then use the invite code as its password. Anyone with the shared code can choose a resident name. Use trusted Wi-Fi only; traffic is not encrypted.")
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Device-only mode is active. Switch Access to Share on Wi-Fi/LAN to invite other viewers on this network.")
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        UnavailableCapabilityRow(
                            title: "Join details",
                            detail: shareable
                                ? "The LAN login URL and invite code copy actions appear once on-device hosting is active."
                                : "The login URL copy action appears once on-device hosting is active.",
                            systemImage: "link"
                        )
                        .accessibilityIdentifier("settings_local_region_join_unavailable")
                    }
                } header: {
                    Text("Join")
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .linkpointSheetChrome(title: L10n.Shell.Connected.localRegion)
    }
}
