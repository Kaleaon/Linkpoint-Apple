// Linkpoint for iOS — Collada (.dae) -> glTF 2.0 (.glb) converter (mirror cycle 120).
//
// The Swift mirror of Android trunk commit 6bb511b5
// (`ColladaToGltfConverter.kt`, 771 lines). Inputs, outputs and failure
// modes are pinned from the trunk test vectors (vectors.py R37):
//  - Z_UP crate, unit centimeter 0.01, Blender 4.2, TealPaint,
//    baseColor (0.2, 0.6, 0.8), shininess 64 -> roughness 0.575;
//    vertex 2 (0, 200, 100) x0.01 -> (0, 2, 1) -> Z_UP->Y_UP (x, z, -y)
//    = (0, 1, -2); 1 submesh, 3 verts, 1 tri; GLB >= 28 B, size % 4 == 0,
//    header magic/version/size; diagnostics healthy; LLMesh round-trip
//    1 face / 3 verts.
//  - Disabled options: vertex 2 stays (0, 200, 100).
//  - Embedded .gltf with base64 `data:` buffers parses (name "embedded",
//    1 submesh, 3 verts, 1 tri; LLMesh round-trip 3 indices);
//    external `.bin` buffers throw.
//  - Axis maps: Z_UP->Y_UP (x, y, z) -> (x, z, -y); X_UP->Y_UP -> (-y, x, z).
//
// XML hardening difference (recorded, not hidden): the trunk uses a DOM
// parser with disallow-doctype-decl + external entities disabled +
// expandEntityReferences=false. Swift has no DOM parser; this file builds
// a small element tree on Foundation XMLParser (SAX) and pre-scans the raw
// bytes for `<!DOCTYPE` / `<!ENTITY`, rejecting them before parsing — the
// same closed door, enforced earlier. XMLParser never resolves external
// entities. Trunk detail kept: unit scale applies to positions only;
// normals are transformed then renormalized (computed by cross-product
// accumulation when missing); UVs are zero-filled when absent/mismatched;
// vertex dedup key is "pi/ni/ui"; `<polylist>` fans triangulate.
// `gltfJson` is pretty-printed JSON (trunk: kotlinx prettyPrint); key order
// follows JSONSerialization, not the trunk's insertion order — the GLB
// chunk carries compact JSON either way and the round-trip golden is
// order-independent.

import Foundation

struct ColladaToGltfOptions: CustomStringConvertible {
    var convertToYUp: Bool = true
    var applyUnitScale: Bool = true

    var description: String {
        "ColladaToGltfOptions(convertToYUp=\(convertToYUp), applyUnitScale=\(applyUnitScale))"
    }
}

struct ColladaMaterialInfo: Codable, Equatable {
    let id: String
    let name: String
    var baseColorFactor: [Float] = [1, 1, 1, 1]
    var metallicFactor: Float = 0
    var roughnessFactor: Float = 0.85
    var emissiveFactor: [Float] = [0, 0, 0]
}

struct VertexCornerKey: Hashable {
    let positionIndex: Int
    let normalIndex: Int
    let uvIndex: Int
}

struct ColladaConversionResult {
    let modelName: String
    let sourceUpAxis: String
    let unitMeterScale: Float
    let authoringTool: String
    let convertedToYUp: Bool
    let appliedUnitScale: Bool
    let materials: [ColladaMaterialInfo]
    let gltfJson: String
    let glbBytes: Data
    let parsedModel: ParsedModel
    let diagnostics: MeshAssetDiagnosticReport
    let conversionMs: Int64

    var submeshCount: Int { parsedModel.submeshes.count }
    var totalVertices: Int { parsedModel.totalVertices }
    var totalTriangles: Int { parsedModel.totalTriangles }
}

/// Collada (.dae) -> glTF 2.0 (.glb). Throws `AssetUploadError` on empty
/// payload, malformed XML, or no triangulated geometry.
enum ColladaToGltfConverter {

    private static let glbMagic: UInt32 = 0x46546C67 // "glTF"
    private static let glbVersion: UInt32 = 2
    private static let chunkJson: UInt32 = 0x4E4F534A // "JSON"
    private static let chunkBin: UInt32 = 0x004E4942 // "BIN\0"
    private static let componentUnsignedShort: Int = 5123
    private static let componentUnsignedInt: Int = 5125
    private static let componentFloat: Int = 5126
    private static let targetArrayBuffer: Int = 34962
    private static let targetElementArrayBuffer: Int = 34963

