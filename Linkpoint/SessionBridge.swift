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
// - U-58 animesh (base-seed local HEAD 9942442, remote 2fe32317,
//   LANDED — see docs/ANIMESH-IOS.md for the full table):
//   ViewerSession.animesh (AnimeshStore), animeshSettings
//   (StateFlow), setAnimeshSettings, requestAnimeshRig,
//   animeshPose / animeshBounds, complexityFor /
//   controlAvatarComplexityFor, renderDecisionFor. The detection
//   rule is the linkset root's 0x70 extended-mesh flag (single LE
//   U32); attached animesh roots cost as control avatars (ARC
//   +1250 base term + 1000 surcharge, goldens 2770) and the U-57
//   only-myself filter exempts them. The shell-side remainder
//   (control-avatar draw, bounds culling, settings enforcement,
//   animesh UI, U-57 warning bar's animesh line) is the next chunk.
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

/// One known animesh root as the SwiftUI layer sees it (U-58): the
/// control avatar's identity is the root's full id as a string, plus
/// the linkset root's local id and whether its rig fetch has settled.
/// The base `AnimeshObject` stays behind the bridge; the renderer
/// chunk consumes this shape and never touches `Uuid` directly.
struct AnimeshControlAvatar: Identifiable {
    /// The animesh root's full id (canonical UUID string).
    let id: String
    /// The linkset root's local id in this region.
    let rootLocalId: Int64
    /// True once the rig fetch has settled (with or without a
    /// binding) — the shell must not ask for the rig again.
    let rigResolved: Bool
}

@MainActor
final class SessionBridge: ObservableObject {
    @Published private(set) var state: LoginState = .idle
    @Published private(set) var lastGridKey: String
    @Published private(set) var rememberedName: String
    @Published private(set) var rememberName: Bool
    @Published private(set) var startLocation: String
    /// The animesh preferences for the logged-in account (U-58):
    /// viewer defaults until a session loads the account's stored
    /// values. The settings UI that edits these is a later chunk.
    @Published private(set) var animeshPreferences: AnimeshPreferences = .default

    private var session: ViewerSession?
    private let http = createHttp()
    /// Wall-clock time the current ViewerSession was constructed
    /// (U-58): the core's animation clock (`animationNow()`) is
    /// private and starts at session construction, so the shell
    /// approximates "now" as the interval since this timestamp.
    /// See `animationNow` — the offset is a first-Xcode-build pin,
    /// and the honest fix is a public core clock accessor.
    private var sessionCreatedAt: Date?
    /// The account the stored animesh preferences belong to, so an
    /// edit while connected persists under the right key.
    private var animeshAccount: (gridKey: String, name: String)?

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

        // Capture the construction time BEFORE the session exists:
        // the core animation clock starts at ViewerSession init.
        let createdAt = Date()
        let session = ViewerSession(http: http, scope: MainScope())
        self.session = session
        self.sessionCreatedAt = createdAt
        // connect/logout return Unit, so their exported completion
        // handlers carry only the error (no result parameter).
        session.connect(result: result) { [weak self] error in
            guard let self else { return }
            Task { @MainActor in
                if let error {
                    self.session = nil
                    self.sessionCreatedAt = nil
                    self.state = .failed(message: "Could not connect: \(error.localizedDescription)")
                } else {
                    // U-58: load this account's animesh preferences
                    // and push them into the core before the world
                    // view can meet an animesh.
                    self.animeshPreferences = AnimeshPreferences.load(gridKey: grid.key, name: name)
                    self.animeshAccount = (gridKey: grid.key, name: name)
                    self.applyAnimeshSettings()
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
                self.sessionCreatedAt = nil
                self.state = .idle
            }
        }
    }

    // MARK: - Animesh (U-58)

    /// Push the current animesh preferences into the core. Called
    /// once per successful login (see `finishLogin`) and on every
    /// preference edit while connected. No-op while disconnected —
    /// the stored values are re-applied at the next login.
    func applyAnimeshSettings() {
        session?.setAnimeshSettings(settings: animeshPreferences.toBase())
    }

    /// Replace the animesh preferences for the logged-in account:
    /// persist under the account's key and push into the core when
    /// a session is live. The settings UI calls this; until it
    /// lands, the viewer defaults stand.
    func updateAnimeshPreferences(_ preferences: AnimeshPreferences) {
        animeshPreferences = preferences
        if let account = animeshAccount {
            preferences.save(gridKey: account.gridKey, name: account.name)
        }
        applyAnimeshSettings()
    }

    /// The animesh roots the core knows in this region, as the
    /// SwiftUI layer consumes them. Empty until ObjectUpdate
    /// traffic reports a linkset root carrying the 0x70 flag; the
    /// local OpenSim sends no 0x70, so this stays empty there.
    func animeshSnapshot() -> [AnimeshControlAvatar] {
        guard let session else { return [] }
        return session.animesh.snapshot().map { record in
            AnimeshControlAvatar(
                id: record.objectId.description,
                rootLocalId: record.rootLocalId,
                rigResolved: record.rigResolved
            )
        }
    }

