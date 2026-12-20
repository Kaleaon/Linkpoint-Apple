// Linkpoint for iOS — saved login profiles (O3 login screen
// spec §6, mirror cycle 137, linkpoint-pc e044a841).
//
// Swift-side mirror of the PC `PcLoginProfile` (AppConfig.kt):
// avatar name + grid + start location. NEVER a password — the
// schema has no credential field by construction (the M1 spec §6
// rule, same as the PC shape). Persistence follows the
// MacroPreferences pattern (one JSON blob in UserDefaults); the
// per-account Keychain pieces the PC comment names — the device
// id + MFA hash — already live in SessionBridge (Keychain, not
// UserDefaults) and are untouched by this file.
//
// iOS parameters honoured:
// - No custom-grid picker entry on iOS (SessionBridge.grids is
//   the four system/OpenSim grids + the DEBUG-only local grid),
//   so a stored profile naming `custom` (or any unknown key)
//   applies as Agni — the fail-open rule, V-O3-5 — while the
//   stored `customUrl` is preserved in the profile itself.
// - Touch-first: the picker is a native Menu, Save/Remove are
//   44pt bordered buttons, disabled while a login is in flight.
// - The login IS fullscreen on iOS by form factor (single
//   scrolling column, safe-area aware); there is no desktop
//   window, no maximise control, no resizable frame. The O3 §7
//   fullscreen-capable rule translates to the centred-column
//   cap below: the form column never stretches past 480pt on
//   wide screens (iPad).
//
// UNVERIFIED-ON-APPLE: no Xcode exists on this VM. Shape and
// wiring were checked by careful review against SwiftUI
// documentation only.

import Foundation

#if DEBUG
    /// The login screen's internal reference code (O3 spec §3, LCARS
    /// study): scoped to DEBUG builds only and not rendered in
    /// production UI (the logo lockup and version line stay the
    /// user-visible header in `LoginView`).
    let loginScreenTitle = "LOGIN · 4010"
#endif

/// The login form's centred-column cap in points (O3 spec §7):
/// at any viewport width the form column never stretches past
/// 480pt; at smaller widths it takes the full width.
let loginFormColumnMaxWidth = 480

/// The form column width for a viewport of this width (O3 spec
/// §7, PC `loginFormColumnWidth`): capped at 480, full width
/// when narrower, never negative.
func loginFormColumnWidth(viewportWidth: Int) -> Int {
    min(max(viewportWidth, 0), loginFormColumnMaxWidth)
}

extension LoginProfile {
    // s1127: synthesized Codable does not use property defaults
    // for missing keys — an old blob without lastLoginMs failed
    // the whole decode and every saved profile vanished.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        gridKey = try c.decode(String.self, forKey: .gridKey)
        customUrl = try c.decodeIfPresent(String.self, forKey: .customUrl) ?? ""
        customGridLabel = try c.decodeIfPresent(String.self, forKey: .customGridLabel) ?? ""
        start = try c.decodeIfPresent(String.self, forKey: .start) ?? "last"
        lastLoginMs = try c.decodeIfPresent(Int64.self, forKey: .lastLoginMs) ?? 0
    }
}

/// One saved login profile (O3 login screen spec §6): avatar
/// name + grid + start location. NEVER a password.
struct LoginProfile: Codable, Equatable {
    var name: String
    var gridKey: String
    var customUrl: String
    var customGridLabel: String = ""
    var start: String
    /// Last successful login, epoch ms (Android
    /// `SavedAccountProfile.lastLoginMs`, a60b1d1c). Old blobs
    /// decode as 0 — they sort last, never first.
    var lastLoginMs: Int64 = 0

    private enum CodingKeys: String, CodingKey {
        case name, gridKey, customUrl, customGridLabel, start, lastLoginMs
    }

    init(
        name: String,
        gridKey: String,
        customUrl: String = "",
        customGridLabel: String = "",
        start: String = "last",
        lastLoginMs: Int64 = 0
    ) {
        self.name = name
        self.gridKey = gridKey
        self.customUrl = customUrl
        self.customGridLabel = customGridLabel
        self.start = start
        self.lastLoginMs = lastLoginMs
    }

