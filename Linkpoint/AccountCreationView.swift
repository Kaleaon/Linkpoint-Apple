// Linkpoint for iOS — U-64 join sheet UI (mirror cycle 20).
//
// The iOS translation of the Windows U-64 JOIN modal (spec §§3–5):
// a modal web sheet over the login screen, single instance, swipe-down
// + labelled CLOSE dismiss (iOS has no Esc key — K-U64-3, iOS form),
// the join page in a WKWebView, the SLapp bridge intercepted before
// navigation, ToS / T&C / Privacy as separate sheets over the join
// sheet. The sheet is presented with SwiftUI .sheet, which is the
// centred-sheet shape on iPad and the swipe-dismissable sheet on
// iPhone; the official 1024×768 floater size is a desktop reference
// and is not forced onto a phone screen.
//
// NO-LOG RULE: nothing in this file logs a URL, a page title, a
// console message, or any bridge segment. The join handoff carries
// the plaintext password in the URL; the coordinator passes it to
// `onJoin` and nowhere else.
//
// TODO(first-Xcode-build): pin the WKWebView / WKNavigationDelegate
// spellings, the sheet presentation, and the XCFramework link against
// a real Xcode build. No Xcode exists on this VM.

import SwiftUI
import WebKit
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

// MARK: - Web view

/// A WKWebView that loads exactly one pinned URL and intercepts the
/// SLapp bridge before navigation. No script injection from the
/// shell, no cookie or storage access from the shell, no devtools —
/// the `trusted_content` off posture from the official floater.
private func makeIsolatedJoinWebConfiguration(interceptBridge: Bool) -> WKWebViewConfiguration {
    let config = WKWebViewConfiguration()
    let purpose: GridWebDataStorePolicy.Purpose = interceptBridge ? .accountCreation : .legalDocument
    let mode = GridWebDataStorePolicy.mode(
        osMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        identifiedStoreAvailable: true
    )
    var registry = GridWebStoreRegistry(mode: mode)
    let actions = registry.attach(
        viewID: "account-creation-sheet",
        gridKey: GridWebDataStorePolicy.defaultKey,
        purpose: purpose
    )
    if actions.contains(where: {
        if case .bindNonPersistent = $0 { return true }
        return false
    }) || !purpose.mayUseGridStore {
        config.websiteDataStore = .nonPersistent()
    }
    return config
}

#if canImport(UIKit)
    struct JoinWebView: UIViewRepresentable {
        /// The URL to load. For the join sheet this is the JoinURL; for
        /// a document sheet it is the document's pinned URL.
        let url: URL
        /// When true, `secondlife:///app/floaterjoin/…` URLs are
        /// intercepted and handed to `onBridgeAction`. False inside a
        /// document sheet — a bridge URL there has no join context and
        /// is ignored.
        let interceptBridge: Bool
        /// Called for an intercepted bridge action. The password in a
        /// join action must never be logged by any receiver.
        let onBridgeAction: (AccountCreationAction) -> Void
        /// Called when a navigation leaves the allowed hosts (the join
        /// page must never become a general browser).
        let onBlockedNavigation: () -> Void
        /// Called when the page fails to load (network down, JoinURL
        /// unreachable).
        let onLoadFailed: () -> Void
        /// Called when the page finishes loading.
        let onLoadSucceeded: () -> Void

        func makeUIView(context: Context) -> WKWebView {
            let config = makeIsolatedJoinWebConfiguration(interceptBridge: interceptBridge)
            let webView = WKWebView(frame: .zero, configuration: config)
            webView.navigationDelegate = context.coordinator
            webView.load(URLRequest(url: url))
            return webView
        }

        func updateUIView(_ webView: WKWebView, context: Context) {
            // The view loads once on creation; SwiftUI state changes
            // (error lines, sheet presentation) never reload the page —
            // the user returns to the form where they left it.
        }

        func makeCoordinator() -> JoinWebViewCoordinator {
            JoinWebViewCoordinator(
                interceptBridge: interceptBridge,
                onBridgeAction: onBridgeAction,
                onBlockedNavigation: onBlockedNavigation,
                onLoadFailed: onLoadFailed,
                onLoadSucceeded: onLoadSucceeded
            )
        }
    }
#elseif canImport(AppKit)
    struct JoinWebView: NSViewRepresentable {
        let url: URL
        let interceptBridge: Bool
        let onBridgeAction: (AccountCreationAction) -> Void
        let onBlockedNavigation: () -> Void
        let onLoadFailed: () -> Void
        let onLoadSucceeded: () -> Void

        func makeNSView(context: Context) -> WKWebView {
            let config = makeIsolatedJoinWebConfiguration(interceptBridge: interceptBridge)
            let webView = WKWebView(frame: .zero, configuration: config)
            webView.navigationDelegate = context.coordinator
            webView.load(URLRequest(url: url))
            return webView
        }

        func updateNSView(_ webView: WKWebView, context: Context) {
            // Preserve in-progress form state across SwiftUI updates.
        }

        func makeCoordinator() -> JoinWebViewCoordinator {
            JoinWebViewCoordinator(
                interceptBridge: interceptBridge,
                onBridgeAction: onBridgeAction,
                onBlockedNavigation: onBlockedNavigation,
                onLoadFailed: onLoadFailed,
                onLoadSucceeded: onLoadSucceeded
            )
        }
    }
