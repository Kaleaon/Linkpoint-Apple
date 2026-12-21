// NotificationPresentationViews.swift — Native SwiftUI views for floating
// simulator alert toasts, blocking simulator alert modals, and LoadURL
// caution popups (parity with Kaleaon/Linkpoint-Android#305).
//
// iOS idioms honoured:
// - Floating `AlertToastHostView` mounts via `.overlay(alignment: .top)` on the
//   root session container so it never shifts or shrinks the 3D viewport.
// - Blocking `SimulatorAlertModalView` and `LoadUrlCautionModalView` mount as
//   non-sheet overlays coordinated with `NotificationPresentationCoordinator`
//   and yield to higher-priority payment or teleport modals so they never
//   conflict with UIKit's one-sheet-at-a-time presentation limit.
// - Full VoiceOver support (`.isModal`, headings, announcements, explicit
//   labels), Dynamic Type (`.linkpointFont(...)` + scrollable body containers),
//   Reduce Motion transitions, and >= 48pt touch targets.

import SwiftUI

// MARK: - Floating Alert Toast Host

/// Floating overlay host for live non-modal simulator alerts, direct IMs, and
/// non-snoozed group messages.
///
/// Mounted via `.overlay(alignment: .top)` on the root session container so
/// cards float cleanly above the 3D viewport without shifting layout.
struct AlertToastHostView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.linkpointReduceMotion) private var appReduceMotion

    private var coordinator: NotificationPresentationCoordinator {
        lifecycleStore.notificationPresentation
    }

    private var cardTransition: AnyTransition {
        AccessibilityMotion.toastTransition(
            inApp: appReduceMotion,
            system: systemReduceMotion
        )
    }

    var body: some View {
        let toasts = coordinator.activeToasts
        VStack(spacing: 0) {
            if !toasts.isEmpty {
                VStack(spacing: 8) {
                    ForEach(toasts) { item in
                        AlertToastCardView(
                            item: item,
                            onDismiss: {
                                coordinator.dismissToast(id: item.id)
                            },
                            onOpenConversation: openConversationAction(for: item),
                            onQuickReply: quickReplyAction(for: item),
                            onPauseAutoDismiss: { paused in
                                if paused {
                                    coordinator.pauseToastAutoDismiss(id: item.id)
                                } else {
                                    coordinator.resumeToastAutoDismiss(id: item.id)
                                }
                            },
                            onTextInputFocusChanged: { focused in
                                renderingSettingsStore.worldInputFocusController.textInputFocused = focused
                            }
                        )
                        .linkpointAlertToastLiveRegion(toastNotificationRecord(for: item))
                        .transition(cardTransition)
                    }
                }
                .frame(maxWidth: 460)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .top)
                .accessibilityIdentifier("alert_toast_host")
            }
        }
        .animation(
            AccessibilityMotion.overlayAnimation(
                inApp: appReduceMotion,
                system: systemReduceMotion,
                standard: .spring(response: 0.32, dampingFraction: 0.86)
            ),
            value: toasts.map(\.id)
        )
    }

    private func openConversationAction(for item: FloatingToastItem) -> (() -> Void)? {
        switch item.target {
        case .simulatorAlert:
            return nil
        case .directMessage(let partnerId, let partnerName):
            return {
                socialChatStore.openIm(partnerId: partnerId, partnerName: partnerName)
                coordinator.dismissToast(id: item.id)
            }
        case .groupMessage(let groupId, _, _):
            return {
                socialChatStore.openGroupChat(groupId: groupId)
                coordinator.dismissToast(id: item.id)
            }
        }
    }

    private func quickReplyAction(for item: FloatingToastItem) -> ((String) -> Bool)? {
        switch item.target {
        case .simulatorAlert:
            return nil
        case .directMessage(let partnerId, _):
            return { draft in
                socialChatStore.sendInstantMessage(partnerId: partnerId, text: draft)
            }
        case .groupMessage(let groupId, _, _):
            return { draft in
                socialChatStore.sendGroupChat(groupId: groupId, text: draft)
            }
        }
    }

    private func toastNotificationRecord(for item: FloatingToastItem) -> NotificationRecord {
        if case .simulatorAlert(let record) = item.target {
            return record
        }
        var bodyParts: [String] = []
        let trimmedSubtitle = item.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSubtitle.isEmpty {
            bodyParts.append(trimmedSubtitle)
        }
        let trimmedBody = item.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBody.isEmpty {
            bodyParts.append(trimmedBody)
        }
        if item.messageCount > 1 {
            bodyParts.append("\u{00D7}\u{2009}\(item.messageCount)")
        }
        return NotificationRecord(
            id: item.id,
            category: .alerts,
            kind: .offer,
            title: item.title,
            subtitle: item.subtitle,
            body: bodyParts.joined(separator: ". "),
            timestampMs: item.timestampMs,
            requiresCaution: false,
            modal: false
        )
    }
}

