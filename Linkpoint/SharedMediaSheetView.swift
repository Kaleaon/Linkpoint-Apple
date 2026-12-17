// Linkpoint for iOS — In-app Shared Media ephemeral `WKWebView` sheet,
// native `AVPlayerViewController` parcel video player sheet, and
// untrusted-host approval prompt.
//
// Deliberately separate from `JoinWebView` in `AccountCreationView.swift`,
// which is pinned strictly to account creation. Uses
// `WKWebsiteDataStore.nonPersistent()` so web cookies and storage never
// leak across sessions or avatars.
//
// Excluded from `LinkpointCore` in `Package.swift` because it imports
// `AVKit`, `WebKit`, and UIKit/AppKit view representables.

#if canImport(AVFoundation)
    import AVFoundation
#endif
#if canImport(AVKit)
    import AVKit
#endif
import SwiftUI
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif
#if canImport(WebKit)
    import WebKit
#endif

// MARK: - Shared Media WKWebView Sheet

struct SharedMediaSheetView: View {
    let target: SharedMediaTarget
    let endpointPolicy: EndpointSecurityPolicy
    let hostFilter: ParcelMediaHostFilter
    let autoplayMedia: Bool
    let isMuted: Bool
    let isMainMuted: Bool
    let onToggleMute: () -> Void
    let onClose: () -> Void

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var bridge = SharedMediaWebViewBridge()
    @State private var currentHost: String = ""
    @State private var canGoBack = false
    @State private var canGoForward = false
    @State private var isLoading = false
    @State private var navigationError: String?

    private var displayedHost: String {
        currentHost.isEmpty ? target.verifiedHost : currentHost
    }

