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

import SwiftUI

struct ViewerNoticeBannerView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if !lifecycleStore.viewerNotices.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(LocalizedMessageBannerRouting.visibleBannerItems(lifecycleStore.viewerNotices)) { notice in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: notice.isDisconnect
                            ? "wifi.slash"
                            : "exclamationmark.triangle.fill")
                            .foregroundStyle(notice.isDisconnect ? .red : .orange)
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
                        Button(LocalizedStringKey("common.dismiss")) {
                            lifecycleStore.dismissViewerNotice(id: notice.id)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .accessibilityLabel(Text(LocalizedStringKey("notices.dismiss")))
                        .accessibilityIdentifier("viewer_notice_dismiss_\(notice.id.uuidString)")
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
            }
            .accessibilityIdentifier("viewer_notice_banner")
        }
    }
}