    static func convert(
        _ daeBytes: Data,
        fileName: String = "mesh.dae",
        options: ColladaToGltfOptions = ColladaToGltfOptions()
    ) throws -> ColladaConversionResult {
        let started = Date()
        guard !daeBytes.isEmpty else { throw AssetUploadError.emptyPayload }

        let doc = try ColladaMeshParser.parseXmlDocument(
            daeBytes,
            wrapError: AssetUploadError.conversionFailed
        )

        // 1. Parse <asset> metadata.
        let assetEl = doc.descendants(named: "asset").first
        // NOTE (run 124): `.flatMap { $0.isEmpty ? nil : $0 }` on this chain
        // does NOT mean Optional.flatMap — the `.flatMap` call sits inside
        // the optional chain, so it resolves to Sequence.flatMap over the
        // unwrapped String's Characters (`Character.isEmpty` does not exist).
        // Bind the optional first, then test emptiness.
        let upAxis: String = {
            let raw = assetEl?.firstChild(named: "up_axis")?.text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard let raw, !raw.isEmpty else { return "Y_UP" }
            return raw
        }()
        let unitMeter: Float = {
            guard let raw = assetEl?.firstChild(named: "unit")?.attributes["meter"],
                  let value = Float(raw), value.isFinite, value > 0 else { return 1 }
            return value
        }()
        let contributorEl = assetEl?.firstChild(named: "contributor")
        let authoringTool: String = {
            let raw = contributorEl?.firstChild(named: "authoring_tool")?.text
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let raw, !raw.isEmpty else { return "Unknown" }
            return raw
        }()

        let scale: Float = options.applyUnitScale ? unitMeter : 1
        let rotateZUp = options.convertToYUp && upAxis == "Z_UP"
        let rotateXUp = options.convertToYUp && upAxis == "X_UP"

        // 2. Parse <library_effects> and <library_materials>.
        let effectsById = parseEffects(doc.descendants(named: "effect"))
        var materials: [ColladaMaterialInfo] = []
        var materialIndexById: [String: Int] = [:]
        for matEl in doc.descendants(named: "material") {
            guard let matId = matEl.attributes["id"], !matId.isEmpty else { continue }
            let matName = matEl.attributes["name"].flatMap { $0.isEmpty ? nil : $0 } ?? matId
            let instEffect = matEl.firstChild(named: "instance_effect")
            let effectId = instEffect?.attributes["url"].map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 } ?? ""
            let effectInfo = effectsById[effectId]
            let info = ColladaMaterialInfo(
                id: matId,
                name: matName,
                baseColorFactor: effectInfo?.baseColorFactor ?? [1, 1, 1, 1],
                metallicFactor: effectInfo?.metallicFactor ?? 0,
                roughnessFactor: effectInfo?.roughnessFactor ?? 0.85,
                emissiveFactor: effectInfo?.emissiveFactor ?? [0, 0, 0]
            )
            materialIndexById[matId] = materials.count
            if !matName.isEmpty && materialIndexById[matName] == nil {
                materialIndexById[matName] = materials.count
            }
            materials.append(info)
        }

        // Also map material symbol -> target id from <bind_material><instance_material>.
        var symbolToMaterialIdx: [String: Int] = [:]
        for im in doc.descendants(named: "instance_material") {
            guard let symbol = im.attributes["symbol"], !symbol.isEmpty,
                  let targetRaw = im.attributes["target"] else { continue }
            let target = targetRaw.hasPrefix("#") ? String(targetRaw.dropFirst()) : targetRaw
            if let idx = materialIndexById[target] { symbolToMaterialIdx[symbol] = idx }
        }

