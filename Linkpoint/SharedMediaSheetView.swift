// Linkpoint for iOS — Native Shared Media (Media on a Prim) sheet backed by
// isolated per-grid or ephemeral WKWebView, native AVPlayerViewController
// parcel video player sheet, and untrusted-host approval prompt.
//
// Security & lifecycle guarantees:
// - Isolated per-grid snapshot sheets bind `WKWebsiteDataStore` on
//   `WKWebViewConfiguration` BEFORE `WKWebView` initialization via
//   `GridWebStoreRegistry.attach(viewID:gridKey:purpose:)` with `.gridContent`,
//   failing closed to `WKWebsiteDataStore.nonPersistent()` on pre-iOS 17 or errors.
// - Ephemeral parcel/prim web sheets always use `WKWebsiteDataStore.nonPersistent()`.
// - Neither mode ever falls back to `WKWebsiteDataStore.default()` or reuses
//   the account-creation web view.
// - Enforces URL security policies before initial load and on every
//   `WKNavigationDelegate` navigation/redirect.
// - Respects `WorldToolInsetSurface.sharedMediaSheet` keyboard avoidance and
//   bottom safe-area insets.

#if canImport(AVFoundation)
    import AVFoundation
#endif
#if canImport(AVKit)
    import AVKit
#endif
import Observation
import SwiftUI
#if canImport(UIKit)
    import SafariServices
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif
#if canImport(WebKit)
    import WebKit
#endif

// MARK: - Unified Shared Media Sheet Router

/// Modal Shared Media viewer supporting both isolated per-grid `ObjectMediaSnapshot`
/// sessions and ephemeral `SharedMediaTarget` parcel/prim web sessions.
struct SharedMediaSheetView: View {
    private enum Mode {
        case snapshot(
            snapshot: ObjectMediaSnapshot,
            initialFaceIndex: Int?,
            onDismiss: () -> Void
        )
        case ephemeral(
            target: SharedMediaTarget,
            endpointPolicy: EndpointSecurityPolicy,
            hostFilter: ParcelMediaHostFilter,
            autoplayMedia: Bool,
            isMuted: Bool,
            isMainMuted: Bool,
            onToggleMute: () -> Void,
            onClose: () -> Void
        )
    }

    private let mode: Mode

    init(
        snapshot: ObjectMediaSnapshot,
        initialFaceIndex: Int? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.mode = .snapshot(
            snapshot: snapshot,
            initialFaceIndex: initialFaceIndex,
            onDismiss: onDismiss
        )
    }

    init(
        target: SharedMediaTarget,
        endpointPolicy: EndpointSecurityPolicy,
        hostFilter: ParcelMediaHostFilter,
        autoplayMedia: Bool,
        isMuted: Bool,
        isMainMuted: Bool,
        onToggleMute: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.mode = .ephemeral(
            target: target,
            endpointPolicy: endpointPolicy,
            hostFilter: hostFilter,
            autoplayMedia: autoplayMedia,
            isMuted: isMuted,
            isMainMuted: isMainMuted,
            onToggleMute: onToggleMute,
            onClose: onClose
        )
    }

    var body: some View {
        switch mode {
        case let .snapshot(snapshot, initialFaceIndex, onDismiss):
            SharedMediaSnapshotSheetView(
                snapshot: snapshot,
                initialFaceIndex: initialFaceIndex,
                onDismiss: onDismiss
            )
        case let .ephemeral(
            target,
            endpointPolicy,
            hostFilter,
            autoplayMedia,
            isMuted,
            isMainMuted,
            onToggleMute,
            onClose
        ):
            EphemeralSharedMediaSheetView(
                target: target,
                endpointPolicy: endpointPolicy,
                hostFilter: hostFilter,
                autoplayMedia: autoplayMedia,
                isMuted: isMuted,
                isMainMuted: isMainMuted,
                onToggleMute: onToggleMute,
                onClose: onClose
            )
        }
    }
}

// MARK: - WebKit Action Executor for GridWebStoreRegistry

