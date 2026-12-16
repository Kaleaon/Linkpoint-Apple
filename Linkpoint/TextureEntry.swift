// Linkpoint for iOS — per-face texture entry + glTF material texture slots.
//
// The Swift mirror of base `core/scene/TextureEntry.kt` (`FaceAppearance` +
// `TextureEntry`, incl. the wire `parse`) and the `TextureSlot` enum from base
// `core/scene/GltfMaterial.kt:23` (remote base head `f251ca87`, verified this
// session). Nothing in this tree defined either type before this file —
// `BackgroundAssetCache`, `PredictiveTexturePreloader` and
// `MeshAssetDiagnostics` used them, so the Appetize SwiftPM step failed with
// `cannot find type 'TextureSlot' / 'TextureEntry' in scope` (run 124).
//
// Notes on the port:
// - Base `TextureEntry.default` is renamed `defaultFace` here (`default` is a
//   Swift keyword); the shape is otherwise the base's: explicit faces keyed by
//   face index, every other face reading the default.
// - The call site in `MeshAssetDiagnostics` reads
//   `textures.face(faceIndex: Int32(...))`, so the mirror's primary accessor
//   carries that label; `face(_:)` is the base-shaped `face(i: Int)` entry
//   point for future Swift callers. The BASE type (linkpoint_base
//   XCFramework) is a different type with the base label — `SessionBridge`
//   calls it as `face(i:)`.
// - `parse` returns nil where the base throws `IllegalArgumentException` on
//   a truncated block (and nil when the block is too short to hold an entry,
//   as the base does); there are no Swift call sites for `parse` yet — it is
//   the faithful wire reader for when the renderer supplies a TextureEntry
//   from an ObjectUpdate (see `WaterPrim.swift`'s TODO(first-Xcode-build)).
//   Behaviour is verified by construction against the base source only; no
//   Swift test covers `parse` yet.
// - `TextureSlot` cases are the base's five (`BASE_COLOR`, `NORMAL`,
//   `METALLIC_ROUGHNESS`, `EMISSIVE`, `OCCLUSION`); the preloader reads the
//   base-color channel first, then the secondary PBR channels.

import Foundation

/// The slots a glTF material can texture (base `GltfMaterial.TextureSlot` —
/// a subset of the full glTF spec, the ones the viewer reads).
enum TextureSlot: Hashable {
    case baseColor
    case normal
    case metallicRoughness
    case emissive
    case occlusion
}

/// Appearance of one prim face, from the TextureEntry block
/// (base `core/scene/TextureEntry.kt` `FaceAppearance`).
struct FaceAppearance: Equatable {
    let textureId: UUID
    /// RGBA, each 0..1.
    let color: [Float]
    let repeatU: Float
    let repeatV: Float
    let glow: Float
    let offsetU: Float
    let offsetV: Float
    let rotation: Float
    /// The face is drawn without lighting.
    let fullbright: Bool
    /// The texture-entry bump value (material byte, low 5 bits, BUMP_MASK 0x1F).
    let bump: Int
    /// The texture-entry shiny value (material byte, top 2 bits, SHINY_MASK 0xC0).
    let shiny: Int
    /// The face carries media (texture-entry media byte, bit 0x01).
    let hasMedia: Bool
    /// The texture-entry texgen value (media byte, bits 1-2, TEX_MAP_MASK 0x06).
    let texGen: Int

    static let nullId = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    /// The grid's built-in plain white texture.
    static let blankId = UUID(uuidString: "5748decc-f629-461c-9a36-a35a221fe21f")!

    /// True when the face has a texture that must be fetched (not the null id
    /// and not the viewer's blank white texture).
    var hasTexture: Bool { textureId != Self.nullId && textureId != Self.blankId }
}

/// The per-face colours and texture ids of an object. Faces without an
/// exception use `defaultFace` (base `core/scene/TextureEntry.kt`).
struct TextureEntry {
    /// The grid's built-in plain white texture id — canonical
    /// definition is `FaceAppearance.blankId`; this alias is the
    /// name asset-picker call sites use.
    static let blankId = FaceAppearance.blankId

    /// The default face appearance (base `default`).
    let defaultFace: FaceAppearance
    private let faces: [Int: FaceAppearance]

