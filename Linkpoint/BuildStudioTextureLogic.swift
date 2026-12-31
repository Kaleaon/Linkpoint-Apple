// Linkpoint for iOS — Pure-Swift Build Studio texture/PBR logic & Inventory Asset Picker logic.
//
// Brings parity with Linkpoint-Android PR #306 ("Add Build Studio inventory asset picker and
// transactional batch PBR commits") using native Apple/Swift idioms:
// - Face count resolution (prim/mesh/sculpt, DEFAULT_MAX_FACES = 8), face targeting, labels
// - Strict UUID validation for Legacy texture & PBR base material inputs
// - Transactional batch PBR commit helper with optimistic update & snapshot rollback
// - InventoryAssetPickerLogic (Texture/Material filtering, default folder lookup, AT_LINK
//   resolution, loaded-inventory search, cycle-safe breadcrumbs, and display names)

import Foundation
import simd

/// Top-level tabs in the expanded Build Studio, mirroring Firestorm's Build Toolbox.
enum BuildStudioTab: String, CaseIterable, Identifiable, Equatable, Sendable {
    case create
    case general
    case object
    case shape
    case features
    case texture
    case content

    var id: String { rawValue }

    var label: String {
        switch self {
        case .create: return "Create"
        case .general: return "General"
        case .object: return "Object"
        case .shape: return "Shape"
        case .features: return "Features"
        case .texture: return "Texture"
        case .content: return "Content"
        }
    }

    var systemImage: String {
        switch self {
        case .create: return "plus.square.on.square"
        case .general: return "info.circle"
        case .object: return "cube.transparent"
        case .shape: return "slider.horizontal.3"
        case .features: return "sparkles"
        case .texture: return "paintpalette"
        case .content: return "folder"
        }
    }

    var accessibilityIdentifier: String {
        "build_tab_\(rawValue)"
    }
}

/// The 16 basic prim creation shapes matching Firestorm's Toolbox General/Create tab.
enum PrimCreationPreset: String, CaseIterable, Identifiable, Equatable, Sendable {
    case box
    case prism
    case pyramid
    case tetrahedron
    case cylinder
    case hemiCylinder
    case cone
    case hemiCone
    case sphere
    case hemiSphere
    case torus
    case tube
    case ring
    case tree
    case grass
    case cubeBevel

    var id: String { rawValue }

    var label: String {
        switch self {
        case .box: return "Box"
        case .prism: return "Prism"
        case .pyramid: return "Pyramid"
        case .tetrahedron: return "Tetrahedron"
        case .cylinder: return "Cylinder"
        case .hemiCylinder: return "Hemi-Cylinder"
        case .cone: return "Cone"
        case .hemiCone: return "Hemi-Cone"
        case .sphere: return "Sphere"
        case .hemiSphere: return "Hemi-Sphere"
        case .torus: return "Torus"
        case .tube: return "Tube"
        case .ring: return "Ring"
        case .tree: return "Tree"
        case .grass: return "Grass"
        case .cubeBevel: return "Beveled Box"
        }
    }

    var systemImage: String {
        switch self {
        case .box, .cubeBevel: return "cube"
        case .prism, .pyramid, .tetrahedron: return "pyramid"
        case .cylinder, .hemiCylinder: return "cylinder"
        case .cone, .hemiCone: return "cone"
        case .sphere, .hemiSphere: return "globe"
        case .torus, .tube, .ring: return "circle.circle"
        case .tree: return "tree"
        case .grass: return "leaf"
        }
    }

    /// Second Life `ObjectAdd` PCode (9 = Prim, 95 = Grass, 111 = New Tree).
    var pcode: Int {
        switch self {
        case .grass: return 95
        case .tree: return 111
        default: return 9
        }
    }

    /// Default SL material byte (3 = Wood).
    var material: Int { 3 }

    /// SL PathCurve (0x10 = Line, 0x20 = Circle, 0x30 = Circle2).
    var pathCurve: Int {
        switch self {
        case .torus, .tube, .ring: return 0x20
        case .sphere, .hemiSphere: return 0x20
        default: return 0x10
        }
    }

    /// SL ProfileCurve (0 = Circle, 1 = Square, 2 = Iso Triangle, 3 = Equal Triangle, 5 = Half Circle).
    var profileCurve: Int {
        switch self {
        case .box, .pyramid, .cubeBevel: return 1
        case .prism, .tetrahedron: return 3
        case .cylinder, .hemiCylinder, .cone, .hemiCone, .torus: return 0
        case .sphere, .hemiSphere: return 5
        case .tube: return 1
        case .ring: return 3
        case .tree, .grass: return 1
        }
    }

    /// Wire-encoded PathBegin (`0...50000`, step 0.00002).
    var pathBeginWire: Int { 0 }

    /// Wire-encoded PathEnd (`0...50000`, 0 = full 1.0 in SL wire or 100 in ObjectAdd defaults).
    var pathEndWire: Int {
        switch self {
        case .hemiSphere: return 25000
        default: return 0
        }
    }

    /// Wire-encoded PathScaleX (`0...200`, 100 = 1.0, 200 = 0.0 taper).
    var pathScaleXWire: Int {
        switch self {
        case .pyramid, .tetrahedron, .cone, .hemiCone: return 200
        case .torus, .tube, .ring: return 100
        default: return 100
        }
    }

    /// Wire-encoded PathScaleY (`0...200`, 100 = 1.0, 200 = 0.0 taper).
    var pathScaleYWire: Int {
        switch self {
        case .pyramid, .tetrahedron, .cone, .hemiCone: return 200
        case .torus, .tube, .ring: return 25
        case .cubeBevel: return 85
        default: return 100
        }
    }

    /// Wire-encoded ProfileBegin (`0...50000`).
    var profileBeginWire: Int { 0 }

    /// Wire-encoded ProfileEnd (`0...50000`, 0 = full 1.0).
    var profileEndWire: Int {
        switch self {
        case .hemiCylinder, .hemiCone: return 25000
        default: return 0
        }
    }

    /// Wire-encoded ProfileHollow (`0...50000`, 0 = solid).
    var profileHollowWire: Int { 0 }

    /// Default initial scale in meters.
    var defaultScale: SIMD3<Float> {
        switch self {
        case .tree: return SIMD3<Float>(2.0, 2.0, 4.0)
        case .grass: return SIMD3<Float>(2.0, 2.0, 0.5)
        default: return SIMD3<Float>(0.5, 0.5, 0.5)
        }
    }
}

/// Bitmask constants for Second Life `MultipleObjectUpdate` (Medium 2).
enum MultipleObjectUpdateTypeMask {
    static let position: Int = 0x01
    static let rotation: Int = 0x02
    static let scale: Int = 0x04
    static let linkedSet: Int = 0x08
    static let allTransforms: Int = position | rotation | scale
}

/// Coordinate space for `BuildStudioObjectTransform` position clamping and UI presentation.
enum BuildStudioCoordinateSpace: String, Equatable, Sendable {
    /// World/region coordinates: X/Y in `[0, 256]` m, Z in `[0, 4096]` m.
    case region
    /// Bone-relative attachment local offsets: X/Y/Z in `[-3.5, +3.5]` m.
    case attachmentLocal
}

/// Clamped numeric transform for an in-world prim or worn attachment
/// (region coordinates or bone-relative local offset, Euler degrees, scale meters).
struct BuildStudioObjectTransform: Equatable, Sendable {
    static let minRegionXY: Float = 0.0
    static let maxRegionXY: Float = 256.0
    static let minRegionZ: Float = 0.0
    static let maxRegionZ: Float = 4096.0
    static let minAttachmentOffsetMeters: Float = -3.5
    static let maxAttachmentOffsetMeters: Float = 3.5
    static let minScaleMeters: Float = 0.01
    static let maxScaleMeters: Float = 64.0

    var position: SIMD3<Float>
    var rotationDegrees: SIMD3<Float>
    var scale: SIMD3<Float>
    var coordinateSpace: BuildStudioCoordinateSpace

    init(
        position: SIMD3<Float> = SIMD3<Float>(128, 128, 25),
        rotationDegrees: SIMD3<Float> = .zero,
        scale: SIMD3<Float> = SIMD3<Float>(0.5, 0.5, 0.5),
        coordinateSpace: BuildStudioCoordinateSpace = .region
    ) {
        self.coordinateSpace = coordinateSpace
        self.position = Self.clampPosition(position, coordinateSpace: coordinateSpace)
        self.rotationDegrees = Self.normalizeEulerDegrees(rotationDegrees)
        self.scale = Self.clampScale(scale)
    }

    init(
        position: SIMD3<Float>,
        rotation: simd_quatf,
        scale: SIMD3<Float>,
        coordinateSpace: BuildStudioCoordinateSpace = .region
    ) {
        self.init(
            position: position,
            rotationDegrees: Self.eulerDegrees(from: rotation),
            scale: scale,
            coordinateSpace: coordinateSpace
        )
    }

    var quaternion: simd_quatf {
        Self.quaternion(fromEulerDegrees: rotationDegrees)
    }

    /// Packed 3-component LLQuaternion `(x, y, z)` with `w >= 0` implied for UDP wire encoding.
    var packedQuaternionXYZ: SIMD3<Float> {
        let q = simd_normalize(quaternion)
        let sign: Float = q.real < 0 ? -1.0 : 1.0
        return SIMD3<Float>(q.imag.x * sign, q.imag.y * sign, q.imag.z * sign)
    }

    /// Returns true iff every position, rotation, packed quaternion, and scale component is finite.
    var hasFiniteComponents: Bool {
        let packed = packedQuaternionXYZ
        return position.x.isFinite && position.y.isFinite && position.z.isFinite
            && rotationDegrees.x.isFinite && rotationDegrees.y.isFinite && rotationDegrees.z.isFinite
            && scale.x.isFinite && scale.y.isFinite && scale.z.isFinite
            && packed.x.isFinite && packed.y.isFinite && packed.z.isFinite
    }

    static func clampPosition(
        _ value: SIMD3<Float>,
        coordinateSpace: BuildStudioCoordinateSpace = .region
    ) -> SIMD3<Float> {
        switch coordinateSpace {
        case .region:
            return SIMD3<Float>(
                clamp(value.x, min: minRegionXY, max: maxRegionXY, fallback: 128),
                clamp(value.y, min: minRegionXY, max: maxRegionXY, fallback: 128),
                clamp(value.z, min: minRegionZ, max: maxRegionZ, fallback: 25)
            )
        case .attachmentLocal:
            return SIMD3<Float>(
                clamp(value.x, min: minAttachmentOffsetMeters, max: maxAttachmentOffsetMeters, fallback: 0),
                clamp(value.y, min: minAttachmentOffsetMeters, max: maxAttachmentOffsetMeters, fallback: 0),
                clamp(value.z, min: minAttachmentOffsetMeters, max: maxAttachmentOffsetMeters, fallback: 0)
            )
        }
    }

    static func clampScale(_ value: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3<Float>(
            clamp(value.x, min: minScaleMeters, max: maxScaleMeters, fallback: 0.5),
            clamp(value.y, min: minScaleMeters, max: maxScaleMeters, fallback: 0.5),
            clamp(value.z, min: minScaleMeters, max: maxScaleMeters, fallback: 0.5)
        )
    }

    static func normalizeEulerDegrees(_ degrees: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3<Float>(
            wrapDegrees(degrees.x),
            wrapDegrees(degrees.y),
            wrapDegrees(degrees.z)
        )
    }

    static func quaternion(fromEulerDegrees degrees: SIMD3<Float>) -> simd_quatf {
        let rx = degrees.x * Float.pi / 180.0
        let ry = degrees.y * Float.pi / 180.0
        let rz = degrees.z * Float.pi / 180.0
        let qx = simd_quatf(angle: rx, axis: SIMD3<Float>(1, 0, 0))
        let qy = simd_quatf(angle: ry, axis: SIMD3<Float>(0, 1, 0))
        let qz = simd_quatf(angle: rz, axis: SIMD3<Float>(0, 0, 1))
        return simd_normalize(qz * qy * qx)
    }

    static func eulerDegrees(from q: simd_quatf) -> SIMD3<Float> {
        let n = simd_normalize(q)
        let x = n.imag.x
        let y = n.imag.y
        let z = n.imag.z
        let w = n.real

        let sinrCosp = 2.0 * (w * x + y * z)
        let cosrCosp = 1.0 - 2.0 * (x * x + y * y)
        let roll = atan2(sinrCosp, cosrCosp)

        let sinp = 2.0 * (w * y - z * x)
        let pitch: Float = abs(sinp) >= 1.0 ? copysign(Float.pi / 2.0, sinp) : asin(sinp)

        let sinyCosp = 2.0 * (w * z + x * y)
        let cosyCosp = 1.0 - 2.0 * (y * y + z * z)
        let yaw = atan2(sinyCosp, cosyCosp)

        return normalizeEulerDegrees(SIMD3<Float>(
            roll * 180.0 / Float.pi,
            pitch * 180.0 / Float.pi,
            yaw * 180.0 / Float.pi
        ))
    }

    private static func clamp(_ v: Float, min lo: Float, max hi: Float, fallback: Float) -> Float {
        guard v.isFinite else { return fallback }
        return Swift.min(Swift.max(v, lo), hi)
    }

    private static func wrapDegrees(_ deg: Float) -> Float {
        guard deg.isFinite else { return 0 }
        let rem = deg.truncatingRemainder(dividingBy: 360.0)
        return rem < 0 ? rem + 360.0 : rem
    }
}

/// Editable object flags matching Firestorm Object tab (`Locked`, `Physical`, `Temporary`, `Phantom`).
struct BuildStudioObjectFlags: Equatable, Sendable {
    var locked: Bool = false
    var physical: Bool = false
    var temporary: Bool = false
    var phantom: Bool = false
    var castsShadows: Bool = false
}

/// Second Life `ObjectExtraParams` (`Low 99`) `ParamType` wire constants (`llprimitive.h`).
enum BuildStudioExtraParamType {
    static let flexible: Int = 0x10
    static let light: Int = 0x20
    static let lightImage: Int = 0x40
    static let extendedMesh: Int = 0x70
    static let renderMaterial: Int = 0x80
    static let reflectionProbe: Int = 0x90
}

/// Second Life physics shape types (`ObjectFlagUpdate` `ExtraPhysics.PhysicsShapeType`).
enum BuildStudioPhysicsShapeType: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case prim = 0
    case none = 1
    case convexHull = 2

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .prim: return "Prim"
        case .none: return "None"
        case .convexHull: return "Convex Hull"
        }
    }
}

