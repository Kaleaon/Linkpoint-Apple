// Linkpoint for iOS — Notification Center drawer, header bell badge,
// and Script Debit Caution modal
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
    @Environment(\.locale) private var locale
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
                doNotDisturb: dnd,
                labels: NotificationBellAndCalendarChooserLabels
                    .localized(in: locale)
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
                    Text(tab.labelKey.key).tag(tab)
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
                .linkpointFormSurface()
            }
        }
        .frame(maxWidth: CGFloat(NotificationCenterPolicy.drawerMaxWidthPt))
        .linkpointScreenSurface()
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
        .linkpointSheetChrome(
            title: L10n.Shell.Notifications.title,
            showsDismissButton: false
        )
        .linkpointOverlayPane(.notifications)
        .accessibilityIdentifier("notification_center_drawer")
        .paidGroupInviteConfirmationSheet(inDrawer: true)
    }
}

private struct NotificationCardRowView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SessionModalCoordinator.self) private var modalCoordinator
    let item: NotificationRecord

    private var matchingOffer: PendingOfferRow? {
        guard let ref = item.referenceId else { return nil }
        return socialChatStore.pendingOffers.first { $0.id.uuidString == ref }
    }

    /// `@tplure=n` (session 1518): same gate as the
    /// offers banner — blocked lure shows its reason
    /// with Accept disabled, Decline stays available.
    /// The app root injects the commerce store and
    /// locale into every scene, drawer included.
    private func lureBlockedNotice(
        for offer: PendingOfferRow
    ) -> String? {
        guard case .lure(_, let fromId, _, _) = offer else {
            return nil
        }
        return RlvaUiGateDecision.teleportLureBlockedNotice(
            store: commerceInventoryStore.rlvaRestrictions,
            senderId: fromId,
            locale: locale
        )
    }

    /// `@shownames=n` (s2045 policy, c1132 host): a
    /// resident offer card subtitle anonymises in the
    /// drawer; object/group/conference subtitles keep
    /// their names. Same gate source as the offers
    /// banner (`RlvaUiGateDecision.hideNames`).
    private var cardSubtitle: String {
        RlvaOfferNameRedactionPolicy.notificationCardSubtitle(
            record: item,
            hideNames: RlvaUiGateDecision.decide(
                store: commerceInventoryStore.rlvaRestrictions
            ).hideNames,
            anonymousResidentLabel: AppLocalization.string(
                RlvaOfferNameRedactionPolicy.anonymousResidentKey,
                locale: locale
            )
        )
    }

    /// Session 2059: Android f369bfd3 notification-card
    /// arm of the shared feedback-card chrome resolver
    /// (s2050 policy; banner host s2058). Android
    /// resolveNotificationCardSurfaceStyle uses only the
    /// border from the resolver, so this host does too:
    /// accent error for an active caution card, primary
    /// when unread, outlineVariant otherwise (iOS has
    /// no alert-severity channel, so Android's severity
    /// arm has no input here); width 1 pt active, 0.5 pt
    /// history (policy floors at the control width);
    /// requireCardBorder false. Quiet/rule/flat cards
    /// and tonal cards outside high contrast keep
    /// Android's borderless arms; Brutalist (canonical
    /// key; no shipped iOS pack yet) always borders.
    private var feedbackCardBorder:
        FeedbackCardChromePolicy.Border?
    {
        let isBrutalist = SemanticLookPrimitivesPolicy
            .resolveCanonicalKey(theme.layout.key)
            == "brutalist"
        let card = theme.layout.semanticLook.card
        let hc = highContrast || theme.highContrast
        if !isBrutalist
            && (card == .quiet || card == .rule
                || card == .flat
                || (card == .tonal && !hc)) {
            return nil
        }
        let isUnread = item.status == .unread
        let hasActiveAccent =
            (item.requiresCaution && item.isActive)
            || isUnread
        let accent: LinkpointRGB =
            item.requiresCaution && item.isActive
            ? theme.scheme.error
            : isUnread
                ? theme.scheme.primary
                : theme.scheme.outlineVariant
        return FeedbackCardChromePolicy.resolve(
            isBrutalist: isBrutalist,
            accent: accent,
            isActive: hasActiveAccent,
            outlineVariant: theme.scheme.outlineVariant,
            surfaceContainerLowest:
                theme.scheme.surfaceContainerLowest,
            containerColor: item.requiresCaution
                && item.isActive
                ? theme.scheme.errorContainer
                : theme.scheme.surfaceContainer,
            cardSurface: theme.scheme.surface,
            cardContrastSurface:
                theme.scheme.surfaceContainerHigh,
            panelSurface: theme.scheme.surfaceContainer,
            controlBorderWidthPt:
                Double(theme.controlBorderWidth),
            highContrast: hc,
            uppercaseLabels: theme.layout.uppercaseHeaders,
            headerLetterSpacing:
                Double(theme.layout.headerLetterSpacing),
            cardBorderPresent: theme.layout.borderWidth > 0,
            requireCardBorder: false,
            nonBrutalistBorderColor: accent,
            nonBrutalistBorderAlpha: 1,
            nonBrutalistBorderWidthPt:
                item.isActive ? 1 : 0.5).border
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

    private var activeRegionRestart: RegionRestartState? {
        guard item.isActive,
              let state = lifecycleStore.regionRestartState,
              state.notificationId == item.id else { return nil }
        return state
    }

    private var actionKind: NotificationCenterPolicy.CardAction {
        NotificationCenterPolicy.cardAction(
            item: item,
            hasLivePermission: matchingPermission != nil,
            hasLiveOffer: matchingOffer != nil,
            hasLiveDialog: matchingDialog != nil,
            dialogIsTextBox: matchingDialog?.isTextBox ?? false,
            isActiveRegionRestart: activeRegionRestart != nil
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

            if !cardSubtitle.isEmpty {
                Text(cardSubtitle)
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            }

            if !item.body.isEmpty {
                Text(item.body)
                    .linkpointFont(.subheadline)
            }

            if let restartState = activeRegionRestart {
                RegionRestartCountdownBadgeView(restartAtMs: restartState.restartAtMs)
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
        .overlay {
            if let border = feedbackCardBorder {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(
                        border.color.color
                            .opacity(border.alpha),
                        lineWidth: CGFloat(border.widthPt))
                    .allowsHitTesting(false)
            }
        }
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
                    socialChatStore.showingNotificationDrawer = false
                    lifecycleStore.notificationPresentation.openWebLinkCaution(item)
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: CGFloat(NotificationCenterPolicy.minTouchTargetPt))
                Button(L10n.Common.dismiss.key) {
                    socialChatStore.dismissNotification(id: item.id)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: CGFloat(NotificationCenterPolicy.minTouchTargetPt))
            }
        case .acceptDecline:
            if let offer = matchingOffer {
                if let notice = lureBlockedNotice(for: offer) {
                    Text(notice)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("notification_lure_blocked_notice")
                }
                HStack(spacing: 8) {
                    Button(offer.acceptLabel) {
                        socialChatStore.requestAcceptPendingOffer(offer)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 48)
                    .disabled(lureBlockedNotice(for: offer) != nil)
                    Button(L10n.Common.decline.key) {
                        socialChatStore.declinePendingOffer(offer)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 48)
                }
            }
        case .dialogButtons, .dialogTextBox:
            HStack(spacing: 8) {
                #if canImport(UIKit)
                    if let dialog = matchingDialog {
                        Button(LocalizedStringKey(ChatDirectReplyPolicy.replyLabelKey)) {
                            socialChatStore.markNotificationRead(id: item.id)
                            socialChatStore.showingNotificationDrawer = false
                            modalCoordinator.transition(to: .scriptDialog(id: dialog.id))
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: CGFloat(NotificationCenterPolicy.minTouchTargetPt))
                        .accessibilityIdentifier("notification_dialog_reply_\(item.id)")
                    }
                #endif
                Button(L10n.Common.dismiss.key) {
                    #if canImport(UIKit)
                        if let dialog = matchingDialog {
                            socialChatStore.dismissScriptDialog(dialog)
                        }
                    #endif
                    socialChatStore.dismissNotification(id: item.id)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: CGFloat(NotificationCenterPolicy.minTouchTargetPt))
            }
        case .regionRestartEvacuation:
            RegionRestartEvacuationControlsView(
                notificationId: item.id,
                surface: .notificationCard,
                onDismissCard: { id in
                    socialChatStore.dismissNotification(id: id)
                }
            )
        case .dismissOnly:
            Button(L10n.Common.dismiss.key) {
                socialChatStore.dismissNotification(id: item.id)
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 48)
        }
    }
}

