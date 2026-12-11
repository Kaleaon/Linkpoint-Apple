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

import Compression
import Foundation

struct SubmeshInput {
    let name: String
    let positions: [Float]
    let normals: [Float]
    let uvs: [Float]
    let indices: [Int]
}

struct ParsedModel {
    let name: String
    let submeshes: [SubmeshInput]

    var totalTriangles: Int { submeshes.reduce(0) { $0 + $1.indices.count / 3 } }
    var totalVertices: Int { submeshes.reduce(0) { $0 + $1.positions.count / 3 } }
}

/// Parses Collada (`.dae`) and binary glTF 2.0 (`.glb`) 3D models into
/// submeshes and encodes them into the Second Life / OpenSim `LLMesh`
/// binary format (trunk `MeshUploadEncoder`).
enum MeshUploadEncoder {
    /// Parse a `.glb` (magic `glTF`), `.gltf` (glTF 2.0 JSON), or `.dae`
    /// (Collada XML) payload into normalized submeshes.
    static func parseModel(_ bytes: Data, fileName: String = "mesh.dae") throws -> ParsedModel {
        let isGlb = bytes.count >= 12 && bytes[0] == 0x67 && bytes[1] == 0x6C && bytes[2] == 0x54 && bytes[3] == 0x46
        let lower = fileName.lowercased()
        let startsWithJson = bytes.first(where: { !Character(UnicodeScalar($0)).isWhitespace }) == UInt8(ascii: "{")
        if isGlb || lower.hasSuffix(".glb") {
            return try parseGlb(bytes, fileName: fileName)
        } else if lower.hasSuffix(".gltf") || startsWithJson {
            return try parseGltfJson(bytes, fileName: fileName)
        } else {
            return try parseCollada(bytes, fileName: fileName)
        }
    }

