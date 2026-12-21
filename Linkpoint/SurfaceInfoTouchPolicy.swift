import Foundation

// Mirror cycle 592 (iOS): SurfaceInfo wire order,
// UV/ST semantics, and touch surface frame contract.
//
// Origin: Android PR #815 (merge 8390a447, head
// e5033484) "Fix SurfaceInfo wire order, UV/ST mapping,
// and touch normals":
// - One shared SurfaceInfo serializer for ObjectGrab
//   (Low 117), ObjectGrabUpdate (Low 118) and
//   ObjectDeGrab (Low 119) emitting, in simulator
//   template order: count u8 = 1, UVCoord, STCoord,
//   FaceIndex s32, Position, Normal, Binormal. The
//   block after the count byte is 64 bytes; with the
//   count the SurfaceInfo section is 65 bytes.
// - ST is the raw surface coordinate
//   (llDetectedTouchST); UV is ST after the face's
//   TextureEntry transform (llDetectedTouchUV):
//   rotate about (0.5, 0.5), scale by repeats, add
//   0.5 + offsets. Avatars and faces without a
//   TextureEntry keep UV == ST. A synthetic/default
//   touch is the face centre (0.5, 0.5).
// - Normal/binormal travel with the pick instead of
//   hardcoded zeros: vertex normals interpolated
//   barycentrically and divided by prim scale
//   (inverse-scale), geometric face normal fallback;
//   binormal is the UV gradient dP/dv orthogonalized
//   against the normal, with a tangent-plane fallback
//   when UVs are missing/degenerate and zero on a
//   degenerate triangle. OBB slab hits carry the slab
//   normal/binormal. Synthetic touches default both
//   to zero explicitly.
//
// iOS audit at 1e3b895e: no SurfaceInfo contract in
// the shell; SessionBridge passes a nil surface to
// the base touchObject (building GrabSurfaceInfo is
// owed there), code search llDetectedTouchUV = 0.
// Credited, not duplicated: HudMeasuredSlotPolicy,
// HudOverlayLayoutPolicy, TouchTargetPolicyTests
// surface, VirtualTouchJoystick.
//
// Defects not copied:
// - Android divides interpolated normals by prim
//   scale with no zero/non-finite scale guard, so a
//   degenerate scale silently yields NaN/zero; here
//   an invalid scale, non-finite input, or wrong
//   array arity fails closed to a zero frame.
// - Android's tangent-plane binormal fallback is
//   indistinguishable from a real UV gradient; here
//   the frame reports its normal/binormal source so
//   live wiring never presents a fallback as measured.
// - Encoding rejects any non-finite component
//   instead of putting NaN/Inf on the wire.
//
// iOS parameters (translation, not copy): touch,
// single-window, safe areas, strict lifecycle. The
// pick originates from a touch point on the single
// scene; HUD touch targets stay >= 44pt inside the
// safe area and the surface frame is computed in
// region/HUD space, never from a second window.
// While the scene is not active nothing is sent: a
// grab/update is dropped, and a degrab for an
// in-flight grab is deferred and sent on activation
// before any new touch. No entitlement is claimed;
// the same vectors govern iosArm64 and
// iosSimulatorArm64. UNVERIFIED-ON-APPLE.

enum SurfaceInfoTouchPolicy {
    static let objectGrabLowId = 117
    static let objectGrabUpdateLowId = 118
    static let objectDeGrabLowId = 119
    static let surfaceInfoCount: UInt8 = 1
    /// Bytes after the count byte.
    static let surfaceInfoBlockBytes = 64
    /// Count byte + block.
    static let surfaceInfoSectionBytes = 65
    static let uvOffset = 1
    static let stOffset = 13
    static let faceIndexOffset = 25
    static let positionOffset = 29
    static let normalOffset = 41
    static let binormalOffset = 53
    static let minimumTouchTarget: Double = 44
    static let normalEpsilon: Double = 1e-6
    static let uvDeterminantEpsilon: Double = 1e-8

    struct Vec3: Equatable {
        var x: Double
        var y: Double
        var z: Double

        static let zero = Vec3(x: 0, y: 0, z: 0)

        var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
        var length: Double { (x * x + y * y + z * z).squareRoot() }

        func dot(_ other: Vec3) -> Double {
            x * other.x + y * other.y + z * other.z
        }

