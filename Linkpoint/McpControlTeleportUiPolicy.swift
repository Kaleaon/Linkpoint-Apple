// McpControlTeleportUiPolicy.swift — STAGED mirror cycle 447 (iOS leg).
// Android 5959400e1f409846bf418f3b11eb1c38b9743f84 sub-chunk C UI/data
// ONLY, plus the pulled-forward D contract credited in the brief
// (TeleportHistoryEntry/Filter, InventoryState link resolution).
// A = cycle 445 (McpAccessScope / McpPermissionProfile /
// McpRelayProtocol / McpUrlValidation — referenced, NOT duplicated;
// land 445 first), B = cycle 446. D renderer/scene remainder and E
// tests are NOT mirrored here.
//
// iOS translation, never a copy: touch, single-window, safe areas,
// strict lifecycle. iOS has no MCP surface, no teleport-history
// dropdown, and no split cockpit today — this policy is honestly
// UNWIRED. No socket, background listener, or foreground service is
// implied; at wiring the relay stays foreground-only (cycle 446).
// Apple proof pending (no Xcode), UNVERIFIED-ON-APPLE.

import Foundation

// MARK: - McpControlCenterScreen (Android +270/-36)

public enum McpControlCenterPolicy {
    public static let title = "MCP Server & Internet Bridge"
    public static let enableTitle = "Enable MCP Server"
    public static let enableSummary =
        "Runs in a foreground service so agents can control & test the entire app (including before login)."
    public static let enableTag = "mcp_enable_switch"
    public static let scopeHeading = "Network Access Scope"
    /// Android chip min height 48dp; kept at 48pt (above iOS 44pt floor).
    public static let scopeChipMinHeight: Double = 48
    public static let scopeChipSpacing: Double = 6
    public static let scopeIconSize: Double = 16

    /// 4-scope picker order = McpAccessScope.entries order (cycle 445).
    public static let scopeOrder: [McpAccessScope] = McpAccessScope.allCases

    /// SF Symbol translation of Android Shield/Wifi/Public/Cloud icons.
    public static func scopeIconName(_ scope: McpAccessScope) -> String {
        switch scope {
        case .loopback: return "shield"
        case .lan: return "wifi"
        case .remotePublic: return "globe"
        case .internetRelay: return "cloud"
        }
    }

    public static func scopeTag(_ scope: McpAccessScope) -> String {
        "mcp_scope_" + scope.rawValue.lowercased()
    }

    /// Internet scopes show the TLS/security banner (alpha 0.45, pad 10).
    public static func showsInternetSecurityBanner(_ scope: McpAccessScope) -> Bool {
        scope == .remotePublic || scope == .internetRelay
    }

    public static let internetBannerAlpha: Double = 0.45
    public static let internetBannerPadding: Double = 10
    public static let internetBannerText =
        "Internet security active: TLS (https:// or wss://), Keystore Bearer token, Host allowlist, and per-IP brute-force rate limiting (HTTP 429) are enforced."

    /// Per-scope display URL. Blank stored values fall back to the exact
    /// Android placeholder URLs; running endpoint wins for LAN/loopback,
    /// running public URL wins over stored for REMOTE_PUBLIC.
    public static func primaryDisplayUrl(
        scope: McpAccessScope,
        relayUrlStored: String,
        publicUrlStored: String,
        runningEndpointUrl: String?,
        runningPublicEndpointUrl: String?,
        port: Int
    ) -> String {
        switch scope {
        case .internetRelay:
            return relayUrlStored.isBlank447
                ? "wss://your-relay.example.com/mcp-relay" : relayUrlStored
        case .remotePublic:
            if let pub = runningPublicEndpointUrl, !pub.isBlank447 { return pub }
            return publicUrlStored.isBlank447
                ? "https://your-tunnel.example.com/mcp" : publicUrlStored
        case .lan:
            return runningEndpointUrl ?? "http://0.0.0.0:\(port)/mcp"
        case .loopback:
            return runningEndpointUrl ?? "http://127.0.0.1:\(port)/mcp"
        }
    }

    public static func endpointHeading(_ scope: McpAccessScope) -> String {
        scope == .internetRelay ? "Relay Endpoint URL" : "MCP Endpoint URL"
    }

    public static func localLoopbackLine(_ localLoopbackUrl: String) -> String {
        "Local loopback: \(localLoopbackUrl)"
    }

    /// Status summary line. Relay running appends relay state text.
    public enum RuntimeStatus: Equatable {
        case running(scope: McpAccessScope)
        case starting
        case failed(message: String)
        case stopped
    }