private struct AlertToastCardView: View {
    let item: FloatingToastItem
    let onDismiss: () -> Void
    let onOpenConversation: (() -> Void)?
    let onQuickReply: ((String) -> Bool)?
    let onPauseAutoDismiss: (Bool) -> Void
    let onTextInputFocusChanged: (Bool) -> Void

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(\.locale) private var locale
    @State private var isQuickReplyExpanded = false
    @State private var replyDraft = ""
    @State private var replyError: String?
    @FocusState private var isReplyFocused: Bool

    private var minTouchTarget: CGFloat {
        CGFloat(NotificationCenterPolicy.minTouchTargetPt)
    }

    private var iconName: String {
        switch item.target {
        case .simulatorAlert:
            return "bell.badge.fill"
        case .directMessage:
            return "message.fill"
        case .groupMessage:
            return "person.3.fill"
        }
    }

    private var canSendReply: Bool {
        !replyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: iconName)
                    .linkpointFont(18, weight: .semibold)
                    .foregroundStyle(theme.scheme.primary.color)
                    .padding(.top, 2)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .lineLimit(2)

                    if !item.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(item.subtitle)
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.scheme.primary.color)
                            .lineLimit(1)
                    }

                    if !item.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(item.body)
                            .linkpointFont(.footnote)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if item.messageCount > 1 {
                        Text("× \(item.messageCount)")
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.scheme.primary.color)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
                .onTapGesture {
                    if let onOpenConversation {
                        releaseReplyFocus()
                        onOpenConversation()
                    } else {
                        onDismiss()
                    }
                }

                if item.supportsQuickReply {
                    Button {
                        toggleQuickReply()
                    } label: {
                        Image(systemName: isQuickReplyExpanded ? "chevron.up" : "arrowshape.turn.up.left.fill")
                            .linkpointFont(14, weight: .semibold)
                            .foregroundStyle(theme.scheme.primary.color)
                            .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.Contacts.messageAction.key)
                    .accessibilityIdentifier("alert_toast_reply_\(item.id)")
                }

                Button {
                    releaseReplyFocus()
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .linkpointFont(14, weight: .semibold)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Shell.Ui.dismissAlert.key)
                .accessibilityIdentifier("alert_toast_dismiss_\(item.id)")
            }

            if item.supportsQuickReply, isQuickReplyExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .bottom, spacing: 8) {
                        AccessibleLabeledField(L10n.Chat.messagePlaceholder.key) {
                            TextField(L10n.Chat.messagePlaceholder.key, text: $replyDraft)
                                .textFieldStyle(.roundedBorder)
                                .focused($isReplyFocused)
                                .submitLabel(.send)
                                .frame(minHeight: minTouchTarget)
                                .onSubmit { submitQuickReply() }
                                .accessibilityIdentifier("alert_toast_reply_field_\(item.id)")
                        }

                        Button {
                            submitQuickReply()
                        } label: {
                            Text(L10n.Common.send.key)
                                .linkpointFont(.subheadline)
                                .fontWeight(.semibold)
                                .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!canSendReply)
                        .accessibilityIdentifier("alert_toast_reply_send_\(item.id)")
                    }

                    if let replyError {
                        Text(verbatim: replyError)
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.scheme.error.color)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("alert_toast_reply_error_\(item.id)")
                    }
                }
                .padding(.trailing, 10)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .padding(.vertical, 10)
        .background(
            theme.scrimSurfaceColor(
                theme.scheme.surfaceContainer,
                opacity: 0.96,
                reduceTransparency: reduceTransparency
            ),
            in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium, style: .continuous)
                .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 4)
        .onChange(of: isReplyFocused) { _, focused in
            onTextInputFocusChanged(focused)
            onPauseAutoDismiss(focused || isQuickReplyExpanded)
        }
        .onDisappear {
            releaseReplyFocus()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("alert_toast_card_\(item.id)")
    }

    private func toggleQuickReply() {
        isQuickReplyExpanded.toggle()
        replyError = nil
        if isQuickReplyExpanded {
            onPauseAutoDismiss(true)
            isReplyFocused = true
        } else {
            releaseReplyFocus()
        }
    }

    private func releaseReplyFocus() {
        if isReplyFocused {
            isReplyFocused = false
        }
        onTextInputFocusChanged(false)
        onPauseAutoDismiss(false)
    }

    private func submitQuickReply() {
        let trimmed = replyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let onQuickReply else { return }
        if onQuickReply(trimmed) {
            replyDraft = ""
            replyError = nil
            isQuickReplyExpanded = false
            releaseReplyFocus()
            onDismiss()
        } else {
            replyError = "Could not send message. Check your connection and try again."
        }
    }
}

