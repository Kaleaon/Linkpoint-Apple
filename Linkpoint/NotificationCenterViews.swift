// Linkpoint for iOS — Notification Center drawer, header bell badge,
// LoadURL validation modal, and Script Debit Caution modal
// (Requirements 7 & 8, backed by `NotificationCenterPolicy.swift`).
//
// iOS parameters honoured (`docs/NOTIFICATION-CENTER-IOS.md:70-75`):
// - Safe-area sheet/drawer geometry: 88% width max 420 pt, scrim 0.55.
// - 48 pt minimum touch targets on every button/action.
// - Dynamic Type honest, VoiceOver labels from `NotificationCenterPolicy`.
// - Do Not Disturb suppresses non-caution banners, NEVER suppresses the
//   script debit caution modal, bell, or drawer.

import SwiftUI

// MARK: - Header bell badge button

struct NotificationBellButton: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(VoiceStore.self) private var voiceStore

    private var unread: Int { socialChatStore.unreadNotificationCount }
    private var hasCaution: Bool { socialChatStore.hasCautionNotification }
    private var dnd: Bool { socialChatStore.notificationDoNotDisturb }
    private var badge: String? { NotificationCenterPolicy.badgeLabel(unread: unread) }

    var body: some View {
        Button {
            UiInteractionCuePlayer.shared.play(
                .buttonTap,
                settings: voiceStore.soundAudioSettings
            )
            socialChatStore.showingNotificationDrawer = true
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: dnd ? "bell.slash.fill" : "bell.fill")
                    .linkpointFont(.body)
                    .foregroundStyle(
                        hasCaution
                            ? theme.scheme.error.color
                            : (dnd ? theme.scheme.onSurfaceVariant.color : theme.scheme.onSurface.color)
                    )
                    .frame(minWidth: 48, minHeight: 48)

                if let badge {
                    Text(badge)
                        .linkpointFont(.caption2)
                        .fontWeight(.bold)
                        .foregroundStyle(hasCaution ? theme.scheme.onError.color : theme.extra.onBadge.color)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(hasCaution ? theme.scheme.error.color : theme.extra.badge.color)
                        .clipShape(Capsule())
                        .offset(x: -2, y: 4)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("notification_bell_button")
        .accessibilityLabel(
            NotificationCenterPolicy.bellAccessibilityLabel(
                unread: unread,
                hasCaution: hasCaution,
                doNotDisturb: dnd
            )
        )
    }
}

// MARK: - Notification center drawer sheet