    public static func statusSummary(
        _ status: RuntimeStatus, relayStatusText: String
    ) -> String {
        switch status {
        case .running(let scope):
            if scope == .internetRelay {
                return "Running · \(scope.label) (\(relayStatusText))"
            }
            return "Running · \(scope.label)"
        case .starting:
            return "Starting MCP server..."
        case .failed(let message):
            return "Failed: \(message)"
        case .stopped:
            return "Stopped · Toggle on to control & test Linkpoint via MCP"
        }
    }

    public static func isRunning(_ status: RuntimeStatus) -> Bool {
        switch status {
        case .running, .starting: return true
        case .failed, .stopped: return false
        }
    }

    // URL fields: validation delegated to cycle-445 McpRelayProtocol.
    public struct UrlFieldState: Equatable {
        public let isError: Bool
        public let supportingText: String
    }

    public static let publicFieldLabel = "Public HTTPS URL (Tunnel / Reverse Proxy)"
    public static let publicFieldPlaceholder = "https://linkpoint-mcp.example.com/mcp"
    public static let publicFieldTag = "mcp_public_url_input"
    public static let publicApplyTag = "mcp_apply_public_url_button"
    public static let publicApplyTitle = "Apply Public URL"
    public static let publicAppliedNotice = "Public HTTPS endpoint updated"

    public static func publicFieldState(input: String, port: Int) -> UrlFieldState {
        let validation = McpRelayProtocol.validatePublicEndpointUrl(input)
        let isError = !input.isBlank447 && isInvalid(validation)
        let supporting: String
        if input.isBlank447 {
            supporting = "Point your reverse proxy/tunnel at 127.0.0.1:\(port)"
        } else if case .invalid(let reason) = validation {
            supporting = reason
        } else if case .valid(let normalized, _, _, _) = validation {
            supporting = "Allowlisted host active: \(normalized)"
        } else {
            supporting = ""
        }
        return UrlFieldState(isError: isError, supportingText: supporting)
    }

    public static let relayFieldLabel = "Encrypted Relay WebSocket URL (wss://)"
    public static let relayFieldPlaceholder = "wss://relay.example.com/mcp-relay"
    public static let relayFieldTag = "mcp_relay_url_input"
    public static let relayApplyTag = "mcp_apply_relay_url_button"
    public static let relayApplyTitle = "Apply Relay URL"
    public static let relayAppliedNotice = "WSS Relay URL updated"

    public static func relayFieldState(
        input: String, relayStatusText: String
    ) -> UrlFieldState {
        let validation = McpRelayProtocol.validateRelayUrl(input)
        let isError = !input.isBlank447 && isInvalid(validation)
        let supporting: String
        if input.isBlank447 {
            supporting = "Connects outbound via TLS WebSocket to bypass carrier CGNAT/NAT."
        } else if case .invalid(let reason) = validation {
            supporting = reason
        } else {
            supporting = "Relay status: \(relayStatusText)"
        }
        return UrlFieldState(isError: isError, supportingText: supporting)
    }

    private static func isInvalid(_ v: McpUrlValidation) -> Bool {
        if case .invalid = v { return true }
        return false
    }

    /// Client-config snippet shape: relay scope uses websocket-relay
    /// type + relayUrl; other scopes use url. Bearer header both ways.
    /// Token is a caller-supplied placeholder here, never persisted.
    public static func clientConfigSnippet(
        scope: McpAccessScope, primaryDisplayUrl: String, token: String
    ) -> String {
        if scope == .internetRelay {
            return """
            {
              "mcpServers": {
                "linkpoint": {
                  "type": "websocket-relay",
                  "relayUrl": "\(primaryDisplayUrl)",
                  "headers": {
                    "Authorization": "Bearer \(token)"
                  }
                }
              }
            }
            """
        }
        return """
        {
          "mcpServers": {
            "linkpoint": {
              "url": "\(primaryDisplayUrl)",
              "headers": {
                "Authorization": "Bearer \(token)"
              }
            }
          }
        }
        """
    }

    // Quick Permission Profiles (presets from cycle 445).
    public static let profilesHeading = "Quick Permission Profiles"
    public static let profilesSummary =
        "Switch quickly between locked-down read-only governance and unattended Full App Control & E2E Testing (World Building always stays Ask)."
    public static let profileOrder: [McpPermissionProfile] =
        McpPermissionProfile.allCases
    public static func profileTag(_ profile: McpPermissionProfile) -> String {
        "mcp_profile_" + profile.rawValue.lowercased()
    }

    public static func profileAppliedNotice(
        _ profile: McpPermissionProfile
    ) -> String {
        "Applied preset: \(profile.label)"
    }

    public static let emptyAuditText =
        "No agent tool calls recorded yet. Once an external MCP client connects locally or via the internet, every read, prompt, and tool call appears here."
}

