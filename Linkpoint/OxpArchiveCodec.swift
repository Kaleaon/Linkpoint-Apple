// OxpArchiveCodec.swift — Pure-Foundation zipped LLSD `.oxp` backup archive
// serializer, parser, and untrusted-entry safety validator compatible with
// Firestorm `FSFloaterObjectExport` / `FSFloaterImport`.
//
// Pure Foundation (no UIKit, SwiftUI, simd, or `linkpoint_base` imports) so
// `Package.swift` compiles and unit-tests it directly on both macOS and Linux.

import Foundation
#if canImport(Compression)
    import Compression
#endif

// MARK: - Pure-Foundation Math Value Types

struct OxpVec3: Equatable, Sendable {
    var x: Double
    var y: Double
    var z: Double

    static let zero = OxpVec3(x: 0, y: 0, z: 0)
    static let defaultScale = OxpVec3(x: 0.5, y: 0.5, z: 0.5)

    var sanitized: OxpVec3 {
        OxpVec3(
            x: x.isFinite ? x : 0,
            y: y.isFinite ? y : 0,
            z: z.isFinite ? z : 0
        )
    }
}

struct OxpQuat: Equatable, Sendable {
    var x: Double
    var y: Double
    var z: Double
    var w: Double

    static let identity = OxpQuat(x: 0, y: 0, z: 0, w: 1)

    var normalized: OxpQuat {
        let sx = x.isFinite ? x : 0
        let sy = y.isFinite ? y : 0
        let sz = z.isFinite ? z : 0
        let sw = w.isFinite ? w : 1
        let mag = (sx * sx + sy * sy + sz * sz + sw * sw).squareRoot()
        guard mag > 1e-9 else { return .identity }
        return OxpQuat(x: sx / mag, y: sy / mag, z: sz / mag, w: sw / mag)
    }
}

// MARK: - Archive Safety Limits & Errors

enum OxpArchiveLimits {
    static let maxArchiveBytes: Int64 = 64 * 1024 * 1024
    static let maxEntryCount: Int = 512
    static let maxEntryUncompressedBytes: Int64 = 16 * 1024 * 1024
    static let maxTotalUncompressedBytes: Int64 = 64 * 1024 * 1024
    static let maxLlsdNestingDepth: Int = 32
    static let manifestEntryName = "manifest.xml"
}

enum OxpArchiveError: Error, Equatable, Sendable {
    case archiveTooLarge(actual: Int64, max: Int64)
    case tooManyEntries(count: Int, max: Int)
    case emptyEntryName
    case absolutePath(String)
    case pathTraversal(String)
    case negativeEntrySize(String)
    case entryTooLarge(name: String, size: Int64, max: Int64)
    case totalUncompressedTooLarge(total: Int64, max: Int64)
    case corruptZipArchive(String)
    case unsupportedCompressionMethod(name: String, method: UInt16)
    case decompressionFailed(name: String)
    case crcMismatch(name: String)
    case missingManifest
    case malformedManifest(String)

    var userFacingDescription: String {
        switch self {
        case .archiveTooLarge(_, let max):
            return "Archive exceeds the \(max / (1024 * 1024)) MB size limit."
        case .tooManyEntries(_, let max):
            return "Archive contains more than \(max) entries."
        case .emptyEntryName:
            return "Archive contains an entry with an empty filename."
        case .absolutePath(let name):
            return "Archive entry '\(name)' uses an unsafe absolute path."
        case .pathTraversal(let name):
            return "Archive entry '\(name)' contains a disallowed path traversal sequence."
        case .negativeEntrySize(let name):
            return "Archive entry '\(name)' declares an invalid negative size."
        case .entryTooLarge(let name, _, let max):
            return "Archive entry '\(name)' exceeds the \(max / (1024 * 1024)) MB per-entry limit."
        case .totalUncompressedTooLarge(_, let max):
            return "Archive uncompressed contents exceed the \(max / (1024 * 1024)) MB safety cap."
        case .corruptZipArchive(let detail):
            return "Corrupted .oxp ZIP archive: \(detail)"
        case .unsupportedCompressionMethod(let name, let method):
            return "Archive entry '\(name)' uses unsupported ZIP compression method \(method)."
        case .decompressionFailed(let name):
            return "Could not decompress archive entry '\(name)'."
        case .crcMismatch(let name):
            return "Checksum mismatch while reading archive entry '\(name)'."
        case .missingManifest:
            return "Archive does not contain an LLSD XML manifest."
        case .malformedManifest(let detail):
            return "Malformed LLSD manifest in .oxp archive: \(detail)"
        }
    }
}

/// Entry-level archive safety gate modeled on `SharedStateSimStatsPolicy.validateOarEntry`.
enum OxpArchiveSafety {
    static func validateEntry(
        name: String,
        declaredUncompressedSize: Int64,
        declaredCompressedSize: Int64 = 0,
        maxEntryBytes: Int64 = OxpArchiveLimits.maxEntryUncompressedBytes,
        maxArchiveBytes: Int64 = OxpArchiveLimits.maxArchiveBytes
    ) -> OxpArchiveError? {
        guard !name.isEmpty else {
            return .emptyEntryName
        }
        if name.contains("\0") {
            return .pathTraversal(name)
        }
        if name.hasPrefix("/") || name.hasPrefix("\\") {
            return .absolutePath(name)
        }
        // Reject Windows drive-letter prefixes such as "C:/..." or "C:\..."
        if name.count >= 2 {
            let secondIdx = name.index(after: name.startIndex)
            if name[name.startIndex].isASCII, name[name.startIndex].isLetter, name[secondIdx] == ":" {
                return .absolutePath(name)
            }
        }
        if name.contains("\\") {
            return .pathTraversal(name)
        }
        let segments = name.split(separator: "/", omittingEmptySubsequences: false)
        for segment in segments {
            if segment == ".." || segment == "." {
                return .pathTraversal(name)
            }
        }
        if declaredUncompressedSize < 0 || declaredCompressedSize < 0 {
            return .negativeEntrySize(name)
        }
        if declaredUncompressedSize > maxEntryBytes {
            return .entryTooLarge(name: name, size: declaredUncompressedSize, max: maxEntryBytes)
        }
        if declaredCompressedSize > maxArchiveBytes {
            return .entryTooLarge(name: name, size: declaredCompressedSize, max: maxArchiveBytes)
        }
        return nil
    }
}

// MARK: - Firestorm-Compatible OXP Data Model

struct OxpArchiveHeader: Equatable, Sendable {
    var version: String
    var client: String
    var creationDate: String
    var author: String
    var grid: String
    var region: String

    init(
        version: String = "0.5",
        client: String = "Linkpoint",
        creationDate: String = "",
        author: String = "",
        grid: String = "",
        region: String = ""
    ) {
        self.version = version
        self.client = client
        self.creationDate = creationDate
        self.author = author
        self.grid = grid
        self.region = region
    }
}

struct OxpPrimVolume: Equatable, Sendable {
    var pathCurve: Int
    var profileCurve: Int
    var pathBegin: Double
    var pathEnd: Double
    var pathScaleX: Double
    var pathScaleY: Double
    var pathShearX: Double
    var pathShearY: Double
    var pathTwist: Double
    var pathTwistBegin: Double
    var pathRadiusOffset: Double
    var pathTaperX: Double
    var pathTaperY: Double
    var pathRevolutions: Double
    var pathSkew: Double
    var profileBegin: Double
    var profileEnd: Double
    var profileHollow: Double

