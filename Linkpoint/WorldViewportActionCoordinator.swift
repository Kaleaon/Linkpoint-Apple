// WorldViewportActionCoordinator.swift — Pure-Swift policy-driven coordinator
// for 3D viewport pick actions, World Tools menu presentation, RLVa audit
// snapshots, and camera mode transitions (Mirror Cycles 534 & 549 live wiring).

import Foundation

/// Action resolved from tapping a chip in `WorldToolsMenu`.
enum WorldViewportToolAction: Equatable {
    case presentSnapshotPreview
    case openDockedEepEditor
    case presentGesturesSheet
    case presentSearchSheet
    case presentCameraSheet
    case toggleQuickTouch
    case presentRlvaAuditSheet
    case presentDiagnosticsSheet
    case presentBuildStudio(localId: Int64, objectId: UUID?, label: String, initialFaceIndex: Int)
    case presentPoserSheet
    case presentOutfitLookbookSheet
    case presentAvatarHealthSheet
    case presentMcpControlCenter
    case triggerMcpKillSwitch
    case suspended(WorldToolSuspension)
    case unavailable
}

/// Full policy-resolved outcome for a `WorldToolsMenuItem` selection, pairing
/// the host action with the `WorldToolHostPolicy.resolve(tool:context:)` result.
struct WorldViewportToolResolution: Equatable {
    let tool: WorldTool
    let hostResolution: WorldToolHostResolution
    let action: WorldViewportToolAction
}

/// Outcome of a deliberate camera mode selection or cycle routed through
/// `SitCameraTransitionPolicy.apply(_:currentMode:override:)`.
struct WorldViewportCameraTransitionResult: Equatable {
    let rigMode: CameraRigMode
    let cameraModeValue: CameraModeValue
    let sitOverride: SitCameraTransitionPolicy.Override?
    let clearedSitOverride: Bool
    let hudLabel: String
    let announcement: String?
}

/// Pure-Swift viewport action coordinator in `LinkpointCore`.
///
/// Centralizes:
/// - World tool host resolution via `WorldToolHostPolicy.resolve(tool:context:)`
/// - 1-to-1 `CameraRigMode` <-> `CameraModeValue` mapping (`CameraRigCouplingPolicy`)
/// - Sit-camera override clearing via `SitCameraTransitionPolicy.apply(_:currentMode:override:)`
/// - Picked object Pay / Inspect / Sit eligibility and target construction
/// - Read-only RLVa audit projection from `RlvaRestrictionStore`
enum WorldViewportActionCoordinator {
    // MARK: - World Tools Menu Resolution (Mirror Cycle 534)

    /// Maps a `WorldToolsMenuItem` to its policy `WorldTool` classification.
    static func policyTool(for item: WorldToolsMenuItem) -> WorldTool {
        switch item {
        case .photo:
            return .phototools
        case .eepEditor:
            return .eepEditor
        case .rlva:
            return .rlvaAudit
        case .buildStudio:
            return .buildStudio
        case .poser:
            return .poser
        case .avatarHealth:
            return .avatarHealth
        case .gestures, .search, .camera, .quickTouch, .inspect3D, .outfits, .mcpAgent, .mcpKillSwitch:
            return .none
        }
    }

    /// Resolves a `WorldToolsMenuItem` tap using `WorldToolHostPolicy.resolve(tool:context:)`.
    static func resolveToolsMenuAction(
        item: WorldToolsMenuItem,
        selectedPick: WorldPickResult?,
        canOpenEepEditor: Bool,
        context: WorldToolHostContext = WorldToolHostContext()
    ) -> WorldViewportToolResolution {
        let mappedTool = policyTool(for: item)
        let hostResolution = WorldToolHostPolicy.resolve(tool: mappedTool, context: context)

        if let suspension = hostResolution.suspension {
            return WorldViewportToolResolution(
                tool: mappedTool,
                hostResolution: hostResolution,
                action: .suspended(suspension)
            )
        }

        let action: WorldViewportToolAction
        switch item {
        case .photo:
            action = .presentSnapshotPreview
        case .eepEditor:
            action = canOpenEepEditor ? .openDockedEepEditor : .unavailable
        case .gestures:
            action = .presentGesturesSheet
        case .search:
            action = .presentSearchSheet
        case .camera:
            action = .presentCameraSheet
        case .quickTouch:
            action = .toggleQuickTouch
        case .rlva:
            action = .presentRlvaAuditSheet
        case .inspect3D:
            action = .presentDiagnosticsSheet
        case .buildStudio:
            if let pick = selectedPick {
                action = .presentBuildStudio(
                    localId: pick.localId,
                    objectId: pick.fullId,
                    label: pick.label,
                    initialFaceIndex: pick.face
                )
            } else {
                action = .presentBuildStudio(
                    localId: 0,
                    objectId: nil,
                    label: "Selected Object",
                    initialFaceIndex: -1
                )
            }
        case .poser:
            action = .presentPoserSheet
        case .outfits:
            action = .presentOutfitLookbookSheet
        case .avatarHealth:
            action = .presentAvatarHealthSheet
        case .mcpAgent:
            action = .presentMcpControlCenter
        case .mcpKillSwitch:
            action = .triggerMcpKillSwitch
        }

        return WorldViewportToolResolution(
            tool: mappedTool,
            hostResolution: hostResolution,
            action: action
        )
    }

