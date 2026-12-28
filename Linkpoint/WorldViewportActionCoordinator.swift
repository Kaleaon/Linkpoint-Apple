// WorldViewportActionCoordinator.swift — Pure-Swift policy-driven coordinator
// for 3D viewport pick actions, World Tools menu presentation, RLVa audit
// snapshots, and camera mode transitions (Mirror Cycles 534 & 549 live wiring).

import Foundation
import simd

/// Action resolved from tapping a chip in `WorldToolsMenu`.
enum WorldViewportToolAction: Equatable {
    case presentSnapshotPreview
    case presentVisualLens
    case openDockedEepEditor
    case presentGesturesSheet
    case presentSearchSheet
    case presentCameraSheet
    case toggleQuickTouch
    case togglePictureInPicture
    case toggleHighlightTransparent
    case openBeaconsPanel
    case presentRlvaAuditSheet
    case presentDiagnosticsSheet
    case presentBuildStudio(localId: Int64, objectId: UUID?, label: String, initialFaceIndex: Int)
    case presentPoserSheet
    case presentPoseStandSheet
    case presentOutfitLookbookSheet
    case presentAvatarHealthSheet
    case openDockedAnimationExplorer
    case openDockedScriptDebug
    case presentSoundExplorerSheet
    case presentPathfindingSheet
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
        case .animationExplorer:
            return .animationExplorer
        case .gestures, .search, .camera, .quickTouch, .pictureInPicture, .highlightTransparent, .beacons, .inspect3D, .poseStand, .outfits, .scriptDebug, .soundExplorer, .pathfinding, .mcpAgent, .mcpKillSwitch, .visualLens:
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
        case .visualLens:
            action = .presentVisualLens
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
        case .pictureInPicture:
            action = .togglePictureInPicture
        case .highlightTransparent:
            action = .toggleHighlightTransparent
        case .beacons:
            action = .openBeaconsPanel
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
        case .poseStand:
            action = .presentPoseStandSheet
        case .outfits:
            action = .presentOutfitLookbookSheet
        case .avatarHealth:
            action = .presentAvatarHealthSheet
        case .animationExplorer:
            action = .openDockedAnimationExplorer
        case .scriptDebug:
            action = .openDockedScriptDebug
        case .soundExplorer:
            action = .presentSoundExplorerSheet
        case .pathfinding:
            action = .presentPathfindingSheet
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

    // MARK: - Primary Pick Click-Action Dispatch

    /// Outcome of dispatching a primary click or tap on an in-world object or avatar.
    enum PrimaryPickAction: Equatable {
        case touch(WorldPickResult)
        case showPickCard(WorldPickResult)
        case sit(WorldPickResult)
        case buy(WorldPickResult)
        case pay(PaymentTarget)
        case openContents(TextModeObject)
        case playParcelMedia
        case openSharedMedia(WorldPickResult, faceIndex: Int)
        case zoom(
            target: SIMD3<Float>,
            distanceMeters: Float?,
            minDistanceLimit: Float?,
            maxDistanceLimit: Float?
        )
        case blockedByRlva(notice: String)
        case ignore
    }

    /// Merges `RlvaRestrictionStore` sit/sittp/unsit rules into a
    /// `RlvaRunSitLockPolicy.Restrictions` snapshot so sit click actions honor
    /// both `RlvaRestrictionStore` and `RenderingSettingsStore.rlvaRunSitRestrictions`.
    static func effectiveSitRestrictions(
        store: RlvaRestrictionStore,
        base: RlvaRunSitLockPolicy.Restrictions = RlvaRunSitLockPolicy.Restrictions()
    ) -> RlvaRunSitLockPolicy.Restrictions {
        var merged = base
        guard store.enabled else {
            return merged
        }
        merged.enabled = true
        if store.isRestricted("sit") {
            merged.sitLocked = true
        }
        if store.isRestricted("sitground") {
            merged.sitGroundLocked = true
        }
        if store.isRestricted("unsit") {
            merged.unsitLocked = true
        }
        let storeSitTpKeys = store.byObject.values.map { Array($0) }
        if !storeSitTpKeys.isEmpty {
            merged.sitTpKeysByObject.append(contentsOf: storeSitTpKeys)
        }
        return merged
    }