        func cross(_ other: Vec3) -> Vec3 {
            Vec3(
                x: y * other.z - z * other.y,
                y: z * other.x - x * other.z,
                z: x * other.y - y * other.x
            )
        }

        static func + (lhs: Vec3, rhs: Vec3) -> Vec3 {
            Vec3(x: lhs.x + rhs.x, y: lhs.y + rhs.y, z: lhs.z + rhs.z)
        }

        static func - (lhs: Vec3, rhs: Vec3) -> Vec3 {
            Vec3(x: lhs.x - rhs.x, y: lhs.y - rhs.y, z: lhs.z - rhs.z)
        }

        static func * (lhs: Vec3, rhs: Double) -> Vec3 {
            Vec3(x: lhs.x * rhs, y: lhs.y * rhs, z: lhs.z * rhs)
        }

        /// Unit vector, or zero when degenerate/non-finite.
        func normalized(epsilon: Double = normalEpsilon) -> Vec3 {
            guard isFinite else { return .zero }
            let len = length
            guard len > epsilon, len.isFinite else { return .zero }
            return Vec3(x: x / len, y: y / len, z: z / len)
        }
    }

    struct TextureEntryTransform: Equatable {
        var repeatU: Double
        var repeatV: Double
        var offsetU: Double
        var offsetV: Double
        var rotation: Double

        var isFinite: Bool {
            repeatU.isFinite && repeatV.isFinite && offsetU.isFinite
                && offsetV.isFinite && rotation.isFinite
        }
    }

    struct Surface: Equatable {
        var faceIndex: Int32
        var position: Vec3
        /// TextureEntry-transformed coordinates.
        var uv: Vec3
        /// Raw surface coordinates.
        var st: Vec3
        var normal: Vec3
        var binormal: Vec3

        init(
            faceIndex: Int32, position: Vec3, uv: Vec3, st: Vec3,
            normal: Vec3 = .zero, binormal: Vec3 = .zero
        ) {
            self.faceIndex = faceIndex
            self.position = position
            self.uv = uv
            self.st = st
            self.normal = normal
            self.binormal = binormal
        }

        var isFinite: Bool {
            position.isFinite && uv.isFinite && st.isFinite
                && normal.isFinite && binormal.isFinite
        }
    }

    /// ST stays raw; UV is ST through the TE transform.
    /// Nil TE (or an avatar face) keeps UV == ST.
    /// Nil on any non-finite input: never invent a touch.
    static func uvSt(
        rawS: Double, rawT: Double,
        textureEntry: TextureEntryTransform?
    ) -> (uv: Vec3, st: Vec3)? {
        guard rawS.isFinite, rawT.isFinite else { return nil }
        let st = Vec3(x: rawS, y: rawT, z: 0)
        guard let te = textureEntry else { return (uv: st, st: st) }
        guard te.isFinite else { return nil }
        let cu = rawS - 0.5
        let cv = rawT - 0.5
        let cs = cos(te.rotation)
        let sn = sin(te.rotation)
        let uv = Vec3(
            x: (cu * cs - cv * sn) * te.repeatU + 0.5 + te.offsetU,
            y: (cu * sn + cv * cs) * te.repeatV + 0.5 + te.offsetV,
            z: 0
        )
        guard uv.isFinite else { return nil }
        return (uv: uv, st: st)
    }

    /// Synthetic/default touch: face centre, zero frame.
    static func defaultSurface(
        faceIndex: Int32, position: Vec3,
        textureEntry: TextureEntryTransform?, isAvatar: Bool
    ) -> Surface? {
        guard position.isFinite,
              let pair = uvSt(
                  rawS: 0.5, rawT: 0.5,
                  textureEntry: isAvatar ? nil : textureEntry
              )
        else { return nil }
        return Surface(
            faceIndex: faceIndex, position: position,
            uv: pair.uv, st: pair.st
        )
    }

    // MARK: - Wire codec (little-endian, F32 vectors)

