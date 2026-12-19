// Linkpoint for iOS — Centralized RLVa runtime enforcement coordinator and macro gate.
//
// Bridges `CommerceInventoryStore.rlvaRestrictions` mutations and iOS scene
// lifecycle transitions into:
//   1. Run / sit lock enforcement (`RlvaRunSitLockPolicy` -> `RenderingSettingsStore`),
//      with foreground deferral for `SetAlwaysRun` and `AgentUpdate` wire syncs.
//   2. Camera distance & mouselook clamps (`RlvaCameraClampPolicy` -> `CameraRigCouplingState`).
//   3. Vision-sphere state (`RlvaVisionSphereState` -> SwiftUI viewport overlay).
//   4. Macro command / script execution gating (`RlvaMacroGatePolicy`).
//
// All state is strictly session-only in memory and clears immediately on
// logout, disconnect reset, emergency clear, or RLVa disable.

import Foundation

/// Evaluates macro scripts and single console/chat macro commands against
/// active `RlvaRestrictionStore` rules before `ViewerSession.runMacro` or
/// `ViewerSession.runMacroCommand` executes.
enum RlvaMacroGatePolicy {
    enum Decision: Equatable, Sendable {
        case allow
        case blocked(command: String, behaviour: String, notice: String)

        var isAllowed: Bool {
            if case .allow = self { return true }
            return false
        }

        var notice: String? {
            if case .blocked(_, _, let notice) = self { return notice }
            return nil
        }
    }

    /// Evaluates a multi-line macro script; returns the first blocked command,
    /// or `.allow` when RLVa is disabled or no line violates an active lock.
    static func evaluateScript(
        _ text: String,
        store: RlvaRestrictionStore
    ) -> Decision {
        guard store.enabled else { return .allow }
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let decision = evaluateCommand(String(rawLine), store: store)
            if !decision.isAllowed {
                return decision
            }
        }
        return .allow
    }

    /// Evaluates a single macro line (console command, `/lua ...` chat line,
    /// or callback registration such as `on chat [from <uuid>] <command>`).
    static func evaluateCommand(
        _ rawLine: String,
        store: RlvaRestrictionStore,
        commandPrefix: String = "/lua"
    ) -> Decision {
        guard store.enabled else { return .allow }
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return .allow }

        var body = trimmed
        let normalizedPrefix = commandPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        if !normalizedPrefix.isEmpty,
           body.lowercased().hasPrefix(normalizedPrefix.lowercased()) {
            let remainder = body.dropFirst(normalizedPrefix.count)
            if remainder.isEmpty || remainder.first?.isWhitespace == true {
                body = remainder.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        guard !body.isEmpty, !body.hasPrefix("#") else { return .allow }

        let tokens = tokenizeHead(body)
        guard let first = tokens.first else { return .allow }

        // Unwrap `on chat [from <uuid>] <command>` and `on im [from <uuid>] <command>`.
        let commandTokens: [String]
        if first == "on", tokens.count >= 3, tokens[1] == "chat" || tokens[1] == "im" {
            if tokens.count >= 5, tokens[2] == "from" {
                commandTokens = Array(tokens.dropFirst(4))
            } else {
                commandTokens = Array(tokens.dropFirst(2))
            }
        } else {
            commandTokens = tokens
        }

        guard let verb = commandTokens.first else { return .allow }
        let runSit = RlvaRuntimeEnforcementCoordinator.runSitRestrictions(from: store)

        switch verb {
        case "sit":
            if !runSit.canSit {
                return .blocked(
                    command: verb,
                    behaviour: "sit",
                    notice: "Macro blocked by RLVa (@sit=n): sitting is restricted."
                )
            }
            if !runSit.canSitGround {
                return .blocked(
                    command: verb,
                    behaviour: "sitground",
                    notice: "Macro blocked by RLVa (@sitground=n): ground sitting is restricted."
                )
            }
            if let maxSit = runSit.maxSitDistanceMeters {
                return .blocked(
                    command: verb,
                    behaviour: "sittp",
                    notice: String(
                        format: "Macro blocked by RLVa (@sittp): sit distance is limited to %.1fm.",
                        maxSit
                    )
                )
            }
        case "stand", "unsit":
            if !runSit.canUnsit {
                return .blocked(
                    command: verb,
                    behaviour: "unsit",
                    notice: "Macro blocked by RLVa (@unsit=n): standing up is restricted."
                )
            }
        case "run", "alwaysrun":
            if !runSit.canAlwaysRun {
                return .blocked(
                    command: verb,
                    behaviour: "alwaysrun",
                    notice: "Macro blocked by RLVa (@alwaysrun=n): Always Run is restricted."
                )
            }
            if !runSit.canTempRun {
                return .blocked(
                    command: verb,
                    behaviour: "temprun",
                    notice: "Macro blocked by RLVa (@temprun=n): sprinting is restricted."
                )
            }
        case "sprint", "temprun":
            if !runSit.canTempRun {
                return .blocked(
                    command: verb,
                    behaviour: "temprun",
                    notice: "Macro blocked by RLVa (@temprun=n): sprinting is restricted."
                )
            }
        case "teleport", "tp":
            if store.isRestricted("tploc") {
                return .blocked(
                    command: verb,
                    behaviour: "tploc",
                    notice: "Macro blocked by RLVa (@tploc=n): location teleports are restricted."
                )
            }
            if store.isRestricted("tplm") {
                return .blocked(
                    command: verb,
                    behaviour: "tplm",
                    notice: "Macro blocked by RLVa (@tplm=n): landmark teleports are restricted."
                )
            }
        case "home":
            if !store.canTeleportHome() {
                return .blocked(
                    command: verb,
                    behaviour: "tphome",
                    notice: "Macro blocked by RLVa: teleport home is restricted."
                )
            }
        case "say", "whisper":
            if store.isRestricted("sendchat") {
                return .blocked(
                    command: verb,
                    behaviour: "sendchat",
                    notice: "Macro blocked by RLVa (@sendchat=n): local chat is restricted."
                )
            }
        case "shout":
            if store.isRestricted("sendchat") {
                return .blocked(
                    command: verb,
                    behaviour: "sendchat",
                    notice: "Macro blocked by RLVa (@sendchat=n): local chat is restricted."
                )
            }
            if store.isRestricted("chatshout") {
                return .blocked(
                    command: verb,
                    behaviour: "chatshout",
                    notice: "Macro blocked by RLVa (@chatshout=n): shouting is restricted."
                )
            }
        case "im":
            let targetId = commandTokens.count >= 2 ? UUID(uuidString: commandTokens[1]) : nil
            if !store.canSendIm(targetId: targetId) {
                return .blocked(
                    command: verb,
                    behaviour: "sendim",
                    notice: "Macro blocked by RLVa (@sendim=n): sending instant messages is restricted."
                )
            }
        case "moveitem":
            if !store.canOpenInventory() {
                return .blocked(
                    command: verb,
                    behaviour: "showinv",
                    notice: "Macro blocked by RLVa (@showinv=n): inventory access is restricted."
                )
            }
        case "touch":
            if !store.canTouchWorldObject() {
                return .blocked(
                    command: verb,
                    behaviour: "touchall",
                    notice: "Macro blocked by RLVa (@touchall=n): touching world objects is restricted."
                )
            }
        default:
            break
        }

        return .allow
    }

    private static func tokenizeHead(_ line: String) -> [String] {
        line.split(maxSplits: 6, omittingEmptySubsequences: true) { $0.isWhitespace }
            .map { $0.lowercased() }
    }
}

