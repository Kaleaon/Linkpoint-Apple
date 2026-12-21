// Linkpoint for iOS — dismissible ViewerNotice banner (U-63 O-U63-5).
//
// Mounted in both `ConnectedView` and `DockedSessionHost` so all core
// `ViewerNotice` events (session disconnect, circuit/caps errors, chat
// session/invite errors, group invite errors, camera preset errors,
// gesture playback errors, and landmark errors) reach a visible,
// localized, dismissible iOS surface. Mirror cycle 688 (G-687-1):
// the stack routes through LocalizedMessagePresentation — a
// session-ended blocking alert preempts banners and takes
// VoiceOver alert focus; other notices announce in place.
// Mirror cycle 689 (G-688-1): banner controls follow
// LocalizedMessageBannerControls — retry renders only with a
// host handler and keeps the notice until reconnect, and a
// session-ended alert's single explicit acknowledgement fires
// the host's return-to-login hook before dismissal.

import SwiftUI

struct ViewerNoticeBannerView: View {
    /// Host retry hook for recoverable session notices; the
    /// retry control renders only when a host supplies it.
    var onRetry: ((ViewerNoticeItem) -> Void)?
    /// Host hook fired when a session-ended alert is explicitly
    /// acknowledged, before the notice is dismissed, so the
    /// host can route back to login.
    var onAcknowledgeToLogin: ((ViewerNoticeItem) -> Void)?
    /// Host hook for the inventory-offer view action; the view
    /// control renders only when a host supplies an inventory
    /// route, and tapping it dismisses the banner while the
    /// offer stays actionable in inventory (G-689-1).
    var onViewInventory: ((ViewerNoticeItem) -> Void)?
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private func announcementText(for notice: ViewerNoticeItem) -> String {
        let title = AppLocalization.string(
            notice.isDisconnect
                ? "shell.notice.disconnected_title"
                : "shell.notice.banner_title",
            locale: locale
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        let body = notice.message.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { return body }
        if body.isEmpty || body == title { return title }
        return "\(title). \(body)"
    }

    private func noticeRow(_ notice: ViewerNoticeItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: notice.isDisconnect
                ? "wifi.slash"
                : "exclamationmark.triangle.fill")
                .foregroundStyle(
                    theme.statusChromeColor(
                        notice.isDisconnect ? .error : .warning,
                        colourblindPreset: colourblindPreset,
                        highContrast: highContrast
                    )
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(LocalizedStringKey(
                    notice.isDisconnect
                        ? "shell.notice.disconnected_title"
                        : "shell.notice.banner_title"
                ))
                .linkpointFont(13)
                .fontWeight(.semibold)
                Text(notice.message)
                    .linkpointFont(14)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 8) {
                if let primaryLabelKey = notice.bannerControls.primaryLabelKey, notice.bannerControls.primaryAction == .retry, let onRetry {
                    Button(LocalizedStringKey(primaryLabelKey)) { onRetry(notice) }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("viewer_notice_retry_\(notice.id.uuidString)")
                }
                if let primaryLabelKey = notice.bannerControls.primaryLabelKey, notice.bannerControls.primaryAction == .view, let onViewInventory {
                    Button(LocalizedStringKey(primaryLabelKey)) {
                        onViewInventory(notice)
                        lifecycleStore.dismissViewerNotice(id: notice.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("viewer_notice_view_\(notice.id.uuidString)")
                }
                if notice.bannerControls.primaryAction == .acknowledgeToLogin {
                    Button(LocalizedStringKey(notice.bannerControls.primaryLabelKey ?? "common.dismiss")) {
                        onAcknowledgeToLogin?(notice)
                        lifecycleStore.dismissViewerNotice(id: notice.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                    .accessibilityLabel(Text(LocalizedStringKey("notices.dismiss")))
                    .accessibilityIdentifier("viewer_notice_acknowledge_\(notice.id.uuidString)")
                } else if notice.bannerControls.showsDismiss {
                    Button(LocalizedStringKey("common.dismiss")) {
                        lifecycleStore.dismissViewerNotice(id: notice.id)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityLabel(Text(LocalizedStringKey("notices.dismiss")))
                    .accessibilityIdentifier("viewer_notice_dismiss_\(notice.id.uuidString)")
                }
            }
        }
        .padding(12)
        .background(
            theme.translucentSurfaceStyle(.regularMaterial, reduceTransparency: reduceTransparency),
            in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
        )
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(notice.localizedPresentation?.voiceOver == .alertFocus ? .isModal : [])
        .accessibilityIdentifier("viewer_notice_banner_item")
    }

    var body: some View {
        if !lifecycleStore.viewerNotices.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(LocalizedMessageBannerRouting.visibleBannerItems(lifecycleStore.viewerNotices)) { notice in
                    let announcement = announcementText(for: notice)
                    if notice.isDisconnect {
                        noticeRow(notice)
                            .linkpointAssertiveAlert(announcement)
                    } else {
                        noticeRow(notice)
                            .linkpointPoliteStatus(announcement)
                    }
                }
            }
            .accessibilityIdentifier("viewer_notice_banner")
        }
    }
}
