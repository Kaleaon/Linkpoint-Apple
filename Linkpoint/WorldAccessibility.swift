// Linkpoint for iOS — accessible world surface (design §14).
//
// The accessible 3D world surface + virtual-node builders, in iOS
// parameters. Mirror cycle 78 of Android Merge PR #17
// (`8c719052f149677711630e220100df564eb7bd59`, 2026-12-02T22:05:34Z,
// "fix(a11y,input): add accessible WorldSurfaceView, single-pointer
// HUD/world controls, and viewport-scoped key handling").
//
// Grounded (read at the merge, blob-SHA-verified — see
// docs/WORLD-HUD-A11Y-IOS.md for the full table):
// - `WorldSurfaceView.kt` (merge blob `b5bdfc4d`) — the accessible
//   view, virtual nodes, id spaces, node cache, hit priority.
// - `HudRenderer.kt` (merge blob `447d8905`) — `virtualNodes()` +
//   `activateVirtualPrim()`.
// - `WorldRenderer.kt` (merge blob `a1ccf7cd`) —
//   `selectInteractiveTargets` + `buildVirtualAccessibilityNodes` +
//   `handleVirtualNodeClick` + the `Touch` pointer routing.
// - Parity spec S1–S18 / vectors V1–V18 / traps T1–T13:
//   `~/workspace/goals/linkpoint-viewer-new-version-continual-development/hidden_files/mirror78-android-spec.md`.
// - The macOS translation (`MacWorldAccessibility.swift`, landed
//   cycle 78 on Kaleaon/linkpoint-mac `22064cb2`) was read as the
//   sibling reference; the iOS decisions below diverge from it
//   where iOS parameters differ (notably D-WA-IOS-2: UIKit shares
//   Android's top-left origin, so no coordinate flip).
//
// iOS parameters honoured:
// - VoiceOver, not TalkBack: the surface is a `UIView` exposing
//   its interactive children through `accessibilityElements`
//   (T12's iOS form of `ExploreByTouchHelper` virtual nodes).
// - Touch, single window, safe areas/notch: one finger drives HUD
//   vs world unambiguously; a second finger only feeds the pinch
//   ratio (S8/S9); the surface lays out inside the safe area.
// - No Filament world view exists in this shell yet (ConnectedView
//   is still the placeholder) — this file is renderer-ready, not
//   renderer-wired: the builders take renderer-supplied values
//   (placements, candidates, pose, projection) and the surface
//   exposes closures the world-view chunk wires when it lands
//   (O78.1).
//
// Decisions:
// - D-WA-IOS-1 The surface is NOT itself an accessibility element
//   (`isAccessibilityElement = false`); VoiceOver walks its
//   `accessibilityElements`, whose FIRST element is the host
//   ("3D World Viewport", activatable — a VoiceOver double-tap on
//   it taps the viewport centre, the trunk's `performClick`) and
//   the rest are the virtual node buttons. That is the iOS form
//   of the trunk's focusable host node with virtual children
//   (S1): a plain `UIView` cannot be both element and container,
//   so the host is an element IN the list.
// - D-WA-IOS-2 UIKit coordinates are top-left origin, y down —
//   the SAME orientation as the trunk's Rects
//   (`HudRenderer.kt:154-240`, `WorldRenderer.kt:865-964`), so
//   the projection math is copied without the flip macOS needed
//   (D-WA-2 there): `py = (1 - ndcY) * 0.5 * h` is the value on
//   both platforms.
// - D-WA-IOS-3 The trunk's `roleDescription` has no iOS
//   counterpart: nodes carry `accessibilityTraits = .button`
//   (they are all activatable) and the role words live in the
//   spoken label itself ("HUD button" is implied by the trait;
//   "Resident" / "Interactive object" / "Object" are in the
//   label text, S4). The host element likewise carries
//   `.button` (it activates to a centre tap).
// - D-WA-IOS-4 ONE minimum target floor — 48 pt for HUD prims
//   AND scene objects (S5 / trap T1). The trunk uses 36 px for
//   HUD nodes (`HudRenderer.kt:176`) and 48 px for scene nodes
//   (`WorldRenderer.kt:873`) — raw pixels, so on a 3x-density
//   screen 36 px is ~12 dp, far below any accessibility floor.
//   iOS uses points throughout, so one 48 pt floor applies
//   identically to both builders (the macOS D-WA-5 choice).
// - D-WA-IOS-5 The virtual-id mapping is COLLISION-FREE (S2 /
//   trap T2). The trunk masks localId to 28 bits
//   (`& 0x0FFF_FFFF`, `WorldSurfaceView.kt:372-376`) — two
//   objects sharing low 28 bits would collide. iOS keeps the
//   full id: HUD `2^60 | localId`, scene `2^61 | localId` (SL
//   local ids are 32-bit, so no id ever reaches bit 60); a HUD
//   node and a scene node for the same localId still never
//   collide, and two different localIds never collide either
//   (the macOS D-WA-6 choice).
// - D-WA-IOS-6 HUD projection is a renderer-supplied closure
//   (`(SIMD3<Float>) -> CGPoint` in view points). iOS has no
//   HUD placement math yet — no `HudPlacement` / `HudLayout`
//   equivalent exists in this shell — so the builder does
//   bounds / minimum-target / sort / label only, and the
//   world-view chunk supplies the closure from its HUD layout
//   (the trunk's `HudLayout.fitMatrix` equivalent) when it
//   lands. The builder invents no placement math.
// - D-WA-IOS-7 VoiceOver waives the tap DURATION limit (S10 /
//   trap T6, the trunk's TalkBack waiver in iOS form):
//   while `UIAccessibility.isVoiceOverRunning` a tap is any
//   non-dragged touch-up regardless of duration. The 24 pt
//   drag slop still applies — a VoiceOver long-press drag
//   still orbits/pans, never taps.
// - D-WA-IOS-8 The second finger only feeds the pinch ratio
//   (S9): while two touches are down, moves report the pinch
//   scale factor ONLY (no orbit/pan deltas); a one-finger drag
//   already in progress keeps its orbit/pan meaning, and the
//   pinch takes over scale/zoom only while both fingers are
//   down. The renderer applies the factor to the HUD scale
//   (HUD shown) or the camera distance (no HUD), clamped to
//   the S18 limits — the view never decides which.
//
// UNVERIFIED-ON-APPLE: no Xcode compile here; the VoiceOver
// walkthrough (host element + button children exposed, `.press`
// reaching `accessibilityActivate`), the touch split on device,
// and the projection closure against a real HUD are
// first-build pins (T78.4–T78.6).

import Foundation
import QuartzCore
import simd
#if canImport(CoreGraphics)
    import CoreGraphics
#endif
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

// MARK: - Virtual world node (WorldSurfaceView.kt:22-44)

/// One projected 2D screen node exposed through
/// `WorldSurfaceView`'s accessibility elements, for worn HUD
/// child prim buttons and bounded nearby interactive 3D
/// objects/avatars. The trunk's `VirtualWorldNode`
/// (`WorldSurfaceView.kt:22-44`) in UIKit coordinates:
/// `frame` and `center` are view points (origin top-left),
/// where the trunk's `boundsInParent` / `centerXPx` /
/// `centerYPx` are the same orientation (D-WA-IOS-2).
struct WorldVirtualNode: Equatable {
    var virtualId: Int
    var frame: CGRect
    var label: String
    var roleDescription: String?
    var isHudPrim: Bool
    var localId: Int64
    var center: CGPoint
    /// Higher priority wins when hover / tap rects overlap
    /// (e.g. a HUD child button over a HUD panel).
    var hitPriority: Float = 0
}

// MARK: - Virtual ids (WorldSurfaceView.kt:372-376)

/// The virtual-id bit layout (`WorldSurfaceView.kt:372-376`,
/// D-WA-IOS-5, spec S2 / trap T2). The trunk masks localId to
/// 28 bits — a latent collision. iOS keeps the FULL id:
/// HUD `2^60 | localId`, scene `2^61 | localId`. SL local ids
/// are 32-bit, so no id ever reaches bit 60 and the two
/// spaces can never collide with each other or within
/// themselves. Both ids stay positive (spec V6).
enum WorldVirtualId {
    static let hudBase = 1 << 60
    static let sceneBase = 2 << 60

    static func hudVirtualId(localId: Int64) -> Int {
        hudBase | Int(localId)
    }

    static func sceneVirtualId(localId: Int64) -> Int {
        sceneBase | Int(localId)
    }
}