// MARK: - Sticky Region Restart Countdown Banner

/// Persistent top-overlay countdown banner surfaced whenever a simulator alert
/// matches `RegionRestartAlertDetector` or `RegionRestartCountdownPolicy`.
/// Bypasses Do Not Disturb and offers Teleport Home, Stay, and Dismiss actions.
private struct RegionRestartCountdownBannerView: View {
    let state: RegionRestartState
    let onTeleportHome: () -> Void
    let onStay: () -> Void
    let onDismiss: () -> Void

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(\.locale) private var locale

    private var minTouchTarget: CGFloat {
        CGFloat(RegionRestartCountdownPolicy.minTouchTargetPt)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: RegionRestartCountdownPolicy.tickIntervalSeconds)) { context in
            let nowMs = Int64(context.date.timeIntervalSince1970 * 1_000)
            let remaining = RegionRestartCountdownPolicy.remainingSeconds(
                restartAtMs: state.restartAtMs,
                nowMs: nowMs
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .linkpointFont(18, weight: .semibold)
                        .foregroundStyle(theme.scheme.error.color)
                        .padding(.top, 2)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(verbatim: state.regionName ?? "Region Restart")
                                .linkpointFont(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(theme.scheme.onSurface.color)
                                .lineLimit(1)

                            if let remaining {
                                Text(verbatim: RegionRestartCountdownPolicy.countdownText(remainingSeconds: remaining))
                                    .linkpointFont(.subheadline)
                                    .fontWeight(.bold)
                                    .monospacedDigit()
                                    .foregroundStyle(theme.scheme.onErrorContainer.color)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(
                                        theme.scheme.errorContainer.color,
                                        in: Capsule()
                                    )
                                    .accessibilityIdentifier("region_restart_countdown_badge")
                            }
                        }

                        if !state.rawMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(verbatim: state.rawMessage)
                                .linkpointFont(.footnote)
                                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .linkpointFont(14, weight: .semibold)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                            .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Common.dismiss.key)
                    .accessibilityIdentifier(SystemDialogSheetPolicy.regionRestartDismissId)
                }

                HStack(spacing: 8) {
                    Button(action: onTeleportHome) {
                        Label {
                            Text(L10n.Shell.Docked.teleportHomeA11y.key)
                        } icon: {
                            Image(systemName: "house.fill")
                        }
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier(SystemDialogSheetPolicy.regionRestartTeleportHomeId)

                    Button(action: onStay) {
                        Text(L10n.Shell.Common.notNow.key)
                            .linkpointFont(.subheadline)
                            .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                            .padding(.horizontal, 8)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(SystemDialogSheetPolicy.regionRestartStayId)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .padding(.vertical, 10)
            .background(
                theme.scrimSurfaceColor(
                    theme.scheme.surfaceContainerHigh,
                    opacity: 0.98,
                    reduceTransparency: reduceTransparency
                ),
                in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: theme.layout.cornerMedium, style: .continuous)
                    .stroke(theme.scheme.error.color.opacity(0.65), lineWidth: 1.5)
            }
            .shadow(color: .black.opacity(0.26), radius: 12, x: 0, y: 4)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("region_restart_countdown_banner")
        }
    }
}