    init(defaultFace: FaceAppearance, faces: [Int: FaceAppearance] = [:]) {
        self.defaultFace = defaultFace
        self.faces = faces
    }

    /// The appearance of one face (base `face(i:)`; the `faceIndex:` label is
    /// what the Swift call sites use).
    func face(faceIndex: Int32) -> FaceAppearance {
        faces[Int(faceIndex)] ?? defaultFace
    }

    /// Base-shaped entry point (`face(i: Int)`).
    func face(_ index: Int) -> FaceAppearance {
        faces[index] ?? defaultFace
    }

    var explicitFaces: Set<Int> { Set(faces.keys) }

    /// Parse a TextureEntry block. Returns nil when the block is too short to
    /// hold a texture entry (some updates send none) or when it is truncated.
    /// Ported section-for-section from base `TextureEntry.parse`.
    static func parse(_ data: [UInt8], start: Int = 0, length: Int? = nil) -> TextureEntry? {
        let length = length ?? data.count - start
        guard length >= 16, start >= 0, start + length <= data.count else { return nil }
        let end = start + length
        var pos = start
        func more() -> Bool { pos < end }

        func uuidAt(_ p: Int) -> UUID {
            UUID(uuid: (
                data[p], data[p + 1], data[p + 2], data[p + 3],
                data[p + 4], data[p + 5], data[p + 6], data[p + 7],
                data[p + 8], data[p + 9], data[p + 10], data[p + 11],
                data[p + 12], data[p + 13], data[p + 14], data[p + 15]
            ))
        }
        func floatAt(_ p: Int) -> Float {
            let bits = UInt32(data[p]) | UInt32(data[p + 1]) << 8
                | UInt32(data[p + 2]) << 16 | UInt32(data[p + 3]) << 24
            return Float(bitPattern: bits)
        }
        func s16(_ p: Int) -> Int {
            Int(Int16(bitPattern: UInt16(data[p]) | UInt16(data[p + 1]) << 8))
        }

        // Each section: a default value, then (face bitfield, value) pairs
        // until a zero bitfield. Nil when the section itself is truncated.
        func section<T>(size: Int, read: (Int) -> T) -> (T, [Int: T])? {
            guard pos + size <= end else { return nil }
            let def = read(pos)
            pos += size
            var map: [Int: T] = [:]
            while more() {
                var bits: UInt64 = 0
                var count = 0
                var b = 0
                repeat {
                    guard pos < end else { return (def, map) }
                    b = Int(data[pos])
                    pos += 1
                    bits = (bits << 7) | UInt64(b & 0x7F)
                    count += 7
                } while (b & 0x80) != 0
                if bits == 0 { break }
                guard pos + size <= end else { return nil }
                let value = read(pos)
                pos += size
                // Real blocks carry at most a couple of bitfield bytes; the
                // 64 cap only guards the shift, it is never reached in practice.
                for face in 0 ..< min(count, 64) where (bits >> face) & 1 != 0 {
                    map[face] = value
                }
            }
            return (def, map)
        }

        guard let textures = section(size: 16, read: uuidAt) else { return nil }
        guard let colors = section(size: 4, read: { p in
            (0 ..< 4).map { (255 - Float(data[p + $0])) / 255 }
        }) else { return nil }
        guard let repU = section(size: 4, read: floatAt) else { return nil }
        guard let repV = section(size: 4, read: floatAt) else { return nil }
        guard let offU = section(size: 2, read: { p in Float(s16(p)) / 32767 }) else { return nil }
        guard let offV = section(size: 2, read: { p in Float(s16(p)) / 32767 }) else { return nil }
        guard let rot = section(size: 2, read: { p in
            Float(Int(data[p]) | Int(data[p + 1]) << 8) / 32768 * Float.pi * 2
        }) else { return nil }
        // Bit 0x20: fullbright.
        guard let mat = section(size: 1, read: { p in Int(data[p]) }) else { return nil }
        // The media byte: low bit is the media flag, bits 1-2 are texgen.
        guard let media = section(size: 1, read: { p in Int(data[p]) }) else { return nil }
        let glow: (Float, [Int: Float])
        if more() {
            guard let g = section(size: 1, read: { p in Float(data[p]) / 255 }) else { return nil }
            glow = g
        } else {
            glow = (0, [:])
        }

        func appearance(
            textureId: UUID, color: [Float], repeatU: Float, repeatV: Float,
            glow: Float, offsetU: Float, offsetV: Float, rotation: Float,
            mat: Int, media: Int
        ) -> FaceAppearance {
            FaceAppearance(
                textureId: textureId, color: color,
                repeatU: repeatU, repeatV: repeatV, glow: glow,
                offsetU: offsetU, offsetV: offsetV, rotation: rotation,
                fullbright: mat & 0x20 != 0,
                bump: mat & 0x1F, shiny: (mat & 0xC0) >> 6,
                hasMedia: media & 0x01 != 0, texGen: (media & 0x06) >> 1
            )
        }

        let defaultFace = appearance(
            textureId: textures.0, color: colors.0,
            repeatU: repU.0, repeatV: repV.0, glow: glow.0,
            offsetU: offU.0, offsetV: offV.0, rotation: rot.0,
            mat: mat.0, media: media.0
        )
        var allFaces = Set<Int>()
        allFaces.formUnion(textures.1.keys)
        allFaces.formUnion(colors.1.keys)
        allFaces.formUnion(repU.1.keys)
        allFaces.formUnion(repV.1.keys)
        allFaces.formUnion(glow.1.keys)
        allFaces.formUnion(offU.1.keys)
        allFaces.formUnion(offV.1.keys)
        allFaces.formUnion(rot.1.keys)
        allFaces.formUnion(mat.1.keys)
        allFaces.formUnion(media.1.keys)
        var faces: [Int: FaceAppearance] = [:]
        for f in allFaces {
            faces[f] = appearance(
                textureId: textures.1[f] ?? textures.0,
                color: colors.1[f] ?? colors.0,
                repeatU: repU.1[f] ?? repU.0,
                repeatV: repV.1[f] ?? repV.0,
                glow: glow.1[f] ?? glow.0,
                offsetU: offU.1[f] ?? offU.0,
                offsetV: offV.1[f] ?? offV.0,
                rotation: rot.1[f] ?? rot.0,
                mat: mat.1[f] ?? mat.0,
                media: media.1[f] ?? media.0
            )
        }
        return TextureEntry(defaultFace: defaultFace, faces: faces)
    }

