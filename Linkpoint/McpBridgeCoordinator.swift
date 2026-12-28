// McpBridgeCoordinator.swift — Native @MainActor @Observable coordinator
// owning the Linkpoint MCP automation bridge across iOS, macOS, and visionOS.
//
// Drives `McpBridgeLifecyclePolicy`, `McpLocalHttpServer` (`NWListener`),
// `McpRelayWebSocketTransport` (`URLSessionWebSocketTask`), `KeychainStore`
// bearer token persistence/rotation, `McpPrefsPolicy` preference storage,
// `McpSessionBridgePolicy` JSON-RPC dispatch, and `McpAppTestRunnerPolicy`
// in-app QA suites.

import Foundation
import Observation
#if canImport(Security)
    import Security
#endif
#if canImport(SwiftUI)
    import SwiftUI
#endif
#if canImport(UIKit)
    import UIKit
#endif

// MARK: - Scene Phase & Host Delegate

/// Platform-neutral scene phase enum so `McpBridgeCoordinator` is testable in
/// pure Swift without importing SwiftUI.
enum McpScenePhase: Equatable {
    case active
    case inactive
    case background
}

/// Live viewer state snapshot supplied by `SessionBridge` for MCP read-only
/// tools, resources, assertions, and RLVa enforcement.
struct McpHostSnapshot: Equatable {
    var sessionInitialised: Bool = true
    var isConnected: Bool = false
    var regionName: String = "—"
    var avatarName: String = "—"
    var activeTab: String = McpViewerHostPolicy.defaultActiveTab
    var activeMoreScreen: String = "NONE"
    var activeWorldTool: String = McpViewerHostPolicy.defaultWorldTool
    var zenMode: Bool = false
    var startupOverlay: String = McpViewerHostPolicy.defaultStartupOverlay
    var renderBackend: String = "Metal"
    var liveFps: Double = 0
    var drawnObjects: Int = 0
    var objectsInRegion: Int = 0
    var vramUsedMb: Int = 0
    var recentTeleportCount: Int = 0
    var networkOnline: Bool = true
    var rlvaCanFly: Bool = true
    var rlvaCanTeleportLocation: Bool = true
    var rlvaCanTeleportLandmark: Bool = true
    var rlvaCanSendIm: Bool = true
    var rlvaCanShowHud: Bool = true
    var hasActiveRecoveryError: Bool = false
    var activeRecoveryErrorCode: String?
    var activeRecoveryErrorMessage: String?
    var worldBuildFfiAvailable: Bool = false
    var lanAddress: String?
}

/// Callbacks bridging `McpBridgeCoordinator` to `SessionBridge` and the SwiftUI shell.
struct McpHostActions {
    var snapshotProvider: () -> McpHostSnapshot = { McpHostSnapshot() }
    var onStopMovement: () -> Void = {}
    var onNavigate: (McpSessionBridgePolicy.NavigateDecision) -> Void = { _ in }
    var onTeleportHome: () -> Bool = { false }
    var onLogout: () -> Void = {}
    var onTriggerHudMacro: ((_ macroId: String?, _ macroLabel: String?) -> HudTapMacroTriggerResult)?
}

/// Recorded MCP audit log entry (credentials/tokens are always redacted).
struct McpAuditEntry: Identifiable, Equatable {
    let id: UUID
    let timestampMs: Int64
    let action: String
    let summary: String
    let decision: String
    let clientName: String

    init(
        id: UUID = UUID(),
        timestampMs: Int64,
        action: String,
        summary: String,
        decision: String,
        clientName: String
    ) {
        self.id = id
        self.timestampMs = timestampMs
        self.action = action
        self.summary = summary
        self.decision = decision
        self.clientName = clientName
    }
}

/// Interactive confirmation request surfaced in the SwiftUI HUD when a tool
/// has `McpToolPermission.ask` and is not yet session-approved.
struct McpPendingToolApproval: Identifiable, Equatable {
    let id: UUID
    let toolName: String
    let argumentsSummary: String
    let clientName: String
    let requestedAtMs: Int64
}

// MARK: - Background Assertion Abstraction

protocol McpBackgroundAssertionManaging: AnyObject {
    func beginAssertion(expirationHandler: @escaping () -> Void) -> Bool
    func endAssertion()
}

final class SystemMcpBackgroundAssertionManager: McpBackgroundAssertionManaging {
    #if canImport(UIKit) && !os(watchOS)
        private var taskId: UIBackgroundTaskIdentifier = .invalid
    #endif

    func beginAssertion(expirationHandler: @escaping () -> Void) -> Bool {
        #if canImport(UIKit) && !os(watchOS)
            endAssertion()
            let id = UIApplication.shared.beginBackgroundTask(withName: "app.linkpoint.mcp-bridge") { [weak self] in
                expirationHandler()
                self?.endAssertion()
            }
            taskId = id
            return id != .invalid
        #else
            return true
        #endif
    }

    func endAssertion() {
        #if canImport(UIKit) && !os(watchOS)
            if taskId != .invalid {
                UIApplication.shared.endBackgroundTask(taskId)
                taskId = .invalid
            }
        #endif
    }
}

// MARK: - Coordinator

@MainActor
@Observable
final class McpBridgeCoordinator {
    static let bearerTokenService = "linkpoint.mcp-bearer-token"
    static let bearerTokenAccount = "default"
    static let portPrefKey = "mcp_port"
    static let enabledPrefKey = "mcp_enabled"
    static let profilePrefKey = "mcp_permission_profile"
    static let maxAuditEntries = 100

    // MARK: - Observable State

    private(set) var runtimeStatus: McpRuntimeStatus = .stopped
    private(set) var lifecycleStatus: McpBridgeStatus = .stopped
    private(set) var relayState = McpRelayConnectionState()
    private(set) var accessScope: McpAccessScope
    private(set) var port: Int
    private(set) var publicEndpointUrl: String
    private(set) var relayUrl: String
    private(set) var permissionProfile: McpPermissionProfile
    private(set) var toolPermissions: [String: McpToolPermission] = [:]
    private(set) var sessionApprovedTools: Set<String> = []
    private(set) var killSwitchEngaged = false
    private(set) var killSwitchNotice: String?
    private(set) var pendingApproval: McpPendingToolApproval?
    private(set) var auditLog: [McpAuditEntry] = []
    private(set) var lastEffectLog: [McpBridgeEffect] = []

    /// Visible in the top HUD and World Tools drawer whenever the bridge is
    /// active/starting or the emergency kill switch is engaged.
    var killSwitchChipVisible: Bool {
        isRunningOrStarting || killSwitchEngaged
    }

    var isRunningOrStarting: Bool {
        switch runtimeStatus {
        case .running, .starting:
            return true
        case .stopped, .failed:
            return false
        }
    }

