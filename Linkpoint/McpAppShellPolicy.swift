// McpAppShellPolicy.swift — Mirror cycle 446 (iOS leg, STAGED behind s896)
//
// Android 5959400e1f409846bf418f3b11eb1c38b9743f84 sub-chunk B APP-SHELL
// ONLY: McpOkHttpRelayClient (+194 new), McpAppTestRunner (+308 new),
// McpSessionBridgeImpl (+801/-4), McpBridgeService (+119/-20, residual
// only — PR80 / cycle 436 lifecycle credited, NOT re-mirrored),
// ViewerHost (+193/-6). Sub-chunk A is cycle 445 (McpRelayCorePolicy:
// McpAccessScope, McpPermissionProfile, McpExecutionResult,
// McpRelayProtocol, McpCatalogPins live there — land 445 before 446,
// types are referenced, never redefined). C-E not mirrored.
//
// iOS translation (touch, single-window, safe areas, strict lifecycle /
// background limits, iOS entitlements/sandbox): pure-Foundation policy
// only. No URLSessionWebSocketTask, socket, foreground service, or
// background listener is created or implied — iOS has no MCP surface
// in-tree yet (grep clean), so this is honestly UNWIRED. Android's
// OkHttp + dataSync FGS + persistent notification have no iOS analogue:
// wiring is foreground-only (scenePhase suspension must cancel the
// relay; reconnect only while active), token in Keychain, navigation
// state drives the single SwiftUI window inside safe areas.
// Apple proof pending (no Xcode): UNVERIFIED-ON-APPLE.

import Foundation

// MARK: - McpOkHttpRelayClient delta (relay client policy)

/// Typed relay status so consumers can localize it; the relay
/// client has no locale (mirror cycle 837, Android 97b913b3).
/// `englishText` preserves the historical English
/// `McpRelayConnectionState.statusText` seam for tests/logs/
/// diagnostics. `detail` carries an already-formatted message
/// (a pre-localized off-scope label) shown as-is; `validation`
/// carries a typed URL validation kind (session 1667).
public enum McpRelayStatus: Equatable {
    case off
    case connecting
    case connected
    case disconnected
    case closedRetry(code: Int, delaySec: Int64)
    case reconnectingRetry(detail: String, delaySec: Int64)
    case detail(String)
    case validation(McpUrlValidationReason)

    public var englishText: String {
        switch self {
        case .off:
            return "Off"
        case .connecting:
            return "Connecting to internet relay\u{2026}"
        case .connected:
            return "Connected via encrypted WSS relay"
        case .disconnected:
            return "Disconnected"
        case .closedRetry(let code, let delaySec):
            return "Relay closed (\(code)) \u{00B7} "
                + "retry in \(delaySec)s"
        case .reconnectingRetry(let detail, let delaySec):
            return "Reconnecting (\(detail))\u{2026} \u{00B7} "
                + "retry in \(delaySec)s"
        case .detail(let text):
            return text
        case .validation(let kind):
            return kind.englishText
        }
    }
}

/// Live connection state. Defaults exact: inactive, disconnected,
/// empty URL, "Off".
public struct McpRelayConnectionState: Equatable {
    public var active: Bool
    public var connected: Bool
    public var relayUrl: String
    public var statusText: String
    public var status: McpRelayStatus

    public init(active: Bool = false, connected: Bool = false,
                relayUrl: String = "", statusText: String = "Off",
                status: McpRelayStatus = .off) {
        self.active = active
        self.connected = connected
        self.relayUrl = relayUrl
        self.statusText = statusText
        self.status = status
    }
}

public enum McpRelayClientPolicy {
    // Android worker pool: fixed 4 daemon threads
    // "linkpoint-mcp-relay-worker"; single daemon scheduler
    // "linkpoint-mcp-relay-retry". Frames dispatch OFF the socket
    // callback so approval waits never stall keepalive pings.
    public static let workerThreadCount = 4
    public static let workerThreadName = "linkpoint-mcp-relay-worker"
    public static let retryThreadName = "linkpoint-mcp-relay-retry"
    // OkHttp defaults: connect 15 s, read timeout 0 (no timeout),
    // ping interval 25 s, retryOnConnectionFailure true.
    // iOS analogue at wiring: URLSessionWebSocketTask ping cadence.
    public static let connectTimeoutSeconds = 15
    public static let readTimeoutMillis = 0
    public static let pingIntervalSeconds = 25
    public static let retryOnConnectionFailure = true
    public static let closeCodeNormal = 1000
    public static let allowUnenvelopedOnAuthenticatedSocket = true
    public static let defaultClientName = "Internet WSS Relay"
    public static let authorizationHeader = "Authorization"
    public static let protocolHeader = "X-Linkpoint-Mcp-Protocol"
    // Bearer token rides the handshake header only, never logged.
    public static func authorizationValue(bearerToken: String) -> String {
        return "Bearer " + bearerToken
    }

    // Hello frame sent on open, without credentials (auth verified at
    // upgrade / per-envelope). Protocol version from cycle 445 pins.
    public static func helloFrame() -> String {
        return "{\"type\":\"linkpoint_ready\",\"protocolVersion\":\""
            + McpCatalogPins.protocolVersion + "\"}"
    }

    /// start(): validate first. Invalid -> publish inactive state with
    /// the RAW url + exact reason, then throw that reason. Valid ->
    /// remember normalized URL and dial.
    public enum StartOutcome: Equatable {
        case invalid(state: McpRelayConnectionState, throwReason: String)
        case dial(validatedUrl: String)
    }

    public static func start(rawRelayUrl: String) -> StartOutcome {
        switch McpRelayProtocol.validateRelayUrl(rawRelayUrl) {
        case .invalid(let reason, let kind):
            let state = McpRelayConnectionState(
                active: false, connected: false,
                relayUrl: rawRelayUrl, statusText: reason,
                status: .validation(kind)
            )
            return .invalid(state: state, throwReason: reason)
        case .valid(let normalizedUrl, _, _, _):
            return .dial(validatedUrl: normalizedUrl)
        }
    }

    /// dial() is a no-op once closed; otherwise publishes connecting.
    public static func dialState(closed: Bool,
                                 validatedUrl: String) -> McpRelayConnectionState? {
        if closed { return nil }
        return McpRelayConnectionState(
            active: true, connected: false, relayUrl: validatedUrl,
            statusText: McpRelayStatus.connecting.englishText,
            status: .connecting
        )
    }

    public enum OpenOutcome: Equatable {
        case closeImmediately(code: Int, reason: String)
        case connected(state: McpRelayConnectionState, helloFrame: String,
                       resetReconnectAttempt: Bool)
    }

    public static func onOpen(closed: Bool,
                              validatedUrl: String) -> OpenOutcome {
        if closed {
            return .closeImmediately(code: closeCodeNormal,
                                     reason: "Service stopped")
        }
        let state = McpRelayConnectionState(
            active: true, connected: true, relayUrl: validatedUrl,
            statusText: McpRelayStatus.connected.englishText,
            status: .connected
        )
        return .connected(state: state, helloFrame: helloFrame(),
                          resetReconnectAttempt: true)
    }

