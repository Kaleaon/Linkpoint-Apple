// Killer Frost water prims — marker detection + description parser
// (mirror cycle 85; Android 0fb524a8, WaterPrim.kt at d24b2cb3,
// blob 8dac669a3417b14fde715f2759ba6e24cbab8c81, +280 lines).
//
// An in-world prim whose hover text is exactly one U+2800 character
// is water — its description carries the water settings, its face 0
// colour is the water colour, and its face 0 alpha is the clarity.
// Other viewers just see a normal prim, so the plain prim stays a
// fair stand-in for the water.
//
// This file is the pure part, ported verbatim from the trunk's
// `WaterPrim` object: marker detection, the description-token
// parser, the colour/clarity formulas, and the per-appearance
// fetch tracker. The render decision (surface faces, water level,
// finite box, displacer plan) lives in `WaterPrimRender.swift`;
// the Filament draw itself is the renderer remainder (next chunk).
//
// iOS notes:
// - No `TextureEntry` mirror exists in this tree yet, so the
//   face-0 helpers take the face-0 RGBA array directly; the
//   renderer supplies it from the base `TextureEntry` when that
//   export is pinned (TODO(first-Xcode-build)).
// - `Float(String)` in Swift does not accept the hex-float spellings
//   Kotlin's `toFloatOrNull` accepts; both reject non-finite values
//   here, and no description token in the wild uses hex floats.
// - The description format itself is studio-plan/water-prims-format.md
//   §1–§3 as the trunk implements it; the design doc
//   (NEW-VERSION-DESIGN.md) carries no water-prims treatment, so the
//   trunk files + the trunk's `WaterPrimTest` goldens are the truth.

import Foundation

/// What a displacer cuts: region water (`r`), water prims (`p`),
/// both (`rp`, default), or neither (`0`).
enum WaterPrimDisplacerCut: String, Equatable {
    case region
    case prims
    case both
    case none
}

/// Refraction mode (`R`): IOR (`i`) or simple (`s`).
enum WaterPrimRefractionMode: String, Equatable {
    case ior
    case simple
}

/// An RGB triple (the trunk's `Rgb`).
struct WaterPrimRgb: Equatable {
    var r: Float
    var g: Float
    var b: Float

    init(_ r: Float, _ g: Float, _ b: Float) {
        self.r = r
        self.g = g
        self.b = b
    }
}

/// Parsed water-prim description settings (spec §3). Every nullable
/// field is "left out" — the renderer falls back to the region's or
/// parcel's EEP water for it. `isDisplacer` / `displacerCut` are
/// never null: `d` marks a displacer (not water) and `x` defaults
/// to `.both`.
struct WaterPrimSettings: Equatable {
    var isDisplacer: Bool = false
    var displacerCut: WaterPrimDisplacerCut = .both
    var wakeStrength: Float? = nil
    var underwaterFogModifier: Float? = nil
    var waveletNormalScale: [Float]? = nil
    var largeWaveDirection: [Float]? = nil
    var smallWaveDirection: [Float]? = nil
    var fresnel: [Float]? = nil
    var refractionAbove: Float? = nil
    var refractionBelow: Float? = nil
    var blurMultiplier: Float? = nil
    var normalMapId: UUID? = nil
    var refractionMode: WaterPrimRefractionMode? = nil
    var refractionDepth: Float? = nil
    var dispersion: Float? = nil
    var windSpeed: Float? = nil
    var windRotation: Float? = nil
    var turbulence: Float? = nil
    var timeScale: Float? = nil
    var caustics: Float? = nil
    var volumetricLighting: Bool? = nil
    var dynamicWaves: Bool? = nil
    var underwaterEffect: Bool? = nil
}

enum WaterPrim {
    /// BRAILLE PATTERN BLANK — the marker, exactly one of these as
    /// the hover text.
    static let marker: Character = "\u{2800}"

    static let minClarity: Float = 0.05

    /// True when `hoverText`, trimmed, is exactly one U+2800 marker
    /// (spec §1).
    static func isWaterMarker(_ hoverText: String?) -> Bool {
        guard let hoverText else { return false }
        let t = hoverText.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count == 1 && t.first == marker
    }