    /// The dropdown label: `avatarName (gridKey)` (O3 spec §3).
    var label: String { "\(name) (\(gridKey))" }

    /// Android `SavedAccountProfile.normalizedIdentity()`:
    /// `gridKey|name`, trimmed + lowercased under en_US (the
    /// Android form lowercases under Locale.US; pinning en_US
    /// keeps a device locale from changing the identity).
    func normalizedIdentity() -> String {
        let lower = { (value: String) in
            value.trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased(with: Locale(identifier: "en_US"))
        }
        return "\(lower(gridKey))|\(lower(name))"
    }

    /// Built-in grid keys a profile may name (O3 spec §6, PC
    /// `PcLoginProfile.KNOWN_GRID_KEYS`); custom grids use unique
    /// `custom:<id>` keys validated by `isValidGridKey(_:)`.
    static let knownGridKeys: Set<String> = ["agni", "aditi", "osgrid", "kitely", "custom", "local"]

    /// True when `gridKey` is either a built-in grid key or a unique
    /// `custom:<id>` custom grid key.
    static func isValidGridKey(_ gridKey: String) -> Bool {
        let trimmed = gridKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return knownGridKeys.contains(trimmed) || CustomGridRecord.isCustomGridKey(trimmed)
    }

    static func isKnownOrCustomGridKey(_ gridKey: String) -> Bool {
        isValidGridKey(gridKey)
    }

    /// A profile with the PC fail-open rules applied: the name
    /// trimmed, an unknown grid key replaced by Agni, the start
    /// normalized (see `sanitizedStart`). A blank name is NOT
    /// repaired here — the store drops it on load and upsert
    /// never saves it, exactly like the PC halves.
    static func sanitized(
        name: String,
        gridKey: String,
        customUrl: String,
        customGridLabel: String = "",
        start: String,
        lastLoginMs: Int64 = 0
    ) -> LoginProfile {
        let trimmedGridKey = gridKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedGridKey = isValidGridKey(trimmedGridKey) ? trimmedGridKey : "agni"
        let isCustomGrid = resolvedGridKey == CustomGridResolver.customGridKey
            || CustomGridRecord.isCustomGridKey(resolvedGridKey)
        return LoginProfile(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            gridKey: resolvedGridKey,
            customUrl: customUrl.trimmingCharacters(in: .whitespacesAndNewlines),
            customGridLabel: isCustomGrid
                ? customGridLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                : "",
            start: sanitizedStart(start),
            lastLoginMs: lastLoginMs
        )
    }

    /// The start a stored value loads as (PC
    /// `LoginClient.normalizeStart`, translated through the
    /// shell's own parser): `last` / `home` verbatim, a
    /// parseable `uri:` normalized to its canonical form, and
    /// anything else — including an unparseable `uri:` — as
    /// `last`. Never a throw, never a malformed `uri:` sent
    /// to the grid.
    static func sanitizedStart(_ start: String) -> String {
        let trimmed = start.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "last", "home":
            return trimmed
        default:
            guard trimmed.lowercased().hasPrefix("uri:") else { return "last" }
            guard let dest = SlurlParser.parse(trimmed) else { return "last" }
            return dest.toStartLocationUri()
        }
    }
}

/// Upsert a saved login profile (mirror cycle 341, Android
/// `Prefs.upsertSavedAccount`, a60b1d1c): the entry with the
/// same normalized identity is replaced, a new one appends,
/// and the list comes back most-recent-first by `lastLoginMs`
/// (the old O3 replace-in-place order is gone — the list is
/// recency-ordered on every write, like Android's). Blank
/// names never save.
func upsertLoginProfile(_ profiles: [LoginProfile], _ profile: LoginProfile) -> [LoginProfile] {
    guard !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return profiles }
    let id = profile.normalizedIdentity()
    return (profiles.filter { $0.normalizedIdentity() != id } + [profile])
        .sorted { $0.lastLoginMs > $1.lastLoginMs }
}

/// Remove the saved login profile with this normalized
/// identity (Android `Prefs.removeSavedAccount`): the match is
/// case-insensitive on grid key + name, like the upsert.
func removeLoginProfile(_ profiles: [LoginProfile], name: String, gridKey: String) -> [LoginProfile] {
    let id = LoginProfile(name: name, gridKey: gridKey).normalizedIdentity()
    return profiles.filter { $0.normalizedIdentity() != id }
}