#endif

final class JoinWebViewCoordinator: NSObject, WKNavigationDelegate {
    let interceptBridge: Bool
    let onBridgeAction: (AccountCreationAction) -> Void
    let onBlockedNavigation: () -> Void
    let onLoadFailed: () -> Void
    let onLoadSucceeded: () -> Void

    init(
        interceptBridge: Bool,
        onBridgeAction: @escaping (AccountCreationAction) -> Void,
        onBlockedNavigation: @escaping () -> Void,
        onLoadFailed: @escaping () -> Void,
        onLoadSucceeded: @escaping () -> Void
    ) {
        self.interceptBridge = interceptBridge
        self.onBridgeAction = onBridgeAction
        self.onBlockedNavigation = onBlockedNavigation
        self.onLoadFailed = onLoadFailed
        self.onLoadSucceeded = onLoadSucceeded
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        // The bridge is intercepted BEFORE the frame navigates, and
        // only for main-frame navigations initiated from the main
        // frame so subframes cannot trigger prefill or sheet actions.
        // Normal web navigation stays inside the join flow over HTTPS.
        switch JoinWebViewNavigationPolicy.evaluateNavigation(
            url: url,
            interceptBridge: interceptBridge,
            sourceFrameIsMainFrame: navigationAction.sourceFrame.isMainFrame,
            targetFrameIsMainFrame: navigationAction.targetFrame?.isMainFrame,
            parseBridge: { AccountCreationBridge.parse($0.absoluteString) }
        ) {
        case .interceptBridge(let action):
            decisionHandler(.cancel)
            onBridgeAction(action)
        case .allowWebNavigation:
            decisionHandler(.allow)
        case .cancelBlockedNavigation:
            decisionHandler(.cancel)
            onBlockedNavigation()
        }
    }

    /// Whether a web URL is permitted inside the join flow
    /// (`https` scheme on `secondlife.com` / `lindenlab.com` or
    /// a subdomain of either).
    static func isAllowedWebURL(_ url: URL) -> Bool {
        JoinWebViewNavigationPolicy.isAllowedWebURL(url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onLoadSucceeded()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        onLoadFailed()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        onLoadFailed()
    }
}

// MARK: - Shared managed web sheet

/// Shared web-sheet host used by both `AccountCreationSheetView` and
/// `AccountCreationDocumentView`: shows a `ProgressView` overlay while
/// loading, clears any stale `errorLine` when a load succeeds, and
/// recovers from load failures via `Retry` (remounting with a fresh
/// `reloadToken`) alongside `Close`.
///
/// NO-LOG RULE: never logs URLs, credentials, or bridge segments.
struct ManagedWebSheetView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    let title: String
    let url: URL
    let interceptBridge: Bool
    let failureMessage: String
    var loadingStatus: String?
    var retryHint: String?
    var closeHint: String?
    let onBridgeAction: (AccountCreationAction) -> Void
    let onBlockedNavigation: () -> Void
    let onClose: () -> Void
    @Binding var state: ManagedWebSheetState

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                JoinWebView(
                    url: url,
                    interceptBridge: interceptBridge,
                    onBridgeAction: onBridgeAction,
                    onBlockedNavigation: onBlockedNavigation,
                    onLoadFailed: {
                        state.handleLoadFailed()
                    },
                    onLoadSucceeded: {
                        state.handleLoadSucceeded()
                    }
                )
                .id(state.reloadToken)
                .opacity(state.loadFailed ? 0 : 1)
                .accessibilityHidden(state.loadFailed)

                if state.showsProgressOverlay {
                    let loadingText = loadingStatus ?? AppLocalization.string(
                        "account.web.loading_title",
                        locale: locale,
                        placeholders: ["title": title]
                    )
                    ProgressView()
                        .accessibilityLabel(loadingText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.scheme.background.color)
                        .linkpointLoadingStatus(loadingText)
                }

