// Linkpoint for iOS — mesh upload encoding: parse .dae/.glb/.gltf, encode LLMesh (mirror cycle 120).
//
// The Swift mirror of Android trunk commit 6bb511b5
// (`MeshUploadEncoder.kt`, 503 lines). Parses Collada (.dae) and binary
// glTF 2.0 (.glb) models into submeshes and encodes them into the Second
// Life / OpenSim `LLMesh` binary format so they can be uploaded to
// inventory and previewed/decoded identically via `LlMesh`.
//
// Spelling differences kept deliberately distinct (trunk has two):
//  - The converter's `computeNormals` (ColladaToGltfConverter.swift) sets a
//    zero-length normal to (0, 1, 0); THIS file's `computeNormals` sets only
//    n[k+2] = 1 (leaving x/y at 0) — the trunk's encoder spelling.
//  - The converter's `parseCollada` applies axis/unit transforms and
//    renormalizes normals; THIS file's `parseCollada` is raw — positions
//    as-authored, normals NOT renormalized, computed only when the size
//    mismatches.
//  - The converter's `parseGltfDocument` is the same shape; both read
//    floats via bufferView byteOffset/byteStride + accessor byteOffset,
//    indices 5121/5123/5125, identity indices when absent, computed normals
//    when absent, zero UVs when absent.
//
// LLSD binary (trunk `LlsdBinary.encode`, no sentinel): '!' null, '1'/'0'
// bool, 'i' + BE int32, 'r' + BE double bits, 'u' + 16 BE UUID bytes,
// 'b' + BE length + bytes, 's' + BE length + UTF-8, '[' + BE count +
// items + ']', '{' + BE count + ('k' + BE length + key + value)* + '}'.
// Long values truncate to Int32, Floats encode as doubles — matching the
// trunk exactly, since `encodeToLlMesh` only feeds Ints, Doubles, Strings,
// ByteArrays, Lists and Maps.
//
// Deflate: the trunk uses java.util.zip.Deflater (zlib wrapper, default
// compression). iOS uses `(raw as NSData).compressed(using: .zlib) as Data`
// — the same zlib wrapper format; the deflated bytes differ in detail from
// the JVM's but inflate identically, and the grid reads the inflated LLSD.

import Foundation

struct SubmeshInput {
    let name: String
    let positions: [Float]
    let normals: [Float]
    let uvs: [Float]
    let indices: [Int]
    let skinJoints: [Int]?
    let skinWeights: [Float]?

    init(
        name: String,
        positions: [Float],
        normals: [Float],
        uvs: [Float],
        indices: [Int],
        skinJoints: [Int]? = nil,
        skinWeights: [Float]? = nil
    ) {
        self.name = name
        self.positions = positions
        self.normals = normals
        self.uvs = uvs
        self.indices = indices
        self.skinJoints = skinJoints
        self.skinWeights = skinWeights
    }
}

struct ParsedModel {
    let name: String
    let submeshes: [SubmeshInput]
    let skin: MeshSkin?

    init(name: String, submeshes: [SubmeshInput], skin: MeshSkin? = nil) {
        self.name = name
        self.submeshes = submeshes
        self.skin = skin
    }

    var totalTriangles: Int { submeshes.reduce(0) { $0 + $1.indices.count / 3 } }
    var totalVertices: Int { submeshes.reduce(0) { $0 + $1.positions.count / 3 } }
    var hasRigging: Bool { skin != nil }
}

/// Pure-Swift single convex hull or bounding-box hull for the `LLMesh`
/// `physics_convex` block.
struct MeshPhysicsConvexHull: Equatable, Sendable {
    let min: [Float]
    let max: [Float]
    /// Flattened `(x, y, z)` vertex positions of the convex hull.
    let vertices: [Float]

    var vertexCount: Int { vertices.count / 3 }
}

/// Deflated byte sizes of each encoded `LLMesh` header section.
struct MeshEncodedBlockSizes: Equatable, Sendable {
    let highLod: Int
    let mediumLod: Int?
    let lowLod: Int?
    let lowestLod: Int?
    let physicsShape: Int?
    let physicsConvex: Int?
    let skin: Int?
    let totalBytes: Int
}

/// Parses Collada (`.dae`) and binary glTF 2.0 (`.glb`) 3D models into
/// submeshes and encodes them into the Second Life / OpenSim `LLMesh`
/// binary format (trunk `MeshUploadEncoder`).
enum MeshUploadEncoder {
    static let maxGltfVertexCount: Int = 500_000
    static let maxGltfIndexCount: Int = 3_000_000

    /// Parse a `.glb` (magic `glTF`), `.gltf` (glTF 2.0 JSON), or `.dae`
    /// (Collada XML) payload into normalized submeshes (and optional `MeshSkin`
    /// when `includeSkin` is true and skeleton data is present).
    static func parseModel(
        _ bytes: Data,
        fileName: String = "mesh.dae",
        includeSkin: Bool = true
    ) throws -> ParsedModel {
        let isGlb = bytes.count >= 12 && bytes[0] == 0x67 && bytes[1] == 0x6C && bytes[2] == 0x54 && bytes[3] == 0x46
        let lower = fileName.lowercased()
        let startsWithJson = bytes.first(where: { !Character(UnicodeScalar($0)).isWhitespace }) == UInt8(ascii: "{")
        if isGlb || lower.hasSuffix(".glb") {
            return try parseGlb(bytes, fileName: fileName, includeSkin: includeSkin)
        } else if lower.hasSuffix(".gltf") || startsWithJson {
            return try parseGltfJson(bytes, fileName: fileName, includeSkin: includeSkin)
        } else {
            return try parseCollada(bytes, fileName: fileName, includeSkin: includeSkin)
        }
    }

    /// Generate a pure-Swift single bounding-box convex hull (`physics_convex`)
    /// from the combined vertices of `model`.
    static func generateBoundingBoxConvexHull(from model: ParsedModel) throws -> MeshPhysicsConvexHull {
        guard !model.submeshes.isEmpty else {
            throw AssetUploadError.malformedMesh("Cannot generate bounding-box hull for empty model")
        }
        var minX = Float.infinity, minY = Float.infinity, minZ = Float.infinity
        var maxX = -Float.infinity, maxY = -Float.infinity, maxZ = -Float.infinity
        var foundVertex = false
        for sm in model.submeshes {
            let vertCount = sm.positions.count / 3
            for i in 0 ..< vertCount {
                let x = sm.positions[i * 3]
                let y = sm.positions[i * 3 + 1]
                let z = sm.positions[i * 3 + 2]
                guard x.isFinite, y.isFinite, z.isFinite else {
                    throw AssetUploadError.malformedMesh("Non-finite vertex position while generating physics hull")
                }
                minX = min(minX, x); minY = min(minY, y); minZ = min(minZ, z)
                maxX = max(maxX, x); maxY = max(maxY, y); maxZ = max(maxZ, z)
                foundVertex = true
            }
        }
        guard foundVertex else {
            throw AssetUploadError.malformedMesh("Model has no vertices for bounding-box physics hull")
        }
        if maxX - minX < 1e-6 { maxX = minX + 1e-4 }
        if maxY - minY < 1e-6 { maxY = minY + 1e-4 }
        if maxZ - minZ < 1e-6 { maxZ = minZ + 1e-4 }

        let corners: [Float] = [
            minX, minY, minZ,
            maxX, minY, minZ,
            minX, maxY, minZ,
            maxX, maxY, minZ,
            minX, minY, maxZ,
            maxX, minY, maxZ,
            minX, maxY, maxZ,
            maxX, maxY, maxZ,
        ]
        return MeshPhysicsConvexHull(
            min: [minX, minY, minZ],
            max: [maxX, maxY, maxZ],
            vertices: corners
        )
    }

