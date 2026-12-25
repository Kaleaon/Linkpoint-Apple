// Linkpoint for iOS — renderer crash-safety (mirror cycle 427,
// STAGED, sub-chunk B).
//
// Swift translation of Android e2584fd5bd8072965afb53e2838e0ac2734b96fa
// sub-chunk B only, read exactly from the pinned commit JSON staged
// in cycle 426 (PAT gh.py GET, GH_LIMIT=1000000, STATUS 200, 18
// files; B = Materials.kt +45/-23, WorldRenderer.kt +48,
// SharedRenderResourcePool.kt +14/-1, AutoBugReporter.kt +5,
// ViewerHost.kt region-breadcrumb hunk, FilamentRendererSafetyTest
// +55/-2, SharedRenderResourcePoolTest +10). Sub-chunk A was cycle
// 426; C (SafeListItem, #55) is cycle 428, NOT mirrored here.
// Landing BLOCKED on s896 flag — staged only, not landed to
// Kaleaon/Linkpoint-Apple. No Xcode here — Apple proof pending,
// UNVERIFIED-ON-APPLE.
//
// iOS parameters (translation, never Android/macOS copy):
// Swift/SwiftUI, Filament on Metal, base iosArm64 /
// iosSimulatorArm64 XCFramework; touch, single-window, safe areas
// owned by shell, strict lifecycle. Two honest deltas:
// 1. Filament destroy: Android catches IllegalArgumentException
//    from destroyMaterialInstance (Java precondition). The C++
//    Filament API on iOS does not throw a catchable Swift error —
//    a violated precondition there is not something this policy
//    claims to catch. The policy therefore models destroy as a
//    Bool-returning attempt the shell only makes when its
//    active-set scan proves the instance unbound; a refused /
//    deferred attempt keeps the instance retired for a later
//    pass, exactly Android's re-queue semantics.
// 2. Memory budget: iOS has unified memory — there is NO discrete
//    VRAM figure and NO Java heap to take 40% of. The 40% cap is
//    applied to a caller-supplied memory-budget byte count (the
//    landing wiring picks the source, e.g. an
//    os_proc_available_memory snapshot under memory pressure;
//    ProcessInfo.physicalMemory is total device RAM, not a
//    per-app limit, and is NOT silently substituted here).
// Pure value types only; no Filament/UIKit imports.

import Foundation

// MARK: - #71 refused material-instance destroy re-queue

/// Mirror of Android `MaterialRetirementLogic.reclaimUnused`.
enum MaterialRetirementLogic {
    /// Destroy every retired item whose native handle is not in
    /// `activeNativeObjects`. `onDestroy` returns true when the
    /// native destroy succeeded; a refused destroy (still bound
    /// to a renderable the active-set scan missed — #71) keeps
    /// the item retired for the next pass instead of crashing.
    /// `onRemoveRetired` runs only for items actually leaving
    /// retirement, so texture-binding tracking stays intact for
    /// refused destroys. Handle 0 (already destroyed natively)
    /// is purged from tracking without double-destroying and
    /// does not count as reclaimed. Returns the destroy count.
    static func reclaimUnused<T>(
        retired: inout [T],
        activeNativeObjects: Set<Int64>,
        nativeObjectOf: (T) -> Int64,
        onRemoveRetired: (T) -> Void = { _ in },
        onDestroy: (T) -> Bool
    ) -> Int {
        if retired.isEmpty { return 0 }
        var reclaimed = 0
        var kept: [T] = []
        kept.reserveCapacity(retired.count)
        for item in retired {
            let handle = nativeObjectOf(item)
            if handle == 0 {
                onRemoveRetired(item)
            } else if !activeNativeObjects.contains(handle) {
                if onDestroy(item) {
                    onRemoveRetired(item)
                    reclaimed += 1
                } else {
                    // Destroy refused: keep retired, retry later.
                    kept.append(item)
                }
            } else {
                // Still bound to a live renderable: keep retired.
                kept.append(item)
            }
        }
        retired = kept
        return reclaimed
    }
}

/// Android logs a refused destroy once per Materials instance
/// (`loggedRetiredDestroyRefusal`), not once per pass.
struct DestroyRefusalLogGate: Equatable {
    private(set) var loggedRefusal = false
    /// True only for the first refusal.
    mutating func shouldLogRefusal() -> Bool {
        if loggedRefusal { return false }
        loggedRefusal = true
        return true
    }
}

// MARK: - #51 camera-inside alpha-blend (glass) hide

/// Mirror of Android `CameraInsideAlphaPolicy`: an all-alpha-blend
/// object (glass sheet) whose oriented bounds contain the camera
/// renders as a uniform tint over the whole viewport; hide it
/// while inside, restore on exit. Opaque objects (rooms) and
/// avatars/attachments are never hidden.
enum CameraInsideAlphaPolicy {
    static let defaultNearMargin: Float = 0.05

