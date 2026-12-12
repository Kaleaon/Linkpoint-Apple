// Linkpoint for iOS — pure navigation policy for JoinWebView.
//
// Shared by the U-64 join sheet (`AccountCreationSheetView`) and its
// legal document sheets (`AccountCreationDocumentView`). Kept in a
// pure-Foundation file so both the Xcode app target and SwiftPM
// `LinkpointCore` unit tests compile and verify the exact same rules.
//
// NO-LOG RULE: nothing in this file logs a URL or any bridge segment.

import Foundation

/// Outcome of evaluating a `JoinWebView` navigation request.
enum JoinWebViewNavigationDecision<BridgeAction> {
    /// Allow the web view to load the HTTPS page on an allowed host.
    case allowWebNavigation
    /// Cancel the web navigation and dispatch the parsed main-frame bridge action.
    case interceptBridge(BridgeAction)
    /// Cancel the navigation and notify `onBlockedNavigation` without invoking the bridge.
    case cancelBlockedNavigation
}

extension JoinWebViewNavigationDecision: Equatable where BridgeAction: Equatable {}

/// Pure URL and frame-origin policy for `JoinWebView`.
enum JoinWebViewNavigationPolicy {
    /// Hosts the join flow may navigate within. Any navigation away
    /// from these hosts that is not a main-frame SLapp bridge URL is
    /// blocked — the join page must never become a general browser.
    static let allowedHosts = ["secondlife.com", "lindenlab.com"]

    /// Whether a host is inside the join flow (`secondlife.com` /
    /// `lindenlab.com`, or a subdomain of either).
    /// Case-insensitive, suffix-exact — `lindenlab.com.evil`,
    /// `notlindenlab.com`, and leading-dot hosts all fail.
    static func isAllowedHost(
        _ host: String,
        allowedHosts: [String] = allowedHosts
    ) -> Bool {
        let normalizedHost = host.lowercased()
        guard !normalizedHost.isEmpty, !normalizedHost.hasPrefix(".") else {
            return false
        }
        return allowedHosts.contains { domain in
            let normalizedDomain = domain.lowercased()
            return normalizedHost == normalizedDomain
                || normalizedHost.hasSuffix("." + normalizedDomain)
        }
    }

    /// Whether a web URL is permitted to load inside `JoinWebView`
    /// (both the join sheet and document sheets).
    /// Requires `https` scheme and an allowed host.
    static func isAllowedWebURL(
        _ url: URL,
        allowedHosts: [String] = allowedHosts
    ) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host else {
            return false
        }
        return isAllowedHost(host, allowedHosts: allowedHosts)
    }

    /// Whether `JoinWebView` may intercept a `secondlife:///app/floaterjoin/...`
    /// bridge URL for this navigation.
    /// Requires bridge interception to be enabled AND both source and target
    /// frames to be the main frame (blocking subframes and `nil` target frames
    /// such as `target="_blank"`).
    static func canInterceptBridge(
        interceptBridge: Bool,
        sourceFrameIsMainFrame: Bool,
        targetFrameIsMainFrame: Bool?
    ) -> Bool {
        interceptBridge && sourceFrameIsMainFrame && targetFrameIsMainFrame == true
    }

    /// Evaluates a navigation request against the main-frame bridge gate
    /// and the HTTPS allowed-host web navigation rule.
    static func evaluateNavigation<BridgeAction>(
        url: URL,
        interceptBridge: Bool,
        sourceFrameIsMainFrame: Bool,
        targetFrameIsMainFrame: Bool?,
        allowedHosts: [String] = allowedHosts,
        parseBridge: (URL) -> BridgeAction?
    ) -> JoinWebViewNavigationDecision<BridgeAction> {
        if canInterceptBridge(
            interceptBridge: interceptBridge,
            sourceFrameIsMainFrame: sourceFrameIsMainFrame,
            targetFrameIsMainFrame: targetFrameIsMainFrame
        ), let action = parseBridge(url) {
            return .interceptBridge(action)
        }
        if isAllowedWebURL(url, allowedHosts: allowedHosts) {
            return .allowWebNavigation
        }
        return .cancelBlockedNavigation
    }
}
