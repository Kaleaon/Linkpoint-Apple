// Linkpoint for iOS — U-64 in-viewer account creation (mirror cycles 20 + 26).
//
// The iOS translation of the Windows loop's U-64 shell spec
// (u64-account-creation-spec.md, session 175), itself pinned from the
// official viewer's own source: LLPanelLogin::onClickSignUp opens
// LLFloaterJoin, a modal whose LLMediaCtrl loads the JoinURL page; the
// page talks back through secondlife:///app/floaterjoin/{ACTION}.
//
// Cycle 26 wires this file to the LANDED core: linkpoint-base
// `JoinFlow` (remote main 0f915818, tree 002f389d, 2026-12-01T11:19:43Z;
// record docs/WORK-QUEUE.md:2297). The URL constants, the system-grid
// gate, and the bridge parse are CORE CALLS now — the Swift side keeps
// no transliterated copy of any of them. What Swift still owns is the
// shell shape around them: the `AccountCreationAction` enum (what the
// sheet does with a parsed action), the rejected/ignored
// classification the sheet needs for its error line (the core reports
// "no action" for both; only Swift knows which one earns the honest
// line), and the document-sheet list.
//
// CORE-CALL SPELLINGS (TODO(first-Xcode-build) — unproven until the
// first Xcode build; recorded here so the build pins them in one
// place). They follow the Kotlin/Native conventions this repo already
// uses elsewhere (SessionBridge.swift): a Kotlin `object` is reached
// through `.shared` (cf. `LoginClient.shared.login`, `VoiceModeration
// .shared.isNearbyChatModerator`); a nested Kotlin class usually
// flattens by concatenation (cf. `MacroErrorParseError`) — but not
// always: `Messages.GrabSurfaceInfo` stays nested (`4004641c`);
// an UPPER_SNAKE `const val` keeps its spelling (cf. `JOIN_URL`,
// `JOIN_FLOATER_WIDTH`; the companion's `ZERO` reads
// `.companion.ZERO`, `4004641c`).
//   - URLs + geometry: linkpoint_base.JoinFlow.shared.JOIN_URL /
//     .TERMS_OF_SERVICE_URL / .TERMS_AND_CONDITIONS_URL /
//     .PRIVACY_POLICY_URL / .FORGOT_PASSWORD_URL /
//     .JOIN_FLOATER_WIDTH / .JOIN_FLOATER_HEIGHT /
//     .JOIN_FLOATER_OVERLAY_OPACITY
//   - Gate: linkpoint_base.JoinFlow.shared.isAccountCreationAvailable(grid:)
//     and .isForgotPasswordAvailable(grid:); the login-URL form is
//     linkpoint_base.LoginClient.shared.isSecondLifeLoginServer(loginUrl:)
//   - Parse: linkpoint_base.JoinFlow.shared.parse(url:) -> JoinAction?
//     (nullable → Swift Optional); the Join subtype is
//     linkpoint_base.JoinFlowJoinActionJoin, whose .prefill() returns the
//     CredentialPrefill the shell applies.
// If the built framework names any of these differently, the fix is in
// this file only — the call sites below never spell a core name.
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

// TODO(first-Xcode-build): confirm the framework module name
// against the linkpoint-base XCFramework produced from
// iosArm64 / iosSimulatorArm64. Default KMP naming from
// rootProject.name "linkpoint-base" gives linkpoint_base
// (same pin as SessionBridge.swift).
import linkpoint_base

/// The four Linden web endpoints for the join flow, plus the
/// forgot-password endpoint — all CORE VALUES, read off
/// `JoinFlow` (remote main 0f915818). The Swift side holds no
/// literal copy of any URL: if Linden moves one, the core moves
/// it and every shell follows in the same session. Values pinned
/// by the core's own test (`JoinFlowTest
/// .urlConstantsAreTheOfficialViewerValues`): join
/// https://join.secondlife.com/, ToS https://lindenlab.com/tos,
/// T&C https://lindenlab.com/legal/second-life-terms-and-conditions,
/// Privacy https://lindenlab.com/privacy, forgot-password
/// http://secondlife.com/account/request.php — the core ships it
/// verbatim, and this shell upgrades `http` to `https` via
/// `URLComponents` (`LoginTransportSecurity.upgradingHTTPToHTTPS`)
/// so the external browser opens `https://secondlife.com/account/request.php`
/// directly.
enum AccountCreationURLs {
    /// The join page itself — the ONE endpoint. No signup API exists.
    static let join = URL(string: linkpoint_base.JoinFlow.shared.JOIN_URL)!
    static let termsOfService = URL(string: linkpoint_base.JoinFlow.shared.TERMS_OF_SERVICE_URL)!
    static let termsAndConditions = URL(string: linkpoint_base.JoinFlow.shared.TERMS_AND_CONDITIONS_URL)!
    static let privacyPolicy = URL(string: linkpoint_base.JoinFlow.shared.PRIVACY_POLICY_URL)!
    /// Forgot password — opened EXTERNALLY via openURL (LoginView),
    /// never in a floater, never in the WKWebView sheet. Upgraded
    /// from `http` to `https` via `URLComponents`.
    static let forgotPassword = LoginTransportSecurity.upgradingHTTPToHTTPS(
        linkpoint_base.JoinFlow.shared.FORGOT_PASSWORD_URL
    )!