    static func encode(_ surface: Surface) -> [UInt8]? {
        guard surface.isFinite else { return nil }
        var bytes: [UInt8] = [surfaceInfoCount]
        appendVec3(surface.uv, to: &bytes)
        appendVec3(surface.st, to: &bytes)
        appendUInt32(UInt32(bitPattern: surface.faceIndex), to: &bytes)
        appendVec3(surface.position, to: &bytes)
        appendVec3(surface.normal, to: &bytes)
        appendVec3(surface.binormal, to: &bytes)
        guard bytes.count == surfaceInfoSectionBytes else { return nil }
        return bytes
    }

    /// Fail closed: exact length, count 1, finite fields.
    static func decode(_ bytes: [UInt8]) -> Surface? {
        guard bytes.count == surfaceInfoSectionBytes,
              bytes[0] == surfaceInfoCount,
              let uv = readVec3(bytes, at: uvOffset),
              let st = readVec3(bytes, at: stOffset),
              let position = readVec3(bytes, at: positionOffset),
              let normal = readVec3(bytes, at: normalOffset),
              let binormal = readVec3(bytes, at: binormalOffset)
        else { return nil }
        let rawFace = readUInt32(bytes, at: faceIndexOffset)
        let surface = Surface(
            faceIndex: Int32(bitPattern: rawFace), position: position,
            uv: uv, st: st, normal: normal, binormal: binormal
        )
        return surface.isFinite ? surface : nil
    }

    private static func appendUInt32(_ value: UInt32, to bytes: inout [UInt8]) {
        bytes.append(UInt8(value & 0xFF))
        bytes.append(UInt8((value >> 8) & 0xFF))
        bytes.append(UInt8((value >> 16) & 0xFF))
        bytes.append(UInt8((value >> 24) & 0xFF))
    }

    private static func appendVec3(_ value: Vec3, to bytes: inout [UInt8]) {
        appendUInt32(Float(value.x).bitPattern, to: &bytes)
        appendUInt32(Float(value.y).bitPattern, to: &bytes)
        appendUInt32(Float(value.z).bitPattern, to: &bytes)
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | UInt32(bytes[offset + 1]) << 8
            | UInt32(bytes[offset + 2]) << 16
            | UInt32(bytes[offset + 3]) << 24
    }

    private static func readVec3(_ bytes: [UInt8], at offset: Int) -> Vec3? {
        let value = Vec3(
            x: Double(Float(bitPattern: readUInt32(bytes, at: offset))),
            y: Double(Float(bitPattern: readUInt32(bytes, at: offset + 4))),
            z: Double(Float(bitPattern: readUInt32(bytes, at: offset + 8)))
        )
        return value.isFinite ? value : nil
    }

    // MARK: - Surface frame

    enum NormalSource: Equatable {
        case vertexInterpolated
        case geometric
        case slab
        case zero
    }

    enum BinormalSource: Equatable {
        case uvGradient
        case tangentFallback
        case slab
        case zero
    }

    struct Frame: Equatable {
        var normal: Vec3
        var binormal: Vec3
        var normalSource: NormalSource
        var binormalSource: BinormalSource

        static let zero = Frame(
            normal: .zero, binormal: .zero,
            normalSource: .zero, binormalSource: .zero
        )
    }

    struct UVCoord: Equatable {
        var u: Double
        var v: Double
    }