/// Second Life physical material codes (`ObjectMaterial`, Low 97 / `LL_MCODE_*`).
enum BuildStudioPhysicalMaterial: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case stone = 0
    case metal = 1
    case glass = 2
    case wood = 3
    case flesh = 4
    case plastic = 5
    case rubber = 6
    case light = 7

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .stone: return "Stone"
        case .metal: return "Metal"
        case .glass: return "Glass"
        case .wood: return "Wood"
        case .flesh: return "Flesh"
        case .plastic: return "Plastic"
        case .rubber: return "Rubber"
        case .light: return "Light"
        }
    }

    init(wireValue: Int) {
        self = BuildStudioPhysicalMaterial(rawValue: wireValue & 0x0F) ?? .wood
    }
}

/// Reflection probe volume shape (`LLReflectionProbeParams` flag bit 0).
enum BuildStudioReflectionProbeVolumeType: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case sphere = 0
    case box = 1

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .sphere: return "Sphere"
        case .box: return "Box"
        }
    }
}

/// Decoded/encodable `PARAMS_REFLECTION_PROBE` (`0x90`) extra-param block (9 bytes LE).
struct ReflectionProbeParams: Equatable, Sendable {
    static let minAmbiance: Float = 0.0
    static let maxAmbiance: Float = 100.0
    static let minClipDistance: Float = 0.0
    static let maxClipDistance: Float = 1024.0

    static let flagBoxVolume: UInt8 = 0x01
    static let flagDynamic: UInt8 = 0x02
    static let flagMirror: UInt8 = 0x04

    var ambiance: Float = 0.0
    var clipDistance: Float = 0.0
    var volumeType: BuildStudioReflectionProbeVolumeType = .sphere
    var isDynamic: Bool = false
    var isMirror: Bool = false

    func clamped() -> ReflectionProbeParams {
        func clampFloat(_ value: Float, min lo: Float, max hi: Float, fallback: Float) -> Float {
            guard value.isFinite else { return fallback }
            return min(max(value, lo), hi)
        }
        return ReflectionProbeParams(
            ambiance: clampFloat(ambiance, min: Self.minAmbiance, max: Self.maxAmbiance, fallback: 0.0),
            clipDistance: clampFloat(clipDistance, min: Self.minClipDistance, max: Self.maxClipDistance, fallback: 0.0),
            volumeType: volumeType,
            isDynamic: isDynamic,
            isMirror: isMirror
        )
    }

    static func parse(bytes: [UInt8]) -> ReflectionProbeParams? {
        guard bytes.count >= 9 else { return nil }
        func readF32(at offset: Int) -> Float {
            var bits: UInt32 = 0
            for i in 0 ..< 4 {
                bits |= UInt32(bytes[offset + i]) << (8 * i)
            }
            let value = Float(bitPattern: bits)
            return value.isFinite ? value : 0.0
        }
        let flags = bytes[8]
        return ReflectionProbeParams(
            ambiance: readF32(at: 0),
            clipDistance: readF32(at: 4),
            volumeType: (flags & flagBoxVolume) != 0 ? .box : .sphere,
            isDynamic: (flags & flagDynamic) != 0,
            isMirror: (flags & flagMirror) != 0
        ).clamped()
    }

    func encode() -> [UInt8] {
        let c = clamped()
        var out = [UInt8](repeating: 0, count: 9)
        func writeF32(_ value: Float, at offset: Int) {
            let bits = value.bitPattern
            out[offset] = UInt8(bits & 0xFF)
            out[offset + 1] = UInt8((bits >> 8) & 0xFF)
            out[offset + 2] = UInt8((bits >> 16) & 0xFF)
            out[offset + 3] = UInt8((bits >> 24) & 0xFF)
        }
        writeF32(c.ambiance, at: 0)
        writeF32(c.clipDistance, at: 4)
        var flags: UInt8 = 0
        if c.volumeType == .box { flags |= Self.flagBoxVolume }
        if c.isDynamic { flags |= Self.flagDynamic }
        if c.isMirror { flags |= Self.flagMirror }
        out[8] = flags
        return out
    }
}

/// Physics shape type and physical simulation properties (`ObjectFlagUpdate` `ExtraPhysics`).
struct BuildStudioPhysicsProperties: Equatable, Sendable {
    static let minGravityMultiplier: Float = -1.0
    static let maxGravityMultiplier: Float = 28.0
    static let minFriction: Float = 0.0
    static let maxFriction: Float = 255.0
    static let minDensity: Float = 1.0
    static let maxDensity: Float = 22587.0
    static let minRestitution: Float = 0.0
    static let maxRestitution: Float = 1.0

    var shapeType: BuildStudioPhysicsShapeType = .prim
    var gravityMultiplier: Float = 1.0
    var friction: Float = 0.6
    var density: Float = 1000.0
    var restitution: Float = 0.5

    func clamped() -> BuildStudioPhysicsProperties {
        func clampFloat(_ value: Float, min lo: Float, max hi: Float, fallback: Float) -> Float {
            guard value.isFinite else { return fallback }
            return min(max(value, lo), hi)
        }
        return BuildStudioPhysicsProperties(
            shapeType: shapeType,
            gravityMultiplier: clampFloat(
                gravityMultiplier,
                min: Self.minGravityMultiplier,
                max: Self.maxGravityMultiplier,
                fallback: 1.0
            ),
            friction: clampFloat(friction, min: Self.minFriction, max: Self.maxFriction, fallback: 0.6),
            density: clampFloat(density, min: Self.minDensity, max: Self.maxDensity, fallback: 1000.0),
            restitution: clampFloat(restitution, min: Self.minRestitution, max: Self.maxRestitution, fallback: 0.5)
        )
    }
}

/// Editable Build Studio Features tab state matching Firestorm / SL Viewer `LLPanelVolume`.
/// Clamps all numeric fields to Second Life simulator bounds before wire encoding.
struct BuildStudioFeaturesDraft: Equatable, Sendable {
    static let minLightImageFov: Double = 0.0
    static let maxLightImageFov: Double = 3.0
    static let minLightImageFocus: Double = -20.0
    static let maxLightImageFocus: Double = 20.0
    static let minLightImageAmbiance: Double = 0.0
    static let maxLightImageAmbiance: Double = 1.0

    var animatedMesh: Bool
    var flexibleEnabled: Bool
    var flexible: FlexibleParams
    var lightEnabled: Bool
    var light: LightParams
    var lightImage: LightImageParams
    var reflectionProbeEnabled: Bool
    var reflectionProbe: ReflectionProbeParams
    var physics: BuildStudioPhysicsProperties
    var physicalMaterial: BuildStudioPhysicalMaterial

    init(
        animatedMesh: Bool = false,
        flexibleEnabled: Bool = false,
        flexible: FlexibleParams = .default,
        lightEnabled: Bool = false,
        light: LightParams = .buildFloaterDefaults,
        lightImage: LightImageParams = .default,
        reflectionProbeEnabled: Bool = false,
        reflectionProbe: ReflectionProbeParams = ReflectionProbeParams(),
        physics: BuildStudioPhysicsProperties = BuildStudioPhysicsProperties(),
        physicalMaterial: BuildStudioPhysicalMaterial = .wood
    ) {
        self.animatedMesh = animatedMesh
        self.flexibleEnabled = flexibleEnabled
        self.flexible = flexible.clamped()
        self.lightEnabled = lightEnabled
        self.light = Self.clampLight(light)
        self.lightImage = Self.clampLightImage(lightImage)
        self.reflectionProbeEnabled = reflectionProbeEnabled
        self.reflectionProbe = reflectionProbe.clamped()
        self.physics = physics.clamped()
        self.physicalMaterial = physicalMaterial
    }

    func clamped() -> BuildStudioFeaturesDraft {
        BuildStudioFeaturesDraft(
            animatedMesh: animatedMesh,
            flexibleEnabled: flexibleEnabled,
            flexible: flexible,
            lightEnabled: lightEnabled,
            light: light,
            lightImage: lightImage,
            reflectionProbeEnabled: reflectionProbeEnabled,
            reflectionProbe: reflectionProbe,
            physics: physics,
            physicalMaterial: physicalMaterial
        )
    }

    /// 4-byte little-endian `PARAMS_EXTENDED_MESH` (`0x70`) flags payload.
    func encodedAnimatedMeshBytes() -> [UInt8] {
        let flags: UInt32 = animatedMesh ? 0x0000_0001 : 0
        return [
            UInt8(flags & 0xFF),
            UInt8((flags >> 8) & 0xFF),
            UInt8((flags >> 16) & 0xFF),
            UInt8((flags >> 24) & 0xFF),
        ]
    }

    /// 16-byte little-endian `PARAMS_FLEXIBLE` (`0x10`) payload.
    func encodedFlexibleBytes() -> [UInt8] {
        flexible.clamped().encode()
    }

    /// 16-byte little-endian `PARAMS_LIGHT` (`0x20`) payload.
    func encodedLightBytes() -> [UInt8] {
        Array(Self.clampLight(light).encode())
    }

    /// 28-byte little-endian `PARAMS_LIGHT_IMAGE` (`0x40`) payload.
    func encodedLightImageBytes() -> [UInt8] {
        Array(Self.clampLightImage(lightImage).encode())
    }

    /// 9-byte little-endian `PARAMS_REFLECTION_PROBE` (`0x90`) payload.
    func encodedReflectionProbeBytes() -> [UInt8] {
        reflectionProbe.clamped().encode()
    }

    static func clampLight(_ value: LightParams) -> LightParams {
        func clampDouble(_ v: Double, min lo: Double, max hi: Double, fallback: Double) -> Double {
            guard v.isFinite else { return fallback }
            return min(max(v, lo), hi)
        }
        return LightParams(
            colorR: clampDouble(value.colorR, min: 0.0, max: 1.0, fallback: 1.0),
            colorG: clampDouble(value.colorG, min: 0.0, max: 1.0, fallback: 1.0),
            colorB: clampDouble(value.colorB, min: 0.0, max: 1.0, fallback: 1.0),
            intensity: clampDouble(value.intensity, min: 0.0, max: 1.0, fallback: 1.0),
            radius: clampDouble(value.radius, min: lightMinRadius, max: lightMaxRadius, fallback: lightDefaultRadius),
            falloff: clampDouble(value.falloff, min: lightMinFalloff, max: lightMaxFalloff, fallback: lightDefaultFalloff),
            cutoff: clampDouble(value.cutoff, min: lightMinCutoff, max: lightMaxCutoff, fallback: lightDefaultCutoff)
        )
    }

    static func clampLightImage(_ value: LightImageParams) -> LightImageParams {
        func clampDouble(_ v: Double, min lo: Double, max hi: Double, fallback: Double) -> Double {
            guard v.isFinite else { return fallback }
            return min(max(v, lo), hi)
        }
        return LightImageParams(
            texture: value.texture,
            fov: clampDouble(value.fov, min: minLightImageFov, max: maxLightImageFov, fallback: .pi / 2),
            focus: clampDouble(value.focus, min: minLightImageFocus, max: maxLightImageFocus, fallback: 0.0),
            ambiance: clampDouble(value.ambiance, min: minLightImageAmbiance, max: maxLightImageAmbiance, fallback: 0.0)
        )
    }
}

/// Standard Second Life building block types with their `pathCurve` and low-nibble `profileCurve`.
enum BuildStudioPrimType: String, CaseIterable, Identifiable, Equatable, Sendable {
    case box
    case cylinder
    case prism
    case sphere
    case torus
    case tube
    case ring

    var id: String { rawValue }

    var label: String {
        switch self {
        case .box: return "Box"
        case .cylinder: return "Cylinder"
        case .prism: return "Prism"
        case .sphere: return "Sphere"
        case .torus: return "Torus"
        case .tube: return "Tube"
        case .ring: return "Ring"
        }
    }

    /// Second Life `PathCurve` byte (`0x10` = Line, `0x20` = Circle).
    var pathCurve: Int {
        switch self {
        case .box, .cylinder, .prism: return 0x10
        case .sphere, .torus, .tube, .ring: return 0x20
        }
    }

    /// Low nibble of Second Life `ProfileCurve` (`0` = Circle, `1` = Square, `3` = Equal Triangle, `5` = Half Circle).
    var profileShape: Int {
        switch self {
        case .box, .tube: return 1
        case .cylinder, .torus: return 0
        case .prism, .ring: return 3
        case .sphere: return 5
        }
    }

    /// True for circular-path prims whose `pathScaleX`/`pathScaleY` encode Hole Size (Torus, Tube, Ring).
    var usesCircularPathHoleSize: Bool {
        switch self {
        case .torus, .tube, .ring: return true
        case .box, .cylinder, .prism, .sphere: return false
        }
    }

    /// True for linear-path prims where `profileBegin`/`profileEnd` is Path Cut and `pathBegin`/`pathEnd` is Slice.
    var isLinearPath: Bool {
        pathCurve == 0x10
    }

    /// Matches standard `(pathCurve, profileCurve & 0x0F)` combinations; returns `nil` for unknown or custom curves.
    init?(pathCurve: Int, profileCurve: Int) {
        switch (pathCurve & 0xFF, profileCurve & 0x0F) {
        case (0x10, 1): self = .box
        case (0x10, 0): self = .cylinder
        case (0x10, 3): self = .prism
        case (0x20, 5): self = .sphere
        case (0x20, 0): self = .torus
        case (0x20, 1): self = .tube
        case (0x20, 3): self = .ring
        default: return nil
        }
    }
}

/// High-nibble hollow shape options for Second Life `ProfileCurve` (`0x00`..`0x30`).
enum BuildStudioHollowShape: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case defaultShape = 0x00
    case circle = 0x10
    case square = 0x20
    case triangle = 0x30

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .defaultShape: return "Default"
        case .circle: return "Circle"
        case .square: return "Square"
        case .triangle: return "Triangle"
        }
    }

    init(profileCurve: Int) {
        switch profileCurve & 0xF0 {
        case 0x10: self = .circle
        case 0x20: self = .square
        case 0x30: self = .triangle
        default: self = .defaultShape
        }
    }
}

/// Editable prim shape parameters matching Firestorm Object/Shape controls with SL clamping & wire encoding.
struct BuildStudioPrimShapeDraft: Equatable, Sendable {
    static let defaultCircularHoleSizeX: Float = 1.0
    static let defaultCircularHoleSizeY: Float = 0.25