    /// Encode `ParsedModel` (and optional lower LODs, physics shape, convex
    /// hull, and rigging skin) into a Second Life / OpenSim `LLMesh` binary asset.
    static func encodeToLlMesh(
        _ model: ParsedModel,
        mediumLod: ParsedModel? = nil,
        lowLod: ParsedModel? = nil,
        lowestLod: ParsedModel? = nil,
        physicsShape: ParsedModel? = nil,
        physicsConvex: MeshPhysicsConvexHull? = nil,
        skin: MeshSkin? = nil
    ) throws -> Data {
        try encodeToLlMeshWithBlockSizes(
            model,
            mediumLod: mediumLod,
            lowLod: lowLod,
            lowestLod: lowestLod,
            physicsShape: physicsShape,
            physicsConvex: physicsConvex,
            skin: skin
        ).data
    }

    /// Encode `ParsedModel` and optional auxiliary blocks into `LLMesh`, also
    /// returning the deflated byte sizes of each block for `asset_resources`
    /// fee negotiation and diagnostics.
    static func encodeToLlMeshWithBlockSizes(
        _ model: ParsedModel,
        mediumLod: ParsedModel? = nil,
        lowLod: ParsedModel? = nil,
        lowestLod: ParsedModel? = nil,
        physicsShape: ParsedModel? = nil,
        physicsConvex: MeshPhysicsConvexHull? = nil,
        skin: MeshSkin? = nil
    ) throws -> (data: Data, blockSizes: MeshEncodedBlockSizes) {
        let highBlock = try deflate(LlsdBinary.encode(encodeSubmeshList(model, skin: skin, label: "high_lod")))
        let mediumBlock = try mediumLod.map {
            try deflate(LlsdBinary.encode(encodeSubmeshList($0, skin: skin, label: "medium_lod")))
        }
        let lowBlock = try lowLod.map {
            try deflate(LlsdBinary.encode(encodeSubmeshList($0, skin: skin, label: "low_lod")))
        }
        let lowestBlock = try lowestLod.map {
            try deflate(LlsdBinary.encode(encodeSubmeshList($0, skin: skin, label: "lowest_lod")))
        }
        let physicsShapeBlock = try physicsShape.map {
            try deflate(LlsdBinary.encode(encodeSubmeshList($0, skin: nil, label: "physics_shape")))
        }
        let physicsConvexBlock = try physicsConvex.map {
            try deflate(LlsdBinary.encode(encodePhysicsConvex($0)))
        }
        let skinBlock = try skin.map {
            try deflate(LlsdBinary.encode(encodeSkin($0)))
        }

        var headerEntries: [(String, LlsdValue)] = [
            ("version", .int(1)),
            ("creator", .string("Linkpoint Mesh Uploader")),
        ]
        var payload = Data()

        func appendSection(key: String, block: Data) {
            let offset = payload.count
            headerEntries.append((key, .map([("offset", .int(offset)), ("size", .int(block.count))])))
            payload.append(block)
        }

        appendSection(key: "high_lod", block: highBlock)
        if let mediumBlock { appendSection(key: "medium_lod", block: mediumBlock) }
        if let lowBlock { appendSection(key: "low_lod", block: lowBlock) }
        if let lowestBlock { appendSection(key: "lowest_lod", block: lowestBlock) }
        if let physicsShapeBlock { appendSection(key: "physics_shape", block: physicsShapeBlock) }
        if let physicsConvexBlock { appendSection(key: "physics_convex", block: physicsConvexBlock) }
        if let skinBlock { appendSection(key: "skin", block: skinBlock) }

        let header = LlsdBinary.encode(.map(headerEntries))
        let combined = header + payload
        let sizes = MeshEncodedBlockSizes(
            highLod: highBlock.count,
            mediumLod: mediumBlock?.count,
            lowLod: lowBlock?.count,
            lowestLod: lowestBlock?.count,
            physicsShape: physicsShapeBlock?.count,
            physicsConvex: physicsConvexBlock?.count,
            skin: skinBlock?.count,
            totalBytes: combined.count
        )
        return (combined, sizes)
    }