// MARK: - Region-Restart Live Countdown & Evacuation Controls

/// Live 1-second tabular-numeral countdown badge shared by `SimulatorAlertModalView`
/// and `NotificationCenterViews`. Never invents a countdown when `restartAtMs` is `nil`
/// and never posts per-tick assertive VoiceOver announcements.
struct RegionRestartCountdownBadgeView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    let restartAtMs: Int64?

    var body: some View {
        if let restartAtMs {
            TimelineView(.periodic(from: .now, by: RegionRestartCountdownPolicy.tickIntervalSeconds)) { context in
                let nowMs = Int64(context.date.timeIntervalSince1970 * 1_000)
                let remaining = RegionRestartCountdownPolicy.remainingSeconds(
                    restartAtMs: restartAtMs,
                    nowMs: nowMs
                )
                badgeContent(remainingSeconds: remaining)
            }
        } else {
            badgeContent(remainingSeconds: nil)
        }
    }

    private func badgeContent(remainingSeconds: Int?) -> some View {
        let fg = theme.tintedCapsuleForeground(for: theme.scheme.error, alpha: 0.14).color
        let labelText: String
        if let remainingSeconds {
            let formatted = RegionRestartCountdownPolicy.countdownText(remainingSeconds: remainingSeconds)
            labelText = L10n.Shell.RegionRestart.countdown.formatted(in: locale, ["time": formatted])
        } else {
            labelText = L10n.Shell.RegionRestart.countdownUnknown.localized(in: locale)
        }

        return HStack(spacing: 6) {
            Image(systemName: "timer")
                .linkpointFont(.subheadline)
                .fontWeight(.semibold)
                .accessibilityHidden(true)

            Text(labelText)
                .linkpointFont(.subheadline)
                .fontWeight(.semibold)
                .monospacedDigit()
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(theme.scheme.error.color.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(labelText)
        .accessibilityIdentifier("region_restart_countdown_badge")
    }
}

/// Favorites-first landmark picker and evacuation actions shared by the alert
/// modal sheet and Notification Center card, gated strictly through
/// `RegionRestartEvacuationPolicy.actionPlan`.
struct RegionRestartEvacuationControlsView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    let notificationId: String
    let surface: RegionRestartEvacuationPolicy.Surface
    let onDismissCard: (String) -> Void

    @State private var selectedLandmarkId: String = ""

    private var minTouchTarget: CGFloat {
        CGFloat(RegionRestartCountdownPolicy.minTouchTargetPt)
    }

    private var landmarks: [RegionRestartLandmark] {
        commerceInventoryStore.regionRestartEvacuationLandmarks()
    }

    private func landmarkDisplayLabel(
        _ landmark: RegionRestartLandmark
    ) -> String {
        RegionRestartEvacuationPolicy.displayLabel(
            name: landmark.label,
            fallbackName: L10n.Shell.RegionRestart
                .landmarkFallbackName.localized(in: locale)
        )
    }

    private var effectiveSelectedLandmarkId: String {
        if landmarks.contains(where: { $0.itemId == selectedLandmarkId }) {
            return selectedLandmarkId
        }
        return landmarks.first?.itemId ?? ""
    }

    private var isConnected: Bool {
        lifecycleStore.hasLiveSession
    }

    private func plan(for action: RegionRestartEvacuationPolicy.Action) -> RegionRestartEvacuationPolicy.ActionPlan {
        RegionRestartEvacuationPolicy.actionPlan(
            action: action,
            state: lifecycleStore.regionRestartState,
            notificationId: notificationId,
            connected: isConnected,
            surface: surface
        )
    }

    private func execute(_ action: RegionRestartEvacuationPolicy.Action) {
        _ = lifecycleStore.executeRegionRestartAction(
            action,
            notificationId: notificationId,
            surface: surface,
            connected: isConnected,
            onTeleportLandmark: { itemId in
                commerceInventoryStore.teleportToLandmark(id: itemId)
            },
            onTeleportHome: {
                commerceInventoryStore.teleportHome()
            },
            onDismissCard: onDismissCard
        )
    }

    private func syncSelectedLandmark() {
        let validIds = landmarks.map(\.itemId)
        if validIds.isEmpty {
            selectedLandmarkId = ""
        } else if !validIds.contains(selectedLandmarkId) {
            selectedLandmarkId = validIds[0]
        }
    }

    var body: some View {
        let teleportLandmarkPlan = plan(for: .teleportLandmark(itemId: effectiveSelectedLandmarkId))
        let teleportHomePlan = plan(for: .teleportHome)
        let stayPlan = plan(for: .stay)
        let dismissPlan = plan(for: .dismiss)

        VStack(alignment: .leading, spacing: 10) {
            if !landmarks.isEmpty {
                Picker(L10n.Shell.RegionRestart.teleportLandmark.key, selection: $selectedLandmarkId) {
                    ForEach(landmarks) { landmark in
                        Text(landmark.isFavourite ? "★ \(landmarkDisplayLabel(landmark))" : landmarkDisplayLabel(landmark))
                            .tag(landmark.itemId)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, minHeight: minTouchTarget, alignment: .leading)
                .padding(.horizontal, 10)
                .background(
                    theme.scheme.surfaceContainer.color,
                    in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall, style: .continuous)
                )
                .accessibilityIdentifier("region_restart_landmark_picker")

                Button {
                    execute(.teleportLandmark(itemId: effectiveSelectedLandmarkId))
                } label: {
                    Text(L10n.Shell.RegionRestart.teleportLandmark.key)
                        .linkpointFont(.headline)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!teleportLandmarkPlan.enabled || effectiveSelectedLandmarkId.isEmpty)
                .accessibilityIdentifier("region_restart_teleport_landmark")
            } else if commerceInventoryStore.isLoadingRegionRestartLandmarks {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityHidden(true)
                    Text(L10n.Shell.RegionRestart.teleportLandmark.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                }
                .frame(minHeight: minTouchTarget)
                .linkpointLoadingStatus(
                    L10n.Shell.RegionRestart.teleportLandmark.localized(in: locale)
                )
                .accessibilityIdentifier("region_restart_landmarks_loading")
            }

            if landmarks.isEmpty {
                Button {
                    execute(.teleportHome)
                } label: {
                    Text(L10n.Shell.RegionRestart.teleportHome.key)
                        .linkpointFont(.headline)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!teleportHomePlan.enabled)
                .accessibilityIdentifier("region_restart_teleport_home")
            } else {
                Button {
                    execute(.teleportHome)
                } label: {
                    Text(L10n.Shell.RegionRestart.teleportHome.key)
                        .linkpointFont(.headline)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.bordered)
                .disabled(!teleportHomePlan.enabled)
                .accessibilityIdentifier("region_restart_teleport_home")
            }

            HStack(spacing: 8) {
                Button {
                    execute(.stay)
                } label: {
                    Text(L10n.Shell.RegionRestart.stay.key)
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.bordered)
                .disabled(!stayPlan.enabled)
                .accessibilityIdentifier("region_restart_stay")

                Button {
                    execute(.dismiss)
                } label: {
                    Text(L10n.Shell.RegionRestart.dismiss.key)
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.bordered)
                .disabled(!dismissPlan.enabled)
                .accessibilityIdentifier("region_restart_dismiss")
            }
        }
        .onAppear(perform: syncSelectedLandmark)
        .onChange(of: landmarks.map(\.itemId)) { _, _ in
            syncSelectedLandmark()
        }
    }
}

