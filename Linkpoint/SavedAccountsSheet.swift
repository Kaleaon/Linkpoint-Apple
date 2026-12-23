// Linkpoint for iOS — saved accounts sheet (Alt Switcher).
//
// Mirror cycle 341 — Android a60b1d1c ("feat(viewer): add new UI
// layout packs and movement preferences"): the "Saved Accounts"
// section of PresenceAndLogsUi.kt's alt dialog, re-expressed in
// iOS parameters — never copied from the Android shell.
//
// iOS parameters honoured:
// - Touch-first: one-tap Switch / Remove at the 44pt floor; no
//   hover/focus affordances, no keyboard shortcuts.
// - Single-window phone/tablet form factor: a NavigationStack
//   sheet, safe-area aware; no desktop window, no maximise
//   control, no resizable frame.
// - Opt-in biometric Keychain passwords (`linkpoint.saved-password`
//   with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` + `.userPresence`
//   ACL) allow one-tap alt switching: `SessionLifecycleStore.switchToSavedAccount`
//   prompts Face ID / Touch ID / device passcode, verifies per-grid ToS
//   and transport security, logs out cleanly, and initiates sign-in for
//   the target alt. When no password is saved, unlock is cancelled, or
//   ToS/transport checks fail, switching falls back cleanly to the
//   pre-filled `LoginView`.
// - The list is the bridge's published saved profiles
//   (most-recent-first, Android `upsertSavedAccount` order);
//   Remove deletes the profile, its MFA hash, and any saved Keychain
//   password.
//
// UNVERIFIED-ON-APPLE: no Xcode exists on this VM. Shape and
// wiring were checked by careful review against SwiftUI
// documentation only.

import SwiftUI

/// The in-world saved-accounts sheet: the Alt Switcher.
/// Presented from the connected view's "Saved accounts" button.
struct SavedAccountsSheet: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss

    /// The Presence settings sheet (mirror cycle 343, Android
    /// a60b1d1c `AltAccountSwitcherDialog.onOpenPresenceSettings`):
    /// the Alt Switcher's "Auto-Reply" button opens the full
    /// Presence & Auto-Response settings.
    @State private var showingPresenceSettings = false
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    var body: some View {
        content
            .linkpointSheetChrome(
                title: L10n.Shell.Ui.presenceSavedAccounts,
                embeddedInNavigationStack: embeddedInNavigationStack,
                showsDismissButton: false
            )
    }

    private var content: some View {
        // Mirror cycle 343: the presence half of Android's
        // AltAccountSwitcherDialog sits above the saved
        // accounts list — status quick-picker + Auto-Reply
        // entry, same dialog, same order as Android. One
        // wrapping VStack (not two NavigationStack children:
        // a TupleView root would overlay the two).
        VStack(alignment: .leading, spacing: 12) {
            AltSwitcherPresenceSection(onOpenSettings: { showingPresenceSettings = true })
            Divider()
            Group {
                if lifecycleStore.savedProfiles.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L10n.Shell.SavedAccounts.signInWithRememberChecked.key)
                            .linkpointFont(.body)
                            .foregroundStyle(.secondary)
                        Text(L10n.Shell.SavedAccounts.switchingOpensTheLoginForm.key)
                            .linkpointFont(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                } else {
                    List(lifecycleStore.savedProfiles, id: \.label) { profile in
                        let gridLabel = SessionBridge.displayLabel(forProfile: profile)
                        let hasSavedPassword = lifecycleStore.hasSavedPassword(
                            gridKey: profile.gridKey,
                            avatarName: profile.name
                        )
                        SavedAccountRow(
                            profile: profile,
                            gridLabel: gridLabel,
                            isActive: isActive(profile),
                            hasSavedPassword: hasSavedPassword,
                            onSwitch: {
                                requestSwitch(to: profile, gridLabel: gridLabel)
                            },
                            onRemove: {
                                requestRemove(profile, gridLabel: gridLabel)
                            }
                        )
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(L10n.Shell.Common.remove.key, role: .destructive) {
                                requestRemove(profile, gridLabel: gridLabel)
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
        }
        // Mirror cycle 343: the sheet now carries both halves
        // of Android's "Presence & Switch Alt" dialog.
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.Ui.presenceSavedAccounts.key)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !embeddedInNavigationStack {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key) { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showingPresenceSettings) {
            PresenceSettingsView(
                config: socialChatStore.presenceConfig,
                chatTypingPreferences: socialChatStore.chatTypingPreferences
            )
        }
        .destructiveConfirmation($pendingDestructiveAction)
    }

    private func requestSwitch(to profile: LoginProfile, gridLabel: String) {
        if lifecycleStore.hasLiveSession {
            pendingDestructiveAction = PendingDestructiveAction.switchSavedAccount(
                name: profile.name,
                gridLabel: gridLabel
            ) {
                dismiss()
                lifecycleStore.switchToSavedAccount(profile)
            }
        } else {
            dismiss()
            lifecycleStore.switchToSavedAccount(profile)
        }
    }

    private func requestRemove(_ profile: LoginProfile, gridLabel: String) {
        pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
            .removeSavedAccount,
            name: profile.name,
            secondary: gridLabel
        ) {
            lifecycleStore.removeSavedAccount(profile)
        }
    }

    /// Android's `isActive` rule (PresenceAndLogsUi.kt): the
    /// row for the account this session signed in as. The
    /// bridge's `lastGridKey` is set at login; the display
    /// name is the connected session's full name.
    private func isActive(_ profile: LoginProfile) -> Bool {
        profile.gridKey.lowercased() == lifecycleStore.lastGridKey.lowercased()
            && profile.name.lowercased() == (lifecycleStore.signedInDisplayName ?? "").lowercased()
    }
}