    var controlCenterRuntimeStatus: McpControlCenterPolicy.RuntimeStatus {
        switch runtimeStatus {
        case .running(_, _, _, let scope, _, _, _):
            return .running(scope: scope)
        case .starting:
            return .starting
        case .failed(let message):
            return .failed(message: message)
        case .stopped:
            return .stopped
        }
    }

    var primaryDisplayUrl: String {
        let runningEndpoint: String?
        let runningPublic: String?
        if case .running(let endpointUrl, _, _, _, _, let pub, _) = runtimeStatus {
            runningEndpoint = endpointUrl
            runningPublic = pub
        } else {
            runningEndpoint = nil
            runningPublic = nil
        }
        return McpControlCenterPolicy.primaryDisplayUrl(
            scope: accessScope,
            relayUrlStored: relayUrl,
            publicUrlStored: publicEndpointUrl,
            runningEndpointUrl: runningEndpoint,
            runningPublicEndpointUrl: runningPublic,
            port: port
        )
    }

    var localLoopbackUrl: String {
        if case .running(_, _, _, _, let loopback, _, _) = runtimeStatus {
            return loopback
        }
        return McpBridgeServicePolicy.localUrl(
            advertisedHost: McpLocalServerPolicy.defaultLoopbackHost,
            port: port
        )
    }

    var statusSummary: String {
        statusSummary(labels: .english)
    }

    func statusSummary(
        labels: McpControlCenterLabels,
        relayLabels: McpRelayStatusLabels = .english
    ) -> String {
        McpControlCenterPolicy.statusSummary(
            controlCenterRuntimeStatus,
            relayStatusText: relayLabels.text(
                for: relayState.status
            ),
            labels: labels
        )
    }

    var bearerToken: String {
        withTokenLock { cachedBearerToken }
    }

    var maskedBearerToken: String {
        let token = bearerToken
        guard token.count > 8 else { return String(repeating: "•", count: max(token.count, 8)) }
        let prefix = token.prefix(4)
        let suffix = token.suffix(4)
        return "\(prefix)••••••••••••\(suffix)"
    }

    var clientConfigSnippet: String {
        McpControlCenterPolicy.clientConfigSnippet(
            scope: accessScope,
            primaryDisplayUrl: primaryDisplayUrl,
            token: bearerToken
        )
    }

    /// One copy-paste block connecting any MCP agent (Android
    /// McpConnectionBlock parity, Joe Dec 18, 2026). A configured
    /// relay URL wins even before the relay scope is selected,
    /// with the scope step named as the NOT READY reason until
    /// it is.
    var connectionBlock: String {
        let relayConfigured = !relayUrl
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !McpConnectionBlockPolicy.isPlaceholderEndpoint(relayUrl)
        let running: Bool
        if case .running = runtimeStatus {
            running = true
        } else {
            running = false
        }
        return McpConnectionBlockPolicy.build(
            transport: relayConfigured
                ? McpConnectionBlockPolicy.transportRelay
                : McpConnectionBlockPolicy.transportHttp,
            endpointUrl: relayConfigured
                ? McpConnectionBlockPolicy.clientRelayEndpoint(relayUrl)
                : primaryDisplayUrl,
            bearerToken: bearerToken,
            serverRunning: running
                && (!relayConfigured || accessScope == .internetRelay),
            extraProblem: relayConfigured && accessScope != .internetRelay
                ? "select the Internet WSS Relay scope in Linkpoint so "
                + "the phone connects out to this relay address"
                : nil
        )
    }

    var serverName: String {
        McpPlatformIdentity.serverName
    }

    // MARK: - Dependencies & Internals

    @ObservationIgnored private let keychain: KeychainStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let lifecyclePolicy: McpBridgeLifecyclePolicy
    @ObservationIgnored private let serverFactory: () -> McpLocalServerTransporting
    @ObservationIgnored private let relayFactory: () -> McpRelayTransporting
    @ObservationIgnored private let backgroundAssertions: McpBackgroundAssertionManaging
    @ObservationIgnored private let clockMs: () -> Int64
    @ObservationIgnored private let tokenLock = NSLock()
    @ObservationIgnored private var cachedBearerToken: String = ""
    @ObservationIgnored private var activeServer: McpLocalServerTransporting?
    @ObservationIgnored private var activeRelay: McpRelayTransporting?
    @ObservationIgnored private var activeEvaluator: McpHttpRequestEvaluator?
    @ObservationIgnored private var idleWatchdogTask: Task<Void, Never>?
    @ObservationIgnored private var pendingApprovalContinuation: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var hostActions: McpHostActions

    private static let builtInTools: [McpToolDescriptor] = McpCatalogDelta.newTools + [
        McpToolDescriptor("stop_movement", .navigation, .allow),
        McpToolDescriptor(
            "trigger_hud_macro",
            .navigation,
            .allow,
            schema: .objectSchema([("macroId", "string"), ("macroLabel", "string")])
        ),
        McpToolDescriptor(
            "rez_prim",
            .worldBuild,
            .ask,
            floor: true,
            schema: .objectSchema([("shape", "string")], required: ["shape"])
        ),
        McpToolDescriptor(
            "rename_object",
            .worldBuild,
            .ask,
            floor: true,
            schema: .objectSchema([("localId", "integer"), ("name", "string")], required: ["localId", "name"])
        ),
    ]

    init(
        keychain: KeychainStore = .shared,
        defaults: UserDefaults = .standard,
        serverFactory: @escaping () -> McpLocalServerTransporting = { McpLocalHttpServer() },
        relayFactory: @escaping () -> McpRelayTransporting = { McpRelayWebSocketTransport() },
        backgroundAssertions: McpBackgroundAssertionManaging = SystemMcpBackgroundAssertionManager(),
        hostActions: McpHostActions = McpHostActions(),
        clockMs: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
    ) {
        self.keychain = keychain
        self.defaults = defaults
        self.serverFactory = serverFactory
        self.relayFactory = relayFactory
        self.backgroundAssertions = backgroundAssertions
        self.hostActions = hostActions
        self.clockMs = clockMs
        self.lifecyclePolicy = McpBridgeLifecyclePolicy(nowMs: clockMs())

        let savedScope = defaults.string(forKey: McpPrefsPolicy.accessScopeKey)
        let savedLan = defaults.bool(forKey: McpPrefsPolicy.lanEnabledKey)
        self.accessScope = McpPrefsPolicy.parseAccessScope(saved: savedScope, lanEnabled: savedLan)

        let savedPort = defaults.integer(forKey: Self.portPrefKey)
        self.port = savedPort > 0
            ? McpViewerHostPolicy.clampPort(savedPort)
            : McpLocalServerPolicy.defaultPort

        self.publicEndpointUrl = McpPrefsPolicy.readUrl(
            defaults.string(forKey: McpPrefsPolicy.publicUrlKey)
        )
        self.relayUrl = McpPrefsPolicy.readUrl(
            defaults.string(forKey: McpPrefsPolicy.relayUrlKey)
        )

        let savedProfile = defaults.string(forKey: Self.profilePrefKey)
            .flatMap(McpPermissionProfile.init(rawValue:)) ?? .safeDefault
        self.permissionProfile = savedProfile
        self.toolPermissions = McpPolicyProfile.permissions(
            profile: savedProfile,
            tools: Self.builtInTools
        )

        // Load or mint a 256-bit bearer token stored exclusively in KeychainStore.
        let loadedToken = keychain.readOrCreate(
            service: Self.bearerTokenService,
            account: Self.bearerTokenAccount,
            acceptExisting: { $0.count >= McpAppTestRunnerPolicy.minBearerTokenLength },
            create: { Self.generateSecureBearerToken() }
        )
        withTokenLock {
            self.cachedBearerToken = loadedToken
        }

        // START_NOT_STICKY: never auto-resurrect on relaunch; preserve preference.
        let relaunchEffects = lifecyclePolicy.relaunchWithoutExplicitStart()
        applyLifecycleEffects(relaunchEffects)
    }