    var pathCurve: Int
    var profileCurve: Int
    var pathBegin: Float
    var pathEnd: Float
    var profileHollow: Float
    var twistBeginDegrees: Float
    var twistEndDegrees: Float
    var taperX: Float
    var taperY: Float
    var shearX: Float
    var shearY: Float
    var revolutions: Float
    var skew: Float
    var radiusOffset: Float
    var profileBegin: Float
    var profileEnd: Float
    var holeSizeX: Float
    var holeSizeY: Float

    init(
        pathCurve: Int = 0x10,
        profileCurve: Int = 1,
        pathBegin: Float = 0.0,
        pathEnd: Float = 1.0,
        profileHollow: Float = 0.0,
        twistBeginDegrees: Float = 0.0,
        twistEndDegrees: Float = 0.0,
        taperX: Float = 0.0,
        taperY: Float = 0.0,
        shearX: Float = 0.0,
        shearY: Float = 0.0,
        revolutions: Float = 1.0,
        skew: Float = 0.0,
        radiusOffset: Float = 0.0,
        profileBegin: Float = 0.0,
        profileEnd: Float = 1.0,
        holeSizeX: Float = BuildStudioPrimShapeDraft.defaultCircularHoleSizeX,
        holeSizeY: Float = BuildStudioPrimShapeDraft.defaultCircularHoleSizeY
    ) {
        self.pathCurve = pathCurve
        self.profileCurve = profileCurve
        let clampedBegin = Self.clamp(pathBegin, min: 0.0, max: 0.98)
        let clampedEnd = Self.clamp(pathEnd, min: clampedBegin + 0.02, max: 1.0)
        self.pathBegin = clampedBegin
        self.pathEnd = clampedEnd
        self.profileHollow = Self.clamp(profileHollow, min: 0.0, max: 0.95)
        self.twistBeginDegrees = Self.clamp(twistBeginDegrees, min: -180.0, max: 180.0)
        self.twistEndDegrees = Self.clamp(twistEndDegrees, min: -180.0, max: 180.0)
        self.taperX = Self.clamp(taperX, min: -1.0, max: 1.0)
        self.taperY = Self.clamp(taperY, min: -1.0, max: 1.0)
        self.shearX = Self.clamp(shearX, min: -0.5, max: 0.5)
        self.shearY = Self.clamp(shearY, min: -0.5, max: 0.5)
        self.revolutions = Self.clamp(revolutions, min: 1.0, max: 4.0)
        self.skew = Self.clamp(skew, min: -0.95, max: 0.95)
        self.radiusOffset = Self.clamp(radiusOffset, min: -1.0, max: 1.0)
        let pBegin = Self.clamp(profileBegin, min: 0.0, max: 0.98)
        let pEnd = Self.clamp(profileEnd, min: pBegin + 0.02, max: 1.0)
        self.profileBegin = pBegin
        self.profileEnd = pEnd
        self.holeSizeX = Self.clamp(holeSizeX, min: 0.05, max: 1.0)
        self.holeSizeY = Self.clamp(holeSizeY, min: 0.05, max: 0.50)
    }

    init(from primParams: PrimParams) {
        self.init(
            pathCurve: primParams.pathCurve,
            profileCurve: primParams.profileCurve,
            pathBegin: primParams.pathBegin,
            pathEnd: primParams.pathEnd,
            profileHollow: primParams.profileHollow,
            twistBeginDegrees: primParams.twistBegin * 180.0,
            twistEndDegrees: primParams.twist * 180.0,
            taperX: primParams.taperX,
            taperY: primParams.taperY,
            shearX: primParams.shearX,
            shearY: primParams.shearY,
            revolutions: primParams.revolutions,
            skew: primParams.skew,
            radiusOffset: primParams.radiusOffset,
            profileBegin: primParams.profileBegin,
            profileEnd: primParams.profileEnd,
            holeSizeX: primParams.pathScaleX,
            holeSizeY: primParams.pathScaleY
        )
    }

    /// Resolved standard prim type, or `nil` for unknown/custom curves (preserved until user picks a new type).
    var primType: BuildStudioPrimType? {
        BuildStudioPrimType(pathCurve: pathCurve, profileCurve: profileCurve)
    }

    /// Resolved hollow shape from the high nibble of `profileCurve`.
    var hollowShape: BuildStudioHollowShape {
        BuildStudioHollowShape(profileCurve: profileCurve)
    }

    /// True when `pathScaleX`/`pathScaleY` encode circular-path Hole Size (Torus, Tube, Ring, or non-sphere Circle2).
    var usesCircularPathHoleSize: Bool {
        if let primType {
            return primType.usesCircularPathHoleSize
        }
        let curve = pathCurve & 0xF0
        let profileShape = profileCurve & 0x0F
        return (curve == 0x20 || curve == 0x30) && profileShape != 5
    }

    /// True for linear-path prims (Box, Cylinder, Prism) where Path Cut is profile cut and Slice is path cut.
    var usesLinearSliceSemantics: Bool {
        primType?.isLinearPath ?? false
    }

    var supportsTaper: Bool {
        primType != .sphere
    }

    var supportsTopShear: Bool {
        primType != .sphere
    }

    var supportsHoleSize: Bool {
        usesCircularPathHoleSize
    }

    var supportsRevolutions: Bool {
        if let primType {
            return primType.usesCircularPathHoleSize
        }
        return true
    }

    var supportsRadiusOffset: Bool {
        if let primType {
            return primType.usesCircularPathHoleSize
        }
        return true
    }

    var supportsSkew: Bool {
        if let primType {
            return primType.usesCircularPathHoleSize
        }
        return true
    }

    var secondaryCutBeginTitle: String {
        switch primType {
        case .box, .cylinder, .prism: return "Slice Begin"
        case .sphere: return "Dimple Begin"
        case .torus, .tube, .ring, .none: return "Profile Cut Begin"
        }
    }

    var secondaryCutEndTitle: String {
        switch primType {
        case .box, .cylinder, .prism: return "Slice End"
        case .sphere: return "Dimple End"
        case .torus, .tube, .ring, .none: return "Profile Cut End"
        }
    }

    /// Switches to a standard prim type while preserving the hollow shape high nibble.
    /// Applies default circular hole sizes (`1.0`, `0.25`) when transitioning from a non-hole-size prim to Torus, Tube, or Ring.
    mutating func applyPrimType(_ newType: BuildStudioPrimType) {
        let wasCircularHoleSize = usesCircularPathHoleSize
        pathCurve = newType.pathCurve
        profileCurve = (profileCurve & 0xF0) | (newType.profileShape & 0x0F)
        if !wasCircularHoleSize && newType.usesCircularPathHoleSize {
            holeSizeX = Self.defaultCircularHoleSizeX
            holeSizeY = Self.defaultCircularHoleSizeY
        }
    }

    /// Updates the hollow shape high nibble of `profileCurve` while preserving the prim profile low nibble.
    mutating func applyHollowShape(_ newShape: BuildStudioHollowShape) {
        profileCurve = (profileCurve & 0x0F) | (newShape.rawValue & 0xF0)
    }

    func clamped() -> BuildStudioPrimShapeDraft {
        BuildStudioPrimShapeDraft(
            pathCurve: pathCurve,
            profileCurve: profileCurve,
            pathBegin: pathBegin,
            pathEnd: pathEnd,
            profileHollow: profileHollow,
            twistBeginDegrees: twistBeginDegrees,
            twistEndDegrees: twistEndDegrees,
            taperX: taperX,
            taperY: taperY,
            shearX: shearX,
            shearY: shearY,
            revolutions: revolutions,
            skew: skew,
            radiusOffset: radiusOffset,
            profileBegin: profileBegin,
            profileEnd: profileEnd,
            holeSizeX: holeSizeX,
            holeSizeY: holeSizeY
        )
    }

    /// Converts the clamped draft into SL `ObjectShape` (Low 98) integer wire fields.
    var wireFields: WireFields {
        let c = clamped()
        let pathScaleX: Int
        let pathScaleY: Int
        if c.usesCircularPathHoleSize {
            pathScaleX = Int(round(c.holeSizeX * 100.0))
            pathScaleY = Int(round(c.holeSizeY * 100.0))
        } else {
            pathScaleX = Int(round((1.0 - c.taperX) * 100.0))
            pathScaleY = Int(round((1.0 - c.taperY) * 100.0))
        }
        return WireFields(
            pathCurve: c.pathCurve & 0xFF,
            profileCurve: c.profileCurve & 0xFF,
            pathBegin: Int(round(c.pathBegin * 50000.0)),
            pathEnd: Int(round((1.0 - c.pathEnd) * 50000.0)),
            pathScaleX: Swift.min(Swift.max(pathScaleX, 0), 200),
            pathScaleY: Swift.min(Swift.max(pathScaleY, 0), 200),
            pathShearX: Int(round(c.shearX * 100.0)) & 0xFF,
            pathShearY: Int(round(c.shearY * 100.0)) & 0xFF,
            pathTwist: Int(round(c.twistEndDegrees / 1.8)) & 0xFF,
            pathTwistBegin: Int(round(c.twistBeginDegrees / 1.8)) & 0xFF,
            pathRadiusOffset: Int(round(c.radiusOffset * 100.0)) & 0xFF,
            pathTaperX: Int(round(c.taperX * 100.0)) & 0xFF,
            pathTaperY: Int(round(c.taperY * 100.0)) & 0xFF,
            pathRevolutions: Swift.min(Swift.max(Int(round((c.revolutions - 1.0) / 0.015)), 0), 200),
            pathSkew: Int(round(c.skew * 100.0)) & 0xFF,
            profileBegin: Int(round(c.profileBegin * 50000.0)),
            profileEnd: Int(round((1.0 - c.profileEnd) * 50000.0)),
            profileHollow: Int(round(c.profileHollow * 50000.0))
        )
    }

    struct WireFields: Equatable, Sendable {
        let pathCurve: Int
        let profileCurve: Int
        let pathBegin: Int
        let pathEnd: Int
        let pathScaleX: Int
        let pathScaleY: Int
        let pathShearX: Int
        let pathShearY: Int
        let pathTwist: Int
        let pathTwistBegin: Int
        let pathRadiusOffset: Int
        let pathTaperX: Int
        let pathTaperY: Int
        let pathRevolutions: Int
        let pathSkew: Int
        let profileBegin: Int
        let profileEnd: Int
        let profileHollow: Int
    }

    private static func clamp(_ v: Float, min lo: Float, max hi: Float) -> Float {
        guard v.isFinite else { return lo }
        return Swift.min(Swift.max(v, lo), hi)
    }
}

/// Destination mode for `DeRezObject` (Low 291).
enum BuildStudioDeRezAction: Int, Equatable, Sendable {
    /// Take Copy (`DE_REZ_DESTINATION_TAKE_COPY = 1`): leaves the in-world object intact.
    case takeCopy = 1
    /// Take (`DE_REZ_DESTINATION_TO_INVENTORY = 4`): moves object into Objects inventory folder.
    case take = 4

    var label: String {
        switch self {
        case .take: return "Take"
        case .takeCopy: return "Take Copy"
        }
    }
}

/// Grid-level policy governing `.oxp` backup export permissions, matching
/// Firestorm `FSExportPermsCheck` Second Life vs. OpenSimulator rules.
enum OxpExportPolicyMode: Equatable, Sendable {
    /// Strict Second Life rules: current agent must be both creator and owner with full permissions.
    case secondLife
    /// OpenSimulator grid advertising `export-supported = true`: honors `PERM_EXPORT` (`1 << 11`)
    /// on `everyoneMask` in addition to creator-owned full-permission objects.
    case openSimExportFlag
    /// OpenSimulator grid without `export-supported`: requires creator + owner + full permissions.
    case openSimLegacy
}

/// Specific reason an object or texture cannot be exported to an `.oxp` backup archive.
enum OxpExportDenialReason: Equatable, Sendable {
    case meshExportBlocked
    case notOwner
    case notCreator
    case missingExportPermission
    case missingFullPermissions
    case missingCreatorMetadata
    case blockedAsset(assetId: UUID)

    var message: String {
        switch self {
        case .meshExportBlocked:
            return "Mesh prims cannot be exported to .oxp backup archives."
        case .notOwner:
            return "Only the object owner can export this prim to .oxp."
        case .notCreator:
            return "You must be the creator of this prim to export it to .oxp."
        case .missingExportPermission:
            return "Export permission (OpenSim PERM_EXPORT) is not enabled on this prim."
        case .missingFullPermissions:
            return "Full permissions (Modify, Copy, Transfer) are required to export this prim."
        case .missingCreatorMetadata:
            return "Creator metadata is unavailable; cannot verify export rights."
        case .blockedAsset(let assetId):
            return "Texture \(assetId.uuidString.lowercased()) cannot be exported and will be skipped."
        }
    }
}

/// Parcel and object permission gates for Build Studio actions.
struct BuildStudioPermissions: Equatable, Sendable {
    var parcelAllowsBuild: Bool = true
    var canModify: Bool = true
    var canCopy: Bool = true
    var canTransfer: Bool = true
    var isLocked: Bool = false
    var isOwner: Bool = true
    var ownerMask: Int64 = BuildStudioPermissionMask.all
    var creatorId: UUID?
    var ownerId: UUID?
    var everyoneMask: Int64 = 0
    var baseMask: Int64 = BuildStudioPermissionMask.all
    var isMesh: Bool = false

    func createDenialStatus() -> BuildStudioStatus? {
        guard parcelAllowsBuild else {
            return BuildStudioStatus(
                message: "Building is disabled on this parcel.",
                isError: true
            )
        }
        return nil
    }

    func modifyDenialStatus() -> BuildStudioStatus? {
        if isLocked {
            return BuildStudioStatus(
                message: "Object is locked. Unlock it in the Object tab before editing.",
                isError: true
            )
        }
        guard canModify else {
            return BuildStudioStatus(
                message: "You do not have modify permission on this object.",
                isError: true
            )
        }
        return nil
    }

    func generalEditDenialStatus() -> BuildStudioStatus? {
        guard isOwner else {
            return BuildStudioStatus(
                message: "Only the object owner can edit General properties, permissions, or sale settings.",
                isError: true
            )
        }
        return modifyDenialStatus()
    }