    /// Encodes this `TextureEntry` into Second Life's binary wire format
    /// (exact inverse of `TextureEntry.parse(_:start:length:)`).
    func encode() -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(64)

        let sortedFaces = faces
            .filter { $0.key >= 0 && $0.key < 64 }
            .sorted { $0.key < $1.key }

        func appendSection(_ defaultBytes: [UInt8], extract: (FaceAppearance) -> [UInt8]) {
            out.append(contentsOf: defaultBytes)
            // Group faces sharing identical encoded bytes (differing from default)
            // into a single MSB-first 7-bit face bitfield in deterministic order.
            var groupedBytes: [[UInt8]] = []
            var groupedBitfields: [UInt64] = []
            for (faceIndex, appearance) in sortedFaces {
                let encoded = extract(appearance)
                if encoded == defaultBytes { continue }
                let mask = UInt64(1) << UInt64(faceIndex)
                if let existingIndex = groupedBytes.firstIndex(of: encoded) {
                    groupedBitfields[existingIndex] |= mask
                } else {
                    groupedBytes.append(encoded)
                    groupedBitfields.append(mask)
                }
            }
            for idx in groupedBytes.indices {
                Self.appendFaceBitfield(groupedBitfields[idx], to: &out)
                out.append(contentsOf: groupedBytes[idx])
            }
            out.append(0)
        }