    /// onMessage: dropped when closed; else handled on the worker pool
    /// via cycle-445 frame routing (unenveloped allowed, default
    /// client name above). ReplyText -> send; Rejected -> send its
    /// error text when present; NoReply -> send nothing.
    public static func shouldDispatchMessage(closed: Bool) -> Bool {
        return !closed
    }

    public static func replyText(for outcome: McpRelayFrameOutcome) -> String? {
        switch outcome {
        case .replyText(let text): return text
        case .rejected(_, let errorResponseText): return errorResponseText
        case .noReply: return nil
        }
    }

    /// onClosing: always answer close(1000, nil); schedule reconnect
    /// only when not closed, status "Relay closed (<code>)".
    public static func closingReconnectStatus(closed: Bool,
                                              code: Int) -> String? {
        if closed { return nil }
        return "Relay closed (\(code))"
    }

    /// onFailure: dropped when closed. Code message is "HTTP <code>"
    /// when a response exists, else the error type name, else
    /// "Network error". Status "Reconnecting (<codeMsg>)…".
    public static func failureReconnectStatus(closed: Bool,
                                              httpCode: Int?,
                                              errorTypeName: String?) -> String? {
        if closed { return nil }
        let codeMsg: String
        if let httpCode = httpCode {
            codeMsg = "HTTP \(httpCode)"
        } else if let errorTypeName = errorTypeName {
            codeMsg = errorTypeName
        } else {
            codeMsg = "Network error"
        }
        return "Reconnecting (\(codeMsg))…"
    }

    /// Reconnect backoff: attempt counter increments, capped at 5;
    /// delay = (1 << (attempt-1)) coerced into 2...30 s, i.e.
    /// attempts 1-5 -> 2, 2, 4, 8, 16 s (30 never reached).
    public static func reconnectDelaySeconds(attemptAfterIncrement: Int) -> Int {
        let attempt = min(attemptAfterIncrement, 5)
        let raw = 1 << max(attempt - 1, 0)
        return min(max(raw, 2), 30)
    }

    public static func reconnectState(status: String, attemptAfterIncrement: Int,
                                      validatedUrl: String) -> McpRelayConnectionState {
        let delay = reconnectDelaySeconds(
            attemptAfterIncrement: attemptAfterIncrement
        )
        return McpRelayConnectionState(
            active: true, connected: false, relayUrl: validatedUrl,
            statusText: "\(status) · retry in \(delay)s"
        )
    }

    /// Typed reconnect states (cycle 837): same backoff and
    /// English statusText as `reconnectState(status:)`, but the
    /// status is typed so consumers localize it. The string
    /// helpers above stay for the pinned policy tests.
    public static func closedRetryState(
        code: Int, attemptAfterIncrement: Int,
        validatedUrl: String
    ) -> McpRelayConnectionState {
        let status = McpRelayStatus.closedRetry(
            code: code,
            delaySec: Int64(reconnectDelaySeconds(
                attemptAfterIncrement: attemptAfterIncrement
            ))
        )
        return McpRelayConnectionState(
            active: true, connected: false,
            relayUrl: validatedUrl,
            statusText: status.englishText, status: status
        )
    }

    public static func reconnectingRetryState(
        detail: String, attemptAfterIncrement: Int,
        validatedUrl: String
    ) -> McpRelayConnectionState {
        let status = McpRelayStatus.reconnectingRetry(
            detail: detail,
            delaySec: Int64(reconnectDelaySeconds(
                attemptAfterIncrement: attemptAfterIncrement
            ))
        )
        return McpRelayConnectionState(
            active: true, connected: false,
            relayUrl: validatedUrl,
            statusText: status.englishText, status: status
        )
    }

    /// Failure detail for the typed reconnecting status: same
    /// code-message rule as `failureReconnectStatus`, without
    /// the English wrapper.
    public static func failureReconnectDetail(
        closed: Bool, httpCode: Int?, errorTypeName: String?
    ) -> String? {
        if closed { return nil }
        if let httpCode = httpCode {
            return "HTTP \(httpCode)"
        }
        if let errorTypeName = errorTypeName {
            return errorTypeName
        }
        return "Network error"
    }

    /// close() is idempotent (first caller wins): close socket
    /// (1000, "Stopped"), drop it, shut down scheduler then worker
    /// pool, publish disconnected with the VALIDATED url (empty if
    /// start never validated). Scheduled redial checks closed again.
    public static let closeEffects: [String] = [
        "closeSocket(1000,Stopped)", "clearSocket",
        "shutdownReconnectScheduler", "shutdownWorkerPool",
        "publishDisconnected",
    ]
    public static func disconnectedState(validatedUrl: String) -> McpRelayConnectionState {
        return McpRelayConnectionState(
            active: false, connected: false, relayUrl: validatedUrl,
            statusText: McpRelayStatus.disconnected.englishText,
            status: .disconnected
        )
    }
}

// MARK: - McpAppTestRunner delta (in-app QA suites)

public enum McpTestStatus: String {
    case pass = "PASS"
    case fail = "FAIL"
    case skip = "SKIP"
}

public struct McpTestCaseResult: Equatable {
    public var suite: String
    public var name: String
    public var status: McpTestStatus
    public var durationMs: Int64
    public var details: String

    public init(suite: String, name: String, status: McpTestStatus,
                durationMs: Int64, details: String) {
        self.suite = suite
        self.name = name
        self.status = status
        // Android clamps per-case duration at >= 0.
        self.durationMs = max(durationMs, 0)
        self.details = details
    }
}

public struct McpTestSuiteReport: Equatable {
    public var suite: String
    public var passedCount: Int
    public var failedCount: Int
    public var skippedCount: Int
    public var durationMs: Int64
    public var results: [McpTestCaseResult]

    public init(suite: String, results: [McpTestCaseResult],
                durationMs: Int64) {
        self.suite = suite
        self.results = results
        self.passedCount = results.filter { $0.status == .pass }.count
        self.failedCount = results.filter { $0.status == .fail }.count
        self.skippedCount = results.filter { $0.status == .skip }.count
        self.durationMs = durationMs
    }

    /// allPassed is failedCount == 0 (skips do not fail the suite).
    public var allPassed: Bool { return failedCount == 0 }

    /// JSON keys exact, in Android order.
    public static let jsonKeys: [String] = [
        "suite", "allPassed", "passedCount", "failedCount",
        "skippedCount", "durationMs", "results",
    ]
    public static let resultJsonKeys: [String] = [
        "suite", "name", "status", "durationMs", "details",
    ]
}

public enum McpAppTestRunnerPolicy {
    /// Suite key: trim + lowercase, empty -> "all". Unknown keys run
    /// zero cases (report still returned, allPassed true).
    public static func suiteKey(_ suite: String) -> String {
        let key = suite.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return key.isEmpty ? "all" : key
    }

