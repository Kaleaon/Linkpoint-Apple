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

    /// Encodes this `TextureEntry` into canonical Second Life binary wire format
    /// (`ObjectImage` Low 96 `TextureEntry` field), matching `TextureEntry.parse(_:)`.
    func encode() -> [UInt8] {
        var out: [UInt8] = []
        let sortedFaces = faces.keys.sorted().filter { $0 >= 0 && $0 < 64 }

        func appendBitfield(_ faceBits: UInt64) {
            var chunks: [UInt8] = []
            var remaining = faceBits
            repeat {
                chunks.append(UInt8(remaining & 0x7F))
                remaining >>= 7
            } while remaining != 0
            chunks.reverse()
            for idx in 0 ..< chunks.count {
                let byte = (idx + 1 < chunks.count) ? (chunks[idx] | 0x80) : chunks[idx]
                out.append(byte)
            }
        }

        func appendUuid(_ uuid: UUID) {
            let b = uuid.uuid
            out.append(contentsOf: [
                b.0, b.1, b.2, b.3, b.4, b.5, b.6, b.7,
                b.8, b.9, b.10, b.11, b.12, b.13, b.14, b.15,
            ])
        }

        func appendColor(_ color: [Float]) {
            for i in 0 ..< 4 {
                let c = i < color.count ? color[i] : 1.0
                let clamped = min(max(c, 0.0), 1.0)
                let byte = UInt8(clamping: Int(((1.0 - clamped) * 255.0).rounded()))
                out.append(byte)
            }
        }

        func appendFloat(_ v: Float) {
            let bits = v.bitPattern
            out.append(UInt8(bits & 0xFF))
            out.append(UInt8((bits >> 8) & 0xFF))
            out.append(UInt8((bits >> 16) & 0xFF))
            out.append(UInt8((bits >> 24) & 0xFF))
        }

        func appendOffset(_ v: Float) {
            let clamped = min(max(v, -1.0), 1.0)
            let scaled = Int16(clamping: Int((clamped * 32767.0).rounded()))
            let bits = UInt16(bitPattern: scaled)
            out.append(UInt8(bits & 0xFF))
            out.append(UInt8((bits >> 8) & 0xFF))
        }

        func appendRotation(_ radians: Float) {
            let twoPi = Float.pi * 2.0
            let normalized = radians.truncatingRemainder(dividingBy: twoPi)
            let positive = normalized < 0 ? normalized + twoPi : normalized
            let scaled = UInt16(clamping: Int((positive / twoPi * 32768.0).rounded()))
            out.append(UInt8(scaled & 0xFF))
            out.append(UInt8((scaled >> 8) & 0xFF))
        }

        func materialByte(for face: FaceAppearance) -> UInt8 {
            let bumpBits = UInt8(face.bump & 0x1F)
            let fullbrightBit: UInt8 = face.fullbright ? 0x20 : 0x00
            let shinyBits = UInt8((face.shiny & 0x03) << 6)
            return bumpBits | fullbrightBit | shinyBits
        }

        func mediaByte(for face: FaceAppearance) -> UInt8 {
            let mediaBit: UInt8 = face.hasMedia ? 0x01 : 0x00
            let texGenBits = UInt8((face.texGen & 0x03) << 1)
            return mediaBit | texGenBits
        }

        func glowByte(for face: FaceAppearance) -> UInt8 {
            let clamped = min(max(face.glow, 0.0), 1.0)
            return UInt8(clamping: Int((clamped * 255.0).rounded()))
        }

        func writeSection<T: Equatable>(
            defaultValue: T,
            extract: (FaceAppearance) -> T,
            write: (T) -> Void
        ) {
            write(defaultValue)
            for faceIdx in sortedFaces {
                guard let face = faces[faceIdx] else { continue }
                let value = extract(face)
                if value != defaultValue {
                    appendBitfield(UInt64(1) << UInt64(faceIdx))
                    write(value)
                }
            }
            out.append(0)
        }

        writeSection(defaultValue: defaultFace.textureId, extract: \.textureId, write: appendUuid)
        writeSection(defaultValue: defaultFace.color, extract: \.color, write: appendColor)
        writeSection(defaultValue: defaultFace.repeatU, extract: \.repeatU, write: appendFloat)
        writeSection(defaultValue: defaultFace.repeatV, extract: \.repeatV, write: appendFloat)
        writeSection(defaultValue: defaultFace.offsetU, extract: \.offsetU, write: appendOffset)
        writeSection(defaultValue: defaultFace.offsetV, extract: \.offsetV, write: appendOffset)
        writeSection(defaultValue: defaultFace.rotation, extract: \.rotation, write: appendRotation)
        writeSection(defaultValue: materialByte(for: defaultFace), extract: materialByte, write: { out.append($0) })
        writeSection(defaultValue: mediaByte(for: defaultFace), extract: mediaByte, write: { out.append($0) })
        writeSection(defaultValue: glowByte(for: defaultFace), extract: glowByte, write: { out.append($0) })
        return out
    }
}
