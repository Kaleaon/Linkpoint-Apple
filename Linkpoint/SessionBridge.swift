// Linkpoint for iOS — session bridge to linkpoint-base.
//
// The bridge is the only file that talks to the base framework. It
// owns the login state machine (idle → working → connected, with
// needs-MFA and failed branches), the persisted login preferences,
// the install device id, and the MFA hash — mirroring Android's
// ViewerHost.login/logout shape (Linkpoint-Android
// ViewerHost.kt:66-100) in iOS parameters.
//
// BASE API SURFACE WIRED AGAINST (linkpoint-base, read-only;
// base-seed at local HEAD ab373ee, U-58 in flight — NOT modified):
// - app.linkpoint.core.login.Grid(key:label:loginUrl:) — constructed
//   directly here with the exact values from Login.kt's companion
//   (AGNI / ADITI / OSGRID / KITELY); the local-OpenSim entry is the
//   DEBUG-only grid the Android MOCK grid mirrors, pointed at the
//   host loopback the iOS Simulator shares with the Mac.
// - LoginRequest(grid:username:password:start:mfaToken:mfaHash:
//   deviceId:platformVersion:platform:) — `platform` is passed as
//   "iOS" and `platformVersion` as "iOS <systemVersion>".
//   Login.kt's KDoc is explicit: the "Android" default must NOT be
//   carried to Apple targets verbatim.
// - LoginClient.login(http:req:) — suspend; the raw password is
//   passed through and hashed inside the base (buildParams), which
//   truncates to 16 characters ONLY for Linden login servers
//   (LibreMetaverse parity, cross-proved live against the local
//   OpenSim Nov 28, 2026). The shell never hashes, never stores the
//   password.
// - LoginFailure(reason:code:mfaRequired:message:gridMessage:) —
//   `mfaRequired` drives the authenticator-code branch; `code` is
//   one of bad_credentials / already_logged_in / terms /
//   update_required / critical_message / account_disabled /
//   mfa_required / mfa_failed / login_failed.
// - LoginResult — agentId, sessionId, secureSessionId, circuitCode,
//   simIp, simPort, seedCapability, firstName, lastName, regionX/Y,
//   message, buddies, inventoryRootId, mfaHash, firstLogin (U-56).
// - ViewerSession(http:scope:) then connect(LoginResult) (suspend,
//   requires DISCONNECTED) and logout() (suspend, no-op when
//   DISCONNECTED). ConnectionState: DISCONNECTED / CONNECTING /
//   CONNECTED / LOGGING_OUT (Models.kt:99).
// - createHttp() — the Apple actual is NSURLSession-backed
//   (appleMain HttpNSURLSession.kt:140); ephemeral session, no
//   cookies, no background sessions.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): Kotlin suspend functions are exported to
// Swift as methods taking a completion handler; data-class
// constructors lose their default arguments, so every parameter is
// passed explicitly above. Unit-returning suspend functions
// (connect, logout) export a completion handler carrying only the
// error — no result parameter. The framework module name below follows
// the KMP default from the base's rootProject.name
// ("linkpoint-base" → linkpoint_base); if the base sets an explicit
// binaries.framework baseName, this import changes to match. The
// LoginFailure cast in the completion handler is the one error
// passthrough to pin against the built framework. None of this has
// been compiled here — there is no Xcode on this VM.
//
// iOS parameters honoured:
// - Touch-first: no keyboard/mouse assumptions anywhere; the view
//   layer (LoginView) carries the touch targets.
// - Credentials: the password is never stored. The install device id
//   (hashed into id0/mac by the base, never sent raw) and the MFA
//   hash live in the Keychain (default access group — no custom
//   entitlements needed for v1). The remembered name, grid key and
//   start location live in UserDefaults.
// - Lifecycle: scenePhase changes are observed; the session is not
//   torn down on backgrounding (no UIBackgroundModes declared —
//   see LinkpointApp.swift).

import Foundation
import Security
import SwiftUI

