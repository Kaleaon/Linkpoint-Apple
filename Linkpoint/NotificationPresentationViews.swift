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
#if canImport(UIKit)
    import UIKit
#endif

// MARK: - Floating Alert Toast Host

/// Floating overlay host for live non-modal simulator alerts (`AlertMessage`,
/// `AgentAlertMessage` with `modal == false`, `MeanCollisionAlert`, and
/// `IM_FROM_TASK_AS_ALERT`).
///
/// Mounted via `.overlay(alignment: .top)` on the root session container so
/// cards float cleanly above the 3D viewport without shifting layout.
struct AlertToastHostView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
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
        let toasts = coordinator.activeAlertToasts
        VStack(spacing: 0) {
            if !toasts.isEmpty {
                VStack(spacing: 8) {
                    ForEach(toasts) { item in
                        AlertToastCardView(
                            item: item,
                            onDismiss: {
                                coordinator.dismissAlertToast(id: item.id)
                            }
                        )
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
        .onChange(of: toasts.map(\.id)) { oldIds, _ in
            let previous = Set(oldIds)
            for item in toasts where !previous.contains(item.id) {
                announceToastForVoiceOver(item)
            }
        }
    }

    private func announceToastForVoiceOver(_ item: NotificationRecord) {
        #if canImport(UIKit)
            var parts = [item.title]
            if !item.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                parts.append(item.subtitle)
            }
            if !item.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                parts.append(item.body)
            }
            UIAccessibility.post(notification: .announcement, argument: parts.joined(separator: ". "))
        #endif
    }
}

private struct AlertToastCardView: View {
    let item: NotificationRecord
    let onDismiss: () -> Void

    @Environment(\.linkpointTheme) private var theme

    private var minTouchTarget: CGFloat {
        CGFloat(NotificationCenterPolicy.minTouchTargetPt)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "bell.badge.fill")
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
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)

            Button(action: onDismiss) {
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
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .padding(.vertical, 10)
        .background(
            theme.scheme.surfaceContainer.color.opacity(0.96),
            in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium, style: .continuous)
                .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 4)
        .contentShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium, style: .continuous))
        .onTapGesture(perform: onDismiss)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("alert_toast_card_\(item.id)")
    }
}

// MARK: - Blocking Simulator Alert Modal

/// Blocking modal dialog for urgent simulator alerts (`AgentAlertMessage` with
/// `modal == true` and `IM_MESSAGE_BOX`). Requires explicit `OK` acknowledgment
/// so residents never miss region restart warnings or estate notices.
struct SimulatorAlertModalView: View {
    @Environment(\.locale) private var locale
    let item: NotificationRecord
    let onAcknowledge: (String) -> Void

    @Environment(\.linkpointTheme) private var theme

    private var minTouchTarget: CGFloat {
        CGFloat(NotificationCenterPolicy.minTouchTargetPt)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: theme.layout.cornerSmall, style: .continuous)
                        .fill(theme.scheme.primaryContainer.color.opacity(0.22))
                    RoundedRectangle(cornerRadius: theme.layout.cornerSmall, style: .continuous)
                        .stroke(theme.scheme.primaryContainer.color.opacity(0.4), lineWidth: 1)
                    Image(systemName: "bell.badge.fill")
                        .linkpointFont(18, weight: .semibold)
                        .foregroundStyle(theme.scheme.primary.color)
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

            if !item.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ScrollView {
                    Text(item.body)
                        .linkpointFont(.body)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 280)
                .accessibilityIdentifier("simulator_alert_modal_body")
            }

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
        #if canImport(UIKit)
            UIPasteboard.general.string = text
        #endif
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
                AlertToastHostView()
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
