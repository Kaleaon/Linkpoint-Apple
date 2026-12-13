// Mirror cycle 543 (iOS): Android PR #363 (merge bbf7a101,
// head 0abf714d, base bfc2a50d, 4f +148/-10) "Enable
// passwordless local simulator auto-start", translated to
// iOS parameters: touch, single-window phone/tablet, safe
// areas owned by the shell, strict scene lifecycle (no
// foreground service — hosting lives only while the app is
// active, cycle 180 / BF-180-2). Never a copy of the
// Android/macOS shell code.
//
// Android delta: password entry is optional whenever the
// On-device Local Region (Grid.LOCAL) is selected, in every
// LocalGridStatus (Stopped/Starting/Hosting/Failed) —
// LoginMfaUiLogic.isPasswordOptional(gridKey) replaces the
// old Hosting-only gate for the submit blocker and the
// disconnect reconnect action, and the field label becomes
// "Password (optional)". ViewerHost.login resolves the live
// login URL + activeSecret AFTER ensureLocalGridReady
// returns Hosting (resolveLocalLoginTarget; entered password
// is the fallback when activeSecret() is null, so LAN invite
// codes still work), retains no secret for local logins, and
// neither saves nor clears a saved password for them.
// External grids keep password, ToS, and persistence rules.
//
// Credited prior iOS work, not duplicated: LocalRegion /
// LocalRegionStatus / LocalRegionSettings (cycle 180, PR
// #23 local simulator rules + Keychain invite code),
// LoginFormValidator (login gating shape), TosAcceptance
// (per-grid ToS), SimulatorConnectionGatePolicy (cycle 542
// scene-lifecycle gating). Code search: passwordOptional /
// resolveLocalLogin / Password (optional) total 0 — genuine
// gap. UNVERIFIED-ON-APPLE (no Xcode); Appetize owed
// (G-543-2). Live wiring is G-543-1.

import Foundation

enum LocalSimulatorAutoStartPolicy {
    /// Whether the selected grid is the built-in on-device
    /// local region. Android trusts the key string alone
    /// (`gridKey == Grid.LOCAL.key`); iOS also requires the
    /// built-in origin, so a custom grid that happens to
    /// carry the key "local" never inherits passwordless
    /// login or the ToS exemption. The legacy "mock" key is
    /// NOT optional here — SessionBridge migrates it to
    /// `LocalRegion.gridKey` before the form reads it.
    enum GridOrigin: Equatable {
        case builtIn
        case custom
    }

    static func isLocalGrid(gridKey: String, origin: GridOrigin) -> Bool {
        origin == .builtIn && gridKey == LocalRegion.gridKey
    }

    /// Android `LoginMfaUiLogic.isPasswordOptional`: true
    /// for the local grid in EVERY hosting status — the
    /// whole point of PR #363 is that a Stopped or Failed
    /// simulator no longer forces a password the user does
    /// not have; tapping Log in starts it. Status is
    /// therefore deliberately not an input.
    static func isPasswordOptional(gridKey: String, origin: GridOrigin) -> Bool {
        isLocalGrid(gridKey: gridKey, origin: origin)
    }

    /// Android `LoginMfaUiLogic.requiresTermsAcceptance`:
    /// the local region is the user's own device, so no
    /// grid ToS gate applies; every external grid keeps it.
    static func requiresTermsAcceptance(gridKey: String, origin: GridOrigin) -> Bool {
        !isLocalGrid(gridKey: gridKey, origin: origin)
    }

    // MARK: - Submit gating

    enum SubmitBlocker: Equatable {
        case working
        case emptyAvatarName
        case emptyPassword
        case tosNotAccepted
    }