struct NotificationCenterDrawerView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var onOpenSettings: (() -> Void)?

    @State private var selectedTab: NotificationCenterPolicy.FilterTab = .all

    private let tabs: [NotificationCenterPolicy.FilterTab] = [.all, .actionable, .links, .alerts]

    private var filteredItems: [NotificationRecord] {
        NotificationCenterPolicy.filtered(socialChatStore.notifications, tab: selectedTab)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Notifications.doNotDisturb.localized(in: locale),
                    isOn: Binding(
                        get: { socialChatStore.notificationDoNotDisturb },
                        set: { next in
                            socialChatStore
                                .setNotificationDoNotDisturb(next)
                            UiInteractionCuePlayer.shared.play(
                                UiInteractionCuePolicy.toggleCue(
                                    next: next
                                ),
                                settings: voiceStore
                                    .soundAudioSettings
                            )
                        }
                    ),
                    summary: L10n.Shell.Notifications.dndSummary.localized(in: locale),
                    accessibilityIdentifier: "notification_dnd_toggle"
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                Picker(L10n.Shell.Notifications.filterPicker.key, selection: $selectedTab) {
                    ForEach(tabs, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .accessibilityIdentifier("notification_filter_tabs")
                .onChange(of: selectedTab) { oldTab, newTab in
                    UiInteractionCuePlayer.shared.play(
                        UiInteractionCuePolicy.selectionCue(
                            changed: oldTab != newTab
                        ),
                        settings: voiceStore.soundAudioSettings
                    )
                }

                Divider()

                if let error = socialChatStore.scriptPermissionErrorMessage, !error.isEmpty {
                    let errorFg = theme.tintedCapsuleForeground(for: theme.scheme.error, alpha: 0.12).color
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(errorFg)
                            .accessibilityHidden(true)
                        Text(error)
                            .linkpointFont(.footnote)
                            .foregroundStyle(errorFg)
                        Spacer()
                        Button(L10n.Common.dismiss.key) {
                            socialChatStore.clearScriptPermissionError()
                        }
                        .linkpointFont(.footnote)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(theme.scheme.error.color.opacity(0.12))
                    .accessibilityIdentifier("script_permission_error_banner")
                }

                if filteredItems.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "bell.badge")
                            .linkpointFont(.largeTitle)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                            .accessibilityHidden(true)
                        Text(NotificationCenterPolicy.emptyStateLabel(tab: selectedTab))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                } else {
                    List {
                        ForEach(filteredItems, id: \.id) { item in
                            NotificationCardRowView(item: item)
                                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .frame(maxWidth: CGFloat(NotificationCenterPolicy.drawerMaxWidthPt))
            .linkpointScreenSurface()
            .navigationTitle(L10n.Shell.Notifications.title.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key) {
                        // Exactly one drawer-close cue, zero
                        // button-tap (cycle 667 invariant).
                        for cue in UiInteractionCuePolicy
                            .drawerCloseCues(owner: .drawer) {
                            UiInteractionCuePlayer.shared.play(
                                cue,
                                settings: voiceStore
                                    .soundAudioSettings
                            )
                        }
                        socialChatStore.showingNotificationDrawer = false
                        dismiss()
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("notification_drawer_close_button")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if NotificationsConnectionSettingsPolicy.drawerGearVisible(
                        hasHandler: onOpenSettings != nil
                    ) {
                        Button {
                            UiInteractionCuePlayer.shared.play(
                                .buttonTap,
                                settings: voiceStore
                                    .soundAudioSettings
                            )
                            onOpenSettings?()
                            dismiss()
                        } label: {
                            Image(systemName: "gearshape")
                                .frame(
                                    minWidth: CGFloat(NotificationsConnectionSettingsPolicy.drawerGearTargetPt),
                                    minHeight: CGFloat(NotificationsConnectionSettingsPolicy.drawerGearTargetPt)
                                )
                        }
                        .accessibilityIdentifier(NotificationsConnectionSettingsPolicy.drawerGearIdentifier)
                        .accessibilityLabel(NotificationsConnectionSettingsPolicy.drawerGearLabel)
                    }
                    if socialChatStore.unreadNotificationCount > 0 {
                        Button(L10n.Shell.Notifications.markRead.key) {
                            socialChatStore.markAllNotificationsRead()
                        }
                        .accessibilityIdentifier("notification_mark_all_read_button")
                    }
                    Button(L10n.Shell.Notifications.clearRead.key) {
                        socialChatStore.clearReadNotifications()
                    }
                    .accessibilityIdentifier("notification_clear_read_button")
                }
            }
        }
        .linkpointOverlayPane(.notifications)
        .accessibilityIdentifier("notification_center_drawer")
        .paidGroupInviteConfirmationSheet(inDrawer: true)
    }
}