/// The trunk's hit-priority comparison
/// (`WorldSurfaceView.kt:227-237`, spec S5): a HUD prim beats
/// a scene object; then the higher `hitPriority`; then the
/// smaller rect wins over the larger container rect.
/// Returns a positive number when `a` outranks `b`.
func compareWorldNodeHitPriority(_ a: WorldVirtualNode, _ b: WorldVirtualNode) -> Int {
    if a.isHudPrim != b.isHudPrim { return a.isHudPrim ? 1 : -1 }
    if a.hitPriority != b.hitPriority { return a.hitPriority > b.hitPriority ? 1 : -1 }
    let areaA = a.frame.width * a.frame.height
    let areaB = b.frame.width * b.frame.height
    if areaA == areaB { return 0 }
    return areaA < areaB ? 1 : -1
}

// MARK: - Node cache (WorldSurfaceView.kt:370, 193-208)

/// The virtual-node cache: a rebuild at most every 750 ms
/// for one viewport size (`WorldSurfaceView.kt:370`,
/// `NODE_CACHE_TTL_MS = 750` — "refresh virtual nodes at
/// ~1.3 Hz max so 15,000-object scenes never stall TalkBack
/// queries"). `invalidate()` forces the next query to
/// rebuild, which `WorldSurfaceView.invalidateVirtualNodes`
/// calls whenever the HUD or the scene changes.
struct WorldNodeCache {
    /// Refresh virtual nodes at ~1.3 Hz max (trunk constant).
    static let ttlMs: Int64 = 750

    private(set) var nodes: [WorldVirtualNode] = []
    private var cachedAtMs: Int64 = 0
    private var cachedWidth: CGFloat = -1
    private var cachedHeight: CGFloat = -1

    /// The cached nodes when the size matches and the cache
    /// is fresh, else the freshly built nodes (which replace
    /// the cache). `nowMs` is milliseconds since boot
    /// (`DispatchTime.now().uptimeNanoseconds / 1_000_000`).
    mutating func value(
        width: CGFloat, height: CGFloat, nowMs: Int64,
        build: () -> [WorldVirtualNode]
    ) -> [WorldVirtualNode] {
        if width > 0 && height > 0
            && width == cachedWidth && height == cachedHeight
            && nowMs - cachedAtMs < Self.ttlMs {
            return nodes
        }
        let fresh = build()
        nodes = fresh
        cachedWidth = width
        cachedHeight = height
        cachedAtMs = nowMs
        return fresh
    }

    mutating func invalidate() {
        cachedAtMs = 0
    }
}

// MARK: - Labels (HudRenderer.kt:226-252, WorldRenderer.kt:820-852)

/// The trunk's HUD node label rule
/// (`HudRenderer.kt:226-252`): known name + hover text when
/// both exist and differ, else whichever exists, else
/// "<root> Button"; the suffix names the HUD and the link
/// number when the linkset has more than one prim, "(Link
/// 1)" for a lone unnamed prim, "(HUD)" otherwise.
func hudNodeLabel(
    knownName: String?, hoverText: String?,
    rootLabel: String, linkNumber: Int, totalPlacements: Int
) -> String {
    var base: String
    switch (knownName, hoverText) {
    case let (name?, hover?) where name.lowercased() != hover.lowercased():
        base = "\(name): \(hover)"
    case (_, let hover?):
        base = hover
    case (let name?, _):
        base = name
    default:
        base = "\(rootLabel) Button"
    }
    if totalPlacements > 1 {
        return "\(base) (\(rootLabel), Link \(linkNumber))"
    } else if knownName == nil && hoverText == nil {
        return "\(base) (Link 1)"
    }
    return "\(base) (HUD)"
}

/// The first non-empty line of an object's hover text,
/// trimmed to 64 characters (`HudRenderer.kt:232-236`).
/// Nil when the object carries no hover text.
func firstHoverLine(_ text: String?, maxLength: Int = 64) -> String? {
    guard let text else { return nil }
    for rawLine in text.components(separatedBy: .newlines) {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        if !line.isEmpty {
            return String(line.prefix(maxLength))
        }
    }
    return nil
}

// MARK: - HUD node builder (HudRenderer.kt:154-258)

/// One HUD linkset prim for the accessibility projection:
/// its linkset node (position / rotation / scale) plus the
/// label sources the trunk reads live from the scene
/// (`HudRenderer.kt:180-183, 226-236`): the resolved name
/// and the first hover-text line. The renderer supplies the
/// live values; this builder never reads the scene itself.
struct WorldHudA11yPlacement {
    var localId: Int64
    var position: SIMD3<Float>
    var rotation: simd_quatf
    var scale: SIMD3<Float>
    var knownName: String?
    var hoverText: String?
}

enum WorldHudNodeBuilder {
    /// The ONE minimum target floor, in points — 48 pt for
    /// HUD prims AND scene objects (D-WA-IOS-4, spec S5 /
    /// trap T1). The trunk's HUD floor is 36 px
    /// (`HudRenderer.kt:176`); iOS raises it to the shared
    /// 48 pt floor rather than copying the inconsistency.
    static let minTargetPt: CGFloat = 48

    /// Project the displayed HUD linkset's prims into
    /// `WorldVirtualNode`s for the viewport size. `project`
    /// is the renderer-supplied HUD-space → view-point
    /// mapping (D-WA-IOS-6 — the trunk's
    /// `HudLayout.fitMatrix` + `applyMatrix` step,
    /// `HudRenderer.kt:166-175`, expressed by the renderer
    /// when the world view lands); `rootLabel` is the
    /// displayed HUD's label ("HUD <point>" when the name
    /// is unknown — `HudRenderer.kt:166-169`). Prims fully
    /// outside the viewport are skipped; undersized rects
    /// are enlarged around their centre to the 48 pt
    /// minimum. The result is sorted for VoiceOver
    /// traversal: by row (top first, 24 pt rows), then
    /// left, then higher priority first
    /// (`HudRenderer.kt:256`).
    static func hudNodes(
        placements: [WorldHudA11yPlacement],
        project: (SIMD3<Float>) -> CGPoint,
        viewSize: CGSize,
        rootLabel: String
    ) -> [WorldVirtualNode] {
        let viewWidth = viewSize.width
        let viewHeight = viewSize.height
        guard viewWidth > 0 && viewHeight > 0 else { return [] }
        let minTarget = min(minTargetPt, viewWidth, viewHeight)

        var out: [WorldVirtualNode] = []
        out.reserveCapacity(placements.count)
        let cornerOffsets: [Float] = [-1.0, 1.0]

        for (index, placement) in placements.enumerated() {
            var minX = CGFloat.greatestFiniteMagnitude
            var maxX = -CGFloat.greatestFiniteMagnitude
            var minY = CGFloat.greatestFiniteMagnitude
            var maxY = -CGFloat.greatestFiniteMagnitude
            var frontZ: Float = -.greatestFiniteMagnitude

            for sx in cornerOffsets {
                for sy in cornerOffsets {
                    for sz in cornerOffsets {
                        let half = placement.scale / 2
                        let corner = SIMD3<Float>(sx * half.x, sy * half.y, sz * half.z)
                        let rotated = placement.rotation.act(corner)
                        let hudPt = placement.position + rotated
                        let viewPt = project(hudPt)
                        minX = min(minX, viewPt.x)
                        maxX = max(maxX, viewPt.x)
                        minY = min(minY, viewPt.y)
                        maxY = max(maxY, viewPt.y)
                        frontZ = max(frontZ, hudPt.z)
                    }
                }
            }

            if maxX < 0 || minX > viewWidth || maxY < 0 || minY > viewHeight {
                continue
            }

            let cx = ((minX + maxX) / 2).clamped(to: 0 ... viewWidth)
            let cy = ((minY + maxY) / 2).clamped(to: 0 ... viewHeight)
            var left = Int(minX.rounded()).clamped(to: 0 ... (Int(viewWidth) - 1))
            var right = Int(maxX.rounded()).clamped(to: (left + 1) ... Int(viewWidth))
            var top = Int(minY.rounded()).clamped(to: 0 ... (Int(viewHeight) - 1))
            var bottom = Int(maxY.rounded()).clamped(to: (top + 1) ... Int(viewHeight))

            if CGFloat(right - left) < minTarget {
                let halfSpan = Int(minTarget / 2)
                left = (Int(cx.rounded()) - halfSpan).clamped(to: 0 ... max(Int(viewWidth) - Int(minTarget), 0))
                right = min(left + Int(minTarget), Int(viewWidth))
            }
            if CGFloat(bottom - top) < minTarget {
                let halfSpan = Int(minTarget / 2)
                top = (Int(cy.rounded()) - halfSpan).clamped(to: 0 ... max(Int(viewHeight) - Int(minTarget), 0))
                bottom = min(top + Int(minTarget), Int(viewHeight))
            }

            let linkNumber = index + 1
            let label = hudNodeLabel(
                knownName: placement.knownName,
                hoverText: placement.hoverText,
                rootLabel: rootLabel,
                linkNumber: linkNumber,
                totalPlacements: placements.count
            )
            // Child prims outrank the root (HudRenderer.kt:249).
            let priority: Float = (index > 0 ? 10 : 0) + frontZ
            out.append(WorldVirtualNode(
                virtualId: WorldVirtualId.hudVirtualId(localId: placement.localId),
                frame: CGRect(x: CGFloat(left), y: CGFloat(top),
                              width: CGFloat(right - left), height: CGFloat(bottom - top)),
                label: label,
                roleDescription: "HUD button",
                isHudPrim: true,
                localId: placement.localId,
                center: CGPoint(x: cx, y: cy),
                hitPriority: priority
            ))
        }

        // VoiceOver traversal order (HudRenderer.kt:256):
        // row first, then left, then higher priority first.
        out.sort {
            let rowA = Int($0.frame.minY / 24)
            let rowB = Int($1.frame.minY / 24)
            if rowA != rowB { return rowA < rowB }
            if $0.frame.minX != $1.frame.minX { return $0.frame.minX < $1.frame.minX }
            return $0.hitPriority > $1.hitPriority
        }
        return out
    }
}