/// Centralized runtime coordinator owned by `SessionBridge` that translates
/// every `RlvaRestrictionStore` mutation and iOS scene lifecycle transition
/// into active run/sit, camera-clamp, and vision-sphere enforcement.
@MainActor
final class RlvaRuntimeEnforcementCoordinator {
    struct CameraLimits: Equatable, Sendable {
        var minDistanceMeters: Float?
        var maxDistanceMeters: Float?

        static let unrestricted = CameraLimits(minDistanceMeters: nil, maxDistanceMeters: nil)
    }

    private(set) var isConnected: Bool = false
    private(set) var isSceneActive: Bool = true
    private(set) var pendingAlwaysRunSync: Bool?
    private(set) var pendingAgentUpdate: Bool = false
    private(set) var latestRestrictions = RlvaRestrictionStore()
    private(set) var latestRunSitRestrictions = RlvaRunSitLockPolicy.Restrictions()
    private(set) var latestCameraLimits = CameraLimits.unrestricted
    private(set) var latestVisionSphereState = RlvaVisionSphereState.inactive

    var onApplyRunSitRestrictions: ((RlvaRunSitLockPolicy.Restrictions, Bool, Bool) -> RlvaRunSitLockPolicy.RestrictionTransition)?
    var onSyncAlwaysRun: ((Bool) -> Void)?
    var onSendAgentUpdate: (() -> Void)?
    var onCameraLimitsChanged: ((CameraLimits) -> Void)?
    var onVisionSphereChanged: ((RlvaVisionSphereState) -> Void)?