    /// The join floater's reference size (core JOIN_FLOATER_WIDTH /
    /// HEIGHT, floater_join.xml 1024x768) — a DESKTOP reference, not
    /// forced onto a phone screen; recorded so the sheet's design
    /// value is the core's, not a second copy.
    static let joinFloaterWidth = Int(linkpoint_base.JoinFlow.shared.JOIN_FLOATER_WIDTH)
    static let joinFloaterHeight = Int(linkpoint_base.JoinFlow.shared.JOIN_FLOATER_HEIGHT)
    /// Screen darkening behind the modal join floater (core
    /// JOIN_FLOATER_OVERLAY_OPACITY 0.8) — recorded, not enforced:
    /// the public sheet API exposes no opacity control.
    static let joinFloaterOverlayOpacity = Float(linkpoint_base.JoinFlow.shared.JOIN_FLOATER_OVERLAY_OPACITY)

    /// Hosts the join flow may navigate within. Any navigation away
    /// from these hosts that is not a SLapp bridge URL is blocked —
    /// the join page must never become a general browser.
    static let allowedHosts = JoinWebViewNavigationPolicy.allowedHosts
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
    /// A malformed join handoff (the core parsed no action from a
    /// `join` URL — missing, blank, or empty credentials, or a
    /// malformed % escape). The sheet shows the honest line and
    /// stays open.
    case rejected
}

/// The SLapp bridge parser — a thin shell over the CORE parse.
///
/// Cycle 26 corrected four cycle-20 divergences by deleting the
/// transliteration and delegating to `JoinFlow.parse` (remote main
/// 0f915818, `JoinFlowTest`'s 15 tests are the contract):
/// - D64.3: a blank username (`%20`) or an empty password is now
///   REFUSED (cycle 20 accepted a blank username and an empty
///   password — the core refuses to mint a prefill that can never
///   log in).
/// - Extra segments past the password are now IGNORED (cycle 20
///   rejected `join/a/b/c`; the core reads only params[1]/[2],
///   exactly as the official handler does).
/// - The scheme is now CASE-INSENSITIVE (cycle 20 matched the
///   prefix case-sensitively, so `SecondLife:///...` fell through
///   to normal navigation; URI schemes are case-insensitive).
/// - Query/fragment suffixes are now STRIPPED before matching
///   (cycle 20 read `close?x=1` as an unknown action; the core
///   strips them, so it parses as `close`).
/// - `+` still stays `+` in path segments (core `unescape`, not a
///   query decode) and malformed `%` still fails the whole parse.
/// - `%2F` inside a segment still stays INSIDE that segment (the
///   core splits first, then decodes — it cannot smuggle an extra
///   segment; G-U64-6 CLOSED).
///
/// The core reports null both for "not a join-floater URL" and for
/// "a join-floater URL with no action", so Swift classifies the
/// nulls: only the prefix/path check below is Swift logic, and it
/// mirrors the core parse's own preamble (scheme case-insensitive
/// + empty host + path segments `app` / `floaterjoin`, empties
/// dropped, query/fragment stripped) so the two can never disagree
/// about what counts as a bridge URL.
enum AccountCreationBridge {
    /// Path segments of a SLapp URL, mirroring the core parse
    /// preamble: scheme `secondlife` (case-insensitive) + the
    /// empty-host slash, query/fragment stripped, empty segments
    /// dropped. Returns nil when the URL is not a `secondlife:///`
    /// URL at all. Classification only — validity is the core's.
    static func slappPathSegments(_ urlString: String) -> [String]? {
        guard urlString.count >= 14 else { return nil }
        guard urlString.prefix(13).caseInsensitiveCompare("secondlife://") == .orderedSame else { return nil }
        guard urlString[urlString.index(urlString.startIndex, offsetBy: 13)] == "/" else { return nil }
        var path = String(urlString.dropFirst(14))
        if let query = path.firstIndex(of: "?") { path = String(path[..<query]) }
        if let fragment = path.firstIndex(of: "#") { path = String(path[..<fragment]) }
        return path.split(separator: "/").filter { !$0.isEmpty }.map(String.init)
    }

