// Linkpoint for iOS — Native Shared Media (Media on a Prim) sheet backed by an
// isolated per-grid WKWebView.
//
// Security & lifecycle guarantees:
// - Binds `WKWebsiteDataStore` on `WKWebViewConfiguration` BEFORE `WKWebView`
//   initialization via `GridWebStoreRegistry.attach(viewID:gridKey:purpose:)`
//   with `.gridContent`.
// - Fails closed to `WKWebsiteDataStore.nonPersistent()` on pre-iOS 17 or store
//   errors; never falls back to `WKWebsiteDataStore.default()` for grid media.
// - Enforces `SharedMediaUrlValidator` (EndpointSecurityPolicy, face whitelists,
//   user allowed/blocked domains) before initial load and on every
//   `WKNavigationDelegate` navigation/redirect.
// - Compiles and attaches a `WKContentRuleList` built by
//   `SharedMediaContentRuleListBuilder` to `configuration.userContentController`
//   before loading so subresource requests (`fetch`, XHR, WebSocket, img, script,
//   media) cannot bypass endpoint or domain policies, failing closed if rule
//   compilation fails.
// - Detaches from `GridWebStoreRegistry` on dismissal so deferred store deletions
//   complete cleanly.
// - Respects `WorldToolInsetSurface.sharedMediaSheet` keyboard avoidance and
//   bottom safe-area insets.

import Observation
import SwiftUI
import WebKit
#if canImport(UIKit)
    import SafariServices
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

// MARK: - WebKit Action Executor for GridWebStoreRegistry