    /// Projects `RlvaRestrictionStore` into `RlvaRunSitLockPolicy.Restrictions`.
    nonisolated static func runSitRestrictions(
        from store: RlvaRestrictionStore
    ) -> RlvaRunSitLockPolicy.Restrictions {
        let sitTpKeysByObject: [[String]] = store.byObject.keys
            .sorted { $0.uuidString < $1.uuidString }
            .compactMap { objectId in
                guard let keys = store.byObject[objectId] else { return nil }
                let sitTpKeys = keys.filter { $0 == "sittp" || $0.hasPrefix("sittp:") }.sorted()
                return sitTpKeys.isEmpty ? nil : sitTpKeys
            }
        return RlvaRunSitLockPolicy.Restrictions(
            enabled: store.enabled,
            alwaysRunLocked: store.isRestricted("alwaysrun"),
            tempRunLocked: store.isRestricted("temprun"),
            sitLocked: store.isRestricted("sit"),
            sitGroundLocked: store.isRestricted("sitground"),
            unsitLocked: store.isRestricted("unsit"),
            sitTpKeysByObject: sitTpKeysByObject
        )
    }

    /// Projects `RlvaRestrictionStore` camera limits through `minCameraDistanceMeters()`
    /// and `maxCameraDistanceMeters()`.
    nonisolated static func cameraLimits(from store: RlvaRestrictionStore) -> CameraLimits {
        CameraLimits(
            minDistanceMeters: store.minCameraDistanceMeters(),
            maxDistanceMeters: store.maxCameraDistanceMeters()
        )
    }

    /// Formats a user-facing inline RLVa notice for a blocked sit or stand decision.
    nonisolated static func sitBlockedNotice(for block: RlvaRunSitLockPolicy.SitBlock) -> String {
        switch block {
        case .sitLocked:
            return "Blocked by RLVa: sitting is restricted."
        case .groundSitLocked:
            return "Blocked by RLVa: ground sitting is restricted."
        case .tooFar(let maxMeters):
            return String(
                format: "Blocked by RLVa: target is beyond the %.1fm sit limit.",
                maxMeters
            )
        case .unknownDistance(let maxMeters):
            return String(
                format: "Blocked by RLVa: target distance is unknown (sit limit %.1fm).",
                maxMeters
            )
        case .unsitLocked:
            return "Blocked by RLVa: standing up is restricted."
        }
    }

    /// Subscribes to every `CommerceInventoryStore.updateRlvaRestrictions` mutation.
    func handleRestrictionsChanged(_ store: RlvaRestrictionStore) {
        latestRestrictions = store

        let runSit = Self.runSitRestrictions(from: store)
        latestRunSitRestrictions = runSit
        if let applyRunSit = onApplyRunSitRestrictions {
            let transition = applyRunSit(runSit, isConnected, isSceneActive)
            if transition.deferredUntilSceneActive {
                if let sync = transition.setAlwaysRunToSync {
                    pendingAlwaysRunSync = sync
                }
                if transition.sendAgentUpdate {
                    pendingAgentUpdate = true
                }
            } else {
                pendingAlwaysRunSync = nil
                pendingAgentUpdate = false
                if transition.sendAgentUpdate {
                    onSendAgentUpdate?()
                }
            }
        }

        let limits = Self.cameraLimits(from: store)
        latestCameraLimits = limits
        onCameraLimitsChanged?(limits)

        let sphere = store.visionSphereState()
        latestVisionSphereState = sphere
        onVisionSphereChanged?(sphere)
    }

    /// Tracks iOS scene lifecycle transitions and flushes deferred `SetAlwaysRun`
    /// and `AgentUpdate` syncs when returning to `.active` while connected.
    func handleSceneActiveChanged(_ active: Bool) {
        isSceneActive = active
        guard active, isConnected else { return }

        if let pendingSync = pendingAlwaysRunSync {
            pendingAlwaysRunSync = nil
            onSyncAlwaysRun?(pendingSync)
        }
        if pendingAgentUpdate {
            pendingAgentUpdate = false
            onSendAgentUpdate?()
        }
    }

    /// Updates live session connectivity; drops pending wire syncs on disconnect.
    func handleConnectionChanged(_ connected: Bool) {
        isConnected = connected
        if !connected {
            pendingAlwaysRunSync = nil
            pendingAgentUpdate = false
        }
    }

    /// Clears all session-only RLVa runtime enforcement targets on logout or disconnect reset.
    func resetForDisconnectOrLogout() {
        isConnected = false
        pendingAlwaysRunSync = nil
        pendingAgentUpdate = false
        handleRestrictionsChanged(RlvaRestrictionStore())
    }
}