extension StringProtocol {
    /// Kotlin isBlank(): empty or all-whitespace.
    var isBlank447: Bool {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

// MARK: - D contract: TeleportHistoryEntry / Filter (Models.kt +156/-4)

public struct TeleportHistoryEntry: Equatable {
    public var regionName: String
    public var regionHandle: Int64
    public var x: Float
    public var y: Float
    public var z: Float
    public var timestampMs: Int64

    public init(regionName: String, regionHandle: Int64, x: Float,
                y: Float, z: Float, timestampMs: Int64) {
        self.regionName = regionName
        self.regionHandle = regionHandle
        self.x = x; self.y = y; self.z = z
        self.timestampMs = timestampMs
    }

    /// Kotlin Float.toInt() truncates toward zero.
    public var coordinatesLabel: String {
        "(\(Int(x)), \(Int(y)), \(Int(z)))"
    }

    public var displayLabel: String { "\(regionName) \(coordinatesLabel)" }

    public func matchesQuery(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if needle.isEmpty { return true }
        let xi = Int(x), yi = Int(y), zi = Int(z)
        let regionLower = regionName.lowercased()
        let coordsSlash = "\(xi)/\(yi)/\(zi)"
        let coordsComma = "\(xi), \(yi), \(zi)"
        let slurlLike = "\(regionLower)/\(coordsSlash)"
        return regionLower.contains(needle) || coordsComma.contains(needle)
            || coordsSlash.contains(needle) || slurlLike.contains(needle)
    }
}

public enum TeleportHistoryFilter {
    public static let defaultMaxRecent = 32
    /// 2 m radius, squared.
    public static let sameSpotDistanceSq: Float = 4

    public static func isSameSpot(
        _ a: TeleportHistoryEntry, _ b: TeleportHistoryEntry
    ) -> Bool {
        let sameRegion: Bool
        if a.regionHandle != 0 && b.regionHandle != 0 {
            sameRegion = a.regionHandle == b.regionHandle
        } else {
            sameRegion = a.regionName.lowercased() == b.regionName.lowercased()
        }
        if !sameRegion { return false }
        let dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z
        return (dx * dx + dy * dy + dz * dz) <= sameSpotDistanceSq
    }

    /// Prepend incoming to existing (newest first), dedupe same-spot,
    /// drop blank region names, cap at maxEntries (default 32).
    public static func mergeRecent(
        incoming: [TeleportHistoryEntry],
        existing: [TeleportHistoryEntry],
        maxEntries: Int = defaultMaxRecent
    ) -> [TeleportHistoryEntry] {
        let ordered = (incoming + existing)
            .filter { !$0.regionName.isBlank447 }
            .sorted { $0.timestampMs > $1.timestampMs }
        var result: [TeleportHistoryEntry] = []
        for candidate in ordered {
            if result.contains(where: { isSameSpot($0, candidate) }) { continue }
            result.append(candidate)
            if result.count >= maxEntries { break }
        }
        return result
    }

    /// Whitespace-token AND search; blank query returns entries as-is.
    public static func filter(
        _ entries: [TeleportHistoryEntry], query: String
    ) -> [TeleportHistoryEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return entries }
        let tokens = trimmed.split(whereSeparator: { $0.isWhitespace })
            .map(String.init).filter { !$0.isEmpty }
        return entries.filter { entry in
            tokens.allSatisfy { entry.matchesQuery($0) }
        }
    }
}

// MARK: - TeleportHistoryDropdown (new +408)

public enum TeleportHistoryDropdownPolicy {
    public static let defaultTriggerTag = "teleport_history_dropdown_trigger"
    public static let defaultPanelTag = "teleport_history_dropdown_panel"
    public static let defaultSearchTag = "teleport_history_search_input"
    public static let defaultItemTagPrefix = "teleport_history_item"
    public static let clearAllTag = "teleport_history_clear_all"
    public static let closeTag = "teleport_history_close"

    public static let chevronMillis = 180
    public static let chevronExpandedDegrees: Double = 180
    public static let enterFadeMillis = 180
    public static let enterExpandMillis = 200
    public static let exitFadeMillis = 150
    public static let exitShrinkMillis = 180
    public static let minTouchHeight: Double = 48
    public static let listMaxHeight: Double = 216
    public static let panelPadding: Double = 10
    public static let triggerExpandedAlpha: Double = 0.55
    public static let triggerCollapsedAlpha: Double = 0.78
    public static let dividerAlpha: Double = 0.4

