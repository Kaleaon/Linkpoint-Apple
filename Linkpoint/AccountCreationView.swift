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
import UIKit
import WebKit

// MARK: - Web view

/// A WKWebView that loads exactly one pinned URL and intercepts the
/// SLapp bridge before navigation. No script injection from the
/// shell, no cookie or storage access from the shell, no devtools —
/// the `trusted_content` off posture from the official floater.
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
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // The view loads once on creation; SwiftUI state changes
        // (error lines, sheet presentation) never reload the page —
        // the user returns to the form where they left it.
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            interceptBridge: interceptBridge,
            onBridgeAction: onBridgeAction,
            onBlockedNavigation: onBlockedNavigation,
            onLoadFailed: onLoadFailed,
            onLoadSucceeded: onLoadSucceeded
        )
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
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
    /// Called with the decoded credentials on a valid `join`
    /// handoff. The receiver writes them straight into the login
    /// form's fields — never logs them, never stores the password.
    let onJoin: (String, String) -> Void
    /// Called when the sheet should close (close action, CLOSE
    /// button, swipe-down).
    let onClose: () -> Void

    @State private var document: AccountCreationDocument?
    @State private var loading = true
    @State private var loadFailed = false
    @State private var errorLine: String?
    @State private var reloadToken = UUID()

    /// The honest line for a malformed handoff (Windows U-64 spec
    /// §4.2). It never includes the URL or any segment of it.
    private static let unusableReplyLine = "The account page sent a reply the viewer couldn't use."
    private static let leftFlowLine = "This page tried to leave the account-creation flow."

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // The web view is always mounted: it starts loading
                // the JoinURL on creation, and the spinner overlays
                // it until the first load finishes. A load failure
                // replaces it with RETRY + CLOSE — never a blank
                // frame. RETRY remounts it (new reloadToken) so it
                // reloads the JoinURL only.
                ZStack {
                    JoinWebView(
                        url: AccountCreationURLs.join,
                        interceptBridge: true,
                        onBridgeAction: handleBridgeAction,
                        onBlockedNavigation: {
                            errorLine = Self.leftFlowLine
                        },
                        onLoadFailed: {
                            loading = false
                            loadFailed = true
                        },
                        onLoadSucceeded: {
                            loading = false
                        }
                    )
                    .id(reloadToken)
                    .opacity(loadFailed ? 0 : 1)
                    .accessibilityHidden(loadFailed)

                    if loading && !loadFailed {
                        ProgressView()
                            .accessibilityLabel("Loading account creation page")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(.systemBackground))
                            .linkpointLoadingStatus("Loading account sign-up page")
                    }

                    if loadFailed {
                        VStack(spacing: 16) {
                            AccessibleErrorBanner(message: "Account creation couldn't load the sign-up page.")
                                .multilineTextAlignment(.center)
                                .linkpointAssertiveAlert("Account creation couldn't load the sign-up page.")
                            Button("Retry") {
                                loadFailed = false
                                loading = true
                                errorLine = nil
                                reloadToken = UUID()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityHint("Reloads the account sign-up page")
                            Button("Close", action: onClose)
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                                .accessibilityHint("Closes the account creation sheet")
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding()
                        .background(Color(.systemBackground))
                    }
                }

                if let errorLine {
                    AccessibleErrorBanner(message: errorLine, tint: .orange)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .linkpointAssertiveAlert(errorLine)
                        .accessibilityIdentifier("join-error")
                }
            }
            .navigationTitle("CREATE ACCOUNT")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("CLOSE", action: onClose)
                        .accessibilityLabel("Close")
                        .accessibilityHint("Closes the account creation sheet")
                }
            }
            .sheet(item: $document) { document in
                AccountCreationDocumentView(document: document)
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
            errorLine = Self.unusableReplyLine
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
    @State private var loadFailed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if loadFailed {
                    VStack(spacing: 16) {
                        AccessibleErrorBanner(message: "This page couldn't load.")
                            .multilineTextAlignment(.center)
                            .linkpointAssertiveAlert("This page couldn't load.")
                        Button("Close") { dismiss() }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityHint("Returns to account creation")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                } else {
                    JoinWebView(
                        url: document.url,
                        interceptBridge: false,
                        onBridgeAction: { _ in },
                        onBlockedNavigation: {},
                        onLoadFailed: { loadFailed = true },
                        onLoadSucceeded: {}
                    )
                }
            }
            .navigationTitle(document.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("CLOSE") { dismiss() }
                        .accessibilityLabel("Close")
                        .accessibilityHint("Returns to account creation")
                }
            }
        }
    }
}
