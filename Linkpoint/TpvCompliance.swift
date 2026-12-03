// Linkpoint for iOS — TPV 3-gap fix, shell side (mirror cycle 110).
//
// Mirrors Kaleaon/Linkpoint-Android remote main 41e8d244
// ("fix(tpv): real build version at login, in-app ToS acceptance,
// not-Linden-Lab disclosure", 7 files +149/-11) + the 7d63ca88
// follow-up, re-expressed in iOS parameters — never copied from
// the Android shell.
//
// The three parts, and where each one lives on iOS:
//   1. REAL BUILD VERSION at login — the login `version` must be
//      the shell's actual stamped build, not a hardcoded "2.0.0".
//      The shell half is `SessionBridge.viewerVersion`, which
//      reads Info.plist CFBundleShortVersionString through the
//      existing `installedAppVersion()` (AppUpdateInfo.swift) —
//      the same source Diagnostics already reports. The WIRE half
//      is base-seed work, NOT landed here: base-seed
//      Login.kt:210 still sends `ViewerIdentity.VERSION`
//      ("2.0.0", ViewerIdentity.kt:10) because `LoginRequest`
//      (base-seed Login.kt:33-53) has no `viewerVersion` field
//      yet — base follow-up F110.1. Until base lands it, the
//      login screen's version line at least shows the real build
//      (LoginView, was a hardcoded "Linkpoint Viewer 2.0.0").
//   2. IN-APP ToS ACCEPTANCE GATE — per-grid persisted acceptance:
//      login is blocked until the user has been shown THAT grid's
//      Terms of Service in-app and explicitly accepted them;
//      accepting on one grid does not accept on another.
//      `TosAcceptance` below is the store (UserDefaults, one key
//      per grid, same semantics as Android Prefs.tosAccepted);
//      LoginView presents the grid's ToS link + checkbox and
//      disables Log in until accepted; SessionBridge.login
//      enforces the same gate as a backstop, mirroring
//      ViewerHost.login (41e8d244). The WIRE half is base-seed
//      work, NOT landed here: base-seed Login.kt:216-217 still
//      hardcodes `agree_to_tos = true` / `read_critical = true`
//      because `LoginRequest` has no `tosAccepted` /
//      `criticalRead` fields yet — base follow-up F110.2. The
//      shell never works around it: until base lands the fields,
//      the gate is honest at the UI + bridge level and the wire
//      still asserts, which the parity doc (docs/TPV-IOS.md)
//      records plainly instead of hiding.
//   3. NOT-LINDEN-LAB DISCLOSURE — `TpvDisclosure.text` is the
//      Android wording verbatim (same as the repo README), shown
//      on the login screen and on the in-session version screen
//      (UpdateSettingsView, the Settings/About analogue).
//
// iOS parameters honoured:
// - Touch-first: the ToS checkbox is a native Toggle with a 44pt
//   floor; the ToS link is a 44pt button opening EXTERNALLY via
//   openURL (never in a floater or WKWebView sheet — the same
//   U-64 rule as FORGOT PASSWORD?).
// - Per-grid persistence uses UserDefaults (the shell's existing
//   preference store, SessionBridge.Prefs keys beside it) — no
//   Keychain, no per-account file: acceptance is per grid, not
//   per avatar, exactly as on Android.
// - The grid's terms URL lives in `GridTerms` here, NOT on the
//   base Grid: base-seed Login.kt:11 defines Grid with only
//   key/label/loginUrl — no termsUrl field (Android added it to
//   its own core copy in 41e8d244; base has not). The shell-side
//   table is the translation until base lands termsUrl.
// - The 7d63ca88 lesson (REASONS null-check): audited, see
//   docs/TPV-IOS.md F110.5 — base-seed describeFailure
//   (Login.kt:224-234) uses `known?.second` safely and has no
//   critical-message verbatim branch, so the bug never existed
//   in base; the iOS failure path passes LoginFailure.message
//   through verbatim and holds no nullable lookup of its own.
//
// UNVERIFIED-ON-APPLE: no Xcode exists on this VM. Wiring was
// checked by careful review against SwiftUI documentation only;
// `failure.code` (SessionBridge critical-message tracking) is
// pinned for the first Xcode build.

import Foundation

/// The not-Linden-Lab disclosure — Android 41e8d244
/// (LoginScreen.kt + MoreScreens.kt), verbatim, same wording as
/// the repo README. Shown on the login screen and on the
/// in-session version screen.
enum TpvDisclosure {
    static let text = "Linkpoint is an open-source third-party viewer. It is not made by, affiliated with, or endorsed by Linden Lab. Second Life is a trademark of Linden Lab."
}

/// Where a grid's Terms of Service can be read, shown on the
/// login screen before acceptance. Shell-side table: base-seed
/// Grid (Login.kt:11) carries no termsUrl field, so the shell
/// maps grid keys to URLs itself until base lands one.
/// Agni + Aditi share Linden Lab's Second Life terms (Android
/// 41e8d244, Login.kt Grid.AGNI/ADITI termsUrl); every other
/// grid (OSgrid, Kitely, local OpenSim, custom) has no known
/// terms URL — the login screen then tells the user to read the
/// terms published by that grid on its own website.
enum GridTerms {
    static func termsUrl(forGridKey key: String) -> URL? {
        switch key {
        case "agni", "aditi":
            return URL(string: "https://lindenlab.com/legal/second-life-terms-and-conditions")
        default:
            return nil
        }
    }
}

/// Per-grid Terms of Service acceptance (TPV compliance):
/// true only after the user has been shown that grid's ToS on
/// the login screen and explicitly accepted it. One UserDefaults
/// key per grid (`linkpoint.tosAccepted.<gridKey>`), same
/// semantics as Android Prefs.tosAccepted / setTosAccepted
/// (41e8d244): accepting on one grid never accepts on another,
/// and a blank grid key accepts nothing and stores nothing.
enum TosAcceptance {
    static func key(forGridKey gridKey: String) -> String {
        "linkpoint.tosAccepted.\(gridKey)"
    }

    static func isAccepted(gridKey: String, defaults: UserDefaults = .standard) -> Bool {
        guard !gridKey.isEmpty else { return false }
        return defaults.bool(forKey: key(forGridKey: gridKey))
    }

    static func setAccepted(_ accepted: Bool, gridKey: String, defaults: UserDefaults = .standard) {
        guard !gridKey.isEmpty else { return }
        defaults.set(accepted, forKey: key(forGridKey: gridKey))
    }
}
