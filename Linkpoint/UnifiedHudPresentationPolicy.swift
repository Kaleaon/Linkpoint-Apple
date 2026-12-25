// Mirror cycle 595 (iOS leg): Android PR #842 "unified HUD
// presentation pipeline with native SL root transforms" (merge
// e9ac03e4, 18f +865/-92), translated to iOS parameters: touch,
// single-window phone/tablet, safe areas/notch, strict scene
// lifecycle. Pure policy only — the Filament/Metal HUD pass,
// SwiftUI hovertext overlay and snapshot capture consume these
// plans; no renderer or session state lives here.
//
// Semantics mirrored: native SL HUD-space projection (1.0 HUD
// metre = full viewport height, root position/scale preserved
// instead of linkset-bounds normalisation), one matrix shared by
// render/pick/VoiceOver/hovertext, animated HUD texture stepping
// with per-prim material isolation, projected HUD hovertext,
// atomic temporary HUD suppression for snapshots, and the stereo
// preview touch guard.
//
// Android defects deliberately NOT copied:
//  - clampScale admitted negative scales and mapped non-finite
//    scale to 0 (silent collapse); here scale is a magnitude
//    clamped to [0, 64] and a non-finite position/scale prim is
//    excluded from extents with a count, never invented at origin.
//  - anchorY/anchorZ were unclamped; here clamped to [-1, 1],
//    non-finite to 0. fitScale silently ignored its extents
//    argument; here the native scale is named as such.
//  - restoreTemporarySuppression invented an active edit HUD
//    (last visible) when the snapshot had none, resurrected
//    detached HUDs when lastWornIds was empty (empty meant both
//    "unknown" and "none worn"), and clobbered visibility changes
//    made during suppression; here restore is generation-bound,
//    nil active stays nil, worn-filter unknown (nil) is distinct
//    from none-worn (empty set), and an intervening user change
//    makes the token stale instead of being overwritten.
//  - projectedHoverLabels used unclamped live scale/position, had
//    no label cap, and anchored at the prim's top edge; here
//    inputs are sanitised, labels are capped, and the anchor sits
//    above the prim inside the safe area.
//  - texAnimMemberIds was build-time only (a later llSetTextureAnim
//    enable was never stepped, duplicates possible); here the
//    animated set is re-derived from current state each sync.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

enum UnifiedHudPresentationPolicy {
    // MARK: Native SL HUD projection

    /// 1.0 SL HUD metre spans the full viewport height
    /// (ortho y in [-1, 1] = 2 view units) at userScale 1.
    static let nativeHudScale: Double = 2
    static let minUserScale: Double = 0.05
    static let maxUserScale: Double = 10
    /// Scripted llSetPos/llSetScale coordinate clamp (metres).
    static let maxExtentCoord: Double = 64
    static let layerZStep: Double = 0.02
    static let layerZSlab: Double = 0.015
    static let maxEdgePadding: Double = 0.35

    struct Vec3: Equatable {
        var x: Double
        var y: Double
        var z: Double
        static let zero = Vec3(x: 0, y: 0, z: 0)
        var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
    }

    struct Extents: Equatable {
        var min: Vec3
        var max: Vec3
        var sizeX: Double { max.x - min.x }
    }

    /// One HUD linkset member in HUD space (SL axes: x depth away
    /// from wearer, y left, z up). Rotation is applied by the host
    /// before extents; `halfExtents` are the rotated box half-size.
    struct PrimPlacement: Equatable {
        var localId: UInt64
        var position: Vec3
        var scale: Vec3
        var halfExtents: Vec3
    }

    struct ExtentsResult: Equatable {
        var extents: Extents?
        /// Prims excluded for non-finite position/scale.
        var excludedCount: Int
        /// Prims whose finite values hit the 64 m clamp.
        var clampedCount: Int
    }

    static func clampedUserScale(_ userScale: Double) -> Double {
        guard userScale.isFinite else { return 1 }
        return min(max(userScale, minUserScale), maxUserScale)
    }

    /// HUD-metres to ortho view units, independent of linkset
    /// bounds so scripted llSetScale resizes proportionally.
    static func nativeScale(userScale: Double) -> Double {
        clampedUserScale(userScale) * nativeHudScale
    }

    static func clampCoord(_ v: Double) -> Double {
        min(max(v, -maxExtentCoord), maxExtentCoord)
    }