// TODO(first-Xcode-build): confirm the framework module name
// against the linkpoint-base XCFramework produced from
// iosArm64 / iosSimulatorArm64. Default KMP naming from
// rootProject.name "linkpoint-base" gives linkpoint_base.
import linkpoint_base

/// The login state machine, mirroring Android's LoginUi
/// (Idle / Working / NeedsMfa / Failed) plus the connected state.
enum LoginState {
    case idle
    case working
    case needsMfa(message: String)
    case failed(message: String)
    case connected(ConnectedSession)
}

/// What the connected screen needs from a LoginResult. The full
/// result (circuit, seed capability, inventory skeleton) stays with
/// the ViewerSession inside the bridge.
struct ConnectedSession {
    let agentId: String
    let sessionId: String
    let displayName: String
    let regionName: String?
}

@MainActor
final class SessionBridge: ObservableObject {
    @Published private(set) var state: LoginState = .idle
    @Published private(set) var lastGridKey: String
    @Published private(set) var rememberedName: String
    @Published private(set) var rememberName: Bool
    @Published private(set) var startLocation: String

    private var session: ViewerSession?
    private let http = createHttp()

    /// Preference keys. Internal (not private) so LoginView can
    /// seed its fields from the same stored values without owning
    /// a second SessionBridge instance.
    enum Prefs {
        static let gridKey = "linkpoint.gridKey"
        static let rememberedName = "linkpoint.rememberedName"
        static let rememberName = "linkpoint.rememberName"
        static let startLocation = "linkpoint.startLocation"
    }

    init() {
        let defaults = UserDefaults.standard
        self.lastGridKey = defaults.string(forKey: Prefs.gridKey) ?? "agni"
        self.rememberedName = defaults.string(forKey: Prefs.rememberedName) ?? ""
        self.rememberName = defaults.bool(forKey: Prefs.rememberName)
        self.startLocation = defaults.string(forKey: Prefs.startLocation) ?? "last"
    }

    // MARK: - Grids

    /// The grids the login screen offers. Values are verbatim from
    /// Login.kt's Grid companion (AGNI / ADITI / OSGRID / KITELY).
    /// The local-OpenSim entry is DEBUG-only, mirroring Android's
    /// MOCK grid gating: the iOS Simulator shares the Mac's
    /// loopback, so 127.0.0.1:9000 reaches the host OpenSim; on a
    /// physical device it would not, which is why it never ships.
    static var grids: [Grid] {
        var all = [
            Grid(key: "agni", label: "Second Life (Main Grid - Agni)", loginUrl: "https://login.agni.lindenlab.com/cgi-bin/login.cgi"),
            Grid(key: "aditi", label: "Second Life Beta (Aditi)", loginUrl: "https://login.aditi.lindenlab.com/cgi-bin/login.cgi"),
            Grid(key: "osgrid", label: "OSgrid (OpenSim)", loginUrl: "http://login.osgrid.org/"),
            Grid(key: "kitely", label: "Kitely (OpenSim)", loginUrl: "http://login.kitely.com/"),
        ]
#if DEBUG
        all.append(Grid(key: "opensim-local", label: "Local OpenSim (development)", loginUrl: "http://127.0.0.1:9000/"))
#endif
        return all
    }

    static func grid(forKey key: String) -> Grid {
        grids.first { $0.key == key } ?? grids[0]
    }

    // MARK: - Login / logout