/// Executes `GridWebDataStorePolicy.Action` plans on `@MainActor` against WebKit.
/// Never binds `WKWebsiteDataStore.default()` to any grid `WKWebView`.
@MainActor
enum GridWebStoreWebKitExecutor {
    /// Executes side-effect actions and returns the resolved `WKWebsiteDataStore`
    /// when a bind action was planned, or `nil` if attachment was rejected.
    @discardableResult
    static func execute(
        _ actions: [GridWebDataStorePolicy.Action],
        store: SharedMediaStore? = nil,
        viewID: String? = nil
    ) -> WKWebsiteDataStore? {
        var resolvedStore: WKWebsiteDataStore?
        for action in actions {
            switch action {
            case .bindIdentifiedStore(_, let identifier):
                if #available(iOS 17.0, macOS 14.0, visionOS 1.0, *) {
                    resolvedStore = WKWebsiteDataStore(forIdentifier: identifier)
                } else {
                    if let store, let viewID {
                        _ = store.bindFailed(viewID: viewID)
                    }
                    resolvedStore = WKWebsiteDataStore.nonPersistent()
                }
            case .bindNonPersistent:
                resolvedStore = WKWebsiteDataStore.nonPersistent()
            case .clearData(let gridKey, let types):
                clearIdentifiedStore(gridKey: gridKey, types: types)
            case .deleteStore(_, let identifier):
                deleteIdentifiedStore(identifier: identifier)
            case .purgeLegacyDefaultStore(let types):
                let wkTypes = wkWebsiteDataTypes(from: types)
                WKWebsiteDataStore.default().removeData(
                    ofTypes: wkTypes,
                    modifiedSince: .distantPast
                ) {}
            case .flushCookies(let gridKey):
                flushIdentifiedStoreCookies(gridKey: gridKey)
            case .dropMemoryCache(let gridKey):
                clearIdentifiedStore(gridKey: gridKey, types: [.memoryCache])
            case .deferDelete:
                break
            case .rejectAttach:
                resolvedStore = nil
            }
        }
        return resolvedStore
    }

    private static func clearIdentifiedStore(
        gridKey: String,
        types: Set<GridWebDataStorePolicy.DataType>
    ) {
        if #available(iOS 17.0, macOS 14.0, visionOS 1.0, *) {
            let identifier = GridWebDataStorePolicy.storeIdentifier(forGridKey: gridKey)
            let dataStore = WKWebsiteDataStore(forIdentifier: identifier)
            let wkTypes = wkWebsiteDataTypes(from: types)
            dataStore.removeData(ofTypes: wkTypes, modifiedSince: .distantPast) {}
        }
    }

    private static func deleteIdentifiedStore(identifier: UUID) {
        if #available(iOS 17.0, macOS 14.0, visionOS 1.0, *) {
            WKWebsiteDataStore.remove(forIdentifier: identifier) { _ in }
        }
    }

    private static func flushIdentifiedStoreCookies(gridKey: String) {
        if #available(iOS 17.0, macOS 14.0, visionOS 1.0, *) {
            let identifier = GridWebDataStorePolicy.storeIdentifier(forGridKey: gridKey)
            let dataStore = WKWebsiteDataStore(forIdentifier: identifier)
            dataStore.httpCookieStore.getAllCookies { _ in }
        }
    }

    private static func wkWebsiteDataTypes(
        from types: Set<GridWebDataStorePolicy.DataType>
    ) -> Set<String> {
        var result: Set<String> = []
        for dataType in types {
            switch dataType {
            case .cookies:
                result.insert(WKWebsiteDataTypeCookies)
            case .localStorage:
                result.insert(WKWebsiteDataTypeLocalStorage)
            case .sessionStorage:
                result.insert(WKWebsiteDataTypeSessionStorage)
            case .indexedDB:
                result.insert(WKWebsiteDataTypeIndexedDBDatabases)
            case .webSQL:
                result.insert(WKWebsiteDataTypeWebSQLDatabases)
            case .diskCache:
                result.insert(WKWebsiteDataTypeDiskCache)
            case .memoryCache:
                result.insert(WKWebsiteDataTypeMemoryCache)
            case .offlineWebApplicationCache:
                result.insert(WKWebsiteDataTypeOfflineWebApplicationCache)
            case .serviceWorkerRegistrations:
                result.insert(WKWebsiteDataTypeServiceWorkerRegistrations)
            }
        }
        return result
    }
}

// MARK: - Imperative WebView Bridge Controller

@MainActor
@Observable
final class SharedMediaWebController {
    var canGoBack = false
    var canGoForward = false
    var isLoading = false
    var currentUrlString = ""
    var currentHost = ""
    var pageTitle = ""
    var blockedReason: String?
    var loadErrorMessage: String?

    @ObservationIgnored weak var webView: WKWebView?
    @ObservationIgnored let viewID: String = "shared-media-\(UUID().uuidString.lowercased())"
    @ObservationIgnored private var isDetached = false