    /// Case inventory in execution order. "shaders" is an alias that
    /// runs the renderer suite (cases still labelled "renderer").
    /// Networking grid probe runs only when includeNetworkProbe.
    public static func cases(suite: String,
                             includeNetworkProbe: Bool) -> [(String, String)] {
        let key = suiteKey(suite)
        let all = key == "all"
        var out: [(String, String)] = []
        if all || key == "security" {
            out.append(("security", "bearer_token_entropy"))
            out.append(("security", "world_build_confirmation_floor"))
            out.append(("security", "internet_url_ssrf_and_tls_guards"))
        }
        if all || key == "storage" {
            out.append(("storage", "cache_manager_and_disk_quotas"))
            out.append(("storage", "graphics_preset_and_slurl_codecs"))
        }
        if all || key == "teleport_history" {
            out.append(("teleport_history", "history_merge_filter_and_codec"))
        }
        if all || key == "renderer" || key == "shaders" {
            out.append(("renderer", "render_backend_preflight"))
            out.append(("renderer", "mobile_filamat_shader_compilation"))
            out.append(("renderer", "live_world_render_stats"))
        }
        if all || key == "navigation" {
            out.append(("navigation", "ui_route_walkthrough"))
        }
        if all || key == "session" {
            out.append(("session", "live_session_and_mesh_scan"))
        }
        if all || key == "networking" {
            out.append(("networking", "connectivity_recovery_and_mcp_transport"))
            if includeNetworkProbe {
                out.append(("networking", "grid_info_live_probe"))
            }
        }
        return out
    }

    /// A throwing case is FAIL "<Type>: <message|unexpected failure>".
    public static func exceptionDetails(typeName: String,
                                        message: String?) -> String {
        return typeName + ": " + (message ?? "unexpected failure")
    }

    // security/bearer_token_entropy: PASS iff token length >= 22.
    public static let minBearerTokenLength = 22
    public static func bearerTokenVerdict(length: Int) -> (McpTestStatus, String) {
        if length >= minBearerTokenLength {
            return (.pass, "256-bit Bearer token present (\(length) URL-safe chars)")
        }
        return (.fail, "Bearer token length \(length) is shorter than minimum 22 chars")
    }

    // security/world_build_confirmation_floor: set rez_prim ALLOW,
    // read back (must clamp to ASK), restore previous permission.
    public static let confirmationFloorTool = "rez_prim"
    public static func confirmationFloorVerdict(clamped: McpToolPermission,
                                                previous: McpToolPermission) -> (McpTestStatus, String) {
        if clamped == .ask {
            return (.pass, "Confirmation floor clamped ALLOW -> ASK and restored \(previous.rawValue)")
        }
        return (.fail, "Expected ASK confirmation floor on rez_prim, got \(clamped.rawValue)")
    }

    // security/internet_url_ssrf_and_tls_guards: cleartext ws relay
    // invalid, metadata public URL invalid, wss valid, https public
    // valid and normalized to end "/mcp" (cycle-445 validators).
    public static func urlGuardVerdict() -> (McpTestStatus, String) {
        let cleartext = McpRelayProtocol.validateRelayUrl("ws://relay.example.com/mcp")
        let metadata = McpRelayProtocol.validatePublicEndpointUrl("https://169.254.169.254/latest")
        let wss = McpRelayProtocol.validateRelayUrl("wss://relay.example.com/ws")
        let https = McpRelayProtocol.validatePublicEndpointUrl("https://mcp.example.com")
        var httpsOk = false
        if case .valid(let normalizedUrl, _, _, _) = https {
            httpsOk = normalizedUrl.hasSuffix("/mcp")
        }
        let cleartextInvalid: Bool
        if case .invalid = cleartext { cleartextInvalid = true } else { cleartextInvalid = false }
        let metadataInvalid: Bool
        if case .invalid = metadata { metadataInvalid = true } else { metadataInvalid = false }
        let wssValid: Bool
        if case .valid = wss { wssValid = true } else { wssValid = false }
        if cleartextInvalid && metadataInvalid && wssValid && httpsOk {
            return (.pass, "Rejected cleartext ws:// + metadata IP; normalized https public URL")
        }
        return (.fail, "URL guard mismatch")
    }

    // storage/cache_manager_and_disk_quotas: quota MB * 1024 * 1024
    // must be > 0 and used bytes >= 0.
    public static func cacheVerdict(totalBytesUsed: Int64, bucketCount: Int,
                                    limitMb: Int) -> (McpTestStatus, String) {
        let quota = Int64(limitMb) * 1024 * 1024
        if quota > 0 && totalBytesUsed >= 0 {
            return (.pass, "Cache=\(totalBytesUsed)B across \(bucketCount) buckets (cap=\(limitMb)MB)")
        }
        return (.fail, "Invalid cache overview state: \(totalBytesUsed)B")
    }

    // storage/graphics_preset_and_slurl_codecs: preset named "mcp-qa"
    // round-trips to 1 entry; SLURL secondlife://Ahern/128/64/32
    // parses region Ahern, x 128. Codec/parser are wiring seams.
    public static let codecPresetName = "mcp-qa"
    public static let codecSlurl = "secondlife://Ahern/128/64/32"

    // teleport_history/history_merge_filter_and_codec fixture:
    // A/B same region+handle near-identical coords (dedupe), C other
    // region; merged 2, filter "harbor" -> Harbor Beta, codec 2.
    // Entry/filter/codec types are sub-chunk D seams, pinned here.
    public static let teleportFixture: [String] = [
        "Sandbox Alpha|101|10|20|30|1000",
        "Sandbox Alpha|101|10.4|20.1|30|2000",
        "Harbor Beta|202|64|64|22|3000",
    ]
    public static let teleportFilterQuery = "harbor"

    // renderer/render_backend_preflight always PASSes with the
    // active/requested backend + GLES version (iOS: Metal — the
    // version fields are wiring-time translations, not faked here).
    // renderer/mobile_filamat_shader_compilation: PASS iff no record
    // has a non-blank error; empty records PASS ("0 compiled").
    public static func shaderVerdict(recordNames: [String],
                                     failedNames: [String]) -> (McpTestStatus, String) {
        if failedNames.isEmpty {
            if recordNames.isEmpty {
                return (.pass, "No shader compilation errors (0 compiled so far)")
            }
            let joined = recordNames.joined(separator: ", ")
            return (.pass, "All \(recordNames.count) .filamat shaders compiled cleanly (\(joined))")
        }
        let joined = failedNames.joined(separator: ", ")
        return (.fail, "Failed shaders: \(joined)")
    }

    // renderer/live_world_render_stats: SKIP disconnected; PASS iff
    // drawn <= objectsInRegion or objectsInRegion == 0.
    public static func renderStatsVerdict(connected: Bool, drawn: Int,
                                          objectsInRegion: Int) -> McpTestStatus {
        if !connected { return .skip }
        if drawn <= objectsInRegion || objectsInRegion == 0 { return .pass }
        return .fail
    }