/// The saved-profiles store: one JSON array in UserDefaults
/// (the MacroPreferences pattern). No password or token ever
/// lives here — profiles carry names, grids and starts only.
/// Mirror cycle 341 (Android a60b1d1c): the list is stored
/// most-recent-first and capped at 16 (`take(16)` in
/// `upsertSavedAccount`) — the old 64 cap is gone. Both entry
/// points take an injectable UserDefaults (default `.standard`)
/// so the tests can use an isolated suite; production call
/// sites are unchanged.
enum LoginProfileStore {
    static let defaultsKey = "linkpoint.loginProfiles"
    static let maxProfiles = 16

    /// Load the stored profiles, or none when nothing was ever
    /// stored. Fail-open (V-O3-5): a corrupt blob loads as no
    /// profiles, a blank name drops its entry, an unknown grid
    /// key loads as Agni, an unparsable start loads as `last`
    /// — never a throw, never a crash on a hand-edited store.
    static func load(from defaults: UserDefaults = .standard) -> [LoginProfile] {
        guard
            let data = defaults.data(forKey: defaultsKey),
            let stored = try? JSONDecoder().decode([LoginProfile].self, from: data)
        else {
            return []
        }
        var didMigrate = false
        let loaded = stored
            .filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { raw -> LoginProfile in
                let sanitized = LoginProfile.sanitized(
                    name: raw.name,
                    gridKey: raw.gridKey,
                    customUrl: raw.customUrl,
                    customGridLabel: raw.customGridLabel,
                    start: raw.start,
                    lastLoginMs: raw.lastLoginMs
                )
                let migrated = CustomGridStore.migrateLegacyCustomProfile(sanitized, in: defaults)
                if migrated != sanitized {
                    didMigrate = true
                }
                return migrated
            }
            .sorted { $0.lastLoginMs > $1.lastLoginMs }
            .prefix(maxProfiles)
            .map { $0 }
        if didMigrate {
            save(loaded, to: defaults)
        }
        return loaded
    }

    /// Store these profiles (most-recent-first, clamped to the
    /// 16-profile cap).
    static func save(_ profiles: [LoginProfile], to defaults: UserDefaults = .standard) {
        let capped = Array(profiles.sorted { $0.lastLoginMs > $1.lastLoginMs }.prefix(maxProfiles))
        guard let data = try? JSONEncoder().encode(capped) else { return }
        defaults.set(data, forKey: defaultsKey)
    }
}

/// Pure-Swift custom OpenSim grid descriptor shared between `SessionBridge`
/// and `LinkpointCore` unit tests so custom grid URLs and labels resolve
/// accurately without falling back to Agni.
struct ResolvedCustomGrid: Equatable {
    let key: String
    let label: String
    let loginUrl: String
}

enum CustomGridResolver {
    static let customGridKey = "custom"

    /// Resolves a custom OpenSim grid when `customUrl` is non-empty,
    /// preserving an explicit label or deriving a readable label from the URL host.
    /// Returns `nil` when `customUrl` is blank so callers can fail open.
    static func resolveCustomGrid(
        customUrl: String,
        customLabel: String = ""
    ) -> ResolvedCustomGrid? {
        let trimmedUrl = customUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUrl.isEmpty else { return nil }
        let trimmedLabel = customLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLabel: String
        if !trimmedLabel.isEmpty {
            resolvedLabel = trimmedLabel
        } else if let host = URL(string: trimmedUrl)?.host, !host.isEmpty {
            resolvedLabel = host
        } else {
            resolvedLabel = trimmedUrl
        }
        return ResolvedCustomGrid(
            key: customGridKey,
            label: resolvedLabel,
            loginUrl: trimmedUrl
        )
    }
}

/// Pure login-button gating rules and inline status copy shared between
/// `LoginView` and unit tests.
enum LoginGatingPolicy {
    static func canSubmit(
        working: Bool,
        name: String,
        password: String,
        tosAccepted: Bool,
        gridKey: String = "agni",
        origin: LocalSimulatorAutoStartPolicy.GridOrigin = .builtIn
    ) -> Bool {
        LocalSimulatorAutoStartPolicy.canSubmit(
            isWorking: working,
            avatarName: name,
            password: password,
            tosAccepted: tosAccepted,
            gridKey: gridKey,
            origin: origin
        )
    }