    func copyDenialStatus() -> BuildStudioStatus? {
        guard canCopy else {
            return BuildStudioStatus(
                message: "You do not have copy permission on this object.",
                isError: true
            )
        }
        return nil
    }

    func takeDenialStatus(action: BuildStudioDeRezAction) -> BuildStudioStatus? {
        switch action {
        case .take:
            guard isOwner else {
                return BuildStudioStatus(
                    message: "Only the object owner can take this object into inventory.",
                    isError: true
                )
            }
            return nil
        case .takeCopy:
            if !isOwner {
                return BuildStudioStatus(
                    message: "Only the object owner can take a copy into inventory.",
                    isError: true
                )
            }
            return copyDenialStatus()
        }
    }

    /// Evaluates `.oxp` export eligibility modeled on Firestorm `FSExportPermsCheck::canExportNode`.
    /// Returns `nil` when export is permitted, or an actionable denial reason when blocked.
    func oxpExportDenialReason(
        selfId: UUID?,
        policyMode: OxpExportPolicyMode = .secondLife
    ) -> OxpExportDenialReason? {
        if isMesh {
            return .meshExportBlocked
        }
        guard let selfId, selfId != LlsdXmlCodec.nilUuid else {
            return .missingCreatorMetadata
        }
        let effectiveIsOwner = isOwner && (ownerId == nil || ownerId == selfId)
        guard effectiveIsOwner else {
            return .notOwner
        }
        let fullPermMask = BuildStudioPermissionMask.modify
            | BuildStudioPermissionMask.copy
            | BuildStudioPermissionMask.transfer
        let hasFullPerms = canModify && canCopy && canTransfer
            && (ownerMask & fullPermMask) == fullPermMask

        let exportBit = Int64(ObjectPermissionWirePolicy.permExport)
        let hasOpenSimExportFlag = (everyoneMask & exportBit) != 0 && (baseMask & exportBit) != 0

        switch policyMode {
        case .openSimExportFlag:
            if hasOpenSimExportFlag {
                return nil
            }
            guard let creatorId, creatorId != LlsdXmlCodec.nilUuid else {
                return .missingCreatorMetadata
            }
            if creatorId != selfId {
                return .missingExportPermission
            }
            guard hasFullPerms else {
                return .missingFullPermissions
            }
            return nil
        case .secondLife, .openSimLegacy:
            guard let creatorId, creatorId != LlsdXmlCodec.nilUuid else {
                return .missingCreatorMetadata
            }
            guard creatorId == selfId else {
                return .notCreator
            }
            guard hasFullPerms else {
                return .missingFullPermissions
            }
            return nil
        }
    }

    func oxpExportDenialStatus(
        selfId: UUID?,
        policyMode: OxpExportPolicyMode = .secondLife
    ) -> BuildStudioStatus? {
        guard let reason = oxpExportDenialReason(selfId: selfId, policyMode: policyMode) else {
            return nil
        }
        return BuildStudioStatus(message: reason.message, isError: true)
    }

    /// Evaluates whether a referenced texture asset may be bundled into an `.oxp` archive
    /// (modeled on Firestorm `FSExportPermsCheck::canExportAsset`).
    static func canExportTextureAsset(
        assetId: UUID,
        selfId: UUID?,
        creatorId: UUID?,
        ownerId: UUID?,
        ownerMask: Int64,
        everyoneMask: Int64,
        baseMask: Int64 = BuildStudioPermissionMask.all,
        policyMode: OxpExportPolicyMode = .secondLife
    ) -> Bool {
        guard CapabilityAssetSentinelPolicy.mayAuditTextureId(assetId) else {
            return false
        }
        // Built-in default/blank/invisible/transparent textures are standard grid assets
        // and do not require private creator ownership verification.
        if CapabilityAssetSentinelPolicy.isSentinelId(assetId) {
            return true
        }
        guard let selfId, selfId != LlsdXmlCodec.nilUuid else {
            return false
        }
        let exportBit = Int64(ObjectPermissionWirePolicy.permExport)
        if policyMode == .openSimExportFlag,
           (everyoneMask & exportBit) != 0,
           (baseMask & exportBit) != 0 {
            return true
        }
        let fullPermMask = BuildStudioPermissionMask.modify
            | BuildStudioPermissionMask.copy
            | BuildStudioPermissionMask.transfer
        guard let creatorId, creatorId == selfId else {
            return false
        }
        if let ownerId, ownerId != selfId {
            return false
        }
        return (ownerMask & fullPermMask) == fullPermMask
    }
}

// MARK: - General Tab Models & Validation

/// Second Life permission bitmask constants (`LLPermissions`).
enum BuildStudioPermissionMask {
    static let transfer: Int64 = 0x0000_2000
    static let modify: Int64 = 0x0000_4000
    static let copy: Int64 = 0x0000_8000
    static let move: Int64 = 0x0008_0000
    static let all: Int64 = 0x7FFF_FFFF
    static let groupShare: Int64 = move | modify | copy
}

/// Target permission field byte for `ObjectPermissions` (Low 105).
enum BuildStudioPermissionField: Int, Equatable, Sendable {
    case base = 0x01
    case owner = 0x02
    case group = 0x04
    case everyone = 0x08
    case nextOwner = 0x10
}

/// Left-click action options for `ObjectClickAction` (Low 95), matching Firestorm General tab.
enum BuildStudioClickAction: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case touch = 0
    case sit = 1
    case buy = 2
    case pay = 3
    case open = 4
    case playMedia = 5
    case openMedia = 6
    case zoom = 7
    case ignore = 8

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .touch: return "Touch"
        case .sit: return "Sit on object"
        case .buy: return "Buy object"
        case .pay: return "Pay object"
        case .open: return "Open"
        case .playMedia: return "Play parcel media"
        case .openMedia: return "Open parcel media"
        case .zoom: return "Zoom"
        case .ignore: return "None"
        }
    }

    static func fromRaw(_ raw: Int) -> BuildStudioClickAction {
        BuildStudioClickAction(rawValue: raw) ?? .touch
    }
}

/// Sale type options for `ObjectSaleInfo` (Low 106), matching Firestorm General tab.
enum BuildStudioSaleType: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case notForSale = 0
    case original = 1
    case copy = 2
    case contents = 3

    var id: Int { rawValue }

    static var forSaleOptions: [BuildStudioSaleType] {
        [.original, .copy, .contents]
    }

    var label: String {
        switch self {
        case .notForSale: return "Not for sale"
        case .original: return "Original"
        case .copy: return "Copy"
        case .contents: return "Contents"
        }
    }

    static func fromRaw(_ raw: Int) -> BuildStudioSaleType {
        BuildStudioSaleType(rawValue: raw) ?? .notForSale
    }
}

/// One atomic `ObjectPermissions` (Low 105) bitmask mutation command.
struct BuildStudioPermissionCommand: Equatable, Sendable {
    let field: BuildStudioPermissionField
    let set: Bool
    let mask: Int64
}

/// Editable General tab draft state matching Firestorm `floater_tools.xml` and `llpanelpermissions.cpp`.
struct BuildStudioGeneralDraft: Equatable, Sendable {
    var name: String
    var descriptionText: String
    var shareWithGroup: Bool
    var everyoneMove: Bool
    var everyoneCopy: Bool
    var nextOwnerModify: Bool
    var nextOwnerCopy: Bool
    var nextOwnerTransfer: Bool
    var forSale: Bool
    var saleType: BuildStudioSaleType
    var salePrice: Int
    var clickAction: BuildStudioClickAction

    init(
        name: String = "",
        descriptionText: String = "",
        shareWithGroup: Bool = false,
        everyoneMove: Bool = false,
        everyoneCopy: Bool = false,
        nextOwnerModify: Bool = false,
        nextOwnerCopy: Bool = true,
        nextOwnerTransfer: Bool = true,
        forSale: Bool = false,
        saleType: BuildStudioSaleType = .copy,
        salePrice: Int = 0,
        clickAction: BuildStudioClickAction = .touch
    ) {
        self.name = name
        self.descriptionText = descriptionText
        self.shareWithGroup = shareWithGroup
        self.everyoneMove = everyoneMove
        self.everyoneCopy = everyoneCopy
        self.nextOwnerModify = nextOwnerModify
        self.nextOwnerCopy = nextOwnerCopy
        self.nextOwnerTransfer = nextOwnerTransfer
        self.forSale = forSale
        self.saleType = saleType == .notForSale ? .copy : saleType
        self.salePrice = max(0, salePrice)
        self.clickAction = clickAction
    }

    init(from metadata: WorldObjectMetadata) {
        let isForSale = metadata.isForSale
        let resolvedSaleType = BuildStudioSaleType.fromRaw(metadata.saleType)
        self.init(
            name: metadata.name,
            descriptionText: metadata.descriptionText,
            shareWithGroup: (metadata.groupMask & BuildStudioPermissionMask.groupShare) != 0,
            everyoneMove: (metadata.everyoneMask & BuildStudioPermissionMask.move) != 0,
            everyoneCopy: (metadata.everyoneMask & BuildStudioPermissionMask.copy) != 0,
            nextOwnerModify: (metadata.nextOwnerMask & BuildStudioPermissionMask.modify) != 0,
            nextOwnerCopy: (metadata.nextOwnerMask & BuildStudioPermissionMask.copy) != 0,
            nextOwnerTransfer: (metadata.nextOwnerMask & BuildStudioPermissionMask.transfer) != 0,
            forSale: isForSale,
            saleType: isForSale ? resolvedSaleType : .copy,
            salePrice: max(0, metadata.salePrice),
            clickAction: BuildStudioClickAction.fromRaw(metadata.clickAction)
        )
    }

    init(from metadata: ObjectSaleMetadata) {
        let isForSale = metadata.isForSale
        let resolvedSaleType = BuildStudioSaleType.fromRaw(metadata.saleType)
        self.init(
            name: metadata.name,
            descriptionText: metadata.description,
            shareWithGroup: (metadata.groupMask & BuildStudioPermissionMask.groupShare) != 0,
            everyoneMove: (metadata.everyoneMask & BuildStudioPermissionMask.move) != 0,
            everyoneCopy: (metadata.everyoneMask & BuildStudioPermissionMask.copy) != 0,
            nextOwnerModify: (metadata.nextOwnerMask & BuildStudioPermissionMask.modify) != 0,
            nextOwnerCopy: (metadata.nextOwnerMask & BuildStudioPermissionMask.copy) != 0,
            nextOwnerTransfer: (metadata.nextOwnerMask & BuildStudioPermissionMask.transfer) != 0,
            forSale: isForSale,
            saleType: isForSale ? resolvedSaleType : .copy,
            salePrice: max(0, metadata.salePrice),
            clickAction: BuildStudioClickAction.fromRaw(metadata.clickAction)
        )
    }
}

/// Validated, wire-clamped General tab write payload ready for UDP dispatch.
struct BuildStudioValidatedGeneralUpdate: Equatable, Sendable {
    let name: String
    let descriptionText: String
    let permissionCommands: [BuildStudioPermissionCommand]
    let saleType: Int
    let salePrice: Int
    let clickAction: Int
}

/// Pure-Swift validator & wire-clamper for Build Studio General tab edits.
enum BuildStudioGeneralValidator {
    static let maxNameBytes = 63
    static let maxDescriptionBytes = 127

    /// Truncates `text` so its UTF-8 encoding does not exceed `maxBytes`, never splitting a scalar.
    static func clampUtf8(_ text: String, maxBytes: Int) -> String {
        guard maxBytes > 0 else { return "" }
        if text.utf8.count <= maxBytes { return text }
        var result = ""
        var byteCount = 0
        for scalar in text.unicodeScalars {
            let scalarBytes = scalar.utf8.count
            if byteCount + scalarBytes > maxBytes {
                break
            }
            result.unicodeScalars.append(scalar)
            byteCount += scalarBytes
        }
        return result
    }

    /// Validates ownership, modify permission, Second Life permission rules, sale price,
    /// and UTF-8 byte limits before dispatching General tab UDP writes.
    static func validate(
        draft: BuildStudioGeneralDraft,
        permissions: BuildStudioPermissions,
        rawSalePriceText: String? = nil
    ) -> Result<BuildStudioValidatedGeneralUpdate, BuildStudioStatus> {
        if let denial = permissions.generalEditDenialStatus() {
            return .failure(denial)
        }

        let resolvedSalePrice: Int
        if let rawSalePriceText {
            let trimmed = rawSalePriceText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                resolvedSalePrice = 0
            } else if let parsed = Int(trimmed) {
                guard parsed >= 0 else {
                    return .failure(BuildStudioStatus(
                        message: "Sale price must be 0 or greater.",
                        isError: true
                    ))
                }
                resolvedSalePrice = parsed
            } else {
                return .failure(BuildStudioStatus(
                    message: "Sale price must be a non-negative whole number.",
                    isError: true
                ))
            }
        } else {
            guard draft.salePrice >= 0 else {
                return .failure(BuildStudioStatus(
                    message: "Sale price must be 0 or greater.",
                    isError: true
                ))
            }
            resolvedSalePrice = draft.salePrice
        }

        if !draft.nextOwnerCopy && !draft.nextOwnerTransfer {
            return .failure(BuildStudioStatus(
                message: "Next owner must have at least Copy or Transfer permission.",
                isError: true
            ))
        }

        let ownerMask = permissions.ownerMask
        if ownerMask != 0 {
            if draft.nextOwnerModify && (ownerMask & BuildStudioPermissionMask.modify) == 0 {
                return .failure(BuildStudioStatus(
                    message: "Cannot grant Next Owner Modify without Owner Modify permission.",
                    isError: true
                ))
            }
            if draft.nextOwnerCopy && (ownerMask & BuildStudioPermissionMask.copy) == 0 {
                return .failure(BuildStudioStatus(
                    message: "Cannot grant Next Owner Copy without Owner Copy permission.",
                    isError: true
                ))
            }
            if draft.nextOwnerTransfer && (ownerMask & BuildStudioPermissionMask.transfer) == 0 {
                return .failure(BuildStudioStatus(
                    message: "Cannot grant Next Owner Transfer without Owner Transfer permission.",
                    isError: true
                ))
            }
            if draft.everyoneCopy && (ownerMask & BuildStudioPermissionMask.copy) == 0 {
                return .failure(BuildStudioStatus(
                    message: "Cannot allow Everyone Copy without Owner Copy permission.",
                    isError: true
                ))
            }
        }

        var commands: [BuildStudioPermissionCommand] = []

