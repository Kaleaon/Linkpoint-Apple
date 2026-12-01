// Linkpoint for iOS — U-64 in-viewer account creation (mirror cycle 20).
//
// The iOS translation of the Windows loop's U-64 shell spec
// (u64-account-creation-spec.md, session 175), itself pinned from the
// official viewer's own source: LLPanelLogin::onClickSignUp opens
// LLFloaterJoin, a modal whose LLMediaCtrl loads the JoinURL page; the
// page talks back through secondlife:///app/floaterjoin/{ACTION}.
//
// iOS parameters honoured (never a copy of the WinUI shape):
// - The modal is a SwiftUI .sheet, not a child Window: single-window
//   phone/tablet form factor, swipe-down dismiss + a labelled CLOSE
//   button (there is no Esc key on iOS, and a web page must never trap
//   the user — K-U64-3, iOS form).
// - The web frame is WKWebView, not WebView2 (design §14 U-64 platform
//   shape). The 0.8 screen dimming from the official floater is the
//   design value; the sheet presentation dims the login screen behind
//   it — the exact opacity is not settable through the public sheet
//   API, so the value is recorded here, not faked.
// - No Registration API client is built (the legacy check_name /
//   create_user / get_last_names API is NOT the viewer path).
//
// NO-LOG RULE (load-bearing): the join handoff carries the plaintext
// password in the URL. The interceptor passes it straight to the login
// form's SecureField and nowhere else: never to os_log, never to any
// telemetry, never to a string that could be formatted into an error
// message. The rejection line never includes the URL or any segment
// of it. Nothing in this file logs.

import Foundation

/// The four Linden web endpoints for the join flow, pinned from the
/// official viewer's settings.xml (via the Windows U-64 spec §0).
enum AccountCreationURLs {
    /// The join page itself — the ONE endpoint. No signup API exists.
    static let join = URL(string: "https://join.secondlife.com/")!
    static let termsOfService = URL(string: "https://lindenlab.com/tos")!
    static let termsAndConditions = URL(string: "https://lindenlab.com/legal/second-life-terms-and-conditions")!
    static let privacyPolicy = URL(string: "https://lindenlab.com/privacy")!

    /// Hosts the join flow may navigate within. Any navigation away
    /// from these hosts that is not a SLapp bridge URL is blocked —
    /// the join page must never become a general browser.
    static let allowedHosts = ["secondlife.com", "lindenlab.com"]
}

/// What the join page asked the shell to do, parsed from a
/// secondlife:///app/floaterjoin/{ACTION} URL.
enum AccountCreationAction: Equatable {
    /// Hide the join sheet. Persists nothing.
    case close
    /// Open the Terms of Service sheet.
    case termsOfService
    /// Open the Terms and Conditions sheet.
    case termsAndConditions
    /// Open the Privacy Policy sheet.
    case privacyPolicy
    /// Prefill the login form with the decoded credentials, then
    /// close the join sheet. The password is passed straight to the
    /// form field — never logged, never stored beyond the field.
    case join(username: String, password: String)
    /// A floaterjoin URL the shell does not understand. Ignored —
    /// the sheet stays open, no error line. Unknown actions are the
    /// page's future, not the shell's present.
    case ignored
    /// A malformed join handoff (wrong segment count, empty
    /// username). The sheet shows the honest line and stays open.
    case rejected
}

/// The SLapp bridge parser. Pure string logic — the test vectors in
/// cycle20-ios-u64-vectors.py transliterate this file exactly.
///
/// Parse rules (Windows U-64 spec §4.2, D-U64-5):
/// - The intercepted prefix is exactly
///   `secondlife:///app/floaterjoin/` (three slashes, lowercase
///   scheme and path, case-sensitive match). Anything else under
///   `secondlife:///` is NOT intercepted.
/// - Split first, then percent-decode each segment: a `%2F` inside a
///   segment stays INSIDE that segment and cannot smuggle an extra
///   one.
/// - `join` requires EXACTLY two segments (username, password) and
///   a non-empty username. One, zero, or three-plus segments, or an
///   empty username, are REJECTED.
/// - Normal web navigation is never intercepted.
enum AccountCreationBridge {
    static let schemePrefix = "secondlife:///app/floaterjoin/"