    /// Encode `ParsedModel` into a Second Life / OpenSim `LLMesh` binary asset.
    static func encodeToLlMesh(_ model: ParsedModel) throws -> Data {
        guard !model.submeshes.isEmpty else {
            throw AssetUploadError.malformedMesh("Model contains no triangle geometry")
        }
        let submeshMaps: [LlsdValue] = try model.submeshes.map { sm in
            let vertCount = sm.positions.count / 3
            guard vertCount > 0 && vertCount <= 65535 else {
                throw AssetUploadError.malformedMesh("Submesh vertex count \(vertCount) out of bounds (1..65535)")
            }
            guard sm.indices.count >= 3 else {
                throw AssetUploadError.malformedMesh("Submesh has no triangles")
            }

            var minX = Float.infinity, minY = Float.infinity, minZ = Float.infinity
            var maxX = -Float.infinity, maxY = -Float.infinity, maxZ = -Float.infinity
            for i in 0 ..< vertCount {
                let x = sm.positions[i * 3], y = sm.positions[i * 3 + 1], z = sm.positions[i * 3 + 2]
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

            return .map([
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
            ])
        }

        let highBlock = try deflate(LlsdBinary.encode(.array(submeshMaps)))
        let header = LlsdBinary.encode(.map([
            ("version", .int(1)),
            ("creator", .string("Linkpoint Mesh Uploader")),
            ("high_lod", .map([("offset", .int(0)), ("size", .int(highBlock.count))])),
        ]))
        return header + highBlock
    }

    /// The encoder's own Collada parser: raw positions as-authored (no axis
    /// or unit transform), normals NOT renormalized, computed only when the
    /// size mismatches. Distinct from `ColladaToGltfConverter.convert`.
    static func parseCollada(_ xmlBytes: Data, fileName: String = "mesh.dae") throws -> ParsedModel {
        let headText = String(decoding: xmlBytes.prefix(8192), as: UTF8.self).uppercased()
        if headText.contains("<!DOCTYPE") || headText.contains("<!ENTITY") {
            throw AssetUploadError.malformedMesh("Invalid Collada (.dae) XML: DOCTYPE / ENTITY declarations are not allowed")
        }
        let doc: XmlElement
        do {
            doc = try XmlElement.parse(xmlBytes)
        } catch {
            throw AssetUploadError.malformedMesh("Invalid Collada (.dae) XML: \(error.localizedDescription)")
        }
        var submeshes: [SubmeshInput] = []
        let geometries = doc.descendants(named: "geometry")
        for (gIdx, geomEl) in geometries.enumerated() {
            let geomName = geomEl.attributes["name"].flatMap { $0.isEmpty ? nil : $0 }
                ?? geomEl.attributes["id"].flatMap { $0.isEmpty ? nil : $0 }
                ?? "Geometry #\(gIdx)"
            guard let meshEl = geomEl.firstChild(named: "mesh") else { continue }

            var floatArrays: [String: (values: [Float], stride: Int)] = [:]
            for src in meshEl.children(named: "source") {
                guard let srcId = src.attributes["id"], !srcId.isEmpty,
                      let fa = src.firstChild(named: "float_array") else { continue }
                let floats = parseFloatList(fa.text)
                let accessor = src.firstChild(named: "technique_common")?.firstChild(named: "accessor")
                let stride = accessor?.attributes["stride"].flatMap(Int.init) ?? 3
                if !floats.isEmpty { floatArrays[srcId] = (floats, stride) }
            }

            var vertexPosMap: [String: String] = [:]
            for vertsEl in meshEl.children(named: "vertices") {
                guard let vid = vertsEl.attributes["id"], !vid.isEmpty else { continue }
                for inp in vertsEl.children(named: "input") {
                    guard inp.attributes["semantic"] == "POSITION",
                          let refRaw = inp.attributes["source"], !refRaw.isEmpty else { continue }
                    let ref = refRaw.hasPrefix("#") ? String(refRaw.dropFirst()) : refRaw
                    vertexPosMap[vid] = ref
                }
            }

            let primGroups = meshEl.children(named: "triangles") + meshEl.children(named: "polylist")
            for (pIdx, pg) in primGroups.enumerated() {
                let inputs = pg.children(named: "input")
                guard !inputs.isEmpty else { continue }
                var maxOffset = 0
                var posSrcId: String?; var posOffset = -1
                var normSrcId: String?; var normOffset = -1
                var uvSrcId: String?; var uvOffset = -1
                for inp in inputs {
                    let sem = inp.attributes["semantic"] ?? ""
                    let off = inp.attributes["offset"].flatMap(Int.init) ?? 0
                    maxOffset = max(maxOffset, off)
                    let rawSrcRaw = inp.attributes["source"] ?? ""
                    let rawSrc = rawSrcRaw.hasPrefix("#") ? String(rawSrcRaw.dropFirst()) : rawSrcRaw
                    switch sem {
                    case "VERTEX": posSrcId = vertexPosMap[rawSrc] ?? rawSrc; posOffset = off
                    case "POSITION": posSrcId = rawSrc; posOffset = off
                    case "NORMAL": normSrcId = rawSrc; normOffset = off
                    case "TEXCOORD": if uvSrcId == nil { uvSrcId = rawSrc; uvOffset = off }
                    default: break
                    }
                }
                guard let posSrcId, let posData = floatArrays[posSrcId] else { continue }
                let normData = normSrcId.flatMap { floatArrays[$0] }
                let uvData = uvSrcId.flatMap { floatArrays[$0] }
                let stride = maxOffset + 1

                let rawIndices = parseIntList(pg.firstChild(named: "p")?.text ?? "")
                guard rawIndices.count >= stride * 3 else { continue }
                let vcountList: [Int] = pg.name == "polylist"
                    ? parseIntList(pg.firstChild(named: "vcount")?.text ?? "") : []

                let cornerCount = rawIndices.count / stride
                var triCorners: [Int] = []
                if vcountList.isEmpty {
                    for c in 0 ..< (cornerCount - (cornerCount % 3)) { triCorners.append(c) }
                } else {
                    var cursor = 0
                    for vc in vcountList {
                        if cursor + vc > cornerCount { break }
                        if vc >= 3 {
                            for k in 1 ..< (vc - 1) {
                                triCorners.append(cursor)
                                triCorners.append(cursor + k)
                                triCorners.append(cursor + k + 1)
                            }
                        }
                        cursor += vc
                    }
                }
                guard triCorners.count >= 3 else { continue }

                var vertKeyMap: [String: Int] = [:]
                var outPos: [Float] = []
                var outNorm: [Float] = []
                var outUv: [Float] = []
                var outIdx: [Int] = Array(repeating: 0, count: triCorners.count)

                for (i, corner) in triCorners.enumerated() {
                    let base = corner * stride
                    let pi = rawIndices[base + posOffset]
                    let ni = normOffset >= 0 ? rawIndices[base + normOffset] : -1
                    let ui = uvOffset >= 0 ? rawIndices[base + uvOffset] : -1
                    let key = "\(pi)/\(ni)/\(ui)"
                    if let mapped = vertKeyMap[key] { outIdx[i] = mapped; continue }
                    let idx = vertKeyMap.count
                    vertKeyMap[key] = idx
                    let pStride = posData.stride
                    outPos.append(pi * pStride < posData.values.count ? posData.values[pi * pStride] : 0)
                    outPos.append(pi * pStride + 1 < posData.values.count ? posData.values[pi * pStride + 1] : 0)
                    outPos.append(pi * pStride + 2 < posData.values.count ? posData.values[pi * pStride + 2] : 0)
                    if let normData, ni >= 0 {
                        let nStride = normData.stride
                        outNorm.append(ni * nStride < normData.values.count ? normData.values[ni * nStride] : 0)
                        outNorm.append(ni * nStride + 1 < normData.values.count ? normData.values[ni * nStride + 1] : 0)
                        outNorm.append(ni * nStride + 2 < normData.values.count ? normData.values[ni * nStride + 2] : 1)
                    }
                    if let uvData, ui >= 0 {
                        let uStride = uvData.stride
                        outUv.append(ui * uStride < uvData.values.count ? uvData.values[ui * uStride] : 0)
                        outUv.append(ui * uStride + 1 < uvData.values.count ? uvData.values[ui * uStride + 1] : 0)
                    }
                    outIdx[i] = idx
                }

                let posArr = outPos
                let normArr: [Float] = outNorm.count == posArr.count ? outNorm : computeNormals(posArr, indices: outIdx)
                let uvArr: [Float] = outUv.count == (posArr.count / 3) * 2
                    ? outUv : [Float](repeating: 0, count: (posArr.count / 3) * 2)
                submeshes.append(SubmeshInput(name: "\(geomName) #\(pIdx)", positions: posArr, normals: normArr, uvs: uvArr, indices: outIdx))
            }
        }
        let modelName = fileName.split(separator: "/").last
            .map { String($0).split(separator: ".").dropLast().joined(separator: ".") }
            .flatMap { $0.isEmpty ? nil : $0 } ?? "ColladaMesh"
        return ParsedModel(name: modelName, submeshes: submeshes)
    }

    static func parseGlb(_ bytes: Data, fileName: String = "model.glb") throws -> ParsedModel {
        guard bytes.count >= 20 else { throw AssetUploadError.malformedMesh("GLB file too small") }
        guard readUInt32LE(bytes, at: 0) == 0x46546C67 else {
            throw AssetUploadError.malformedMesh("Not a valid binary glTF (.glb) file")
        }
        var jsonText: String?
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
                jsonText = String(data: chunkData, encoding: .utf8)
            } else if chunkType == 0x004E4942 {
                binChunk = chunkData
            }
            pos += 8 + chunkLen
        }
        guard let jsonStr = jsonText else {
            throw AssetUploadError.malformedMesh("GLB missing JSON chunk")
        }
        return try parseGltfDocument(jsonStr, buffers: [binChunk], fileName: fileName)
    }

    /// Parse a standalone `.gltf` JSON file whose `buffers[].uri` uses embedded
    /// base64 `data:` URIs. External `.bin` buffers throw — the file is not
    /// self-contained (export as binary .glb or embedded .gltf).
    static func parseGltfJson(_ bytes: Data, fileName: String = "model.gltf") throws -> ParsedModel {
        guard let jsonStr = String(data: bytes, encoding: .utf8),
              let rootData = jsonStr.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: rootData) as? [String: Any] else {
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
        return try parseGltfDocument(jsonStr, buffers: decodedBuffers, fileName: fileName)
    }

    private static func parseGltfDocument(_ jsonStr: String, buffers: [Data], fileName: String) throws -> ParsedModel {
        guard let rootData = jsonStr.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: rootData) as? [String: Any] else {
            throw AssetUploadError.malformedMesh("Not a valid glTF JSON document")
        }
        let accessors = root["accessors"] as? [[String: Any]] ?? []
        let bufferViews = root["bufferViews"] as? [[String: Any]] ?? []
        let meshes = root["meshes"] as? [[String: Any]] ?? []
        var submeshes: [SubmeshInput] = []

        func readFloats(_ accessorIdx: Int, components: Int) -> [Float]? {
            guard accessorIdx < accessors.count else { return nil }
            let acc = accessors[accessorIdx]
            guard let bvIdx = acc["bufferView"] as? Int, bvIdx < bufferViews.count else { return nil }
            let bv = bufferViews[bvIdx]
            let bufIdx = bv["buffer"] as? Int ?? 0
            guard bufIdx < buffers.count else { return nil }
            let bin = buffers[bufIdx]
            let viewOffset = bv["byteOffset"] as? Int ?? 0
            let accOffset = acc["byteOffset"] as? Int ?? 0
            let byteStride = bv["byteStride"] as? Int ?? (components * 4)
            guard let count = acc["count"] as? Int else { return nil }
            var out = [Float](repeating: 0, count: count * components)
            for i in 0 ..< count {
                let base = viewOffset + accOffset + i * byteStride
                guard base + components * 4 <= bin.count else { break }
                for c in 0 ..< components {
                    out[i * components + c] = readFloat32LE(bin, at: base + c * 4)
                }
            }
            return out
        }

        func readIndices(_ accessorIdx: Int) -> [Int]? {
            guard accessorIdx < accessors.count else { return nil }
            let acc = accessors[accessorIdx]
            guard let bvIdx = acc["bufferView"] as? Int, bvIdx < bufferViews.count else { return nil }
            let bv = bufferViews[bvIdx]
            let bufIdx = bv["buffer"] as? Int ?? 0
            guard bufIdx < buffers.count else { return nil }
            let bin = buffers[bufIdx]
            let viewOffset = bv["byteOffset"] as? Int ?? 0
            let accOffset = acc["byteOffset"] as? Int ?? 0
            guard let count = acc["count"] as? Int,
                  let compType = acc["componentType"] as? Int else { return nil }
            var out = [Int](repeating: 0, count: count)
            for i in 0 ..< count {
                switch compType {
                case 5121:
                    let pos = viewOffset + accOffset + i
                    out[i] = pos < bin.count ? Int(bin[pos]) : 0
                case 5123:
                    let pos = viewOffset + accOffset + i * 2
                    if pos + 2 <= bin.count { out[i] = Int(readUInt16LE(bin, at: pos)) }
                case 5125:
                    let pos = viewOffset + accOffset + i * 4
                    if pos + 4 <= bin.count { out[i] = Int(readInt32LE(bin, at: pos)) }
                default: break
                }
            }
            return out
        }

        for (mIdx, mObj) in meshes.enumerated() {
            let mName = mObj["name"] as? String ?? "Mesh #\(mIdx)"
            let primitives = mObj["primitives"] as? [[String: Any]] ?? []
            for (pIdx, pObj) in primitives.enumerated() {
                guard let attrs = pObj["attributes"] as? [String: Any],
                      let posIdx = attrs["POSITION"] as? Int,
                      let positions = readFloats(posIdx, components: 3) else { continue }
                let vertCount = positions.count / 3
                let indices = (pObj["indices"] as? Int).flatMap { readIndices($0) }
                    ?? Array(0 ..< vertCount)
                let normals = (attrs["NORMAL"] as? Int).flatMap { readFloats($0, components: 3) }
                    ?? computeNormals(positions, indices: indices)
                let uvs = (attrs["TEXCOORD_0"] as? Int).flatMap { readFloats($0, components: 2) }
                    ?? [Float](repeating: 0, count: vertCount * 2)
                submeshes.append(SubmeshInput(name: "\(mName) #\(pIdx)", positions: positions, normals: normals, uvs: uvs, indices: indices))
            }
        }
        let modelName = fileName.split(separator: "/").last
            .map { String($0).split(separator: ".").dropLast().joined(separator: ".") }
            .flatMap { $0.isEmpty ? nil : $0 } ?? "GltfMesh"
        return ParsedModel(name: modelName, submeshes: submeshes)
    }

    // MARK: - Encoder's computeNormals (trunk spelling: zero-length -> z = 1 only)

    static func computeNormals(_ p: [Float], indices idx: [Int]) -> [Float] {
        var n = [Float](repeating: 0, count: p.count)
        var i = 0
        while i + 2 < idx.count {
            let a = idx[i] * 3, b = idx[i + 1] * 3, c = idx[i + 2] * 3
            if a + 2 < p.count && b + 2 < p.count && c + 2 < p.count {
                let ux = p[b] - p[a], uy = p[b + 1] - p[a + 1], uz = p[b + 2] - p[a + 2]
                let vx = p[c] - p[a], vy = p[c + 1] - p[a + 1], vz = p[c + 2] - p[a + 2]
                let nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx
                for q in [a, b, c] { n[q] += nx; n[q + 1] += ny; n[q + 2] += nz }
            }
            i += 3
        }
        var k = 0
        while k + 2 < n.count {
            let l = sqrt(n[k] * n[k] + n[k + 1] * n[k + 1] + n[k + 2] * n[k + 2])
            if l > 1e-12 {
                n[k] /= l; n[k + 1] /= l; n[k + 2] /= l
            } else {
                n[k + 2] = 1
            }
            k += 3
        }
        return n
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
    }

    private static func parseFloatList(_ raw: String) -> [Float] {
        raw.split { $0.isWhitespace }.compactMap { Float($0) }
    }

    private static func parseIntList(_ raw: String) -> [Int] {
        raw.split { $0.isWhitespace }.compactMap { Int($0) }
    }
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