        // Group sharing: toggle PERM_MOVE | PERM_MODIFY | PERM_COPY on PERM_GROUP.
        let groupAllowed = ownerMask == 0
            ? BuildStudioPermissionMask.groupShare
            : (BuildStudioPermissionMask.groupShare & (ownerMask | BuildStudioPermissionMask.move))
        if draft.shareWithGroup {
            if groupAllowed != 0 {
                commands.append(BuildStudioPermissionCommand(field: .group, set: true, mask: groupAllowed))
            }
        } else {
            commands.append(BuildStudioPermissionCommand(field: .group, set: false, mask: BuildStudioPermissionMask.groupShare))
        }

        // Everyone permissions: Move and Copy.
        var everyoneSet: Int64 = 0
        var everyoneClear: Int64 = 0
        if draft.everyoneMove {
            everyoneSet |= BuildStudioPermissionMask.move
        } else {
            everyoneClear |= BuildStudioPermissionMask.move
        }
        if draft.everyoneCopy {
            everyoneSet |= BuildStudioPermissionMask.copy
        } else {
            everyoneClear |= BuildStudioPermissionMask.copy
        }
        if everyoneSet != 0 {
            commands.append(BuildStudioPermissionCommand(field: .everyone, set: true, mask: everyoneSet))
        }
        if everyoneClear != 0 {
            commands.append(BuildStudioPermissionCommand(field: .everyone, set: false, mask: everyoneClear))
        }

        // Next-owner permissions: Modify, Copy, Transfer.
        var nextSet: Int64 = 0
        var nextClear: Int64 = 0
        if draft.nextOwnerModify {
            nextSet |= BuildStudioPermissionMask.modify
        } else {
            nextClear |= BuildStudioPermissionMask.modify
        }
        if draft.nextOwnerCopy {
            nextSet |= BuildStudioPermissionMask.copy
        } else {
            nextClear |= BuildStudioPermissionMask.copy
        }
        if draft.nextOwnerTransfer {
            nextSet |= BuildStudioPermissionMask.transfer
        } else {
            nextClear |= BuildStudioPermissionMask.transfer
        }
        if nextSet != 0 {
            commands.append(BuildStudioPermissionCommand(field: .nextOwner, set: true, mask: nextSet))
        }
        if nextClear != 0 {
            commands.append(BuildStudioPermissionCommand(field: .nextOwner, set: false, mask: nextClear))
        }

        let effectiveSaleType = draft.forSale
            ? (draft.saleType == .notForSale ? BuildStudioSaleType.copy.rawValue : draft.saleType.rawValue)
            : BuildStudioSaleType.notForSale.rawValue
        let effectiveSalePrice = draft.forSale ? resolvedSalePrice : 0

        return .success(BuildStudioValidatedGeneralUpdate(
            name: clampUtf8(draft.name, maxBytes: maxNameBytes),
            descriptionText: clampUtf8(draft.descriptionText, maxBytes: maxDescriptionBytes),
            permissionCommands: commands,
            saleType: effectiveSaleType,
            salePrice: effectiveSalePrice,
            clickAction: draft.clickAction.rawValue
        ))
    }
}

/// Pure-Swift RGBA tint & transparency value for Legacy prim face appearance editing.
struct BuildStudioLegacyFaceColor: Equatable, Sendable {
    var red: Float
    var green: Float
    var blue: Float
    var alpha: Float

    init(red: Float = 1.0, green: Float = 1.0, blue: Float = 1.0, alpha: Float = 1.0) {
        self.red = Self.clampUnit(red)
        self.green = Self.clampUnit(green)
        self.blue = Self.clampUnit(blue)
        self.alpha = Self.clampUnit(alpha)
    }

    init(rgba: [Float]) {
        self.init(
            red: rgba.count > 0 ? rgba[0] : 1.0,
            green: rgba.count > 1 ? rgba[1] : 1.0,
            blue: rgba.count > 2 ? rgba[2] : 1.0,
            alpha: rgba.count > 3 ? rgba[3] : 1.0
        )
    }

    /// Four-channel `[R, G, B, A]` float array suitable for `FaceAppearance.color` and `TextureEntry.encodeColor`.
    var rgbaArray: [Float] {
        [red, green, blue, alpha]
    }

    /// Transparency percentage matching Firestorm's `ColorTrans` slider (`0%` = opaque, `100%` = fully transparent).
    var transparencyPercent: Float {
        get { (1.0 - alpha) * 100.0 }
        set {
            let clamped = newValue.isFinite ? min(max(newValue, 0.0), 100.0) : 0.0
            alpha = Self.clampUnit(1.0 - (clamped / 100.0))
        }
    }

    private static func clampUnit(_ value: Float) -> Float {
        guard value.isFinite else { return 1.0 }
        return min(max(value, 0.0), 1.0)
    }
}

/// Second Life legacy texture coordinate generation mode (`TextureEntry` media byte bits 1–2, `0x06`).
enum BuildStudioTexGenMode: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case `default` = 0
    case planar = 1

    static let maxWireValue = 0x03

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .default: return "Default"
        case .planar: return "Planar"
        }
    }

    static func clampWire(_ raw: Int) -> Int {
        min(max(raw, 0), maxWireValue)
    }

    static func fromWire(_ raw: Int) -> BuildStudioTexGenMode {
        BuildStudioTexGenMode(rawValue: clampWire(raw)) ?? .default
    }
}

/// Second Life legacy face shininess level (`TextureEntry` material byte top 2 bits, `0xC0`).
enum BuildStudioLegacyShiny: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case none = 0
    case low = 1
    case medium = 2
    case high = 3

    static let maxWireValue = 0x03

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .none: return "None"
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }

    static func clampWire(_ raw: Int) -> Int {
        min(max(raw, 0), maxWireValue)
    }

    static func fromWire(_ raw: Int) -> BuildStudioLegacyShiny {
        BuildStudioLegacyShiny(rawValue: clampWire(raw)) ?? .none
    }
}

/// Second Life legacy face bumpiness presets (`TextureEntry` material byte low 5 bits, `0x1F`).
enum BuildStudioLegacyBump: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case none = 0
    case brightness = 1
    case darkness = 2
    case woodgrain = 3
    case bark = 4
    case bricks = 5
    case checker = 6
    case concrete = 7
    case crustytile = 8
    case cutstone = 9
    case discs = 10
    case gravel = 11
    case petridish = 12
    case siding = 13
    case stonetile = 14
    case stucco = 15
    case suction = 16
    case weave = 17

    static let maxWireValue = 0x1F

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .none: return "None"
        case .brightness: return "Brightness"
        case .darkness: return "Darkness"
        case .woodgrain: return "Woodgrain"
        case .bark: return "Bark"
        case .bricks: return "Bricks"
        case .checker: return "Checker"
        case .concrete: return "Concrete"
        case .crustytile: return "Crustytile"
        case .cutstone: return "Cutstone"
        case .discs: return "Discs"
        case .gravel: return "Gravel"
        case .petridish: return "Petridish"
        case .siding: return "Siding"
        case .stonetile: return "Stonetile"
        case .stucco: return "Stucco"
        case .suction: return "Suction"
        case .weave: return "Weave"
        }
    }

    static func clampWire(_ raw: Int) -> Int {
        min(max(raw, 0), maxWireValue)
    }

    static func fromWire(_ raw: Int) -> BuildStudioLegacyBump {
        BuildStudioLegacyBump(rawValue: clampWire(raw)) ?? .none
    }
}

/// Clipboard snapshot of editable Legacy Texture face parameters for cross-face and cross-prim paste.
struct BuildStudioLegacyTextureClipboard: Equatable, Sendable {
    let textureId: UUID
    let color: BuildStudioLegacyFaceColor
    let repeatU: Float
    let repeatV: Float
    let offsetU: Float
    let offsetV: Float
    let rotationDegrees: Float
    let glow: Float
    let fullbright: Bool
    let bump: Int
    let shiny: Int
    let texGen: Int

    init(
        textureId: UUID,
        color: BuildStudioLegacyFaceColor = BuildStudioLegacyFaceColor(),
        repeatU: Float = 1.0,
        repeatV: Float = 1.0,
        offsetU: Float = 0.0,
        offsetV: Float = 0.0,
        rotationDegrees: Float = 0.0,
        glow: Float = 0.0,
        fullbright: Bool = false,
        bump: Int = 0,
        shiny: Int = 0,
        texGen: Int = 0
    ) {
        self.textureId = textureId
        self.color = color
        self.repeatU = repeatU.isFinite ? repeatU : 1.0
        self.repeatV = repeatV.isFinite ? repeatV : 1.0
        self.offsetU = Self.clamp(offsetU, min: -1.0, max: 1.0, fallback: 0.0)
        self.offsetV = Self.clamp(offsetV, min: -1.0, max: 1.0, fallback: 0.0)
        self.rotationDegrees = Self.normalizeDegrees(rotationDegrees)
        self.glow = Self.clamp(glow, min: 0.0, max: 1.0, fallback: 0.0)
        self.fullbright = fullbright
        self.bump = BuildStudioLegacyBump.clampWire(bump)
        self.shiny = BuildStudioLegacyShiny.clampWire(shiny)
        self.texGen = BuildStudioTexGenMode.clampWire(texGen)
    }

    init(face: FaceAppearance) {
        self.init(
            textureId: face.textureId,
            color: BuildStudioLegacyFaceColor(rgba: face.color),
            repeatU: face.repeatU,
            repeatV: face.repeatV,
            offsetU: face.offsetU,
            offsetV: face.offsetV,
            rotationDegrees: BuildStudioTextureLogic.radiansToDegrees(face.rotation),
            glow: face.glow,
            fullbright: face.fullbright,
            bump: face.bump,
            shiny: face.shiny,
            texGen: face.texGen
        )
    }

    /// Produces a `FaceAppearance` with clipboard parameters while preserving `currentFace.hasMedia`.
    func applying(to currentFace: FaceAppearance) -> FaceAppearance {
        FaceAppearance(
            textureId: textureId,
            color: color.rgbaArray,
            repeatU: repeatU,
            repeatV: repeatV,
            glow: glow,
            offsetU: offsetU,
            offsetV: offsetV,
            rotation: BuildStudioTextureLogic.degreesToRadians(rotationDegrees),
            fullbright: fullbright,
            bump: bump,
            shiny: shiny,
            hasMedia: currentFace.hasMedia,
            texGen: texGen
        )
    }

    private static func clamp(_ value: Float, min lo: Float, max hi: Float, fallback: Float) -> Float {
        guard value.isFinite else { return fallback }
        return Swift.min(Swift.max(value, lo), hi)
    }

    private static func normalizeDegrees(_ degrees: Float) -> Float {
        guard degrees.isFinite else { return 0.0 }
        let rem = degrees.truncatingRemainder(dividingBy: 360.0)
        return rem < 0 ? rem + 360.0 : rem
    }
}

/// Throttles continuous 3D gizmo drag packets (default 75 ms) and manages optimistic transform rollback.
struct BuildStudioGizmoThrottlePolicy: Equatable, Sendable {
    static let defaultIntervalMs: Int64 = 75

    let intervalMs: Int64
    private(set) var lastDispatchMs: Int64?
    private(set) var baselineTransform: BuildStudioObjectTransform?

    init(intervalMs: Int64 = defaultIntervalMs) {
        self.intervalMs = max(intervalMs, 50)
    }

    mutating func beginDrag(initialTransform: BuildStudioObjectTransform) {
        baselineTransform = initialTransform
        lastDispatchMs = nil
    }

    /// Returns `true` when enough time (`>= intervalMs`) has elapsed to emit another UDP transform packet.
    mutating func shouldDispatch(nowMs: Int64, force: Bool = false) -> Bool {
        if force {
            lastDispatchMs = nowMs
            return true
        }
        guard let last = lastDispatchMs else {
            lastDispatchMs = nowMs
            return true
        }
        if nowMs - last >= intervalMs {
            lastDispatchMs = nowMs
            return true
        }
        return false
    }

    /// Resolves the final transform after a simulator commit attempt: keeps `candidate` on success,
    /// otherwise rolls back to the pre-drag `baselineTransform`.
    mutating func resolveCommit(
        candidate: BuildStudioObjectTransform,
        accepted: Bool
    ) -> BuildStudioObjectTransform {
        let resolved = accepted ? candidate : (baselineTransform ?? candidate)
        if accepted {
            baselineTransform = candidate
        }
        return resolved
    }

    mutating func endDrag() {
        baselineTransform = nil
        lastDispatchMs = nil
    }
}

/// Editing mode in Build Studio's Texture/Material inspector.
enum BuildStudioTextureMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case legacy
    case pbr

    var id: String { rawValue }

    var label: String {
        switch self {
        case .legacy: return "Legacy Texture"
        case .pbr: return "PBR Material"
        }
    }
}

/// The four editable glTF PBR texture slots exposed in Build Studio.
enum PbrTextureSlot: String, CaseIterable, Identifiable, Equatable, Sendable {
    case baseColor
    case normal
    case metallicRoughness
    case emissive

    var id: String { rawValue }

    var label: String {
        switch self {
        case .baseColor: return "Base Color"
        case .normal: return "Normal Map"
        case .metallicRoughness: return "Metallic-Roughness"
        case .emissive: return "Emissive"
        }
    }

    var systemImage: String {
        switch self {
        case .baseColor: return "paintpalette"
        case .normal: return "square.stack.3d.up"
        case .metallicRoughness: return "sparkles"
        case .emissive: return "sun.max"
        }
    }

    var textureSlot: TextureSlot {
        switch self {
        case .baseColor: return .baseColor
        case .normal: return .normal
        case .metallicRoughness: return .metallicRoughness
        case .emissive: return .emissive
        }
    }

    var accessibilityIdentifier: String {
        "build_pbr_slot_\(rawValue)"
    }
}

/// High-level PBR material state on the inspected face.
enum BuildStudioPbrFaceState: Equatable, Sendable {
    case noMaterial
    case baseOnly
    case override

    var label: String {
        switch self {
        case .noMaterial: return "No Material"
        case .baseOnly: return "Base Material"
        case .override: return "PBR Override"
        }
    }
}

/// Immutable snapshot of the PBR material editor state for transactional updates and rollback.
struct BuildStudioPbrEditorState: Equatable, Sendable {
    var baseMaterialId: UUID?
    var metallicFactor: Float
    var roughnessFactor: Float
    var alpha: Float
    var baseColorTextureId: UUID?
    var normalTextureId: UUID?
    var metallicRoughnessTextureId: UUID?
    var emissiveTextureId: UUID?
    var hasOverrides: Bool