/// Executes `GridWebDataStorePolicy.Action` plans on `@MainActor` against WebKit.
/// Never binds `WKWebsiteDataStore.default()` to any grid `WKWebView`.
@MainActor
enum GridWebStoreWebKitExecutor {
    /// Executes side-effect actions and returns the resolved `WKWebsiteDataStore`
    /// when a bind action was planned, or `nil` if attachment was rejected.
    @discardableResult
    static func execute(_ actions: [GridWebDataStorePolicy.Action]) -> WKWebsiteDataStore? {
        var resolvedStore: WKWebsiteDataStore?
        for action in actions {
            switch action {
            case .bindIdentifiedStore(_, let identifier):
                resolvedStore = WKWebsiteDataStore(forIdentifier: identifier)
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
        let identifier = GridWebDataStorePolicy.storeIdentifier(forGridKey: gridKey)
        let dataStore = WKWebsiteDataStore(forIdentifier: identifier)
        let wkTypes = wkWebsiteDataTypes(from: types)
        dataStore.removeData(ofTypes: wkTypes, modifiedSince: .distantPast) {}
    }

    private static func deleteIdentifiedStore(identifier: UUID) {
        WKWebsiteDataStore.remove(forIdentifier: identifier) { _ in }
    }

    private static func flushIdentifiedStoreCookies(gridKey: String) {
        let identifier = GridWebDataStorePolicy.storeIdentifier(forGridKey: gridKey)
        let dataStore = WKWebsiteDataStore(forIdentifier: identifier)
        dataStore.httpCookieStore.getAllCookies { _ in }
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

    private struct PendingLoadRequest {
        let rawUrl: String
        let face: ObjectMediaFace?
        let endpointPolicy: EndpointSecurityPolicy
        let preferences: SharedMediaPreferences
        let preferReload: Bool
    }

    @ObservationIgnored weak var webView: WKWebView?
    @ObservationIgnored let viewID: String = "shared-media-\(UUID().uuidString.lowercased())"
    @ObservationIgnored private var isDetached = false
    @ObservationIgnored private var activeRuleListIdentifier: String?
    @ObservationIgnored private var inFlightRuleListIdentifier: String?
    @ObservationIgnored private var ruleCompilationGeneration: UInt64 = 0
    @ObservationIgnored private var pendingLoadRequest: PendingLoadRequest?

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
        case .allowed:
            let request = PendingLoadRequest(
                rawUrl: rawUrl,
                face: face,
                endpointPolicy: endpointPolicy,
                preferences: preferences,
                preferReload: false
            )
            compileAndAttachRulesThenPerform(
                pendingLoad: request,
                face: face,
                endpointPolicy: endpointPolicy,
                preferences: preferences
            )
        case .blocked(let reason):
            pendingLoadRequest = nil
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
        case .allowed:
            let request = PendingLoadRequest(
                rawUrl: target,
                face: face,
                endpointPolicy: endpointPolicy,
                preferences: preferences,
                preferReload: true
            )
            compileAndAttachRulesThenPerform(
                pendingLoad: request,
                face: face,
                endpointPolicy: endpointPolicy,
                preferences: preferences
            )
        case .blocked(let reason):
            pendingLoadRequest = nil
            blockedReason = reason
            isLoading = false
            webView?.stopLoading()
        }
    }

    func updateContentRules(
        face: ObjectMediaFace?,
        endpointPolicy: EndpointSecurityPolicy,
        preferences: SharedMediaPreferences
    ) {
        if !currentUrlString.isEmpty {
            let decision = SharedMediaUrlValidator.validate(
                currentUrlString,
                face: face,
                endpointPolicy: endpointPolicy,
                preferences: preferences
            )
            if case .blocked(let reason) = decision {
                pendingLoadRequest = nil
                blockedReason = reason
                loadErrorMessage = nil
                isLoading = false
                webView?.stopLoading()
            }
        }
        compileAndAttachRulesThenPerform(
            pendingLoad: nil,
            face: face,
            endpointPolicy: endpointPolicy,
            preferences: preferences
        )
    }

    func clearContentRules(from webView: WKWebView) {
        ruleCompilationGeneration += 1
        activeRuleListIdentifier = nil
        inFlightRuleListIdentifier = nil
        pendingLoadRequest = nil
        webView.configuration.userContentController.removeAllContentRuleLists()
    }

    private func compileAndAttachRulesThenPerform(
        pendingLoad: PendingLoadRequest?,
        face: ObjectMediaFace?,
        endpointPolicy: EndpointSecurityPolicy,
        preferences: SharedMediaPreferences
    ) {
        let encodedRuleList = SharedMediaContentRuleListBuilder.buildJSON(
            face: face,
            endpointPolicy: endpointPolicy,
            preferences: preferences
        )
        let identifier = SharedMediaContentRuleListBuilder.ruleListIdentifier(
            face: face,
            endpointPolicy: endpointPolicy,
            preferences: preferences
        )

        if activeRuleListIdentifier == identifier {
            if let pendingLoad {
                executeValidatedLoad(pendingLoad)
            }
            return
        }

        if inFlightRuleListIdentifier == identifier {
            if let pendingLoad {
                pendingLoadRequest = pendingLoad
            }
            return
        }

        ruleCompilationGeneration += 1
        let generation = ruleCompilationGeneration
        inFlightRuleListIdentifier = identifier
        pendingLoadRequest = pendingLoad
        activeRuleListIdentifier = nil
        webView?.stopLoading()

        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: identifier,
            encodedContentRuleList: encodedRuleList
        ) { [weak self] ruleList, error in
            Task { @MainActor in
                guard let self, self.ruleCompilationGeneration == generation else {
                    return
                }
                self.inFlightRuleListIdentifier = nil
                guard let webView = self.webView else {
                    self.pendingLoadRequest = nil
                    return
                }
                guard error == nil, let compiledRuleList = ruleList else {
                    self.failClosedRuleCompilation()
                    return
                }
                webView.configuration.userContentController.removeAllContentRuleLists()
                webView.configuration.userContentController.add(compiledRuleList)
                self.activeRuleListIdentifier = identifier
                let nextLoad = self.pendingLoadRequest
                self.pendingLoadRequest = nil
                if let nextLoad {
                    self.executeValidatedLoad(nextLoad)
                }
            }
        }
    }