    var body: some View {
        let insetSurface = SharedMediaOverlayCoordinator.insetSurface
        VStack(spacing: 0) {
            headerBar
            Divider()
            if let navigationError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(navigationError)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                    Spacer(minLength: 0)
                    Button("Dismiss") {
                        self.navigationError = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.orange.opacity(0.14))
                .accessibilityIdentifier("shared_media_error_banner")
            }

            #if canImport(WebKit) && (canImport(UIKit) || canImport(AppKit))
                SharedMediaWebView(
                    initialUrl: target.currentUrl,
                    homeUrl: target.homeUrl,
                    endpointPolicy: endpointPolicy,
                    hostFilter: hostFilter,
                    source: target.source,
                    autoplayMedia: autoplayMedia,
                    isMuted: isMuted,
                    bridge: bridge,
                    onStateChanged: { state in
                        currentHost = state.host
                        canGoBack = state.canGoBack
                        canGoForward = state.canGoForward
                        isLoading = state.isLoading
                    },
                    onNavigationBlocked: { reason in
                        navigationError = reason
                    },
                    onLoadFailed: { message in
                        navigationError = message
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("shared_media_webview")
            #else
                VStack(spacing: 12) {
                    Image(systemName: "globe")
                        .linkpointFont(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(displayedHost)
                        .linkpointFont(.headline)
                    Text("WebKit Shared Media is unavailable on this platform.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            #endif
        }
        .background(
            theme.translucentSurfaceStyle(.regularMaterial, reduceTransparency: reduceTransparency)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(radius: 10)
        // Respect `WorldToolInsetSurface.sharedMediaSheet` keyboard avoidance and bottom safe area.
        .safeAreaPadding(.bottom, insetSurface.requiresBottomSafeArea ? 8 : 0)
        .onAppear {
            currentHost = target.verifiedHost
        }
        .accessibilityIdentifier("shared_media_sheet")
    }

    private var headerBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                        .linkpointFont(.caption, weight: .semibold)
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                    Text(displayedHost)
                        .linkpointFont(.caption, weight: .semibold)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.secondary.opacity(0.15), in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityLabel("HTTPS host \(displayedHost)")
                .accessibilityIdentifier("shared_media_host_badge")

                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer(minLength: 0)

                Button {
                    onToggleMute()
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(isMainMuted)
                .accessibilityLabel(isMuted ? "Unmute Shared Media" : "Mute Shared Media")
                .accessibilityIdentifier("shared_media_mute_button")

                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(
                    WorldToolHostPolicy.closeLabel(title: target.title, override: nil)
                )
                .accessibilityIdentifier("shared_media_close_button")
            }

            if target.navBarStyle != .none {
                HStack(spacing: 8) {
                    Button {
                        bridge.goBack()
                    } label: {
                        Image(systemName: "chevron.backward")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canGoBack)
                    .accessibilityLabel("Back")
                    .accessibilityIdentifier("shared_media_back_button")

                    if target.navBarStyle.showsFullNavigation {
                        Button {
                            bridge.goForward()
                        } label: {
                            Image(systemName: "chevron.forward")
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!canGoForward)
                        .accessibilityLabel("Forward")
                        .accessibilityIdentifier("shared_media_forward_button")
                    }

                    Button {
                        navigationError = nil
                        bridge.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Reload")
                    .accessibilityIdentifier("shared_media_reload_button")

                    if target.navBarStyle.showsFullNavigation {
                        Button {
                            navigationError = nil
                            bridge.loadHome()
                        } label: {
                            Image(systemName: "house")
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Home")
                        .accessibilityIdentifier("shared_media_home_button")
                    }

                    Spacer(minLength: 0)

                    Text(target.title)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

// MARK: - Ephemeral WKWebView Bridge & Representable

private struct SharedMediaWebViewState: Equatable {
    var host: String
    var canGoBack: Bool
    var canGoForward: Bool
    var isLoading: Bool
}

@MainActor
private final class SharedMediaWebViewBridge {
    #if canImport(WebKit)
        weak var webView: WKWebView?
        var homeUrl: URL?

        func goBack() {
            webView?.goBack()
        }

        func goForward() {
            webView?.goForward()
        }

        func reload() {
            webView?.reload()
        }

        func loadHome() {
            guard let homeUrl else { return }
            webView?.load(URLRequest(url: homeUrl))
        }

        func applyMuted(_ muted: Bool) {
            guard let webView else { return }
            let flag = muted ? "true" : "false"
            let script = """
            (function() {
                document.querySelectorAll('video, audio').forEach(function(el) {
                    el.muted = \(flag);
                });
            })();
            """
            webView.evaluateJavaScript(script, completionHandler: nil)
        }
    #else
        func goBack() {}
        func goForward() {}
        func reload() {}
        func loadHome() {}
        func applyMuted(_ muted: Bool) {}
    #endif
}

#if canImport(WebKit) && (canImport(UIKit) || canImport(AppKit))
    private final class SharedMediaWebViewCoordinator: NSObject, WKNavigationDelegate {
        var endpointPolicy: EndpointSecurityPolicy
        var hostFilter: ParcelMediaHostFilter
        var source: ParcelMediaUrlSource
        var isMuted: Bool
        var lastLoadedInitialUrl: URL?
        let onStateChanged: (SharedMediaWebViewState) -> Void
        let onNavigationBlocked: (String) -> Void
        let onLoadFailed: (String) -> Void

        init(
            endpointPolicy: EndpointSecurityPolicy,
            hostFilter: ParcelMediaHostFilter,
            source: ParcelMediaUrlSource,
            isMuted: Bool,
            onStateChanged: @escaping (SharedMediaWebViewState) -> Void,
            onNavigationBlocked: @escaping (String) -> Void,
            onLoadFailed: @escaping (String) -> Void
        ) {
            self.endpointPolicy = endpointPolicy
            self.hostFilter = hostFilter
            self.source = source
            self.isMuted = isMuted
            self.onStateChanged = onStateChanged
            self.onNavigationBlocked = onNavigationBlocked
            self.onLoadFailed = onLoadFailed
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let candidateUrl = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if candidateUrl.absoluteString == "about:blank" {
                decisionHandler(.allow)
                return
            }
            let validation = ParcelMediaUrlValidation.validate(
                candidateUrl.absoluteString,
                policy: endpointPolicy,
                hostFilter: hostFilter,
                source: source
            )
            switch validation {
            case .allowed:
                decisionHandler(.allow)
            case .blocked(let reason):
                onNavigationBlocked(reason)
                decisionHandler(.cancel)
            case .empty:
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            publishState(for: webView, loading: true)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            publishState(for: webView, loading: false)
            applyMuteScript(to: webView)
        }

        func webView(
            _ webView: WKWebView,
            didFail navigation: WKNavigation!,
            withError error: Error
        ) {
            publishState(for: webView, loading: false)
            let nsError = error as NSError
            if nsError.code != NSURLErrorCancelled {
                onLoadFailed(error.localizedDescription)
            }
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            publishState(for: webView, loading: false)
            let nsError = error as NSError
            if nsError.code != NSURLErrorCancelled {
                onLoadFailed(error.localizedDescription)
            }
        }

        private func publishState(for webView: WKWebView, loading: Bool) {
            let host = EndpointSecurityPolicy.normalizedHost(webView.url?.host ?? "")
            onStateChanged(
                SharedMediaWebViewState(
                    host: host,
                    canGoBack: webView.canGoBack,
                    canGoForward: webView.canGoForward,
                    isLoading: loading
                )
            )
        }

        func applyMuteScript(to webView: WKWebView) {
            let flag = isMuted ? "true" : "false"
            let script = """
            (function() {
                document.querySelectorAll('video, audio').forEach(function(el) {
                    el.muted = \(flag);
                });
            })();
            """
            webView.evaluateJavaScript(script, completionHandler: nil)
        }
    }

    private func makeEphemeralSharedMediaConfiguration(autoplayMedia: Bool) -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        // Ephemeral data store prevents web cookies and storage from leaking across sessions or avatars.
        config.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        #if canImport(UIKit)
            config.allowsInlineMediaPlayback = true
            config.mediaTypesRequiringUserActionForPlayback = autoplayMedia ? [] : .all
        #elseif canImport(AppKit)
            config.mediaTypesRequiringUserActionForPlayback = autoplayMedia ? [] : .all
        #endif
        return config
    }

    #if canImport(UIKit)
        private struct SharedMediaWebView: UIViewRepresentable {
            let initialUrl: URL
            let homeUrl: URL
            let endpointPolicy: EndpointSecurityPolicy
            let hostFilter: ParcelMediaHostFilter
            let source: ParcelMediaUrlSource
            let autoplayMedia: Bool
            let isMuted: Bool
            let bridge: SharedMediaWebViewBridge
            let onStateChanged: (SharedMediaWebViewState) -> Void
            let onNavigationBlocked: (String) -> Void
            let onLoadFailed: (String) -> Void

            func makeCoordinator() -> SharedMediaWebViewCoordinator {
                SharedMediaWebViewCoordinator(
                    endpointPolicy: endpointPolicy,
                    hostFilter: hostFilter,
                    source: source,
                    isMuted: isMuted,
                    onStateChanged: onStateChanged,
                    onNavigationBlocked: onNavigationBlocked,
                    onLoadFailed: onLoadFailed
                )
            }

            func makeUIView(context: Context) -> WKWebView {
                let config = makeEphemeralSharedMediaConfiguration(autoplayMedia: autoplayMedia)
                let webView = WKWebView(frame: .zero, configuration: config)
                webView.navigationDelegate = context.coordinator
                bridge.webView = webView
                bridge.homeUrl = homeUrl
                context.coordinator.lastLoadedInitialUrl = initialUrl
                webView.load(URLRequest(url: initialUrl))
                return webView
            }

            func updateUIView(_ webView: WKWebView, context: Context) {
                context.coordinator.endpointPolicy = endpointPolicy
                context.coordinator.hostFilter = hostFilter
                context.coordinator.source = source
                let muteChanged = context.coordinator.isMuted != isMuted
                context.coordinator.isMuted = isMuted
                bridge.webView = webView
                bridge.homeUrl = homeUrl
                if context.coordinator.lastLoadedInitialUrl != initialUrl {
                    context.coordinator.lastLoadedInitialUrl = initialUrl
                    webView.load(URLRequest(url: initialUrl))
                }
                if muteChanged {
                    bridge.applyMuted(isMuted)
                }
            }
        }
    #elseif canImport(AppKit)
        private struct SharedMediaWebView: NSViewRepresentable {
            let initialUrl: URL
            let homeUrl: URL
            let endpointPolicy: EndpointSecurityPolicy
            let hostFilter: ParcelMediaHostFilter
            let source: ParcelMediaUrlSource
            let autoplayMedia: Bool
            let isMuted: Bool
            let bridge: SharedMediaWebViewBridge
            let onStateChanged: (SharedMediaWebViewState) -> Void
            let onNavigationBlocked: (String) -> Void
            let onLoadFailed: (String) -> Void

            func makeCoordinator() -> SharedMediaWebViewCoordinator {
                SharedMediaWebViewCoordinator(
                    endpointPolicy: endpointPolicy,
                    hostFilter: hostFilter,
                    source: source,
                    isMuted: isMuted,
                    onStateChanged: onStateChanged,
                    onNavigationBlocked: onNavigationBlocked,
                    onLoadFailed: onLoadFailed
                )
            }

            func makeNSView(context: Context) -> WKWebView {
                let config = makeEphemeralSharedMediaConfiguration(autoplayMedia: autoplayMedia)
                let webView = WKWebView(frame: .zero, configuration: config)
                webView.navigationDelegate = context.coordinator
                bridge.webView = webView
                bridge.homeUrl = homeUrl
                context.coordinator.lastLoadedInitialUrl = initialUrl
                webView.load(URLRequest(url: initialUrl))
                return webView
            }

            func updateNSView(_ webView: WKWebView, context: Context) {
                context.coordinator.endpointPolicy = endpointPolicy
                context.coordinator.hostFilter = hostFilter
                context.coordinator.source = source
                let muteChanged = context.coordinator.isMuted != isMuted
                context.coordinator.isMuted = isMuted
                bridge.webView = webView
                bridge.homeUrl = homeUrl
                if context.coordinator.lastLoadedInitialUrl != initialUrl {
                    context.coordinator.lastLoadedInitialUrl = initialUrl
                    webView.load(URLRequest(url: initialUrl))
                }
                if muteChanged {
                    bridge.applyMuted(isMuted)
                }
            }
        }
    #endif
#endif

// MARK: - In-App AVPlayer Parcel Video Sheet

struct ParcelVideoPlayerSheetView: View {
    let target: ParcelVideoTarget
    let effectiveVolume: Float
    let isMuted: Bool
    let isMainMuted: Bool
    let onToggleMute: () -> Void
    let onClose: () -> Void

    #if canImport(AVFoundation)
        @State private var player: AVPlayer?
    #endif

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .linkpointFont(.caption, weight: .semibold)
                            .foregroundStyle(.green)
                            .accessibilityHidden(true)
                        Text(target.verifiedHost)
                            .linkpointFont(.caption, weight: .semibold)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.secondary.opacity(0.15), in: Capsule())
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("HTTPS video host \(target.verifiedHost)")
                    .accessibilityIdentifier("parcel_video_host_badge")

                    Spacer(minLength: 0)

                    Button {
                        onToggleMute()
                    } label: {
                        Label(
                            isMuted ? "Unmute" : "Mute",
                            systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
                        )
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isMainMuted)
                    .accessibilityIdentifier("parcel_video_mute_button")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                #if canImport(AVKit) && canImport(UIKit)
                    if let player {
                        ParcelVideoAvPlayerViewControllerRepresentable(player: player)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityIdentifier("parcel_video_avplayer_controller")
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                #elseif canImport(AVKit) && canImport(AVFoundation)
                    if let player {
                        VideoPlayer(player: player)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityIdentifier("parcel_video_avplayer_controller")
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                #else
                    VStack(spacing: 12) {
                        Text(target.url.absoluteString)
                            .linkpointFont(.footnote)
                        Text("AVPlayer video playback is unavailable on this platform.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                #endif
            }
            .navigationTitle(target.title)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.Shell.Common.done.key) {
                            onClose()
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("parcel_video_close_button")
                    }
                }
                .onAppear {
                    #if canImport(AVFoundation)
                        let newPlayer = AVPlayer(url: target.url)
                        newPlayer.volume = effectiveVolume
                        newPlayer.isMuted = isMuted || effectiveVolume <= 0.0
                        player = newPlayer
                        newPlayer.play()
                    #endif
                }
                .onChange(of: effectiveVolume) { _, nextVolume in
                    #if canImport(AVFoundation)
                        player?.volume = nextVolume
                        player?.isMuted = isMuted || nextVolume <= 0.0
                    #endif
                }
                .onChange(of: isMuted) { _, muted in
                    #if canImport(AVFoundation)
                        player?.isMuted = muted || effectiveVolume <= 0.0
                    #endif
                }
                .onDisappear {
                    #if canImport(AVFoundation)
                        player?.pause()
                        player?.replaceCurrentItem(with: nil)
                        player = nil
                    #endif
                    onClose()
                }
        }
        .accessibilityIdentifier("parcel_video_sheet")
    }
}

#if canImport(AVKit) && canImport(UIKit)
    private struct ParcelVideoAvPlayerViewControllerRepresentable: UIViewControllerRepresentable {
        let player: AVPlayer

        func makeUIViewController(context: Context) -> AVPlayerViewController {
            let controller = AVPlayerViewController()
            controller.player = player
            controller.showsPlaybackControls = true
            return controller
        }

        func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
            if uiViewController.player !== player {
                uiViewController.player = player
            }
        }
    }
#endif

// MARK: - Untrusted Domain Approval Sheet

struct SharedMediaApprovalSheetView: View {
    let prompt: SharedMediaApprovalPrompt
    let onAllowOnce: () -> Void
    let onAllowDomain: () -> Void
    let onOpenExternally: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "shield.lefthalf.filled")
                        .linkpointFont(.title2)
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Untrusted Media Domain")
                            .linkpointFont(.headline)
                        Text(prompt.host)
                            .linkpointFont(.subheadline, weight: .semibold)
                            .foregroundStyle(.secondary)
                    }
                }

                Text(
                    "Domain filtering blocked \(prompt.source.displayLabel.lowercased()) from '\(prompt.host)'. Choose whether to allow this host once, add it to your trusted domains, or open it externally."
                )
                .linkpointFont(.body)
                .foregroundStyle(.secondary)

                Text(prompt.url.absoluteString)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .textSelection(.enabled)

                VStack(spacing: 10) {
                    Button {
                        onAllowOnce()
                    } label: {
                        Label("Allow Once", systemImage: "checkmark.circle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("shared_media_allow_once_button")

                    Button {
                        onAllowDomain()
                    } label: {
                        Label("Allow Domain (\(prompt.host))", systemImage: "checkmark.shield")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("shared_media_allow_domain_button")

                    Button {
                        onOpenExternally()
                    } label: {
                        Label("Open Externally", systemImage: "safari")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("shared_media_open_externally_button")
                }

                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle(prompt.title)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.Common.cancel.key) {
                            onCancel()
                        }
                        .frame(minHeight: 44)
                    }
                }
        }
        .accessibilityIdentifier("shared_media_approval_sheet")
    }
}