    init(
        baseMaterialId: UUID? = nil,
        metallicFactor: Float = 0.0,
        roughnessFactor: Float = 0.5,
        alpha: Float = 1.0,
        baseColorTextureId: UUID? = nil,
        normalTextureId: UUID? = nil,
        metallicRoughnessTextureId: UUID? = nil,
        emissiveTextureId: UUID? = nil,
        hasOverrides: Bool = false
    ) {
        let sanitizedBase = baseMaterialId == BuildStudioAssetPickerPolicy.nilUuid ? nil : baseMaterialId
        self.baseMaterialId = sanitizedBase
        self.metallicFactor = Self.clampUnit(metallicFactor)
        self.roughnessFactor = Self.clampUnit(roughnessFactor)
        self.alpha = Self.clampUnit(alpha)
        self.baseColorTextureId = baseColorTextureId == BuildStudioAssetPickerPolicy.nilUuid ? nil : baseColorTextureId
        self.normalTextureId = normalTextureId == BuildStudioAssetPickerPolicy.nilUuid ? nil : normalTextureId
        self.metallicRoughnessTextureId = metallicRoughnessTextureId == BuildStudioAssetPickerPolicy.nilUuid ? nil : metallicRoughnessTextureId
        self.emissiveTextureId = emissiveTextureId == BuildStudioAssetPickerPolicy.nilUuid ? nil : emissiveTextureId
        self.hasOverrides = sanitizedBase != nil && hasOverrides
    }

    /// True when a valid non-NIL base material is assigned, unlocking PBR override controls.
    var hasBaseMaterial: Bool {
        guard let baseMaterialId else { return false }
        return baseMaterialId != BuildStudioAssetPickerPolicy.nilUuid
    }

    var faceState: BuildStudioPbrFaceState {
        if !hasBaseMaterial { return .noMaterial }
        return hasOverrides ? .override : .baseOnly
    }

    func textureId(for slot: PbrTextureSlot) -> UUID? {
        switch slot {
        case .baseColor: return baseColorTextureId
        case .normal: return normalTextureId
        case .metallicRoughness: return metallicRoughnessTextureId
        case .emissive: return emissiveTextureId
        }
    }

    func updatingTexture(_ assetId: UUID?, for slot: PbrTextureSlot) -> BuildStudioPbrEditorState {
        let sanitized = assetId == BuildStudioAssetPickerPolicy.nilUuid ? nil : assetId
        var copy = self
        switch slot {
        case .baseColor: copy.baseColorTextureId = sanitized
        case .normal: copy.normalTextureId = sanitized
        case .metallicRoughness: copy.metallicRoughnessTextureId = sanitized
        case .emissive: copy.emissiveTextureId = sanitized
        }
        copy.hasOverrides = copy.hasBaseMaterial
        return copy
    }

    private static func clampUnit(_ value: Float) -> Float {
        guard value.isFinite else { return 0.0 }
        return min(max(value, 0.0), 1.0)
    }
}

/// Atomic PBR material edit dispatched through Build Studio's transactional commit pipeline.
enum BuildStudioPbrEdit: Equatable, Sendable {
    case setBaseMaterial(UUID)
    case setMetallic(Float)
    case setRoughness(Float)
    case setAlpha(Float)
    case setTexture(slot: PbrTextureSlot, assetId: UUID?)
    case clearOverrides
}

/// Reason a PBR commit cannot proceed.
enum BuildStudioPbrCommitBlockReason: Equatable, Sendable {
    case noBaseMaterial
    case missingCapability
    case commitInFlight
}

/// Result of preparing a PBR edit before sending a batched simulator request.
enum BuildStudioPbrCommitPlan: Equatable, Sendable {
    case blocked(BuildStudioPbrCommitBlockReason)
    case ready(nextState: BuildStudioPbrEditorState, targetFaces: [Int])
}

/// Outcome of a transactional batched PBR commit.
struct BuildStudioPbrTransactionResult: Equatable {
    let state: BuildStudioPbrEditorState
    let status: BuildStudioStatus
    let committed: Bool
    let targetFaces: [Int]
}

/// Pure-Swift multi-face working state for a Build Studio editing session.
///
/// Accumulates confirmed Legacy `TextureEntry` edits and committed per-face glTF PBR
/// material states/IDs so switching faces or applying sequential edits never reverts
/// to the opening snapshot.
struct BuildStudioWorkingState: Equatable {
    let faceCount: Int
    private(set) var textureEntry: TextureEntry
    private(set) var materialIds: [UUID]
    private(set) var pbrStatesByFace: [Int: BuildStudioPbrEditorState]

    init(
        initialTextureEntry: TextureEntry? = nil,
        initialMaterialIds: [UUID] = [],
        faceCount: Int = BuildStudioTextureLogic.defaultMaxFaces
    ) {
        self.faceCount = max(faceCount, 1)
        self.textureEntry = initialTextureEntry ?? Self.defaultTextureEntry()
        self.materialIds = initialMaterialIds
        self.pbrStatesByFace = [:]
    }

    static func defaultTextureEntry() -> TextureEntry {
        TextureEntry(
            defaultFace: FaceAppearance(
                textureId: TextureEntry.blankId,
                color: [1, 1, 1, 1],
                repeatU: 1,
                repeatV: 1,
                glow: 0,
                offsetU: 0,
                offsetV: 0,
                rotation: 0,
                fullbright: false,
                bump: 0,
                shiny: 0,
                hasMedia: false,
                texGen: 0
            )
        )
    }

    /// Returns the working Legacy `FaceAppearance` for `faceIndex` (`< 0` selects `defaultFace`).
    func legacyFace(for faceIndex: Int) -> FaceAppearance {
        faceIndex < 0 ? textureEntry.defaultFace : textureEntry.face(faceIndex)
    }

    /// Builds the next `TextureEntry` by applying `face` to `faceIndex` on top of the current
    /// working `textureEntry`. Selecting All Faces (`faceIndex < 0`) updates `defaultFace` and
    /// clears prior per-face Legacy overrides; selecting a single face preserves other explicit faces.
    func updatedTextureEntry(for faceIndex: Int, face: FaceAppearance) -> TextureEntry {
        if faceIndex < 0 {
            return TextureEntry(defaultFace: face, faces: [:])
        }
        var faces: [Int: FaceAppearance] = [:]
        for existing in textureEntry.explicitFaces {
            faces[existing] = textureEntry.face(existing)
        }
        faces[faceIndex] = face
        return TextureEntry(defaultFace: textureEntry.defaultFace, faces: faces)
    }

    /// Persists a Legacy `TextureEntry` into working state only when simulator dispatch succeeded.
    mutating func recordLegacyCommit(_ updatedEntry: TextureEntry, dispatched: Bool) {
        guard dispatched else { return }
        textureEntry = updatedEntry
    }

    /// Session 1840: builds the single `ObjectImage` entry
    /// for a local-texture promotion. Every face bound to
    /// the promoted texture on the target prim gets the
    /// server asset id in this one entry (previously only
    /// the sheet's selected face was dispatched and the
    /// other bound faces rebound locally, so the grid kept
    /// their original textures). Each promoted face keeps
    /// its own appearance parameters; only the texture id
    /// changes. An all-faces (`faceIndex < 0`) promotion
    /// swaps the default and every explicit face, matching
    /// the engine's local override. Promotions on other
    /// prims are not folded in here: they dispatch
    /// separately through `otherPrimPromotionEntries`
    /// (s1842), which needs each prim's current entry
    /// from the scene/session and never fabricates one.
    func updatedTextureEntry(
        forPromotions promotions: [LocalTextureFacePromotion],
        targetLocalId: Int64,
        selectedFaceIndex: Int,
        selectedFace: FaceAppearance
    ) -> TextureEntry {
        var defaultFace = textureEntry.defaultFace
        var faces: [Int: FaceAppearance] = [:]
        for existing in textureEntry.explicitFaces {
            faces[existing] = textureEntry.face(existing)
        }
        if selectedFaceIndex < 0 {
            defaultFace = selectedFace
            faces = [:]
        } else {
            faces[selectedFaceIndex] = selectedFace
        }
        return Self.promotedEntry(
            current: TextureEntry(
                defaultFace: defaultFace, faces: faces
            ),
            promotions: promotions,
            targetLocalId: targetLocalId
        )
    }

    /// Session 1842: `current` with every promotion bound
    /// to `targetLocalId` applied -- only the texture id
    /// swaps, each face keeps its appearance parameters.
    /// An all-faces (`faceIndex < 0`) promotion swaps the
    /// default and every explicit face. Shared by the
    /// sheet target's entry above and the other-prim
    /// entries below, so both dispatch the same shape.
    static func promotedEntry(
        current: TextureEntry,
        promotions: [LocalTextureFacePromotion],
        targetLocalId: Int64
    ) -> TextureEntry {
        var defaultFace = current.defaultFace
        var faces: [Int: FaceAppearance] = [:]
        for existing in current.explicitFaces {
            faces[existing] = current.face(existing)
        }
        for promotion in promotions
        where promotion.localId == targetLocalId {
            if promotion.faceIndex < 0 {
                defaultFace = Self.face(
                    defaultFace,
                    withTextureId: promotion.serverAssetId
                )
                for key in Array(faces.keys) {
                    if let face = faces[key] {
                        faces[key] = Self.face(
                            face,
                            withTextureId: promotion.serverAssetId
                        )
                    }
                }
            } else {
                let base = faces[promotion.faceIndex]
                    ?? defaultFace
                faces[promotion.faceIndex] = Self.face(
                    base,
                    withTextureId: promotion.serverAssetId
                )
            }
        }
        return TextureEntry(
            defaultFace: defaultFace, faces: faces
        )
    }

    /// Session 1842: one dispatch entry per OTHER prim a
    /// promotion is bound to, in first-seen prim order.
    /// The sheet target is excluded (its entry rides the
    /// selected-face dispatch). A prim whose current
    /// entry the scene/session cannot supply is skipped,
    /// never fabricated -- an invented entry would clobber
    /// that prim's other faces on the grid. Entries are
    /// supplied live since s1843 (base scene readback);
    /// a prim the scene cannot supply still skips.
    static func otherPrimPromotionEntries(
        promotions: [LocalTextureFacePromotion],
        excludingLocalId: Int64,
        currentEntry: (Int64) -> TextureEntry?
    ) -> [(localId: Int64, entry: TextureEntry)] {
        var seen: Set<Int64> = [excludingLocalId]
        var entries: [(localId: Int64, entry: TextureEntry)] = []
        for promotion in promotions
        where promotion.localId > 0
            && !seen.contains(promotion.localId) {
            seen.insert(promotion.localId)
            guard let current = currentEntry(promotion.localId)
            else { continue }
            entries.append((
                localId: promotion.localId,
                entry: promotedEntry(
                    current: current,
                    promotions: promotions,
                    targetLocalId: promotion.localId
                )
            ))
        }
        return entries
    }

    /// Mirror cycle 977: distinct other prims a promotion
    /// is bound to (sheet target and non-positive ids
    /// excluded), the denominator the sheet's promoted
    /// status must account for.
    static func boundOtherPrimCount(
        promotions: [LocalTextureFacePromotion],
        excludingLocalId: Int64
    ) -> Int {
        Set(promotions.map(\.localId).filter {
            $0 > 0 && $0 != excludingLocalId
        }).count
    }

    /// Mirror cycle 977: the promoted status is claimed
    /// only when every bound prim actually dispatched --
    /// the sheet target when it has a bound face, and
    /// every bound other prim (skipped for a missing
    /// scene entry, or a failed dispatch, counts against
    /// it). Before this, one other-prim success claimed
    /// full promotion even when the target or another
    /// bound prim never went out, overwriting the honest
    /// apply status. No bound prim at all never claims.
    static func promotionFullyDispatched(
        promotions: [LocalTextureFacePromotion],
        targetLocalId: Int64,
        targetDispatched: Bool,
        otherDispatchedCount: Int
    ) -> Bool {
        let targetBound = promotions.contains {
            $0.localId == targetLocalId
        }
        let otherBound = boundOtherPrimCount(
            promotions: promotions,
            excludingLocalId: targetLocalId
        )
        guard targetBound || otherBound > 0 else {
            return false
        }
        if targetBound && !targetDispatched {
            return false
        }
        return otherDispatchedCount >= otherBound
    }

    /// Session 1845 (lands mirror cycle 978 staged):
    /// the same bound/dispatched counts behind
    /// promotionFullyDispatched, as a surfacing decision.
    /// c977 stopped a partial dispatch claiming full
    /// promotion, but left it silent -- the honest apply
    /// status stayed and bound prims that never went out
    /// (missing scene entry, failed dispatch) were never
    /// named. Counts are clamped, never trusted: a
    /// negative or over-bound other-dispatched count
    /// cannot manufacture a full dispatch or a negative
    /// shortfall. shouldClaimPromoted stays true only
    /// for fullyDispatched, matching c977 exactly.
    static func promotionDispatchStatus(
        promotions: [LocalTextureFacePromotion],
        targetLocalId: Int64,
        targetDispatched: Bool,
        otherDispatchedCount: Int
    ) -> PromotionDispatchStatus {
        let targetBound = promotions.contains {
            $0.localId == targetLocalId
        }
        let otherBound = boundOtherPrimCount(
            promotions: promotions,
            excludingLocalId: targetLocalId
        )
        let bound = otherBound + (targetBound ? 1 : 0)
        guard bound > 0 else { return .nothingBound }
        let dispatched = min(
            max(0, otherDispatchedCount), otherBound
        ) + (targetBound && targetDispatched ? 1 : 0)
        if dispatched == bound {
            return .fullyDispatched(bound: bound)
        }
        if dispatched == 0 {
            return .noneDispatched(bound: bound)
        }
        return .partiallyDispatched(
            dispatched: dispatched, bound: bound
        )
    }

    private static func face(
        _ face: FaceAppearance,
        withTextureId textureId: UUID
    ) -> FaceAppearance {
        FaceAppearance(
            textureId: textureId,
            color: face.color,
            repeatU: face.repeatU,
            repeatV: face.repeatV,
            glow: face.glow,
            offsetU: face.offsetU,
            offsetV: face.offsetV,
            rotation: face.rotation,
            fullbright: face.fullbright,
            bump: face.bump,
            shiny: face.shiny,
            hasMedia: face.hasMedia,
            texGen: face.texGen
        )
    }