    /// Scale is a magnitude: negative scripted scale clamps to 0
    /// extent contribution, never a mirrored box.
    static func clampScaleMagnitude(_ v: Double) -> Double {
        min(max(v, 0), maxExtentCoord)
    }

    static func extents(placements: [PrimPlacement]) -> ExtentsResult {
        var lo: Vec3?
        var hi: Vec3?
        var excluded = 0
        var clamped = 0
        for p in placements {
            guard p.position.isFinite, p.scale.isFinite,
                  p.halfExtents.isFinite else {
                excluded += 1
                continue
            }
            let raw = [p.position.x, p.position.y, p.position.z,
                       p.scale.x, p.scale.y, p.scale.z]
            if raw.contains(where: { abs($0) > maxExtentCoord }) {
                clamped += 1
            }
            let c = Vec3(x: clampCoord(p.position.x),
                         y: clampCoord(p.position.y),
                         z: clampCoord(p.position.z))
            let h = Vec3(
                x: min(abs(p.halfExtents.x), maxExtentCoord),
                y: min(abs(p.halfExtents.y), maxExtentCoord),
                z: min(abs(p.halfExtents.z), maxExtentCoord)
            )
            let pLo = Vec3(x: clampCoord(c.x - h.x),
                           y: clampCoord(c.y - h.y),
                           z: clampCoord(c.z - h.z))
            let pHi = Vec3(x: clampCoord(c.x + h.x),
                           y: clampCoord(c.y + h.y),
                           z: clampCoord(c.z + h.z))
            if let curLo = lo, let curHi = hi {
                lo = Vec3(x: min(curLo.x, pLo.x), y: min(curLo.y, pLo.y),
                          z: min(curLo.z, pLo.z))
                hi = Vec3(x: max(curHi.x, pHi.x), y: max(curHi.y, pHi.y),
                          z: max(curHi.z, pHi.z))
            } else {
                lo = pLo
                hi = pHi
            }
        }
        guard let lo, let hi else {
            return ExtentsResult(extents: nil, excludedCount: excluded,
                                 clampedCount: clamped)
        }
        return ExtentsResult(extents: Extents(min: lo, max: hi),
                             excludedCount: excluded,
                             clampedCount: clamped)
    }

    /// Safe-area insets (points) to the normalised edge paddings
    /// the anchor math consumes. iOS translation of Android's
    /// viewport padding: notch/home-indicator insets push anchored
    /// HUDs inward; each fraction clamps to maxEdgePadding.
    static func edgePadding(safeAreaTop: Double, safeAreaBottom: Double,
                            safeAreaLeading: Double,
                            safeAreaTrailing: Double,
                            viewportWidth: Double,
                            viewportHeight: Double)
        -> (horizontal: Double, top: Double, bottom: Double) {
        func frac(_ inset: Double, _ span: Double) -> Double {
            guard inset.isFinite, span.isFinite, span > 0 else { return 0 }
            return min(max(inset / span, 0), maxEdgePadding)
        }
        return (horizontal: max(frac(safeAreaLeading, viewportWidth),
                                frac(safeAreaTrailing, viewportWidth)),
                top: frac(safeAreaTop, viewportHeight),
                bottom: frac(safeAreaBottom, viewportHeight))
    }

    /// Ortho anchor for an attachment point (anchorY/Z in [-1, 1]):
    /// viewX = -anchorY * aspect pushed inward by horizontal
    /// padding, viewY = anchorZ pushed inward by top/bottom
    /// padding; a centred anchor re-centres between the paddings.
    static func anchorViewPosition(anchorY: Double, anchorZ: Double,
                                   aspect: Double,
                                   paddingH: Double = 0,
                                   paddingTop: Double = 0,
                                   paddingBottom: Double = 0)
        -> (x: Double, y: Double) {
        let safeAspect = aspect.isFinite ? max(aspect, 0.1) : 1
        func pad(_ v: Double) -> Double {
            v.isFinite ? min(max(v, 0), maxEdgePadding) : 0
        }
        func anchor(_ v: Double) -> Double {
            v.isFinite ? min(max(v, -1), 1) : 0
        }
        let ay = anchor(anchorY)
        let az = anchor(anchorZ)
        let h = pad(paddingH)
        let top = pad(paddingTop)
        let bottom = pad(paddingBottom)
        let viewX: Double
        if ay > 0 {
            viewX = (-ay + h) * safeAspect
        } else if ay < 0 {
            viewX = (-ay - h) * safeAspect
        } else {
            viewX = 0
        }
        let viewY: Double
        if az > 0 {
            viewY = az - top
        } else if az < 0 {
            viewY = az + bottom
        } else {
            viewY = (bottom - top) * 0.5
        }
        return (x: viewX, y: viewY)
    }