    /// formatRecentTeleportAge: <=0 -> "", future clamps to Just now.
    public static func formatRecentTeleportAge(
        timestampMs: Int64, nowMs: Int64
    ) -> String {
        if timestampMs <= 0 { return "" }
        let deltaMs = max(nowMs - timestampMs, 0)
        let mins = deltaMs / 60_000
        let hours = mins / 60
        let days = hours / 24
        if mins < 1 { return "Just now" }
        if mins < 60 { return "\(mins)m ago" }
        if hours < 24 { return "\(hours)h ago" }
        return "\(days)d ago"
    }

    public static let title = "Recent Teleports"
    public static let searchPlaceholder = "Search region or coords…"
    public static let emptyTitle = "No recent teleport locations yet"
    public static let emptySubtitle =
        "Regions you teleport from or arrive in appear here."
    public static let clearSearchLabel = "Clear teleport search"
    public static let clearAllLabel = "Clear recent teleport history"
    public static let closeLabel = "Close recent teleport history"

    public static func triggerSubtitle(
        _ entries: [TeleportHistoryEntry]
    ) -> String {
        if entries.isEmpty { return "No locations visited yet" }
        return "\(entries.count) recent · \(entries[0].displayLabel)"
    }

    public static func triggerAccessibilityLabel(
        expanded: Bool, count: Int
    ) -> String {
        expanded
            ? "Collapse recent teleport locations dropdown"
            : "Open recent teleport locations dropdown (\(count) saved)"
    }

    public static func noMatchText(query: String) -> String {
        "No locations match \"\(query)\""
    }

    public static func showAllTitle(count: Int) -> String {
        "Show all (\(count))"
    }

    public static func itemSubtitle(
        _ entry: TeleportHistoryEntry, nowMs: Int64
    ) -> String {
        let age = formatRecentTeleportAge(
            timestampMs: entry.timestampMs, nowMs: nowMs
        )
        return "\(entry.coordinatesLabel) · \(age)"
    }

    public static func itemAccessibilityLabel(
        _ entry: TeleportHistoryEntry
    ) -> String {
        "Teleport to \(entry.displayLabel)"
    }

    public static func itemTag(prefix: String, index: Int) -> String {
        "\(prefix)_\(index)"
    }

    public static func searchClearTag(searchTag: String) -> String {
        "\(searchTag)_clear"
    }

    /// Clear-all only when a handler exists and entries non-empty;
    /// close button only in triggerless (banner) mode.
    public static func showsClearAll(hasHandler: Bool, count: Int) -> Bool {
        hasHandler && count > 0
    }

    public static func showsClose(showTrigger: Bool) -> Bool { !showTrigger }
}

// MARK: - TeleportModalSheet banner (Android +209/-27)

public enum TeleportBannerPolicy {
    public static let enterFadeDurationMs = 200
    public static let exitFadeDurationMs = 260
    public static let progressTweenMs = 220
    public static let visibilityLabel = "teleport_banner_visibility"
    public static let logoTag = "teleport_banner_pyramid_logo"
    public static let historyToggleTag = "teleport_banner_history_toggle"
    public static let bannerHistoryPanelTag = "teleport_banner_history_dropdown"
    public static let bannerHistorySearchTag = "teleport_banner_history_search"
    public static let bannerHistoryItemPrefix = "teleport_banner_history_item"
    public static let logoBoxSize: Double = 38
    public static let logoBoxPadding: Double = 4
    public static let failedSurfaceAlpha: Double = 0.14
    public static let normalSurfaceAlpha: Double = 0.72
    public static let borderAlpha: Double = 0.28
    public static let failedSecondaryAlpha: Double = 0.78
    public static let failedOutlineAlpha: Double = 0.6

    public enum PresentationMode: Equatable {
        case silentLocal, bannerRemote, other
    }

    public enum Phase: Equatable {
        case failed, other
    }

    /// Silent local teleports hide the banner unless FAILED.
    public static func shouldShowBanner(
        hasState: Bool, mode: PresentationMode, phase: Phase
    ) -> Bool {
        hasState && (mode != .silentLocal || phase == .failed)
    }

    /// Reduced motion (iOS: UIAccessibility.isReduceMotionEnabled at
    /// wiring; Android reads ANIMATOR_DURATION_SCALE) = no transition,
    /// progress snaps instead of the 220 ms tween.
    public enum Transition: Equatable {
        case none
        case slideFromTopPlusFade(fadeMs: Int)
        case fadeOnly(fadeMs: Int)
    }

    public static func enterTransition(reducedMotion: Bool) -> Transition {
        reducedMotion ? .none
            : .slideFromTopPlusFade(fadeMs: enterFadeDurationMs)
    }

    public static func exitTransition(reducedMotion: Bool) -> Transition {
        reducedMotion ? .none : .fadeOnly(fadeMs: exitFadeDurationMs)
    }