    func load(
        rawUrl: String,
        face: ObjectMediaFace?,
        endpointPolicy: EndpointSecurityPolicy,
        preferences: SharedMediaPreferences
    ) {
        let decision = SharedMediaUrlValidator.validate(
            rawUrl,
            face: face,
            endpointPolicy: endpointPolicy,
            preferences: preferences
        )
        switch decision {
        case .allowed(let url, let host):
            blockedReason = nil
            loadErrorMessage = nil
            currentUrlString = url.absoluteString
            currentHost = host
            webView?.load(URLRequest(url: url))
        case .blocked(let reason):
            blockedReason = reason
            loadErrorMessage = nil
            isLoading = false
            webView?.stopLoading()
        }
    }

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }

    func reload(
        fallbackUrl: String,
        face: ObjectMediaFace?,
        endpointPolicy: EndpointSecurityPolicy,
        preferences: SharedMediaPreferences
    ) {
        let target = currentUrlString.isEmpty ? fallbackUrl : currentUrlString
        let decision = SharedMediaUrlValidator.validate(
            target,
            face: face,
            endpointPolicy: endpointPolicy,
            preferences: preferences
        )
        switch decision {
        case .allowed(let url, let host):
            blockedReason = nil
            loadErrorMessage = nil
            currentUrlString = url.absoluteString
            currentHost = host
            if webView?.url != nil {
                webView?.reload()
            } else {
                webView?.load(URLRequest(url: url))
            }
        case .blocked(let reason):
            blockedReason = reason
            isLoading = false
        }
    }

    func detachIfNeeded(from store: SharedMediaStore) {
        guard !isDetached else { return }
        isDetached = true
        let actions = store.detach(viewID: viewID)
        GridWebStoreWebKitExecutor.execute(actions)
    }

    func syncNavigationState(from webView: WKWebView) {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        isLoading = webView.isLoading
        if let url = webView.url {
            currentUrlString = url.absoluteString
            currentHost = url.host ?? ""
        }
        if let title = webView.title, !title.isEmpty {
            pageTitle = title
        }
    }
}

// MARK: - Isolated WKWebView Representable

final class SharedMediaWebViewCoordinator: NSObject, WKNavigationDelegate {
    let controller: SharedMediaWebController
    var activeFace: ObjectMediaFace?
    var endpointPolicy: EndpointSecurityPolicy
    var preferences: SharedMediaPreferences