    /// Column-major HUD-space to ortho view matrix (Metal/Filament
    /// order), mapping SL (x, y, z) to view (-y, z, -x):
    ///   viewX = -s * p.y - offsetH + anchorViewX
    ///   viewY =  s * p.z + offsetV + anchorViewY
    ///   viewZ = -depthScale * (p.x - extents.min.x) + zOffset
    /// X-depth compresses into a bounded slab thinner than the
    /// inter-HUD layer step, preserving intra-HUD depth order.
    /// This one matrix feeds render, pick, VoiceOver nodes and
    /// hovertext so they cannot drift apart.
    static func fitMatrix(extents: Extents, userScale: Double,
                          offsetH: Double, offsetV: Double,
                          anchorY: Double, anchorZ: Double,
                          aspect: Double, zOffset: Double = 0,
                          maxDepth: Double = layerZSlab,
                          paddingH: Double = 0, paddingTop: Double = 0,
                          paddingBottom: Double = 0) -> [Double] {
        let s = nativeScale(userScale: userScale)
        let minX = extents.min.x.isFinite ? clampCoord(extents.min.x) : 0
        let maxX = extents.max.x.isFinite ? clampCoord(extents.max.x) : minX
        let sizeX = max(maxX - minX, 0)
        let slab = maxDepth.isFinite ? maxDepth : layerZSlab
        let depthScale = (slab > 0 && sizeX > slab) ? slab / sizeX : 1
        let offH = offsetH.isFinite ? offsetH : 0
        let offV = offsetV.isFinite ? offsetV : 0
        let zOff = zOffset.isFinite ? zOffset : 0
        let anchor = anchorViewPosition(
            anchorY: anchorY, anchorZ: anchorZ, aspect: aspect,
            paddingH: paddingH, paddingTop: paddingTop,
            paddingBottom: paddingBottom
        )
        return [
            0, 0, -depthScale, 0, // x basis -> (0, 0, -depth)
            -s, 0, 0, 0, // y basis -> (-s, 0, 0)
            0, s, 0, 0, // z basis -> (0, s, 0)
            -offH + anchor.x, offV + anchor.y,
            depthScale * minX + zOff, 1, // translation
        ]
    }

    static func project(_ p: Vec3, matrix m: [Double]) -> Vec3 {
        guard m.count == 16, p.isFinite else { return .zero }
        return Vec3(
            x: m[0] * p.x + m[4] * p.y + m[8] * p.z + m[12],
            y: m[1] * p.x + m[5] * p.y + m[9] * p.z + m[13],
            z: m[2] * p.x + m[6] * p.y + m[10] * p.z + m[14]
        )
    }

    /// Inverse of fitMatrix for touch picking: NDC point to the
    /// HUD-space ray (origin just in front of the linkset, +x).
    static func pickRay(ndcX: Double, ndcY: Double,
                        extents: Extents, userScale: Double,
                        offsetH: Double, offsetV: Double,
                        anchorY: Double, anchorZ: Double,
                        aspect: Double, paddingH: Double = 0,
                        paddingTop: Double = 0,
                        paddingBottom: Double = 0)
        -> (origin: Vec3, direction: Vec3) {
        let s = nativeScale(userScale: userScale)
        let safeAspect = aspect.isFinite ? max(aspect, 0.1) : 1
        let viewX = (ndcX.isFinite ? ndcX : 0) * safeAspect
        let viewY = ndcY.isFinite ? ndcY : 0
        let offH = offsetH.isFinite ? offsetH : 0
        let offV = offsetV.isFinite ? offsetV : 0
        let anchor = anchorViewPosition(
            anchorY: anchorY, anchorZ: anchorZ, aspect: aspect,
            paddingH: paddingH, paddingTop: paddingTop,
            paddingBottom: paddingBottom
        )
        let y = -(viewX - anchor.x + offH) / s
        let z = (viewY - anchor.y - offV) / s
        let minX = extents.min.x.isFinite ? clampCoord(extents.min.x) : 0
        return (origin: Vec3(x: minX - 1, y: y, z: z),
                direction: Vec3(x: 1, y: 0, z: 0))
    }