// MARK: - Scene target selection (WorldRenderer.kt:801-863)

/// One scene candidate for the accessibility selection:
/// the fields the trunk's `selectInteractiveTargets`
/// (`WorldRenderer.kt:805-863`) reads from its already-sorted
/// `DrawCandidate` list. `distSq` is the squared distance
/// from the camera; the list must arrive sorted by it
/// ascending — the trunk `break`s at the 64 m bound, so an
/// unsorted list would silently drop near objects.
struct WorldSceneA11yCandidate {
    var localId: Int64
    var worldPos: SIMD3<Float>
    var worldRot: simd_quatf
    var scale: SIMD3<Float>
    var isAvatar: Bool
    /// True when the object is a child prim (`parentId != 0`
    /// — the trunk skips non-avatar children).
    var hasParent: Bool
    /// True when the object is owned by / attached to an
    /// avatar (`ownerAvatar != null || attachRoot != null` —
    /// the trunk skips those outright).
    var isAttachedOrOwned: Bool
    /// True for the user's own avatar (never a target).
    var isSelf: Bool
    var distSq: Float
    var knownName: String?
    var hoverText: String?
    /// True when the object's update flags carry
    /// FLAG_OBJECT_SCRIPTED (`WorldRenderer.kt:2030`, 0x4).
    var scripted: Bool
}

/// One selected interactive scene target: the object plus
/// the label and role VoiceOver speaks for it.
struct WorldInteractiveSceneTarget {
    var localId: Int64
    var worldPos: SIMD3<Float>
    var worldRot: simd_quatf
    var scale: SIMD3<Float>
    var isAvatar: Bool
    var distMeters: Float
    var label: String
    var roleDescription: String
}

/// The camera pose the scene projection reads (the trunk's
/// `lastCameraPose` — `WorldRenderer.kt:242` — eye / center /
/// up, plus the field of view the trunk reads from
/// `cameraRig.fovDegrees`, clamped 25–110° at
/// `WorldRenderer.kt:214-216`).
struct WorldCameraPose {
    var eye: SIMD3<Float>
    var center: SIMD3<Float>
    var up: SIMD3<Float>
    var fovDegrees: Float
}

enum WorldSceneNodeBuilder {
    /// At most 20 scene nodes (`WorldRenderer.kt:2027`).
    static let maxVirtualSceneNodes = 20
    /// At most 64 m from the camera (`WorldRenderer.kt:2028`).
    static let maxA11ySceneDistance: Float = 64
    /// The scripted-object update flag (`WorldRenderer.kt:2030`).
    static let flagObjectScripted: Int64 = 0x4
    /// The trunk's minimum scene target, in points — the
    /// same 48 pt floor as the HUD builder (D-WA-IOS-4,
    /// spec S5 / trap T1: one floor for both node kinds).
    static let minTargetPt: CGFloat = 48
    /// The trunk's near plane for the projection
    /// (`WorldRenderer.kt:2042`).
    static let cameraNear: Float = 0.1

    /// Select a bounded set (at most 20) of nearby avatars
    /// and interactive / named / scripted root objects from
    /// the distance-sorted candidates (`WorldRenderer.kt:
    /// 805-863`): avatars always prioritise; scripted, named,
    /// or hover-text objects prioritise; unnamed unscripted
    /// prims fill only the remaining slots, in distance
    /// order. The sync runs at most 1 Hz on the renderer
    /// side (`WorldRenderer.kt:781-784`) — this function is
    /// the pure selection, the renderer owns the cadence.
    static func selectInteractiveTargets(
        candidates: [WorldSceneA11yCandidate]
    ) -> [WorldInteractiveSceneTarget] {
        var prioritized: [WorldInteractiveSceneTarget] = []
        prioritized.reserveCapacity(maxVirtualSceneNodes)
        var fallbackPrims: [WorldInteractiveSceneTarget] = []
        fallbackPrims.reserveCapacity(maxVirtualSceneNodes)
        let maxDistSq = maxA11ySceneDistance * maxA11ySceneDistance

        for candidate in candidates {
            if candidate.isSelf { continue }
            if candidate.isAttachedOrOwned { continue }
            if !candidate.isAvatar && candidate.hasParent { continue }
            if candidate.distSq > maxDistSq { break }

            let dist = candidate.distSq.squareRoot()
            let knownName = candidate.knownName?.trimmingCharacters(in: .whitespaces)
                .nonEmptyOrNil
            let hoverText = firstHoverLine(candidate.hoverText, maxLength: 48)
            let distText = String(format: "%.1f", dist)

            if candidate.isAvatar {
                let name = knownName ?? hoverText ?? "Resident #\(candidate.localId)"
                prioritized.append(WorldInteractiveSceneTarget(
                    localId: candidate.localId,
                    worldPos: candidate.worldPos,
                    worldRot: candidate.worldRot,
                    scale: candidate.scale,
                    isAvatar: true,
                    distMeters: dist,
                    label: "\(name), Resident, \(distText) meters",
                    roleDescription: "Resident"
                ))
            } else {
                let baseName = knownName ?? hoverText ?? "Object #\(candidate.localId)"
                let detail: String
                if let knownName, let hoverText, knownName.lowercased() != hoverText.lowercased() {
                    detail = "\(knownName): \(hoverText)"
                } else {
                    detail = baseName
                }
                let suffix = candidate.scripted ? "Interactive object" : "Object"
                let target = WorldInteractiveSceneTarget(
                    localId: candidate.localId,
                    worldPos: candidate.worldPos,
                    worldRot: candidate.worldRot,
                    scale: candidate.scale,
                    isAvatar: false,
                    distMeters: dist,
                    label: "\(detail), \(suffix), \(distText) meters",
                    roleDescription: suffix
                )
                if candidate.scripted || knownName != nil || hoverText != nil {
                    prioritized.append(target)
                } else if fallbackPrims.count < maxVirtualSceneNodes {
                    fallbackPrims.append(target)
                }
            }
            if prioritized.count >= maxVirtualSceneNodes { break }
        }

        if prioritized.count < maxVirtualSceneNodes {
            for fallback in fallbackPrims {
                prioritized.append(fallback)
                if prioritized.count >= maxVirtualSceneNodes { break }
            }
        }
        return prioritized
    }