    public static func progressAnimationMs(reducedMotion: Bool) -> Int {
        reducedMotion ? 0 : progressTweenMs
    }

    public static func clampedProgress(percent: Float) -> Float {
        min(max(percent / 100, 0), 1)
    }

    public static func historyToggleLabel(expanded: Bool) -> String {
        expanded ? "Hide recent teleport locations"
            : "Search recent teleport locations"
    }

    /// Selecting a history entry collapses the banner history first.
    public static let selectCollapsesHistory = true
    /// History expanded state is keyed by teleport attempt id.
    public static let historyKeyedByAttemptId = true
}

// MARK: - Root nav / split (Android +107/-52)

public enum RootMcpNavPolicy {
    public static let splitMinWidth: Double = 840
    public static let splitWorldWeight: Double = 0.64
    public static let splitPaneWeight: Double = 0.36
    public static let approvalOverlayMaxWidth: Double = 460
    public static let approvalOverlayHorizontalPadding: Double = 16
    public static let approvalOverlayVerticalPadding: Double = 12
    public static let killSwitchSource = "Global App Overlay"
    public static let splitExpandTag = "split_cockpit_expand"
    public static let splitExpandLabel = "Open split-screen cockpit"
    public static let splitExpandPadding: Double = 8
    public static let splitExpandMinSize: Double = 48

    /// Pending-approval overlay hides only inside MCP's own card:
    /// pre-login MCP_AGENT overlay, in-world WORLD tab, or MORE/MCP_AGENT.
    public static func inOwnMcpCard(
        disconnected: Bool, startupOverlay: String?,
        activeTab: String?, activeMore: String?
    ) -> Bool {
        (disconnected && startupOverlay == "MCP_AGENT")
            || (!disconnected && activeTab == "WORLD")
            || (!disconnected && activeTab == "MORE" && activeMore == "MCP_AGENT")
    }

    public static func showsApprovalOverlay(
        pendingCount: Int, inOwnMcpCard: Bool
    ) -> Bool {
        pendingCount > 0 && !inOwnMcpCard
    }

    /// Overlay shows first pending item + total queue count.
    public static func approvalQueueCount(pendingCount: Int) -> Int {
        pendingCount
    }

    /// MCP tab request: case-insensitive tab-name match; leaving WORLD
    /// clears zen. Unknown names consume the request with no change.
    public static func resolveTabRequest(
        _ requested: String, knownTabs: [String]
    ) -> String? {
        knownTabs.first { $0.lowercased() == requested.lowercased() }
    }

    public static func zenAfterTabRequest(targetTab: String?) -> Bool? {
        guard let targetTab else { return nil }
        return targetTab == "WORLD" ? nil : false
    }

    /// Zen-on request forces WORLD tab first; zen-off leaves tab alone.
    public static func tabAfterZenRequest(
        zen: Bool, currentTab: String
    ) -> String {
        (zen && currentTab != "WORLD") ? "WORLD" : currentTab
    }

    /// Split cockpit: WORLD tab, not zen, width >= 840, enabled.
    /// iOS: regular-width (iPad / large iPhone landscape) only at wiring.
    public static func useSplitCockpit(
        isWorldTab: Bool, isZen: Bool, width: Double, enabled: Bool
    ) -> Bool {
        isWorldTab && !isZen && width >= splitMinWidth && enabled
    }

    public static func showsSplitExpand(
        isWorldTab: Bool, isZen: Bool, width: Double, enabled: Bool
    ) -> Bool {
        isWorldTab && !isZen && width >= splitMinWidth && !enabled
    }

    /// Offers banner always (non-zen); AutoPilot/script banners skip RADAR.
    public static func showsSecondaryBanners(
        isZen: Bool, isRadarTab: Bool
    ) -> Bool {
        !isZen && !isRadarTab
    }
}

// MARK: - Prefs persistence (Android Prefs.kt +46)

public enum McpPrefsPolicy {
    public static let accessScopeKey = "mcp_access_scope"
    public static let lanEnabledKey = "mcp_lan_enabled"
    public static let publicUrlKey = "mcp_public_endpoint_url"
    public static let relayUrlKey = "mcp_relay_url"
    public static let urlMaxLength = 512
    public static let recentTeleportsKeyPrefix = "recent_teleports_"
    public static let defaultGridKey = "default"

    /// Stored scope wins; unknown/absent falls back to legacy LAN flag.
    public static func parseAccessScope(
        saved: String?, lanEnabled: Bool
    ) -> McpAccessScope {
        if let saved, let parsed = McpAccessScope(rawValue: saved) {
            return parsed
        }
        return lanEnabled ? .lan : .loopback
    }