    private func executeValidatedLoad(_ request: PendingLoadRequest) {
        let decision = SharedMediaUrlValidator.validate(
            request.rawUrl,
            face: request.face,
            endpointPolicy: request.endpointPolicy,
            preferences: request.preferences
        )
        switch decision {
        case .allowed(let url, let host):
            blockedReason = nil
            loadErrorMessage = nil
            currentUrlString = url.absoluteString
            currentHost = host
            if request.preferReload, webView?.url != nil {
                webView?.reload()
            } else {
                webView?.load(URLRequest(url: url))
            }
        case .blocked(let reason):
            blockedReason = reason
            loadErrorMessage = nil
            isLoading = false
            webView?.stopLoading()
        }
    }

    private func failClosedRuleCompilation() {
        webView?.stopLoading()
        webView?.configuration.userContentController.removeAllContentRuleLists()
        activeRuleListIdentifier = nil
        inFlightRuleListIdentifier = nil
        pendingLoadRequest = nil
        blockedReason = "Unable to enforce Shared Media subresource security rules."
        loadErrorMessage = nil
        isLoading = false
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
    /// Last allowed top-level URL, for the Android
    /// c7a4bbf1 https->http downgrade block.
    var lastTopLevelUrlString: String?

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
        let isTopLevel = navigationAction.targetFrame == nil
            || navigationAction.targetFrame?.isMainFrame == true
        if isTopLevel, let rawUrl,
           SharedMediaExternalGuardPolicy.isHttpsToHttpDowngrade(
               from: lastTopLevelUrlString,
               to: rawUrl
           ) {
            Task { @MainActor [weak self] in
                self?.controller.blockedReason =
                    "Blocked Shared Media HTTPS-to-HTTP"
                        + " downgrade navigation."
                self?.controller.isLoading = false
            }
            decisionHandler(.cancel)
            return
        }
        let decision = SharedMediaUrlValidator.validate(
            rawUrl,
            face: activeFace,
            endpointPolicy: endpointPolicy,
            preferences: preferences
        )
        switch decision {
        case .allowed(let url, let host):
            if isTopLevel {
                lastTopLevelUrlString = url.absoluteString
            }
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
            let resolvedStore = GridWebStoreWebKitExecutor.execute(actions)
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
            let policyChanged = context.coordinator.activeFace != activeFace
                || context.coordinator.endpointPolicy != endpointPolicy
                || context.coordinator.preferences != preferences
            context.coordinator.activeFace = activeFace
            context.coordinator.endpointPolicy = endpointPolicy
            context.coordinator.preferences = preferences
            if policyChanged {
                controller.updateContentRules(
                    face: activeFace,
                    endpointPolicy: endpointPolicy,
                    preferences: preferences
                )
            }
        }

        static func dismantleUIView(_ webView: WKWebView, coordinator: SharedMediaWebViewCoordinator) {
            webView.stopLoading()
            webView.navigationDelegate = nil
            coordinator.controller.clearContentRules(from: webView)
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
            let resolvedStore = GridWebStoreWebKitExecutor.execute(actions)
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
            let policyChanged = context.coordinator.activeFace != activeFace
                || context.coordinator.endpointPolicy != endpointPolicy
                || context.coordinator.preferences != preferences
            context.coordinator.activeFace = activeFace
            context.coordinator.endpointPolicy = endpointPolicy
            context.coordinator.preferences = preferences
            if policyChanged {
                controller.updateContentRules(
                    face: activeFace,
                    endpointPolicy: endpointPolicy,
                    preferences: preferences
                )
            }
        }

        static func dismantleNSView(_ webView: WKWebView, coordinator: SharedMediaWebViewCoordinator) {
            webView.stopLoading()
            webView.navigationDelegate = nil
            coordinator.controller.clearContentRules(from: webView)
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
struct SharedMediaSheetView: View {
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
        if case .allowed(let url, _) = decision,
           SharedMediaExternalGuardPolicy.canOpenExternalUrl(
               candidate,
               isBlockedByGuard: webController.blockedReason != nil
           ) {
            return url
        }
        return nil
    }

    var body: some View {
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
        .linkpointSheetChrome(
            verbatimTitle: displayTitle,
            showsDismissButton: false
        )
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
                        .frame(minHeight: 44)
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
                .linkpointFont(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L10n.Settings.sharedMedia.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h2)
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