    /// Project the selected targets into
    /// `WorldVirtualNode`s for the viewport size
    /// (`WorldRenderer.kt:865-964`): the camera basis from
    /// the pose, the vertical half-FOV, the object's eight
    /// oriented-box corners, the 48 pt minimum target, and
    /// the centre within ±1.15 NDC. Targets behind the near
    /// plane or fully outside the viewport are skipped.
    /// Avatars use the trunk's half-extents (0.32 × 0.38 ×
    /// half-height, height clamped 0.6–4.0 m —
    /// `WorldRenderer.kt:893-896`); objects use half their
    /// scale, each axis at least 0.08 m
    /// (`WorldRenderer.kt:897-903`). UIKit y-down
    /// (D-WA-IOS-2): `py = (1 - ndcY) * 0.5 * h`, the
    /// trunk's value verbatim.
    static func sceneNodes(
        targets: [WorldInteractiveSceneTarget],
        pose: WorldCameraPose,
        viewSize: CGSize
    ) -> [WorldVirtualNode] {
        let viewWidth = viewSize.width
        let viewHeight = viewSize.height
        guard viewWidth > 0 && viewHeight > 0 else { return [] }
        let fwd = SceneMath.normalized(pose.center - pose.eye)
        let right = SceneMath.normalized(simd_cross(fwd, pose.up))
        let camUp = SceneMath.normalized(simd_cross(right, fwd))
        let halfFov = (pose.fovDegrees * 0.5).clamped(to: 5 ... 85)
        let tanHalfFov = tan(halfFov * .pi / 180)
        let safeAspect = max(Float(viewWidth / viewHeight), 0.2)
        let minTarget = min(minTargetPt, viewWidth, viewHeight)
        let cornerSigns: [Float] = [-1, 1]

        var out: [WorldVirtualNode] = []
        out.reserveCapacity(targets.count)

        for target in targets {
            let relCenter = target.worldPos - pose.eye
            let centerDepth = simd_dot(relCenter, fwd)
            if centerDepth <= cameraNear { continue }

            let half: SIMD3<Float>
            if target.isAvatar {
                let h = target.scale.z.clamped(to: 0.6 ... 4.0)
                half = SIMD3<Float>(0.32, 0.38, h * 0.5)
            } else {
                half = SIMD3<Float>(
                    max(target.scale.x * 0.5, 0.08),
                    max(target.scale.y * 0.5, 0.08),
                    max(target.scale.z * 0.5, 0.08)
                )
            }

            var minPx = CGFloat.greatestFiniteMagnitude
            var maxPx = -CGFloat.greatestFiniteMagnitude
            var minPy = CGFloat.greatestFiniteMagnitude
            var maxPy = -CGFloat.greatestFiniteMagnitude
            var anyInFront = false

            for sx in cornerSigns {
                for sy in cornerSigns {
                    for sz in cornerSigns {
                        let worldCorner = target.worldPos
                            + target.worldRot.act(SIMD3<Float>(sx * half.x, sy * half.y, sz * half.z))
                        let v = worldCorner - pose.eye
                        let zCam = simd_dot(v, fwd)
                        if zCam <= cameraNear { continue }
                        anyInFront = true
                        let ndcX = simd_dot(v, right) / (zCam * safeAspect * tanHalfFov)
                        let ndcY = simd_dot(v, camUp) / (zCam * tanHalfFov)
                        let px = CGFloat((ndcX + 1) * 0.5) * viewWidth
                        let py = CGFloat((1 - ndcY) * 0.5) * viewHeight
                        minPx = min(minPx, px)
                        maxPx = max(maxPx, px)
                        minPy = min(minPy, py)
                        maxPy = max(maxPy, py)
                    }
                }
            }

            if !anyInFront || maxPx < 0 || minPx > viewWidth || maxPy < 0 || minPy > viewHeight {
                continue
            }

            let centerNdcX = simd_dot(relCenter, right) / (centerDepth * safeAspect * tanHalfFov)
            let centerNdcY = simd_dot(relCenter, camUp) / (centerDepth * tanHalfFov)
            if abs(centerNdcX) > 1.15 || abs(centerNdcY) > 1.15 { continue }

            let cx = CGFloat((centerNdcX + 1) * 0.5) * viewWidth
            let cy = CGFloat((1 - centerNdcY) * 0.5) * viewHeight
            let clampedCx = cx.clamped(to: 0 ... viewWidth)
            let clampedCy = cy.clamped(to: 0 ... viewHeight)
            var left = Int(minPx.rounded()).clamped(to: 0 ... (Int(viewWidth) - 1))
            var rightPx = Int(maxPx.rounded()).clamped(to: (left + 1) ... Int(viewWidth))
            var top = Int(minPy.rounded()).clamped(to: 0 ... (Int(viewHeight) - 1))
            var bottom = Int(maxPy.rounded()).clamped(to: (top + 1) ... Int(viewHeight))

            if CGFloat(rightPx - left) < minTarget {
                let halfSpan = Int(minTarget / 2)
                left = (Int(clampedCx.rounded()) - halfSpan).clamped(to: 0 ... max(Int(viewWidth) - Int(minTarget), 0))
                rightPx = min(left + Int(minTarget), Int(viewWidth))
            }
            if CGFloat(bottom - top) < minTarget {
                let halfSpan = Int(minTarget / 2)
                top = (Int(clampedCy.rounded()) - halfSpan).clamped(to: 0 ... max(Int(viewHeight) - Int(minTarget), 0))
                bottom = min(top + Int(minTarget), Int(viewHeight))
            }

            out.append(WorldVirtualNode(
                virtualId: WorldVirtualId.sceneVirtualId(localId: target.localId),
                frame: CGRect(x: CGFloat(left), y: CGFloat(top),
                              width: CGFloat(rightPx - left), height: CGFloat(bottom - top)),
                label: target.label,
                roleDescription: target.roleDescription,
                isHudPrim: false,
                localId: target.localId,
                center: CGPoint(x: clampedCx, y: clampedCy),
                hitPriority: -target.distMeters
            ))
        }
        return out
    }
}

// MARK: - HUD layout limits (WorldRenderer.kt:2035-2038, spec S18)

/// The portable HUD geometry numbers (spec §4 S18 / V12):
/// scale clamped [0.4, 1.9], pan clamped ±1.5 view units,
/// reset restores scale 1 / offsets 0, changing the HUD
/// selection resets scale/pan. The renderer chunk applies
/// these; the Controls pane's HUD scale buttons step by
/// `scaleStep` (`WorldScreen.kt` `HUD_SCALE_STEP = 0.15`).
/// `nudgeHudOffset` is deliberately NOT mirrored — it is
/// dead code in PR #17 (no caller; spec trap T10): HUD pan
/// is only via one-finger drag or the reset button.
enum WorldHudLayoutLimits {
    static let scaleMin: Float = 0.4
    static let scaleMax: Float = 1.9
    static let scaleStep: Float = 0.15
    static let offsetMax: Float = 1.5

    static func clampedScale(_ value: Float) -> Float {
        min(max(value, scaleMin), scaleMax)
    }

    static func clampedOffset(_ value: Float) -> Float {
        min(max(value, -offsetMax), offsetMax)
    }
}

// MARK: - Activation contract (HudRenderer.kt:260-308, WorldRenderer.kt:966-…)

/// What the world view does when VoiceOver (or a tap)
/// activates a virtual node (spec S6 — activation never
/// silently no-ops):
/// - HUD node: ray-pick at the node centre (face / UV / ST
///   via the HUD layout); if geometry is still streaming or
///   the centre is hollow, fall back to face 0, UV (0.5,
///   0.5) and still send `session.touchObject` — the bridge
///   exposes that fallback as
///   `touchObject(localId:face:uv:st:)`; a VoiceOver click
///   on a HUD prim always produces a touch.
/// - Scene node: ray-pick at the node centre; if the pick
///   misses or hits a different object, synthesise a pick at
///   the object's world position (face 0, UV 0.5, 0.5) and
///   open the action sheet anyway.
/// The ray-pick + action sheet live in the world-view chunk
/// (no renderer exists yet); this enum is the contract the
/// surface's `virtualNodeClickHandler` fulfils, so the chunk
/// implements it instead of inventing its own.
enum WorldVirtualNodeActivation {
    case hudPrim(node: WorldVirtualNode)
    case sceneObject(node: WorldVirtualNode)
}

// MARK: - The accessible surface (WorldSurfaceView.kt:46-140)