    /// Returns the action for a URL the web view is about to load,
    /// or nil when the URL is not a floaterjoin bridge URL at all
    /// (normal web navigation — load it as a page).
    ///
    /// The caller MUST NOT log the input or any part of it: a join
    /// URL carries the plaintext password.
    static func parse(_ urlString: String) -> AccountCreationAction? {
        guard urlString.hasPrefix(schemePrefix) else { return nil }
        let rest = String(urlString.dropFirst(schemePrefix.count))
        // Split first, then percent-decode each segment (T5/T6).
        let rawSegments = rest.split(separator: "/", omittingEmptySubsequences: false)
        guard let first = rawSegments.first else { return .rejected }
        let action = String(first)
        switch action {
        case "close":
            return .close
        case "tos":
            return .termsOfService
        case "tc":
            return .termsAndConditions
        case "privacy":
            return .privacyPolicy
        case "join":
            let segments = Array(rawSegments.dropFirst())
            guard segments.count == 2 else { return .rejected }
            guard let username = segments[0].removingPercentEncoding,
                  let password = segments[1].removingPercentEncoding,
                  !username.isEmpty else { return .rejected }
            return .join(username: username, password: password)
        default:
            return .ignored
        }
    }
}

/// The system-grid gate (Windows U-64 spec §7, D-U64-4): the LINKS
/// row is visible if and only if the selected grid's login URL has a
/// host of lindenlab.com or secondlife.com, or a subdomain of either.
/// Transliterated from linkpoint-base Login.kt:139–143 +
/// hostOf :154–165 + isHostOrSubdomain :167–168 (remote main, read
/// this cycle). The shell keeps its own copy because the flow is
/// pure shell and the C-ABI exports no gate function.
///
/// DRIFT WARNING (G-U64-12): if the base's rule ever changes, this
/// copy must follow in the same session.
enum AccountCreationGate {
    static func isSecondLifeLoginServer(loginUrl: String) -> Bool {
        guard let host = hostOf(loginUrl) else { return false }
        return isHostOrSubdomain(host, domain: "lindenlab.com")
            || isHostOrSubdomain(host, domain: "secondlife.com")
    }

    /// The host of an absolute URL, or nil when it has none.
    /// Mirrors Login.kt hostOf: userinfo and port are stripped, a
    /// bracketed IPv6 literal is unwrapped, anything without a
    /// `scheme://authority` shape has no host.
    static func hostOf(_ url: String) -> String? {
        guard let schemeEnd = url.range(of: "://") else { return nil }
        guard !url[url.startIndex..<schemeEnd.lowerBound].isEmpty else { return nil }
        let afterScheme = url[schemeEnd.upperBound...]
        // The authority runs up to the first /, ? or #.
        let authorityString: String
        if let earliest = afterScheme.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) {
            authorityString = String(afterScheme[..<earliest])
        } else {
            authorityString = String(afterScheme)
        }
        guard !authorityString.isEmpty else { return nil }
        let hostPort = authorityString.split(separator: "@").last.map(String.init) ?? authorityString
        if hostPort.hasPrefix("[") {
            guard let close = hostPort.firstIndex(of: "]"), hostPort.distance(from: hostPort.startIndex, to: close) > 1 else { return nil }
            return String(hostPort[hostPort.index(after: hostPort.startIndex)..<close])
        }
        let host = hostPort.split(separator: ":", maxSplits: 1).first.map(String.init) ?? ""
        return host.isEmpty ? nil : host
    }

    static func isHostOrSubdomain(_ host: String, domain: String) -> Bool {
        host.caseInsensitiveCompare(domain) == .orderedSame
            || host.lowercased().hasSuffix("." + domain.lowercased())
    }
}

/// The document sheets the bridge can open over the join sheet.
/// Each loads exactly one pinned URL; the §3.2 navigation rule
/// applies inside them too, and no SLapp interception happens inside
/// a sheet (a floaterjoin URL there has no join context).
enum AccountCreationDocument: String, CaseIterable, Identifiable {
    case termsOfService
    case termsAndConditions
    case privacyPolicy

    var id: String { rawValue }

    /// Real name, no invented screen code (K-U64-5). The login
    /// screen keeps its LOGIN · 4010 title; the join flow carries
    /// no panel title of its own beyond these action names.
    var title: String {
        switch self {
        case .termsOfService: return "TERMS OF SERVICE"
        case .termsAndConditions: return "TERMS AND CONDITIONS"
        case .privacyPolicy: return "PRIVACY POLICY"
        }
    }

    var url: URL {
        switch self {
        case .termsOfService: return AccountCreationURLs.termsOfService
        case .termsAndConditions: return AccountCreationURLs.termsAndConditions
        case .privacyPolicy: return AccountCreationURLs.privacyPolicy
        }
    }
}