// MARK: - Blocking Simulator Alert Modal

/// Blocking modal dialog for urgent simulator alerts (`AgentAlertMessage` with
/// `modal == true` and `IM_MESSAGE_BOX`). Renders live region-restart countdown
/// and evacuation controls when `item.id` matches `RegionRestartState.notificationId`,
/// or a standard `OK` acknowledgment otherwise.
struct SimulatorAlertModalView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.locale) private var locale
    let item: NotificationRecord
    let onAcknowledge: (String) -> Void

    @Environment(\.linkpointTheme) private var theme

    private var minTouchTarget: CGFloat {
        CGFloat(RegionRestartCountdownPolicy.minTouchTargetPt)
    }

    private var activeRegionRestart: RegionRestartState? {
        guard let state = lifecycleStore.regionRestartState,
              state.notificationId == item.id else { return nil }
        return state
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: theme.layout.cornerSmall, style: .continuous)
                            .fill(theme.scheme.primaryContainer.color.opacity(0.22))
                        RoundedRectangle(cornerRadius: theme.layout.cornerSmall, style: .continuous)
                            .stroke(theme.scheme.primaryContainer.color.opacity(0.4), lineWidth: 1)
                        Image(systemName: activeRegionRestart != nil ? "exclamationmark.triangle.fill" : "bell.badge.fill")
                            .linkpointFont(18, weight: .semibold)
                            .foregroundStyle(
                                activeRegionRestart != nil
                                    ? theme.scheme.error.color
                                    : theme.scheme.primary.color
                            )
                    }
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title)
                            .linkpointFont(.headline)
                            .fontWeight(.semibold)
                            .foregroundStyle(theme.scheme.onSurface.color)
                            .accessibilityAddTraits(.isHeader)

                        if !item.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(AppLocalization.string("notification.from_sender", locale: locale, placeholders: ["name": item.subtitle]))
                                .linkpointFont(.footnote)
                                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let restartState = activeRegionRestart {
                    RegionRestartCountdownBadgeView(restartAtMs: restartState.restartAtMs)
                }

                if !item.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(item.body)
                        .linkpointFont(.body)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("simulator_alert_modal_body")
                }

                if activeRegionRestart != nil {
                    RegionRestartEvacuationControlsView(
                        notificationId: item.id,
                        surface: .sheet,
                        onDismissCard: { id in
                            socialChatStore.dismissNotification(id: id)
                        }
                    )
                } else {
                    Button {
                        onAcknowledge(item.id)
                    } label: {
                        Text(LocalizedStringKey("common.ok"))
                            .linkpointFont(.headline)
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("simulator_alert_modal_ok")
                }
            }
            .padding(20)
        }
        .frame(maxWidth: 440, maxHeight: 560)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            theme.scheme.surfaceContainerHigh.color,
            in: RoundedRectangle(cornerRadius: theme.layout.cornerLarge, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerLarge, style: .continuous)
                .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.32), radius: 18, x: 0, y: 8)
        .padding(.horizontal, 20)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("simulator_alert_modal_dialog")
    }
}