// MARK: - Script debit / elevated caution modal (NEVER suppressed by DND)

struct ScriptDebitCautionModalView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(ExperienceCacheStore.self) private var experienceStore
    @Environment(\.dismiss) private var dismiss

    let prompt: ScriptPermissionPrompt

    @State private var inspectedExperience: ExperienceProfileSheetTarget?

    var body: some View {
        let cautionBoxFg = theme.tintedCapsuleForeground(for: theme.scheme.error, alpha: 0.12).color
        return VStack(alignment: .leading, spacing: 14) {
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
                .accessibilityLabel(
                    ScriptCautionAndGroupNoticeLabels
                        .localized(in: locale)
                        .announcement(
                            title: NotificationCenterPolicy
                                .cautionTitle(
                                    questions: prompt.questions
                                ),
                            object: prompt.objectName.isEmpty
                                ? L10n.Shell.Notifications
                                .scriptedObject
                                .localized(in: locale)
                                : prompt.objectName,
                            owner: prompt.objectOwner.isEmpty
                                ? L10n.Shell.Notifications
                                .unknownOwner
                                .localized(in: locale)
                                : prompt.objectOwner,
                            body: NotificationCenterPolicy
                                .cautionBody(
                                    questions: prompt.questions
                                )
                        )
                )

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

            if prompt.isExperienceRequest {
                ScriptPermissionExperienceCard(
                    experienceId: prompt.experienceId,
                    onInspect: { id in
                        inspectedExperience = ExperienceProfileSheetTarget(id: id)
                    }
                )
            }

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

                if !(socialChatStore.scriptPermissionErrorMessage ?? "").isEmpty {
                    Button {
                        socialChatStore.dismissScriptPermissionLocally(prompt)
                        dismiss()
                    } label: {
                        Text(L10n.Common.dismiss.key)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("script_caution_dismiss_button")
                }
            }
        }
        .padding(16)
        .linkpointSheetChrome(
            title: L10n.Shell.Notifications.securityWarningTitle,
            dismissLabel: L10n.Common.dismiss,
            showsDismissButton: !(socialChatStore.scriptPermissionErrorMessage ?? "").isEmpty,
            onDismiss: !(socialChatStore.scriptPermissionErrorMessage ?? "").isEmpty
                ? {
                    socialChatStore.dismissScriptPermissionLocally(prompt)
                    dismiss()
                }
                : nil
        )
        .presentationDetents([.medium])
        .accessibilityIdentifier("script_debit_caution_modal")
        .sheet(item: $inspectedExperience) { target in
            ExperienceProfileSheetView(experienceId: target.id)
        }
        .task(id: prompt.experienceId) {
            if let experienceId = prompt.experienceId {
                _ = await experienceStore.fetchProfile(id: experienceId)
            }
        }
    }
}