    /// Evaluates whether sitting on `pick` is blocked by RLVa restrictions,
    /// returning a user-facing notice string when blocked or `nil` when allowed.
    static func sitBlockedNotice(
        rlvaStore: RlvaRestrictionStore,
        runSitRestrictions: RlvaRunSitLockPolicy.Restrictions = RlvaRunSitLockPolicy.Restrictions(),
        avatarDistanceMeters: Double?,
        isSeated: Bool
    ) -> String? {
        let effective = effectiveSitRestrictions(store: rlvaStore, base: runSitRestrictions)
        switch RlvaRunSitLockPolicy.sitOnDecision(
            restrictions: effective,
            avatarDistanceMeters: avatarDistanceMeters,
            isSeated: isSeated
        ) {
        case .allow:
            return nil
        case .blocked(.sitLocked):
            return "Sitting is blocked by RLVa."
        case .blocked(.groundSitLocked):
            return "Ground sitting is blocked by RLVa."
        case .blocked(.unsitLocked):
            return "Standing up or switching seats is blocked by RLVa."
        case .blocked(.tooFar(let maxMeters)):
            return String(format: "RLVa limits sitting to %.1f m.", maxMeters)
        case .blocked(.unknownDistance(let maxMeters)):
            return String(format: "RLVa limits sitting to %.1f m.", maxMeters)
        }
    }

    /// Resolves primary click/tap behavior for an in-world pick across macOS,
    /// iOS, and visionOS.
    ///
    /// - Explicit non-touch click actions (`sit`, `buy`, `pay`, `open`,
    ///   `playMedia`, `openMedia`, `zoom`, `disabled`, `ignore`) dispatch
    ///   directly even when `quickTouchEnabled` is `false`.
    /// - Default `.touch` preserves existing behavior (`touchObject` when
    ///   `quickTouchEnabled` is `true`, otherwise `pickActionCard`).
    /// - Worn HUD prims (`isHudPrim`) keep their dedicated HUD handler and are
    ///   never dispatched through world click actions.
    /// - Avatar picks (`isAvatar`) never dispatch object-only click actions
    ///   (Sit, Buy, Open, Play Media, Open Media, Take, Delete).
    static func resolvePrimaryPickAction(
        pick: WorldPickResult,
        resolvedActions: WorldPickResolvedActions,
        quickTouchEnabled: Bool,
        rlvaStore: RlvaRestrictionStore = RlvaRestrictionStore(),
        runSitRestrictions: RlvaRunSitLockPolicy.Restrictions = RlvaRunSitLockPolicy.Restrictions(),
        isSeated: Bool = false,
        canPreviewPurchase: Bool = true,
        locale: Locale = .current
    ) -> PrimaryPickAction {
        if pick.isHudPrim {
            return .ignore
        }
        if resolvedActions.isAvatar || pick.isAvatar {
            return .showPickCard(pick)
        }

        switch resolvedActions.clickAction {
        case .touch:
            if quickTouchEnabled {
                if let notice = RlvaUiGateDecision.worldTouchBlockedNotice(
                    store: rlvaStore,
                    locale: locale
                ) {
                    return .blockedByRlva(notice: notice)
                }
                if let notice = RlvaUiGateDecision.farTouchBlockedNotice(
                    maxTouchMeters: rlvaStore.maxTouchDistanceMeters(),
                    distanceMeters: pick.distanceMeters,
                    isHudOrSelfAttached: false,
                    locale: locale
                ) {
                    return .blockedByRlva(notice: notice)
                }
                return .touch(pick)
            }
            return .showPickCard(pick)

        case .sit:
            if let notice = sitBlockedNotice(
                rlvaStore: rlvaStore,
                runSitRestrictions: runSitRestrictions,
                avatarDistanceMeters: Double(pick.distanceMeters),
                isSeated: isSeated
            ) {
                return .blockedByRlva(notice: notice)
            }
            return .sit(pick)

        case .buy:
            guard canPreviewPurchase else {
                return .showPickCard(pick)
            }
            return .buy(pick)

        case .pay:
            let payTarget = paymentTarget(for: pick) ?? resolvedActions.paymentTarget
            if let payTarget {
                return .pay(payTarget)
            }
            return .showPickCard(pick)

        case .open:
            return .openContents(resolvedActions.object)

        case .playMedia:
            return .playParcelMedia

        case .openMedia:
            return .openSharedMedia(pick, faceIndex: pick.face)

        case .zoom:
            let minLimit = rlvaStore.minCameraDistanceMeters()
            let maxLimit = rlvaStore.maxCameraDistanceMeters()
            let suggested = min(max(pick.distanceMeters * 0.45, 2.0), 4.5)
            let clamped = RlvaCameraClampPolicy.clamp(
                suggested,
                minLimit: minLimit,
                maxLimit: maxLimit,
                rigMin: CameraRigCouplingPolicy.minDistance,
                rigMax: CameraRigCouplingPolicy.maxDistance
            )
            return .zoom(
                target: pick.worldPosition,
                distanceMeters: clamped,
                minDistanceLimit: minLimit,
                maxDistanceLimit: maxLimit
            )

        case .disabled, .ignore:
            return .ignore
        }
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