    init(
        controller: SharedMediaWebController,
        activeFace: ObjectMediaFace?,
        endpointPolicy: EndpointSecurityPolicy,
        preferences: SharedMediaPreferences
    ) {
        self.controller = controller
        self.activeFace = activeFace
        self.endpointPolicy = endpointPolicy
        self.preferences = preferences
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        let rawUrl = navigationAction.request.url?.absoluteString
        let decision = SharedMediaUrlValidator.validate(
            rawUrl,
            face: activeFace,
            endpointPolicy: endpointPolicy,
            preferences: preferences
        )
        switch decision {
        case .allowed(let url, let host):
            Task { @MainActor [weak self] in
                self?.controller.blockedReason = nil
                self?.controller.loadErrorMessage = nil
                self?.controller.currentUrlString = url.absoluteString
                self?.controller.currentHost = host
            }
            if navigationAction.targetFrame == nil {
                webView.load(URLRequest(url: url))
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        case .blocked(let reason):
            Task { @MainActor [weak self] in
                self?.controller.blockedReason = reason
                self?.controller.isLoading = false
            }
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation _: WKNavigation!) {
        Task { @MainActor [weak self] in
            self?.controller.isLoading = true
            self?.controller.loadErrorMessage = nil
            self?.controller.syncNavigationState(from: webView)
        }
    }

    func webView(_ webView: WKWebView, didFinish _: WKNavigation!) {
        Task { @MainActor [weak self] in
            self?.controller.isLoading = false
            self?.controller.syncNavigationState(from: webView)
        }
    }

    func webView(
        _ webView: WKWebView,
        didFail _: WKNavigation!,
        withError error: Error
    ) {
        let nsError = error as NSError
        guard nsError.code != NSURLErrorCancelled else { return }
        Task { @MainActor [weak self] in
            self?.controller.isLoading = false
            self?.controller.loadErrorMessage = error.localizedDescription
            self?.controller.syncNavigationState(from: webView)
        }
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation _: WKNavigation!,
        withError error: Error
    ) {
        let nsError = error as NSError
        guard nsError.code != NSURLErrorCancelled else { return }
        Task { @MainActor [weak self] in
            self?.controller.isLoading = false
            self?.controller.loadErrorMessage = error.localizedDescription
            self?.controller.syncNavigationState(from: webView)
        }
    }
}

#if canImport(UIKit)
    private struct SharedMediaWebViewRepresentable: UIViewRepresentable {
        let controller: SharedMediaWebController
        let sharedMediaStore: SharedMediaStore
        let gridKey: String
        let activeFace: ObjectMediaFace
        let endpointPolicy: EndpointSecurityPolicy
        let preferences: SharedMediaPreferences

        func makeUIView(context: Context) -> WKWebView {
            let configuration = WKWebViewConfiguration()
            let actions = sharedMediaStore.attach(
                viewID: controller.viewID,
                gridKey: gridKey,
                purpose: .gridContent
            )
            let resolvedStore = GridWebStoreWebKitExecutor.execute(
                actions,
                store: sharedMediaStore,
                viewID: controller.viewID
            )
            configuration.websiteDataStore = resolvedStore ?? WKWebsiteDataStore.nonPersistent()
            let allowAutoplay = preferences.autoplayEnabled && activeFace.autoPlay
            configuration.mediaTypesRequiringUserActionForPlayback = allowAutoplay ? [] : .all
            configuration.allowsInlineMediaPlayback = true

            let webView = WKWebView(frame: .zero, configuration: configuration)
            webView.navigationDelegate = context.coordinator
            webView.allowsBackForwardNavigationGestures = true
            controller.webView = webView

            if resolvedStore != nil {
                controller.load(
                    rawUrl: activeFace.effectiveInitialUrl,
                    face: activeFace,
                    endpointPolicy: endpointPolicy,
                    preferences: preferences
                )
            } else {
                controller.blockedReason = "Unable to bind an isolated web store for this grid."
            }
            return webView
        }

        func updateUIView(_: WKWebView, context: Context) {
            context.coordinator.activeFace = activeFace
            context.coordinator.endpointPolicy = endpointPolicy
            context.coordinator.preferences = preferences
        }

        static func dismantleUIView(_ webView: WKWebView, coordinator: SharedMediaWebViewCoordinator) {
            webView.stopLoading()
            webView.navigationDelegate = nil
            coordinator.controller.webView = nil
        }

        func makeCoordinator() -> SharedMediaWebViewCoordinator {
            SharedMediaWebViewCoordinator(
                controller: controller,
                activeFace: activeFace,
                endpointPolicy: endpointPolicy,
                preferences: preferences
            )
        }
    }

    private struct SharedMediaSafariSheet: UIViewControllerRepresentable {
        let url: URL

        func makeUIViewController(context _: Context) -> SFSafariViewController {
            SFSafariViewController(url: url)
        }

        func updateUIViewController(_: SFSafariViewController, context _: Context) {}
    }
#elseif canImport(AppKit)
    private struct SharedMediaWebViewRepresentable: NSViewRepresentable {
        let controller: SharedMediaWebController
        let sharedMediaStore: SharedMediaStore
        let gridKey: String
        let activeFace: ObjectMediaFace
        let endpointPolicy: EndpointSecurityPolicy
        let preferences: SharedMediaPreferences

        func makeNSView(context: Context) -> WKWebView {
            let configuration = WKWebViewConfiguration()
            let actions = sharedMediaStore.attach(
                viewID: controller.viewID,
                gridKey: gridKey,
                purpose: .gridContent
            )
            let resolvedStore = GridWebStoreWebKitExecutor.execute(
                actions,
                store: sharedMediaStore,
                viewID: controller.viewID
            )
            configuration.websiteDataStore = resolvedStore ?? WKWebsiteDataStore.nonPersistent()
            let allowAutoplay = preferences.autoplayEnabled && activeFace.autoPlay
            configuration.mediaTypesRequiringUserActionForPlayback = allowAutoplay ? [] : .all

            let webView = WKWebView(frame: .zero, configuration: configuration)
            webView.navigationDelegate = context.coordinator
            webView.allowsBackForwardNavigationGestures = true
            controller.webView = webView

            if resolvedStore != nil {
                controller.load(
                    rawUrl: activeFace.effectiveInitialUrl,
                    face: activeFace,
                    endpointPolicy: endpointPolicy,
                    preferences: preferences
                )
            } else {
                controller.blockedReason = "Unable to bind an isolated web store for this grid."
            }
            return webView
        }

        func updateNSView(_: WKWebView, context: Context) {
            context.coordinator.activeFace = activeFace
            context.coordinator.endpointPolicy = endpointPolicy
            context.coordinator.preferences = preferences
        }

        static func dismantleNSView(_ webView: WKWebView, coordinator: SharedMediaWebViewCoordinator) {
            webView.stopLoading()
            webView.navigationDelegate = nil
            coordinator.controller.webView = nil
        }

        func makeCoordinator() -> SharedMediaWebViewCoordinator {
            SharedMediaWebViewCoordinator(
                controller: controller,
                activeFace: activeFace,
                endpointPolicy: endpointPolicy,
                preferences: preferences
            )
        }
    }
#endif

// MARK: - Shared Media Sheet View

/// Modal Shared Media viewer mounted in `WorldViewportHostView` and launchable
/// from `ObjectInteractionSheetView` or prim selection triggers.
private struct SharedMediaSnapshotSheetView: View {
    let snapshot: ObjectMediaSnapshot
    let onDismiss: () -> Void

    @Environment(SharedMediaStore.self) private var sharedMediaStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale

    @State private var webController = SharedMediaWebController()
    @State private var selectedFaceIndex: Int
    @State private var externalSafariLink: SharedMediaExternalLink?

    private var insetSurface: WorldToolInsetSurface { .sharedMediaSheet }

    init(
        snapshot: ObjectMediaSnapshot,
        initialFaceIndex: Int? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.snapshot = snapshot
        self.onDismiss = onDismiss
        let defaultFace = initialFaceIndex
            ?? snapshot.navigableFaces.first?.faceIndex
            ?? 0
        self._selectedFaceIndex = State(initialValue: defaultFace)
    }

    private var navigableFaces: [ObjectMediaFace] {
        snapshot.navigableFaces
    }

    private var activeFace: ObjectMediaFace? {
        navigableFaces.first { $0.faceIndex == selectedFaceIndex } ?? navigableFaces.first
    }

    private var activeGridKey: String {
        lifecycleStore.lastGridKey ?? GridWebDataStorePolicy.defaultKey
    }

    private var displayTitle: String {
        let trimmed = snapshot.objectName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? L10n.Settings.sharedMedia.localized(in: locale) : trimmed
    }

    private var validatedExternalUrl: URL? {
        guard let face = activeFace else { return nil }
        let candidate = webController.currentUrlString.isEmpty
            ? face.effectiveInitialUrl
            : webController.currentUrlString
        let decision = SharedMediaUrlValidator.validate(
            candidate,
            face: face,
            endpointPolicy: lifecycleStore.endpointSecurityPolicy,
            preferences: sharedMediaStore.preferences
        )
        if case .allowed(let url, _) = decision {
            return url
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if navigableFaces.count > 1 {
                    faceSelectorBar
                }

                if !sharedMediaStore.preferences.enabled {
                    disabledMediaView
                } else if let face = activeFace {
                    statusBannerSection
                    navigationToolbar(for: face)
                    Divider()
                    SharedMediaWebViewRepresentable(
                        controller: webController,
                        sharedMediaStore: sharedMediaStore,
                        gridKey: activeGridKey,
                        activeFace: face,
                        endpointPolicy: lifecycleStore.endpointSecurityPolicy,
                        preferences: sharedMediaStore.preferences
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("shared_media_webview")
                } else {
                    emptyMediaView
                }
            }
            .padding(.bottom, insetSurface.requiresBottomSafeArea ? 0 : 0)
            .navigationTitle(displayTitle)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.Common.close.key) {
                            webController.detachIfNeeded(from: sharedMediaStore)
                            onDismiss()
                        }
                        .accessibilityIdentifier("shared_media_close_button")
                    }
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 2) {
                            Text(displayTitle)
                                .linkpointFont(.subheadline, weight: .semibold)
                                .lineLimit(1)
                            if !webController.currentHost.isEmpty {
                                Text(webController.currentHost)
                                    .linkpointFont(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
        }
        .onChange(of: selectedFaceIndex) { _, _ in
            guard let face = activeFace else { return }
            webController.load(
                rawUrl: face.effectiveInitialUrl,
                face: face,
                endpointPolicy: lifecycleStore.endpointSecurityPolicy,
                preferences: sharedMediaStore.preferences
            )
        }
        .onDisappear {
            webController.detachIfNeeded(from: sharedMediaStore)
        }
        #if canImport(UIKit)
        .sheet(item: $externalSafariLink) { link in
            SharedMediaSafariSheet(url: link.url)
        }
        #endif
        .accessibilityIdentifier("shared_media_sheet")
    }

    private var faceSelectorBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(navigableFaces) { face in
                    let isSelected = face.faceIndex == activeFace?.faceIndex
                    Button {
                        selectedFaceIndex = face.faceIndex
                    } label: {
                        Text(
                            L10n.Shell.SharedMedia.faceLabel.formatted(
                                in: locale,
                                values: ["index": "\(face.faceIndex)"]
                            )
                        )
                        .linkpointFont(.caption, weight: isSelected ? .semibold : .regular)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 40)
                    }
                    .buttonStyle(.bordered)
                    .tint(isSelected ? .accentColor : .secondary)
                    .accessibilityIdentifier("shared_media_face_\(face.faceIndex)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private var statusBannerSection: some View {
        if let blocked = webController.blockedReason {
            AccessibleErrorBanner(message: blocked)
                .accessibilityIdentifier("shared_media_blocked_banner")
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        } else if let error = webController.loadErrorMessage {
            AccessibleErrorBanner(message: error)
                .accessibilityIdentifier("shared_media_error_banner")
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        } else if webController.isLoading {
            AccessibleLoadingRow(L10n.Common.loading.localized(in: locale))
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .accessibilityIdentifier("shared_media_loading_row")
        }
    }

    private func navigationToolbar(for face: ObjectMediaFace) -> some View {
        let isMini = face.controls == .mini
        return HStack(spacing: isMini ? 6 : 10) {
            Button {
                webController.goBack()
            } label: {
                Image(systemName: "chevron.backward")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(!webController.canGoBack)
            .accessibilityLabel(L10n.Common.back.key)
            .accessibilityIdentifier("shared_media_back_button")

            if !isMini {
                Button {
                    webController.goForward()
                } label: {
                    Image(systemName: "chevron.forward")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!webController.canGoForward)
                .accessibilityLabel(L10n.Shell.Docked.forward.key)
                .accessibilityIdentifier("shared_media_forward_button")
            }

            Button {
                webController.reload(
                    fallbackUrl: face.effectiveInitialUrl,
                    face: face,
                    endpointPolicy: lifecycleStore.endpointSecurityPolicy,
                    preferences: sharedMediaStore.preferences
                )
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(L10n.Parcel.reloadMedia.key)
            .accessibilityIdentifier("shared_media_reload_button")

            Button {
                webController.load(
                    rawUrl: face.effectiveHomeUrl,
                    face: face,
                    endpointPolicy: lifecycleStore.endpointSecurityPolicy,
                    preferences: sharedMediaStore.preferences
                )
            } label: {
                Image(systemName: "house")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(L10n.Shell.Docked.home.key)
            .accessibilityIdentifier("shared_media_home_button")

            Spacer(minLength: 4)

            if !isMini {
                AccessibleStatusBadge(
                    label: "Grid: \(GridWebDataStorePolicy.sanitize(activeGridKey))",
                    tone: .neutral
                )
                .accessibilityIdentifier("shared_media_grid_badge")
            }

            Button {
                guard let url = validatedExternalUrl else { return }
                #if canImport(UIKit)
                    externalSafariLink = SharedMediaExternalLink(url: url)
                #else
                    openURL(url)
                #endif
            } label: {
                Image(systemName: "safari")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(validatedExternalUrl == nil)
            .accessibilityLabel(L10n.Settings.openMedia.key)
            .accessibilityIdentifier("shared_media_open_safari_button")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var disabledMediaView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "globe.badge.chevron.backward")
                .linkpointFont(.title)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L10n.Settings.sharedMedia.key)
                .linkpointFont(.headline)
            Text(L10n.Shell.SharedMedia.disabledMessage.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button(L10n.Shell.SharedMedia.enableAction.key) {
                sharedMediaStore.setEnabled(true)
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: 48)
            .accessibilityIdentifier("shared_media_enable_button")
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyMediaView: some View {
        VStack(spacing: 12) {
            Spacer()
            Text(L10n.Shell.SharedMedia.noFacesMessage.key)
                .linkpointFont(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SharedMediaExternalLink: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - Shared Media WKWebView Sheet

private struct EphemeralSharedMediaSheetView: View {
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