    init(
        pathCurve: Int = 0x10,
        profileCurve: Int = 1,
        pathBegin: Double = 0.0,
        pathEnd: Double = 1.0,
        pathScaleX: Double = 1.0,
        pathScaleY: Double = 1.0,
        pathShearX: Double = 0.0,
        pathShearY: Double = 0.0,
        pathTwist: Double = 0.0,
        pathTwistBegin: Double = 0.0,
        pathRadiusOffset: Double = 0.0,
        pathTaperX: Double = 0.0,
        pathTaperY: Double = 0.0,
        pathRevolutions: Double = 1.0,
        pathSkew: Double = 0.0,
        profileBegin: Double = 0.0,
        profileEnd: Double = 1.0,
        profileHollow: Double = 0.0
    ) {
        self.pathCurve = pathCurve
        self.profileCurve = profileCurve
        self.pathBegin = pathBegin
        self.pathEnd = pathEnd
        self.pathScaleX = pathScaleX
        self.pathScaleY = pathScaleY
        self.pathShearX = pathShearX
        self.pathShearY = pathShearY
        self.pathTwist = pathTwist
        self.pathTwistBegin = pathTwistBegin
        self.pathRadiusOffset = pathRadiusOffset
        self.pathTaperX = pathTaperX
        self.pathTaperY = pathTaperY
        self.pathRevolutions = pathRevolutions
        self.pathSkew = pathSkew
        self.profileBegin = profileBegin
        self.profileEnd = profileEnd
        self.profileHollow = profileHollow
    }
}

struct OxpPrimFlags: Equatable, Sendable {
    var physical: Bool
    var temporary: Bool
    var phantom: Bool
    var locked: Bool
    var castsShadows: Bool

    init(
        physical: Bool = false,
        temporary: Bool = false,
        phantom: Bool = false,
        locked: Bool = false,
        castsShadows: Bool = false
    ) {
        self.physical = physical
        self.temporary = temporary
        self.phantom = phantom
        self.locked = locked
        self.castsShadows = castsShadows
    }
}

struct OxpFlexibleExtraParam: Equatable, Sendable {
    var softness: Int
    var gravity: Double
    var drag: Double
    var wind: Double
    var tension: Double
    var force: OxpVec3
}

struct OxpLightExtraParam: Equatable, Sendable {
    var colorR: Double
    var colorG: Double
    var colorB: Double
    var colorA: Double
    var intensity: Double
    var radius: Double
    var falloff: Double
}

struct OxpLightImageExtraParam: Equatable, Sendable {
    var textureId: UUID
    var fov: Double
    var focus: Double
    var ambiance: Double
}

struct OxpReflectionProbeExtraParam: Equatable, Sendable {
    var ambiance: Double
    var clipDistance: Double
    var volumeType: Int
    var isDynamic: Bool
    var isMirror: Bool
}

struct OxpSculptExtraParam: Equatable, Sendable {
    var textureId: UUID
    var sculptType: Int
}

struct OxpPrimExtraParams: Equatable, Sendable {
    var flexible: OxpFlexibleExtraParam?
    var light: OxpLightExtraParam?
    var lightImage: OxpLightImageExtraParam?
    var reflectionProbe: OxpReflectionProbeExtraParam?
    var sculpt: OxpSculptExtraParam?

    init(
        flexible: OxpFlexibleExtraParam? = nil,
        light: OxpLightExtraParam? = nil,
        lightImage: OxpLightImageExtraParam? = nil,
        reflectionProbe: OxpReflectionProbeExtraParam? = nil,
        sculpt: OxpSculptExtraParam? = nil
    ) {
        self.flexible = flexible
        self.light = light
        self.lightImage = lightImage
        self.reflectionProbe = reflectionProbe
        self.sculpt = sculpt
    }

    var isEmpty: Bool {
        flexible == nil && light == nil && lightImage == nil && reflectionProbe == nil && sculpt == nil
    }
}

struct OxpFaceTextureRecord: Equatable, Sendable {
    var faceIndex: Int
    var textureId: UUID
    var colorR: Double
    var colorG: Double
    var colorB: Double
    var colorA: Double
    var repeatU: Double
    var repeatV: Double
    var offsetU: Double
    var offsetV: Double
    var rotationRadians: Double
    var glow: Double
    var fullbright: Bool
    var bump: Int
    var shiny: Int
    var texGen: Int
    var hasMedia: Bool

    init(
        faceIndex: Int = -1,
        textureId: UUID = LlsdXmlCodec.nilUuid,
        colorR: Double = 1.0,
        colorG: Double = 1.0,
        colorB: Double = 1.0,
        colorA: Double = 1.0,
        repeatU: Double = 1.0,
        repeatV: Double = 1.0,
        offsetU: Double = 0.0,
        offsetV: Double = 0.0,
        rotationRadians: Double = 0.0,
        glow: Double = 0.0,
        fullbright: Bool = false,
        bump: Int = 0,
        shiny: Int = 0,
        texGen: Int = 0,
        hasMedia: Bool = false
    ) {
        self.faceIndex = faceIndex
        self.textureId = textureId
        self.colorR = colorR
        self.colorG = colorG
        self.colorB = colorB
        self.colorA = colorA
        self.repeatU = repeatU
        self.repeatV = repeatV
        self.offsetU = offsetU
        self.offsetV = offsetV
        self.rotationRadians = rotationRadians
        self.glow = glow
        self.fullbright = fullbright
        self.bump = bump
        self.shiny = shiny
        self.texGen = texGen
        self.hasMedia = hasMedia
    }
}

struct OxpPbrMaterialOverride: Equatable, Sendable {
    var faceIndex: Int
    var materialId: UUID
}

struct OxpPrimRecord: Equatable, Sendable {
    var name: String
    var description: String
    var linkNumber: Int
    var position: OxpVec3
    var rotation: OxpQuat
    var scale: OxpVec3
    var physicalMaterial: Int
    var clickAction: Int
    var flags: OxpPrimFlags
    var volume: OxpPrimVolume
    var extraParams: OxpPrimExtraParams
    var defaultTexture: OxpFaceTextureRecord?
    var faceTextures: [OxpFaceTextureRecord]
    var pbrMaterialOverrides: [OxpPbrMaterialOverride]
    var skippedContentsCount: Int

    init(
        name: String,
        description: String = "",
        linkNumber: Int = 1,
        position: OxpVec3 = .zero,
        rotation: OxpQuat = .identity,
        scale: OxpVec3 = .defaultScale,
        physicalMaterial: Int = 3,
        clickAction: Int = 0,
        flags: OxpPrimFlags = OxpPrimFlags(),
        volume: OxpPrimVolume = OxpPrimVolume(),
        extraParams: OxpPrimExtraParams = OxpPrimExtraParams(),
        defaultTexture: OxpFaceTextureRecord? = nil,
        faceTextures: [OxpFaceTextureRecord] = [],
        pbrMaterialOverrides: [OxpPbrMaterialOverride] = [],
        skippedContentsCount: Int = 0
    ) {
        self.name = name
        self.description = description
        self.linkNumber = linkNumber
        self.position = position.sanitized
        self.rotation = rotation.normalized
        self.scale = scale.sanitized
        self.physicalMaterial = physicalMaterial
        self.clickAction = clickAction
        self.flags = flags
        self.volume = volume
        self.extraParams = extraParams
        self.defaultTexture = defaultTexture
        self.faceTextures = faceTextures
        self.pbrMaterialOverrides = pbrMaterialOverrides
        self.skippedContentsCount = max(skippedContentsCount, 0)
    }
}