private struct NotificationCardRowView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore
    let item: NotificationRecord

    private var matchingOffer: PendingOfferRow? {
        guard let ref = item.referenceId else { return nil }
        return socialChatStore.pendingOffers.first { $0.id.uuidString == ref }
    }

    private var matchingPermission: ScriptPermissionPrompt? {
        guard let ref = item.referenceId else { return nil }
        return socialChatStore.pendingScriptPermissions.first { $0.referenceId == ref }
    }

    private var matchingDialog: ScriptDialog? {
        #if canImport(UIKit)
            guard let ref = item.referenceId else { return nil }
            return socialChatStore.scriptDialogs.first { dialog in
                let receivedMs = Int64(dialog.receivedAt.timeIntervalSince1970 * 1000)
                return NotificationCenterPolicy.scriptDialogRefId(
                    objectId: dialog.objectId.uuidString,
                    channel: dialog.channel,
                    receivedAt: receivedMs
                ) == ref
            }
        #else
            // SocialChatStore.scriptDialogs is UIKit-gated; no live
            // dialog feed exists on native macOS yet.
            return nil
        #endif
    }

    private var actionKind: NotificationCenterPolicy.CardAction {
        NotificationCenterPolicy.cardAction(
            item: item,
            hasLivePermission: matchingPermission != nil,
            hasLiveOffer: matchingOffer != nil,
            hasLiveDialog: matchingDialog != nil,
            dialogIsTextBox: matchingDialog?.isTextBox ?? false
        )
    }

    var body: some View {
        let cautionFg = theme.tintedCapsuleForeground(for: theme.scheme.error, alpha: 0.12).color
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                if item.requiresCaution {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(cautionFg)
                        .accessibilityHidden(true)
                }
                Text(item.title)
                    .linkpointFont(.subheadline)
                    .fontWeight(.bold)
                    .foregroundStyle(item.requiresCaution ? cautionFg : theme.scheme.onSurface.color)
                Spacer()
                if item.status == .unread {
                    Circle()
                        .fill(theme.scheme.primary.color)
                        .frame(width: 8, height: 8)
                        .accessibilityLabel(L10n.Shell.Notifications.unreadA11y.key)
                }
                Text(Date(timeIntervalSince1970: TimeInterval(item.timestampMs) / 1000),
                     format: .dateTime.hour().minute())
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            }

            if !item.subtitle.isEmpty {
                Text(item.subtitle)
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            }

            if !item.body.isEmpty {
                Text(item.body)
                    .linkpointFont(.subheadline)
            }

            if let summary = item.resolutionSummary, item.isHistory {
                Text(summary)
                    .linkpointFont(.caption)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(theme.scheme.surfaceContainerHigh.color)
                    .clipShape(Capsule())
            }

            actionButtons
        }
        .padding(12)
        .background(
            item.requiresCaution ? theme.scheme.error.color.opacity(0.12) : theme.scheme.surfaceContainer.color,
            in: RoundedRectangle(cornerRadius: 12)
        )
        .opacity(item.isHistory ? 0.65 : 1.0)
        .onTapGesture {
            if item.status == .unread {
                socialChatStore.markNotificationRead(id: item.id)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibleRowActions(unreadRowActions)
        .accessibilityIdentifier("notification_card_\(item.id)")
    }

    private var unreadRowActions: [AccessibleRowAction] {
        guard item.status == .unread else { return [] }
        return [
            AccessibleRowAction(name: "Mark as read") {
                socialChatStore.markNotificationRead(id: item.id)
                LinkpointAccessibilityAnnouncer.announcePolite("Marked \(item.title) as read")
            },
        ]
    }

    @ViewBuilder
    private var actionButtons: some View {
        switch actionKind {
        case .none:
            EmptyView()
        case .grantDeny:
            if let prompt = matchingPermission {
                HStack(spacing: 8) {
                    if item.requiresCaution {
                        Button(L10n.Shell.Notifications.deny.key, role: .destructive) {
                            socialChatStore.answerScriptPermission(prompt, grant: false)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.scheme.error.color)
                        .frame(minHeight: 48)
                        Button(L10n.Shell.Notifications.grant.key) {
                            socialChatStore.answerScriptPermission(prompt, grant: true)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 48)
                    } else {
                        Button(L10n.Shell.Notifications.grant.key) {
                            socialChatStore.answerScriptPermission(prompt, grant: true)
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: 48)
                        Button(L10n.Shell.Notifications.deny.key) {
                            socialChatStore.answerScriptPermission(prompt, grant: false)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 48)
                    }
                }
            }
        case .openLinkDismiss:
            HStack(spacing: 8) {
                Button(L10n.Shell.Notifications.openLink.key) {
                    socialChatStore.markNotificationRead(id: item.id)
                    socialChatStore.pendingWebLinkModal = item
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 48)
                Button(L10n.Common.dismiss.key) {
                    socialChatStore.dismissNotification(id: item.id)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
            }
        case .acceptDecline:
            if let offer = matchingOffer {
                HStack(spacing: 8) {
                    Button(offer.acceptLabel) {
                        socialChatStore.requestAcceptPendingOffer(offer)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 48)
                    Button(L10n.Common.decline.key) {
                        socialChatStore.declinePendingOffer(offer)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 48)
                }
            }
        case .dialogButtons, .dialogTextBox:
            HStack(spacing: 8) {
                Button(L10n.Common.dismiss.key) {
                    #if canImport(UIKit)
                        if let dialog = matchingDialog {
                            socialChatStore.dismissScriptDialog(dialog)
                        }
                    #endif
                    socialChatStore.dismissNotification(id: item.id)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
            }
        case .dismissOnly:
            Button(L10n.Common.dismiss.key) {
                socialChatStore.dismissNotification(id: item.id)
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 48)
        }
    }
}

// MARK: - LoadURL validation modal

struct LoadUrlModalView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let record: NotificationRecord

    private var validation: NotificationCenterPolicy.LoadURLValidation {
        NotificationCenterPolicy.validateLoadURL(record.url)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(record.subtitle.isEmpty ? L10n.Shell.Notifications.scriptedObject.localized(in: locale) : record.subtitle)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                if !record.body.isEmpty {
                    Text(record.body)
                        .linkpointFont(.body)
                }

                switch validation {
                case .valid(let validURL, _, let host):
                    VStack(alignment: .leading, spacing: 6) {
                        Label(
                            L10n.Shell.Notifications.destinationHost.formatted(in: locale, values: ["host": host]),
                            systemImage: "safari"
                        )
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        Text(validURL)
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                            .textSelection(.enabled)
                        Text(L10n.Shell.Notifications.externalBrowserNotice.key)
                            .linkpointFont(.footnote)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.scheme.surfaceContainer.color, in: RoundedRectangle(cornerRadius: 10))

                case .rejected(let reason):
                    let rejectedFg = theme.tintedCapsuleForeground(for: theme.scheme.error, alpha: 0.12).color
                    VStack(alignment: .leading, spacing: 6) {
                        Label(L10n.Shell.Notifications.blockedUnsafeLink.key, systemImage: "exclamationmark.shield.fill")
                            .linkpointFont(.subheadline)
                            .fontWeight(.bold)
                            .foregroundStyle(rejectedFg)
                        Text(reason)
                            .linkpointFont(.footnote)
                            .foregroundStyle(rejectedFg)
                        if let raw = record.url, !raw.isEmpty {
                            Text(raw)
                                .linkpointFont(.caption)
                                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.scheme.error.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }

                Spacer()

                HStack(spacing: 12) {
                    Button(L10n.Common.cancel.key) {
                        socialChatStore.pendingWebLinkModal = nil
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityIdentifier("load_url_cancel_button")

                    Button(L10n.Shell.Notifications.openLink.key) {
                        if case .valid(let validURL, _, _) = validation,
                           let target = URL(string: validURL) {
                            openURL(target) { accepted in
                                if accepted {
                                    socialChatStore.markWebLinkOpened(id: record.id)
                                }
                                socialChatStore.pendingWebLinkModal = nil
                                dismiss()
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .disabled({
                        if case .valid = validation { return false }
                        return true
                    }())
                    .accessibilityIdentifier("load_url_open_button")
                }
            }
            .padding(16)
            .linkpointScreenSurface()
            .navigationTitle(L10n.Shell.Notifications.webLinkRequestTitle.key)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
        .accessibilityIdentifier("load_url_modal")
    }
}

// MARK: - Script debit / elevated caution modal (NEVER suppressed by DND)

struct ScriptDebitCautionModalView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss

    let prompt: ScriptPermissionPrompt

    var body: some View {
        let cautionBoxFg = theme.tintedCapsuleForeground(for: theme.scheme.error, alpha: 0.12).color
        return NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .linkpointFont(.title2)
                        .foregroundStyle(theme.scheme.error.color)
                        .accessibilityHidden(true)
                    Text(NotificationCenterPolicy.cautionTitle(questions: prompt.questions))
                        .linkpointFont(.headline)
                        .foregroundStyle(theme.scheme.error.color)
                        .linkpointHeading(.h2)
                }

                Text(NotificationCenterPolicy.cautionBody(questions: prompt.questions))
                    .linkpointFont(.body)

                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.Shell.Notifications.objectField.formatted(in: locale, values: [
                        "name": prompt.objectName.isEmpty
                            ? L10n.Shell.Notifications.scriptedObject.localized(in: locale)
                            : prompt.objectName,
                    ]))
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                    Text(L10n.Shell.Notifications.ownerField.formatted(in: locale, values: [
                        "name": prompt.objectOwner.isEmpty
                            ? L10n.Shell.Notifications.unknownOwner.localized(in: locale)
                            : prompt.objectOwner,
                    ]))
                    .linkpointFont(.subheadline)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    Text(L10n.Shell.Notifications.requestedField.formatted(in: locale, values: [
                        "permissions": prompt.permissionLabels.joined(separator: ", "),
                    ]))
                    .linkpointFont(.footnote)
                    .fontWeight(.semibold)
                    .foregroundStyle(cautionBoxFg)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.scheme.error.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))

                if let error = socialChatStore.scriptPermissionErrorMessage, !error.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .foregroundStyle(cautionBoxFg)
                            .accessibilityHidden(true)
                        Text(error)
                            .linkpointFont(.footnote)
                            .foregroundStyle(cautionBoxFg)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.scheme.error.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityIdentifier("script_caution_error_banner")
                }

                Spacer()

                VStack(spacing: 10) {
                    Button(role: .destructive) {
                        if case .sent = socialChatStore.answerScriptPermission(prompt, grant: false) {
                            dismiss()
                        }
                    } label: {
                        Text(L10n.Shell.Notifications.denyPermission.key)
                            .fontWeight(.bold)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.scheme.error.color)
                    .accessibilityIdentifier("script_caution_deny_button")

                    Button {
                        if case .sent = socialChatStore.answerScriptPermission(prompt, grant: true) {
                            dismiss()
                        }
                    } label: {
                        Text(L10n.Shell.Notifications.grant.key)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("script_caution_grant_button")
                }
            }
            .padding(16)
            .linkpointScreenSurface()
            .navigationTitle(L10n.Shell.Notifications.securityWarningTitle.key)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
        .accessibilityIdentifier("script_debit_caution_modal")
    }
}