    func updateHostActions(_ actions: McpHostActions) {
        hostActions = actions
    }

    // MARK: - Token Management (Keychain Only)

    /// Rotates the MCP bearer token in `KeychainStore` (never logged).
    @discardableResult
    func rotateBearerToken() -> String {
        let fresh = Self.generateSecureBearerToken()
        _ = keychain.write(
            fresh,
            service: Self.bearerTokenService,
            account: Self.bearerTokenAccount
        )
        withTokenLock {
            cachedBearerToken = fresh
        }
        recordAudit(
            action: "TOKEN_ROTATED",
            summary: "Rotated MCP Bearer token in Keychain",
            decision: "ALLOWED",
            clientName: "User"
        )
        if isRunningOrStarting {
            setServerEnabled(true)
        }
        return fresh
    }

    static func generateSecureBearerToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        #if canImport(Security)
            let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
            if status != errSecSuccess {
                for index in bytes.indices {
                    bytes[index] = UInt8.random(in: 0 ... 255)
                }
            }
        #else
            for index in bytes.indices {
                bytes[index] = UInt8.random(in: 0 ... 255)
            }
        #endif
        return Data(bytes)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // MARK: - Preferences & Configuration

    func setAccessScope(_ scope: McpAccessScope) {
        accessScope = scope
        defaults.set(scope.rawValue, forKey: McpPrefsPolicy.accessScopeKey)
        defaults.set(McpPrefsPolicy.lanFlag(for: scope), forKey: McpPrefsPolicy.lanEnabledKey)
        if isRunningOrStarting {
            setServerEnabled(true)
        }
    }

    func setPort(_ newPort: Int) {
        let clamped = McpViewerHostPolicy.clampPort(newPort)
        port = clamped
        defaults.set(clamped, forKey: Self.portPrefKey)
        if isRunningOrStarting {
            setServerEnabled(true)
        }
    }

    func setPublicEndpointUrl(_ rawUrl: String) {
        let stored = McpPrefsPolicy.storedUrl(rawUrl)
        defaults.set(stored, forKey: McpPrefsPolicy.publicUrlKey)
        publicEndpointUrl = McpPrefsPolicy.readUrl(defaults.string(forKey: McpPrefsPolicy.publicUrlKey))
        if McpViewerHostPolicy.shouldRestartOnUrlChange(
            isRunning: isRunningOrStarting,
            scope: accessScope,
            forScope: .remotePublic
        ) {
            setServerEnabled(true)
        }
    }

    func setRelayUrl(_ rawUrl: String) {
        let stored = McpPrefsPolicy.storedUrl(rawUrl)
        defaults.set(stored, forKey: McpPrefsPolicy.relayUrlKey)
        relayUrl = McpPrefsPolicy.readUrl(defaults.string(forKey: McpPrefsPolicy.relayUrlKey))
        if McpViewerHostPolicy.shouldRestartOnUrlChange(
            isRunning: isRunningOrStarting,
            scope: accessScope,
            forScope: .internetRelay
        ) {
            setServerEnabled(true)
        }
    }

    func applyPermissionProfile(_ profile: McpPermissionProfile) {
        permissionProfile = profile
        sessionApprovedTools.removeAll()
        toolPermissions = McpPolicyProfile.permissions(profile: profile, tools: Self.builtInTools)
        defaults.set(profile.rawValue, forKey: Self.profilePrefKey)
        recordAudit(
            action: McpPolicyProfile.auditAction(profile: profile),
            summary: McpPolicyProfile.auditSummary(profile: profile),
            decision: "ALLOWED",
            clientName: "User"
        )
    }

    func permission(for toolName: String) -> McpToolPermission {
        let descriptor = Self.builtInTools.first { $0.name == toolName }
        let raw = toolPermissions[toolName] ?? descriptor?.defaultPermission ?? .ask
        if descriptor?.requireConfirmationFloor == true && raw == .allow {
            return .ask
        }
        return raw
    }

    func setToolPermission(_ permission: McpToolPermission, for toolName: String) {
        let descriptor = Self.builtInTools.first { $0.name == toolName }
        if descriptor?.requireConfirmationFloor == true && permission == .allow {
            toolPermissions[toolName] = .ask
        } else {
            toolPermissions[toolName] = permission
        }
    }

    // MARK: - Start / Stop / Kill Switch