struct OxpLinksetRecord: Equatable, Sendable {
    var rootPosition: OxpVec3
    var prims: [OxpPrimRecord]

    init(rootPosition: OxpVec3, prims: [OxpPrimRecord]) {
        self.rootPosition = rootPosition.sanitized
        self.prims = prims
    }
}

struct OxpAssetEntry: Equatable, Sendable {
    var assetId: UUID
    var assetType: String
    var name: String
    var entryPath: String
    var data: Data

    init(
        assetId: UUID,
        assetType: String = "texture",
        name: String = "",
        entryPath: String? = nil,
        data: Data
    ) {
        self.assetId = assetId
        self.assetType = assetType
        self.name = name.isEmpty ? assetId.uuidString.lowercased() : name
        self.entryPath = entryPath ?? "assets/\(assetId.uuidString.lowercased()).j2c"
        self.data = data
    }
}

struct OxpArchiveDocument: Equatable, Sendable {
    var header: OxpArchiveHeader
    var linksets: [OxpLinksetRecord]
    var assets: [UUID: OxpAssetEntry]

    init(
        header: OxpArchiveHeader = OxpArchiveHeader(),
        linksets: [OxpLinksetRecord],
        assets: [UUID: OxpAssetEntry] = [:]
    ) {
        self.header = header
        self.linksets = linksets
        self.assets = assets
    }

    var totalPrimCount: Int {
        linksets.reduce(0) { $0 + $1.prims.count }
    }

    var totalSkippedContentsCount: Int {
        linksets.reduce(0) { total, linkset in
            total + linkset.prims.reduce(0) { $0 + $1.skippedContentsCount }
        }
    }

    var primaryRootPosition: OxpVec3? {
        linksets.first?.rootPosition
    }
}

// MARK: - OXP Archive Codec

enum OxpArchiveCodec {
    /// Encodes an `OxpArchiveDocument` into a standard PKZIP `.oxp` archive
    /// containing `manifest.xml` (LLSD XML) and any embedded texture assets.
    static func encodeArchive(_ document: OxpArchiveDocument) throws -> Data {
        let manifestLlsd = encodeManifestLlsd(document)
        let manifestData = LlsdXmlCodec.encodeLlsdXml(manifestLlsd)

        var zipEntries: [(name: String, data: Data)] = [
            (OxpArchiveLimits.manifestEntryName, manifestData),
        ]

        for assetId in document.assets.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            if let entry = document.assets[assetId] {
                if let error = OxpArchiveSafety.validateEntry(
                    name: entry.entryPath,
                    declaredUncompressedSize: Int64(entry.data.count),
                    declaredCompressedSize: Int64(entry.data.count)
                ) {
                    throw error
                }
                zipEntries.append((entry.entryPath, entry.data))
            }
        }

        if zipEntries.count > OxpArchiveLimits.maxEntryCount {
            throw OxpArchiveError.tooManyEntries(count: zipEntries.count, max: OxpArchiveLimits.maxEntryCount)
        }