        appendSection(Self.encodeUuid(defaultFace.textureId)) { Self.encodeUuid($0.textureId) }
        appendSection(Self.encodeColor(defaultFace.color)) { Self.encodeColor($0.color) }
        appendSection(Self.encodeFloatLE(defaultFace.repeatU)) { Self.encodeFloatLE($0.repeatU) }
        appendSection(Self.encodeFloatLE(defaultFace.repeatV)) { Self.encodeFloatLE($0.repeatV) }
        appendSection(Self.encodeOffsetS16(defaultFace.offsetU)) { Self.encodeOffsetS16($0.offsetU) }
        appendSection(Self.encodeOffsetS16(defaultFace.offsetV)) { Self.encodeOffsetS16($0.offsetV) }
        appendSection(Self.encodeRotationU16(defaultFace.rotation)) { Self.encodeRotationU16($0.rotation) }
        appendSection([Self.encodeMaterialByte(defaultFace)]) { [Self.encodeMaterialByte($0)] }
        appendSection([Self.encodeMediaByte(defaultFace)]) { [Self.encodeMediaByte($0)] }
        appendSection([Self.encodeGlowByte(defaultFace.glow)]) { [Self.encodeGlowByte($0.glow)] }

        return out
    }

    /// Encodes this `TextureEntry` into a `Data` buffer suitable for UDP `ObjectImage`.
    func encodeData() -> Data {
        Data(encode())
    }

    private static func appendFaceBitfield(_ bitfield: UInt64, to out: inout [UInt8]) {
        guard bitfield != 0 else {
            out.append(0)
            return
        }
        var chunks: [UInt8] = []
        var remaining = bitfield
        while remaining > 0 {
            chunks.append(UInt8(remaining & 0x7F))
            remaining >>= 7
        }
        for index in stride(from: chunks.count - 1, through: 0, by: -1) {
            let byte = index > 0 ? (chunks[index] | 0x80) : chunks[index]
            out.append(byte)
        }
    }

    private static func encodeUuid(_ uuid: UUID) -> [UInt8] {
        let u = uuid.uuid
        return [
            u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7,
            u.8, u.9, u.10, u.11, u.12, u.13, u.14, u.15,
        ]
    }

    private static func encodeColor(_ color: [Float]) -> [UInt8] {
        (0 ..< 4).map { index in
            let raw = index < color.count ? color[index] : 1.0
            let clamped = raw.isFinite ? min(max(raw, 0.0), 1.0) : 1.0
            let scaled = Int((clamped * 255.0).rounded())
            return UInt8(clamping: 255 - scaled)
        }
    }

    private static func encodeFloatLE(_ value: Float) -> [UInt8] {
        let bits = (value.isFinite ? value : 0.0).bitPattern
        return [
            UInt8(bits & 0xFF),
            UInt8((bits >> 8) & 0xFF),
            UInt8((bits >> 16) & 0xFF),
            UInt8((bits >> 24) & 0xFF),
        ]
    }

    private static func encodeOffsetS16(_ value: Float) -> [UInt8] {
        let clamped = value.isFinite ? min(max(value, -1.0), 1.0) : 0.0
        let scaled = Int16(clamping: Int((clamped * 32767.0).rounded()))
        let bits = UInt16(bitPattern: scaled)
        return [
            UInt8(bits & 0xFF),
            UInt8((bits >> 8) & 0xFF),
        ]
    }

    private static func encodeRotationU16(_ radians: Float) -> [UInt8] {
        guard radians.isFinite else { return [0, 0] }
        let twoPi = Float.pi * 2.0
        var normalized = radians.truncatingRemainder(dividingBy: twoPi)
        if normalized < 0 {
            normalized += twoPi
        }
        let ticks = Int((normalized / twoPi * 32768.0).rounded()) % 32768
        let bits = UInt16(clamping: ticks)
        return [
            UInt8(bits & 0xFF),
            UInt8((bits >> 8) & 0xFF),
        ]
    }

    private static func encodeMaterialByte(_ face: FaceAppearance) -> UInt8 {
        let bumpBits = face.bump & 0x1F
        let fullbrightBit = face.fullbright ? 0x20 : 0x00
        let shinyBits = (face.shiny & 0x03) << 6
        return UInt8(bumpBits | fullbrightBit | shinyBits)
    }

    private static func encodeMediaByte(_ face: FaceAppearance) -> UInt8 {
        let mediaBit = face.hasMedia ? 0x01 : 0x00
        let texGenBits = (face.texGen & 0x03) << 1
        return UInt8(mediaBit | texGenBits)
    }

    private static func encodeGlowByte(_ glow: Float) -> UInt8 {
        let clamped = glow.isFinite ? min(max(glow, 0.0), 1.0) : 0.0
        return UInt8(clamping: Int((clamped * 255.0).rounded()))
    }
}
