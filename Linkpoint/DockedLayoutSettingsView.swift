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
    @Environment(\.locale) private var locale
    @State private var dockedEnabled = DockedLayoutFlag.isEnabled()
    @State private var statusText: String?
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    var body: some View {
        Form {
            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Docked.dockedLayoutExperimentalTakesEffect.localized(in: locale),
                    isOn: $dockedEnabled,
                    summary: L10n.Shell.Docked.replacesTheSessionWindowS.localized(in: locale),
                    accessibilityLabelOverride: "Docked layout (experimental)"
                )
                .onChange(of: dockedEnabled) { _, next in
                    DockedLayoutFlag.setEnabled(next)
                    statusText = next
                        ? "Docked layout on — the docked layout applies at your next login."
                        : "Docked layout off — the tabbed window returns at your next login."
                }
                if let statusText {
                    Text(statusText)
                        .linkpointFont(.footnote)
                }
                Button(L10n.Shell.AppShell.logOut.key, role: .destructive) {
                    pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
                        .logout,
                        cancelLabel: L10n.Common.cancel.localized(in: locale)
                    ) {
                        lifecycleStore.logout()
                    }
                }
                .frame(minHeight: 44)
                .accessibilityLabel(L10n.Shell.AppShell.logOut.key)
                .accessibilityIdentifier("docked_settings_logout_button")
            }
        }
        .destructiveConfirmation($pendingDestructiveAction)
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.Connected.dockedLayout.key)
        .navigationBarTitleDisplayMode(.inline)
    }
}