#if canImport(UIKit)
    /// One virtual node's VoiceOver element: a
    /// `UIAccessibilityElement` whose activation routes through
    /// the surface's `virtualNodeClickHandler`. The element
    /// keeps the node's id so the surface can find the node
    /// again when VoiceOver activates it; the frame is
    /// container-space (the surface's bounds).
    final class WorldAccessibilityElement: UIAccessibilityElement {
        var virtualId: Int = 0
        weak var surface: WorldSurfaceView?

        override func accessibilityActivate() -> Bool {
            guard let surface, let node = surface.node(forVirtualId: virtualId) else { return false }
            let size = surface.bounds.size
            return surface.virtualNodeClickHandler?(node, size) ?? false
        }
    }

    /// The host element: the "3D World Viewport" itself, first
    /// in the surface's `accessibilityElements` (D-WA-IOS-1).
    /// Activating it taps the viewport centre through
    /// `onSurfaceTap` — the trunk's TalkBack double-tap on the
    /// bare viewport (`WorldSurfaceView.kt:113-122`
    /// `performClick()`). The returned Bool is the tap-handled
    /// signal — the view never reports "tap succeeded" merely
    /// because the press was delivered (spec trap T5:
    /// `performClick` always returns true on Android; the
    /// handled signal is `onSurfaceTap`'s Boolean, not the
    /// press's).
    final class WorldViewportAccessibilityElement: UIAccessibilityElement {
        weak var surface: WorldSurfaceView?

        override func accessibilityActivate() -> Bool {
            guard let surface else { return false }
            let center = CGPoint(x: surface.bounds.midX, y: surface.bounds.midY)
            return surface.onSurfaceTap?(center) ?? false
        }
    }

    /// The accessible 3D world surface: the UIKit host for the
    /// Filament world view and the worn HUD pass, in the shape
    /// of Android's `WorldSurfaceView` (`WorldSurfaceView.kt:
    /// 46-140`) translated to iOS parameters — touch instead of
    /// mouse/trackpad, a single-window phone/tablet form factor
    /// instead of a desktop, VoiceOver instead of TalkBack.
    ///
    /// - The surface exposes ONE host element (label "3D World
    ///   Viewport") plus virtual button children (D-WA-IOS-1,
    ///   D-WA-IOS-3) — never a focus trap: Shift+Tab (the
    ///   traversal chord) always leaves the viewport
    ///   (`WorldInput.kt:555-556` — see `WorldInputFocus.swift`).
    /// - A touch-down on the surface reports through
    ///   `onViewportTouchDown` so HUD overlays can release
    ///   keyboard focus back to the 3D view
    ///   (`WorldSurfaceView.kt:68`), and the surface becomes
    ///   first responder so world keys go live (the trunk's
    ///   `viewportFocused` gain).
    /// - A tap is a touch-up with at most 24 pt Manhattan
    ///   travel within 500 ms of the touch-down (spec S10);
    ///   while VoiceOver is running the duration limit is
    ///   waived (D-WA-IOS-7). A drag past the slop reports its
    ///   delta to the renderer (orbit, or HUD pan when a HUD is
    ///   displayed — spec S9). While a HUD is displayed the
    ///   surface gestures address the HUD, so the world-view
    ///   chunk MUST keep a visible HUD-hide affordance (HUD chip
    ///   / "None" menu item) or users are trapped behind their
    ///   HUD (spec trap T4) — this view never hides the HUD
    ///   itself.
    /// - A second finger down mid-drag only feeds the pinch
    ///   ratio (D-WA-IOS-8): while two touches are down, moves
    ///   report `onPinchScale` only; the one-finger drag keeps
    ///   its orbit/pan meaning and resumes when the second
    ///   finger lifts (re-anchored, no jump).
    /// - `invalidateVirtualNodes()` clears the 750 ms cache and
    ///   posts a layout-changed notification, the UIKit analogue
    ///   of `invalidateRoot()` (`WorldSurfaceView.kt:182-185`).
    ///   Call it on ANY HUD transform change — select, scale,
    ///   reset, AND drag-pan (spec trap T11: the trunk
    ///   invalidates on select/scale/reset only, leaving
    ///   TalkBack bounds stale across a drag-pan) — and whenever
    ///   the scene targets re-select (at most 1 Hz).
    ///
    /// TODO(first-Xcode-build) T-WA-IOS-1: confirm on a real
    /// iPhone that VoiceOver exposes the host element with its
    /// button children and that activation reaches
    /// `accessibilityActivate` (the API is UIKit; the behaviour
    /// is unproven in this shell until the first build).
    /// TODO(first-Xcode-build) T-WA-IOS-2: confirm the
    /// layout-changed post re-reads the children (the
    /// notification is UIKit; the re-read is unproven until
    /// the first build).
    final class WorldSurfaceView: UIView {
        /// Invoked with the view-space tap point when the
        /// world owns the tap (no HUD node under the point).
        /// Return true when the tap was handled (a HUD touch
        /// or a world pick); the trunk's `onSurfaceTap`
        /// (`WorldRenderer.kt:397-410`) returns the same bool.
        var onSurfaceTap: ((CGPoint) -> Bool)?

        /// Invoked with the view-space point when the user double-taps the 3D
        /// surface (no virtual HUD node under the point). Never delays single-tap
        /// delivery; if this returns `false`, `onSurfaceTap` still runs.
        var onSurfaceDoubleTap: ((CGPoint) -> Bool)?

        /// Invoked whenever this view gains or loses
        /// first-responder status (`WorldSurfaceView.kt:62`).
        var onViewportFocusChanged: ((Bool) -> Void)?

        /// Invoked whenever the hosting window goes key or
        /// resigns key (the iOS form of
        /// `onWindowFocusStateChanged`,
        /// `WorldSurfaceView.kt:65`).
        var onWindowFocusStateChanged: ((Bool) -> Void)?

        /// Invoked on a direct touch-down so HUD overlays can
        /// release keyboard focus back to the 3D view
        /// (`WorldSurfaceView.kt:68`, `onViewportTouchDown`).
        var onViewportTouchDown: (() -> Void)?

        /// Invoked on a one-finger drag that travelled past the
        /// tap slop, with the touch's delta in points: the
        /// renderer orbits the camera when no HUD is displayed,
        /// or pans the HUD when one is (`WorldRenderer.kt`
        /// `Touch` ACTION_MOVE, spec S9). The drag is
        /// renderer-owned; the view only reports the delta.
        var onWorldDragDelta: ((_ dx: CGFloat, _ dy: CGFloat) -> Void)?

        /// Invoked at the start of a single-finger drag so a 3D viewport gizmo
        /// can claim the gesture before camera orbit begins.
        var onWorldDragBegan: ((_ point: CGPoint) -> Bool)?

        /// Invoked on each move while a 3D viewport gizmo owns the drag.
        var onWorldDragMoved: ((_ point: CGPoint, _ dx: CGFloat, _ dy: CGFloat) -> Void)?

        /// Invoked when a gizmo-claimed drag ends or is cancelled.
        var onWorldDragEnded: (() -> Void)?

        /// Invoked while two touches are down, with the pinch
        /// scale factor for this move (current spread / last
        /// spread): the renderer multiplies the HUD scale
        /// (HUD shown, clamped [0.4, 1.9]) or divides the
        /// camera distance (no HUD, clamped [1.5, 80] m) by
        /// it (D-WA-IOS-8, spec S9). The second finger never
        /// starts a second action.
        var onPinchScale: ((CGFloat) -> Void)?

        /// Supplies the bounded virtual accessibility nodes for
        /// the current viewport size (`WorldSurfaceView.kt:71`).
        /// The renderer composes the HUD nodes
        /// (`WorldHudNodeBuilder`) and the scene nodes
        /// (`WorldSceneNodeBuilder`) here, HUD nodes first,
        /// then scene nodes.
        var virtualNodesProvider: ((CGSize) -> [WorldVirtualNode])?

        /// Handles activation of a virtual node (worn HUD prim
        /// touch or 3D object/avatar action sheet —
        /// `WorldSurfaceView.kt:74`).
        var virtualNodeClickHandler: ((WorldVirtualNode, CGSize) -> Bool)?

        /// Invoked whenever the backing `CAMetalLayer`'s bounds or
        /// display scale change so the Filament engine can resize
        /// its viewport and swapchain cleanly.
        var onSurfaceLayoutChanged: ((_ layer: CAMetalLayer, _ drawableSize: CGSize, _ scale: CGFloat) -> Void)?

        /// Invoked when the view detaches from its window so
        /// `SwapChainLifecyclePolicy.onSurfaceDestroyed()` can
        /// retire the swapchain without submitting background work.
        var onSurfaceDetached: (() -> Void)?

        override static var layerClass: AnyClass {
            CAMetalLayer.self
        }

        var metalLayer: CAMetalLayer {
            guard let metal = layer as? CAMetalLayer else {
                preconditionFailure("WorldSurfaceView requires a CAMetalLayer backing layer")
            }
            return metal
        }

        private var nodeCache = WorldNodeCache()
        private var childElements: [Int: WorldAccessibilityElement] = [:]
        private var hostElement: WorldViewportAccessibilityElement?
        private var windowObservers: [NSObjectProtocol] = []

        /// The tap rule (spec S10 / V10, trunk
        /// `WorldRenderer.kt` `Touch`: `TAP_SLOP_PX = 24`,
        /// `TAP_MAX_MS = 500`): a tap is a touch-up with
        /// Manhattan travel at most 24 pt within 500 ms of the
        /// touch-down — unless VoiceOver is running, which
        /// waives the duration limit (D-WA-IOS-7).
        static let tapMaxMs: TimeInterval = 500
        static let tapSlopPt: CGFloat = 24
        private var primaryTouch: UITouch?
        private var secondaryTouch: UITouch?
        private var downPoint: CGPoint = .zero
        private var downTime: TimeInterval = 0
        private var lastTapPoint: CGPoint = .zero
        private var lastTapTime: TimeInterval = 0
        private var dragged = false
        private var gizmoDragClaimed = false
        private var lastSpread: CGFloat = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            configureSurface()
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)
            configureSurface()
        }

        private func configureSurface() {
            isMultipleTouchEnabled = true
            contentMode = .redraw
            metalLayer.pixelFormat = .bgra8Unorm
            metalLayer.framebufferOnly = true
            _ = registerForTraitChanges([UITraitDisplayScale.self]) { (view: Self, _) in
                view.setNeedsLayout()
            }
        }

        private func resolvedDisplayScale() -> CGFloat {
            #if os(iOS)
                if let windowScale = window?.windowScene?.screen.scale, windowScale > 0 {
                    return windowScale
                }
            #endif
            if traitCollection.displayScale > 0 {
                return traitCollection.displayScale
            }
            return 2.0
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let scale = resolvedDisplayScale()
            let pixelSize = CGSize(
                width: max(1, (bounds.width * scale).rounded()),
                height: max(1, (bounds.height * scale).rounded())
            )
            contentScaleFactor = scale
            metalLayer.contentsScale = scale
            metalLayer.drawableSize = pixelSize
            if window != nil, bounds.width > 0, bounds.height > 0 {
                onSurfaceLayoutChanged?(metalLayer, pixelSize, scale)
            }
        }

        deinit {
            for observer in windowObservers {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        // MARK: Accessibility identity (D-WA-IOS-1, D-WA-IOS-3)

        override var isAccessibilityElement: Bool {
            get { false }
            set { /* The surface is a container, never an element itself. */ }
        }

        override var accessibilityElements: [Any]? {
            get { currentElements() }
            set { /* Elements are built from the node provider. */ }
        }

        /// The node for a virtual id, or nil when the id is not
        /// in the current node list (a stale VoiceOver element).
        func node(forVirtualId virtualId: Int) -> WorldVirtualNode? {
            currentNodes().first { $0.virtualId == virtualId }
        }

        /// The node under a view-space point, honouring the
        /// hit-priority rule (`WorldSurfaceView.kt:214-225`) —
        /// or nil when no node covers the point.
        func node(at point: CGPoint) -> WorldVirtualNode? {
            var best: WorldVirtualNode?
            for node in currentNodes() where node.frame.contains(point) {
                if let current = best {
                    if compareWorldNodeHitPriority(node, current) > 0 {
                        best = node
                    }
                } else {
                    best = node
                }
            }
            return best
        }

        /// Notify VoiceOver that the virtual nodes may have
        /// updated (`WorldSurfaceView.kt:182-185`,
        /// `invalidateRoot()`): clear the cache and post a
        /// layout-changed notification for this element. Call
        /// on ANY HUD transform change — select, scale, reset,
        /// AND drag-pan (spec trap T11) — and whenever the scene
        /// targets re-select (at most 1 Hz).
        func invalidateVirtualNodes() {
            nodeCache.invalidate()
            childElements.removeAll()
            hostElement = nil
            UIAccessibility.post(notification: .layoutChanged, argument: self)
        }

        // MARK: Focus (WorldSurfaceView.kt:116-123, 151-156)

        override var canBecomeFirstResponder: Bool { true }

        override func becomeFirstResponder() -> Bool {
            let accepted = super.becomeFirstResponder()
            if accepted {
                onViewportFocusChanged?(true)
            }
            return accepted
        }

        override func resignFirstResponder() -> Bool {
            let resigned = super.resignFirstResponder()
            if resigned {
                onViewportFocusChanged?(false)
            }
            return resigned
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            for observer in windowObservers {
                NotificationCenter.default.removeObserver(observer)
            }
            windowObservers = []
            guard let window else {
                onSurfaceDetached?()
                return
            }
            setNeedsLayout()
            windowObservers = [
                NotificationCenter.default.addObserver(
                    forName: UIWindow.didBecomeKeyNotification, object: window,
                    queue: .main
                ) { [weak self] _ in
                    self?.onWindowFocusStateChanged?(true)
                },
                NotificationCenter.default.addObserver(
                    forName: UIWindow.didResignKeyNotification, object: window,
                    queue: .main
                ) { [weak self] _ in
                    self?.onWindowFocusStateChanged?(false)
                },
            ]
        }

        // MARK: Pointer (WorldRenderer.kt:397-410, 1924-1974)

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                if primaryTouch == nil {
                    primaryTouch = touch
                    downPoint = touch.location(in: self)
                    downTime = touch.timestamp
                    dragged = false
                    gizmoDragClaimed = onWorldDragBegan?(downPoint) ?? false
                    onViewportTouchDown?()
                    _ = becomeFirstResponder()
                } else if secondaryTouch == nil, touch != primaryTouch {
                    secondaryTouch = touch
                    lastSpread = spread()
                }
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let primary = primaryTouch else { return }
            if secondaryTouch != nil {
                // Two fingers down: pinch only (D-WA-IOS-8) — the
                // drag keeps its meaning but reports no deltas
                // while the second finger is down, exactly as the
                // trunk's ACTION_MOVE ≥2-pointer branch does.
                let current = spread()
                if lastSpread > 0 && current > 0 {
                    let factor = current / lastSpread
                    if factor.isFinite && factor != 1 {
                        onPinchScale?(factor)
                    }
                }
                lastSpread = current
                return
            }
            guard touches.contains(primary) else { return }
            let point = primary.location(in: self)
            let previous = primary.previousLocation(in: self)
            let travel = abs(point.x - downPoint.x) + abs(point.y - downPoint.y)
            if gizmoDragClaimed {
                dragged = true
                onWorldDragMoved?(point, point.x - previous.x, point.y - previous.y)
                return
            }
            if travel > Self.tapSlopPt {
                dragged = true
            }
            if dragged {
                onWorldDragDelta?(point.x - previous.x, point.y - previous.y)
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let secondary = secondaryTouch, touches.contains(secondary) {
                // The pinch ends; the one-finger drag re-anchors
                // (no jump) and resumes on the next move. Do NOT
                // return here: both fingers can lift in one event,
                // and the primary's tap is still evaluated below.
                secondaryTouch = nil
                lastSpread = 0
            }
            guard let primary = primaryTouch, touches.contains(primary) else { return }
            defer {
                primaryTouch = nil
                dragged = false
                if gizmoDragClaimed {
                    gizmoDragClaimed = false
                    onWorldDragEnded?()
                }
            }
            if gizmoDragClaimed {
                return
            }
            let point = primary.location(in: self)
            let travel = abs(point.x - downPoint.x) + abs(point.y - downPoint.y)
            // The tap rule (spec S10): not dragged AND within
            // 24 pt AND within 500 ms — unless VoiceOver is
            // running, which waives the duration limit
            // (D-WA-IOS-7). A drag ends here with no tap; the
            // drag itself was already reported delta by delta.
            let elapsedMs = (primary.timestamp - downTime) * 1000
            let durationOk = UIAccessibility.isVoiceOverRunning || elapsedMs < Self.tapMaxMs
            guard !dragged && travel <= Self.tapSlopPt && durationOk else { return }
            // A HUD node under the point owns the tap: route it
            // through the node's activation (the single-pointer
            // split — the trunk's onSurfaceTap checks the
            // displayed HUD first, `WorldRenderer.kt:401-404`).
            if let node = node(at: point) {
                lastTapTime = 0
                _ = virtualNodeClickHandler?(node, bounds.size)
                return
            }
            let isDoubleTap = DoubleTapMovementPolicy.shouldRecognizeTouchDoubleTap(
                tapCount: primary.tapCount,
                previousTapTimestamp: lastTapTime,
                currentTimestamp: primary.timestamp,
                previousX: Double(lastTapPoint.x),
                previousY: Double(lastTapPoint.y),
                currentX: Double(point.x),
                currentY: Double(point.y)
            )
            if isDoubleTap {
                lastTapTime = 0
                if onSurfaceDoubleTap?(point) == true {
                    return
                }
            } else {
                lastTapPoint = point
                lastTapTime = primary.timestamp
            }
            // Otherwise the world owns the tap: the tap handler
            // picks the world (or the HUD ray-pick when a HUD is
            // displayed — the renderer decides, as the trunk's
            // onSurfaceTap does). The returned Bool is the
            // handled signal (spec trap T5); the view reports
            // nothing itself.
            _ = onSurfaceTap?(point)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let secondary = secondaryTouch, touches.contains(secondary) {
                secondaryTouch = nil
                lastSpread = 0
            }
            if let primary = primaryTouch, touches.contains(primary) {
                // The primary finger left without an up: promote
                // the remaining finger to primary, re-anchored as a
                // fresh down (the trunk's ACTION_POINTER_UP
                // re-anchor, `WorldRenderer.kt` `Touch`) — no jump,
                // no phantom tap.
                if let secondary = secondaryTouch {
                    primaryTouch = secondary
                    secondaryTouch = nil
                    downPoint = secondary.location(in: self)
                    downTime = secondary.timestamp
                    dragged = false
                    lastSpread = 0
                } else {
                    primaryTouch = nil
                    dragged = false
                    if gizmoDragClaimed {
                        gizmoDragClaimed = false
                        onWorldDragEnded?()
                    }
                }
            }
        }

        // MARK: Private

        private func spread() -> CGFloat {
            guard let a = primaryTouch?.location(in: self),
                  let b = secondaryTouch?.location(in: self) else { return 0 }
            let dx = a.x - b.x
            let dy = a.y - b.y
            return max((dx * dx + dy * dy).squareRoot(), 1)
        }

        private func currentNodes() -> [WorldVirtualNode] {
            let size = bounds.size
            guard size.width > 0 && size.height > 0 else { return [] }
            let nowMs = Int64(DispatchTime.now().uptimeNanoseconds / 1_000_000)
            return nodeCache.value(width: size.width, height: size.height, nowMs: nowMs) {
                virtualNodesProvider?(size) ?? []
            }
        }

        private func currentElements() -> [Any] {
            let nodes = currentNodes()
            var elements: [Any] = []
            let host: WorldViewportAccessibilityElement
            if let existing = hostElement {
                host = existing
            } else {
                host = WorldViewportAccessibilityElement(accessibilityContainer: self)
                host.surface = self
                host.accessibilityLabel = "3D World Viewport"
                host.accessibilityTraits = .button
                hostElement = host
            }
            host.accessibilityFrameInContainerSpace = bounds
            elements.append(host)
            for node in nodes {
                if let existing = childElements[node.virtualId] {
                    existing.accessibilityFrameInContainerSpace = node.frame
                    existing.accessibilityLabel = node.label
                    elements.append(existing)
                    continue
                }
                let element = WorldAccessibilityElement(accessibilityContainer: self)
                element.virtualId = node.virtualId
                element.surface = self
                element.accessibilityFrameInContainerSpace = node.frame
                element.accessibilityLabel = node.label
                element.accessibilityTraits = .button
                childElements[node.virtualId] = element
                elements.append(element)
            }
            return elements
        }
    }
#elseif canImport(AppKit)
    /// One virtual node's macOS VoiceOver element (`NSAccessibilityElement`).
    final class WorldAccessibilityElement: NSAccessibilityElement {
        var virtualId: Int = 0
        weak var surface: WorldSurfaceView?

        override func accessibilityPerformPress() -> Bool {
            guard let surface, let node = surface.node(forVirtualId: virtualId) else { return false }
            let size = surface.bounds.size
            return surface.virtualNodeClickHandler?(node, size) ?? false
        }
    }

    /// Host viewport macOS VoiceOver element representing the 3D world canvas.
    final class WorldViewportAccessibilityElement: NSAccessibilityElement {
        weak var surface: WorldSurfaceView?

        override func accessibilityPerformPress() -> Bool {
            guard let surface else { return false }
            let center = CGPoint(x: surface.bounds.midX, y: surface.bounds.midY)
            return surface.onSurfaceTap?(center) ?? false
        }
    }

    /// macOS `NSView` accessible 3D world surface matching the UIKit `WorldSurfaceView`
    /// contract: left/Option/right mouse drag to orbit, Command-Option/middle drag to pan,
    /// scroll/magnify to zoom, click to pick, right-click context menu, `NSAccessibility`
    /// virtual button children, and `NSWindow` key focus tracking.
    final class WorldSurfaceView: NSView {
        var onSurfaceTap: ((CGPoint) -> Bool)?
        var onSurfaceDoubleTap: ((CGPoint) -> Bool)?
        var onViewportFocusChanged: ((Bool) -> Void)?
        var onWindowFocusStateChanged: ((Bool) -> Void)?
        var onViewportTouchDown: (() -> Void)?
        var onWorldDragDelta: ((_ dx: CGFloat, _ dy: CGFloat) -> Void)?
        var onWorldDragBegan: ((_ point: CGPoint) -> Bool)?
        var onWorldDragMoved: ((_ point: CGPoint, _ dx: CGFloat, _ dy: CGFloat) -> Void)?
        var onWorldDragEnded: (() -> Void)?
        var onCameraOrbitDelta: ((_ dx: CGFloat, _ dy: CGFloat) -> Void)?
        var onCameraPanDelta: ((_ dx: CGFloat, _ dy: CGFloat) -> Void)?
        var onSecondaryClick: ((CGPoint) -> Bool)?
        var onPinchScale: ((CGFloat) -> Void)?
        var virtualNodesProvider: ((CGSize) -> [WorldVirtualNode])?
        var virtualNodeClickHandler: ((WorldVirtualNode, CGSize) -> Bool)?

        private var nodeCache = WorldNodeCache()
        private var childElements: [Int: WorldAccessibilityElement] = [:]
        private var hostElement: WorldViewportAccessibilityElement?
        private var windowObservers: [NSObjectProtocol] = []

        static let tapMaxMs: TimeInterval = 500
        static let tapSlopPt: CGFloat = 24
        private var downPoint: CGPoint = .zero
        private var lastPoint: CGPoint = .zero
        private var downTime: TimeInterval = 0
        private var dragged = false
        private var gizmoDragClaimed = false

        private var rightDownPoint: CGPoint = .zero
        private var rightLastPoint: CGPoint = .zero
        private var rightDownTime: TimeInterval = 0
        private var rightDragged = false

        private var otherDownPoint: CGPoint = .zero
        private var otherLastPoint: CGPoint = .zero
        private var otherDragged = false

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }

        deinit {
            for observer in windowObservers {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        override func isAccessibilityElement() -> Bool { false }

        override func accessibilityChildren() -> [Any]? {
            currentElements()
        }

        func node(forVirtualId virtualId: Int) -> WorldVirtualNode? {
            currentNodes().first { $0.virtualId == virtualId }
        }

        func node(at point: CGPoint) -> WorldVirtualNode? {
            var best: WorldVirtualNode?
            for node in currentNodes() where node.frame.contains(point) {
                if let current = best {
                    if compareWorldNodeHitPriority(node, current) > 0 {
                        best = node
                    }
                } else {
                    best = node
                }
            }
            return best
        }

        func invalidateVirtualNodes() {
            nodeCache.invalidate()
            childElements.removeAll()
            hostElement = nil
            NSAccessibility.post(element: self, notification: .layoutChanged)
        }

        override func becomeFirstResponder() -> Bool {
            let accepted = super.becomeFirstResponder()
            if accepted {
                onViewportFocusChanged?(true)
            }
            return accepted
        }

        override func resignFirstResponder() -> Bool {
            let resigned = super.resignFirstResponder()
            if resigned {
                onViewportFocusChanged?(false)
            }
            return resigned
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            for observer in windowObservers {
                NotificationCenter.default.removeObserver(observer)
            }
            windowObservers = []
            guard let window else { return }
            windowObservers = [
                NotificationCenter.default.addObserver(
                    forName: NSWindow.didBecomeKeyNotification,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    self?.onWindowFocusStateChanged?(true)
                },
                NotificationCenter.default.addObserver(
                    forName: NSWindow.didResignKeyNotification,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    self?.onWindowFocusStateChanged?(false)
                },
            ]
        }

        private static func desktopModifiers(from flags: NSEvent.ModifierFlags) -> DesktopModifierFlags {
            var result: DesktopModifierFlags = []
            if flags.contains(.option) { result.insert(.option) }
            if flags.contains(.command) { result.insert(.command) }
            if flags.contains(.shift) { result.insert(.shift) }
            if flags.contains(.control) { result.insert(.control) }
            return result
        }

        override func mouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            downPoint = point
            lastPoint = point
            downTime = event.timestamp
            dragged = false
            gizmoDragClaimed = onWorldDragBegan?(point) ?? false
            onViewportTouchDown?()
            window?.makeFirstResponder(self)
        }

        override func mouseDragged(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            if gizmoDragClaimed {
                dragged = true
                onWorldDragMoved?(point, point.x - lastPoint.x, point.y - lastPoint.y)
                lastPoint = point
                return
            }
            let modifiers = Self.desktopModifiers(from: event.modifierFlags)
            let dragMode = DesktopPointerGestureClassifier.classifyDragMode(
                button: .left,
                modifiers: modifiers
            )
            let threshold = dragMode == .worldDrag
                ? Self.tapSlopPt
                : DesktopPointerGestureClassifier.secondaryDragThresholdPt
            if DesktopPointerGestureClassifier.exceedsDragThreshold(
                downPoint: downPoint,
                currentPoint: point,
                thresholdPt: threshold
            ) {
                dragged = true
            }
            if dragged {
                let dx = point.x - lastPoint.x
                let dy = point.y - lastPoint.y
                switch dragMode {
                case .worldDrag:
                    onWorldDragDelta?(dx, dy)
                case .cameraOrbit:
                    onCameraOrbitDelta?(dx, dy)
                case .cameraPan:
                    onCameraPanDelta?(dx, dy)
                }
            }
            lastPoint = point
        }

        override func mouseUp(with event: NSEvent) {
            defer {
                dragged = false
                if gizmoDragClaimed {
                    gizmoDragClaimed = false
                    onWorldDragEnded?()
                }
            }
            if gizmoDragClaimed {
                return
            }
            let point = convert(event.locationInWindow, from: nil)
            let elapsedMs = (event.timestamp - downTime) * 1000
            guard DesktopPointerGestureClassifier.shouldTreatAsClick(
                downPoint: downPoint,
                upPoint: point,
                didDrag: dragged,
                elapsedMs: elapsedMs,
                maxClickMs: Self.tapMaxMs,
                thresholdPt: Self.tapSlopPt,
                isVoiceOverRunning: PlatformBridge.isVoiceOverRunning
            ) else { return }
            if let node = node(at: point) {
                _ = virtualNodeClickHandler?(node, bounds.size)
                return
            }
            if event.clickCount == 2, onSurfaceDoubleTap?(point) == true {
                return
            }
            _ = onSurfaceTap?(point)
        }

        override func rightMouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            rightDownPoint = point
            rightLastPoint = point
            rightDownTime = event.timestamp
            rightDragged = false
            onViewportTouchDown?()
            window?.makeFirstResponder(self)
        }

        override func rightMouseDragged(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            if DesktopPointerGestureClassifier.exceedsDragThreshold(
                downPoint: rightDownPoint,
                currentPoint: point,
                thresholdPt: DesktopPointerGestureClassifier.secondaryDragThresholdPt
            ) {
                rightDragged = true
            }
            if rightDragged {
                onCameraOrbitDelta?(point.x - rightLastPoint.x, point.y - rightLastPoint.y)
            }
            rightLastPoint = point
        }

        override func rightMouseUp(with event: NSEvent) {
            defer { rightDragged = false }
            let point = convert(event.locationInWindow, from: nil)
            let elapsedMs = (event.timestamp - rightDownTime) * 1000
            guard DesktopPointerGestureClassifier.shouldTreatAsClick(
                downPoint: rightDownPoint,
                upPoint: point,
                didDrag: rightDragged,
                elapsedMs: elapsedMs,
                maxClickMs: Self.tapMaxMs,
                thresholdPt: DesktopPointerGestureClassifier.secondaryDragThresholdPt,
                isVoiceOverRunning: PlatformBridge.isVoiceOverRunning
            ) else { return }
            _ = onSecondaryClick?(point)
        }

        override func otherMouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            otherDownPoint = point
            otherLastPoint = point
            otherDragged = false
            onViewportTouchDown?()
            window?.makeFirstResponder(self)
        }

        override func otherMouseDragged(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            if DesktopPointerGestureClassifier.exceedsDragThreshold(
                downPoint: otherDownPoint,
                currentPoint: point,
                thresholdPt: DesktopPointerGestureClassifier.middleDragThresholdPt
            ) {
                otherDragged = true
            }
            if otherDragged {
                onCameraPanDelta?(point.x - otherLastPoint.x, point.y - otherLastPoint.y)
            }
            otherLastPoint = point
        }

        override func otherMouseUp(with event: NSEvent) {
            otherDragged = false
        }

        override func magnify(with event: NSEvent) {
            let factor = 1.0 + event.magnification
            if factor.isFinite && factor > 0 && factor != 1 {
                onPinchScale?(factor)
            }
        }

        override func scrollWheel(with event: NSEvent) {
            let delta = event.scrollingDeltaY
            guard delta.isFinite && delta != 0 else { return }
            let factor = max(0.5, min(2.0, 1.0 + (delta * 0.01)))
            if factor != 1 {
                onPinchScale?(factor)
            }
        }

        private func currentNodes() -> [WorldVirtualNode] {
            let size = bounds.size
            guard size.width > 0 && size.height > 0 else { return [] }
            let nowMs = Int64(DispatchTime.now().uptimeNanoseconds / 1_000_000)
            return nodeCache.value(width: size.width, height: size.height, nowMs: nowMs) {
                virtualNodesProvider?(size) ?? []
            }
        }

        private func currentElements() -> [Any] {
            let nodes = currentNodes()
            var elements: [Any] = []
            let host: WorldViewportAccessibilityElement
            if let existing = hostElement {
                host = existing
            } else {
                host = WorldViewportAccessibilityElement()
                host.setAccessibilityParent(self)
                host.setAccessibilityRole(.button)
                host.setAccessibilityLabel("3D World Viewport")
                host.surface = self
                hostElement = host
            }
            host.setAccessibilityFrameInParentSpace(bounds)
            elements.append(host)
            for node in nodes {
                if let existing = childElements[node.virtualId] {
                    existing.setAccessibilityFrameInParentSpace(node.frame)
                    existing.setAccessibilityLabel(node.label)
                    elements.append(existing)
                    continue
                }
                let element = WorldAccessibilityElement()
                element.setAccessibilityParent(self)
                element.setAccessibilityRole(.button)
                element.virtualId = node.virtualId
                element.surface = self
                element.setAccessibilityFrameInParentSpace(node.frame)
                element.setAccessibilityLabel(node.label)
                childElements[node.virtualId] = element
                elements.append(element)
            }
            return elements
        }
    }