        return OxpZipArchive.writeStoredZip(entries: zipEntries)
    }

    /// Validates and decodes an untrusted `.oxp` ZIP archive into an
    /// `OxpArchiveDocument`. Fails closed on path traversal, oversized entries,
    /// zip bombs, CRC mismatches, or malformed LLSD structures.
    static func decodeArchive(_ data: Data) throws -> OxpArchiveDocument {
        let entries = try OxpZipArchive.readZip(data: data)

        // Locate manifest: prefer `manifest.xml`, otherwise first root-level `.xml` or `.oxp` entry.
        let manifestEntry = entries[OxpArchiveLimits.manifestEntryName]
            ?? entries.keys.sorted().first(where: { key in
                !key.contains("/") && (key.lowercased().hasSuffix(".xml") || key.lowercased().hasSuffix(".oxp"))
            }).flatMap { entries[$0] }

        guard let manifestData = manifestEntry else {
            throw OxpArchiveError.missingManifest
        }

        guard let rootLlsd = LlsdXmlCodec.parseTypedLlsdValue(
            manifestData,
            maxDepth: OxpArchiveLimits.maxLlsdNestingDepth
        ), let rootMap = rootLlsd.mapValue else {
            throw OxpArchiveError.malformedManifest("Root LLSD element must be a valid <map>.")
        }

        return try parseManifestMap(rootMap, archiveEntries: entries)
    }

    // MARK: - LLSD Manifest Encoding

    static func encodeManifestLlsd(_ document: OxpArchiveDocument) -> LlsdXmlCodec.TypedLlsdValue {
        let headerMap: [String: LlsdXmlCodec.TypedLlsdValue] = [
            "version": .string(document.header.version),
            "client": .string(document.header.client),
            "creation_date": .string(document.header.creationDate),
            "author": .string(document.header.author),
            "grid": .string(document.header.grid),
            "region": .string(document.header.region),
            "linkset_count": .integer(document.linksets.count),
            "prim_count": .integer(document.totalPrimCount),
        ]

        let linksetsArray: [LlsdXmlCodec.TypedLlsdValue] = document.linksets.map { linkset in
            .map([
                "root_position": encodeVec3(linkset.rootPosition),
                "prims": .array(linkset.prims.map(encodePrim)),
            ])
        }

        var assetsMap: [String: LlsdXmlCodec.TypedLlsdValue] = [:]
        for (assetId, asset) in document.assets {
            assetsMap[assetId.uuidString.lowercased()] = .map([
                "type": .string(asset.assetType),
                "name": .string(asset.name),
                "path": .string(asset.entryPath),
                "byte_size": .integer(asset.data.count),
            ])
        }

        return .map([
            "header": .map(headerMap),
            "linksets": .array(linksetsArray),
            "assets": .map(assetsMap),
        ])
    }

    private static func encodePrim(_ prim: OxpPrimRecord) -> LlsdXmlCodec.TypedLlsdValue {
        var map: [String: LlsdXmlCodec.TypedLlsdValue] = [
            "name": .string(prim.name),
            "description": .string(prim.description),
            "link_number": .integer(prim.linkNumber),
            "position": encodeVec3(prim.position),
            "rotation": encodeQuat(prim.rotation),
            "scale": encodeVec3(prim.scale),
            "material": .integer(prim.physicalMaterial),
            "click_action": .integer(prim.clickAction),
            "flags": .map([
                "physical": .boolean(prim.flags.physical),
                "temporary": .boolean(prim.flags.temporary),
                "phantom": .boolean(prim.flags.phantom),
                "locked": .boolean(prim.flags.locked),
                "casts_shadows": .boolean(prim.flags.castsShadows),
            ]),
            "volume": encodeVolume(prim.volume),
            "skipped_contents_count": .integer(prim.skippedContentsCount),
        ]

        if !prim.extraParams.isEmpty {
            map["extra_params"] = encodeExtraParams(prim.extraParams)
        }
        if let defaultTexture = prim.defaultTexture {
            map["default_texture"] = encodeFaceTexture(defaultTexture)
        }
        if !prim.faceTextures.isEmpty {
            map["textures"] = .array(prim.faceTextures.map(encodeFaceTexture))
        }
        if !prim.pbrMaterialOverrides.isEmpty {
            map["render_materials"] = .array(prim.pbrMaterialOverrides.map { override in
                .map([
                    "face": .integer(override.faceIndex),
                    "material_id": .uuid(override.materialId),
                ])
            })
        }
        return .map(map)
    }

    private static func encodeVolume(_ volume: OxpPrimVolume) -> LlsdXmlCodec.TypedLlsdValue {
        .map([
            "path": .map([
                "curve": .integer(volume.pathCurve),
                "begin": .real(volume.pathBegin),
                "end": .real(volume.pathEnd),
                "scale_x": .real(volume.pathScaleX),
                "scale_y": .real(volume.pathScaleY),
                "shear_x": .real(volume.pathShearX),
                "shear_y": .real(volume.pathShearY),
                "twist": .real(volume.pathTwist),
                "twist_begin": .real(volume.pathTwistBegin),
                "radius_offset": .real(volume.pathRadiusOffset),
                "taper_x": .real(volume.pathTaperX),
                "taper_y": .real(volume.pathTaperY),
                "revolutions": .real(volume.pathRevolutions),
                "skew": .real(volume.pathSkew),
            ]),
            "profile": .map([
                "curve": .integer(volume.profileCurve),
                "begin": .real(volume.profileBegin),
                "end": .real(volume.profileEnd),
                "hollow": .real(volume.profileHollow),
            ]),
        ])
    }

    private static func encodeExtraParams(_ params: OxpPrimExtraParams) -> LlsdXmlCodec.TypedLlsdValue {
        var map: [String: LlsdXmlCodec.TypedLlsdValue] = [:]
        if let flex = params.flexible {
            map["flexible"] = .map([
                "softness": .integer(flex.softness),
                "gravity": .real(flex.gravity),
                "drag": .real(flex.drag),
                "wind": .real(flex.wind),
                "tension": .real(flex.tension),
                "force": encodeVec3(flex.force),
            ])
        }
        if let light = params.light {
            map["light"] = .map([
                "color": .array([
                    .real(light.colorR), .real(light.colorG),
                    .real(light.colorB), .real(light.colorA),
                ]),
                "intensity": .real(light.intensity),
                "radius": .real(light.radius),
                "falloff": .real(light.falloff),
            ])
        }
        if let lightImage = params.lightImage {
            map["light_image"] = .map([
                "texture": .uuid(lightImage.textureId),
                "fov": .real(lightImage.fov),
                "focus": .real(lightImage.focus),
                "ambiance": .real(lightImage.ambiance),
            ])
        }
        if let probe = params.reflectionProbe {
            map["reflection_probe"] = .map([
                "ambiance": .real(probe.ambiance),
                "clip_distance": .real(probe.clipDistance),
                "volume_type": .integer(probe.volumeType),
                "dynamic": .boolean(probe.isDynamic),
                "mirror": .boolean(probe.isMirror),
            ])
        }
        if let sculpt = params.sculpt {
            map["sculpt"] = .map([
                "texture": .uuid(sculpt.textureId),
                "type": .integer(sculpt.sculptType),
            ])
        }
        return .map(map)
    }

    private static func encodeFaceTexture(_ face: OxpFaceTextureRecord) -> LlsdXmlCodec.TypedLlsdValue {
        .map([
            "face": .integer(face.faceIndex),
            "imageid": .uuid(face.textureId),
            "colors": .array([
                .real(face.colorR), .real(face.colorG),
                .real(face.colorB), .real(face.colorA),
            ]),
            "scales": .real(face.repeatU),
            "scalet": .real(face.repeatV),
            "offsets": .real(face.offsetU),
            "offsett": .real(face.offsetV),
            "imagerot": .real(face.rotationRadians),
            "glow": .real(face.glow),
            "fullbright": .boolean(face.fullbright),
            "bump": .integer(face.bump),
            "shiny": .integer(face.shiny),
            "texgen": .integer(face.texGen),
            "media_flags": .integer(face.hasMedia ? 1 : 0),
        ])
    }

    private static func encodeVec3(_ vec: OxpVec3) -> LlsdXmlCodec.TypedLlsdValue {
        let s = vec.sanitized
        return .array([.real(s.x), .real(s.y), .real(s.z)])
    }

    private static func encodeQuat(_ quat: OxpQuat) -> LlsdXmlCodec.TypedLlsdValue {
        let n = quat.normalized
        return .array([.real(n.x), .real(n.y), .real(n.z), .real(n.w)])
    }

    // MARK: - LLSD Manifest Parsing

    private static func parseManifestMap(
        _ root: [String: LlsdXmlCodec.TypedLlsdValue],
        archiveEntries: [String: Data]
    ) throws -> OxpArchiveDocument {
        let headerMap = root["header"]?.mapValue ?? [:]
        let header = OxpArchiveHeader(
            version: headerMap["version"]?.stringValue ?? "0.5",
            client: headerMap["client"]?.stringValue ?? "Unknown",
            creationDate: headerMap["creation_date"]?.stringValue ?? "",
            author: headerMap["author"]?.stringValue ?? "",
            grid: headerMap["grid"]?.stringValue ?? "",
            region: headerMap["region"]?.stringValue ?? ""
        )

        var linksets: [OxpLinksetRecord] = []
        if let rawLinksets = root["linksets"]?.arrayValue {
            for entry in rawLinksets {
                guard let lsMap = entry.mapValue,
                      let rawPrims = lsMap["prims"]?.arrayValue else {
                    continue
                }
                let prims = rawPrims.enumerated().compactMap { idx, val -> OxpPrimRecord? in
                    guard let pMap = val.mapValue else { return nil }
                    return parsePrimMap(pMap, defaultLinkNumber: idx + 1)
                }
                if !prims.isEmpty {
                    let rootPos = parseVec3(lsMap["root_position"]) ?? prims[0].position
                    linksets.append(OxpLinksetRecord(rootPosition: rootPos, prims: prims))
                }
            }
        } else if let rawLinkset = root["linkset"]?.arrayValue {
            // Firestorm alternate flat `linkset` array of prim maps
            let prims = rawLinkset.enumerated().compactMap { idx, val -> OxpPrimRecord? in
                guard let pMap = val.mapValue else { return nil }
                return parsePrimMap(pMap, defaultLinkNumber: idx + 1)
            }
            if !prims.isEmpty {
                linksets.append(OxpLinksetRecord(rootPosition: prims[0].position, prims: prims))
            }
        }

        guard !linksets.isEmpty else {
            throw OxpArchiveError.malformedManifest("Archive manifest contains no prim linksets.")
        }

        var assets: [UUID: OxpAssetEntry] = [:]
        if let assetsMap = root["assets"]?.mapValue {
            for (key, value) in assetsMap {
                guard let uuid = UUID(uuidString: key),
                      let entryMap = value.mapValue else {
                    continue
                }
                let path = entryMap["path"]?.stringValue ?? "assets/\(uuid.uuidString.lowercased()).j2c"
                if let assetData = archiveEntries[path] ?? findAssetBytes(for: uuid, in: archiveEntries) {
                    assets[uuid] = OxpAssetEntry(
                        assetId: uuid,
                        assetType: entryMap["type"]?.stringValue ?? "texture",
                        name: entryMap["name"]?.stringValue ?? uuid.uuidString.lowercased(),
                        entryPath: path,
                        data: assetData
                    )
                }
            }
        } else {
            // Firestorm fallback: discover embedded `<uuid>.*` assets in `assets/` or root
            for (path, bytes) in archiveEntries {
                let filename = path.split(separator: "/").last.map(String.init) ?? path
                let stem = filename.split(separator: ".").first.map(String.init) ?? filename
                if let uuid = UUID(uuidString: stem),
                   !filename.lowercased().hasSuffix(".xml"),
                   !filename.lowercased().hasSuffix(".oxp") {
                    assets[uuid] = OxpAssetEntry(
                        assetId: uuid,
                        assetType: "texture",
                        name: stem,
                        entryPath: path,
                        data: bytes
                    )
                }
            }
        }

        return OxpArchiveDocument(header: header, linksets: linksets, assets: assets)
    }

    private static func findAssetBytes(for uuid: UUID, in entries: [String: Data]) -> Data? {
        let lower = uuid.uuidString.lowercased()
        for (path, bytes) in entries {
            let lowerPath = path.lowercased()
            if lowerPath.contains(lower),
               !lowerPath.hasSuffix(".xml"),
               !lowerPath.hasSuffix(".oxp") {
                return bytes
            }
        }
        return nil
    }

    private static func parsePrimMap(
        _ map: [String: LlsdXmlCodec.TypedLlsdValue],
        defaultLinkNumber: Int
    ) -> OxpPrimRecord {
        let flagsMap = map["flags"]?.mapValue ?? [:]
        let flags = OxpPrimFlags(
            physical: flagsMap["physical"]?.boolValue ?? false,
            temporary: flagsMap["temporary"]?.boolValue ?? false,
            phantom: flagsMap["phantom"]?.boolValue ?? false,
            locked: flagsMap["locked"]?.boolValue ?? false,
            castsShadows: flagsMap["casts_shadows"]?.boolValue ?? false
        )

        let volume = parseVolume(map["volume"]?.mapValue)
        let extraParams = parseExtraParams(map["extra_params"]?.mapValue)
        let defaultTex = map["default_texture"]?.mapValue.map { parseFaceTexture($0, fallbackFace: -1) }
        let faceTextures: [OxpFaceTextureRecord] = (map["textures"]?.arrayValue ?? []).enumerated().compactMap { idx, val in
            guard let texMap = val.mapValue else { return nil }
            return parseFaceTexture(texMap, fallbackFace: idx)
        }
        let pbrOverrides: [OxpPbrMaterialOverride] = (map["render_materials"]?.arrayValue ?? []).compactMap { val in
            guard let matMap = val.mapValue,
                  let face = matMap["face"]?.intValue,
                  let matId = matMap["material_id"]?.uuidValue else {
                return nil
            }
            return OxpPbrMaterialOverride(faceIndex: face, materialId: matId)
        }

        return OxpPrimRecord(
            name: map["name"]?.stringValue ?? "Object",
            description: map["description"]?.stringValue ?? "",
            linkNumber: map["link_number"]?.intValue ?? defaultLinkNumber,
            position: parseVec3(map["position"]) ?? .zero,
            rotation: parseQuat(map["rotation"]) ?? .identity,
            scale: parseVec3(map["scale"]) ?? .defaultScale,
            physicalMaterial: map["material"]?.intValue ?? 3,
            clickAction: map["click_action"]?.intValue ?? 0,
            flags: flags,
            volume: volume,
            extraParams: extraParams,
            defaultTexture: defaultTex,
            faceTextures: faceTextures,
            pbrMaterialOverrides: pbrOverrides,
            skippedContentsCount: map["skipped_contents_count"]?.intValue ?? 0
        )
    }

    private static func parseVolume(_ map: [String: LlsdXmlCodec.TypedLlsdValue]?) -> OxpPrimVolume {
        guard let map else { return OxpPrimVolume() }
        let path = map["path"]?.mapValue ?? [:]
        let profile = map["profile"]?.mapValue ?? [:]
        return OxpPrimVolume(
            pathCurve: path["curve"]?.intValue ?? 0x10,
            profileCurve: profile["curve"]?.intValue ?? 1,
            pathBegin: path["begin"]?.doubleValue ?? 0.0,
            pathEnd: path["end"]?.doubleValue ?? 1.0,
            pathScaleX: path["scale_x"]?.doubleValue ?? 1.0,
            pathScaleY: path["scale_y"]?.doubleValue ?? 1.0,
            pathShearX: path["shear_x"]?.doubleValue ?? 0.0,
            pathShearY: path["shear_y"]?.doubleValue ?? 0.0,
            pathTwist: path["twist"]?.doubleValue ?? 0.0,
            pathTwistBegin: path["twist_begin"]?.doubleValue ?? 0.0,
            pathRadiusOffset: path["radius_offset"]?.doubleValue ?? 0.0,
            pathTaperX: path["taper_x"]?.doubleValue ?? 0.0,
            pathTaperY: path["taper_y"]?.doubleValue ?? 0.0,
            pathRevolutions: path["revolutions"]?.doubleValue ?? 1.0,
            pathSkew: path["skew"]?.doubleValue ?? 0.0,
            profileBegin: profile["begin"]?.doubleValue ?? 0.0,
            profileEnd: profile["end"]?.doubleValue ?? 1.0,
            profileHollow: profile["hollow"]?.doubleValue ?? 0.0
        )
    }

    private static func parseExtraParams(_ map: [String: LlsdXmlCodec.TypedLlsdValue]?) -> OxpPrimExtraParams {
        guard let map else { return OxpPrimExtraParams() }
        var result = OxpPrimExtraParams()
        if let flex = map["flexible"]?.mapValue {
            result.flexible = OxpFlexibleExtraParam(
                softness: flex["softness"]?.intValue ?? 2,
                gravity: flex["gravity"]?.doubleValue ?? 0.3,
                drag: flex["drag"]?.doubleValue ?? 2.0,
                wind: flex["wind"]?.doubleValue ?? 0.0,
                tension: flex["tension"]?.doubleValue ?? 1.0,
                force: parseVec3(flex["force"]) ?? .zero
            )
        }
        if let light = map["light"]?.mapValue {
            let colors = light["color"]?.arrayValue ?? []
            result.light = OxpLightExtraParam(
                colorR: colors.count > 0 ? (colors[0].doubleValue ?? 1.0) : 1.0,
                colorG: colors.count > 1 ? (colors[1].doubleValue ?? 1.0) : 1.0,
                colorB: colors.count > 2 ? (colors[2].doubleValue ?? 1.0) : 1.0,
                colorA: colors.count > 3 ? (colors[3].doubleValue ?? 1.0) : 1.0,
                intensity: light["intensity"]?.doubleValue ?? 1.0,
                radius: light["radius"]?.doubleValue ?? 10.0,
                falloff: light["falloff"]?.doubleValue ?? 0.75
            )
        }
        if let lightImage = map["light_image"]?.mapValue,
           let texId = lightImage["texture"]?.uuidValue {
            result.lightImage = OxpLightImageExtraParam(
                textureId: texId,
                fov: lightImage["fov"]?.doubleValue ?? 1.5,
                focus: lightImage["focus"]?.doubleValue ?? 0.0,
                ambiance: lightImage["ambiance"]?.doubleValue ?? 0.0
            )
        }
        if let probe = map["reflection_probe"]?.mapValue {
            result.reflectionProbe = OxpReflectionProbeExtraParam(
                ambiance: probe["ambiance"]?.doubleValue ?? 0.0,
                clipDistance: probe["clip_distance"]?.doubleValue ?? 0.0,
                volumeType: probe["volume_type"]?.intValue ?? 0,
                isDynamic: probe["dynamic"]?.boolValue ?? false,
                isMirror: probe["mirror"]?.boolValue ?? false
            )
        }
        if let sculpt = map["sculpt"]?.mapValue,
           let texId = sculpt["texture"]?.uuidValue {
            result.sculpt = OxpSculptExtraParam(
                textureId: texId,
                sculptType: sculpt["type"]?.intValue ?? 1
            )
        }
        return result
    }

    private static func parseFaceTexture(
        _ map: [String: LlsdXmlCodec.TypedLlsdValue],
        fallbackFace: Int
    ) -> OxpFaceTextureRecord {
        let colors = map["colors"]?.arrayValue ?? []
        return OxpFaceTextureRecord(
            faceIndex: map["face"]?.intValue ?? fallbackFace,
            textureId: map["imageid"]?.uuidValue ?? LlsdXmlCodec.nilUuid,
            colorR: colors.count > 0 ? (colors[0].doubleValue ?? 1.0) : 1.0,
            colorG: colors.count > 1 ? (colors[1].doubleValue ?? 1.0) : 1.0,
            colorB: colors.count > 2 ? (colors[2].doubleValue ?? 1.0) : 1.0,
            colorA: colors.count > 3 ? (colors[3].doubleValue ?? 1.0) : 1.0,
            repeatU: map["scales"]?.doubleValue ?? 1.0,
            repeatV: map["scalet"]?.doubleValue ?? 1.0,
            offsetU: map["offsets"]?.doubleValue ?? 0.0,
            offsetV: map["offsett"]?.doubleValue ?? 0.0,
            rotationRadians: map["imagerot"]?.doubleValue ?? 0.0,
            glow: map["glow"]?.doubleValue ?? 0.0,
            fullbright: map["fullbright"]?.boolValue ?? false,
            bump: map["bump"]?.intValue ?? 0,
            shiny: map["shiny"]?.intValue ?? 0,
            texGen: map["texgen"]?.intValue ?? 0,
            hasMedia: (map["media_flags"]?.intValue ?? 0) != 0
        )
    }

    private static func parseVec3(_ value: LlsdXmlCodec.TypedLlsdValue?) -> OxpVec3? {
        guard let arr = value?.arrayValue, arr.count >= 3 else { return nil }
        return OxpVec3(
            x: arr[0].doubleValue ?? 0,
            y: arr[1].doubleValue ?? 0,
            z: arr[2].doubleValue ?? 0
        ).sanitized
    }

    private static func parseQuat(_ value: LlsdXmlCodec.TypedLlsdValue?) -> OxpQuat? {
        guard let arr = value?.arrayValue, arr.count >= 4 else { return nil }
        return OxpQuat(
            x: arr[0].doubleValue ?? 0,
            y: arr[1].doubleValue ?? 0,
            z: arr[2].doubleValue ?? 0,
            w: arr[3].doubleValue ?? 1
        ).normalized
    }
}