    // navigation/ui_route_walkthrough: 40 ms between steps.
    // Connected: tabs CHAT PEOPLE RADAR MAP MORE WORLD (zen off),
    // then MORE/SETTINGS, MORE/DIAGNOSTICS; restore previous route
    // (tab/more/tool/zen, clearMore when previous more was nil) iff
    // restoreOriginalRoute. Disconnected: startup overlays SETTINGS
    // DEVELOPER_SETTINGS DIAGNOSTICS MCP_AGENT; restore previous
    // overlay iff restoreOriginalRoute. Always PASS unless throw.
    public static let navigationStepDelayMs: Int64 = 40
    public static let connectedTabWalk: [String] = [
        "CHAT", "PEOPLE", "RADAR", "MAP", "MORE", "WORLD",
    ]
    public static let connectedMoreWalk: [String] = ["SETTINGS", "DIAGNOSTICS"]
    public static let disconnectedOverlayWalk: [String] = [
        "SETTINGS", "DEVELOPER_SETTINGS", "DIAGNOSTICS", "MCP_AGENT",
    ]

    // session/live_session_and_mesh_scan: SKIP disconnected; PASS iff
    // region present and avatar x/y finite within 0...256.
    public static func sessionVerdict(connected: Bool, hasRegion: Bool,
                                      x: Double, y: Double) -> McpTestStatus {
        if !connected { return .skip }
        if hasRegion && x.isFinite && y.isFinite
            && x >= 0 && x <= 256 && y >= 0 && y <= 256 {
            return .pass
        }
        return .fail
    }

    // networking/connectivity_recovery_and_mcp_transport: FAIL iff an
    // active recovery error exists, else PASS with online/MCP status
    // class/relay status text. grid_info_live_probe (opt-in): PASS
    // iff probe error blank; status indicator, else description,
    // else "ok".
    public static func networkingVerdict(hasRecoveryError: Bool) -> McpTestStatus {
        return hasRecoveryError ? .fail : .pass
    }

    public static func gridProbeStatus(indicator: String,
                                       description: String) -> String {
        if !indicator.isEmpty { return indicator }
        if !description.isEmpty { return description }
        return "ok"
    }
}

// MARK: - McpSessionBridgeImpl delta (tool/resource dispatch policy)

public enum McpSessionBridgePolicy {
    /// New tool routes added by sub-chunk B (existing routes
    /// untouched except stop_movement + rez_prim below).
    public static let newTools: [String] = [
        "get_app_state", "get_app_diagnostics", "list_saved_accounts",
        "navigate_app", "manage_session", "configure_viewer_settings",
        "capture_viewport_and_scene", "run_app_test_suite",
        "assert_app_state", "control_movement",
        "teleport_history_action", "send_social_message",
        "wear_or_detach_inventory",
    ]
    /// New resources; diagnostics resource pins breadcrumbs true,
    /// mesh scan false.
    public static let newResources: [String] = [
        "linkpoint://app/state", "linkpoint://app/diagnostics",
        "linkpoint://app/render-stats",
    ]

    // Argument defaults: get_app_diagnostics includeBreadcrumbs true,
    // includeMeshScan false; run_app_test_suite suite "all" (blank
    // too), includeNetworkProbe false, restoreOriginalRoute true,
    // result isError false even when cases FAIL;
    // capture_viewport_and_scene includeScene/includeSnapshot true,
    // resolveMissingNames false.
    public static func diagnosticsArgs(includeBreadcrumbs: Bool?,
                                       includeMeshScan: Bool?) -> (Bool, Bool) {
        return (includeBreadcrumbs ?? true, includeMeshScan ?? false)
    }