    /// Resolves the face index to inspect for PBR state using the current working `materialIds`.
    func inspectionFaceIndex(for faceIndex: Int) -> Int {
        BuildStudioTextureLogic.resolveInspectionFaceIndex(
            faceIndex: faceIndex,
            materialIds: materialIds,
            faceCount: faceCount
        )
    }

    /// Returns the working PBR editor state for `faceIndex`, preferring committed per-face state
    /// over the raw `materialIds` list.
    func pbrState(for faceIndex: Int) -> BuildStudioPbrEditorState {
        let inspectionFace = inspectionFaceIndex(for: faceIndex)
        if let committed = pbrStatesByFace[inspectionFace] {
            return committed
        }
        let baseId = BuildStudioTextureLogic.resolveFaceMaterialId(
            materialIds: materialIds,
            faceIndex: inspectionFace
        )
        return BuildStudioPbrEditorState(baseMaterialId: baseId)
    }

    /// Persists a committed PBR transaction result for every face in `result.targetFaces`
    /// and updates the working `materialIds` array. No-op when `result.committed` is false.
    mutating func recordPbrCommit(_ result: BuildStudioPbrTransactionResult) {
        guard result.committed else { return }
        let materialId = result.state.baseMaterialId ?? BuildStudioTextureLogic.nilUuid
        for face in result.targetFaces where face >= 0 && face < faceCount {
            pbrStatesByFace[face] = result.state
            if face >= materialIds.count {
                materialIds.append(
                    contentsOf: repeatElement(
                        BuildStudioTextureLogic.nilUuid,
                        count: face - materialIds.count + 1
                    )
                )
            }
            materialIds[face] = materialId
        }
    }

    /// Returns true when the currently selected face inspects one of the commit's `targetFaces`,
    /// guarding async PBR commit completion and rollback against mid-flight face switches.
    func shouldApplyPbrResultToActiveEditor(
        selectedFaceIndex: Int,
        targetFaces: [Int]
    ) -> Bool {
        guard !targetFaces.isEmpty else { return false }
        let activeInspectionFace = inspectionFaceIndex(for: selectedFaceIndex)
        return targetFaces.contains(activeInspectionFace)
    }

    static func == (lhs: BuildStudioWorkingState, rhs: BuildStudioWorkingState) -> Bool {
        guard lhs.faceCount == rhs.faceCount,
              lhs.materialIds == rhs.materialIds,
              lhs.pbrStatesByFace == rhs.pbrStatesByFace,
              lhs.textureEntry.defaultFace == rhs.textureEntry.defaultFace,
              lhs.textureEntry.explicitFaces == rhs.textureEntry.explicitFaces else {
            return false
        }
        for faceIndex in lhs.textureEntry.explicitFaces
            where lhs.textureEntry.face(faceIndex) != rhs.textureEntry.face(faceIndex) {
            return false
        }
        return true
    }
}

// MARK: - BuildStudioTextureLogic

/// Pure-Swift, unit-testable Build Studio texture & transactional PBR commit logic.
enum BuildStudioTextureLogic {
    static let defaultMaxFaces: Int = BuildStudioAssetPickerPolicy.defaultMaxFaces
    static let modifyMaterialParamsCap: String = BuildStudioAssetPickerPolicy.modifyMaterialParamsCap
    static let nilUuid: UUID = BuildStudioAssetPickerPolicy.nilUuid
    static let invalidUuidGuidance = "Enter a valid UUID (e.g. 5748decc-f629-461c-9a36-a35a221fe21f)."
    static let capabilityUnavailableMessage = "ModifyMaterialParams capability is unavailable in this region."

    /// Resolves the valid face count for a prim, sculpt, or mesh object.
    static func resolvedFaceCount(
        meshFaceCount: Int? = nil,
        sculptKind: BuildStudioAssetPickerPolicy.SculptKind = .none,
        materialIdCount: Int = 0,
        explicitFaces: [Int] = [],
        primFaceCount: Int = defaultMaxFaces
    ) -> Int {
        BuildStudioAssetPickerPolicy.resolvedFaceCount(
            meshFaceCount: meshFaceCount,
            sculptKind: sculptKind,
            materialIdCount: materialIdCount,
            explicitFaces: explicitFaces,
            primFaceCount: primFaceCount
        )
    }

    /// Expands `All Faces` (`faceIndex < 0`) into `0..<faceCount` or clamps a specific face index.
    static func resolveTargetFaces(
        faceIndex: Int,
        faceCount: Int = defaultMaxFaces
    ) -> [Int] {
        BuildStudioAssetPickerPolicy.resolveTargetFaces(
            faceIndex: faceIndex,
            faceCount: faceCount
        )
    }

    /// Resolves which face index to inspect when `All Faces` is selected: prefers the first
    /// face within `0..<faceCount` that has a non-NIL material UUID, otherwise `0`.
    static func resolveInspectionFaceIndex(
        faceIndex: Int,
        materialIds: [UUID],
        faceCount: Int = defaultMaxFaces
    ) -> Int {
        BuildStudioAssetPickerPolicy.resolveInspectionFaceIndex(
            faceIndex: faceIndex,
            materialIds: materialIds,
            faceCount: faceCount
        )
    }

    /// Returns the face's assigned base material UUID, or
    /// `nil` if absent or a null/blank/invisible/BoM
    /// sentinel (Android 3735bf31 peekBaseMaterial guard:
    /// sentinels are never peeked or queued as materials).
    static func resolveFaceMaterialId(
        materialIds: [UUID],
        faceIndex: Int
    ) -> UUID? {
        guard materialIds.indices.contains(faceIndex) else { return nil }
        let id = materialIds[faceIndex]
        return BuildStudioAssetPickerPolicy.isSentinelMaterialId(id) ? nil : id
    }

    /// Formats a human-readable target face label (`All Faces (6 faces)` or `Face F2`).
    static func formatTargetFaceLabel(
        faceIndex: Int,
        faceCount: Int? = nil
    ) -> String {
        BuildStudioAssetPickerPolicy.formatTargetFaceLabel(
            faceIndex: faceIndex,
            faceCount: faceCount
        )
    }

    /// Strict UUID parser for Legacy Texture & PBR Base Material inputs.
    /// Rejects blank strings and malformed/non-canonical UUIDs.
    static func parseRequiredUuid(_ input: String) -> UUID? {
        BuildStudioAssetPickerPolicy.parseRequiredUuid(input)
    }

    /// Validates a Legacy texture UUID input and returns either the parsed UUID or a typed error status.
    static func validateLegacyTextureUuid(_ input: String) -> Result<UUID, BuildStudioStatus> {
        guard let uuid = parseRequiredUuid(input) else {
            return .failure(BuildStudioStatus(
                message: "Invalid Texture UUID. \(invalidUuidGuidance)",
                isError: true
            ))
        }
        return .success(uuid)
    }

    /// True when the region advertises a non-empty `ModifyMaterialParams` capability URL.
    static func hasModifyMaterialCapability(_ capabilities: [String: String]) -> Bool {
        guard let url = capabilities[modifyMaterialParamsCap] else { return false }
        return !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// True when PBR override controls should be enabled for the current editor state.
    static func canCommitPbrEdit(
        state: BuildStudioPbrEditorState,
        hasModifyCapability: Bool,
        commitInFlight: Bool
    ) -> Bool {
        state.hasBaseMaterial && hasModifyCapability && !commitInFlight
    }

    /// Applies an atomic edit to produce the next immutable editor state.
    static func applyEdit(
        _ edit: BuildStudioPbrEdit,
        to state: BuildStudioPbrEditorState
    ) -> BuildStudioPbrEditorState {
        switch edit {
        case .setBaseMaterial(let uuid):
            return BuildStudioPbrEditorState(
                baseMaterialId: uuid,
                metallicFactor: state.metallicFactor,
                roughnessFactor: state.roughnessFactor,
                alpha: state.alpha,
                baseColorTextureId: state.baseColorTextureId,
                normalTextureId: state.normalTextureId,
                metallicRoughnessTextureId: state.metallicRoughnessTextureId,
                emissiveTextureId: state.emissiveTextureId,
                hasOverrides: false
            )
        case .setMetallic(let value):
            var next = state
            next.metallicFactor = min(max(value.isFinite ? value : 0, 0), 1)
            next.hasOverrides = next.hasBaseMaterial
            return next
        case .setRoughness(let value):
            var next = state
            next.roughnessFactor = min(max(value.isFinite ? value : 0, 0), 1)
            next.hasOverrides = next.hasBaseMaterial
            return next
        case .setAlpha(let value):
            var next = state
            next.alpha = min(max(value.isFinite ? value : 1, 0), 1)
            next.hasOverrides = next.hasBaseMaterial
            return next
        case .setTexture(let slot, let assetId):
            return state.updatingTexture(assetId, for: slot)
        case .clearOverrides:
            return BuildStudioPbrEditorState(
                baseMaterialId: state.baseMaterialId,
                metallicFactor: 0.0,
                roughnessFactor: 0.5,
                alpha: 1.0,
                baseColorTextureId: nil,
                normalTextureId: nil,
                metallicRoughnessTextureId: nil,
                emissiveTextureId: nil,
                hasOverrides: false
            )
        }
    }

    /// Validates preconditions and computes the target face list + next state for a PBR edit.
    static func preparePbrCommit(
        state: BuildStudioPbrEditorState,
        edit: BuildStudioPbrEdit,
        faceIndex: Int,
        faceCount: Int = defaultMaxFaces,
        hasModifyCapability: Bool,
        commitInFlight: Bool
    ) -> BuildStudioPbrCommitPlan {
        if commitInFlight {
            return .blocked(.commitInFlight)
        }
        if !hasModifyCapability {
            return .blocked(.missingCapability)
        }
        let isApplyingBase: Bool
        if case .setBaseMaterial(let id) = edit, id != nilUuid {
            isApplyingBase = true
        } else {
            isApplyingBase = false
        }
        if !isApplyingBase && !state.hasBaseMaterial {
            return .blocked(.noBaseMaterial)
        }
        let targetFaces = resolveTargetFaces(faceIndex: faceIndex, faceCount: faceCount)
        let nextState = applyEdit(edit, to: state)
        return .ready(nextState: nextState, targetFaces: targetFaces)
    }

    /// Keeps `nextState` when the simulator confirmed the commit, otherwise restores `previousState`.
    static func resolvePbrCommitOutcome<State>(
        previousState: State,
        nextState: State,
        succeeded: Bool
    ) -> State {
        BuildStudioAssetPickerPolicy.resolvePbrCommitOutcome(
            previousState: previousState,
            nextState: nextState,
            succeeded: succeeded
        )
    }

    /// Serializes a `BuildStudioPbrEditorState` with active overrides into a
    /// compact glTF 2.0 JSON string for `ModifyMaterialParams`. Returns `""`
    /// (the Second Life clear-overrides form) when `state.hasOverrides` is false.
    static func buildPbrOverrideGltfJson(from state: BuildStudioPbrEditorState) -> String {
        guard state.hasOverrides else { return "" }
        var images: [[String: String]] = []
        var textures: [[String: Int]] = []

        func registerTexture(_ id: UUID?) -> [String: Int]? {
            guard let id, id != nilUuid else { return nil }
            let index = images.count
            images.append(["uri": id.uuidString.lowercased()])
            textures.append(["source": index])
            return ["index": index]
        }

        var pbr: [String: Any] = [
            "baseColorFactor": [1.0, 1.0, 1.0, Double(state.alpha)],
            "metallicFactor": Double(state.metallicFactor),
            "roughnessFactor": Double(state.roughnessFactor),
        ]
        if let baseColorTex = registerTexture(state.baseColorTextureId) {
            pbr["baseColorTexture"] = baseColorTex
        }
        if let mrTex = registerTexture(state.metallicRoughnessTextureId) {
            pbr["metallicRoughnessTexture"] = mrTex
        }

        var material: [String: Any] = ["pbrMetallicRoughness": pbr]
        if let normalTex = registerTexture(state.normalTextureId) {
            material["normalTexture"] = normalTex
        }
        if let emissiveTex = registerTexture(state.emissiveTextureId) {
            material["emissiveTexture"] = emissiveTex
            material["emissiveFactor"] = [1.0, 1.0, 1.0]
        }
        if state.alpha < 0.999 {
            material["alphaMode"] = "BLEND"
        }

        var root: [String: Any] = [
            "asset": ["version": "2.0"],
            "materials": [material],
        ]
        if !images.isEmpty {
            root["images"] = images
            root["textures"] = textures
        }

        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else {
            return ""
        }
        return json
    }

    /// Executes a transactional batched multi-face PBR commit:
    /// 1. Validates capability, base material presence, and in-flight status.
    /// 2. Snapshots `currentState` prior to optimistic update.
    /// 3. Emits the optimistic state via `onOptimisticUpdate`.
    /// 4. Invokes `commitBatch` once with all deduplicated valid target faces.
    /// 5. Restores the snapshot via `onOptimisticUpdate` on failure or thrown error.
    static func executeTransactionalBatchPbrCommit(
        currentState: BuildStudioPbrEditorState,
        edit: BuildStudioPbrEdit,
        faceIndex: Int,
        faceCount: Int = defaultMaxFaces,
        hasModifyCapability: Bool,
        commitInFlight: Bool,
        onOptimisticUpdate: (BuildStudioPbrEditorState) -> Void = { _ in },
        commitBatch: (_ sides: [Int], _ nextState: BuildStudioPbrEditorState) async throws -> Bool
    ) async -> BuildStudioPbrTransactionResult {
        let plan = preparePbrCommit(
            state: currentState,
            edit: edit,
            faceIndex: faceIndex,
            faceCount: faceCount,
            hasModifyCapability: hasModifyCapability,
            commitInFlight: commitInFlight
        )
        switch plan {
        case .blocked(let reason):
            let message: String
            switch reason {
            case .missingCapability:
                message = capabilityUnavailableMessage
            case .noBaseMaterial:
                message = "Apply a PBR base material before editing overrides."
            case .commitInFlight:
                message = "A material update is already in progress."
            }
            return BuildStudioPbrTransactionResult(
                state: currentState,
                status: BuildStudioStatus(message: message, isError: true),
                committed: false,
                targetFaces: []
            )
        case .ready(let nextState, let rawFaces):
            let validSides = BuildStudioAssetPickerPolicy.validBatchSides(rawFaces)
            let targetLabel = formatTargetFaceLabel(faceIndex: faceIndex, faceCount: faceCount)
            guard !validSides.isEmpty else {
                return BuildStudioPbrTransactionResult(
                    state: currentState,
                    status: BuildStudioStatus(message: "No valid target faces for \(targetLabel).", isError: true),
                    committed: false,
                    targetFaces: []
                )
            }

            let previousState = currentState
            onOptimisticUpdate(nextState)

            let succeeded: Bool
            do {
                succeeded = try await commitBatch(validSides, nextState)
            } catch {
                succeeded = false
            }

            let finalState = resolvePbrCommitOutcome(
                previousState: previousState,
                nextState: nextState,
                succeeded: succeeded
            )
            if !succeeded {
                onOptimisticUpdate(previousState)
                return BuildStudioPbrTransactionResult(
                    state: finalState,
                    status: BuildStudioStatus(
                        message: "Commit failed for \(targetLabel). Reverted to last saved values.",
                        isError: true
                    ),
                    committed: false,
                    targetFaces: validSides
                )
            }

            let successMessage: String
            if case .setBaseMaterial = edit {
                successMessage = "Applied base material to \(targetLabel)"
            } else {
                successMessage = "Committed PBR override to \(targetLabel)"
            }
            return BuildStudioPbrTransactionResult(
                state: finalState,
                status: BuildStudioStatus(message: successMessage, isError: false),
                committed: true,
                targetFaces: validSides
            )
        }
    }

    /// Converts radians (e.g. `FaceAppearance.rotation`) to degrees in `[0, 360)`.
    static func radiansToDegrees(_ radians: Float) -> Float {
        guard radians.isFinite else { return 0 }
        let raw = (radians * 180.0 / Float.pi).truncatingRemainder(dividingBy: 360.0)
        return raw < 0 ? raw + 360.0 : raw
    }

    /// Converts degrees to radians.
    static func degreesToRadians(_ degrees: Float) -> Float {
        guard degrees.isFinite else { return 0 }
        return degrees * Float.pi / 180.0
    }
}

// MARK: - InventoryAssetPickerLogic

/// Pure-Swift, unit-testable logic for the reusable Inventory Asset Picker sheet.
enum InventoryAssetPickerLogic {
    typealias FilterMode = BuildStudioAssetPickerPolicy.PickerFilterMode