    static func canSubmit(_ input: LoginFormValidator.Input) -> Bool {
        LoginFormValidator.canSubmit(input)
    }

    /// Returns an explicit inline explanation when `Log in` is disabled,
    /// including invalid custom start locations enforced by
    /// `LoginFormValidator.blockingReason(for:)`, or `nil` when submission
    /// is enabled or already in flight.
    static func disabledReason(for input: LoginFormValidator.Input) -> String? {
        if let baseReason = disabledReason(
            working: input.isWorking,
            name: input.avatarName,
            password: input.password,
            tosAccepted: input.tosAccepted,
            gridKey: input.gridKey,
            origin: input.gridOrigin
        ) {
            return baseReason
        }
        switch LoginFormValidator.blockingReason(for: input) {
        case .invalidCustomStart:
            return "Enter a valid custom start region or SLurl, or choose Last Location or Home to log in."
        case .unrecognizedCustomStartGrid(let host):
            return "Add \(host) as a custom grid or choose Last Location or Home to log in."
        case .mismatchedCustomStartGrid(let host):
            return "Switch to the grid matching \(host) or choose Last Location or Home to log in."
        default:
            return nil
        }
    }

    /// Returns an explicit inline explanation when `Log in` is disabled,
    /// or `nil` when submission is enabled or already in flight.
    static func disabledReason(
        working: Bool,
        name: String,
        password: String,
        tosAccepted: Bool,
        gridKey: String = "agni",
        origin: LocalSimulatorAutoStartPolicy.GridOrigin = .builtIn
    ) -> String? {
        if working { return nil }
        let nameBlank = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let passwordMissing = !LocalSimulatorAutoStartPolicy.isPasswordOptional(
            gridKey: gridKey,
            origin: origin
        ) && password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let tosSatisfied = !LocalSimulatorAutoStartPolicy.requiresTermsAcceptance(
            gridKey: gridKey,
            origin: origin
        ) || tosAccepted
        switch (nameBlank, passwordMissing, tosSatisfied) {
        case (true, true, false):
            return "Enter your avatar name and password, and accept the Terms of Service to log in."
        case (true, true, true):
            return "Enter your avatar name and password to log in."
        case (true, false, false):
            return "Enter your avatar name and accept the Terms of Service to log in."
        case (false, true, false):
            return "Enter your password and accept the Terms of Service to log in."
        case (true, false, true):
            return "Enter your avatar name to log in."
        case (false, true, true):
            return "Enter your password to log in."
        case (false, false, false):
            return "Accept the Terms of Service above to enable Log in."
        case (false, false, true):
            return nil
        }
    }

    /// VoiceOver polite status announcement when Terms of Service
    /// acceptance changes on the login screen.
    static func tosAnnouncement(accepted: Bool, gridLabel: String) -> String {
        if accepted {
            return "Terms of Service accepted for \(gridLabel)."
        }
        return "Terms of Service required for \(gridLabel). Log in is disabled until you agree."
    }
}

/// Pure-Swift phase projection of `SessionBridge`'s `LoginState`
/// so login retry eligibility and MFA token gating can be verified
/// inside `LinkpointCore` without `UIKit` or `linkpoint_base`.
enum LoginAttemptPhase: Equatable {
    case idle
    case working
    case needsMfa
    case failed
    case connected
}

/// Whether `SessionBridge.login` may start a new login request.
/// Allows initial login (`.idle`), retries after failure (`.failed`),
/// and MFA code submission (`.needsMfa`) only when no live session
/// exists; blocks `.working` and `.connected` so concurrent or
/// duplicate logins cannot overlap.
func canAttemptLogin(phase: LoginAttemptPhase, hasActiveSession: Bool) -> Bool {
    guard !hasActiveSession else { return false }
    switch phase {
    case .idle, .failed, .needsMfa:
        return true
    case .working, .connected:
        return false
    }
}