    /// HUD touch coordinate conversion: returns the ObjectGrab SurfaceInfo
    /// position `(0, anchorY * aspect + localY, anchorZ + localZ)` for a touch
    /// at viewport points `(touchX, touchY)` by inverting `fitMatrix` in the
    /// same orthographic view space as `pickRay`. Both axes normalize by
    /// `viewportHeight` and remain invariant under `userScale`, pan offsets
    /// (`offsetH`, `offsetV`), and safe-area edge padding for a given aspect
    /// ratio.
    static func touchPosition(
        touchX: Double,
        touchY: Double,
        viewportWidth: Double,
        viewportHeight: Double,
        anchorY: Double,
        anchorZ: Double,
        userScale: Double = 1,
        offsetH: Double = 0,
        offsetV: Double = 0,
        paddingH: Double = 0,
        paddingTop: Double = 0,
        paddingBottom: Double = 0
    ) -> Vec3 {
        let w = (viewportWidth.isFinite && viewportWidth > 0) ? viewportWidth : 1
        let h = (viewportHeight.isFinite && viewportHeight > 0) ? viewportHeight : 1
        let safeTouchX = touchX.isFinite ? touchX : w * 0.5
        let safeTouchY = touchY.isFinite ? touchY : h * 0.5
        let rawAspect = w / h
        let safeAspect = rawAspect.isFinite ? max(rawAspect, 0.1) : 1
        let rawNdcX = 2 * (safeTouchX / w) - 1
        let rawNdcY = 1 - 2 * (safeTouchY / h)
        let safeNdcX = rawNdcX.isFinite ? rawNdcX : 0
        let safeNdcY = rawNdcY.isFinite ? rawNdcY : 0
        let safeOffsetH = offsetH.isFinite ? offsetH : 0
        let safeOffsetV = offsetV.isFinite ? offsetV : 0
        let safeAnchorY = anchorY.isFinite ? min(max(anchorY, -1), 1) : 0
        let safeAnchorZ = anchorZ.isFinite ? min(max(anchorZ, -1), 1) : 0
        let s = nativeScale(userScale: userScale)
        let viewX = safeNdcX * safeAspect
        let viewY = safeNdcY
        let anchor = anchorViewPosition(
            anchorY: safeAnchorY,
            anchorZ: safeAnchorZ,
            aspect: safeAspect,
            paddingH: paddingH,
            paddingTop: paddingTop,
            paddingBottom: paddingBottom
        )
        let rawLocalY = -(viewX - anchor.x + safeOffsetH) / s
        let rawLocalZ = (viewY - anchor.y - safeOffsetV) / s
        let localY = rawLocalY.isFinite ? rawLocalY : 0
        let localZ = rawLocalZ.isFinite ? rawLocalZ : 0
        let rawY = safeAnchorY * safeAspect + localY
        let rawZ = safeAnchorZ + localZ
        return Vec3(
            x: 0,
            y: rawY.isFinite ? rawY : 0,
            z: rawZ.isFinite ? rawZ : 0
        )
    }

    // MARK: Temporary suppression (snapshot capture)

    /// Generation-bound suppression token. Restore only honours
    /// the live token; a user visibility change, a second
    /// suppression, or scene backgrounding invalidates older ones
    /// instead of letting them clobber current state.
    struct SuppressionToken: Equatable {
        var generation: UInt64
        var visibleIds: [UInt64]
        var activeEditHudId: UInt64?
    }

    enum RestoreOutcome: Equatable {
        case restored(visibleIds: [UInt64], activeEditHudId: UInt64?)
        /// Token no longer live; current state kept untouched.
        case stale
    }

    struct VisibilityState: Equatable {
        private(set) var visibleIds: [UInt64] = []
        private(set) var activeEditHudId: UInt64?
        /// Manually hidden HUDs; suppression never touches this.
        private(set) var manuallyHiddenIds: Set<UInt64> = []
        private var generation: UInt64 = 0
        private var liveTokenGeneration: UInt64?

        /// The front-most visible HUD id (end of `visibleIds`), or nil when no HUDs are visible.
        var frontHudId: UInt64? { visibleIds.last }

