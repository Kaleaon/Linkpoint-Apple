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
    @StateObject private var runtime = LocalRegionRuntime()
    @State private var shareable: Bool
    @State private var copiedLoginURL = false
    @State private var copiedInviteCode = false

    init() {
        _shareable = State(initialValue: LocalRegionSettings().shareable)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("A compact, single-region OpenSim-compatible sandbox with terrain, objects, local chat and a starter inventory. Resident names and inventory identities are saved on this device. After starting it, choose On-device Local Region on the login screen. Public-internet hosting, scripts and physics are not available in this first runtime.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Your Local Region")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    if runtime.status == .stopped {
                        Text("On-device hosting arrives in the next chunk — the embedded server engine is not in this build yet. You can already visit a region hosted by another Linkpoint on this Wi-Fi network: choose On-device Local Region on the login screen and enter the invite code as the password.")
                            .linkpointFont(.footnote)
                    }
                }

                Section {
                    // Disabled until BF-180-2 (the embedded
                    // server engine) lands: a Run switch that
                    // reports Hosting with no socket behind it
                    // would be a fake.
                    AccessibleSwitchRow(
                        label: "Run local region",
                        checked: .constant(false),
                        enabled: false
                    )
                    .accessibilityIdentifier("settings_local_region_toggle")
                    Text("Hosting runs only while the app is in the foreground — iOS has no Android-style foreground service to keep a region listening in the background.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Hosting")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Picker("Access", selection: $shareable) {
                        Text("Device only").tag(false)
                        Text("Share on Wi-Fi/LAN").tag(true)
                    }
                    .pickerStyle(.segmented)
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
                    Text("Access")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    HStack {
                        Text(runtime.pendingLoginURL)
                            .linkpointFont(.footnote)
                            .textSelection(.enabled)
                        Spacer()
                        Button(copiedLoginURL ? "Copied" : "Copy") {
                            UIPasteboard.general.string = runtime.pendingLoginURL
                            copiedLoginURL = true
                        }
                        .accessibilityLabel(copiedLoginURL ? "Login URL copied" : "Copy login URL")
                        .accessibilityIdentifier("settings_local_region_copy_url")
                    }
                    if shareable {
                        HStack {
                            Text("Invite code: \(runtime.settings.inviteCode)")
                                .linkpointFont(.footnote)
                                .textSelection(.enabled)
                            Spacer()
                            Button(copiedInviteCode ? "Copied" : "Copy") {
                                UIPasteboard.general.string = runtime.settings.inviteCode
                                copiedInviteCode = true
                            }
                            .accessibilityLabel(copiedInviteCode ? "Invite code copied" : "Copy invite code")
                            .accessibilityIdentifier("settings_local_region_copy_code")
                        }
                        Text("Add this login URL as a custom grid on the visiting Linkpoint, then use the invite code as its password. Anyone with the shared code can choose a resident name. Use trusted Wi-Fi only; traffic is not encrypted.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("The share address appears after the server starts. Visitors enter it as a custom grid login URL.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Join")
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .navigationTitle("Local Region")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