        // 3. Parse <library_geometries>.
        struct PrimitiveWithMaterial {
            let submesh: SubmeshInput
            let materialIndex: Int?
        }
        let parseOptions = ColladaMeshParser.Options(
            scale: scale,
            rotateZUp: rotateZUp,
            rotateXUp: rotateXUp,
            mapVertexNormalAndUv: true,
            renormalizeProvidedNormals: true,
            zeroNormalFallback: SceneMath.Vec3(0, 1, 0)
        )
        let primitives: [PrimitiveWithMaterial] = ColladaMeshParser
            .parseGeometries(in: doc, options: parseOptions)
            .map { parsed in
                let matIdx = symbolToMaterialIdx[parsed.materialSymbol]
                    ?? materialIndexById[parsed.materialSymbol]
                return PrimitiveWithMaterial(submesh: parsed.submesh, materialIndex: matIdx)
            }

        guard !primitives.isEmpty else { throw AssetUploadError.noTriangulatedGeometry }

        let modelName: String = {
            let raw = fileName.split(separator: "/").last
                .map { String($0).split(separator: ".").dropLast().joined(separator: ".") }
            guard let raw, !raw.isEmpty else { return "ColladaMesh" }
            return raw
        }()
        let (gltfJson, glbBytes) = packGlb(modelName: modelName, primitives: primitives.map { (submesh: $0.submesh, materialIndex: $0.materialIndex) }, materials: materials)
        let parsedModel = ParsedModel(name: modelName, submeshes: primitives.map { $0.submesh })

        // Pre-flight 3D asset diagnostics (reversed normals, inverted UVs, degenerate geometry).
        let diagFaces = primitives.enumerated().map { idx, p in
            MeshFace(faceIndex: idx, positions: p.submesh.positions, normals: p.submesh.normals, uvs: p.submesh.uvs, indices: p.submesh.indices)
        }
        let diagnostics = MeshAssetDiagnostics.analyzeAsset(
            assetId: "local:\(fileName)", name: modelName, sourceKind: .llmesh, lod: "HIGH", faces: diagFaces
        )