    static func shouldHide(
        shaderPaths: [String],
        isAvatarOrAttachment: Bool,
        eye: CameraVec3,
        center: CameraVec3,
        halfExtents: CameraVec3,
        worldRot: CameraQuat,
        nearMargin: Float = defaultNearMargin
    ) -> Bool {
        if isAvatarOrAttachment { return false }
        if shaderPaths.isEmpty { return false }
        if !shaderPaths.allSatisfy({ $0 == "prim_blend" || $0 == "hidden" }) {
            return false
        }
        if !shaderPaths.contains("prim_blend") { return false }
        let inverse = CameraQuat(
            x: -worldRot.x, y: -worldRot.y, z: -worldRot.z, w: worldRot.w
        )
        let local = inverse.rotate(eye - center)
        return abs(local.x) <= halfExtents.x + nearMargin
            && abs(local.y) <= halfExtents.y + nearMargin
            && abs(local.z) <= halfExtents.z + nearMargin
    }

    /// Scene-graph transition, Android WorldRenderer loop: only
    /// touch the scene on a state change (remove entity when
    /// hiding, add it back when restoring).
    enum Transition: Equatable {
        case none
        case hideRemoveEntity
        case restoreAddEntity
    }

    static func transition(currentlyHidden: Bool, shouldHide: Bool) -> Transition {
        if shouldHide == currentlyHidden { return .none }
        return shouldHide ? .hideRemoveEntity : .restoreAddEntity
    }
}

// MARK: - #37/#44/#50 effective texture-pool budget cap

/// Mirror of Android `effectiveVramBudgetMb`: requested setting
/// clamped to 64...1024 MB, then capped at 40% of the memory
/// budget (floor 64 MB even when 40% is smaller). Integer order
/// is Android's exact: budgetMb = bytes / (1024*1024), cap =
/// budgetMb * 2 / 5. On iOS `memoryBudgetBytes` is caller-supplied
/// unified-memory budget, never a discrete VRAM figure (above).
func effectiveVramBudgetMb(requestedMb: Int, memoryBudgetBytes: Int64) -> Int {
    let capMb = memoryBudgetBytes / (1024 * 1024) * 2 / 5
    let clamped = min(max(requestedMb, 64), 1024)
    return min(clamped, Int(max(capMb, 64)))
}

/// Android `RenderMemoryBudget` tier ceiling (a180a783):
/// a constrained-tier device never resolves above this
/// effective budget, however large its physical RAM or
/// caller-supplied memory budget. Tighter caps from the
/// 40% rule above still win; standard/high-end are
/// uncapped by tier.
enum RenderMemoryBudget {
    static let constrainedTierVramCeilingMb = 256
}

/// Tier-aware form of `effectiveVramBudgetMb` (Android
/// `deviceTier` parameter, defaulting to STANDARD there;
/// explicit here so the two-argument form stays
/// unambiguous). The constrained ceiling is applied
/// after the 40% cap, exactly as Android applies
/// `min(baseCeiling, CONSTRAINED_TIER_VRAM_CEILING_MB)`
/// before clamping the request.
func effectiveVramBudgetMb(
    requestedMb: Int,
    memoryBudgetBytes: Int64,
    deviceTier: DeviceTier
) -> Int {
    let base = effectiveVramBudgetMb(
        requestedMb: requestedMb,
        memoryBudgetBytes: memoryBudgetBytes
    )
    guard deviceTier == .constrained else { return base }
    return min(base, RenderMemoryBudget.constrainedTierVramCeilingMb)
}

/// Pool split under the effective budget, Android
/// `updateVramBudgetMb` unchanged lines: texture cap =
/// clamp(effective/2, 32, 256) MB, geometry cap =
/// clamp(effective/3, 32, 192) MB. iOS SharedRenderResourcePool
/// already carries this split; only the 40% cap is new.
enum RenderPoolBudgetSplit {
    static func textureCapMb(effectiveMb: Int) -> Int {
        min(max(effectiveMb / 2, 32), 256)
    }

    static func geometryCapMb(effectiveMb: Int) -> Int {
        min(max(effectiveMb / 3, 32), 192)
    }
}

// MARK: - #50 breadcrumb dedupe

/// Mirror of Android AutoBugReporter consecutive-duplicate
/// suppression: compare AFTER sanitize + 240-char cap (iOS
/// recordBreadcrumb already redacts and prefixes 240); a repeat
/// of the immediately previous (category, message) is dropped
/// so it cannot flood the 60-item ring. Non-consecutive repeats
/// are kept.
enum BreadcrumbDedupe {
    static func shouldSuppress(
        lastCategory: String?,
        lastSanitizedMessage: String?,
        category: String,
        sanitizedMessage: String
    ) -> Bool {
        guard let lastCategory, let lastSanitizedMessage else { return false }
        return lastCategory == category && lastSanitizedMessage == sanitizedMessage
    }
}

/// Mirror of Android ViewerHost region breadcrumb: distinct on
/// (handle, name) instead of firing on every ~1 s position sync
/// (RegionInfo.position reference equality re-emitted constantly).
/// The distinct state updates on every emission, including nil /
/// blank-name ones; a breadcrumb (and last-known-region update)
/// fires only for a changed pair with a non-blank name.
struct RegionBreadcrumbGate: Equatable {
    private var lastHandle: UInt64?
    private var lastName: String?
    private var hasEmitted = false

    /// Returns the region name to breadcrumb, or nil.
    mutating func regionToBreadcrumb(handle: UInt64?, name: String?) -> String? {
        let changed = !hasEmitted || handle != lastHandle || name != lastName
        hasEmitted = true
        lastHandle = handle
        lastName = name
        guard changed, let name,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return name
    }
}