    /// Water colour = face 0 colour; clarity = face 0 alpha (spec §2).
    /// Lower alpha means clearer water.
    static func clarityFromFaceAlpha(_ alpha: Float) -> Float {
        max((25 - 25 * min(max(alpha, 0), 1)) / 2, minClarity)
    }

    /// SL fog is `0.98^(distance*density)`; density from clarity
    /// (spec §2).
    static func fogDensityFromClarity(_ clarity: Float) -> Float {
        Float(-1.0 / (Double(max(clarity, minClarity)) * log(0.98)))
    }

    /// The surface is the faces whose normal points up in the prim's
    /// local frame (spec §4).
    static func isSurfaceFace(_ scaledNormalZ: Float) -> Bool {
        scaledNormalZ > 0.5
    }

    /// Face 0 RGB, or white when the object has no texture entry yet.
    /// `face0Color` is the face-0 RGBA array (each 0...1), or nil.
    static func faceZeroRgb(_ face0Color: [Float]?) -> WaterPrimRgb {
        WaterPrimRgb(
            face0Color.flatMap { $0.count > 0 ? $0[0] : nil } ?? 1,
            face0Color.flatMap { $0.count > 1 ? $0[1] : nil } ?? 1,
            face0Color.flatMap { $0.count > 2 ? $0[2] : nil } ?? 1
        )
    }

    /// Face 0 alpha, or 1 (opaque — murkiest) when the object has no
    /// texture entry yet.
    static func faceZeroAlpha(_ face0Color: [Float]?) -> Float {
        face0Color.flatMap { $0.count > 3 ? $0[3] : nil } ?? 1
    }

    /// Clarity straight from a live texture entry (face 0 alpha).
    static func clarityFromEntry(_ face0Color: [Float]?) -> Float {
        clarityFromFaceAlpha(faceZeroAlpha(face0Color))
    }