    /// Unit (normal, binormal) in scaled local space.
    /// Caller rotates into region/HUD space and
    /// renormalizes, as Android does. Any invalid
    /// input fails closed to the zero frame.
    static func triangleFrame(
        positions: [Vec3], vertexNormals: [Vec3]?,
        uvs: [UVCoord]?, barycentric: (Double, Double, Double),
        scale: Vec3
    ) -> Frame {
        let (w0, bu, bv) = barycentric
        guard positions.count == 3,
              positions.allSatisfy({ $0.isFinite }),
              w0.isFinite, bu.isFinite, bv.isFinite,
              scale.isFinite, scale.x != 0, scale.y != 0, scale.z != 0
        else { return .zero }

        func scaled(_ v: Vec3) -> Vec3 {
            Vec3(x: v.x * scale.x, y: v.y * scale.y, z: v.z * scale.z)
        }
        let e1 = scaled(positions[1] - positions[0])
        let e2 = scaled(positions[2] - positions[0])

        var normal = Vec3.zero
        var normalSource = NormalSource.zero
        if let normals = vertexNormals, normals.count == 3,
           normals.allSatisfy({ $0.isFinite }) {
            let interp = Vec3(
                x: (w0 * normals[0].x + bu * normals[1].x
                    + bv * normals[2].x) / scale.x,
                y: (w0 * normals[0].y + bu * normals[1].y
                    + bv * normals[2].y) / scale.y,
                z: (w0 * normals[0].z + bu * normals[1].z
                    + bv * normals[2].z) / scale.z
            )
            normal = interp.normalized()
            if normal != .zero { normalSource = .vertexInterpolated }
        }
        if normal == .zero {
            normal = e1.cross(e2).normalized()
            if normal != .zero { normalSource = .geometric }
        }
        guard normal != .zero else { return .zero }

        var binormal = Vec3.zero
        var binormalSource = BinormalSource.zero
        if let uvs = uvs, uvs.count == 3,
           uvs.allSatisfy({ $0.u.isFinite && $0.v.isFinite }) {
            let du1 = uvs[1].u - uvs[0].u
            let dv1 = uvs[1].v - uvs[0].v
            let du2 = uvs[2].u - uvs[0].u
            let dv2 = uvs[2].v - uvs[0].v
            let det = du1 * dv2 - du2 * dv1
            if abs(det) > uvDeterminantEpsilon {
                // dP/dv from the inverse UV Jacobian.
                let raw = (e2 * du1 - e1 * du2) * (1.0 / det)
                binormal = (raw - normal * raw.dot(normal)).normalized()
                if binormal != .zero { binormalSource = .uvGradient }
            }
        }
        if binormal == .zero {
            let reference = abs(normal.z) < 0.9
                ? Vec3(x: 0, y: 0, z: 1) : Vec3(x: 0, y: 1, z: 0)
            binormal = (reference - normal * reference.dot(normal))
                .normalized()
            if binormal != .zero { binormalSource = .tangentFallback }
        }
        return Frame(
            normal: normal, binormal: binormal,
            normalSource: normalSource, binormalSource: binormalSource
        )
    }

    /// OBB slab frame, Android's axis table:
    /// z face -> binormal +y; x/y face -> binormal +z.
    static func slabFrame(axis: Int, sign: Int) -> Frame? {
        guard sign == 1 || sign == -1 else { return nil }
        let s = Double(sign)
        let pair: (Vec3, Vec3)?
        switch axis {
        case 2:
            pair = (Vec3(x: 0, y: 0, z: s), Vec3(x: 0, y: 1, z: 0))
        case 0:
            pair = (Vec3(x: s, y: 0, z: 0), Vec3(x: 0, y: 0, z: 1))
        case 1:
            pair = (Vec3(x: 0, y: s, z: 0), Vec3(x: 0, y: 0, z: 1))
        default:
            pair = nil
        }
        guard let pair = pair else { return nil }
        return Frame(
            normal: pair.0, binormal: pair.1,
            normalSource: .slab, binormalSource: .slab
        )
    }

    // MARK: - Touch lifecycle (iOS scene parameters)

    enum TouchPhase: Equatable {
        case grab
        case update
        case degrab

        var messageLowId: Int {
            switch self {
            case .grab: return objectGrabLowId
            case .update: return objectGrabUpdateLowId
            case .degrab: return objectDeGrabLowId
            }
        }
    }

    enum SceneState: Equatable {
        case active
        case inactive
        case background
    }

    enum SendDecision: Equatable {
        case sendNow
        /// Scene not active: drop, never queue a stale
        /// grab/update to fire on return.
        case drop
        /// In-flight grab must still be released, on
        /// activation, before any new touch.
        case deferDegrabUntilActive
    }

    static func sendDecision(
        phase: TouchPhase, scene: SceneState, grabInFlight: Bool
    ) -> SendDecision {
        if scene == .active { return .sendNow }
        if phase == .degrab && grabInFlight {
            return .deferDegrabUntilActive
        }
        return .drop
    }
}