// MARK: - LoadURL Caution Modal

/// Caution confirmation modal for `LoadURL` (`Low 194`) and `IM_GOTO_URL` (`28`)
/// links. Enforces `NotificationCenterPolicy.validateLoadURL` host validation,
/// surfaces destination host + full URL, supports copying the URL, and opens
/// validated `http`/`https` links in the system browser via `@Environment(\.openURL)`.
struct LoadUrlCautionModalView: View {
    @Environment(\.locale) private var locale
    let item: NotificationRecord
    let onDismiss: (_ markRead: Bool) -> Void
    let onOpenSuccess: () -> Void

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.openURL) private var openURL

    @State private var linkCopied = false
    @State private var launchError: String?

    private var minTouchTarget: CGFloat {
        CGFloat(NotificationCenterPolicy.minTouchTargetPt)
    }

    private var validation: NotificationCenterPolicy.LoadURLValidation {
        NotificationCenterPolicy.validateLoadURL(item.url)
    }

    private var validatedDestination: (url: URL, displayURL: String, host: String)? {
        guard case .valid(let normalized, _, let host) = validation,
              let parsed = URL(string: normalized) else {
            return nil
        }
        return (parsed, normalized, host)
    }

    private var rejectedReason: String? {
        if case .rejected(let reason) = validation {
            return reason
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: theme.layout.cornerSmall, style: .continuous)
                        .fill(theme.scheme.primaryContainer.color.opacity(0.22))
                    RoundedRectangle(cornerRadius: theme.layout.cornerSmall, style: .continuous)
                        .stroke(theme.scheme.primaryContainer.color.opacity(0.4), lineWidth: 1)
                    Image(systemName: "link")
                        .linkpointFont(18, weight: .semibold)
                        .foregroundStyle(theme.scheme.primary.color)
                }
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(LocalizedStringKey("notif.open_external_web_link"))
                        .linkpointFont(.headline)
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .accessibilityAddTraits(.isHeader)

                    if !item.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(AppLocalization.string("notification.sent_by", locale: locale, placeholders: ["name": item.subtitle]))
                            .linkpointFont(.footnote)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !item.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(item.body)
                            .linkpointFont(.body)
                            .foregroundStyle(theme.scheme.onSurface.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text(LocalizedStringKey("shell_notification_center_this_link_will_open_in"))
                        .linkpointFont(.footnote)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .fixedSize(horizontal: false, vertical: true)

                    if let destination = validatedDestination {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(LocalizedStringKey("notif.destination_host_upper"))
                                .linkpointFont(.caption2)
                                .fontWeight(.semibold)
                                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                            Text(destination.host)
                                .linkpointFont(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(theme.scheme.primary.color)
                                .accessibilityIdentifier("load_url_caution_host")

                            Text(destination.displayURL)
                                .linkpointFont(.caption)
                                .fontDesign(.monospaced)
                                .foregroundStyle(theme.scheme.onSurface.color)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("load_url_caution_url")
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            theme.scheme.surfaceContainer.color,
                            in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: theme.layout.cornerSmall, style: .continuous)
                                .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
                        }

                        Button {
                            copyToClipboard(destination.displayURL)
                            linkCopied = true
                        } label: {
                            Label(linkCopied ? "Link Copied" : "Copy Link", systemImage: linkCopied ? "checkmark" : "doc.on.doc")
                                .linkpointFont(.subheadline)
                                .frame(minHeight: minTouchTarget)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("load_url_caution_copy")
                    } else {
                        let reason = rejectedReason ?? "Malformed URL"
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.shield.fill")
                                .foregroundStyle(theme.scheme.error.color)
                                .accessibilityHidden(true)
                            Text(AppLocalization.string("notification.blocked_unsafe_link", locale: locale, placeholders: ["reason": reason]))
                                .linkpointFont(.footnote)
                                .foregroundStyle(theme.scheme.onErrorContainer.color)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            theme.scheme.errorContainer.color,
                            in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall, style: .continuous)
                        )
                        .accessibilityIdentifier("load_url_caution_blocked")
                    }

                    if let launchError {
                        Text(launchError)
                            .linkpointFont(.footnote)
                            .foregroundStyle(theme.scheme.error.color)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("load_url_caution_error")
                    }
                }
            }
            .frame(maxHeight: 300)

            HStack(spacing: 10) {
                Button {
                    onDismiss(true)
                } label: {
                    Text(LocalizedStringKey("chrome.cancel_radial"))
                        .linkpointFont(.subheadline)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("load_url_caution_cancel")

                Button {
                    guard let destination = validatedDestination else { return }
                    launchError = nil
                    openURL(destination.url) { accepted in
                        if accepted {
                            onOpenSuccess()
                        } else {
                            launchError = "No browser app is available to open this link."
                        }
                    }
                } label: {
                    Text(LocalizedStringKey("shell_notification_center_open_link"))
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.borderedProminent)
                .disabled(validatedDestination == nil)
                .accessibilityIdentifier("load_url_caution_open")
            }
        }
        .padding(20)
        .frame(maxWidth: 440)
        .background(
            theme.scheme.surfaceContainerHigh.color,
            in: RoundedRectangle(cornerRadius: theme.layout.cornerLarge, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerLarge, style: .continuous)
                .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.32), radius: 18, x: 0, y: 8)
        .padding(.horizontal, 20)
        .onChange(of: item.id) { _, _ in
            linkCopied = false
            launchError = nil
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("load_url_caution_modal")
    }

    private func copyToClipboard(_ text: String) {
        PlatformBridge.copyToClipboard(text)
    }
}