    /// First reason submission is blocked, or nil. Order
    /// matches LoginFormValidator (working, name, password,
    /// ToS) so the shell's disabled reason never jumps
    /// around when the grid changes; the local grid simply
    /// drops the password and ToS blockers. A whitespace-
    /// only password counts as empty on external grids
    /// (Android's isNotEmpty lets " " through to a doomed
    /// login; not copied). For the local grid a typed
    /// password is kept verbatim — it may be a LAN invite
    /// code, and trimming could corrupt it.
    static func submitBlocker(
        isWorking: Bool,
        avatarName: String,
        password: String,
        tosAccepted: Bool,
        gridKey: String,
        origin: GridOrigin
    ) -> SubmitBlocker? {
        if isWorking { return .working }
        if avatarName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .emptyAvatarName
        }
        let local = isLocalGrid(gridKey: gridKey, origin: origin)
        if !local
            && password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .emptyPassword
        }
        if !local && !tosAccepted { return .tosNotAccepted }
        return nil
    }

    static func canSubmit(
        isWorking: Bool,
        avatarName: String,
        password: String,
        tosAccepted: Bool,
        gridKey: String,
        origin: GridOrigin
    ) -> Bool {
        submitBlocker(
            isWorking: isWorking, avatarName: avatarName,
            password: password, tosAccepted: tosAccepted,
            gridKey: gridKey, origin: origin
        ) == nil
    }

    /// Disconnect-banner reconnect (Android's canReconnect):
    /// same password/ToS exemptions as submit, so a local
    /// session that dropped can re-enter passwordlessly and
    /// re-start the simulator if it also stopped.
    static func canReconnect(
        isWorking: Bool,
        avatarName: String,
        password: String,
        tosAccepted: Bool,
        gridKey: String,
        origin: GridOrigin
    ) -> Bool {
        canSubmit(
            isWorking: isWorking, avatarName: avatarName,
            password: password, tosAccepted: tosAccepted,
            gridKey: gridKey, origin: origin
        )
    }

    // MARK: - Auto-start plan (iOS lifecycle translation)

    /// Scene activity as the shell reports it. Android can
    /// start its foreground service from a backgrounded
    /// login attempt; iOS cannot host while backgrounded
    /// (cycle 180), so auto-start defers to foreground
    /// instead of starting a listener the OS will kill.
    enum SceneActivity: Equatable {
        case active
        case inactive
        case background
    }

    enum AutoStartPlan: Equatable {
        /// External grid: no local simulator involved.
        case notLocal
        /// Stopped/Failed + foreground: start, await
        /// Hosting, then resolve the target (PR #363's
        /// single-tap flow; Failed retries the start).
        case startThenResolve
        /// Starting + foreground: await the in-flight
        /// start; never start a second simulator.
        case awaitExistingStart
        /// Already Hosting: resolve immediately.
        case resolveImmediately
        /// Local grid but scene not active: hold the login
        /// until foreground; do not start, do not resolve
        /// against a possibly-dead listener.
        case deferUntilForeground
    }

    static func autoStartPlan(
        gridKey: String,
        origin: GridOrigin,
        status: LocalRegionStatus,
        scene: SceneActivity
    ) -> AutoStartPlan {
        guard isLocalGrid(gridKey: gridKey, origin: origin) else {
            return .notLocal
        }
        guard scene == .active else { return .deferUntilForeground }
        switch status {
        case .stopped, .failed:
            return .startThenResolve
        case .starting:
            return .awaitExistingStart
        case .hosting:
            return .resolveImmediately
        }
    }

    // MARK: - Post-start target resolution

    /// The resolved login target. `password` is a secret:
    /// it is never persisted, logged, or described — the
    /// redacted description below is the only printable
    /// form (Android's data class prints it in toString;
    /// not copied).
    struct ResolvedTarget: Equatable, CustomStringConvertible {
        let loginURL: String
        let password: String
        /// True when the password came from the runtime's
        /// active secret rather than the form field.
        let usedActiveSecret: Bool

        var description: String {
            "ResolvedTarget(loginURL: \(loginURL), password: <redacted>, "
                + "usedActiveSecret: \(usedActiveSecret))"
        }
    }

    enum Resolution: Equatable {
        case resolved(ResolvedTarget)
        /// Local grid, but the simulator is not Hosting
        /// yet. Android's resolveLocalLoginTarget silently
        /// returns the original grid + entered password in
        /// this case, which would send a blank/invite
        /// password to the stale preset URL; iOS refuses
        /// with a typed outcome so the caller awaits or
        /// restarts instead.
        case notHosting(status: LocalRegionStatus)
        /// Hosting, but the advertised login URL is not a
        /// loopback/private-LAN http URL. The entered
        /// password (possibly a LAN invite code) must never
        /// be sent to an arbitrary host.
        case untrustedLoginURL(String)
    }

    /// Android `resolveLocalLoginTarget`, called AFTER the
    /// auto-start completes: external grids pass through
    /// untouched even if a Hosting status and secret are
    /// supplied; local + Hosting takes the live login URL
    /// and the active secret, falling back to the entered
    /// password when the secret is nil — or empty, which
    /// Android's `?:` lets override a typed invite code
    /// (not copied).
    static func resolveTarget(
        gridKey: String,
        origin: GridOrigin,
        presetLoginURL: String,
        enteredPassword: String,
        readyStatus: LocalRegionStatus?,
        activeSecret: String?
    ) -> Resolution {
        guard isLocalGrid(gridKey: gridKey, origin: origin) else {
            return .resolved(ResolvedTarget(
                loginURL: presetLoginURL, password: enteredPassword,
                usedActiveSecret: false
            ))
        }
        guard let status = readyStatus,
              case .hosting(let loginURL, _, _) = status else {
            return .notHosting(status: readyStatus ?? .stopped)
        }
        guard isTrustedLocalLoginURL(loginURL) else {
            return .untrustedLoginURL(loginURL)
        }
        if let secret = activeSecret, !secret.isEmpty {
            return .resolved(ResolvedTarget(
                loginURL: loginURL, password: secret,
                usedActiveSecret: true
            ))
        }
        return .resolved(ResolvedTarget(
            loginURL: loginURL, password: enteredPassword,
            usedActiveSecret: false
        ))
    }

    /// http only, host loopback or private LAN with valid
    /// octets. LocalRegion.isPrivateLanAddress alone
    /// accepts out-of-range octets ("10.0.0.999"); the
    /// range check here closes that before delegating.
    static func isTrustedLocalLoginURL(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString),
              url.scheme == "http",
              let host = url.host, !host.isEmpty else {
            return false
        }
        if host == "127.0.0.1" || host == "localhost" { return true }
        let parts = host.split(separator: ".")
        guard parts.count == 4,
              parts.allSatisfy({ part in
                  !part.isEmpty
                      && part.allSatisfy { $0.isNumber }
                      && Int(part).map { (0 ... 255).contains($0) } == true
              }) else {
            return false
        }
        return LocalRegion.isPrivateLanAddress(host)
    }

    // MARK: - Credential retention / persistence plan

    enum PersistenceAction: Equatable {
        case saveEnteredPassword
        case clearSavedPassword
        /// Local grid: neither save nor clear (Android
        /// PR #363). A previously saved LAN invite code
        /// survives; the generated active secret is never
        /// written anywhere.
        case leaveSavedPasswordUntouched
    }

    struct CredentialPlan: Equatable {
        /// What the session retains for reconnect: always
        /// empty for the local grid (the runtime secret is
        /// re-resolved per login, never retained), the
        /// entered password for external grids.
        let retainedSecret: String
        let persistence: PersistenceAction
        /// The Save-password toggle is a no-op for the
        /// local grid; the shell disables it with a hint
        /// rather than silently ignoring it (Android leaves
        /// it enabled and inert; not copied).
        let savePasswordToggleEnabled: Bool
    }

    static func credentialPlan(
        gridKey: String,
        origin: GridOrigin,
        enteredPassword: String,
        savePassword: Bool,
        remember: Bool
    ) -> CredentialPlan {
        if isLocalGrid(gridKey: gridKey, origin: origin) {
            return CredentialPlan(
                retainedSecret: "",
                persistence: .leaveSavedPasswordUntouched,
                savePasswordToggleEnabled: false
            )
        }
        return CredentialPlan(
            retainedSecret: enteredPassword,
            persistence: (savePassword && remember)
                ? .saveEnteredPassword : .clearSavedPassword,
            savePasswordToggleEnabled: true
        )
    }

    // MARK: - Field presentation contract

    /// Localization keys for the password field. The shell
    /// renders these in the single-column, safe-area-aware
    /// login form; the field keeps its 44pt touch frame in
    /// both states (only the label/hint change), and
    /// VoiceOver reads the hint so passwordless entry is
    /// discoverable without sight of the label.
    static func passwordLabelKey(gridKey: String, origin: GridOrigin) -> String {
        isPasswordOptional(gridKey: gridKey, origin: origin)
            ? "login.password_optional" : "login.password"
    }

    static func passwordHintKey(gridKey: String, origin: GridOrigin) -> String? {
        isPasswordOptional(gridKey: gridKey, origin: origin)
            ? "login.password_optional_hint" : nil
    }
}