/// One saved-account row: `name · grid label`, an Active mark
/// for the signed-in account, primary Switch button at the 44pt
/// floor, and Remove isolated in a trailing overflow menu (and
/// trailing swipe action) so destructive removal sits away from
/// routine switching.
private struct SavedAccountRow: View {
    @Environment(\.locale) private var locale

    let profile: LoginProfile
    let gridLabel: String
    let isActive: Bool
    let hasSavedPassword: Bool
    let onSwitch: () -> Void
    let onRemove: () -> Void

    private var accountEntity: String {
        "\(profile.name) · \(gridLabel)"
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(accountEntity)
                    .linkpointFont(.body)
                if isActive {
                    Text(L10n.Shell.Common.active.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                } else if hasSavedPassword {
                    Label {
                        Text(L10n.Shell.Login.savedPasswordBadge.key)
                    } icon: {
                        Image(systemName: "key.fill")
                    }
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(L10n.Shell.Common.switch.key, action: onSwitch)
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(isActive)
                .linkpointEntityActionLabel(
                    action: L10n.Shell.Common.switch.localized(in: locale),
                    entity: accountEntity,
                    fallbackEntity: "account"
                )
                .accessibilityIdentifier("saved_account_switch_\(profile.gridKey)_\(profile.name)")
            Menu {
                Button(role: .destructive, action: onRemove) {
                    Label {
                        Text(L10n.Shell.Common.remove.key)
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
                .linkpointEntityActionLabel(
                    action: L10n.Shell.Common.remove.localized(in: locale),
                    entity: accountEntity,
                    fallbackEntity: "account"
                )
                .accessibilityIdentifier("saved_account_remove_\(profile.gridKey)_\(profile.name)")
            } label: {
                Image(systemName: "ellipsis.circle")
                    .linkpointFont(.body)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(L10n.Shell.Ui.accountActionsFor.formatted(in: locale, ["v1": "\(profile.name)"]))
            .accessibilityIdentifier("saved_account_actions_\(profile.gridKey)_\(profile.name)")
        }
        .frame(minHeight: 44)
    }
}