    public static func testSuiteArgs(suite: String?,
                                     includeNetworkProbe: Bool?,
                                     restoreOriginalRoute: Bool?) -> (String, Bool, Bool) {
        let trimmed = (suite ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return (trimmed.isEmpty ? "all" : trimmed,
                includeNetworkProbe ?? false,
                restoreOriginalRoute ?? true)
    }

    public static func captureArgs(includeScene: Bool?,
                                   includeSnapshot: Bool?,
                                   resolveMissingNames: Bool?) -> (Bool, Bool, Bool) {
        return (includeScene ?? true, includeSnapshot ?? true,
                resolveMissingNames ?? false)
    }

    /// stop_movement delta: stop waypoint ("Stopped by MCP agent"),
    /// and when CONNECTED also zero movement (fly false, not
    /// autopilot). Result text exact.
    public static let stopMovementText = "Avatar movement and autopilot stopped."
    public static let stopWaypointReason = "Stopped by MCP agent"

    /// rez_prim shape delta: prism + torus added; error lists all 5.
    public static let rezPrimShapes: [String] = [
        "box", "sphere", "cylinder", "prism", "torus",
    ]
    public static func rezPrimShapeError(_ shape: String) -> String {
        return "Unsupported shape '\(shape)'. Use box, sphere, cylinder, prism, or torus."
    }

    // navigate_app: tab/moreScreen/worldTool/startupOverlay are
    // trimmed + uppercased; zenMode boolean. Only tab + overlay are
    // validated (more/tool pass through). moreScreen "NONE" clears;
    // a non-blank moreScreen with no tab implies tab MORE.
    public static let validTabs: [String] = [
        "CHAT", "PEOPLE", "RADAR", "MAP", "WORLD", "MORE",
    ]
    public static let validOverlays: [String] = [
        "NONE", "SETTINGS", "CONTROLS", "DEVELOPER_SETTINGS",
        "DIAGNOSTICS", "MCP_AGENT",
    ]
    public struct NavigateDecision: Equatable {
        public var error: String?
        public var tab: String?
        public var moreScreen: String?
        public var clearMoreScreen: Bool
        public var worldTool: String?
        public var zenMode: Bool?
        public var startupOverlay: String?
    }

    private static func upperTrimmed(_ raw: String?) -> String? {
        guard let raw = raw else { return nil }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
    }

    public static func navigate(tab: String?, moreScreen: String?,
                                worldTool: String?, zenMode: Bool?,
                                startupOverlay: String?) -> NavigateDecision {
        let rawTab = upperTrimmed(tab)
        let rawMore = upperTrimmed(moreScreen)
        let rawTool = upperTrimmed(worldTool)
        let rawOverlay = upperTrimmed(startupOverlay)
        if let rawTab = rawTab, !validTabs.contains(rawTab) {
            return NavigateDecision(
                error: "Unknown tab '\(rawTab)'. Use one of: "
                    + validTabs.joined(separator: ", "),
                tab: nil, moreScreen: nil, clearMoreScreen: false,
                worldTool: nil, zenMode: nil, startupOverlay: nil
            )
        }
        if let rawOverlay = rawOverlay, !validOverlays.contains(rawOverlay) {
            return NavigateDecision(
                error: "Unknown startupOverlay '\(rawOverlay)'. Use one of: "
                    + validOverlays.joined(separator: ", "),
                tab: nil, moreScreen: nil, clearMoreScreen: false,
                worldTool: nil, zenMode: nil, startupOverlay: nil
            )
        }
        let clearMore = rawMore == "NONE"
        let moreBlank = (rawMore ?? "").isEmpty
        let effectiveTab = (!moreBlank && rawTab == nil) ? "MORE" : rawTab
        return NavigateDecision(
            error: nil, tab: effectiveTab,
            moreScreen: clearMore ? nil : rawMore,
            clearMoreScreen: clearMore, worldTool: rawTool,
            zenMode: zenMode, startupOverlay: rawOverlay
        )
    }

    /// navigate_app result JSON keys exact.
    public static let navigateResultKeys: [String] = [
        "navigated", "connectionState", "activeTab", "activeMoreScreen",
        "activeWorldTool", "zenMode", "startupOverlay",
    ]

    // manage_session: action trimmed + lowercased; gridKey /
    // residentName / startLocation trimmed; password NOT trimmed
    // (default ""); shareable default false.
    public static let manageSessionActions: [String] = [
        "start_local_grid", "stop_local_grid", "logout", "switch_alt",
        "login_saved", "login_credentials",
    ]
    public static func manageSessionError(_ action: String) -> String {
        return "Unsupported manage_session action '\(action)'. Use login_saved, login_credentials, switch_alt, logout, start_local_grid, or stop_local_grid."
    }

    // start_local_grid: poll status up to 15 x 100 ms (early Hosting/
    // Failed skips remaining delays); Hosting -> {status,loginUrl,
    // shareable}; Failed -> error "Local grid failed: <message>";
    // else {"status":"Starting","shareable":<bool>}. Local grid is a
    // seam (no iOS local-region server implied).
    public static let localGridPollCount = 15
    public static let localGridPollDelayMs: Int64 = 100
    public static let stopLocalGridText = "Local region server stopped."
    // logout: DISCONNECTED -> "Already disconnected."; else logout +
    // "Logout initiated." (no connected check beyond that).
    // switch_alt: first account matching residentName (case-
    // insensitive, nil = any) AND gridKey (same); none -> error;
    // ToS not accepted for its grid -> error; else switch.
    // login_saved: must be DISCONNECTED; same match; saved password
    // must be non-empty (Android Keystore; iOS Keychain at wiring);
    // ToS accepted; login remember=true, start = arg or account's,
    // mfaToken="", savePassword=true, tosAccepted=true.
    // login_credentials: must be DISCONNECTED; residentName non-blank
    // and password non-empty required (checked in that order); grid
    // = arg or current pref; ToS accepted; login remember=true,
    // start = arg or pref, mfaToken="", savePassword=false.
    public static let loginMfaToken = ""
    public static let loginRemember = true
    public static func accountMatches(residentNameArg: String?,
                                      gridKeyArg: String?,
                                      residentName: String,
                                      gridKey: String) -> Bool {
        let nameOk = residentNameArg == nil
            || residentName.lowercased() == residentNameArg!.lowercased()
        let gridOk = gridKeyArg == nil
            || gridKey.lowercased() == gridKeyArg!.lowercased()
        return nameOk && gridOk
    }

    // configure_viewer_settings: fields applied in this order, each
    // appending "<field>=<value>" to the applied list; unknown
    // renderBackend/graphicsPreset abort with error BEFORE later
    // fields (earlier fields already applied); empty applied list
    // is an error; success "Updated settings: a, b".
    public static let settingsFieldOrder: [String] = [
        "renderBackend", "graphicsPreset", "showRenderStats",
        "developerMode", "performanceMonitor", "drawDistanceMeters",
        "palette", "layout", "rlvaEnabled", "miniMapVisible",
        "aoEnabled", "localHoverHeight",
    ]
    // renderBackend aliases: filament|pbr -> FILAMENT; gles|
    // opengl_es|opengles|lumiya -> OPENGL_ES; else match key/name
    // case-insensitively. iOS is Filament/Metal only — the GLES
    // branch is pinned as contract, wiring maps or rejects honestly.
    public static func renderBackendAlias(_ raw: String) -> String? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() {
        case "filament", "pbr": return "FILAMENT"
        case "gles", "opengl_es", "opengles", "lumiya": return "OPENGL_ES"
        default: return nil
        }
    }

    public static func renderBackendError(_ raw: String) -> String {
        return "Unknown renderBackend '\(raw)'. Use 'filament' or 'opengl_es'."
    }

    public static func graphicsPresetError(_ raw: String) -> String {
        return "Unknown graphicsPreset '\(raw)'. Use low, medium, high, ultra, or recommended."
    }

    // graphicsPreset matches key/name/label case-insensitively.
    // drawDistanceMeters clamped 32...512, applied as Int.
    // palette/layout applied value is the host's resulting value.
    // localHoverHeight syncs immediately; applied is host value.
    public static func clampDrawDistance(_ meters: Double) -> Double {
        return min(max(meters, 32), 512)
    }

    public static let noSettingsText = "No recognized setting fields were supplied."

    // capture_viewport_and_scene payload keys; sceneMarkdown capped
    // at 16_000 chars and only when includeScene; imageBase64 only
    // when includeSnapshot and JPEG bytes non-empty; mime defaults
    // "image/jpeg" when image present, else nil.
    public static let capturePayloadKeys: [String] = [
        "sceneObjectCount", "sceneDrawnCount", "hasViewportImage",
        "imageWidthPx", "imageHeightPx", "activeBackend",
        "sceneMarkdown",
    ]
    public static let sceneMarkdownCap = 16_000
    public static func captureMime(hasImage: Bool,
                                   snapshotMime: String?) -> String? {
        if !hasImage { return nil }
        return snapshotMime ?? "image/jpeg"
    }