    /// Parse a water-prim description (spec §3): space-separated
    /// tokens, each a one-letter key followed directly by its value
    /// (no `=`, no space between them); vectors comma-separated with
    /// no spaces; numbers use period decimals. Unknown tokens and
    /// bad values are ignored; values are clamped to the spec's
    /// ranges; a setting left out is nil, meaning "follow the
    /// region's or parcel's EEP water". Old keys `c`/`f`/`t`/`q`
    /// were removed — colour and clarity now come from face 0 — and
    /// are ignored as unknown. An empty description means plain
    /// water (all nils, not a displacer). Later tokens win over
    /// earlier ones for the same key.
    static func parseDescription(_ description: String) -> WaterPrimSettings {
        var s = WaterPrimSettings()
        if description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return s
        }
        for token in description.split(whereSeparator: \.isWhitespace) {
            if token.isEmpty { continue }
            if token == "d" {
                s.isDisplacer = true
                continue
            }
            let key = token.first!
            let value = String(token.dropFirst())
            if value.isEmpty { continue }
            switch key {
            case "x":
                switch value {
                case "r": s.displacerCut = .region
                case "p": s.displacerCut = .prims
                case "rp": s.displacerCut = .both
                case "0": s.displacerCut = .none
                default: break // Bad value, ignored.
                }
            case "k":
                if let v = parseFloat(value) { s.wakeStrength = min(max(v, 0), 10) }
            case "u":
                if let v = parseFloat(value) { s.underwaterFogModifier = min(max(v, 0), 20) }
            case "n":
                if let v = parseVec3(value) { s.waveletNormalScale = v.map { min(max($0, 0), 10) } }
            case "w":
                if let v = parseVec2(value) { s.largeWaveDirection = v.map { min(max($0, -20), 20) } }
            case "v":
                if let v = parseVec2(value) { s.smallWaveDirection = v.map { min(max($0, -20), 20) } }
            case "r":
                if let v = parseVec2(value) { s.fresnel = v.map { min(max($0, 0), 1) } }
            case "a":
                if let v = parseFloat(value) { s.refractionAbove = min(max(v, 0), 3) }
            case "b":
                if let v = parseFloat(value) { s.refractionBelow = min(max(v, 0), 3) }
            case "l":
                if let v = parseFloat(value) { s.blurMultiplier = min(max(v, -0.5), 0.5) }
            case "m":
                if let v = parseUuid(value) { s.normalMapId = v }
            case "R":
                switch value {
                case "i": s.refractionMode = .ior
                case "s": s.refractionMode = .simple
                default: break
                }
            case "D":
                if let v = parseFloat(value) { s.refractionDepth = min(max(v, 0.1), 50) }
            case "P":
                if let v = parseFloat(value) { s.dispersion = min(max(v, 0), 1) }
            case "W":
                if let v = parseFloat(value) { s.windSpeed = min(max(v, 0.1), 50) }
            case "O":
                if let v = parseFloat(value) {
                    s.windRotation = ((v.truncatingRemainder(dividingBy: 360) + 360)
                        .truncatingRemainder(dividingBy: 360))
                }
            case "T":
                if let v = parseFloat(value) { s.turbulence = min(max(v, 0), 1) }
            case "S":
                if let v = parseFloat(value) { s.timeScale = min(max(v, 0), 4) }
            case "C":
                if let v = parseFloat(value) { s.caustics = min(max(v, 0), 10) }
            case "V":
                if let v = parseBool01(value) { s.volumetricLighting = v }
            case "Y":
                if let v = parseBool01(value) { s.dynamicWaves = v }
            case "U":
                if let v = parseBool01(value) { s.underwaterEffect = v }
            default:
                break // Unknown keys (including the removed c/f/t/q) are ignored.
            }
        }
        return s
    }

    private static func parseFloat(_ value: String) -> Float? {
        guard let v = Float(value), v.isFinite else { return nil }
        return v
    }

    private static func parseVec2(_ value: String) -> [Float]? {
        let parts = value.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        var nums: [Float] = []
        for p in parts {
            guard let v = parseFloat(String(p)) else { return nil }
            nums.append(v)
        }
        return nums
    }

    private static func parseVec3(_ value: String) -> [Float]? {
        let parts = value.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var nums: [Float] = []
        for p in parts {
            guard let v = parseFloat(String(p)) else { return nil }
            nums.append(v)
        }
        return nums
    }

    private static func parseBool01(_ value: String) -> Bool? {
        switch value {
        case "0": return false
        case "1": return true
        default: return nil
        }
    }

    private static func parseUuid(_ value: String) -> UUID? {
        guard let uuid = UUID(uuidString: value),
              uuid != UUID(uuidString: "00000000-0000-0000-0000-000000000000") else {
            return nil
        }
        return uuid
    }
}

/// Which marked prims still need their description fetched (spec §1:
/// viewers only re-read the description when the marker appears).
/// Pure state — the session owns the network send. `note` fires
/// `.fetch` once per marker appearance; the session calls
/// `markFetched` when the `RequestObjectPropertiesFamily` actually
/// goes out, so a batch bound leaves the fetch pending for the next
/// batch instead of dropping it. Clearing the marker fires `.clear`
/// so the settings drop; a later re-appearance fetches again.
final class WaterPrimTracker {
    enum Event: Equatable {
        case fetch(UUID)
        case clear(UUID)
        case none
    }

    private var marked: Set<UUID> = []

    func note(objectId: UUID?, isMarker: Bool, isInWorld: Bool) -> Event {
        guard let id = objectId else { return .none }
        let markedNow = isMarker && isInWorld
        if markedNow {
            return marked.contains(id) ? .none : .fetch(id)
        } else {
            return marked.remove(id) != nil ? .clear(id) : .none
        }
    }

    /// The fetch for `objectId` went out — later batches must not
    /// re-offer it.
    func markFetched(_ objectId: UUID) {
        marked.insert(objectId)
    }

    func isMarked(_ objectId: UUID) -> Bool {
        marked.contains(objectId)
    }

    /// The marked ids (the trunk's `_waterPrims` map keys): the
    /// draw sync iterates these — the description may not have
    /// landed yet, and the plan still resolves from the defaults.
    var markedIds: Set<UUID> { marked }

    /// Drop tracked ids for objects that left the region.
    func prune(_ knownIds: Set<UUID>) {
        marked.formIntersection(knownIds)
    }

    func clear() {
        marked.removeAll()
    }

    var markedCount: Int { marked.count }
}