        let elapsedMs = max(0, Int64(Date().timeIntervalSince(started) * 1000))
        return ColladaConversionResult(
            modelName: modelName,
            sourceUpAxis: upAxis,
            unitMeterScale: unitMeter,
            authoringTool: authoringTool,
            convertedToYUp: rotateZUp || rotateXUp,
            appliedUnitScale: options.applyUnitScale && unitMeter != 1,
            materials: materials,
            gltfJson: gltfJson,
            glbBytes: glbBytes,
            parsedModel: parsedModel,
            diagnostics: diagnostics,
            conversionMs: elapsedMs
        )
    }

    // MARK: - GLB packing

    private struct BufferViewDef { let byteOffset: Int; let byteLength: Int; let target: Int }
    private struct AccessorDef {
        let bufferView: Int; let componentType: Int; let count: Int; let type: String
        let min: [Float]?; let max: [Float]?
    }

    private static func packGlb(
        modelName: String,
        primitives: [(submesh: SubmeshInput, materialIndex: Int?)],
        materials: [ColladaMaterialInfo]
    ) -> (String, Data) {
        var bin = Data()
        var bufferViews: [BufferViewDef] = []
        var accessors: [AccessorDef] = []

        func padBinTo4() {
            let rem = bin.count % 4
            if rem != 0 {
                for _ in 0..<(4 - rem) { bin.append(0) }
            }
        }
        func appendFloats(_ arr: [Float], target: Int) -> Int {
            padBinTo4()
            let offset = bin.count
            let byteLength = arr.count * 4
            if byteLength > 0 {
                #if _endian(little)
                arr.withUnsafeBytes { bin.append(contentsOf: $0) }
                #else
                bin.count = offset + byteLength
                bin.withUnsafeMutableBytes { (rawBuf: UnsafeMutableRawBufferPointer) in
                    var dst = offset
                    for v in arr {
                        let bits = v.bitPattern
                        rawBuf[dst] = UInt8(bits & 0xFF)
                        rawBuf[dst + 1] = UInt8((bits >> 8) & 0xFF)
                        rawBuf[dst + 2] = UInt8((bits >> 16) & 0xFF)
                        rawBuf[dst + 3] = UInt8((bits >> 24) & 0xFF)
                        dst += 4
                    }
                }
                #endif
            }
            bufferViews.append(BufferViewDef(byteOffset: offset, byteLength: byteLength, target: target))
            return bufferViews.count - 1
        }
        func appendIndices(_ indices: [Int], maxVert: Int) -> (Int, Int) {
            padBinTo4()
            let offset = bin.count
            if maxVert <= 65535 {
                let byteLength = indices.count * 2
                if byteLength > 0 {
                    bin.count = offset + byteLength
                    bin.withUnsafeMutableBytes { (rawBuf: UnsafeMutableRawBufferPointer) in
                        var dst = offset
                        for i in indices {
                            let v = UInt16(clamping: i)
                            rawBuf[dst] = UInt8(v & 0xFF)
                            rawBuf[dst + 1] = UInt8((v >> 8) & 0xFF)
                            dst += 2
                        }
                    }
                }
                bufferViews.append(BufferViewDef(byteOffset: offset, byteLength: byteLength, target: targetElementArrayBuffer))
                return (bufferViews.count - 1, componentUnsignedShort)
            } else {
                let byteLength = indices.count * 4
                if byteLength > 0 {
                    bin.count = offset + byteLength
                    bin.withUnsafeMutableBytes { (rawBuf: UnsafeMutableRawBufferPointer) in
                        var dst = offset
                        for i in indices {
                            let v = UInt32(max(0, i))
                            rawBuf[dst] = UInt8(v & 0xFF)
                            rawBuf[dst + 1] = UInt8((v >> 8) & 0xFF)
                            rawBuf[dst + 2] = UInt8((v >> 16) & 0xFF)
                            rawBuf[dst + 3] = UInt8((v >> 24) & 0xFF)
                            dst += 4
                        }
                    }
                }
                bufferViews.append(BufferViewDef(byteOffset: offset, byteLength: byteLength, target: targetElementArrayBuffer))
                return (bufferViews.count - 1, componentUnsignedInt)
            }
        }

        struct GltfPrimRef {
            let posAccessor: Int; let normAccessor: Int; let uvAccessor: Int; let idxAccessor: Int; let materialIdx: Int?
        }
        var primRefs: [GltfPrimRef] = []
        for prim in primitives {
            let sm = prim.submesh
            let vCount = sm.positions.count / 3
            var minX = Float.infinity, minY = Float.infinity, minZ = Float.infinity
            var maxX = -Float.infinity, maxY = -Float.infinity, maxZ = -Float.infinity
            for i in 0..<vCount {
                let x = sm.positions[i * 3], y = sm.positions[i * 3 + 1], z = sm.positions[i * 3 + 2]
                minX = min(minX, x); minY = min(minY, y); minZ = min(minZ, z)
                maxX = max(maxX, x); maxY = max(maxY, y); maxZ = max(maxZ, z)
            }
            if !minX.isFinite { minX = 0; minY = 0; minZ = 0; maxX = 0; maxY = 0; maxZ = 0 }

            let posBv = appendFloats(sm.positions, target: targetArrayBuffer)
            let posAcc = accessors.count
            accessors.append(AccessorDef(bufferView: posBv, componentType: componentFloat, count: vCount, type: "VEC3", min: [minX, minY, minZ], max: [maxX, maxY, maxZ]))
            let normBv = appendFloats(sm.normals, target: targetArrayBuffer)
            let normAcc = accessors.count
            accessors.append(AccessorDef(bufferView: normBv, componentType: componentFloat, count: vCount, type: "VEC3", min: nil, max: nil))
            let uvBv = appendFloats(sm.uvs, target: targetArrayBuffer)
            let uvAcc = accessors.count
            accessors.append(AccessorDef(bufferView: uvBv, componentType: componentFloat, count: vCount, type: "VEC2", min: nil, max: nil))
            let (idxBv, idxCompType) = appendIndices(sm.indices, maxVert: max(0, vCount - 1))
            let idxAcc = accessors.count
            accessors.append(AccessorDef(bufferView: idxBv, componentType: idxCompType, count: sm.indices.count, type: "SCALAR", min: nil, max: nil))
            primRefs.append(GltfPrimRef(posAccessor: posAcc, normAccessor: normAcc, uvAccessor: uvAcc, idxAccessor: idxAcc, materialIdx: prim.materialIndex))
        }
        padBinTo4()
        let binBytes = bin

        var root: [String: Any] = [:]
        root["asset"] = ["version": "2.0", "generator": "Linkpoint Collada-to-glTF Converter"]
        root["scene"] = 0
        root["scenes"] = [["name": modelName, "nodes": [0]]]
        root["nodes"] = [["name": modelName, "mesh": 0]]
        var meshPrims: [[String: Any]] = []
        for pr in primRefs {
            var prim: [String: Any] = [
                "attributes": ["POSITION": pr.posAccessor, "NORMAL": pr.normAccessor, "TEXCOORD_0": pr.uvAccessor],
                "indices": pr.idxAccessor,
                "mode": 4,
            ]
            if let m = pr.materialIdx { prim["material"] = m }
            meshPrims.append(prim)
        }
        root["meshes"] = [["name": modelName, "primitives": meshPrims]]
        if !materials.isEmpty {
            root["materials"] = materials.map { m -> [String: Any] in
                var mat: [String: Any] = [
                    "name": m.name,
                    "pbrMetallicRoughness": [
                        "baseColorFactor": m.baseColorFactor,
                        "metallicFactor": m.metallicFactor,
                        "roughnessFactor": m.roughnessFactor,
                    ] as [String: Any],
                ]
                if m.emissiveFactor.contains(where: { $0 > 0.001 }) {
                    mat["emissiveFactor"] = m.emissiveFactor
                }
                return mat
            }
        }
        root["buffers"] = [["byteLength": binBytes.count]]
        root["bufferViews"] = bufferViews.map { ["buffer": 0, "byteOffset": $0.byteOffset, "byteLength": $0.byteLength, "target": $0.target] }
        root["accessors"] = accessors.map { acc -> [String: Any] in
            var a: [String: Any] = [
                "bufferView": acc.bufferView, "componentType": acc.componentType,
                "count": acc.count, "type": acc.type,
            ]
            if let min = acc.min { a["min"] = min }
            if let max = acc.max { a["max"] = max }
            return a
        }

        let compactJson = try! JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
        let jsonPadding = (4 - (compactJson.count % 4)) % 4
        let paddedJsonLen = compactJson.count + jsonPadding
        let totalLen = 12 + 8 + paddedJsonLen + 8 + binBytes.count

        var glb = Data(capacity: totalLen)
        func putU32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { glb.append(contentsOf: $0) }
        }
        putU32(glbMagic); putU32(glbVersion); putU32(UInt32(totalLen))
        putU32(UInt32(paddedJsonLen)); putU32(chunkJson)
        glb.append(compactJson)
        glb.append(Data(repeating: 0x20, count: jsonPadding))
        putU32(UInt32(binBytes.count)); putU32(chunkBin)
        glb.append(binBytes)

        let prettyJson: String = {
            guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]),
                  let text = String(data: data, encoding: .utf8) else { return "{}" }
            return text
        }()
        return (prettyJson, glb)
    }

    // MARK: - Effects

    private static func parseEffects(_ effectNodes: [XmlElement]) -> [String: ColladaMaterialInfo] {
        var out: [String: ColladaMaterialInfo] = [:]
        for eff in effectNodes {
            guard let id = eff.attributes["id"], !id.isEmpty else { continue }
            guard let profile = eff.firstChild(named: "profile_COMMON"),
                  let tech = profile.firstChild(named: "technique") else { continue }
            guard let shader = tech.firstChild(named: "phong") ?? tech.firstChild(named: "blinn")
                    ?? tech.firstChild(named: "lambert") ?? tech.firstChild(named: "constant") else { continue }
            let diffuseColor = shader.firstChild(named: "diffuse")?.firstChild(named: "color").map { ColladaMeshParser.parseFloatList($0.text) }
            let emissionColor = shader.firstChild(named: "emission")?.firstChild(named: "color").map { ColladaMeshParser.parseFloatList($0.text) }
            let shininess = shader.firstChild(named: "shininess")?.firstChild(named: "float")
                .flatMap { Float($0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
            let baseColor: [Float]
            if let diffuseColor, diffuseColor.count >= 3 {
                baseColor = [
                    clamp01(diffuseColor[0]), clamp01(diffuseColor[1]), clamp01(diffuseColor[2]),
                    clamp01(diffuseColor.count > 3 ? diffuseColor[3] : 1),
                ]
            } else {
                baseColor = [1, 1, 1, 1]
            }
            let emissive: [Float]
            if let emissionColor, emissionColor.count >= 3 {
                emissive = [clamp01(emissionColor[0]), clamp01(emissionColor[1]), clamp01(emissionColor[2])]
            } else {
                emissive = [0, 0, 0]
            }
            // Collada Phong/Blinn shininess (0..128) -> approximate PBR roughness (1..0.15).
            let roughness: Float
            if let shininess, shininess >= 0 {
                roughness = max(0.15, min(1, 1 - (min(max(shininess, 0), 128) / 128) * 0.85))
            } else {
                roughness = 0.85
            }
            out[id] = ColladaMaterialInfo(
                id: id, name: id, baseColorFactor: baseColor,
                metallicFactor: 0, roughnessFactor: roughness, emissiveFactor: emissive
            )
        }
        return out
    }

    // MARK: - Vector helpers (trunk spellings kept)

    // Cycle 460: central SceneMath (Android PR #116);
    // Collada fallback is +Y, eps 1e-12, as before.
    static func normalizeVec3Array(_ n: [Float]) -> [Float] {
        var n = n
        SceneMath.normalizeVec3Array(
            &n, eps: 1e-12, fallback: SceneMath.Vec3(0, 1, 0))
        return n
    }

    static func computeNormals(_ p: [Float], indices idx: [Int]) -> [Float] {
        SceneMath.computeSmoothNormals(
            positions: p, indices: idx,
            eps: 1e-12, fallback: SceneMath.Vec3(0, 1, 0))
    }

    private static func clamp01(_ v: Float) -> Float { max(0, min(1, v)) }
}

// MARK: - Shared COLLADA XML & geometry parser

/// Module-private COLLADA (`.dae`) XML hardening and geometry parser shared by
/// `ColladaToGltfConverter` and `MeshUploadEncoder`.
enum ColladaMeshParser {

    struct Options {
        var scale: Float = 1
        var rotateZUp: Bool = false
        var rotateXUp: Bool = false
        var mapVertexNormalAndUv: Bool = false
        var renormalizeProvidedNormals: Bool = false
        var zeroNormalFallback: SceneMath.Vec3 = SceneMath.Vec3(0, 0, 1)
    }

    struct ParsedPrimitive {
        let submesh: SubmeshInput
        let materialSymbol: String
    }

    /// Pre-scan raw XML bytes for forbidden `<!DOCTYPE` / `<!ENTITY` declarations
    /// (first 8192 bytes, case-insensitive) and parse into an `XmlElement` tree.
    static func parseXmlDocument(
        _ xmlBytes: Data,
        wrapError: (String) -> Error
    ) throws -> XmlElement {
        // Hardening: reject DOCTYPE / ENTITY declarations before parsing
        // (trunk: disallow-doctype-decl + external entities disabled).
        let headText = String(decoding: xmlBytes.prefix(8192), as: UTF8.self).uppercased()
        if headText.contains("<!DOCTYPE") || headText.contains("<!ENTITY") {
            throw wrapError("Invalid Collada (.dae) XML: DOCTYPE / ENTITY declarations are not allowed")
        }
        do {
            return try XmlElement.parse(xmlBytes)
        } catch {
            throw wrapError("Invalid Collada (.dae) XML: \(error.localizedDescription)")
        }
    }

    /// Parse all `<geometry>` elements in `doc`, triangulating `<triangles>` and
    /// `<polylist>` primitives and deduplicating vertices by `pi/ni/ui`.
    static func parseGeometries(
        in doc: XmlElement,
        options: Options = Options()
    ) -> [ParsedPrimitive] {
        var primitives: [ParsedPrimitive] = []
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
            var vertexNormMap: [String: String] = [:]
            var vertexUvMap: [String: String] = [:]
            for vertsEl in meshEl.children(named: "vertices") {
                guard let vid = vertsEl.attributes["id"], !vid.isEmpty else { continue }
                for inp in vertsEl.children(named: "input") {
                    guard let refRaw = inp.attributes["source"], !refRaw.isEmpty else { continue }
                    let ref = refRaw.hasPrefix("#") ? String(refRaw.dropFirst()) : refRaw
                    switch inp.attributes["semantic"] {
                    case "POSITION":
                        vertexPosMap[vid] = ref
                    case "NORMAL":
                        if options.mapVertexNormalAndUv {
                            vertexNormMap[vid] = ref
                        }
                    case "TEXCOORD":
                        if options.mapVertexNormalAndUv && vertexUvMap[vid] == nil {
                            vertexUvMap[vid] = ref
                        }
                    default:
                        break
                    }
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
                    case "VERTEX":
                        posSrcId = vertexPosMap[rawSrc] ?? rawSrc
                        posOffset = off
                        if options.mapVertexNormalAndUv {
                            if normSrcId == nil, let mapped = vertexNormMap[rawSrc] {
                                normSrcId = mapped; normOffset = off
                            }
                            if uvSrcId == nil, let mapped = vertexUvMap[rawSrc] {
                                uvSrcId = mapped; uvOffset = off
                            }
                        }
                    case "POSITION": posSrcId = rawSrc; posOffset = off
                    case "NORMAL": normSrcId = rawSrc; normOffset = off
                    case "TEXCOORD":
                        if uvSrcId == nil { uvSrcId = rawSrc; uvOffset = off }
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
                triCorners.reserveCapacity(cornerCount)
                if vcountList.isEmpty {
                    for c in 0..<(cornerCount - (cornerCount % 3)) { triCorners.append(c) }
                } else {
                    var cursor = 0
                    for vc in vcountList {
                        if cursor + vc > cornerCount { break }
                        if vc >= 3 {
                            for k in 1..<(vc - 1) {
                                triCorners.append(cursor)
                                triCorners.append(cursor + k)
                                triCorners.append(cursor + k + 1)
                            }
                        }
                        cursor += vc
                    }
                }
                guard triCorners.count >= 3 else { continue }

                var vertKeyMap: [VertexCornerKey: Int] = [:]
                vertKeyMap.reserveCapacity(triCorners.count)
                var outPos: [Float] = []
                var outNorm: [Float] = []
                var outUv: [Float] = []
                var outIdx: [Int] = Array(repeating: 0, count: triCorners.count)

                for (i, corner) in triCorners.enumerated() {
                    let base = corner * stride
                    let pi = rawIndices[base + posOffset]
                    let ni = normOffset >= 0 ? rawIndices[base + normOffset] : -1
                    let ui = uvOffset >= 0 ? rawIndices[base + uvOffset] : -1
                    let key = VertexCornerKey(positionIndex: pi, normalIndex: ni, uvIndex: ui)
                    if let mapped = vertKeyMap[key] {
                        outIdx[i] = mapped
                        continue
                    }
                    let idx = vertKeyMap.count
                    vertKeyMap[key] = idx
                    let pStride = posData.stride
                    let rx = (pi >= 0 && pi * pStride < posData.values.count ? posData.values[pi * pStride] : 0) * options.scale
                    let ry = (pi >= 0 && pi * pStride + 1 < posData.values.count ? posData.values[pi * pStride + 1] : 0) * options.scale
                    let rz = (pi >= 0 && pi * pStride + 2 < posData.values.count ? posData.values[pi * pStride + 2] : 0) * options.scale
                    transformVec3(rx, ry, rz, rotateZUp: options.rotateZUp, rotateXUp: options.rotateXUp, into: &outPos)

                    if let normData, ni >= 0 {
                        let nStride = normData.stride
                        let nx = ni * nStride < normData.values.count ? normData.values[ni * nStride] : 0
                        let ny = ni * nStride + 1 < normData.values.count ? normData.values[ni * nStride + 1] : 0
                        let nz = ni * nStride + 2 < normData.values.count ? normData.values[ni * nStride + 2] : 1
                        transformVec3(nx, ny, nz, rotateZUp: options.rotateZUp, rotateXUp: options.rotateXUp, into: &outNorm)
                    }
                    if let uvData, ui >= 0 {
                        let uStride = uvData.stride
                        outUv.append(ui * uStride < uvData.values.count ? uvData.values[ui * uStride] : 0)
                        outUv.append(ui * uStride + 1 < uvData.values.count ? uvData.values[ui * uStride + 1] : 0)
                    }
                    outIdx[i] = idx
                }

                let posArr = outPos
                let normArr: [Float]
                if outNorm.count == posArr.count {
                    if options.renormalizeProvidedNormals {
                        var normalized = outNorm
                        SceneMath.normalizeVec3Array(
                            &normalized,
                            eps: 1e-12,
                            fallback: options.zeroNormalFallback
                        )
                        normArr = normalized
                    } else {
                        normArr = outNorm
                    }
                } else {
                    normArr = SceneMath.computeSmoothNormals(
                        positions: posArr,
                        indices: outIdx,
                        eps: 1e-12,
                        fallback: options.zeroNormalFallback
                    )
                }
                let uvArr: [Float] = outUv.count == (posArr.count / 3) * 2
                    ? outUv : [Float](repeating: 0, count: (posArr.count / 3) * 2)

                let matSym = pg.attributes["material"] ?? ""
                primitives.append(ParsedPrimitive(
                    submesh: SubmeshInput(
                        name: "\(geomName) #\(pIdx)",
                        positions: posArr,
                        normals: normArr,
                        uvs: uvArr,
                        indices: outIdx
                    ),
                    materialSymbol: matSym
                ))
            }
        }
        return primitives
    }

    static func parseFloatList(_ raw: String) -> [Float] {
        raw.split { $0.isWhitespace }.compactMap { Float($0) }
    }

    static func parseIntList(_ raw: String) -> [Int] {
        raw.split { $0.isWhitespace }.compactMap { Int($0) }
    }

    private static func transformVec3(
        _ x: Float, _ y: Float, _ z: Float,
        rotateZUp: Bool, rotateXUp: Bool, into dst: inout [Float]
    ) {
        if rotateZUp {
            // Right-handed Z-up -> Y-up (-90° around X): (x, y, z) -> (x, z, -y)
            dst.append(x)
            dst.append(z)
            dst.append(-y)
        } else if rotateXUp {
            // Right-handed X-up -> Y-up (+90° around Z): (x, y, z) -> (-y, x, z)
            dst.append(-y)
            dst.append(x)
            dst.append(z)
        } else {
            dst.append(x)
            dst.append(y)
            dst.append(z)
        }
    }
}

// MARK: - Minimal XML element tree (Foundation XMLParser, SAX -> DOM)

/// A tiny read-only element tree. `text` is the concatenated character data
/// of the element itself (not descendants). Tag names are matched literally;
/// Collada files in the wild use no namespaces on these tags.
final class XmlElement {
    let name: String
    let attributes: [String: String]
    var children: [XmlElement] = []
    var text: String = ""

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    func firstChild(named tag: String) -> XmlElement? {
        children.first { $0.name == tag }
    }

    func children(named tag: String) -> [XmlElement] {
        children.filter { $0.name == tag }
    }

    func descendants(named tag: String) -> [XmlElement] {
        var out: [XmlElement] = []
        collectDescendants(named: tag, into: &out)
        return out
    }

    private func collectDescendants(named tag: String, into out: inout [XmlElement]) {
        for child in children {
            if child.name == tag { out.append(child) }
            child.collectDescendants(named: tag, into: &out)
        }
    }

    static func parse(_ data: Data) throws -> XmlElement {
        let builder = XmlTreeBuilder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), let root = builder.root else {
            throw AssetUploadError.conversionFailed("Invalid Collada (.dae) XML: \(builder.error?.localizedDescription ?? "parse error")")
        }
        return root
    }
}

private final class XmlTreeBuilder: NSObject, XMLParserDelegate {
    var root: XmlElement?
    private var stack: [XmlElement] = []
    var error: Error?

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let el = XmlElement(name: elementName, attributes: attributeDict)
        if let top = stack.last {
            top.children.append(el)
        } else if root == nil {
            root = el
        }
        stack.append(el)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        _ = stack.popLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.text += string
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        error = parseError
    }

    // External entities are never resolved; an unresolved entity is a parse
    // failure for our purposes (trunk: external-general-entities = false).
    func parser(_ parser: XMLParser, foundUnresolvedEntityWithName name: String) {
        error = AssetUploadError.conversionFailed("Unresolved entity &\(name); in Collada XML")
    }
}