        /// Promote an already-visible HUD to the front layer
        /// (end of `visibleIds`) and target it as the active
        /// edit HUD (Android 94b77668). Returns `true` when
        /// the order or the active target changed - including
        /// an already front-most HUD that was not the edit
        /// target - invalidating any live suppression token.
        /// Returns `false` without mutating when `id` is
        /// hidden/unknown or already front-most and active.
        /// `manuallyHiddenIds` is never touched here.
        @discardableResult
        mutating func bringToFront(_ id: UInt64) -> Bool {
            guard let index = visibleIds.firstIndex(of: id)
            else { return false }
            let orderChanged = index < visibleIds.count - 1
            let activeChanged = activeEditHudId != id
            guard orderChanged || activeChanged else {
                return false
            }
            liveTokenGeneration = nil
            generation &+= 1
            if orderChanged {
                visibleIds.remove(at: index)
                visibleIds.append(id)
            }
            activeEditHudId = id
            return true
        }

        mutating func setVisible(_ id: UInt64, _ visible: Bool) {
            // A user change invalidates any suppression token.
            liveTokenGeneration = nil
            generation &+= 1
            if visible {
                manuallyHiddenIds.remove(id)
                if !visibleIds.contains(id) { visibleIds.append(id) }
            } else {
                visibleIds.removeAll { $0 == id }
                manuallyHiddenIds.insert(id)
                if activeEditHudId == id { activeEditHudId = nil }
            }
        }

        mutating func setActiveEdit(_ id: UInt64?) {
            activeEditHudId = id.flatMap {
                visibleIds.contains($0) ? $0 : nil
            }
        }

        /// Hide all visible HUDs for snapshot capture. Cancels the
        /// edit target; manuallyHiddenIds is untouched.
        mutating func suppressAllTemporarily() -> SuppressionToken {
            generation &+= 1
            let token = SuppressionToken(
                generation: generation, visibleIds: visibleIds,
                activeEditHudId: activeEditHudId
            )
            visibleIds = []
            activeEditHudId = nil
            liveTokenGeneration = generation
            return token
        }

        /// Restore a suppression token. `wornIds` nil means the
        /// worn set is unknown (no filtering); an empty set means
        /// nothing is worn (restore nothing). A nil snapshot
        /// active-edit stays nil — never invented.
        mutating func restore(_ token: SuppressionToken,
                              wornIds: Set<UInt64>?) -> RestoreOutcome {
            guard liveTokenGeneration == token.generation else {
                return .stale
            }
            liveTokenGeneration = nil
            generation &+= 1
            var seen = Set<UInt64>()
            var next: [UInt64] = []
            for id in token.visibleIds where seen.insert(id).inserted {
                if let wornIds, !wornIds.contains(id) { continue }
                if manuallyHiddenIds.contains(id) { continue }
                next.append(id)
            }
            visibleIds = next
            activeEditHudId = token.activeEditHudId.flatMap {
                next.contains($0) ? $0 : nil
            }
            return .restored(visibleIds: visibleIds,
                             activeEditHudId: activeEditHudId)
        }

        /// Scene backgrounding mid-capture: the token dies with
        /// the capture; HUDs stay as they are on return rather
        /// than a stale restore firing in a new scene session.
        mutating func invalidateSuppressionForBackground() {
            liveTokenGeneration = nil
            generation &+= 1
        }
    }

    // MARK: Projected HUD hovertext

    struct HoverPrim: Equatable {
        var localId: UInt64
        var hudId: UInt64
        var position: Vec3
        var halfExtents: Vec3
        var text: String
        var textAlpha: Double
        var isWaterMarker: Bool
    }

    struct HoverLabel: Equatable {
        var localId: UInt64
        var text: String
        /// Anchor point in viewport points, above the prim and
        /// inside the safe area.
        var screenX: Double
        var screenY: Double
    }

    static let maxHoverLabels = 32