    /// Writing scope also mirrors legacy mcp_lan_enabled for LAN/public.
    public static func lanFlag(for scope: McpAccessScope) -> Bool {
        scope == .lan || scope == .remotePublic
    }

    /// URLs persist trimmed, capped at 512 chars; read trims, default "".
    public static func storedUrl(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(urlMaxLength))
    }

    public static func readUrl(_ raw: String?) -> String {
        (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Per-grid key; blank grid -> "default", then sanitized by caller
    /// (Android ChatLogStore.sanitizeKey — reuse iOS equivalent).
    public static func recentTeleportsKey(sanitizedGridKey: String) -> String {
        recentTeleportsKeyPrefix + sanitizedGridKey
    }

    public static func gridKeyOrDefault(_ gridKey: String) -> String {
        gridKey.isBlank447 ? defaultGridKey : gridKey
    }
}

// MARK: - RecentTeleportCodec pipe codec (SavedAccountProfiles.kt +58)

public enum RecentTeleportCodec {
    /// Escape backslash, then pipe as \p, strip newlines.
    public static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "|", with: "\\p")
            .replacingOccurrences(of: "\n", with: "")
    }

    /// \p -> |, \\ -> \, \<other> -> <other>; trailing \ kept literal.
    public static func unescape(_ s: String) -> String {
        var out = ""
        var i = s.startIndex
        while i < s.endIndex {
            let ch = s[i]
            let next = s.index(after: i)
            if ch == "\\" && next < s.endIndex {
                let n = s[next]
                out.append(n == "p" ? "|" : n)
                i = s.index(after: next)
            } else {
                out.append(ch)
                i = next
            }
        }
        return out
    }

    /// One line per entry, capped at DEFAULT_MAX_RECENT (32):
    /// esc(region)|handle|x|y|z|timestampMs
    public static func encode(_ entries: [TeleportHistoryEntry]) -> String {
        entries.prefix(TeleportHistoryFilter.defaultMaxRecent).map { e in
            "\(escape(e.regionName))|\(e.regionHandle)|\(kotlinFloat(e.x))|\(kotlinFloat(e.y))|\(kotlinFloat(e.z))|\(e.timestampMs)"
        }.joined(separator: "\n")
    }

    /// Kotlin Float toString: integral values keep ".0".
    static func kotlinFloat(_ v: Float) -> String {
        if v == v.rounded() && abs(v) < 1e7 {
            return "\(Int(v)).0"
        }
        return "\(v)"
    }

    /// Blank -> []; lines with <6 parts, bad handle/coords, or blank
    /// region skipped; bad timestamp defaults 0; result mergeRecent'd.
    public static func decode(_ raw: String?) -> [TeleportHistoryEntry] {
        guard let raw, !raw.isBlank447 else { return [] }
        var parsed: [TeleportHistoryEntry] = []
        for line in raw.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.isBlank447 { continue }
            let parts = line.split(separator: "|",
                                   omittingEmptySubsequences: false)
            if parts.count < 6 { continue }
            let region = unescape(String(parts[0]))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let handle = Int64(parts[1]),
                  let x = Float(parts[2]),
                  let y = Float(parts[3]),
                  let z = Float(parts[4]) else { continue }
            let ts = Int64(parts[5]) ?? 0
            if region.isBlank447 { continue }
            parsed.append(TeleportHistoryEntry(
                regionName: region, regionHandle: handle,
                x: x, y: y, z: z, timestampMs: ts
            ))
        }
        return TeleportHistoryFilter.mergeRecent(
            incoming: parsed, existing: []
        )
    }
}

// MARK: - D contract: InventoryState link resolution + action logic

public struct InventoryLinkItem: Equatable {
    public var id: String
    public var name: String
    public var assetType: Int
    public var invType: Int
    public var assetId: String?
    public var flags: Int
    /// Wearable slot code if the item itself carries one (else nil).
    public var wearableCode: Int?
    public var wearableIsBodyPart: Bool

    public init(id: String, name: String = "", assetType: Int,
                invType: Int = 0, assetId: String? = nil, flags: Int = 0,
                wearableCode: Int? = nil, wearableIsBodyPart: Bool = false) {
        self.id = id; self.name = name; self.assetType = assetType
        self.invType = invType; self.assetId = assetId; self.flags = flags
        self.wearableCode = wearableCode
        self.wearableIsBodyPart = wearableIsBodyPart
    }

    /// AT_LINK = 24 or AT_LINK_FOLDER = 25.
    public var isLink: Bool { assetType == 24 || assetType == 25 }
}

public enum InventoryLinkResolution {
    public static func findItem(
        _ items: [InventoryLinkItem], id: String
    ) -> InventoryLinkItem? {
        items.first { $0.id == id }
    }