    // assert_app_state: optional expectations compared
    // case-insensitively (region: contains); actual region defaults
    // "—", more defaults "NONE"; backend matches key/shortLabel/name;
    // requireZeroShaderErrors / requireNoActiveRecoveryError only
    // when exactly true. Result {passed, actual{...}, failures[]},
    // isError = !passed.
    public static let assertActualKeys: [String] = [
        "connectionState", "activeTab", "activeMoreScreen",
        "regionName", "renderBackend",
    ]
    public static func assertFailures(
        expectedConnectionState: String?, actualConnectionState: String,
        expectedTab: String?, actualTab: String,
        expectedMoreScreen: String?, actualMoreScreen: String,
        expectedRegionContains: String?, actualRegion: String,
        expectedRenderBackend: String?, backendKey: String,
        backendShortLabel: String, backendName: String,
        requireZeroShaderErrors: Bool, failedShaderNames: [String],
        requireNoActiveRecoveryError: Bool,
        recoveryError: (code: String, message: String)?
    ) -> [String] {
        var failures: [String] = []
        func nonBlank(_ raw: String?) -> String? {
            guard let raw = raw else { return nil }
            let trimmed = raw.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            return trimmed.isEmpty ? nil : trimmed
        }
        if let exp = nonBlank(expectedConnectionState),
           actualConnectionState.lowercased() != exp.lowercased() {
            failures.append("Expected connectionState=\(exp) but was \(actualConnectionState)")
        }
        if let exp = nonBlank(expectedTab),
           actualTab.lowercased() != exp.lowercased() {
            failures.append("Expected activeTab=\(exp) but was \(actualTab)")
        }
        if let exp = nonBlank(expectedMoreScreen),
           actualMoreScreen.lowercased() != exp.lowercased() {
            failures.append("Expected activeMoreScreen=\(exp) but was \(actualMoreScreen)")
        }
        if let exp = nonBlank(expectedRegionContains),
           !actualRegion.lowercased().contains(exp.lowercased()) {
            failures.append("Expected regionName containing '\(exp)' but was '\(actualRegion)'")
        }
        if let exp = nonBlank(expectedRenderBackend) {
            let matches = backendKey.lowercased() == exp.lowercased()
                || backendShortLabel.lowercased() == exp.lowercased()
                || backendName.lowercased() == exp.lowercased()
            if !matches {
                failures.append("Expected renderBackend=\(exp) but was \(backendShortLabel)")
            }
        }
        if requireZeroShaderErrors && !failedShaderNames.isEmpty {
            let joined = failedShaderNames.joined(separator: ", ")
            failures.append("Found \(failedShaderNames.count) failed shader(s): \(joined)")
        }
        if requireNoActiveRecoveryError, let recoveryError = recoveryError {
            failures.append("Active recovery error [\(recoveryError.code)]: \(recoveryError.message)")
        }
        return failures
    }

    // control_movement: CONNECTED required (checked BEFORE hover);
    // hoverHeightMeters applied (sync immediately) before action
    // validation; fly defaults to current flying state; durationMs
    // clamped 50...3000 when present.
    public struct MovementDecision: Equatable {
        public var error: String?
        public var forward: Int
        public var strafe: Int
        public var up: Int
        public var turn: Int
        public var fly: Bool
        public var isStop: Bool
    }

    public static func movement(action rawAction: String,
                                flyRequested: Bool) -> MovementDecision {
        let action = rawAction.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).lowercased()
        var forward = 0
        var strafe = 0
        var up = 0
        var turn = 0
        var fly = flyRequested
        switch action {
        case "forward": forward = 1
        case "back", "backward": forward = -1
        case "left", "strafe_left": strafe = 1
        case "right", "strafe_right": strafe = -1
        case "up", "ascend": up = 1; fly = true
        case "down", "descend": up = -1
        case "turn_left": turn = 1
        case "turn_right": turn = -1
        case "fly_on": fly = true
        case "fly_off": fly = false
        case "stop":
            return MovementDecision(error: nil, forward: 0, strafe: 0,
                                    up: 0, turn: 0, fly: false,
                                    isStop: true)
        default:
            return MovementDecision(
                error: "Unsupported action '\(action)'. Use forward, back, left, right, up, down, turn_left, turn_right, fly_on, fly_off, or stop.",
                forward: 0, strafe: 0, up: 0, turn: 0, fly: fly,
                isStop: false
            )
        }
        return MovementDecision(error: nil, forward: forward,
                                strafe: strafe, up: up, turn: turn,
                                fly: fly, isStop: false)
    }

    // After mapping: fly && !rlva.canFly -> error. Timed move (any
    // axis non-zero + duration) delays, then zeroes axes keeping
    // fly, "Executed movement '<action>' for <ms>ms (fly=<bool>)";
    // otherwise "Applied locomotion '<action>' (fly=<bool>)".
    // stop: stop waypoint + zero movement fly=false, "Movement stopped."
    public static let flyRestrictedText = "Flying is restricted by active RLVa @fly lock."
    public static let movementStoppedText = "Movement stopped."
    public static func clampDurationMs(_ ms: Int64) -> Int64 {
        return min(max(ms, 50), 3000)
    }

    // teleport_history_action: list (query default "", entries
    // index/regionName/x/y/z as Int/timestampMs, count), back,
    // forward, home, teleport_recent. back/forward/recent need
    // CONNECTED + canTeleportLocation; home needs CONNECTED and
    // (canTeleportLandmark || canTeleportLocation) — blocked only
    // when BOTH false. teleport_recent target: index, else
    // regionName/query filter first, else most recent.
    public static let teleportHistoryActions: [String] = [
        "list", "back", "forward", "home", "teleport_recent",
    ]
    public static let teleportEntryKeys: [String] = [
        "index", "regionName", "x", "y", "z", "timestampMs",
    ]
    public static func teleportHistoryError(_ action: String) -> String {
        return "Unsupported teleport_history_action '\(action)'. Use list, back, forward, home, or teleport_recent."
    }

    public static func homeTeleportBlocked(canLandmark: Bool,
                                           canLocation: Bool) -> Bool {
        return !canLandmark && !canLocation
    }

    // send_social_message: mode presence|im|group_chat.
    // presence matches name/label case-insensitively (online/away/
    // busy), no CONNECTED check. im/group_chat: CONNECTED, message
    // trimmed + capped 1024 chars, empty is error (checked before
    // target resolution); target UUID parse, else first friend then
    // nearby (im) / first group (group) whose name contains the
    // query case-insensitively; RLVa canSendIm gate; send.
    public static let socialModes: [String] = ["im", "group_chat", "presence"]
    public static let socialMessageCap = 1024
    public static func cappedSocialMessage(_ raw: String?) -> String {
        let trimmed = (raw ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return String(trimmed.prefix(socialMessageCap))
    }

    public static func socialModeError(_ mode: String) -> String {
        return "Unsupported social mode '\(mode)'. Use im, group_chat, or presence."
    }

    // wear_or_detach_inventory: CONNECTED required; action
    // wear_item|detach_item|wear_outfit; item/folder UUID parse;
    // query trimmed default ""; replaceOutfit default true.
    // wear_item: item by UUID else first name-contains query; none
    // is error; attach. detach_item: same lookup, but a UUID with
    // no local item still detaches by UUID; neither is error.
    // wear_outfit: folder by UUID else name-contains; wear with
    // replace flag.
    public static let wearActions: [String] = [
        "wear_item", "detach_item", "wear_outfit",
    ]
    public static func wearActionError(_ action: String) -> String {
        return "Unsupported action '\(action)'. Use wear_item, detach_item, or wear_outfit."
    }

    // JSON builder key inventories (exact Android order).
    public static let appStateKeys: [String] = [
        "connectionState", "regionName", "avatarName", "activeTab",
        "activeMoreScreen", "activeWorldTool", "zenMode",
        "startupOverlay", "renderBackend", "renderBackendRequested",
        "showRenderStats", "liveFps", "drawnObjects",
        "objectsInRegion", "vramUsedMb", "recentTeleportCount",
        "mcpAccessScope", "mcpRelayConnected", "mcpRelayStatus",
        "localGridStatus",
    ]
    // appState defaults: region/avatar "—" (avatar when blank too),
    // more "NONE", localGridStatus simple class name or "Stopped".
    public static let renderStatsKeys: [String] = [
        "engineLabel", "activeBackend", "detectedGles", "fps",
        "targetFps", "frameTimeMs", "objectsInRegion", "drawn",
        "culled", "avatars", "jellyDolls", "attachments",
        "particles", "gpuSkinned", "waterPrims", "meshesPending",
        "meshesFailed", "texturesPending", "vramUsedMb",
        "sunShadowsActive", "dynamicSkyIbl", "iblRebuilds",
        "reflectionsRebuilds", "vsyncStatus", "maxRenderScalePercent",
    ]
    // diagnostics: shaders[] name/source/sizeBytes/compileMs/error?
    // (error omitted when nil); activeRecoveryError omitted when
    // none; telemetryRecent capped 15 (code/category/message);
    // breadcrumbs capped 25, only when requested; meshScan only
    // when requested AND connected.
    public static let diagnosticsKeys: [String] = [
        "networkOnline", "renderBackend", "shaderCount",
        "shaderFailedCount", "shaders", "activeRecoveryError",
        "telemetryCount", "telemetryRecent", "bugReportCount",
        "cacheBytes", "cacheLimitMb", "breadcrumbs", "meshScan",
    ]
    public static let telemetryRecentCap = 15
    public static let breadcrumbsCap = 25
    // savedAccounts: accounts gridKey/gridLabel/residentName/
    // startLocation/lastLoginMs/hasSavedPassword (password itself
    // never emitted); grids = built-in + custom, key/label/loginUrl/
    // tosAccepted; localGrid status + loginUrl/shareable when hosting.
    public static let savedAccountKeys: [String] = [
        "gridKey", "gridLabel", "residentName", "startLocation",
        "lastLoginMs", "hasSavedPassword",
    ]
    public static let gridKeys: [String] = [
        "key", "label", "loginUrl", "tosAccepted",
    ]
}