    /// Mirrors ViewerHost.login: guard against a double login, build
    /// the request, run LoginClient.login, then start the session
    /// with the result. The MFA branch re-presents the login screen
    /// with the authenticator-code field (see LoginView).
    func login(grid: Grid, name: String, password: String, start: String, mfaToken: String) {
        guard case .idle = state, session == nil else { return }
        state = .working
        let request = LoginRequest(
            grid: grid,
            username: name,
            password: password,
            start: start,
            mfaToken: mfaToken,
            mfaHash: mfaHash(gridKey: grid.key, name: name),
            deviceId: deviceId,
            platformVersion: "iOS \(UIDevice.current.systemVersion)",
            platform: "iOS"
        )
        LoginClient.shared.login(http: http, req: request) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                if let result {
                    self.finishLogin(grid: grid, name: name, start: start, result: result)
                } else if let failure = error as? LoginFailure {
                    // TODO(first-Xcode-build): pin the LoginFailure
                    // passthrough against the built framework — see
                    // the header comment. Fallback below covers a
                    // wrapped NSError.
                    self.state = failure.mfaRequired
                        ? .needsMfa(message: failure.message)
                        : .failed(message: failure.message)
                } else if let error {
                    self.state = .failed(message: "Could not connect: \(error.localizedDescription)")
                } else {
                    self.state = .failed(message: "Login failed")
                }
            }
        }
    }

    private func finishLogin(grid: Grid, name: String, start: String, result: LoginResult) {
        if let hash = result.mfaHash, rememberName {
            saveMfaHash(hash, gridKey: grid.key, name: name)
        }
        let defaults = UserDefaults.standard
        defaults.set(grid.key, forKey: Prefs.gridKey)
        defaults.set(rememberName, forKey: Prefs.rememberName)
        defaults.set(start, forKey: Prefs.startLocation)
        defaults.set(rememberName ? name : "", forKey: Prefs.rememberedName)
        self.lastGridKey = grid.key
        self.rememberedName = rememberName ? name : ""
        self.startLocation = start

        let session = ViewerSession(http: http, scope: MainScope())
        self.session = session
        // connect/logout return Unit, so their exported completion
        // handlers carry only the error (no result parameter).
        session.connect(result: result) { [weak self] error in
            guard let self else { return }
            Task { @MainActor in
                if let error {
                    self.session = nil
                    self.state = .failed(message: "Could not connect: \(error.localizedDescription)")
                } else {
                    self.state = .connected(ConnectedSession(
                        agentId: result.agentId,
                        sessionId: result.sessionId,
                        displayName: result.fullName,
                        regionName: nil
                    ))
                }
            }
        }
    }

    /// Mirrors ViewerHost.logout: session.logout() then back to idle.
    func logout() {
        guard let session else {
            state = .idle
            return
        }
        state = .working
        session.logout { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.session = nil
                self.state = .idle
            }
        }
    }

    // MARK: - Lifecycle

    /// Called from LinkpointApp on every scenePhase change. v1 does
    /// not tear the session down on backgrounding and declares no
    /// background modes: iOS may suspend the app, and on return the
    /// bridge re-reads state. If the session died while suspended,
    /// the next foregrounding surfaces the login screen again.
    /// Background UDP keepalive is an open follow-up, not assumed.
    func scenePhaseChanged(_ phase: ScenePhase) {
        // No-op in this milestone beyond the documented contract
        // above; the hook exists so the lifecycle decision has one
        // home when the world view lands.
        _ = phase
    }

    // MARK: - Device id (Keychain)

    /// A random id kept on this install; the base hashes it into the
    /// id0 / mac login fields and never sends it raw (Login.kt).
    /// Keychain, not UserDefaults: it must survive app updates and
    /// must not be trivially readable alongside the preferences.
    private var deviceId: String {
        if let existing = keychainRead(service: "linkpoint.device-id", account: "device") {
            return existing
        }
        let fresh = UUID().uuidString
        keychainWrite(fresh, service: "linkpoint.device-id", account: "device")
        return fresh
    }

    // MARK: - MFA hash (Keychain)

    private func mfaHash(gridKey: String, name: String) -> String {
        keychainRead(service: "linkpoint.mfa-hash", account: "\(gridKey):\(name)") ?? ""
    }

    private func saveMfaHash(_ hash: String, gridKey: String, name: String) {
        keychainWrite(hash, service: "linkpoint.mfa-hash", account: "\(gridKey):\(name)")
    }

    // MARK: - Keychain helpers (default access group)

    private func keychainRead(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        return value
    }

    private func keychainWrite(_ value: String, service: String, account: String) {
        guard let data = value.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess {
            SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        } else {
            var attributes = query
            attributes[kSecValueData as String] = data
            SecItemAdd(attributes as CFDictionary, nil)
        }
    }
}