// Mirror cycle 841 (iOS), staged c836/c840 — Android bd3483db quick-touch
// RLVa reach feedback. iOS parameters: single-window touch shell,
// banner + haptic feedback (UINotificationFeedbackGenerator at the
// call site); no macOS menu/window parameters, no mac shell code.
// Contract: an unknown/invalid RLVa max distance is never rendered
// as a fabricated 0 m (unknown-vs-zero); a touch failure with RLVa
// off is never blamed on RLVa; haptic fires only on success.
enum QuickTouchRlvaFeedbackPolicy {
    enum Feedback: Equatable {
        case touchedFace(label: String, faceIndex: Int)
        case touchBlockedRlvaMax(meters: Double)
        case touchBlockedRlvaSimple
        case unableToTouch(label: String)
        case sittingOn(label: String)
        case sitBlockedRlvaMax(meters: Double)
        case sitBlockedRlva
        case standBlockedRlva
        case unableToSitOn(label: String)
    }

    struct Outcome: Equatable {
        var feedback: Feedback
        var performHaptic: Bool
    }

    /// A max distance is displayable only when known, finite, >= 0.
    static func displayableMax(_ meters: Double?) -> Double? {
        guard let meters, meters.isFinite, meters >= 0 else { return nil }
        return meters
    }

    /// Touch branch after the RLVa reach pre-check and dispatch.
    /// `blockedByRlva` is the pre-check verdict; `touched` is the
    /// dispatch result when not blocked.
    static func touchOutcome(
        label: String,
        faceIndex: Int,
        rlvaEnabled: Bool,
        blockedByRlva: Bool,
        maxDistanceMeters: Double?,
        touched: Bool
    ) -> Outcome {
        if rlvaEnabled && blockedByRlva {
            if let max = displayableMax(maxDistanceMeters) {
                return Outcome(feedback: .touchBlockedRlvaMax(meters: max),
                               performHaptic: false)
            }
            return Outcome(feedback: .touchBlockedRlvaSimple,
                           performHaptic: false)
        }
        if touched {
            return Outcome(feedback: .touchedFace(label: label, faceIndex: faceIndex),
                           performHaptic: true)
        }
        if rlvaEnabled {
            return Outcome(feedback: .touchBlockedRlvaSimple,
                           performHaptic: false)
        }
        return Outcome(feedback: .unableToTouch(label: label),
                       performHaptic: false)
    }

    /// Sit branch after dispatch. Reach verdicts are consulted only
    /// when RLVa is on and the generic sit/stand gates passed.
    static func sitOutcome(
        label: String,
        rlvaEnabled: Bool,
        canSit: Bool,
        isSeated: Bool,
        canUnsit: Bool,
        blockedByDistance: Bool,
        blockedBySitRestriction: Bool,
        maxDistanceMeters: Double?,
        sat: Bool
    ) -> Outcome {
        if sat {
            return Outcome(feedback: .sittingOn(label: label),
                           performHaptic: true)
        }
        guard rlvaEnabled else {
            return Outcome(feedback: .unableToSitOn(label: label),
                           performHaptic: false)
        }
        if !canSit {
            return Outcome(feedback: .sitBlockedRlva, performHaptic: false)
        }
        if isSeated && !canUnsit {
            return Outcome(feedback: .standBlockedRlva, performHaptic: false)
        }
        if blockedByDistance {
            if let max = displayableMax(maxDistanceMeters) {
                return Outcome(feedback: .sitBlockedRlvaMax(meters: max),
                               performHaptic: false)
            }
            return Outcome(feedback: .sitBlockedRlva, performHaptic: false)
        }
        if blockedBySitRestriction {
            return Outcome(feedback: .sitBlockedRlva, performHaptic: false)
        }
        return Outcome(feedback: .unableToSitOn(label: label),
                       performHaptic: false)
    }

    /// Catalog key per feedback case (Android key names verbatim;
    /// verify presence in Localizable.xcstrings at landing and add
    /// only the missing ones — unable_to_touch is new in bd3483db).
    static func catalogKey(for feedback: Feedback) -> String {
        switch feedback {
        case .touchedFace: return "world_screen_banner_touched_face"
        case .touchBlockedRlvaMax: return "world_screen_banner_touch_blocked_rlva"
        case .touchBlockedRlvaSimple: return "world_screen_banner_touch_blocked_rlva_simple"
        case .unableToTouch: return "world_screen_banner_unable_to_touch"
        case .sittingOn: return "world_screen_banner_sitting_on"
        case .sitBlockedRlvaMax: return "world_action_sit_blocked_rlva_max"
        case .sitBlockedRlva: return "world_action_sit_blocked_rlva"
        case .standBlockedRlva: return "world_action_stand_blocked_rlva"
        case .unableToSitOn: return "world_screen_banner_unable_to_sit_on"
        }
    }
}