    private static func encodeSubmeshList(
        _ model: ParsedModel,
        skin: MeshSkin?,
        label: String
    ) throws -> LlsdValue {
        guard !model.submeshes.isEmpty else {
            throw AssetUploadError.malformedMesh("Model (\(label)) contains no triangle geometry")
        }
        let jointCount = skin?.jointNames.count ?? 0
        let submeshMaps: [LlsdValue] = try model.submeshes.map { sm in
            let vertCount = sm.positions.count / 3
            guard vertCount > 0 && vertCount <= 65535 else {
                throw AssetUploadError.malformedMesh("Submesh vertex count \(vertCount) out of bounds (1..65535)")
            }
            guard sm.positions.count == vertCount * 3 else {
                throw AssetUploadError.malformedMesh("Submesh position buffer length is not a multiple of 3")
            }
            guard sm.indices.count >= 3 else {
                throw AssetUploadError.malformedMesh("Submesh has no triangles")
            }

            var minX = Float.infinity, minY = Float.infinity, minZ = Float.infinity
            var maxX = -Float.infinity, maxY = -Float.infinity, maxZ = -Float.infinity
            for i in 0 ..< vertCount {
                let x = sm.positions[i * 3], y = sm.positions[i * 3 + 1], z = sm.positions[i * 3 + 2]
                guard x.isFinite, y.isFinite, z.isFinite else {
                    throw AssetUploadError.malformedMesh("Submesh contains non-finite vertex position")
                }
                minX = min(minX, x); minY = min(minY, y); minZ = min(minZ, z)
                maxX = max(maxX, x); maxY = max(maxY, y); maxZ = max(maxZ, z)
            }
            if maxX - minX < 1e-6 { maxX = minX + 1e-4 }
            if maxY - minY < 1e-6 { maxY = minY + 1e-4 }
            if maxZ - minZ < 1e-6 { maxZ = minZ + 1e-4 }

            var minU: Float = 0, minV: Float = 0, maxU: Float = 1, maxV: Float = 1
            if sm.uvs.count >= vertCount * 2 {
                minU = Float.infinity; minV = Float.infinity
                maxU = -Float.infinity; maxV = -Float.infinity
                for i in 0 ..< vertCount {
                    let u = sm.uvs[i * 2], v = sm.uvs[i * 2 + 1]
                    minU = min(minU, u); minV = min(minV, v)
                    maxU = max(maxU, u); maxV = max(maxV, v)
                }
            }
            if maxU - minU < 1e-6 { maxU = minU + 1 }
            if maxV - minV < 1e-6 { maxV = minV + 1 }

            var posBytes = Data(count: vertCount * 6)
            var normBytes = Data(count: vertCount * 6)
            var uvBytes = Data(count: vertCount * 4)
            for i in 0 ..< vertCount {
                putU16(&posBytes, offset: i * 6, quantize(sm.positions[i * 3], min: minX, max: maxX))
                putU16(&posBytes, offset: i * 6 + 2, quantize(sm.positions[i * 3 + 1], min: minY, max: maxY))
                putU16(&posBytes, offset: i * 6 + 4, quantize(sm.positions[i * 3 + 2], min: minZ, max: maxZ))
                let nx = i * 3 < sm.normals.count ? sm.normals[i * 3] : 0
                let ny = i * 3 + 1 < sm.normals.count ? sm.normals[i * 3 + 1] : 0
                let nz = i * 3 + 2 < sm.normals.count ? sm.normals[i * 3 + 2] : 1
                putU16(&normBytes, offset: i * 6, quantize(max(-1, min(1, nx)), min: -1, max: 1))
                putU16(&normBytes, offset: i * 6 + 2, quantize(max(-1, min(1, ny)), min: -1, max: 1))
                putU16(&normBytes, offset: i * 6 + 4, quantize(max(-1, min(1, nz)), min: -1, max: 1))
                let u = i * 2 < sm.uvs.count ? sm.uvs[i * 2] : 0
                let v = i * 2 + 1 < sm.uvs.count ? sm.uvs[i * 2 + 1] : 0
                putU16(&uvBytes, offset: i * 4, quantize(u, min: minU, max: maxU))
                putU16(&uvBytes, offset: i * 4 + 2, quantize(v, min: minV, max: maxV))
            }

            let triCountAligned = sm.indices.count - (sm.indices.count % 3)
            var triBytes = Data(count: triCountAligned * 2)
            for i in 0 ..< triCountAligned {
                putU16(&triBytes, offset: i * 2, max(0, min(sm.indices[i], vertCount - 1)))
            }

            var entries: [(String, LlsdValue)] = [
                ("PositionDomain", .map([
                    ("Min", .array([.real(Double(minX)), .real(Double(minY)), .real(Double(minZ))])),
                    ("Max", .array([.real(Double(maxX)), .real(Double(maxY)), .real(Double(maxZ))])),
                ])),
                ("Position", .binary(posBytes)),
                ("Normal", .binary(normBytes)),
                ("TexCoord0Domain", .map([
                    ("Min", .array([.real(Double(minU)), .real(Double(minV))])),
                    ("Max", .array([.real(Double(maxU)), .real(Double(maxV))])),
                ])),
                ("TexCoord0", .binary(uvBytes)),
                ("TriangleList", .binary(triBytes)),
            ]

            if skin != nil, let skinJoints = sm.skinJoints, let skinWeights = sm.skinWeights {
                let weightBytes = try encodeVertexWeights(
                    vertCount: vertCount,
                    skinJoints: skinJoints,
                    skinWeights: skinWeights,
                    jointCount: jointCount
                )
                entries.append(("Weights", .binary(weightBytes)))
            }

            return .map(entries)
        }
        return .array(submeshMaps)
    }

    private static func encodeVertexWeights(
        vertCount: Int,
        skinJoints: [Int],
        skinWeights: [Float],
        jointCount: Int
    ) throws -> Data {
        guard skinJoints.count == vertCount * 4, skinWeights.count == vertCount * 4 else {
            throw AssetUploadError.malformedMesh(
                "Malformed skin weight buffer: expected \(vertCount * 4) joint/weight entries"
            )
        }
        guard jointCount > 0, jointCount <= 254 else {
            throw AssetUploadError.malformedMesh("Invalid skin joint count \(jointCount) (expected 1..254)")
        }

        var out = Data()
        out.reserveCapacity(vertCount * 12)
        for v in 0 ..< vertCount {
            var pairs: [(joint: Int, weight: Float)] = []
            pairs.reserveCapacity(4)
            for slot in 0 ..< 4 {
                let j = skinJoints[v * 4 + slot]
                let w = skinWeights[v * 4 + slot]
                guard w.isFinite, w >= 0 else {
                    throw AssetUploadError.malformedMesh("Invalid skin weight \(w) at vertex \(v)")
                }
                if w > 0 {
                    guard j >= 0, j < jointCount else {
                        throw AssetUploadError.malformedMesh("Skin joint index \(j) out of bounds for \(jointCount) joints")
                    }
                    pairs.append((j, w))
                }
            }
            pairs.sort { $0.weight > $1.weight }
            let sum = pairs.reduce(Float(0)) { $0 + $1.weight }
            var written = 0
            if sum > 1e-6 {
                for pair in pairs.prefix(4) {
                    let normW = max(0, min(1, pair.weight / sum))
                    let qW = max(1, min(65535, Int((normW * 65535).rounded())))
                    out.append(UInt8(pair.joint))
                    out.append(UInt8(qW & 0xFF))
                    out.append(UInt8((qW >> 8) & 0xFF))
                    written += 1
                }
            }
            if written < 4 {
                out.append(0xFF)
            }
        }
        return out
    }

    private static func encodePhysicsConvex(_ hull: MeshPhysicsConvexHull) throws -> LlsdValue {
        guard hull.min.count == 3, hull.max.count == 3 else {
            throw AssetUploadError.malformedMesh("Invalid physics_convex bounds (expected 3D Min/Max)")
        }
        guard hull.vertices.count >= 12, hull.vertices.count % 3 == 0 else {
            throw AssetUploadError.malformedMesh("physics_convex hull must contain at least 4 vertices")
        }
        let vertCount = hull.vertexCount
        guard vertCount <= 255 else {
            throw AssetUploadError.malformedMesh("physics_convex hull vertex count \(vertCount) exceeds 255")
        }
        let minX = hull.min[0], minY = hull.min[1], minZ = hull.min[2]
        var maxX = hull.max[0], maxY = hull.max[1], maxZ = hull.max[2]
        guard minX.isFinite, minY.isFinite, minZ.isFinite,
              maxX.isFinite, maxY.isFinite, maxZ.isFinite else {
            throw AssetUploadError.malformedMesh("Non-finite bounds in physics_convex hull")
        }
        if maxX - minX < 1e-6 { maxX = minX + 1e-4 }
        if maxY - minY < 1e-6 { maxY = minY + 1e-4 }
        if maxZ - minZ < 1e-6 { maxZ = minZ + 1e-4 }

        var quantizedVerts = Data(count: vertCount * 6)
        for i in 0 ..< vertCount {
            let x = hull.vertices[i * 3]
            let y = hull.vertices[i * 3 + 1]
            let z = hull.vertices[i * 3 + 2]
            guard x.isFinite, y.isFinite, z.isFinite else {
                throw AssetUploadError.malformedMesh("Non-finite vertex in physics_convex hull")
            }
            putU16(&quantizedVerts, offset: i * 6, quantize(x, min: minX, max: maxX))
            putU16(&quantizedVerts, offset: i * 6 + 2, quantize(y, min: minY, max: maxY))
            putU16(&quantizedVerts, offset: i * 6 + 4, quantize(z, min: minZ, max: maxZ))
        }
        let hullList = Data([UInt8(vertCount)])
        return .map([
            ("Min", .array([.real(Double(minX)), .real(Double(minY)), .real(Double(minZ))])),
            ("Max", .array([.real(Double(maxX)), .real(Double(maxY)), .real(Double(maxZ))])),
            ("BoundingVerts", .binary(quantizedVerts)),
            ("HullList", .binary(hullList)),
            ("Positions", .binary(quantizedVerts)),
        ])
    }

