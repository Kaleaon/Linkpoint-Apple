// Linkpoint for iOS — docked-layout setting (O2, desktop
// overhaul scope §4 item 2; mirror cycle 126: T125.1).
//
// The iOS form of the bridge's Settings-tab checkbox
// (`Main.kt:1273`, `:2751`, `:4344` — "Docked layout
// (experimental) — takes effect at next login"): a SwiftUI Toggle
// over the same `layout.docked.enabled` key, persisted through
// `DockedLayoutFlag` (UserDefaults, literal "true"/"false").
// The flag is read once, at session-window build time, so the
// toggle takes effect at the next login, never mid-session
// (O2 D-O2-1 / D-O2-2 carried).
//
// iOS parameters: a `Form` with a Toggle — touch-first, 44-pt
// minimum hit targets, no hover semantics. The view is reachable
// two ways: the "Docked layout" button in the tabbed session
// window's settings list (`ConnectedView`), and the Settings
// panel inside the docked window itself (its `settings` builder
// — `DockedSessionHost.panelBuilders`), so the toggle stays
// reachable whichever window is live.
//
// TODO(first-Xcode-build): the `Form` + `Toggle` + `.onChange`
// wiring is a first-build pin (T125.3) — no Xcode compile on
// this VM, Apple proof pending.

import SwiftUI

/// The docked-layout setting pane: one Toggle, the trunk's
/// description in its words, and the applied status line.
struct DockedLayoutSettingsView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @State private var dockedEnabled = DockedLayoutFlag.isEnabled()
    @State private var statusText: String?

    var body: some View {
        Form {
            Section {
                Toggle(
                    "Docked layout (experimental) — takes effect at next login",
                    isOn: $dockedEnabled
                )
                .onChange(of: dockedEnabled) { _, next in
                    DockedLayoutFlag.setEnabled(next)
                    statusText = next
                        ? "Docked layout on — the docked layout applies at your next login."
                        : "Docked layout off — the tabbed window returns at your next login."
                }
                .accessibilityLabel("Docked layout (experimental)")
                Text("Replaces the session window's tab strip with docked panels around the 3D view — Chat at the bottom, Friends left, Nearby right, minimap corner, floating dialogs for Offers, Settings, Camera and Voice. Panels that have not migrated yet stay in a MORE · LEGACY strip. Off by default.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                if let statusText {
                    Text(statusText)
                        .linkpointFont(.footnote)
                }
                Button("Log out", role: .destructive) {
                    lifecycleStore.logout()
                }
                .frame(minHeight: 44)
                .accessibilityLabel("Log out")
                .accessibilityIdentifier("docked_settings_logout_button")
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle("Docked layout")
        .navigationBarTitleDisplayMode(.inline)
    }
}