// Mirror cycle 843 (iOS), staged c842 — dispatch layer over
// the c841 QuickTouchRlvaFeedbackPolicy (policy-only until
// now). iOS parameters only: touch, single-window sheet,
// status section as the banner surface (already polite-
// announced via linkpointPoliteStatus), VoiceOver via that
// seam, haptic only after a connected dispatch. No macOS
// shell/settings copied. Text mode has no RLVa reach
// pre-check (the world pick path owns the far-touch gate),
// so its verdict is .allowed and the bridge/store no-op
// while disconnected becomes silentNoOp here: no dispatch,
// no haptic, no blame. A future reach verdict feeds
// .blocked(messageKey:) with a c841 catalog key and the
// call site presents it without dispatching.
enum QuickTouchVerdict: Equatable {
    case allowed
    case blocked(messageKey: String)
}

enum QuickTouchDispatchAction: Equatable {
    /// Dispatch the touch, then fire the success haptic.
    /// Order matters: haptic only after dispatch, and it
    /// acknowledges dispatch, not simulator confirmation
    /// (the iOS touch verb is fire-and-forget).
    case dispatchThenSuccessHaptic
    /// Present the localized blocked message; never
    /// dispatch, never haptic.
    case presentBlocked(messageKey: String)
    /// Disconnected: present nothing, dispatch nothing.
    case silentNoOp
}

enum QuickTouchDispatchPolicy {
    static func decide(
        connected: Bool,
        verdict: QuickTouchVerdict
    ) -> QuickTouchDispatchAction {
        guard connected else { return .silentNoOp }
        switch verdict {
        case .allowed:
            return .dispatchThenSuccessHaptic
        case .blocked(let messageKey):
            return .presentBlocked(messageKey: messageKey)
        }
    }
}

// Mirror cycle 846 (iOS).
// RLVa verdict SOURCE resolver (c845 catch-up: "RLVa verdict
// source (never fake)"; Android a95f8c19 unknown-vs-zero).
// Pure Foundation. iOS parameters only: the snapshot is
// captured per scene/session, app backgrounding ages it, and
// a touch in the single window must never act on a stale or
// absent restriction verdict. Downstream QuickTouch policy
// (landed c841) owns reach/sit/message logic; this resolver
// only decides whether a verdict exists at all.

enum RlvaRestrictionVerdict: Equatable {
    /// No trustworthy source: absent, stale, or malformed
    /// snapshot. Never collapse this to disabled or to a
    /// fabricated 0 m max reach.
    case unknown
    /// Source explicitly reports RLVa off. Any max-reach
    /// value riding along is stale residue and is dropped.
    case disabled
    /// Source explicitly reports RLVa on. `maxReachMeters`
    /// is nil when the source gave no displayable limit
    /// (absent/NaN/infinite/negative): downstream shows the
    /// generic blocked message, never "0 m".
    case enabled(maxReachMeters: Double?)
}

enum RlvaRestrictionSourcePolicy {
    /// Resolve a restriction snapshot into a verdict.
    /// - enabled: nil when the source has not reported.
    /// - maxReachMeters: raw source value, unvalidated.
    /// - snapshotAgeSeconds: nil when capture time is
    ///   unknown; negative/non-finite ages are malformed.
    /// - maxAgeSeconds: freshness bound; an age exactly at
    ///   the bound is still fresh. A non-positive or
    ///   non-finite bound trusts nothing.
    static func resolve(enabled: Bool?,
                        maxReachMeters: Double?,
                        snapshotAgeSeconds: Double?,
                        maxAgeSeconds: Double) -> RlvaRestrictionVerdict {
        guard maxAgeSeconds.isFinite, maxAgeSeconds > 0,
              let age = snapshotAgeSeconds,
              age.isFinite, age >= 0, age <= maxAgeSeconds,
              let enabled else {
            return .unknown
        }
        guard enabled else { return .disabled }
        if let maxReachMeters, maxReachMeters.isFinite,
           maxReachMeters >= 0 {
            return .enabled(maxReachMeters: maxReachMeters)
        }
        return .enabled(maxReachMeters: nil)
    }
}