    /// True when this full id is a known animesh root — the control
    /// avatar's identity (`AnimeshStore.isAnimesh`, U-57's
    /// `isControlAvatar`). The string must be a canonical UUID;
    /// anything else is not an animesh.
    func isAnimesh(rootId: String) -> Bool {
        guard let session, let id = Uuid.parse(text: rootId) else { return false }
        return session.animesh.isAnimesh(id: id)
    }

    /// Resolve one animesh root's rig (U-58): fetch the root mesh
    /// asset and resolve its skin against the avatar skeleton.
    /// `localId` may name the root or any of its children — the
    /// core resolves the linkset root first. Returns false when the
    /// object is unknown, not part of a known animesh, not a mesh,
    /// or its rig is already resolved. Call only while
    /// `rigResolved` is false; a skinless mesh or a failed fetch
    /// settles the record without a binding.
    func requestAnimeshRig(localId: Int64) -> Bool {
        guard let session else { return false }
        return session.requestAnimeshRig(localId: localId)
    }

    /// Ask for the rig of every known animesh root whose rig has
    /// not settled yet — the one call the renderer loop needs per
    /// region change. Returns how many fetches actually started.
    @discardableResult
    func requestAnimeshRigsForUnresolved() -> Int {
        guard let session else { return 0 }
        var started = 0
        for record in session.animesh.snapshot() where !record.rigResolved {
            if session.requestAnimeshRig(localId: record.rootLocalId) {
                started += 1
            }
        }
        return started
    }

    /// The blended joint pose of one animesh root (U-58): the
    /// subject-generic pose with the root's full id as the subject —
    /// the ObjectAnimation feed drives it, the poser overrides
    /// apply to it like any avatar's. Empty while no animation is
    /// running for the root. The renderer samples this per frame;
    /// `now` is the shell-side animation clock (see
    /// `animationNow`).
    func animeshPose(rootId: String) -> [String: JointPose] {
        guard let session, let id = Uuid.parse(text: rootId) else { return [:] }
        return session.animeshPose(rootId: id, now: animationNow)
    }

    /// The exact pose-aware bound of an animesh root's rigged mesh
    /// (U-58), in the animesh's local space — the U-31
    /// `riggedAttachmentBounds` shape with the animesh record in
    /// place of the attachment record. Nil while the mesh has not
    /// arrived or the rig is unresolved: the renderer draws the
    /// animesh unculled until then.
    func animeshBounds(rootId: String) -> Aabb? {
        guard let session, let id = Uuid.parse(text: rootId) else { return nil }
        return session.animeshBounds(rootId: id, now: animationNow)
    }

    /// This animesh root's own ARC total (U-58), or nil when it has
    /// not been computed yet — the control-avatar cost the
    /// renderer's budget reads (goldens 2770: +1250 base term +
    /// 1000 surcharge over the volume cost). Attached roots also
    /// join their owner's total; in-world roots live only here.
    func controlAvatarComplexity(rootId: String) -> Int64? {
        guard let session, let id = Uuid.parse(text: rootId) else { return nil }
        return session.controlAvatarComplexityFor(id: id)?.int64Value
    }

    /// This avatar's ARC total, or nil when it has not been
    /// computed yet. An animesh root's own total answers here too
    /// (the control-avatar map is the fallback) — the single call
    /// the U-57 render decision reads per id.
    func avatarComplexity(id: String) -> Int64? {
        guard let session, let uuid = Uuid.parse(text: id) else { return nil }
        return session.complexityFor(id: uuid)?.int64Value
    }

    /// The pure render decision for one id at a shell-supplied
    /// visibility rank (self = 1) — the U-57 decision the renderer
    /// applies to avatars and control avatars alike. Control
    /// avatars are exempt from the only-myself / friends-only
    /// hiding modes by construction (`RenderAvatarFriendsOnly`
    /// "does not affect inworld control avatars (animeshes), nor
    /// self").
    func renderDecisionFor(id: String, visibilityRank: Int) -> RenderDecision? {
        guard let session, let uuid = Uuid.parse(text: id) else { return nil }
        return session.renderDecisionFor(id: uuid, visibilityRank: Int32(visibilityRank))
    }

    /// Seconds since this session was constructed, approximating
    /// the core's animation clock. The core's `animationNow()` is
    /// private and counts from `TimeSource.Monotonic` at
    /// `ViewerSession` construction (`ViewerSession.kt:402,2861`);
    /// Kotlin default arguments do not cross into Swift, so
    /// `animeshPose` / `animeshBounds` must be passed `now`
    /// explicitly. This value tracks the same origin to within the
    /// sub-millisecond construction gap, plus any wall-vs-monotonic
    /// drift over a long session (system clock steps). A pose sampled
    /// with it is phase-correct to that drift — good enough to draw
    /// with, and the first Xcode build must pin it against a pose
    /// sampled at a known core time. The honest fix is a public
    /// core clock accessor; the shell cannot manufacture the core's
    /// monotonic origin from outside.
    private var animationNow: Double {
        guard let createdAt = sessionCreatedAt else { return 0 }
        return Date().timeIntervalSince(createdAt)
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