/// Returns the sanitized MFA token to include in a login request
/// during eligible login phases (`.idle`, `.failed`, `.needsMfa`),
/// allowing pre-entered tokens while suppressing tokens during
/// `.working` and `.connected` phases.
func effectiveLoginMfaToken(phase: LoginAttemptPhase, mfaToken: String) -> String {
    switch phase {
    case .idle, .failed, .needsMfa:
        return MfaHardeningPolicy.sanitizeMfaToken(mfaToken)
    case .working, .connected:
        return ""
    }
}

// MARK: - Login failure labels (mirror cycle 814, session 1637)

/// Localized login-failure copy mirroring Android 5c6bde22
/// (login_failed_* x11), adapted to the dotted catalog
/// convention as shell.login.failed_*. Live iOS surfaces:
/// the ToS-only disabled reason in LoginView, the blank
/// custom-grid save (invalid input), and a blank core login
/// failure (could-not-connect / unknown error). A non-blank
/// server failure message still shows verbatim — wrapping it
/// in could-not-connect would mislabel auth failures.
/// Android 11bfb72d login_local_region_* landed session
/// 1641 (background-start + start-timeout; foreground-
/// service failure has no iOS equivalent). Android
/// defects not
/// copied: blank grid label dangling possessive (degrades to
/// check-details), blank detail trailing colon (unknown
/// error fills the slot), whitespace detail kept raw.
public struct LoginFailureLabels: Equatable, Sendable {
    public var checkDetails: String
    /// Template containing one %1$@ for the failure detail.
    public var couldNotConnect: String
    /// Template containing one %1$@ for the grid label.
    public var tosRequired: String
    public var unknownError: String

    public static let english = LoginFailureLabels(
        checkDetails: "Check the details you entered",
        couldNotConnect: "Could not connect: %1$@",
        tosRequired:
            "Please read and accept %1$@\u{2019}s Terms of "
            + "Service on the login screen before logging in.",
        unknownError: "Unknown error"
    )

    /// Resolve every label in `locale` from the catalog.
    public static func localized(
        in locale: Locale
    ) -> LoginFailureLabels {
        LoginFailureLabels(
            checkDetails: L10n.Shell.Login
                .failedCheckDetails.localized(in: locale),
            couldNotConnect: L10n.Shell.Login
                .failedCouldNotConnect.localized(in: locale),
            tosRequired: L10n.Shell.Login
                .failedTosRequired.localized(in: locale),
            unknownError: L10n.Shell.Login
                .failedUnknownError.localized(in: locale)
        )
    }

    /// ToS gate: blank grid label degrades to check-details
    /// rather than rendering a dangling possessive.
    public func tosRequiredMessage(gridLabel: String) -> String {
        let label = gridLabel.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !label.isEmpty else {
            return Self.plain(
                checkDetails,
                fallback: Self.english.checkDetails
            )
        }
        return Self.interpolate(
            Self.plain(
                tosRequired,
                fallback: Self.english.tosRequired
            ),
            label
        )
    }

    /// Invalid-input fallback; a real message wins verbatim.
    public func invalidInputMessage(detail: String?) -> String {
        if let detail,
            !detail.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty
        {
            return detail
        }
        return Self.plain(
            checkDetails,
            fallback: Self.english.checkDetails
        )
    }

    /// Connection failure: blank detail fills unknown error.
    public func connectionErrorMessage(detail: String?) -> String {
        let trimmed = detail?.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let filled = (trimmed?.isEmpty == false)
            ? trimmed!
            : Self.plain(
                unknownError,
                fallback: Self.english.unknownError
            )
        return Self.interpolate(
            Self.plain(
                couldNotConnect,
                fallback: Self.english.couldNotConnect
            ),
            filled
        )
    }

    /// Blank or raw-key catalog values degrade to English.
    private static func plain(
        _ value: String,
        fallback: String
    ) -> String {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty
            || trimmed.hasPrefix("shell.login.failed_")
            || trimmed.hasPrefix("login_failed_")
        {
            return fallback
        }
        return value
    }

    private static func interpolate(
        _ template: String,
        _ value: String
    ) -> String {
        for token in ["%1$@", "%@"] {
            if let range = template.range(of: token) {
                return template.replacingCharacters(
                    in: range,
                    with: value
                )
            }
        }
        return template
    }
}