    /// Follow AT_LINK (24) chain while target loaded; cycle-safe via
    /// visited set. Unloaded target returns the link itself.
    public static func resolveItem(
        _ items: [InventoryLinkItem], _ item: InventoryLinkItem
    ) -> InventoryLinkItem {
        var cur = item
        var visited: Set<String> = []
        while cur.assetType == 24 && visited.insert(cur.id).inserted {
            guard let targetId = cur.assetId,
                  let next = findItem(items, id: targetId) else { break }
            cur = next
        }
        return cur
    }

    /// Final target id; unloaded target id returned as-is.
    public static func linkTargetId(
        _ items: [InventoryLinkItem], _ item: InventoryLinkItem
    ) -> String {
        var cur = item
        var visited: Set<String> = []
        while cur.assetType == 24 && visited.insert(cur.id).inserted {
            guard let targetId = cur.assetId else { break }
            guard let next = findItem(items, id: targetId) else {
                return targetId
            }
            cur = next
        }
        return cur.id
    }

    /// Effective type: resolved type, else invType fallback table.
    public static func effectiveAssetType(
        _ items: [InventoryLinkItem], _ item: InventoryLinkItem
    ) -> Int {
        let resolved = resolveItem(items, item)
        if resolved.assetType != 24 { return resolved.assetType }
        switch resolved.invType {
        case 0, 15: return 0
        case 1: return 1
        case 2: return 2
        case 3: return 3
        case 6, 17: return 6
        case 7: return 7
        case 10: return 10
        case 18:
            let code = resolved.flags & 0xFF
            // PR #144 (cycle 476): code 0 is Shape (body part)
            // -> 13; codes 0...3 body, else clothing.
            return (0 ... 3).contains(code) ? 13 : 5
        case 19: return 20
        case 20: return 21
        case 22: return 49
        case 25: return 56
        case 26: return 57
        default: return resolved.assetType
        }
    }

    /// Wearable slot code, PR #144 guarded form (cycle 476):
    /// body-part asset non-body/invalid -> 0 (Shape); clothing
    /// body/invalid (incl. flags 0) -> 4 (Shirt); unresolved
    /// link invType 18 code 0...16.
    public static func resolveWearableCode(
        _ items: [InventoryLinkItem], _ item: InventoryLinkItem
    ) -> Int? {
        let resolved = resolveItem(items, item)
        let code = resolved.flags & 0xFF
        switch resolved.assetType {
        case 13:
            return (0 ... 3).contains(code) ? code : 0
        case 5:
            return (4 ... 16).contains(code) ? code : 4
        case 24:
            guard resolved.invType == 18 else { return nil }
            return (0 ... 16).contains(code) ? code : nil
        default:
            return nil
        }
    }
}

public enum InventoryActionPolicy {
    public static let assetTexture = 0
    public static let assetLandmark = 3
    public static let assetClothing = 5
    public static let assetObject = 6
    public static let assetNotecard = 7
    public static let assetBodyPart = 13
    public static let assetAnimation = 20
    public static let assetGesture = 21
    public static let assetLink = 24
    public static let assetLinkFolder = 25
    public static let assetMesh = 49
    public static let assetSettings = 56
    public static let assetMaterial = 57

    public static func assetTypeLabel(_ type: Int) -> String {
        switch type {
        case assetTexture: return "Texture"
        case 1: return "Sound"
        case 2: return "Calling Card"
        case assetLandmark: return "Landmark"
        case assetClothing: return "Clothing"
        case assetObject: return "Object"
        case assetNotecard: return "Notecard"
        case 10: return "Script"
        case assetBodyPart: return "Body part"
        case assetAnimation: return "Animation"
        case assetGesture: return "Gesture"
        case assetLink: return "Link"
        case assetLinkFolder: return "Folder link"
        case assetMesh: return "Mesh"
        case assetSettings: return "Settings"
        case assetMaterial: return "Material"
        default: return "Item (\(type))"
        }
    }

    /// Link items read "<effective> link" ("Link" if still unresolved
    /// to a plain link); non-links use the resolved item's label.
    public static func assetTypeLabel(
        items: [InventoryLinkItem], item: InventoryLinkItem
    ) -> String {
        let resolved = InventoryLinkResolution.resolveItem(items, item)
        if item.assetType == assetLink {
            let eff = InventoryLinkResolution.effectiveAssetType(items, item)
            return eff == assetLink ? "Link" : "\(assetTypeLabel(eff)) link"
        }
        return assetTypeLabel(resolved.assetType)
    }

    public static func isWearableOrAttachable(
        items: [InventoryLinkItem], item: InventoryLinkItem
    ) -> Bool {
        let eff = InventoryLinkResolution.effectiveAssetType(items, item)
        return eff == assetClothing || eff == assetBodyPart
            || eff == assetObject
    }