// MARK: - Standard (non-caution) script permission modal

struct ScriptPermissionModalView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(ExperienceCacheStore.self) private var experienceStore
    @Environment(\.dismiss) private var dismiss

    let prompt: ScriptPermissionPrompt

    @State private var inspectedExperience: ExperienceProfileSheetTarget?

    var body: some View {
        let errorFg = theme.tintedCapsuleForeground(for: theme.scheme.error, alpha: 0.12).color
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield")
                    .linkpointFont(.title2)
                    .foregroundStyle(theme.scheme.primary.color)
                    .accessibilityHidden(true)
                Text(L10n.Shell.Notifications.scriptPermissionRequest.key)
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

            if prompt.isExperienceRequest {
                ScriptPermissionExperienceCard(
                    experienceId: prompt.experienceId,
                    onInspect: { id in
                        inspectedExperience = ExperienceProfileSheetTarget(id: id)
                    }
                )
            }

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

            VStack(spacing: 10) {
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

                if !(socialChatStore.scriptPermissionErrorMessage ?? "").isEmpty {
                    Button {
                        socialChatStore.dismissScriptPermissionLocally(prompt)
                        dismiss()
                    } label: {
                        Text(L10n.Common.dismiss.key)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("script_permission_dismiss_button")
                }
            }
        }
        .padding(16)
        .linkpointSheetChrome(
            verbatimTitle: "Script Permissions",
            dismissLabel: L10n.Common.dismiss,
            showsDismissButton: !(socialChatStore.scriptPermissionErrorMessage ?? "").isEmpty,
            onDismiss: !(socialChatStore.scriptPermissionErrorMessage ?? "").isEmpty
                ? {
                    socialChatStore.dismissScriptPermissionLocally(prompt)
                    dismiss()
                }
                : nil
        )
        .presentationDetents([.medium])
        .accessibilityIdentifier("script_permission_modal")
        .sheet(item: $inspectedExperience) { target in
            ExperienceProfileSheetView(experienceId: target.id)
        }
        .task(id: prompt.experienceId) {
            if let experienceId = prompt.experienceId {
                _ = await experienceStore.fetchProfile(id: experienceId)
            }
        }
    }
}

/// Inline Experience metadata card shown inside script permission prompts when
/// bit `0x2000` (`Experience`) or an explicit `experienceId` is present.
private struct ScriptPermissionExperienceCard: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(ExperienceCacheStore.self) private var experienceStore
    @Environment(SocialChatStore.self) private var socialChatStore

    let experienceId: UUID?
    let onInspect: (UUID) -> Void

    private var resolvedProfile: ExperienceProfile? {
        guard let experienceId else { return nil }
        return experienceStore.profile(for: experienceId)
    }

    private var ownerName: String? {
        guard let ownerId = resolvedProfile?.ownerId else { return nil }
        return ViewerUriRouter.cachedResidentName(
            for: ownerId,
            socialChatStore: socialChatStore
        ) ?? ownerId.uuidString
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(theme.scheme.primary.color)
                    .accessibilityHidden(true)
                Text(resolvedProfile?.displayName ?? experienceId?.uuidString ?? MoreScreen.experiences.localizedLabel(in: locale))
                    .linkpointFont(.subheadline, weight: .semibold)
            }
            if let ownerName {
                Text(L10n.Shell.Experiences.promptOwner.formatted(in: locale, values: ["name": ownerName]))
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            }
            if let summary = resolvedProfile?.description, !summary.isEmpty {
                Text(summary)
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .lineLimit(3)
            }
            if let experienceId {
                Button {
                    onInspect(experienceId)
                } label: {
                    Label(L10n.Shell.Experiences.inspectProfile.localized(in: locale), systemImage: "info.circle")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("script_permission_inspect_experience_button")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.scheme.surfaceContainer.color, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("script_permission_experience_card")
    }
}