#endif

// MARK: - Small helpers

private extension CGFloat {
    /// Clamp to a closed range (the trunk's `coerceIn`).
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

private extension Int {
    /// Clamp to a closed range (the trunk's `coerceIn`).
    func clamped(to range: ClosedRange<Int>) -> Int {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

private extension Float {
    /// Clamp to a closed range (the trunk's `coerceIn`).
    func clamped(to range: ClosedRange<Float>) -> Float {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

private extension String {
    /// Nil when the trimmed string is empty (the trunk's
    /// `trim()?.takeIf { it.isNotEmpty() }`).
    var nonEmptyOrNil: String? {
        let trimmed = trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// Mirror cycle 819 (iOS), landing the c818 stage — Android
// 0ec2935b Privacy Shield redacted spoken readout, localized
// x11. iOS parameters: single-window touch shell; the redacted
// notice is what VoiceOver / spoken readout speaks instead of
// sender or body while Privacy Shield is active, resolved in
// the in-app locale at speak time. No macOS menu/window
// parameters. There is no iOS Privacy Shield or spoken-readout
// seam yet, so this is a pure labels policy with no fake call
// site; wiring lands with that seam. UNVERIFIED-ON-APPLE.

/// Channel whose incoming content the shield redacts.
public enum PrivacyShieldRedactedSpokenChannel: CaseIterable, Sendable {
    case localChat
    case groupChat
    case radarAlert
    case scriptDialog

    public var key: L10nKey {
        switch self {
        case .localChat:
            return L10n.Shell.PrivacyShield.redactedSpokenLocalChat
        case .groupChat:
            return L10n.Shell.PrivacyShield.redactedSpokenGroupChat
        case .radarAlert:
            return L10n.Shell.PrivacyShield.redactedSpokenRadarAlert
        case .scriptDialog:
            return L10n.Shell.PrivacyShield
                .redactedSpokenScriptDialog
        }
    }

    /// English notice, byte-identical to Android's default.
    public var english: String {
        switch self {
        case .localChat: return "New local message"
        case .groupChat: return "New group message"
        case .radarAlert: return "Radar presence alert"
        case .scriptDialog: return "New script dialog"
        }
    }
}

/// Localized redacted spoken notices (Android
/// `privacy_shield_redacted_spoken_*`).
public enum PrivacyShieldRedactedSpokenLabels {
    public static let keys: [L10nKey] =
        PrivacyShieldRedactedSpokenChannel.allCases.map(\.key)

    /// Notice for `channel` in `locale`. A blank or raw-key
    /// catalog result degrades to the English notice — the
    /// shield must never speak a key, a sender, or a body.
    public static func label(
        channel: PrivacyShieldRedactedSpokenChannel,
        in locale: Locale
    ) -> String {
        label(channel: channel) { $0.localized(in: locale) }
    }

    static func label(
        channel: PrivacyShieldRedactedSpokenChannel,
        localized: (L10nKey) -> String
    ) -> String {
        let value = localized(channel.key)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty
            || value == channel.key.rawValue
            || value.hasPrefix("privacy_shield_redacted_spoken_")
        {
            return channel.english
        }
        return value
    }
}