    // MARK: - Camera Mode Mapping & Sit-Camera Clearing (Mirror Cycle 549)

    /// Maps live core `CameraModeValue` to `CameraRigMode` per `CameraRigCouplingPolicy`.
    static func cameraRigMode(from mode: CameraModeValue) -> CameraRigMode {
        switch mode {
        case .thirdPerson:
            return .follow
        case .mouselook:
            return .mouselook
        case .orbit:
            return .freeOrbit
        case .flycam:
            return .cameraPan
        }
    }

    /// Maps `CameraRigMode` to live core `CameraModeValue` per `CameraRigCouplingPolicy`.
    static func cameraModeValue(from mode: CameraRigMode) -> CameraModeValue {
        switch mode {
        case .follow:
            return .thirdPerson
        case .mouselook:
            return .mouselook
        case .freeOrbit:
            return .orbit
        case .cameraPan:
            return .flycam
        }
    }

    /// Applies an explicit `CameraModeValue` selection through `SitCameraTransitionPolicy`,
    /// unconditionally clearing any active sit-camera override.
    static func applyCameraModeSelection(
        target: CameraModeValue,
        currentRigMode: CameraRigMode,
        sitOverride: SitCameraTransitionPolicy.Override?
    ) -> WorldViewportCameraTransitionResult {
        let targetRigMode = cameraRigMode(from: target)
        let transition: SitCameraTransitionPolicy.Transition
        switch targetRigMode {
        case .follow:
            transition = .enterMovementFollow
        case .mouselook:
            transition = currentRigMode == .mouselook ? .applyBookmark(.mouselook) : .toggleMouselook
        case .freeOrbit:
            transition = .enterCameraOnlyOrbit
        case .cameraPan:
            transition = .enterCameraOnlyPan
        }
        let outcome = SitCameraTransitionPolicy.apply(
            transition,
            currentMode: currentRigMode,
            override: sitOverride
        )
        return WorldViewportCameraTransitionResult(
            rigMode: outcome.mode,
            cameraModeValue: cameraModeValue(from: outcome.mode),
            sitOverride: outcome.override,
            clearedSitOverride: outcome.clearedOverride,
            hudLabel: outcome.mode.label,
            announcement: outcome.announcement
        )
    }

    /// Cycles the camera mode through `SitCameraTransitionPolicy.apply(.cycleMode, ...)`,
    /// clearing any active sit-camera override.
    static func applyCameraModeCycle(
        currentRigMode: CameraRigMode,
        sitOverride: SitCameraTransitionPolicy.Override?
    ) -> WorldViewportCameraTransitionResult {
        let outcome = SitCameraTransitionPolicy.apply(
            .cycleMode,
            currentMode: currentRigMode,
            override: sitOverride
        )
        return WorldViewportCameraTransitionResult(
            rigMode: outcome.mode,
            cameraModeValue: cameraModeValue(from: outcome.mode),
            sitOverride: outcome.override,
            clearedSitOverride: outcome.clearedOverride,
            hudLabel: outcome.mode.label,
            announcement: outcome.announcement
        )
    }

    // MARK: - Picked Object Actions

    /// True when the picked target can be sat on (non-avatar, non-HUD prim).
    static func canSit(on pick: WorldPickResult) -> Bool {
        !pick.isAvatar && !pick.isHudPrim
    }

    /// Builds the two-step `PaymentTarget` for a picked object or avatar, or `nil`
    /// when the picked prim has no resolved UUID yet.
    static func paymentTarget(for pick: WorldPickResult) -> PaymentTarget? {
        guard let fullId = pick.fullId else { return nil }
        if pick.isAvatar {
            return .resident(id: fullId, name: pick.label)
        }
        return PaymentTarget.objectTarget(
            id: fullId,
            name: pick.label,
            localId: pick.localId,
            knownOwnerId: nil,
            objectOwnerId: nil
        )
    }

    /// Projects a `WorldPickResult` into a `TextModeObject` for `ObjectInteractionSheetView`.
    static func inspectObject(for pick: WorldPickResult) -> TextModeObject {
        TextModeObject(
            localId: pick.localId,
            fullId: pick.fullId?.uuidString,
            isAvatar: pick.isAvatar,
            isAnimeshRoot: pick.isAnimesh
        )
    }

    // MARK: - RLVa Audit Projection

    /// Builds a deterministic, sorted read-only audit snapshot from `RlvaRestrictionStore`.
    static func rlvaAuditSnapshot(from store: RlvaRestrictionStore) -> RlvaAuditSnapshot {
        RlvaAuditPolicy.snapshot(from: store)
    }
}