// MARK: - Root Non-Layout-Shifting Overlay Modifier

/// Mounts `AlertToastHostView` as a non-layout-shifting top overlay and
/// surfaces `SimulatorAlertModalView` / `LoadUrlCautionModalView` sequentially
/// without blocking payment or teleport modals.
struct NotificationPresentationOverlayModifier: ViewModifier {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(NavigationCoordinator.self) private var navigationCoordinator
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.linkpointReduceMotion) private var appReduceMotion
    @Environment(\.linkpointTheme) private var theme

    private var coordinator: NotificationPresentationCoordinator {
        lifecycleStore.notificationPresentation
    }

    /// Higher-priority payment and teleport modals are never blocked by
    /// simulator alert or LoadURL overlays.
    private var isYieldingToHigherPriorityModal: Bool {
        commerceInventoryStore.paymentTarget != nil
            || navigationCoordinator.teleportSession != nil
            || teleportStore.teleportSession != nil
            || teleportStore.pendingTeleportPrompt != nil
    }

    private var modalTransition: AnyTransition {
        AccessibilityMotion.overlayTransition(
            inApp: appReduceMotion,
            system: systemReduceMotion
        )
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                VStack(spacing: 6) {
                    if let activeRestart = coordinator.activeRegionRestart {
                        RegionRestartCountdownBannerView(
                            state: activeRestart,
                            onTeleportHome: {
                                _ = coordinator.teleportHomeForRegionRestart {
                                    teleportStore.teleportHome()
                                }
                            },
                            onStay: {
                                coordinator.stayForRegionRestart()
                            },
                            onDismiss: {
                                coordinator.dismissRegionRestart()
                            }
                        )
                        .frame(maxWidth: 460)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .frame(maxWidth: .infinity, alignment: .top)
                        .transition(
                            AccessibilityMotion.toastTransition(
                                inApp: appReduceMotion,
                                system: systemReduceMotion
                            )
                        )
                    }
                    AlertToastHostView()
                }
                .animation(
                    AccessibilityMotion.overlayAnimation(
                        inApp: appReduceMotion,
                        system: systemReduceMotion,
                        standard: .spring(response: 0.32, dampingFraction: 0.86)
                    ),
                    value: coordinator.activeRegionRestart?.notificationId
                )
            }
            .overlay {
                if !isYieldingToHigherPriorityModal {
                    if let activeAlert = coordinator.activeModalAlert {
                        ZStack {
                            theme.scheme.scrim.color.opacity(0.45)
                                .ignoresSafeArea()
                                .accessibilityHidden(true)
                            SimulatorAlertModalView(
                                item: activeAlert,
                                onAcknowledge: { id in
                                    coordinator.acknowledgeModalAlert(id: id)
                                }
                            )
                            .transition(modalTransition)
                        }
                        .zIndex(80)
                    } else if let webLink = coordinator.pendingWebLinkModal {
                        ZStack {
                            theme.scheme.scrim.color.opacity(0.45)
                                .ignoresSafeArea()
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    coordinator.dismissWebLinkCaution(markRead: true)
                                }
                                .accessibilityHidden(true)
                            LoadUrlCautionModalView(
                                item: webLink,
                                onDismiss: { markRead in
                                    coordinator.dismissWebLinkCaution(markRead: markRead)
                                },
                                onOpenSuccess: {
                                    coordinator.markWebLinkOpenedAndDismiss()
                                }
                            )
                            .transition(modalTransition)
                        }
                        .zIndex(80)
                    }
                }
            }
            .animation(
                AccessibilityMotion.overlayAnimation(
                    inApp: appReduceMotion,
                    system: systemReduceMotion
                ),
                value: coordinator.activeModalAlert?.id ?? coordinator.pendingWebLinkModal?.id
            )
    }
}

extension View {
    /// Mounts the floating alert toast host and sequential simulator alert /
    /// LoadURL modal overlays without shifting layout or blocking payment /
    /// teleport modals.
    func notificationPresentationOverlay() -> some View {
        modifier(NotificationPresentationOverlayModifier())
    }
}