    private static func encodeSkin(_ skin: MeshSkin) throws -> LlsdValue {
        guard !skin.jointNames.isEmpty, skin.jointNames.count <= 254 else {
            throw AssetUploadError.malformedMesh("Skin joint count \(skin.jointNames.count) out of bounds (1..254)")
        }
        guard skin.bindShape.count == 16, skin.bindShape.allSatisfy(\.isFinite) else {
            throw AssetUploadError.malformedMesh("Skin bind_shape_matrix must contain 16 finite floats")
        }
        guard skin.inverseBind.count == skin.jointNames.count else {
            throw AssetUploadError.malformedMesh(
                "Skin inverse_bind_matrix count \(skin.inverseBind.count) does not match \(skin.jointNames.count) joints"
            )
        }
        for (idx, mat) in skin.inverseBind.enumerated() {
            guard mat.count == 16, mat.allSatisfy(\.isFinite) else {
                throw AssetUploadError.malformedMesh("Skin inverse_bind_matrix[\(idx)] must contain 16 finite floats")
            }
        }
        var entries: [(String, LlsdValue)] = [
            ("bind_shape_matrix", .array(skin.bindShape.map { .real(Double($0)) })),
            ("joint_names", .array(skin.jointNames.map { .string($0) })),
            ("inverse_bind_matrix", .array(skin.inverseBind.map { mat in
                .array(mat.map { .real(Double($0)) })
            })),
        ]
        if let altInverseBind = skin.altInverseBind {
            guard altInverseBind.count == skin.jointNames.count else {
                throw AssetUploadError.malformedMesh("Skin alt_inverse_bind_matrix count mismatch")
            }
            for (idx, mat) in altInverseBind.enumerated() {
                guard mat.count == 16, mat.allSatisfy(\.isFinite) else {
                    throw AssetUploadError.malformedMesh("Skin alt_inverse_bind_matrix[\(idx)] must contain 16 finite floats")
                }
            }
            entries.append(("alt_inverse_bind_matrix", .array(altInverseBind.map { mat in
                .array(mat.map { .real(Double($0)) })
            })))
        }
        if let pelvisOffset = skin.pelvisOffset {
            guard pelvisOffset.isFinite else {
                throw AssetUploadError.malformedMesh("Skin pelvis_offset must be finite")
            }
            entries.append(("pelvis_offset", .real(Double(pelvisOffset))))
        }
        return .map(entries)
    }

    /// The encoder's own Collada parser: raw positions as-authored (no axis
    /// or unit transform), normals NOT renormalized, computed only when the
    /// size mismatches. Distinct from `ColladaToGltfConverter.convert`.
    static func parseCollada(
        _ xmlBytes: Data,
        fileName: String = "mesh.dae",
        includeSkin: Bool = true
    ) throws -> ParsedModel {
        let doc = try ColladaMeshParser.parseXmlDocument(
            xmlBytes,
            wrapError: AssetUploadError.malformedMesh
        )
        let parseOptions = ColladaMeshParser.Options(
            scale: 1,
            rotateZUp: false,
            rotateXUp: false,
            mapVertexNormalAndUv: false,
            renormalizeProvidedNormals: false,
            zeroNormalFallback: SceneMath.Vec3(0, 0, 1)
        )
        let rawPrimitives = try ColladaMeshParser.parseGeometries(
            in: doc,
            options: parseOptions,
            wrapError: AssetUploadError.malformedMesh
        )
        let submeshes: [SubmeshInput]
        let skin: MeshSkin?
        if includeSkin {
            let skinResult = try ColladaMeshParser.parseSkins(
                in: doc,
                primitives: rawPrimitives,
                wrapError: AssetUploadError.malformedMesh
            )
            submeshes = skinResult.primitives.map(\.submesh)
            skin = skinResult.skin
        } else {
            submeshes = rawPrimitives.map(\.submesh)
            skin = nil
        }
        let modelName = fileName.split(separator: "/").last
            .map { String($0).split(separator: ".").dropLast().joined(separator: ".") }
            .flatMap { $0.isEmpty ? nil : $0 } ?? "ColladaMesh"
        return ParsedModel(name: modelName, submeshes: submeshes, skin: skin)
    }

    static func parseGlb(
        _ bytes: Data,
        fileName: String = "model.glb",
        includeSkin: Bool = true
    ) throws -> ParsedModel {
        guard bytes.count >= 20 else { throw AssetUploadError.malformedMesh("GLB file too small") }
        guard readUInt32LE(bytes, at: 0) == 0x46546C67 else {
            throw AssetUploadError.malformedMesh("Not a valid binary glTF (.glb) file")
        }
        var jsonChunkData: Data?
        var binChunk = Data()
        var pos = 12
        while pos + 8 <= bytes.count {
            let chunkLen = Int(readUInt32LE(bytes, at: pos))
            let chunkType = readUInt32LE(bytes, at: pos + 4)
            guard chunkLen >= 0 && chunkLen <= bytes.count - (pos + 8) else {
                throw AssetUploadError.malformedMesh("Truncated GLB chunk")
            }
            let chunkData = bytes.subdata(in: (pos + 8) ..< (pos + 8 + chunkLen))
            if chunkType == 0x4E4F534A {
                jsonChunkData = chunkData
            } else if chunkType == 0x004E4942 {
                binChunk = chunkData
            }
            pos += 8 + chunkLen
        }
        guard let jsonChunkData else {
            throw AssetUploadError.malformedMesh("GLB missing JSON chunk")
        }
        guard let root = try? JSONSerialization.jsonObject(with: jsonChunkData) as? [String: Any] else {
            throw AssetUploadError.malformedMesh("Not a valid glTF JSON document")
        }
        return try parseGltfDocument(root, buffers: [binChunk], fileName: fileName, includeSkin: includeSkin)
    }