    public enum PrimaryTapDecision: Equatable {
        case openLandmarkTeleportConfirm
        case openNotecardReader
        case openTexturePreview
        case openActionSheet
    }

    public static func primaryTapDecision(
        assetType: Int
    ) -> PrimaryTapDecision {
        switch assetType {
        case assetLandmark: return .openLandmarkTeleportConfirm
        case assetNotecard: return .openNotecardReader
        case assetTexture: return .openTexturePreview
        default: return .openActionSheet
        }
    }

    /// State-aware tap follows loaded AT_LINK targets (resolved type,
    /// not invType fallback — unresolved texture link = action sheet).
    public static func primaryTapDecision(
        items: [InventoryLinkItem], item: InventoryLinkItem
    ) -> PrimaryTapDecision {
        primaryTapDecision(assetType:
            InventoryLinkResolution.resolveItem(items, item).assetType)
    }
}

// MARK: - Login / World / More / Outfit / AutoBugReporter touches

public enum McpNavTouchPolicy {
    // LoginScreen: MCP_AGENT startup overlay (+32/-3).
    public static let startupOverlays = [
        "NONE", "SETTINGS", "CONTROLS", "DEVELOPER_SETTINGS",
        "DIAGNOSTICS", "MCP_AGENT",
    ]
    public static let mcpOverlayTitle = "MCP Agent Server"
    public static let loginMcpButtonTag = "login_mcp_button"
    public static let loginMcpButtonTitle = "MCP"
    public static let loginMcpButtonMinHeight: Double = 48
    /// Back from SETTINGS or MCP_AGENT returns to NONE.
    public static func backTarget(overlay: String) -> String? {
        (overlay == "SETTINGS" || overlay == "MCP_AGENT") ? "NONE" : nil
    }

    /// MCP overlay request match is case-insensitive; DIAGNOSTICS
    /// request also marks openedDiagnosticsDirectly.
    public static func resolveOverlayRequest(_ requested: String) -> String? {
        startupOverlays.first { $0.lowercased() == requested.lowercased() }
    }

    public static func marksDiagnosticsDirect(_ target: String?) -> Bool {
        target == "DIAGNOSTICS"
    }

    // WorldScreen (+38/-1): tool nav request + teleport dropdown.
    public static let worldToolsSubtitle =
        "Photo, Stats, Teleports, Gestures, Search & Camera"
    public static let worldToolsMaxHeight: Double = 420
    public static let worldTeleportTriggerTag =
        "world_tools_teleport_history_trigger"
    public static let worldTeleportPanelTag =
        "world_tools_teleport_history_dropdown"
    public static let worldTeleportSearchTag =
        "world_tools_teleport_history_search"
    public static let worldTeleportItemPrefix =
        "world_tools_teleport_history_item"
    /// Selecting a world-tools history entry closes the tool first.
    public static let worldSelectClosesTool = true

    // MoreScreens (+18): null target = back to More root; named target
    // case-insensitive; either way returnScreen clears.
    public static func resolveMoreRequest(
        _ targetName: String?, knownScreens: [String]
    ) -> String?? {
        guard let targetName else { return .some(nil) }
        if let hit = knownScreens.first(where: {
            $0.lowercased() == targetName.lowercased()
        }) { return .some(hit) }
        return nil
    }

    // OutfitBomDialogs (+28/-19): wearable entries dedupe by item id
    // AND link target id; live wearables not already seen append with
    // inventory name or slot label; BoM count = isBomLayer entries.
    public static func outfitSummary(
        wearableCount: Int, bomCount: Int, hiddenClassicSlots: Int
    ) -> String {
        "\(wearableCount) wearables (\(bomCount) BoM layers) · \(hiddenClassicSlots) classic slot(s) BoM-active"
    }

    public static func outfitSlotFallback(effectiveAssetType: Int) -> String {
        effectiveAssetType == 13 ? "Body Part" : "Clothing"
    }

    /// Display name: resolved target name, blank falls back to link name.
    public static func outfitDisplayName(
        resolvedName: String, itemName: String
    ) -> String {
        resolvedName.isBlank447 ? itemName : resolvedName
    }

    // AutoBugReporter (+4): recentBreadcrumbs(limit = 30), clamped
    // 1...MAX_BREADCRUMBS, takeLast (newest kept).
    public static let breadcrumbDefaultLimit = 30
    public static func breadcrumbTakeCount(
        limit: Int, maxBreadcrumbs: Int, available: Int
    ) -> Int {
        min(available, min(max(limit, 1), maxBreadcrumbs))
    }
}