                if state.loadFailed {
                    VStack(spacing: 16) {
                        AccessibleErrorBanner(message: failureMessage)
                            .multilineTextAlignment(.center)
                            .linkpointAssertiveAlert(failureMessage)
                        Button(L10n.Common.retry.key) {
                            state.retry()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityHint(
                            retryHint ?? AppLocalization.string(
                                "account.web.reloads_title",
                                locale: locale,
                                placeholders: ["title": title]
                            )
                        )
                        .accessibilityIdentifier("web_sheet_retry_button")
                        Button(L10n.Common.close.key, action: onClose)
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityHint(
                                closeHint ?? AppLocalization.string(
                                    "account.web.closes_title",
                                    locale: locale,
                                    placeholders: ["title": title]
                                )
                            )
                            .accessibilityIdentifier("web_sheet_close_button")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                    .background(theme.scheme.background.color)
                }
            }

            if let errorLine = state.errorLine {
                AccessibleErrorBanner(message: errorLine, tint: .orange)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .linkpointAssertiveAlert(errorLine)
                    .accessibilityIdentifier("join-error")
            }
        }
        .linkpointScreenSurface()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(AppLocalization.string(.commonClose, locale: locale), action: onClose)
                    .accessibilityLabel(AppLocalization.string(.commonClose, locale: locale))
                    .accessibilityHint(
                        closeHint ?? AppLocalization.string(
                            "account.web.closes_title",
                            locale: locale,
                            placeholders: ["title": title]
                        )
                    )
            }
        }
    }
}

// MARK: - Join sheet

/// The CREATE ACCOUNT sheet: the Linden join page in a WKWebView,
/// with the bridge actions wired to the login form.
///
/// States (Windows U-64 spec §3.3, iOS form): Loading (spinner, no
/// page content yet) → Open (page live, the five bridge actions
/// active) → document sheets over it → Closed (by `close`,
/// swipe-down, CLOSE, or a successful `join` prefill) | Failed
/// (load error — RETRY + CLOSE, never a blank frame).
struct AccountCreationSheetView: View {
    @Environment(\.linkpointTheme) private var theme
    /// Called with the decoded credentials on a valid `join`
    /// handoff. The receiver writes them straight into the login
    /// form's fields — never logs them, never stores the password.
    let onJoin: (String, String) -> Void
    /// Called when the sheet should close (close action, CLOSE
    /// button, swipe-down).
    let onClose: () -> Void

    @Environment(\.locale) private var locale
    @State private var document: AccountCreationDocument?
    @State private var webState = ManagedWebSheetState()

    /// The honest line for a malformed handoff (Windows U-64 spec
    /// §4.2). It never includes the URL or any segment of it.
    private static let unusableReplyLine = "The account page sent a reply the viewer couldn't use."
    private static let leftFlowLine = "This page tried to leave the account-creation flow."

    var body: some View {
        NavigationStack {
            ManagedWebSheetView(
                title: L10n.Shell.Login.createAccount.localized(in: locale),
                url: AccountCreationURLs.join,
                interceptBridge: true,
                failureMessage: L10n.Shell.Account.accountCreationCouldnTLoad.localized(in: locale),
                loadingStatus: AppLocalization.string("account.creation.loading_status", locale: locale),
                retryHint: AppLocalization.string("account.creation.retry_hint", locale: locale),
                closeHint: AppLocalization.string("account.creation.close_hint", locale: locale),
                onBridgeAction: handleBridgeAction,
                onBlockedNavigation: {
                    webState.handleErrorMessage(
                        AppLocalization.string("account.creation.left_flow", locale: locale)
                    )
                },
                onClose: onClose,
                state: $webState
            )
            .sheet(item: $document) { document in
                AccountCreationDocumentView(document: document)
                    .linkpointScreenSurface()
            }
        }
    }

    private func handleBridgeAction(_ action: AccountCreationAction) {
        switch action {
        case .close:
            onClose()
        case .termsOfService:
            document = .termsOfService
        case .termsAndConditions:
            document = .termsAndConditions
        case .privacyPolicy:
            document = .privacyPolicy
        case .join(let username, let password):
            // The password travels only into the login form via
            // onJoin — never logged, never stored beyond the field.
            onJoin(username, password)
            onClose()
        case .ignored:
            // Unknown actions are the page's future — stay open,
            // no error line.
            break
        case .rejected:
            webState.handleErrorMessage(
                AppLocalization.string("account.creation.unusable_reply", locale: locale)
            )
        }
    }
}

// MARK: - Document sheet

/// A ToS / T&C / Privacy sheet over the join sheet: the same web
/// shape, one pinned URL, no bridge interception, read-only — no
/// prefill, no handoff, no state carried out. Closing returns to the
/// join sheet, which keeps its page state (it is not reloaded).
struct AccountCreationDocumentView: View {
    let document: AccountCreationDocument

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var webState = ManagedWebSheetState()

    var body: some View {
        NavigationStack {
            ManagedWebSheetView(
                title: document.title,
                url: document.url,
                interceptBridge: false,
                failureMessage: L10n.Shell.Account.thisPageCouldnTLoad.localized(in: locale),
                closeHint: AppLocalization.string("account.document.close_hint", locale: locale),
                onBridgeAction: { _ in },
                onBlockedNavigation: {},
                onClose: { dismiss() },
                state: $webState
            )
        }
    }
}