// MARK: - McpBridgeService delta (RESIDUAL only; cycle 436 credited)

/// Runtime status. Running gains scope (default LAN when lanEnabled
/// else LOOPBACK), localLoopbackUrl (default endpointUrl),
/// publicEndpointUrl, relayUrl. Stopped/Starting/Failed unchanged.
public enum McpRuntimeStatus: Equatable {
    case stopped
    case starting
    case running(endpointUrl: String, lanEnabled: Bool, port: Int,
                 scope: McpAccessScope, localLoopbackUrl: String,
                 publicEndpointUrl: String?, relayUrl: String?)
    case failed(message: String)

    public static func running(endpointUrl: String, lanEnabled: Bool,
                               port: Int) -> McpRuntimeStatus {
        return .running(
            endpointUrl: endpointUrl, lanEnabled: lanEnabled, port: port,
            scope: lanEnabled ? .lan : .loopback,
            localLoopbackUrl: endpointUrl,
            publicEndpointUrl: nil, relayUrl: nil
        )
    }
}

public enum McpBridgeServicePolicy {
    // Intent extras (Android names pinned as contract; iOS wiring
    // carries the same fields through its own start request).
    public static let extraEnabled = "mcp_enabled"
    public static let extraLanEnabled = "mcp_lan_enabled"
    public static let extraScope = "mcp_scope"
    public static let extraPublicUrl = "mcp_public_url"
    public static let extraRelayUrl = "mcp_relay_url"
    public static let extraPort = "mcp_port"
    public static let killSwitchAction = "app.linkpoint.viewer.action.MCP_KILL_SWITCH"
    public static let channelId = "mcp_bridge"
    // Notification channel renamed "Local MCP Agent Server" ->
    // "MCP Agent Server" (no iOS notification analogue; in-app
    // status surface at wiring).
    public static let channelName = "MCP Agent Server"

    /// Scope resolution precedence: valid explicit scope extra >
    /// LAN extra (true LAN / false LOOPBACK) > persisted scope.
    /// An unparseable scope extra falls through, never errors.
    public static func resolveScope(scopeExtra: String?,
                                    hasLanExtra: Bool,
                                    lanExtra: Bool,
                                    persisted: McpAccessScope) -> McpAccessScope {
        if let scopeExtra = scopeExtra,
           let parsed = McpAccessScope(rawValue: scopeExtra) {
            return parsed
        }
        if hasLanExtra {
            return lanExtra ? .lan : .loopback
        }
        return persisted
    }

    /// Pref writes on enabled start: scope + port always; public /
    /// relay URLs only when their extra is present; enabled = true.
    /// (Prefs themselves are sub-chunk C; fields pinned here.)
    public static func prefWrites(hasPublicExtra: Bool,
                                  hasRelayExtra: Bool) -> [String] {
        var writes = ["mcpAccessScope", "mcpPort"]
        if hasPublicExtra { writes.append("mcpPublicEndpointUrl") }
        if hasRelayExtra { writes.append("mcpRelayUrl") }
        writes.append("mcpEnabled")
        return writes
    }

    /// Public URL validated ONLY in REMOTE_PUBLIC with a non-blank
    /// raw URL (cycle-445 validator; invalid throws its reason).
    /// Valid -> normalized URL + allowed public hosts {host}.
    public static func shouldValidatePublicUrl(scope: McpAccessScope,
                                               rawPublicUrl: String) -> Bool {
        return scope == .remotePublic
            && !rawPublicUrl.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty
    }

    /// Advertised host / bind address per scope. LAN advertises the
    /// private LAN address; REMOTE_PUBLIC advertises LAN address or
    /// loopback fallback; both bind 0.0.0.0. LOOPBACK and
    /// INTERNET_RELAY stay on 127.0.0.1 for both.
    public static func advertisedAndBind(
        scope: McpAccessScope,
        lanAddress: String?
    ) -> (advertised: String, bind: String) {
        let loopback = McpLocalServerPolicy.defaultLoopbackHost
        switch scope {
        case .loopback, .internetRelay:
            return (loopback, loopback)
        case .lan:
            return (lanAddress ?? loopback, "0.0.0.0")
        case .remotePublic:
            return (lanAddress ?? loopback, "0.0.0.0")
        }
    }

    /// LAN with no private address throws this exact message
    /// (WSS Relay added to the remedy in this delta).
    public static let noLanAddressText = "No private Wi-Fi/LAN address found. Connect to Wi-Fi or use Device Only / WSS Relay mode."

    /// Relay client starts ONLY in INTERNET_RELAY, after the local
    /// server is up; its state publishes to the runtime relay flow
    /// and (while a server exists) the notification
    /// "Internet Relay · <statusText>". activeRelayUrl is the raw
    /// URL trimmed (NOT the normalized form). Other scopes publish
    /// relay state "Off (<scope label>)".
    public static func startsRelay(scope: McpAccessScope) -> Bool {
        return scope == .internetRelay
    }

    public static func relayOffState(scope: McpAccessScope) -> McpRelayConnectionState {
        let text = "Off (\(scope.label))"
        return McpRelayConnectionState(
            statusText: text, status: .detail(text)
        )
    }