// MARK: - Standard (non-caution) script permission modal

struct ScriptPermissionModalView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss

    let prompt: ScriptPermissionPrompt

    var body: some View {
        let errorFg = theme.tintedCapsuleForeground(for: theme.scheme.error, alpha: 0.12).color
        return NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "lock.shield")
                        .linkpointFont(.title2)
                        .foregroundStyle(theme.scheme.primary.color)
                        .accessibilityHidden(true)
                    Text("Script Permission Request")
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.Shell.Notifications.objectField.formatted(in: locale, values: [
                        "name": prompt.objectName.isEmpty
                            ? L10n.Shell.Notifications.scriptedObject.localized(in: locale)
                            : prompt.objectName,
                    ]))
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                    Text(L10n.Shell.Notifications.ownerField.formatted(in: locale, values: [
                        "name": prompt.objectOwner.isEmpty
                            ? L10n.Shell.Notifications.unknownOwner.localized(in: locale)
                            : prompt.objectOwner,
                    ]))
                    .linkpointFont(.subheadline)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    Text(L10n.Shell.Notifications.requestedField.formatted(in: locale, values: [
                        "permissions": prompt.permissionLabels.joined(separator: ", "),
                    ]))
                    .linkpointFont(.footnote)
                    .fontWeight(.semibold)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.scheme.surfaceContainer.color, in: RoundedRectangle(cornerRadius: 10))

                if let error = socialChatStore.scriptPermissionErrorMessage, !error.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .foregroundStyle(errorFg)
                            .accessibilityHidden(true)
                        Text(error)
                            .linkpointFont(.footnote)
                            .foregroundStyle(errorFg)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.scheme.error.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityIdentifier("script_permission_error_banner")
                }

                Spacer()

                HStack(spacing: 12) {
                    Button {
                        if case .sent = socialChatStore.answerScriptPermission(prompt, grant: false) {
                            dismiss()
                        }
                    } label: {
                        Text(L10n.Shell.Notifications.deny.key)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("script_permission_deny_button")

                    Button {
                        if case .sent = socialChatStore.answerScriptPermission(prompt, grant: true) {
                            dismiss()
                        }
                    } label: {
                        Text(L10n.Shell.Notifications.grant.key)
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("script_permission_grant_button")
                }
            }
            .padding(16)
            .linkpointScreenSurface()
            .navigationTitle("Script Permissions")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
        .accessibilityIdentifier("script_permission_modal")
    }
}