    /// Project visible HUD llSetText labels through the same
    /// fitMatrix the renderer uses. `hudOrder` is back-to-front;
    /// labels come out front-most HUD first. Blank, zero-alpha
    /// and water-marker text is filtered; off-viewport and
    /// non-finite prims are dropped; output is capped.
    static func hoverLabels(
        prims: [HoverPrim], hudOrder: [UInt64],
        matrixForHud: (UInt64) -> [Double]?,
        viewportWidth: Double, viewportHeight: Double,
        safeAreaTop: Double = 0, labelGap: Double = 4
    ) -> [HoverLabel] {
        guard viewportWidth.isFinite, viewportHeight.isFinite,
              viewportWidth > 0, viewportHeight > 0 else { return [] }
        let aspect = max(viewportWidth / viewportHeight, 0.1)
        let topInset = safeAreaTop.isFinite ? max(safeAreaTop, 0) : 0
        let gap = labelGap.isFinite ? max(labelGap, 0) : 0
        var out: [HoverLabel] = []
        for hudId in hudOrder.reversed() {
            guard let m = matrixForHud(hudId), m.count == 16 else {
                continue
            }
            for p in prims where p.hudId == hudId {
                if out.count >= maxHoverLabels { return out }
                let text = p.text.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                if text.isEmpty || p.isWaterMarker { continue }
                guard p.textAlpha.isFinite, p.textAlpha > 0,
                      p.position.isFinite, p.halfExtents.isFinite
                else { continue }
                let c = Vec3(x: clampCoord(p.position.x),
                             y: clampCoord(p.position.y),
                             z: clampCoord(p.position.z))
                let h = Vec3(x: min(abs(p.halfExtents.x), maxExtentCoord),
                             y: min(abs(p.halfExtents.y), maxExtentCoord),
                             z: min(abs(p.halfExtents.z), maxExtentCoord))
                var minPx = Double.greatestFiniteMagnitude
                var maxPx = -Double.greatestFiniteMagnitude
                var minPy = Double.greatestFiniteMagnitude
                var maxPy = -Double.greatestFiniteMagnitude
                for sx in [-1.0, 1.0] {
                    for sy in [-1.0, 1.0] {
                        for sz in [-1.0, 1.0] {
                            let corner = Vec3(x: c.x + sx * h.x,
                                              y: c.y + sy * h.y,
                                              z: c.z + sz * h.z)
                            let v = project(corner, matrix: m)
                            let px = ((v.x / aspect) + 1) * 0.5
                                * viewportWidth
                            let py = (1 - v.y) * 0.5 * viewportHeight
                            minPx = min(minPx, px)
                            maxPx = max(maxPx, px)
                            minPy = min(minPy, py)
                            maxPy = max(maxPy, py)
                        }
                    }
                }
                guard minPx.isFinite, maxPx.isFinite,
                      minPy.isFinite, maxPy.isFinite,
                      maxPx >= 0, minPx <= viewportWidth,
                      maxPy >= 0, minPy <= viewportHeight
                else { continue }
                out.append(HoverLabel(
                    localId: p.localId, text: text,
                    screenX: min(max((minPx + maxPx) * 0.5, 0),
                                 viewportWidth),
                    screenY: min(max(minPy - gap, topInset),
                                 viewportHeight)
                ))
            }
        }
        return out
    }

    // MARK: Animated HUD textures

    struct TexAnimMember: Equatable {
        var localId: UInt64
        var animEnabled: Bool
        var appliesToFaces: [Int]
    }

    struct TexAnimStep: Equatable {
        var localId: UInt64
        var faceIndex: Int
        /// Per-prim material isolation key: animated HUD faces get
        /// their own material instance, retired on rebuild/detach.
        var isolationKey: String
    }

    /// Re-derive the animated set from current state every sync
    /// (a script enabling llSetTextureAnim after build is picked
    /// up; duplicates collapse). Elapsed time must be finite and
    /// non-negative or no step is planned.
    static func texAnimSteps(members: [TexAnimMember],
                             elapsedSeconds: Double) -> [TexAnimStep] {
        guard elapsedSeconds.isFinite, elapsedSeconds >= 0 else {
            return []
        }
        var seen = Set<UInt64>()
        var out: [TexAnimStep] = []
        for member in members where member.animEnabled {
            guard seen.insert(member.localId).inserted else { continue }
            for face in member.appliesToFaces where face >= 0 {
                out.append(TexAnimStep(
                    localId: member.localId, faceIndex: face,
                    isolationKey: "hud-texanim-\(member.localId)-\(face)"
                ))
            }
        }
        return out
    }

    // MARK: Stereo preview touch guard

    enum HudTouchRoute: Equatable {
        case hud
        /// Stereo preview: HUD tap/grab/activate all blocked; the
        /// touch falls through to the world exactly once.
        case fallThroughToWorld
        case noVisibleHud
    }

    static func touchRoute(stereoPreviewEnabled: Bool,
                           visibleHudCount: Int,
                           diagnosticPick: Bool = false) -> HudTouchRoute {
        if diagnosticPick { return .hud }
        if stereoPreviewEnabled { return .fallThroughToWorld }
        return visibleHudCount > 0 ? .hud : .noVisibleHud
    }
}