// MARK: - Pure-Foundation PKZIP Reader / Writer (STORE + DEFLATE + CRC-32)

enum OxpZipArchive {
    private static let localHeaderSig: UInt32 = 0x0403_4B50
    private static let centralHeaderSig: UInt32 = 0x0201_4B50
    private static let eocdSig: UInt32 = 0x0605_4B50

    static func writeStoredZip(entries: [(name: String, data: Data)]) -> Data {
        var archive = Data()
        var centralDir = Data()

        for entry in entries {
            let nameBytes = Data(entry.name.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            let localOffset = UInt32(archive.count)

            // Local file header (30 bytes + name)
            appendUInt32(localHeaderSig, to: &archive)
            appendUInt16(20, to: &archive) // version needed
            appendUInt16(0x0800, to: &archive) // UTF-8 filename flag
            appendUInt16(0, to: &archive) // method 0 = STORE
            appendUInt16(0, to: &archive) // mod time
            appendUInt16(0, to: &archive) // mod date
            appendUInt32(crc, to: &archive)
            appendUInt32(size, to: &archive)
            appendUInt32(size, to: &archive)
            appendUInt16(UInt16(nameBytes.count), to: &archive)
            appendUInt16(0, to: &archive) // extra len
            archive.append(nameBytes)
            archive.append(entry.data)

            // Central directory header (46 bytes + name)
            appendUInt32(centralHeaderSig, to: &centralDir)
            appendUInt16(20, to: &centralDir) // version made by
            appendUInt16(20, to: &centralDir) // version needed
            appendUInt16(0x0800, to: &centralDir) // UTF-8 flag
            appendUInt16(0, to: &centralDir) // STORE
            appendUInt16(0, to: &centralDir) // mod time
            appendUInt16(0, to: &centralDir) // mod date
            appendUInt32(crc, to: &centralDir)
            appendUInt32(size, to: &centralDir)
            appendUInt32(size, to: &centralDir)
            appendUInt16(UInt16(nameBytes.count), to: &centralDir)
            appendUInt16(0, to: &centralDir) // extra len
            appendUInt16(0, to: &centralDir) // comment len
            appendUInt16(0, to: &centralDir) // disk start
            appendUInt16(0, to: &centralDir) // internal attrs
            appendUInt32(0, to: &centralDir) // external attrs
            appendUInt32(localOffset, to: &centralDir)
            centralDir.append(nameBytes)
        }

        let centralOffset = UInt32(archive.count)
        let centralSize = UInt32(centralDir.count)
        archive.append(centralDir)

        // End of central directory record (22 bytes)
        appendUInt32(eocdSig, to: &archive)
        appendUInt16(0, to: &archive) // disk number
        appendUInt16(0, to: &archive) // cd start disk
        appendUInt16(UInt16(entries.count), to: &archive)
        appendUInt16(UInt16(entries.count), to: &archive)
        appendUInt32(centralSize, to: &archive)
        appendUInt32(centralOffset, to: &archive)
        appendUInt16(0, to: &archive) // comment len

        return archive
    }

    static func readZip(data: Data) throws -> [String: Data] {
        let totalArchiveBytes = Int64(data.count)
        if totalArchiveBytes > OxpArchiveLimits.maxArchiveBytes {
            throw OxpArchiveError.archiveTooLarge(
                actual: totalArchiveBytes,
                max: OxpArchiveLimits.maxArchiveBytes
            )
        }
        guard data.count >= 22 else {
            throw OxpArchiveError.corruptZipArchive("File is too small to be a valid ZIP archive.")
        }

        let bytes = [UInt8](data)
        // Locate End of Central Directory (scan backwards up to 65557 bytes)
        let minEocdPos = max(0, bytes.count - 65557)
        var eocdPos: Int?
        var cursor = bytes.count - 22
        while cursor >= minEocdPos {
            if readUInt32(bytes, at: cursor) == eocdSig {
                eocdPos = cursor
                break
            }
            cursor -= 1
        }
        guard let eocd = eocdPos else {
            throw OxpArchiveError.corruptZipArchive("Missing End of Central Directory signature.")
        }

        let entryCount = Int(readUInt16(bytes, at: eocd + 10))
        let cdSize = Int(readUInt32(bytes, at: eocd + 12))
        let cdOffset = Int(readUInt32(bytes, at: eocd + 16))

        if entryCount > OxpArchiveLimits.maxEntryCount {
            throw OxpArchiveError.tooManyEntries(count: entryCount, max: OxpArchiveLimits.maxEntryCount)
        }
        guard cdOffset >= 0, cdSize >= 0, cdOffset + cdSize <= eocd else {
            throw OxpArchiveError.corruptZipArchive("Central directory bounds exceed archive size.")
        }

        var result: [String: Data] = [:]
        var cumulativeUncompressed: Int64 = 0
        var pos = cdOffset

        for _ in 0 ..< entryCount {
            guard pos + 46 <= cdOffset + cdSize,
                  readUInt32(bytes, at: pos) == centralHeaderSig else {
                throw OxpArchiveError.corruptZipArchive("Invalid central directory header.")
            }
            let method = readUInt16(bytes, at: pos + 10)
            let expectedCrc = readUInt32(bytes, at: pos + 16)
            let compSize = Int64(readUInt32(bytes, at: pos + 20))
            let uncompSize = Int64(readUInt32(bytes, at: pos + 24))
            let nameLen = Int(readUInt16(bytes, at: pos + 28))
            let extraLen = Int(readUInt16(bytes, at: pos + 30))
            let commentLen = Int(readUInt16(bytes, at: pos + 32))
            let localOffset = Int(readUInt32(bytes, at: pos + 42))

            guard pos + 46 + nameLen + extraLen + commentLen <= cdOffset + cdSize else {
                throw OxpArchiveError.corruptZipArchive("Central directory entry truncated.")
            }
            let nameData = Data(bytes[(pos + 46) ..< (pos + 46 + nameLen)])
            guard let name = String(data: nameData, encoding: .utf8) else {
                throw OxpArchiveError.corruptZipArchive("Entry filename is not valid UTF-8.")
            }
            pos += 46 + nameLen + extraLen + commentLen

            // Validate entry name and sizes BEFORE reading/allocating payload
            if let safetyError = OxpArchiveSafety.validateEntry(
                name: name,
                declaredUncompressedSize: uncompSize,
                declaredCompressedSize: compSize
            ) {
                throw safetyError
            }

            // Skip directory entries
            if name.hasSuffix("/") {
                continue
            }

            cumulativeUncompressed += uncompSize
            if cumulativeUncompressed > OxpArchiveLimits.maxTotalUncompressedBytes {
                throw OxpArchiveError.totalUncompressedTooLarge(
                    total: cumulativeUncompressed,
                    max: OxpArchiveLimits.maxTotalUncompressedBytes
                )
            }

            guard localOffset >= 0,
                  localOffset + 30 <= bytes.count,
                  readUInt32(bytes, at: localOffset) == localHeaderSig else {
                throw OxpArchiveError.corruptZipArchive("Invalid local file header for '\(name)'.")
            }
            let localNameLen = Int(readUInt16(bytes, at: localOffset + 26))
            let localExtraLen = Int(readUInt16(bytes, at: localOffset + 28))
            let dataStart = localOffset + 30 + localNameLen + localExtraLen
            let dataEnd = dataStart + Int(compSize)
            guard dataStart >= 0, dataEnd <= bytes.count else {
                throw OxpArchiveError.corruptZipArchive("Compressed payload out of bounds for '\(name)'.")
            }

            let compressedSlice = Data(bytes[dataStart ..< dataEnd])
            let payload: Data
            switch method {
            case 0: // STORE
                guard compSize == uncompSize else {
                    throw OxpArchiveError.corruptZipArchive("Stored entry size mismatch for '\(name)'.")
                }
                payload = compressedSlice
            case 8: // DEFLATE
                guard let inflated = inflateRawDeflate(
                    compressedSlice,
                    maxOutputBytes: Int(min(uncompSize, OxpArchiveLimits.maxEntryUncompressedBytes))
                ) else {
                    throw OxpArchiveError.decompressionFailed(name: name)
                }
                guard Int64(inflated.count) <= OxpArchiveLimits.maxEntryUncompressedBytes else {
                    throw OxpArchiveError.entryTooLarge(
                        name: name,
                        size: Int64(inflated.count),
                        max: OxpArchiveLimits.maxEntryUncompressedBytes
                    )
                }
                payload = inflated
            default:
                throw OxpArchiveError.unsupportedCompressionMethod(name: name, method: method)
            }

            let actualCrc = crc32(payload)
            guard actualCrc == expectedCrc else {
                throw OxpArchiveError.crcMismatch(name: name)
            }

            result[name] = payload
        }

        return result
    }

    // MARK: - Raw DEFLATE Inflation (Apple Compression + Pure-Swift RFC 1951 Fallback)

    static func inflateRawDeflate(_ compressed: Data, maxOutputBytes: Int) -> Data? {
        guard maxOutputBytes >= 0 else { return nil }
        if maxOutputBytes == 0 {
            return Data()
        }
        #if canImport(Compression)
            let capacity = max(maxOutputBytes, 1)
            var out = Data(count: capacity)
            let decodedCount = out.withUnsafeMutableBytes { dstBuf -> Int in
                compressed.withUnsafeBytes { srcBuf -> Int in
                    guard let dstPtr = dstBuf.bindMemory(to: UInt8.self).baseAddress,
                          let srcPtr = srcBuf.bindMemory(to: UInt8.self).baseAddress else {
                        return 0
                    }
                    return compression_decode_buffer(
                        dstPtr,
                        capacity,
                        srcPtr,
                        compressed.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            guard decodedCount > 0, decodedCount <= maxOutputBytes else { return nil }
            out.count = decodedCount
            return out
        #else
            return PureSwiftInflate.inflate(compressed, maxOutputBytes: maxOutputBytes)
        #endif
    }

    // MARK: - IEEE 802.3 CRC-32

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = (crc >> 8) ^ crcTable[idx]
        }
        return crc ^ 0xFFFF_FFFF
    }

    private static let crcTable: [UInt32] = (0 ..< 256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0 ..< 8 {
            c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    private static func appendUInt16(_ value: UInt16, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private static func appendUInt32(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    private static func readUInt16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}

// MARK: - Pure-Swift RFC 1951 Raw Inflate (for Linux SwiftPM unit tests)

#if !canImport(Compression)
    private enum PureSwiftInflate {
        private struct BitReader {
            let bytes: [UInt8]
            var bytePos = 0
            var bitBuf: UInt32 = 0
            var bitCount = 0

            mutating func readBits(_ n: Int) -> Int? {
                while bitCount < n {
                    guard bytePos < bytes.count else { return nil }
                    bitBuf |= UInt32(bytes[bytePos]) << bitCount
                    bytePos += 1
                    bitCount += 8
                }
                let val = Int(bitBuf & ((1 << n) - 1))
                bitBuf >>= n
                bitCount -= n
                return val
            }

            mutating func alignToByte() {
                let drop = bitCount & 7
                bitBuf >>= drop
                bitCount -= drop
            }

            mutating func readUInt16Aligned() -> UInt16? {
                guard let lo = readBits(8), let hi = readBits(8) else { return nil }
                return UInt16(lo) | (UInt16(hi) << 8)
            }
        }

        private struct HuffmanTable {
            let counts: [Int]
            let symbols: [Int]

            init?(lengths: [Int]) {
                let maxBits = 15
                var counts = [Int](repeating: 0, count: maxBits + 1)
                for len in lengths where len > 0 {
                    guard len <= maxBits else { return nil }
                    counts[len] += 1
                }
                var offsets = [Int](repeating: 0, count: maxBits + 1)
                var sum = 0
                for bits in 1 ... maxBits {
                    offsets[bits] = sum
                    sum += counts[bits]
                }
                var symbols = [Int](repeating: 0, count: max(sum, 1))
                for (sym, len) in lengths.enumerated() where len > 0 {
                    symbols[offsets[len]] = sym
                    offsets[len] += 1
                }
                self.counts = counts
                self.symbols = symbols
            }

            func decode(_ reader: inout BitReader) -> Int? {
                var code = 0
                var first = 0
                var index = 0
                for len in 1 ... 15 {
                    guard let bit = reader.readBits(1) else { return nil }
                    code |= bit
                    let count = counts[len]
                    if code - count < first {
                        return symbols[index + (code - first)]
                    }
                    index += count
                    first = (first + count) << 1
                    code <<= 1
                }
                return nil
            }
        }

        private static let lengthBase = [
            3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
            35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
        ]
        private static let lengthExtra = [
            0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
            3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
        ]
        private static let distBase = [
            1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
            257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
        ]
        private static let distExtra = [
            0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
            7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
        ]
        private static let codeLenOrder = [
            16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
        ]

        static func inflate(_ data: Data, maxOutputBytes: Int) -> Data? {
            var reader = BitReader(bytes: [UInt8](data))
            var output: [UInt8] = []
            output.reserveCapacity(min(maxOutputBytes, 65536))

            var isFinal = false
            while !isFinal {
                guard let bfinal = reader.readBits(1),
                      let btype = reader.readBits(2) else {
                    return nil
                }
                isFinal = bfinal != 0
                switch btype {
                case 0:
                    reader.alignToByte()
                    guard let len = reader.readUInt16Aligned(),
                          let nlen = reader.readUInt16Aligned(),
                          (len ^ nlen) == 0xFFFF else {
                        return nil
                    }
                    guard output.count + Int(len) <= maxOutputBytes else { return nil }
                    for _ in 0 ..< Int(len) {
                        guard let byte = reader.readBits(8) else { return nil }
                        output.append(UInt8(byte))
                    }
                case 1:
                    var litLengths = [Int](repeating: 8, count: 288)
                    for i in 144 ... 255 { litLengths[i] = 9 }
                    for i in 256 ... 279 { litLengths[i] = 7 }
                    let distLengths = [Int](repeating: 5, count: 32)
                    guard let litTable = HuffmanTable(lengths: litLengths),
                          let distTable = HuffmanTable(lengths: distLengths),
                          decodeHuffmanBlock(
                              &reader,
                              litTable: litTable,
                              distTable: distTable,
                              output: &output,
                              maxOutputBytes: maxOutputBytes
                          ) else {
                        return nil
                    }
                case 2:
                    guard let hlit = reader.readBits(5),
                          let hdist = reader.readBits(5),
                          let hclen = reader.readBits(4) else {
                        return nil
                    }
                    let numLit = hlit + 257
                    let numDist = hdist + 1
                    let numCodeLen = hclen + 4
                    var clLengths = [Int](repeating: 0, count: 19)
                    for i in 0 ..< numCodeLen {
                        guard let v = reader.readBits(3) else { return nil }
                        clLengths[codeLenOrder[i]] = v
                    }
                    guard let clTable = HuffmanTable(lengths: clLengths) else { return nil }
                    var combined: [Int] = []
                    combined.reserveCapacity(numLit + numDist)
                    while combined.count < numLit + numDist {
                        guard let sym = clTable.decode(&reader) else { return nil }
                        if sym < 16 {
                            combined.append(sym)
                        } else if sym == 16 {
                            guard let prev = combined.last,
                                  let rep = reader.readBits(2) else { return nil }
                            for _ in 0 ..< (rep + 3) { combined.append(prev) }
                        } else if sym == 17 {
                            guard let rep = reader.readBits(3) else { return nil }
                            for _ in 0 ..< (rep + 3) { combined.append(0) }
                        } else if sym == 18 {
                            guard let rep = reader.readBits(7) else { return nil }
                            for _ in 0 ..< (rep + 11) { combined.append(0) }
                        } else {
                            return nil
                        }
                    }
                    guard combined.count == numLit + numDist,
                          let litTable = HuffmanTable(lengths: Array(combined[0 ..< numLit])),
                          let distTable = HuffmanTable(lengths: Array(combined[numLit...])),
                          decodeHuffmanBlock(
                              &reader,
                              litTable: litTable,
                              distTable: distTable,
                              output: &output,
                              maxOutputBytes: maxOutputBytes
                          ) else {
                        return nil
                    }
                default:
                    return nil
                }
            }
            return Data(output)
        }

        private static func decodeHuffmanBlock(
            _ reader: inout BitReader,
            litTable: HuffmanTable,
            distTable: HuffmanTable,
            output: inout [UInt8],
            maxOutputBytes: Int
        ) -> Bool {
            while true {
                guard let sym = litTable.decode(&reader) else { return false }
                if sym < 256 {
                    guard output.count < maxOutputBytes else { return false }
                    output.append(UInt8(sym))
                } else if sym == 256 {
                    return true
                } else {
                    let lenIdx = sym - 257
                    guard lenIdx >= 0, lenIdx < lengthBase.count,
                          let extraLen = reader.readBits(lengthExtra[lenIdx]),
                          let distSym = distTable.decode(&reader),
                          distSym >= 0, distSym < distBase.count,
                          let extraDist = reader.readBits(distExtra[distSym]) else {
                        return false
                    }
                    let length = lengthBase[lenIdx] + extraLen
                    let distance = distBase[distSym] + extraDist
                    guard distance > 0, distance <= output.count,
                          output.count + length <= maxOutputBytes else {
                        return false
                    }
                    for _ in 0 ..< length {
                        output.append(output[output.count - distance])
                    }
                }
            }
        }
    }
#endif