    static let assetTexture: Int = BuildStudioAssetPickerPolicy.assetTexture // 0
    static let assetNotecard: Int = BuildStudioAssetPickerPolicy.assetNotecard // 7
    static let assetAnimation: Int = BuildStudioAssetPickerPolicy.assetAnimation // 20
    static let assetMaterial: Int = BuildStudioAssetPickerPolicy.assetMaterial // 57
    static let assetLink: Int = BuildStudioAssetPickerPolicy.assetLink // 24

    /// Picks the default folder for `assetType` (Textures `0`, Notecards `7`,
    /// Animations `20`, Materials `57`), else root.
    static func defaultFolderId(
        in snapshot: InventorySnapshot,
        assetType: Int
    ) -> UUID? {
        BuildStudioAssetPickerPolicy.defaultFolderId(in: snapshot, assetType: assetType)
    }

    /// Picks the default folder for `filterMode`.
    static func defaultFolderId(
        in snapshot: InventorySnapshot,
        filterMode: FilterMode
    ) -> UUID? {
        BuildStudioAssetPickerPolicy.defaultFolderId(in: snapshot, filterMode: filterMode)
    }

    /// Resolves the real asset UUID for `item`, unwrapping loaded `AT_LINK` items.
    static func resolveAssetId(
        in snapshot: InventorySnapshot,
        item: InventoryItemInfo
    ) -> UUID? {
        BuildStudioAssetPickerPolicy.resolvePickerAssetId(in: snapshot, item: item)
    }

    /// Resolves the eligible `InventoryItemInfo` for a notice attachment selection,
    /// unwrapping loaded `AT_LINK` items and validating copy+transfer permissions.
    static func resolveNoticeAttachmentItem(
        in snapshot: InventorySnapshot,
        item: InventoryItemInfo
    ) -> InventoryItemInfo? {
        GroupNoticeAttachmentEligibility.resolveEligibleItem(in: snapshot, item: item)
    }

    /// Resolves the eligible `InventoryItemInfo` for a notecard attachment selection,
    /// unwrapping loaded `AT_LINK` items and validating unrestricted next-owner permissions
    /// across the 14 embeddable Second Life asset types.
    static func resolveNotecardAttachmentItem(
        in snapshot: InventorySnapshot,
        item: InventoryItemInfo
    ) -> InventoryItemInfo? {
        guard let resolved = NotecardEmbeddedItemsPolicy.resolveEligibleAttachment(in: snapshot, item: item) else {
            return nil
        }
        guard NotecardEmbeddedItemsPolicy.embeddableAssetTypes.contains(resolved.assetType) else {
            return nil
        }
        guard NotecardEmbeddedItemsPolicy.isEligibleForNotecardAttachment(resolved) else {
            return nil
        }
        return resolved
    }

    static var notecardEmbeddableAssetTypes: Set<Int> {
        NotecardEmbeddedItemsPolicy.embeddableAssetTypes
    }

    static func isNotecardAttachmentEligible(_ item: InventoryItemInfo) -> Bool {
        NotecardEmbeddedItemsPolicy.isEligibleForNotecardAttachment(item)
    }

    static func notecardEmbeddedItemNames(from block: [UInt8]?) -> [String] {
        NotecardEmbeddedItemsPolicy.embeddedItemNames(from: block)
    }

    /// Filters folders and matching items for `currentFolderId`, or searches across all loaded
    /// items by name/description when `query` is non-empty.
    static func filterEntries(
        in snapshot: InventorySnapshot,
        currentFolderId: UUID,
        assetType: Int,
        query: String
    ) -> InventoryVisibleEntries {
        BuildStudioAssetPickerPolicy.filterPickerEntries(
            in: snapshot,
            currentFolderId: currentFolderId,
            assetType: assetType,
            query: query
        )
    }

    /// Generalized entry filter supporting single-type Build Studio assets and
    /// copy+transfer group notice attachments.
    static func filterEntries(
        in snapshot: InventorySnapshot,
        currentFolderId: UUID,
        filterMode: FilterMode,
        query: String
    ) -> InventoryVisibleEntries {
        BuildStudioAssetPickerPolicy.filterPickerEntries(
            in: snapshot,
            currentFolderId: currentFolderId,
            filterMode: filterMode,
            query: query
        )
    }

    /// Resolves a human-readable display name for `assetId` from loaded inventory (or "Blank Texture").
    static func resolveDisplayName(
        in snapshot: InventorySnapshot,
        assetId: UUID?
    ) -> String? {
        BuildStudioAssetPickerPolicy.resolveAssetDisplayName(in: snapshot, assetId: assetId)
    }

    /// Returns the cycle-safe breadcrumb trail from root down to `folderId`.
    static func breadcrumbPath(
        in snapshot: InventorySnapshot,
        folderId: UUID
    ) -> [InventoryFolderInfo] {
        BuildStudioAssetPickerPolicy.breadcrumbPath(in: snapshot, folderId: folderId)
    }

    /// Formats the breadcrumb path as `"My Inventory / Textures"` (falling back to `"Inventory"`).
    static func formattedBreadcrumbText(
        in snapshot: InventorySnapshot,
        folderId: UUID
    ) -> String {
        let path = breadcrumbPath(in: snapshot, folderId: folderId)
        let joined = path
            .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Folder" : $0.name }
            .joined(separator: " / ")
        return joined.isEmpty ? "Inventory" : joined
    }

    /// Returns the parent folder UUID if `folderId` is not the inventory root.
    static func parentFolderId(
        in snapshot: InventorySnapshot,
        folderId: UUID
    ) -> UUID? {
        guard folderId != snapshot.rootId else { return nil }
        return snapshot.folders[folderId]?.parentId
    }

    /// Human-readable asset type label for VoiceOver and picker subtitles.
    static func assetTypeLabel(for assetType: Int) -> String {
        switch assetType {
        case assetTexture: return "Texture"
        case assetNotecard: return "Notecard"
        case assetAnimation: return "Animation"
        case assetMaterial: return "PBR Material"
        default: return "Asset"
        }
    }
}

/// Session 1845: outcome of dispatching a promoted
/// local texture to every prim it is bound to, for the
/// Build Studio sheet banner (touch, single window;
/// VoiceOver via the polite-status announcement).
/// Nothing bound never claims and never warns; a
/// partial or empty dispatch surfaces its shortfall
/// instead of staying silent.
enum PromotionDispatchStatus: Equatable {
    case nothingBound
    case fullyDispatched(bound: Int)
    case partiallyDispatched(dispatched: Int, bound: Int)
    case noneDispatched(bound: Int)

    var shouldClaimPromoted: Bool {
        if case .fullyDispatched = self { return true }
        return false
    }

    var shouldSurfaceShortfall: Bool {
        switch self {
        case .partiallyDispatched, .noneDispatched:
            return true
        case .nothingBound, .fullyDispatched:
            return false
        }
    }

    var shortfallMessage: String? {
        switch self {
        case .partiallyDispatched(let dispatched, let bound):
            return "Texture promoted on \(dispatched) of "
                + "\(bound) prims; the rest could not be "
                + "updated."
        case .noneDispatched:
            return "Texture promotion could not be sent "
                + "to any bound prim."
        case .nothingBound, .fullyDispatched:
            return nil
        }
    }
}

// MARK: - Material swatch typed blocks (session 1990)

// Android 425aa110 (rest of the localized-controller-
// errors commit; persona slice landed mirror c1091):
// material-swatch apply stops returning hardcoded
// English for its two logic-owned blocks and returns
// SwatchApplyBlockReason instead; a sampled swatch
// stores its trimmed label verbatim (blank stays
// blank, no baked "Face N") and every display site
// resolves the localized default face label from
// sourceFaceIndex. iOS has no material-swatch host
// (SwatchApply/MaterialSwatch search 0), so this lands
// the typed values + resolution precedence in the
// existing Build Studio logic file; tray/texture-tab
// host wiring + xcstrings entries are owed. Pure value
// policy: no sheet/safe-area surface.
// UNVERIFIED-ON-APPLE.

/// Typed material-swatch apply block (Android
/// SwatchApplyBlockReason, same two cases).
enum SwatchApplyBlockReason: Equatable, Sendable {
    case noChannelsSelected
    case objectUuidUnavailable

    var localizationKey: String {
        switch self {
        case .noChannelsSelected:
            return "world.build_studio.swatch"
                + ".no_channels_selected"
        case .objectUuidUnavailable:
            return "world.build_studio.swatch"
                + ".object_uuid_unavailable"
        }
    }

    /// Android string-resource English, verbatim.
    var englishFallback: String {
        switch self {
        case .noChannelsSelected:
            return "Select at least one material "
                + "channel to apply"
        case .objectUuidUnavailable:
            return "Object UUID unavailable"
        }
    }

    func message(
        localize: (String, String) -> String
    ) -> String {
        SwatchLocalizedText.plain(
            localize(localizationKey, englishFallback),
            key: localizationKey
        ) ?? englishFallback
    }
}

/// Shared degradation for swatch localized text: blank,
/// raw-key, %-bearing or control-char results are
/// rejected so callers fall back to Android English.
enum SwatchLocalizedText {
    static func plain(
        _ raw: String, key: String
    ) -> String? {
        let trimmed = raw.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != key,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }

    /// Template must carry `placeholder` exactly once.
    static func templated(
        _ raw: String, key: String, placeholder: String,
        value: String
    ) -> String? {
        guard let trimmed = plain(raw, key: key),
              trimmed.components(
                  separatedBy: placeholder
              ).count == 2
        else { return nil }
        return trimmed.replacingOccurrences(
            of: placeholder, with: value
        )
    }
}

enum MaterialSwatchLabelPolicy {
    static let defaultFaceKey =
        "world.build_studio.swatch.default_face_label"

    /// Stored label: trimmed verbatim; blank stays
    /// blank (Android sampleFaceToSwatch, 425aa110).
    static func storedLabel(_ label: String) -> String {
        label.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
    }

    /// Display label: non-blank verbatim, else the
    /// localized "Face N" default with N =
    /// max(sourceFaceIndex ?? 0, 0) (Android tray /
    /// texture-tab display sites, verbatim).
    static func displayLabel(
        label: String, sourceFaceIndex: Int?,
        localize: (String, String) -> String
    ) -> String {
        if !label.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty {
            return label
        }
        let face = max(sourceFaceIndex ?? 0, 0)
        let english = "Face \(face)"
        return SwatchLocalizedText.templated(
            localize(defaultFaceKey, "Face {face}"),
            key: defaultFaceKey, placeholder: "{face}",
            value: "\(face)"
        ) ?? english
    }
}

/// Blocked-apply status precedence (Android
/// BuildStudioTextureTab when-chain, verbatim order):
/// missing capabilities, then typed reason, then a
/// non-blank caller error verbatim, then the generic
/// localized apply-failed line.
enum SwatchApplyBlockedPolicy {
    static let missingCapsKey =
        "world.build_studio.swatch.missing_caps_status"
    static let applyFailedKey =
        "world.build_studio.swatch.apply_failed"

    static func message(
        missingCapabilities: [String],
        reason: SwatchApplyBlockReason?,
        errorMessage: String?,
        localize: (String, String) -> String
    ) -> String {
        if !missingCapabilities.isEmpty {
            let joined = missingCapabilities
                .joined(separator: ", ")
            let english = "Region does not support "
                + "required capabilities: \(joined)"
            return SwatchLocalizedText.templated(
                localize(
                    missingCapsKey,
                    "Region does not support required "
                        + "capabilities: {capabilities}"
                ),
                key: missingCapsKey,
                placeholder: "{capabilities}",
                value: joined
            ) ?? english
        }
        if let reason {
            return reason.message(localize: localize)
        }
        if let errorMessage,
           !errorMessage.trimmingCharacters(
               in: .whitespacesAndNewlines
           ).isEmpty {
            return errorMessage
        }
        let english = "Failed to apply material swatch"
        return SwatchLocalizedText.plain(
            localize(applyFailedKey, english),
            key: applyFailedKey
        ) ?? english
    }
}