    /// Parse a standalone `.gltf` JSON file whose `buffers[].uri` uses embedded
    /// base64 `data:` URIs. External `.bin` buffers throw — the file is not
    /// self-contained (export as binary .glb or embedded .gltf).
    static func parseGltfJson(
        _ bytes: Data,
        fileName: String = "model.gltf",
        includeSkin: Bool = true
    ) throws -> ParsedModel {
        guard let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            throw AssetUploadError.malformedMesh("Not a valid glTF JSON document")
        }
        let buffersArr = root["buffers"] as? [[String: Any]] ?? []
        var decodedBuffers: [Data] = []
        for elem in buffersArr {
            let uri = elem["uri"] as? String ?? ""
            let marker = ";base64,"
            guard uri.hasPrefix("data:"), let idx = uri.range(of: marker) else {
                throw AssetUploadError.malformedMesh(
                    "External .bin buffers in .gltf files are not self-contained. Export as binary .glb or embedded .gltf."
                )
            }
            let b64 = String(uri[idx.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let decoded = Data(base64Encoded: b64) else {
                throw AssetUploadError.malformedMesh("Invalid base64 buffer in .gltf file")
            }
            decodedBuffers.append(decoded)
        }
        return try parseGltfDocument(root, buffers: decodedBuffers, fileName: fileName, includeSkin: includeSkin)
    }

    private static func parseGltfDocument(
        _ root: [String: Any],
        buffers: [Data],
        fileName: String,
        includeSkin: Bool
    ) throws -> ParsedModel {
        let accessors = root["accessors"] as? [[String: Any]] ?? []
        let bufferViews = root["bufferViews"] as? [[String: Any]] ?? []
        let meshes = root["meshes"] as? [[String: Any]] ?? []
        var submeshes: [SubmeshInput] = []

        func parseNonNegativeInt(_ dict: [String: Any], key: String, default defaultValue: Int) throws -> Int {
            guard let raw = dict[key] else { return defaultValue }
            guard let value = raw as? Int, value >= 0 else {
                throw AssetUploadError.malformedMesh("Invalid negative or non-integer glTF field '\(key)'")
            }
            return value
        }

        func readFloats(_ accessorIdx: Int, components: Int) throws -> [Float] {
            guard components > 0 else {
                throw AssetUploadError.malformedMesh("Invalid glTF component count \(components)")
            }
            guard accessorIdx >= 0, accessorIdx < accessors.count else {
                throw AssetUploadError.malformedMesh("glTF accessor index \(accessorIdx) out of bounds")
            }
            let acc = accessors[accessorIdx]
            guard let bvIdx = acc["bufferView"] as? Int, bvIdx >= 0, bvIdx < bufferViews.count else {
                throw AssetUploadError.malformedMesh("glTF bufferView index out of bounds")
            }
            let bv = bufferViews[bvIdx]
            let bufIdx = try parseNonNegativeInt(bv, key: "buffer", default: 0)
            guard bufIdx < buffers.count else {
                throw AssetUploadError.malformedMesh("glTF buffer index \(bufIdx) out of bounds")
            }
            let bin = buffers[bufIdx]
            let viewOffset = try parseNonNegativeInt(bv, key: "byteOffset", default: 0)
            if bv["byteLength"] != nil {
                _ = try parseNonNegativeInt(bv, key: "byteLength", default: 0)
            }
            let accOffset = try parseNonNegativeInt(acc, key: "byteOffset", default: 0)
            let elementSize = components * 4
            let byteStride: Int
            if let rawStride = bv["byteStride"] {
                guard let parsedStride = rawStride as? Int, parsedStride >= elementSize else {
                    throw AssetUploadError.malformedMesh("Invalid glTF byteStride")
                }
                byteStride = parsedStride
            } else {
                byteStride = elementSize
            }
            guard let count = acc["count"] as? Int, count >= 0 else {
                throw AssetUploadError.malformedMesh("Invalid glTF accessor count")
            }
            guard count <= maxGltfVertexCount else {
                throw AssetUploadError.malformedMesh("glTF vertex count \(count) exceeds maximum allowed (\(maxGltfVertexCount))")
            }
            let (startOffset, startOverflow) = viewOffset.addingReportingOverflow(accOffset)
            guard !startOverflow, startOffset >= 0, startOffset <= bin.count else {
                throw AssetUploadError.malformedMesh("glTF accessor byteOffset out of buffer bounds")
            }
            if count == 0 { return [] }
            let (span, mulOverflow) = (count - 1).multipliedReportingOverflow(by: byteStride)
            guard !mulOverflow else {
                throw AssetUploadError.malformedMesh("glTF accessor byte span overflow")
            }
            let (lastStart, addOverflow1) = startOffset.addingReportingOverflow(span)
            guard !addOverflow1 else {
                throw AssetUploadError.malformedMesh("glTF accessor byte offset overflow")
            }
            let (requiredEnd, addOverflow2) = lastStart.addingReportingOverflow(elementSize)
            guard !addOverflow2, requiredEnd <= bin.count else {
                throw AssetUploadError.malformedMesh("glTF accessor exceeds available buffer byteLength")
            }

            var out = [Float](repeating: 0, count: count * components)
            for i in 0 ..< count {
                let base = startOffset + i * byteStride
                for c in 0 ..< components {
                    let value = readFloat32LE(bin, at: base + c * 4)
                    guard value.isFinite else {
                        throw AssetUploadError.malformedMesh("Non-finite float value in glTF buffer")
                    }
                    out[i * components + c] = value
                }
            }
            return out
        }

        func readIndices(_ accessorIdx: Int) throws -> [Int] {
            guard accessorIdx >= 0, accessorIdx < accessors.count else {
                throw AssetUploadError.malformedMesh("glTF index accessor \(accessorIdx) out of bounds")
            }
            let acc = accessors[accessorIdx]
            guard let bvIdx = acc["bufferView"] as? Int, bvIdx >= 0, bvIdx < bufferViews.count else {
                throw AssetUploadError.malformedMesh("glTF index bufferView out of bounds")
            }
            let bv = bufferViews[bvIdx]
            let bufIdx = try parseNonNegativeInt(bv, key: "buffer", default: 0)
            guard bufIdx < buffers.count else {
                throw AssetUploadError.malformedMesh("glTF index buffer \(bufIdx) out of bounds")
            }
            let bin = buffers[bufIdx]
            let viewOffset = try parseNonNegativeInt(bv, key: "byteOffset", default: 0)
            if bv["byteLength"] != nil {
                _ = try parseNonNegativeInt(bv, key: "byteLength", default: 0)
            }
            let accOffset = try parseNonNegativeInt(acc, key: "byteOffset", default: 0)
            guard let count = acc["count"] as? Int, count >= 0 else {
                throw AssetUploadError.malformedMesh("Invalid glTF index accessor count")
            }
            guard count <= maxGltfIndexCount else {
                throw AssetUploadError.malformedMesh("glTF index count \(count) exceeds maximum allowed (\(maxGltfIndexCount))")
            }
            guard let compType = acc["componentType"] as? Int else {
                throw AssetUploadError.malformedMesh("Missing glTF index componentType")
            }
            let elemBytes: Int
            switch compType {
            case 5121: elemBytes = 1
            case 5123: elemBytes = 2
            case 5125: elemBytes = 4
            default:
                throw AssetUploadError.malformedMesh("Unsupported glTF index componentType \(compType)")
            }
            let (startOffset, startOverflow) = viewOffset.addingReportingOverflow(accOffset)
            guard !startOverflow, startOffset >= 0, startOffset <= bin.count else {
                throw AssetUploadError.malformedMesh("glTF index accessor byteOffset out of buffer bounds")
            }
            let (byteSpan, mulOverflow) = count.multipliedReportingOverflow(by: elemBytes)
            guard !mulOverflow else {
                throw AssetUploadError.malformedMesh("glTF index accessor byte span overflow")
            }
            let (requiredEnd, endOverflow) = startOffset.addingReportingOverflow(byteSpan)
            guard !endOverflow, requiredEnd <= bin.count else {
                throw AssetUploadError.malformedMesh("glTF index accessor exceeds available buffer byteLength")
            }

            var out = [Int](repeating: 0, count: count)
            for i in 0 ..< count {
                switch compType {
                case 5121:
                    out[i] = Int(bin[startOffset + i])
                case 5123:
                    out[i] = Int(readUInt16LE(bin, at: startOffset + i * 2))
                case 5125:
                    let raw = readUInt32LE(bin, at: startOffset + i * 4)
                    guard let parsed = Int(exactly: raw) else {
                        throw AssetUploadError.malformedMesh("glTF UNSIGNED_INT index \(raw) out of range")
                    }
                    out[i] = parsed
                default:
                    break
                }
            }
            return out
        }

        func readJointsVec4(_ accessorIdx: Int, expectedCount: Int) throws -> [Int] {
            guard accessorIdx >= 0, accessorIdx < accessors.count else {
                throw AssetUploadError.malformedMesh("glTF JOINTS_0 accessor \(accessorIdx) out of bounds")
            }
            let acc = accessors[accessorIdx]
            guard let bvIdx = acc["bufferView"] as? Int, bvIdx >= 0, bvIdx < bufferViews.count else {
                throw AssetUploadError.malformedMesh("glTF JOINTS_0 bufferView out of bounds")
            }
            let bv = bufferViews[bvIdx]
            let bufIdx = try parseNonNegativeInt(bv, key: "buffer", default: 0)
            guard bufIdx < buffers.count else {
                throw AssetUploadError.malformedMesh("glTF JOINTS_0 buffer \(bufIdx) out of bounds")
            }
            let bin = buffers[bufIdx]
            let viewOffset = try parseNonNegativeInt(bv, key: "byteOffset", default: 0)
            let accOffset = try parseNonNegativeInt(acc, key: "byteOffset", default: 0)
            guard let count = acc["count"] as? Int, count == expectedCount else {
                throw AssetUploadError.malformedMesh("glTF JOINTS_0 count mismatch")
            }
            guard let compType = acc["componentType"] as? Int else {
                throw AssetUploadError.malformedMesh("Missing glTF JOINTS_0 componentType")
            }
            let compBytes: Int
            switch compType {
            case 5121: compBytes = 1
            case 5123: compBytes = 2
            default:
                throw AssetUploadError.malformedMesh("Unsupported glTF JOINTS_0 componentType \(compType)")
            }
            let elementSize = 4 * compBytes
            let byteStride: Int
            if let rawStride = bv["byteStride"] {
                guard let parsedStride = rawStride as? Int, parsedStride >= elementSize else {
                    throw AssetUploadError.malformedMesh("Invalid glTF JOINTS_0 byteStride")
                }
                byteStride = parsedStride
            } else {
                byteStride = elementSize
            }
            let (startOffset, startOverflow) = viewOffset.addingReportingOverflow(accOffset)
            guard !startOverflow, startOffset >= 0, startOffset <= bin.count else {
                throw AssetUploadError.malformedMesh("glTF JOINTS_0 byteOffset out of bounds")
            }
            if count == 0 { return [] }
            let (span, mulOverflow) = (count - 1).multipliedReportingOverflow(by: byteStride)
            guard !mulOverflow else { throw AssetUploadError.malformedMesh("glTF JOINTS_0 span overflow") }
            let (lastStart, addOverflow1) = startOffset.addingReportingOverflow(span)
            guard !addOverflow1 else { throw AssetUploadError.malformedMesh("glTF JOINTS_0 offset overflow") }
            let (requiredEnd, addOverflow2) = lastStart.addingReportingOverflow(elementSize)
            guard !addOverflow2, requiredEnd <= bin.count else {
                throw AssetUploadError.malformedMesh("glTF JOINTS_0 exceeds buffer byteLength")
            }
            var out = [Int](repeating: 0, count: count * 4)
            for i in 0 ..< count {
                let base = startOffset + i * byteStride
                for c in 0 ..< 4 {
                    if compType == 5121 {
                        out[i * 4 + c] = Int(bin[base + c])
                    } else {
                        out[i * 4 + c] = Int(readUInt16LE(bin, at: base + c * 2))
                    }
                }
            }
            return out
        }

        func readWeightsVec4(_ accessorIdx: Int, expectedCount: Int) throws -> [Float] {
            guard accessorIdx >= 0, accessorIdx < accessors.count else {
                throw AssetUploadError.malformedMesh("glTF WEIGHTS_0 accessor \(accessorIdx) out of bounds")
            }
            let acc = accessors[accessorIdx]
            guard let bvIdx = acc["bufferView"] as? Int, bvIdx >= 0, bvIdx < bufferViews.count else {
                throw AssetUploadError.malformedMesh("glTF WEIGHTS_0 bufferView out of bounds")
            }
            let bv = bufferViews[bvIdx]
            let bufIdx = try parseNonNegativeInt(bv, key: "buffer", default: 0)
            guard bufIdx < buffers.count else {
                throw AssetUploadError.malformedMesh("glTF WEIGHTS_0 buffer \(bufIdx) out of bounds")
            }
            let bin = buffers[bufIdx]
            let viewOffset = try parseNonNegativeInt(bv, key: "byteOffset", default: 0)
            let accOffset = try parseNonNegativeInt(acc, key: "byteOffset", default: 0)
            guard let count = acc["count"] as? Int, count == expectedCount else {
                throw AssetUploadError.malformedMesh("glTF WEIGHTS_0 count mismatch")
            }
            guard let compType = acc["componentType"] as? Int else {
                throw AssetUploadError.malformedMesh("Missing glTF WEIGHTS_0 componentType")
            }
            let compBytes: Int
            switch compType {
            case 5121: compBytes = 1
            case 5123: compBytes = 2
            case 5126: compBytes = 4
            default:
                throw AssetUploadError.malformedMesh("Unsupported glTF WEIGHTS_0 componentType \(compType)")
            }
            let elementSize = 4 * compBytes
            let byteStride: Int
            if let rawStride = bv["byteStride"] {
                guard let parsedStride = rawStride as? Int, parsedStride >= elementSize else {
                    throw AssetUploadError.malformedMesh("Invalid glTF WEIGHTS_0 byteStride")
                }
                byteStride = parsedStride
            } else {
                byteStride = elementSize
            }
            let (startOffset, startOverflow) = viewOffset.addingReportingOverflow(accOffset)
            guard !startOverflow, startOffset >= 0, startOffset <= bin.count else {
                throw AssetUploadError.malformedMesh("glTF WEIGHTS_0 byteOffset out of bounds")
            }
            if count == 0 { return [] }
            let (span, mulOverflow) = (count - 1).multipliedReportingOverflow(by: byteStride)
            guard !mulOverflow else { throw AssetUploadError.malformedMesh("glTF WEIGHTS_0 span overflow") }
            let (lastStart, addOverflow1) = startOffset.addingReportingOverflow(span)
            guard !addOverflow1 else { throw AssetUploadError.malformedMesh("glTF WEIGHTS_0 offset overflow") }
            let (requiredEnd, addOverflow2) = lastStart.addingReportingOverflow(elementSize)
            guard !addOverflow2, requiredEnd <= bin.count else {
                throw AssetUploadError.malformedMesh("glTF WEIGHTS_0 exceeds buffer byteLength")
            }
            var out = [Float](repeating: 0, count: count * 4)
            for i in 0 ..< count {
                let base = startOffset + i * byteStride
                for c in 0 ..< 4 {
                    let value: Float
                    switch compType {
                    case 5121:
                        value = Float(bin[base + c]) / 255.0
                    case 5123:
                        value = Float(readUInt16LE(bin, at: base + c * 2)) / 65535.0
                    default:
                        value = readFloat32LE(bin, at: base + c * 4)
                    }
                    guard value.isFinite, value >= 0 else {
                        throw AssetUploadError.malformedMesh("Invalid glTF WEIGHTS_0 value")
                    }
                    out[i * 4 + c] = value
                }
            }
            return out
        }

        var parsedSkin: MeshSkin?
        if includeSkin, let skinsArr = root["skins"] as? [[String: Any]], let firstSkin = skinsArr.first {
            let nodes = root["nodes"] as? [[String: Any]] ?? []
            guard let jointNodeIndices = firstSkin["joints"] as? [Int], !jointNodeIndices.isEmpty else {
                throw AssetUploadError.malformedMesh("glTF skin has no joints")
            }
            guard jointNodeIndices.count <= 254 else {
                throw AssetUploadError.malformedMesh("glTF skin joint count \(jointNodeIndices.count) exceeds maximum (254)")
            }
            var jointNames: [String] = []
            jointNames.reserveCapacity(jointNodeIndices.count)
            for nodeIdx in jointNodeIndices {
                guard nodeIdx >= 0, nodeIdx < nodes.count else {
                    throw AssetUploadError.malformedMesh("glTF skin joint node index \(nodeIdx) out of bounds")
                }
                let rawName = (nodes[nodeIdx]["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                jointNames.append((rawName?.isEmpty == false ? rawName : nil) ?? "Joint_\(nodeIdx)")
            }

            let identityMat4: [Float] = [
                1, 0, 0, 0,
                0, 1, 0, 0,
                0, 0, 1, 0,
                0, 0, 0, 1,
            ]
            var inverseBinds: [[Float]] = []
            if let rawIbm = firstSkin["inverseBindMatrices"] {
                guard let ibmIdx = rawIbm as? Int else {
                    throw AssetUploadError.malformedMesh("Invalid glTF skin inverseBindMatrices accessor")
                }
                let rawFloats = try readFloats(ibmIdx, components: 16)
                guard rawFloats.count == jointNames.count * 16 else {
                    throw AssetUploadError.malformedMesh("glTF inverseBindMatrices count mismatch")
                }
                inverseBinds.reserveCapacity(jointNames.count)
                for j in 0 ..< jointNames.count {
                    inverseBinds.append(Array(rawFloats[(j * 16) ..< ((j + 1) * 16)]))
                }
            } else {
                inverseBinds = Array(repeating: identityMat4, count: jointNames.count)
            }

            let bindShape: [Float]
            if let extras = firstSkin["extras"] as? [String: Any],
               let rawBind = extras["bindShapeMatrix"] as? [NSNumber],
               rawBind.count == 16 {
                let parsed = rawBind.map(\.floatValue)
                guard parsed.allSatisfy(\.isFinite) else {
                    throw AssetUploadError.malformedMesh("Non-finite glTF bindShapeMatrix")
                }
                bindShape = parsed
            } else {
                bindShape = identityMat4
            }

            parsedSkin = MeshSkin(
                jointNames: jointNames,
                bindShape: bindShape,
                inverseBind: inverseBinds
            )
        }

        for (mIdx, mObj) in meshes.enumerated() {
            let mName = mObj["name"] as? String ?? "Mesh #\(mIdx)"
            let primitives = mObj["primitives"] as? [[String: Any]] ?? []
            for (pIdx, pObj) in primitives.enumerated() {
                guard let attrs = pObj["attributes"] as? [String: Any],
                      let posIdx = attrs["POSITION"] as? Int else { continue }
                let positions = try readFloats(posIdx, components: 3)
                let vertCount = positions.count / 3
                let indices: [Int]
                if let rawIdx = pObj["indices"] {
                    guard let idxAccessor = rawIdx as? Int else {
                        throw AssetUploadError.malformedMesh("Invalid glTF primitive indices accessor")
                    }
                    indices = try readIndices(idxAccessor)
                } else {
                    indices = Array(0 ..< vertCount)
                }
                for idx in indices {
                    guard idx >= 0 && idx < vertCount else {
                        throw AssetUploadError.malformedMesh("glTF vertex index \(idx) out of bounds for \(vertCount) vertices")
                    }
                }
                let normals: [Float]
                if let rawNorm = attrs["NORMAL"] {
                    guard let normIdx = rawNorm as? Int else {
                        throw AssetUploadError.malformedMesh("Invalid glTF NORMAL accessor")
                    }
                    normals = try readFloats(normIdx, components: 3)
                } else {
                    normals = computeNormals(positions, indices: indices)
                }
                let uvs: [Float]
                if let rawUv = attrs["TEXCOORD_0"] {
                    guard let uvIdx = rawUv as? Int else {
                        throw AssetUploadError.malformedMesh("Invalid glTF TEXCOORD_0 accessor")
                    }
                    uvs = try readFloats(uvIdx, components: 2)
                } else {
                    uvs = [Float](repeating: 0, count: vertCount * 2)
                }

                var skinJoints: [Int]?
                var skinWeights: [Float]?
                if includeSkin, let skin = parsedSkin,
                   let rawJoints = attrs["JOINTS_0"],
                   let rawWeights = attrs["WEIGHTS_0"] {
                    guard let jointsIdx = rawJoints as? Int,
                          let weightsIdx = rawWeights as? Int else {
                        throw AssetUploadError.malformedMesh("Invalid glTF JOINTS_0 or WEIGHTS_0 accessor")
                    }
                    let parsedJoints = try readJointsVec4(jointsIdx, expectedCount: vertCount)
                    let parsedWeights = try readWeightsVec4(weightsIdx, expectedCount: vertCount)
                    let jointLimit = skin.jointNames.count
                    for i in 0 ..< (vertCount * 4) where parsedWeights[i] > 0 {
                        guard parsedJoints[i] >= 0, parsedJoints[i] < jointLimit else {
                            throw AssetUploadError.malformedMesh(
                                "glTF JOINTS_0 index \(parsedJoints[i]) out of bounds for \(jointLimit) joints"
                            )
                        }
                    }
                    skinJoints = parsedJoints
                    skinWeights = parsedWeights
                }

                submeshes.append(SubmeshInput(
                    name: "\(mName) #\(pIdx)",
                    positions: positions,
                    normals: normals,
                    uvs: uvs,
                    indices: indices,
                    skinJoints: skinJoints,
                    skinWeights: skinWeights
                ))
            }
        }
        let modelName = fileName.split(separator: "/").last
            .map { String($0).split(separator: ".").dropLast().joined(separator: ".") }
            .flatMap { $0.isEmpty ? nil : $0 } ?? "GltfMesh"
        return ParsedModel(name: modelName, submeshes: submeshes, skin: parsedSkin)
    }

    // MARK: - Encoder's computeNormals (trunk spelling: zero-length -> z = 1 only)

    // Cycle 460: central SceneMath (Android PR #116);
    // MeshUpload fallback is +Z, eps 1e-12 (old spelling
    // set only z=1; central fallback replaces triple).
    static func computeNormals(_ p: [Float], indices idx: [Int]) -> [Float] {
        SceneMath.computeSmoothNormals(
            positions: p, indices: idx,
            eps: 1e-12, fallback: SceneMath.Vec3(0, 0, 1)
        )
    }

    // MARK: - Quantize / deflate

    private static func quantize(_ v: Float, min minV: Float, max maxV: Float) -> Int {
        let span = maxV - minV
        guard span > 1e-7 else { return 0 }
        let clamped = max(0, min(1, (v - minV) / span))
        return max(0, min(65535, Int((clamped * 65535).rounded())))
    }

    private static func putU16(_ dst: inout Data, offset: Int, _ v: Int) {
        guard offset + 2 <= dst.count else { return }
        dst[offset] = UInt8(v & 0xFF)
        dst[offset + 1] = UInt8((v >> 8) & 0xFF)
    }

    private static func deflate(_ raw: Data) throws -> Data {
        #if os(Linux)
            // Pure-Swift RFC 1950 zlib stream with uncompressed DEFLATE stored blocks
            // so Linux SwiftPM tests produce valid zlib payloads without C dependencies.
            return encodeZlibStored(raw)
        #else
            do {
                // `compressed(using:)` is an NSData method, NOT a Data method:
                // `raw.compressed(using:)` does not exist on the runner's Swift
                // (run 126, step 7). The NSData form is the only call, and it
                // yields NSData — the `as Data` bridge is what makes the
                // `-> Data` return typecheck (run 125 failed without it).
                return try (raw as NSData).compressed(using: .zlib) as Data
            } catch {
                throw AssetUploadError.malformedMesh("zlib deflate failed")
            }
        #endif
    }

    #if os(Linux)
        private static func encodeZlibStored(_ raw: Data) -> Data {
            var out = Data([0x78, 0x01])
            let maxBlock = 65535
            var offset = 0
            if raw.isEmpty {
                out.append(contentsOf: [0x01, 0x00, 0x00, 0xFF, 0xFF])
            } else {
                while offset < raw.count {
                    let len = min(maxBlock, raw.count - offset)
                    let isFinal: UInt8 = (offset + len == raw.count) ? 0x01 : 0x00
                    let uLen = UInt16(len)
                    let nLen = ~uLen
                    out.append(isFinal)
                    out.append(UInt8(uLen & 0xFF))
                    out.append(UInt8((uLen >> 8) & 0xFF))
                    out.append(UInt8(nLen & 0xFF))
                    out.append(UInt8((nLen >> 8) & 0xFF))
                    out.append(raw[offset ..< (offset + len)])
                    offset += len
                }
            }
            var s1: UInt32 = 1
            var s2: UInt32 = 0
            for byte in raw {
                s1 = (s1 + UInt32(byte)) % 65521
                s2 = (s2 + s1) % 65521
            }
            let adler = (s2 << 16) | s1
            out.append(UInt8((adler >> 24) & 0xFF))
            out.append(UInt8((adler >> 16) & 0xFF))
            out.append(UInt8((adler >> 8) & 0xFF))
            out.append(UInt8(adler & 0xFF))
            return out
        }
    #endif
}

// MARK: - LLSD binary encoding (trunk `LlsdBinary.encode`, no sentinel)

/// The LLSD values `encodeToLlMesh` feeds: Int, Double, String, ByteArray,
/// List, Map. Order is insertion order (the header and submesh maps are
/// order-significant for the grid's LLMesh reader).
enum LlsdValue {
    case nullValue
    case bool(Bool)
    case int(Int)
    case real(Double)
    case uuid(UUID)
    case binary(Data)
    case string(String)
    case array([LlsdValue])
    case map([(String, LlsdValue)])
}

enum LlsdBinary {
    static func encode(_ value: LlsdValue) -> Data {
        var out = Data()
        write(value, into: &out)
        return out
    }

    private static func write(_ v: LlsdValue, into out: inout Data) {
        switch v {
        case .nullValue:
            out.append(UInt8(ascii: "!"))
        case let .bool(b):
            out.append(UInt8(ascii: b ? "1" : "0"))
        case let .int(i):
            out.append(UInt8(ascii: "i"))
            appendInt32BE(Int32(truncatingIfNeeded: i), into: &out)
        case let .real(d):
            out.append(UInt8(ascii: "r"))
            appendUInt64BE(d.bitPattern, into: &out)
        case let .uuid(u):
            out.append(UInt8(ascii: "u"))
            var uuid = u.uuid
            withUnsafeBytes(of: &uuid) { out.append(contentsOf: $0) }
        case let .binary(data):
            out.append(UInt8(ascii: "b"))
            appendInt32BE(Int32(data.count), into: &out)
            out.append(data)
        case let .string(s):
            let bytes = s.data(using: .utf8) ?? Data()
            out.append(UInt8(ascii: "s"))
            appendInt32BE(Int32(bytes.count), into: &out)
            out.append(bytes)
        case let .array(items):
            out.append(UInt8(ascii: "["))
            appendInt32BE(Int32(items.count), into: &out)
            for item in items { write(item, into: &out) }
            out.append(UInt8(ascii: "]"))
        case let .map(entries):
            out.append(UInt8(ascii: "{"))
            appendInt32BE(Int32(entries.count), into: &out)
            for (key, value) in entries {
                let kb = key.data(using: .utf8) ?? Data()
                out.append(UInt8(ascii: "k"))
                appendInt32BE(Int32(kb.count), into: &out)
                out.append(kb)
                write(value, into: &out)
            }
            out.append(UInt8(ascii: "}"))
        }
    }

    private static func appendInt32BE(_ v: Int32, into out: inout Data) {
        var be = v.bigEndian
        out.append(Data(bytes: &be, count: 4))
    }

    private static func appendUInt64BE(_ v: UInt64, into out: inout Data) {
        var be = v.bigEndian
        out.append(Data(bytes: &be, count: 8))
    }
}
