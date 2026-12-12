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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @StateObject private var runtime = LocalRegionRuntime()
    @State private var shareable: Bool

    init() {
        _shareable = State(initialValue: LocalRegionSettings().shareable)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(L10n.Shell.LocalRegion.aCompactSingleRegionOpensim.key)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(L10n.Shell.LocalRegion.yourLocalRegion.key)
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    if runtime.status == .stopped {
                        Text(L10n.Shell.LocalRegion.onDeviceHostingArrivesIn.key)
                    }
                }

                Section {
                    // Disabled until BF-180-2 (the embedded
                    // server engine) lands: a Run switch that
                    // reports Hosting with no socket behind it
                    // would be a fake.
                    AccessibleSwitchRow(
                        title: L10n.Shell.LocalRegion.runLocalRegion.localized(in: locale),
                        isOn: .constant(false),
                        enabled: false
                    )
                    .accessibilityIdentifier("settings_local_region_toggle")
                    Text(L10n.Shell.LocalRegion.hostingRunsOnlyWhileThe.key)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(L10n.Shell.LocalRegion.access.key)
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    HStack {
                        Text(runtime.pendingLoginURL)
                            .font(.footnote)
                            .textSelection(.enabled)
                        Spacer()
                        AccessibleCopyButton(
                            subject: "login URL",
                            valueToCopy: runtime.pendingLoginURL
                        )
                        .accessibilityIdentifier("settings_local_region_copy_url")
                    }
                    if shareable {
                        HStack {
                            Text("Invite code: \(runtime.settings.inviteCode)")
                                .font(.footnote)
                                .textSelection(.enabled)
                            Spacer()
                            AccessibleCopyButton(
                                subject: "invite code",
                                valueToCopy: runtime.settings.inviteCode
                            )
                            .accessibilityIdentifier("settings_local_region_copy_code")
                        }
                        Text(L10n.Shell.LocalRegion.addThisLoginUrlAs.key)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(L10n.Shell.LocalRegion.theShareAddressAppearsAfter.key)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Join")
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .navigationTitle(L10n.Shell.Connected.localRegion.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