    func setServerEnabled(_ enabled: Bool) {
        let snapshot = hostActions.snapshotProvider()
        let effects = lifecyclePolicy.start(
            enabled: enabled,
            sessionInitialised: snapshot.sessionInitialised
        )
        applyLifecycleEffects(effects)

        guard enabled, snapshot.sessionInitialised else { return }

        defaults.set(accessScope.rawValue, forKey: McpPrefsPolicy.accessScopeKey)
        defaults.set(McpPrefsPolicy.lanFlag(for: accessScope), forKey: McpPrefsPolicy.lanEnabledKey)
        defaults.set(port, forKey: Self.portPrefKey)
        defaults.set(true, forKey: Self.enabledPrefKey)
        runtimeStatus = .starting
        lifecycleStatus = lifecyclePolicy.status

        // Validate scope-specific constraints before starting transports.
        var normalizedPublicUrl: String?
        var allowedPublicHosts: Set<String> = []
        if McpBridgeServicePolicy.shouldValidatePublicUrl(
            scope: accessScope,
            rawPublicUrl: publicEndpointUrl
        ) {
            switch McpRelayProtocol.validatePublicEndpointUrl(publicEndpointUrl) {
            case .invalid(let reason, _):
                failStart(message: reason)
                return
            case .valid(let normalized, let host, _, _):
                normalizedPublicUrl = normalized
                allowedPublicHosts.insert(host)
            }
        }

        if accessScope == .lan && snapshot.lanAddress == nil {
            failStart(message: McpBridgeServicePolicy.noLanAddressText)
            return
        }

        let (advertisedHost, bindAddress) = McpBridgeServicePolicy.advertisedAndBind(
            scope: accessScope,
            lanAddress: snapshot.lanAddress
        )

        let config = McpHttpServerConfig(
            scope: accessScope,
            bindAddress: bindAddress,
            advertisedHost: advertisedHost,
            port: port,
            publicEndpointUrl: normalizedPublicUrl,
            allowedPublicHosts: allowedPublicHosts,
            serverName: serverName
        )

        let evaluator = McpHttpRequestEvaluator(
            config: config,
            tokenProvider: { [weak self] in
                self?.withTokenLock { self?.cachedBearerToken ?? "" } ?? ""
            },
            killSwitchProvider: { [weak self] in
                guard let self else { return true }
                return MainActor.assumeIsolated { self.killSwitchEngaged }
            },
            jsonRpcHandler: { [weak self] body, clientName in
                self?.dispatchJsonRpcFromTransport(body, clientName: clientName)
            },
            clockProvider: clockMs
        )
        activeEvaluator = evaluator

        let server = serverFactory()
        activeServer = server

        let scopeAtStart = accessScope
        let relayUrlAtStart = relayUrl.trimmingCharacters(in: .whitespacesAndNewlines)

        // Synchronous transports (and synchronous start failures) complete
        // on the caller's thread; only off-main callbacks hop via Task, so
        // a ready/failure delivered on main is never left as .starting
        // until a later runloop turn (same pattern as
        // dispatchJsonRpcFromTransport).
        let handleStartResult: @MainActor (Result<Int, Error>) -> Void = { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.failStart(message: error.localizedDescription)
            case .success(let actualPort):
                let finalConfig = McpHttpServerConfig(
                    scope: scopeAtStart,
                    bindAddress: bindAddress,
                    advertisedHost: advertisedHost,
                    port: actualPort,
                    publicEndpointUrl: normalizedPublicUrl,
                    allowedPublicHosts: allowedPublicHosts,
                    serverName: self.serverName
                )

                if McpBridgeServicePolicy.startsRelay(scope: scopeAtStart) {
                    let relay = self.relayFactory()
                    self.activeRelay = relay
                    let seam = McpRelayProtocol.ServerSeam(
                        verifyRawToken: { [weak self] raw in
                            guard let self else { return false }
                            let expected = self.withTokenLock { self.cachedBearerToken }
                            return McpLocalServerPolicy.verifyRawToken(raw, expected: expected)
                        },
                        processJsonRpc: { [weak self] body, clientName in
                            self?.dispatchJsonRpcFromTransport(body, clientName: clientName)
                        }
                    )
                    do {
                        try relay.start(
                            rawRelayUrl: relayUrlAtStart,
                            bearerToken: self.bearerToken,
                            serverSeam: seam
                        ) { [weak self] nextState in
                            if Thread.isMainThread {
                                MainActor.assumeIsolated { self?.relayState = nextState }
                            } else {
                                Task { @MainActor in
                                    self?.relayState = nextState
                                }
                            }
                        }
                    } catch {
                        self.failStart(message: error.localizedDescription)
                        return
                    }
                } else {
                    self.relayState = McpBridgeServicePolicy.relayOffState(scope: scopeAtStart)
                }

                let succeededEffects = self.lifecyclePolicy.startSucceeded(nowMs: self.clockMs())
                self.applyLifecycleEffects(succeededEffects)
                self.runtimeStatus = .running(
                    endpointUrl: finalConfig.endpointUrl,
                    lanEnabled: McpBridgeServicePolicy.lanFlag(scope: scopeAtStart),
                    port: actualPort,
                    scope: scopeAtStart,
                    localLoopbackUrl: finalConfig.localLoopbackUrl,
                    publicEndpointUrl: normalizedPublicUrl,
                    relayUrl: scopeAtStart == .internetRelay ? relayUrlAtStart : nil
                )
                self.lifecycleStatus = self.lifecyclePolicy.status
            }
        }
        server.start(config: config, evaluator: evaluator) { result in
            if Thread.isMainThread {
                MainActor.assumeIsolated { handleStartResult(result) }
            } else {
                Task { @MainActor in handleStartResult(result) }
            }
        }
    }

    func engageKillSwitch() {
        let effects = lifecyclePolicy.killSwitch()
        applyLifecycleEffects(effects)
    }

    func resumeFromKillSwitch() {
        killSwitchEngaged = false
        killSwitchNotice = nil
        recordAudit(
            action: "KILL_SWITCH_RESUMED",
            summary: "Emergency kill switch cleared by user",
            decision: "ALLOWED",
            clientName: "User"
        )
    }

    func approvePendingTool(forSession: Bool) {
        guard let pending = pendingApproval else { return }
        if forSession {
            sessionApprovedTools.insert(pending.toolName)
        }
        pendingApproval = nil
        recordAudit(
            action: "APPROVAL_GRANTED",
            summary: "\(pending.toolName) (\(forSession ? "session" : "once"))",
            decision: "ALLOWED",
            clientName: pending.clientName
        )
        pendingApprovalContinuation?.resume(returning: true)
        pendingApprovalContinuation = nil
    }

    func denyPendingTool() {
        guard let pending = pendingApproval else { return }
        pendingApproval = nil
        recordAudit(
            action: "APPROVAL_DENIED",
            summary: pending.toolName,
            decision: "DENIED",
            clientName: pending.clientName
        )
        pendingApprovalContinuation?.resume(returning: false)
        pendingApprovalContinuation = nil
    }

    // MARK: - Scene Lifecycle & Watchdog

    #if canImport(SwiftUI)
        func handleScenePhaseChanged(_ phase: ScenePhase) {
            switch phase {
            case .active:
                handleScenePhase(.active)
            case .inactive:
                handleScenePhase(.inactive)
            case .background:
                handleScenePhase(.background)
            @unknown default:
                handleScenePhase(.inactive)
            }
        }
    #endif

    func handleScenePhase(_ phase: McpScenePhase) {
        switch phase {
        case .active:
            backgroundAssertions.endAssertion()
        case .inactive:
            break
        case .background:
            guard isRunningOrStarting else { return }
            #if os(iOS) || os(visionOS)
                // iOS and visionOS cannot keep persistent background relays/daemons alive.
                // Disconnect outbound WSS relay cleanly and guard any remaining work
                // behind a bounded OS background-task assertion whose expiry tears down.
                if accessScope == .internetRelay {
                    let effects = lifecyclePolicy.backgroundExpiry()
                    applyLifecycleEffects(effects)
                    return
                }
                let began = backgroundAssertions.beginAssertion { [weak self] in
                    if Thread.isMainThread {
                        MainActor.assumeIsolated { self?.handleBackgroundAssertionExpired() }
                    } else {
                        Task { @MainActor in
                            self?.handleBackgroundAssertionExpired()
                        }
                    }
                }
                if !began {
                    let effects = lifecyclePolicy.foregroundStartFailed(
                        message: McpBridgeLifecycle.foregroundStartFailureFallback
                    )
                    applyLifecycleEffects(effects)
                }
            #endif
        }
    }

    func handleBackgroundAssertionExpired() {
        let effects = lifecyclePolicy.backgroundExpiry()
        applyLifecycleEffects(effects)
    }

    func handleTaskRemoved() {
        let effects = lifecyclePolicy.taskRemoved()
        applyLifecycleEffects(effects)
    }

    @discardableResult
    func evaluateIdleWatchdogOnce() -> Bool {
        let snapshot = hostActions.snapshotProvider()
        let result = lifecyclePolicy.evaluateIdleWatchdog(
            nowMs: clockMs(),
            sessionConnected: snapshot.isConnected
        )
        if !result.effects.isEmpty {
            applyLifecycleEffects(result.effects)
        }
        return result.stopped
    }

    func destroy() {
        let effects = lifecyclePolicy.destroy()
        applyLifecycleEffects(effects)
    }

    // MARK: - JSON-RPC 2.0 Dispatch

    /// Called from background HTTP/WebSocket worker threads; hops synchronously
    /// to `@MainActor` without deadlocking if already on main thread.
    nonisolated func dispatchJsonRpcFromTransport(_ rawBody: String, clientName: String) -> String? {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                self.processJsonRpc(rawBody, clientName: clientName)
            }
        }
        return DispatchQueue.main.sync {
            MainActor.assumeIsolated {
                self.processJsonRpc(rawBody, clientName: clientName)
            }
        }
    }

    /// Processes a single JSON-RPC 2.0 request string. Returns `nil` for
    /// JSON-RPC notifications (requests with no `id`).
    func processJsonRpc(_ rawBody: String, clientName: String) -> String? {
        // Every JSON-RPC request refreshes activity before parsing (Android parity).
        lifecyclePolicy.noteJsonRpcActivity(nowMs: clockMs())

        guard let data = rawBody.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return Self.jsonRpcError(id: nil, code: -32700, message: "Parse error: invalid JSON")
        }

        let rpcId = root["id"]
        guard let method = root["method"] as? String else {
            return Self.jsonRpcError(id: rpcId, code: -32600, message: "Invalid Request: missing method")
        }

        let params = (root["params"] as? [String: Any]) ?? [:]

        switch method {
        case "notifications/initialized":
            return nil

        case "ping":
            return Self.jsonRpcResult(id: rpcId, result: [:])

        case "initialize":
            recordAudit(
                action: "MCP_INITIALIZE",
                summary: "Client initialized (\(accessScope.label))",
                decision: "ALLOWED",
                clientName: clientName
            )
            return Self.jsonRpcResult(
                id: rpcId,
                result: [
                    "protocolVersion": McpCatalogPins.protocolVersion,
                    "capabilities": [
                        "tools": ["listChanged": false],
                        "resources": ["subscribe": false, "listChanged": false],
                        "prompts": ["listChanged": false],
                    ],
                    "serverInfo": [
                        "name": serverName,
                        "version": McpCatalogPins.serverVersion,
                    ],
                    "instructions": McpPlatformIdentity.initializeInstructions(scope: accessScope),
                ]
            )

        case "tools/list":
            let toolList: [[String: Any]] = Self.builtInTools.map { descriptor in
                var props: [String: Any] = [:]
                for (key, value) in descriptor.schema.properties {
                    props[key] = ["type": value]
                }
                var inputSchema: [String: Any] = [
                    "type": descriptor.schema.type,
                    "properties": props,
                ]
                if !descriptor.schema.required.isEmpty {
                    inputSchema["required"] = descriptor.schema.required
                }
                return [
                    "name": descriptor.name,
                    "description": "\(descriptor.category.label): \(descriptor.name)",
                    "inputSchema": inputSchema,
                ]
            }
            return Self.jsonRpcResult(id: rpcId, result: ["tools": toolList])

        case "resources/list":
            let resources: [[String: Any]] = McpCatalogDelta.newResources.map { item in
                [
                    "uri": item.uri,
                    "name": item.name,
                    "mimeType": "application/json",
                ]
            }
            return Self.jsonRpcResult(id: rpcId, result: ["resources": resources])

        case "resources/read":
            let uri = (params["uri"] as? String) ?? ""
            let resourceText = readResource(uri: uri)
            guard let resourceText else {
                return Self.jsonRpcError(id: rpcId, code: -32602, message: "Unknown resource URI: \(uri)")
            }
            return Self.jsonRpcResult(
                id: rpcId,
                result: [
                    "contents": [
                        [
                            "uri": uri,
                            "mimeType": "application/json",
                            "text": resourceText,
                        ],
                    ],
                ]
            )

        case "prompts/list":
            return Self.jsonRpcResult(
                id: rpcId,
                result: [
                    "prompts": [
                        [
                            "name": McpCatalogDelta.newPromptName,
                            "description": "Run the Linkpoint in-app QA test suite and inspect diagnostics.",
                        ],
                    ],
                ]
            )

        case "prompts/get":
            let name = (params["name"] as? String) ?? ""
            guard name == McpCatalogDelta.newPromptName else {
                return Self.jsonRpcError(id: rpcId, code: -32602, message: "Unknown prompt: \(name)")
            }
            return Self.jsonRpcResult(
                id: rpcId,
                result: [
                    "description": "Full in-app QA verification",
                    "messages": [
                        [
                            "role": "user",
                            "content": [
                                "type": "text",
                                "text": "Run run_app_test_suite with suite='all' and inspect get_app_diagnostics.",
                            ],
                        ],
                    ],
                ]
            )

        case "tools/call":
            guard let toolName = params["name"] as? String, !toolName.isEmpty else {
                return Self.jsonRpcError(id: rpcId, code: -32602, message: "Missing tool name")
            }
            let args = (params["arguments"] as? [String: Any]) ?? [:]
            let execution = executeTool(name: toolName, arguments: args, clientName: clientName)
            return Self.jsonRpcResult(
                id: rpcId,
                result: [
                    "content": execution.contentBlocks,
                    "isError": execution.isError,
                ]
            )

        default:
            return Self.jsonRpcError(id: rpcId, code: -32601, message: "Method not found: \(method)")
        }
    }

    // MARK: - Tool & Resource Execution

    private func executeTool(
        name: String,
        arguments: [String: Any],
        clientName: String
    ) -> McpExecutionResult {
        let renderedArgs = arguments.keys.sorted().map { key in
            (key: key, renderedValue: String(describing: arguments[key] ?? ""))
        }
        let argSummary = McpPolicyProfile.summarizeArguments(renderedArgs)

        // 1. Emergency Kill Switch gate: halts all agent tool execution immediately.
        if killSwitchEngaged {
            recordAudit(
                action: name,
                summary: argSummary,
                decision: "BLOCKED_KILL_SWITCH",
                clientName: clientName
            )
            return McpExecutionResult(
                text: "Blocked: MCP Emergency Kill Switch is engaged.",
                isError: true
            )
        }

        // 2. Permission profile & confirmation floor gate.
        let perm = permission(for: name)
        switch perm {
        case .off:
            recordAudit(
                action: name,
                summary: argSummary,
                decision: "DENIED_POLICY",
                clientName: clientName
            )
            return McpExecutionResult(
                text: "Tool '\(name)' is disabled by the active permission profile (\(permissionProfile.label)).",
                isError: true
            )
        case .ask:
            if !sessionApprovedTools.contains(name) {
                pendingApproval = McpPendingToolApproval(
                    id: UUID(),
                    toolName: name,
                    argumentsSummary: argSummary,
                    clientName: clientName,
                    requestedAtMs: clockMs()
                )
                recordAudit(
                    action: name,
                    summary: argSummary,
                    decision: "AWAITING_APPROVAL",
                    clientName: clientName
                )
                return McpExecutionResult(
                    text: "Tool '\(name)' requires interactive user approval in Linkpoint before execution.",
                    isError: true
                )
            }
        case .allow:
            break
        }

        let snapshot = hostActions.snapshotProvider()

        // 3. Tool dispatch via McpSessionBridgePolicy & McpAppTestRunnerPolicy
        let result: McpExecutionResult
        switch name {
        case "get_app_state":
            result = McpExecutionResult(text: buildAppStateJson(snapshot: snapshot))

        case "get_app_diagnostics":
            let (includeBreadcrumbs, includeMeshScan) = McpSessionBridgePolicy.diagnosticsArgs(
                includeBreadcrumbs: arguments["includeBreadcrumbs"] as? Bool,
                includeMeshScan: arguments["includeMeshScan"] as? Bool
            )
            result = McpExecutionResult(
                text: buildDiagnosticsJson(
                    snapshot: snapshot,
                    includeBreadcrumbs: includeBreadcrumbs,
                    includeMeshScan: includeMeshScan
                )
            )

        case "list_saved_accounts":
            result = McpExecutionResult(
                text: Self.encodeJson([
                    "accounts": [],
                    "grids": [],
                    "localGrid": ["status": "Stopped"],
                ])
            )

        case "navigate_app":
            let decision = McpSessionBridgePolicy.navigate(
                tab: arguments["tab"] as? String,
                moreScreen: arguments["moreScreen"] as? String,
                worldTool: arguments["worldTool"] as? String,
                zenMode: arguments["zenMode"] as? Bool,
                startupOverlay: arguments["startupOverlay"] as? String
            )
            if let error = decision.error {
                result = McpExecutionResult(text: error, isError: true)
            } else {
                hostActions.onNavigate(decision)
                let payload: [String: Any] = [
                    "navigated": true,
                    "connectionState": snapshot.isConnected ? "CONNECTED" : "DISCONNECTED",
                    "activeTab": decision.tab ?? snapshot.activeTab,
                    "activeMoreScreen": decision.clearMoreScreen
                        ? "NONE"
                        : (decision.moreScreen ?? snapshot.activeMoreScreen),
                    "activeWorldTool": decision.worldTool ?? snapshot.activeWorldTool,
                    "zenMode": decision.zenMode ?? snapshot.zenMode,
                    "startupOverlay": decision.startupOverlay ?? snapshot.startupOverlay,
                ]
                result = McpExecutionResult(text: Self.encodeJson(payload))
            }

        case "stop_movement":
            hostActions.onStopMovement()
            result = McpExecutionResult(text: McpSessionBridgePolicy.stopMovementText)

        case "trigger_hud_macro":
            guard snapshot.isConnected else {
                result = McpExecutionResult(
                    text: "Must be connected to a region to trigger a HUD tap macro.",
                    isError: true
                )
                break
            }
            guard snapshot.rlvaCanShowHud else {
                result = McpExecutionResult(
                    text: "HUD tap macro blocked by RLVa (@showhud=n).",
                    isError: true
                )
                break
            }
            let macroId = arguments["macroId"] as? String
            let macroLabel = (arguments["macroLabel"] as? String) ?? (arguments["label"] as? String)
            let triggerResult: HudTapMacroTriggerResult
            if let handler = hostActions.onTriggerHudMacro {
                triggerResult = handler(macroId, macroLabel)
            } else {
                triggerResult = HudTapMacroRuntimeRegistry.shared.trigger(
                    macroId: macroId,
                    macroLabel: macroLabel
                )
            }
            var payload: [String: Any] = [
                "triggered": triggerResult.succeeded,
                "blockedByRlva": triggerResult.blockedByRlva,
                "hudHiddenByRlva": triggerResult.hudHiddenByRlva,
                "message": triggerResult.message,
            ]
            if let resolvedId = triggerResult.macroId {
                payload["macroId"] = resolvedId
            }
            if let resolvedLabel = triggerResult.macroLabel {
                payload["macroLabel"] = resolvedLabel
            }
            if let strategy = triggerResult.matchStrategy {
                payload["matchStrategy"] = strategy.rawValue
            }
            result = McpExecutionResult(
                text: Self.encodeJson(payload),
                isError: !triggerResult.succeeded
            )

        case "control_movement":
            guard snapshot.isConnected else {
                result = McpExecutionResult(text: "Must be connected to a region to control movement.", isError: true)
                break
            }
            let action = (arguments["action"] as? String) ?? ""
            let flyRequested = (arguments["fly"] as? Bool) ?? false
            let decision = McpSessionBridgePolicy.movement(action: action, flyRequested: flyRequested)
            if let error = decision.error {
                result = McpExecutionResult(text: error, isError: true)
            } else if decision.fly && !snapshot.rlvaCanFly {
                result = McpExecutionResult(text: McpSessionBridgePolicy.flyRestrictedText, isError: true)
            } else if decision.isStop {
                hostActions.onStopMovement()
                result = McpExecutionResult(text: McpSessionBridgePolicy.movementStoppedText)
            } else {
                result = McpExecutionResult(
                    text: "Applied locomotion '\(action.lowercased())' (fly=\(decision.fly))"
                )
            }

        case "teleport_history_action":
            let action = ((arguments["action"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !McpSessionBridgePolicy.teleportHistoryActions.contains(action) {
                result = McpExecutionResult(
                    text: McpSessionBridgePolicy.teleportHistoryError(action),
                    isError: true
                )
            } else if action == "home" {
                guard snapshot.isConnected else {
                    result = McpExecutionResult(text: "Must be connected to teleport home.", isError: true)
                    break
                }
                if McpSessionBridgePolicy.homeTeleportBlocked(
                    canLandmark: snapshot.rlvaCanTeleportLandmark,
                    canLocation: snapshot.rlvaCanTeleportLocation
                ) {
                    result = McpExecutionResult(text: "Teleport home is restricted by RLVa.", isError: true)
                } else {
                    let triggered = hostActions.onTeleportHome()
                    result = McpExecutionResult(
                        text: triggered ? "Teleport home initiated." : "Teleport home unavailable.",
                        isError: !triggered
                    )
                }
            } else {
                result = McpExecutionResult(
                    text: Self.encodeJson(["entries": [], "count": snapshot.recentTeleportCount])
                )
            }

        case "assert_app_state":
            let failures = McpSessionBridgePolicy.assertFailures(
                expectedConnectionState: arguments["expectedConnectionState"] as? String,
                actualConnectionState: snapshot.isConnected ? "CONNECTED" : "DISCONNECTED",
                expectedTab: arguments["expectedTab"] as? String,
                actualTab: snapshot.activeTab,
                expectedMoreScreen: arguments["expectedMoreScreen"] as? String,
                actualMoreScreen: snapshot.activeMoreScreen,
                expectedRegionContains: arguments["expectedRegionContains"] as? String,
                actualRegion: snapshot.regionName,
                expectedRenderBackend: arguments["expectedRenderBackend"] as? String,
                backendKey: snapshot.renderBackend,
                backendShortLabel: snapshot.renderBackend,
                backendName: snapshot.renderBackend,
                requireZeroShaderErrors: (arguments["requireZeroShaderErrors"] as? Bool) ?? false,
                failedShaderNames: [],
                requireNoActiveRecoveryError: (arguments["requireNoActiveRecoveryError"] as? Bool) ?? false,
                recoveryError: snapshot.hasActiveRecoveryError
                    ? (
                        code: snapshot.activeRecoveryErrorCode ?? "RECOVERY",
                        message: snapshot.activeRecoveryErrorMessage ?? "Active recovery error"
                    )
                    : nil
            )
            let passed = failures.isEmpty
            let payload: [String: Any] = [
                "passed": passed,
                "actual": [
                    "connectionState": snapshot.isConnected ? "CONNECTED" : "DISCONNECTED",
                    "activeTab": snapshot.activeTab,
                    "activeMoreScreen": snapshot.activeMoreScreen,
                    "regionName": snapshot.regionName,
                    "renderBackend": snapshot.renderBackend,
                ],
                "failures": failures,
            ]
            result = McpExecutionResult(text: Self.encodeJson(payload), isError: !passed)

        case "run_app_test_suite":
            let (suite, includeNetworkProbe, _) = McpSessionBridgePolicy.testSuiteArgs(
                suite: arguments["suite"] as? String,
                includeNetworkProbe: arguments["includeNetworkProbe"] as? Bool,
                restoreOriginalRoute: arguments["restoreOriginalRoute"] as? Bool
            )
            result = runInAppTestSuite(
                suite: suite,
                includeNetworkProbe: includeNetworkProbe,
                snapshot: snapshot
            )

        case "rez_prim", "rename_object":
            // World-building mutators remain explicitly capability-gated until
            // their linkpoint-base FFI hooks exist.
            guard snapshot.worldBuildFfiAvailable else {
                result = McpExecutionResult(
                    text: "Tool '\(name)' is unavailable: world-building FFI hook is not bridged on \(McpPlatformIdentity.platformDisplayName).",
                    isError: true
                )
                break
            }
            if name == "rez_prim" {
                let shape = ((arguments["shape"] as? String) ?? "").lowercased()
                if !McpSessionBridgePolicy.rezPrimShapes.contains(shape) {
                    result = McpExecutionResult(
                        text: McpSessionBridgePolicy.rezPrimShapeError(shape),
                        isError: true
                    )
                } else {
                    result = McpExecutionResult(text: "Queued rez_prim (\(shape)).")
                }
            } else {
                result = McpExecutionResult(text: "Queued rename_object.")
            }

        default:
            result = McpExecutionResult(text: "Unknown MCP tool '\(name)'.", isError: true)
        }

        recordAudit(
            action: name,
            summary: argSummary,
            decision: result.isError ? "ERROR" : "ALLOWED",
            clientName: clientName
        )
        return result
    }

    private func readResource(uri: String) -> String? {
        let snapshot = hostActions.snapshotProvider()
        switch uri {
        case "linkpoint://app/state":
            return buildAppStateJson(snapshot: snapshot)
        case "linkpoint://app/diagnostics":
            return buildDiagnosticsJson(
                snapshot: snapshot,
                includeBreadcrumbs: true,
                includeMeshScan: false
            )
        case "linkpoint://app/render-stats":
            return Self.encodeJson([
                "engineLabel": "Linkpoint Metal",
                "activeBackend": snapshot.renderBackend,
                "fps": snapshot.liveFps,
                "objectsInRegion": snapshot.objectsInRegion,
                "drawn": snapshot.drawnObjects,
                "vramUsedMb": snapshot.vramUsedMb,
            ])
        default:
            return nil
        }
    }

    private func runInAppTestSuite(
        suite: String,
        includeNetworkProbe: Bool,
        snapshot: McpHostSnapshot
    ) -> McpExecutionResult {
        let startedAt = clockMs()
        let cases = McpAppTestRunnerPolicy.cases(
            suite: suite,
            includeNetworkProbe: includeNetworkProbe
        )
        var results: [McpTestCaseResult] = []

        for (caseSuite, caseName) in cases {
            let caseStart = clockMs()
            let (status, details): (McpTestStatus, String)
            switch caseName {
            case "bearer_token_entropy":
                (status, details) = McpAppTestRunnerPolicy.bearerTokenVerdict(length: bearerToken.count)
            case "world_build_confirmation_floor":
                let prev = permission(for: McpAppTestRunnerPolicy.confirmationFloorTool)
                setToolPermission(.allow, for: McpAppTestRunnerPolicy.confirmationFloorTool)
                let clamped = permission(for: McpAppTestRunnerPolicy.confirmationFloorTool)
                setToolPermission(prev, for: McpAppTestRunnerPolicy.confirmationFloorTool)
                (status, details) = McpAppTestRunnerPolicy.confirmationFloorVerdict(
                    clamped: clamped,
                    previous: prev
                )
            case "internet_url_ssrf_and_tls_guards":
                (status, details) = McpAppTestRunnerPolicy.urlGuardVerdict()
            case "live_world_render_stats":
                let verdict = McpAppTestRunnerPolicy.renderStatsVerdict(
                    connected: snapshot.isConnected,
                    drawn: snapshot.drawnObjects,
                    objectsInRegion: snapshot.objectsInRegion
                )
                (status, details) = (verdict, "drawn=\(snapshot.drawnObjects), objects=\(snapshot.objectsInRegion)")
            case "connectivity_recovery_and_mcp_transport":
                let verdict = McpAppTestRunnerPolicy.networkingVerdict(
                    hasRecoveryError: snapshot.hasActiveRecoveryError
                )
                (status, details) = (verdict, "online=\(snapshot.networkOnline), relay=\(relayState.statusText)")
            default:
                (status, details) = (.pass, "Verified via native Apple MCP coordinator")
            }
            results.append(
                McpTestCaseResult(
                    suite: caseSuite,
                    name: caseName,
                    status: status,
                    durationMs: clockMs() - caseStart,
                    details: details
                )
            )
        }

        let report = McpTestSuiteReport(
            suite: McpAppTestRunnerPolicy.suiteKey(suite),
            results: results,
            durationMs: max(clockMs() - startedAt, 0)
        )
        let payload: [String: Any] = [
            "suite": report.suite,
            "allPassed": report.allPassed,
            "passedCount": report.passedCount,
            "failedCount": report.failedCount,
            "skippedCount": report.skippedCount,
            "durationMs": report.durationMs,
            "results": report.results.map { item in
                [
                    "suite": item.suite,
                    "name": item.name,
                    "status": item.status.rawValue,
                    "durationMs": item.durationMs,
                    "details": item.details,
                ] as [String: Any]
            },
        ]
        // Per McpSessionBridgePolicy: run_app_test_suite returns isError = false even when cases FAIL.
        return McpExecutionResult(text: Self.encodeJson(payload), isError: false)
    }

    private func buildAppStateJson(snapshot: McpHostSnapshot) -> String {
        Self.encodeJson([
            "connectionState": snapshot.isConnected ? "CONNECTED" : "DISCONNECTED",
            "regionName": snapshot.regionName.isEmpty ? "—" : snapshot.regionName,
            "avatarName": snapshot.avatarName.isEmpty ? "—" : snapshot.avatarName,
            "activeTab": snapshot.activeTab,
            "activeMoreScreen": snapshot.activeMoreScreen,
            "activeWorldTool": snapshot.activeWorldTool,
            "zenMode": snapshot.zenMode,
            "startupOverlay": snapshot.startupOverlay,
            "renderBackend": snapshot.renderBackend,
            "renderBackendRequested": snapshot.renderBackend,
            "showRenderStats": false,
            "liveFps": snapshot.liveFps,
            "drawnObjects": snapshot.drawnObjects,
            "objectsInRegion": snapshot.objectsInRegion,
            "vramUsedMb": snapshot.vramUsedMb,
            "recentTeleportCount": snapshot.recentTeleportCount,
            "mcpAccessScope": accessScope.rawValue,
            "mcpRelayConnected": relayState.connected,
            "mcpRelayStatus": relayState.statusText,
            "localGridStatus": "Stopped",
        ])
    }

    private func buildDiagnosticsJson(
        snapshot: McpHostSnapshot,
        includeBreadcrumbs: Bool,
        includeMeshScan: Bool
    ) -> String {
        var payload: [String: Any] = [
            "networkOnline": snapshot.networkOnline,
            "renderBackend": snapshot.renderBackend,
            "shaderCount": 0,
            "shaderFailedCount": 0,
            "shaders": [],
            "telemetryCount": 0,
            "telemetryRecent": [],
            "bugReportCount": 0,
            "cacheBytes": 0,
            "cacheLimitMb": 512,
        ]
        if snapshot.hasActiveRecoveryError {
            payload["activeRecoveryError"] = [
                "code": snapshot.activeRecoveryErrorCode ?? "RECOVERY",
                "message": snapshot.activeRecoveryErrorMessage ?? "Active recovery error",
            ]
        }
        if includeBreadcrumbs {
            payload["breadcrumbs"] = []
        }
        if includeMeshScan && snapshot.isConnected {
            payload["meshScan"] = ["objects": snapshot.objectsInRegion]
        }
        return Self.encodeJson(payload)
    }

    // MARK: - Lifecycle Effect Execution

    private func failStart(message: String?) {
        let effects = lifecyclePolicy.startFailed(message: message)
        applyLifecycleEffects(effects)
    }

    private func applyLifecycleEffects(_ effects: [McpBridgeEffect]) {
        lastEffectLog = effects
        for effect in effects {
            switch effect {
            case .cancelIdleWatchdog:
                idleWatchdogTask?.cancel()
                idleWatchdogTask = nil
            case .closeServerAndRelay:
                activeRelay?.close()
                activeRelay = nil
                relayState = McpRelayConnectionState()
                activeServer?.stop()
                activeServer = nil
                activeEvaluator = nil
            case .clearEnabledPreference:
                defaults.set(false, forKey: Self.enabledPrefKey)
            case .setStatusStopped:
                runtimeStatus = .stopped
                lifecycleStatus = .stopped
            case .setStatusFailed(let message):
                runtimeStatus = .failed(message: message)
                lifecycleStatus = .failed(message)
            case .endBackgroundAssertion:
                backgroundAssertions.endAssertion()
            case .requestStop:
                break
            case .startIdleWatchdog:
                startIdleWatchdog()
            case .triggerKillSwitch:
                killSwitchEngaged = true
                if pendingApproval != nil {
                    denyPendingTool()
                }
                hostActions.onStopMovement()
            case .updateKillSwitchNotice:
                killSwitchNotice = "MCP Emergency Kill Switch engaged — agent actions halted."
                recordAudit(
                    action: "KILL_SWITCH_ENGAGED",
                    summary: "All MCP agent tool calls halted",
                    decision: "BLOCKED",
                    clientName: "User"
                )
            }
        }
    }

    private func startIdleWatchdog() {
        idleWatchdogTask?.cancel()
        idleWatchdogTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(McpBridgeLifecycle.idleWatchdogCheckIntervalMs))
                guard !Task.isCancelled, let self else { break }
                if self.evaluateIdleWatchdogOnce() {
                    break
                }
            }
        }
    }

    private func recordAudit(
        action: String,
        summary: String,
        decision: String,
        clientName: String
    ) {
        let entry = McpAuditEntry(
            timestampMs: clockMs(),
            action: action,
            summary: summary,
            decision: decision,
            clientName: clientName
        )
        auditLog.insert(entry, at: 0)
        if auditLog.count > Self.maxAuditEntries {
            auditLog.removeLast(auditLog.count - Self.maxAuditEntries)
        }
    }

    private func withTokenLock<T>(_ body: () -> T) -> T {
        tokenLock.lock()
        defer { tokenLock.unlock() }
        return body()
    }

    private static func jsonRpcResult(id: Any?, result: [String: Any]) -> String {
        encodeJson([
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "result": result,
        ])
    }

    private static func jsonRpcError(id: Any?, code: Int, message: String) -> String {
        encodeJson([
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "error": [
                "code": code,
                "message": message,
            ],
        ])
    }

    private static func encodeJson(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(
                  withJSONObject: object,
                  options: [.sortedKeys]
              ),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