    /// Whether this URL is a join-floater bridge URL at all
    /// (path segments `app` / `floaterjoin`). Anything else is
    /// normal web navigation and must load as a page.
    static func isFloaterjoinURL(_ urlString: String) -> Bool {
        guard let segments = slappPathSegments(urlString) else { return false }
        return segments.count >= 2 && segments[0] == "app" && segments[1] == "floaterjoin"
    }

    /// The action word of a floaterjoin URL (the third path
    /// segment), or nil when there is none. Classification only.
    static func actionWord(_ urlString: String) -> String? {
        guard let segments = slappPathSegments(urlString), segments.count >= 3 else { return nil }
        return segments[2]
    }

    /// Returns the action for a URL the web view is about to load,
    /// or nil when the URL is not a floaterjoin bridge URL at all
    /// (normal web navigation — load it as a page).
    ///
    /// The caller MUST NOT log the input or any part of it: a join
    /// URL carries the plaintext password.
    static func parse(_ urlString: String) -> AccountCreationAction? {
        guard isFloaterjoinURL(urlString) else { return nil }
        // The core is the authority on validity.
        guard let coreAction = linkpoint_base.JoinFlow.shared.parse(url: urlString) else {
            // The core parsed no action. A `join` word with no
            // usable credentials is a malformed handoff (D64.3)
            // → the honest error line; any other word is an
            // unknown action → ignored, forward-safe.
            if actionWord(urlString) == "join" { return .rejected }
            return .ignored
        }
        switch coreAction.actionName {
        case "close":
            return .close
        case "tos":
            return .termsOfService
        case "tc":
            return .termsAndConditions
        case "privacy":
            return .privacyPolicy
        case "join":
            // The Join subtype carries the decoded credentials;
            // .prefill() is the core's credential-prefill contract
            // (remember-name + remember-password true, password
            // redacted in toString). If the subtype ever fails to
            // cast, a valid join degrades to the honest line
            // rather than a silent no-op.
            guard let join = coreAction as? linkpoint_base.JoinFlowJoinActionJoin else { return .rejected }
            let prefill = join.prefill()
            return .join(username: prefill.username, password: prefill.password)
        default:
            return .ignored
        }
    }
}

/// The system-grid gate — CORE CALLS, no transliterated copy
/// remains (G-U64-12 CLOSED: there is no shell-side gate to drift
/// any more; the base's rule IS the shell's rule).
///
/// `JoinFlow.isAccountCreationAvailable` / `.isForgotPasswordAvailable`
/// copy the official viewer: `LLPanelLogin` shows the `links` layout
/// panel (create-account button + forgot-password text) only when
/// `LLGridManager::isSystemGrid()`; the base's predicate is the
/// existing core equivalent, `LoginClient.isSecondLifeLoginServer`
/// (Agni and Aditi pass; OSgrid, Kitely, Mock, and every custom grid
/// fail; D64.2 — a custom grid on a lindenlab.com login URL passes).
enum AccountCreationGate {
    /// Whether the login screen offers "Create account" for this grid.
    static func isAccountCreationAvailable(grid: Grid) -> Bool {
        linkpoint_base.JoinFlow.shared.isAccountCreationAvailable(grid: grid)
    }

    /// Whether the forgot-password link is offered — the same gate
    /// (the official viewer rides the same `isSystemGrid()` check
    /// for `forgot_password_text`). Linden-hosted recovery only
    /// makes sense on Linden grids.
    static func isForgotPasswordAvailable(grid: Grid) -> Bool {
        linkpoint_base.JoinFlow.shared.isForgotPasswordAvailable(grid: grid)
    }

    /// The login-URL form of the gate, kept for call sites that hold
    /// only a URL string — the core's
    /// `LoginClient.isSecondLifeLoginServer` (already used by
    /// SessionBridge's login path via `LoginClient.shared`).
    static func isSecondLifeLoginServer(loginUrl: String) -> Bool {
        linkpoint_base.LoginClient.shared.isSecondLifeLoginServer(loginUrl: loginUrl)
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