    public static func relayNotificationText(statusText: String) -> String {
        return "Internet Relay · \(statusText)"
    }

    /// Running status fields: lanEnabled = LAN or REMOTE_PUBLIC;
    /// localLoopbackUrl = http://<advertised>:<port>/mcp (even when
    /// advertised is the LAN address — name is Android's).
    public static func lanFlag(scope: McpAccessScope) -> Bool {
        return scope == .lan || scope == .remotePublic
    }

    public static func localUrl(advertisedHost: String, port: Int) -> String {
        return "http://\(advertisedHost):\(port)/mcp"
    }

    /// Mode label per scope (notification text on Android).
    public static func modeLabel(scope: McpAccessScope,
                                 endpointUrl: String,
                                 activeRelayUrl: String?) -> String {
        switch scope {
        case .loopback: return "Device only · \(endpointUrl)"
        case .lan: return "Wi-Fi / LAN · \(endpointUrl)"
        case .remotePublic: return "Internet Tunnel · \(endpointUrl)"
        case .internetRelay:
            return "Internet WSS Relay · \(activeRelayUrl ?? "Connecting")"
        }
    }

    /// Starting label carries the scope label.
    public static func startingLabel(scope: McpAccessScope) -> String {
        return "Starting MCP server (\(scope.label))..."
    }

    /// Start failure: stop server+relay, enabled pref = false,
    /// status Failed(message or fallback), stop self. Disabled
    /// start and destroy also route through stop-server-and-relay.
    public static let startFailureFallback = "Could not start MCP server"
    /// stopServerAndRelay order: close relay, clear it, publish
    /// default relay state, close server, clear it. (Cycle 436's
    /// shutdown ordering credited; this is the B-delta helper.)
    public static let stopEffects: [String] = [
        "closeRelay", "clearRelay", "publishDefaultRelayState",
        "closeServer", "clearServer",
    ]
}

// MARK: - ViewerHost delta (host state + navigation telemetry)

/// Pending navigation request: monotonic stamp + value. Consuming
/// clears only when the stamp still matches.
public struct McpPendingNavigation<Value: Equatable>: Equatable {
    public var stamp: Int64
    public var value: Value
    public init(stamp: Int64, value: Value) {
        self.stamp = stamp
        self.value = value
    }
}

public enum McpViewerHostPolicy {
    // New host flows + defaults: relay state mirrors runtime;
    // access scope / public URL / relay URL / port / token from
    // prefs; lanEnabled derived (LAN or REMOTE_PUBLIC).
    // Navigation telemetry defaults: tab "CHAT", more nil, world
    // tool "NONE", zen false, startup overlay "NONE", all pending
    // requests nil, latest world stats default/empty.
    public static let defaultActiveTab = "CHAT"
    public static let defaultWorldTool = "NONE"
    public static let defaultStartupOverlay = "NONE"
    public static func lanEnabled(scope: McpAccessScope) -> Bool {
        return McpBridgeServicePolicy.lanFlag(scope: scope)
    }

    /// setMcpServerEnabled extras: enabled, scope name, lan flag,
    /// public URL, relay URL, port. Disable additionally stops the
    /// service, publishes Stopped and default relay state.
    public static let enableExtraKeys: [String] = [
        "mcp_enabled", "mcp_scope", "mcp_lan_enabled",
        "mcp_public_url", "mcp_relay_url", "mcp_port",
    ]
    /// Scope change persists + updates flows, restarting the server
    /// only when currently Running. setMcpLanEnabled is now a shim:
    /// true -> LAN, false -> LOOPBACK.
    public static func lanShimScope(lan: Bool) -> McpAccessScope {
        return lan ? .lan : .loopback
    }

    /// Public/relay URL setters trim, persist, re-read pref into the
    /// flow, and restart only when Running AND in the matching scope
    /// (REMOTE_PUBLIC / INTERNET_RELAY respectively).
    public static func shouldRestartOnUrlChange(
        isRunning: Bool, scope: McpAccessScope,
        forScope: McpAccessScope
    ) -> Bool {
        return isRunning && scope == forScope
    }

    /// applyMcpPermissionProfile: apply (cycle 445) then persist
    /// exported permissions.
    public static let applyProfileEffects: [String] = [
        "applyPermissionProfile", "saveMcpToolPermissions",
    ]
    /// Port clamp already existed pre-B (1024...65535); pinned
    /// because B's extras carry it.
    public static func clampPort(_ port: Int) -> Int {
        return min(max(port, 1024), 65535)
    }

    /// requestAppNavigation: one shared stamp for every field set in
    /// the call. Blank tab/tool/overlay ignored; values trimmed +
    /// uppercased and mirrored into the active flow immediately.
    /// clearMoreScreen wins over moreScreen. zenMode set whenever
    /// non-nil. Reporters set active values verbatim (no casing).
    public struct NavigationRequest: Equatable {
        public var tab: String?
        public var moreScreen: String?
        public var clearMoreScreen: Bool
        public var worldTool: String?
        public var zenMode: Bool?
        public var startupOverlay: String?
    }

    private static func cleanUpper(_ raw: String?) -> String? {
        guard let raw = raw else { return nil }
        let trimmed = raw.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty { return nil }
        return trimmed.uppercased()
    }

    public static func navigationRequest(
        tab: String?, moreScreen: String?, clearMoreScreen: Bool,
        worldTool: String?, zenMode: Bool?,
        startupOverlay: String?
    ) -> NavigationRequest {
        var more: String?
        if !clearMoreScreen {
            more = cleanUpper(moreScreen)
        }
        return NavigationRequest(
            tab: cleanUpper(tab), moreScreen: more,
            clearMoreScreen: clearMoreScreen,
            worldTool: cleanUpper(worldTool), zenMode: zenMode,
            startupOverlay: cleanUpper(startupOverlay)
        )
    }

    /// Consume clears the pending slot only on stamp match.
    public static func shouldConsume(pendingStamp: Int64?,
                                     requestStamp: Int64) -> Bool {
        return pendingStamp != nil && pendingStamp == requestStamp
    }

    // Recent teleport locations (model/codec are sub-chunk D seams):
    // flow seeded from prefs for the active grid; live history
    // updates with empty recent list are ignored; otherwise merge
    // incoming over persisted, save, publish. Grid switch reloads.
    // teleportToHistoryLocation: CONNECTED only; history teleport
    // first, coordinate teleport as fallback. Clear empties prefs
    // for the active grid + the flow.
    public static func shouldMergeTeleportHistory(
        incomingCount: Int
    ) -> Bool {
        return incomingCount > 0
    }

    public static let teleportHistoryEffects: [String] = [
        "mergeRecent", "saveRecentTeleportLocations", "publishMerged",
    ]

    // Local grid host verbs (service is a seam): start persists
    // enabled + shareable, starts service with both extras; stop
    // persists enabled=false and stops the service.
    public static let localGridExtraKeys: [String] = [
        "local_grid_enabled", "local_grid_shareable",
    ]
}
