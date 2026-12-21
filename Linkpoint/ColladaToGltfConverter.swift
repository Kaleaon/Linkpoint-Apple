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
#if canImport(FoundationXML)
    import FoundationXML
#endif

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
        let effectsById = try parseEffects(doc.descendants(named: "effect"))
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
        let parsedPrimitives = try ColladaMeshParser.parseGeometries(
            in: doc,
            options: parseOptions,
            wrapError: AssetUploadError.conversionFailed
        )
        let skinResult = try ColladaMeshParser.parseSkins(
            in: doc,
            primitives: parsedPrimitives,
            wrapError: AssetUploadError.conversionFailed
        )
        let primitives: [PrimitiveWithMaterial] = skinResult.primitives.map { parsed in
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
        let (gltfJson, glbBytes) = try packGlb(
            modelName: modelName,
            primitives: primitives.map { (submesh: $0.submesh, materialIndex: $0.materialIndex) },
            materials: materials,
            skin: skinResult.skin
        )
        let parsedModel = ParsedModel(
            name: modelName,
            submeshes: primitives.map { $0.submesh },
            skin: skinResult.skin
        )

        // Pre-flight 3D asset diagnostics (reversed normals, inverted UVs, degenerate geometry).
        let diagFaces = primitives.enumerated().map { idx, p in
            MeshFace(
                faceIndex: idx,
                positions: p.submesh.positions,
                normals: p.submesh.normals,
                uvs: p.submesh.uvs,
                indices: p.submesh.indices,
                skinWeights: p.submesh.skinWeights,
                skinJoints: p.submesh.skinJoints
            )
        }
        let diagnostics = MeshAssetDiagnostics.analyzeAsset(
            assetId: "local:\(fileName)",
            name: modelName,
            sourceKind: .llmesh,
            lod: "HIGH",
            faces: diagFaces,
            skin: skinResult.skin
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

    private struct BufferViewDef { let byteOffset: Int; let byteLength: Int; let target: Int? }
    private struct AccessorDef {
        let bufferView: Int; let componentType: Int; let count: Int; let type: String
        let min: [Float]?; let max: [Float]?
    }

    private static func packGlb(
        modelName: String,
        primitives: [(submesh: SubmeshInput, materialIndex: Int?)],
        materials: [ColladaMaterialInfo],
        skin: MeshSkin? = nil
    ) throws -> (String, Data) {
        var bin = Data()
        var bufferViews: [BufferViewDef] = []
        var accessors: [AccessorDef] = []

        func padBinTo4() {
            let rem = bin.count % 4
            if rem != 0 {
                for _ in 0 ..< (4 - rem) { bin.append(0) }
            }
        }
        func appendFloats(_ arr: [Float], target: Int?) -> Int {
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
        func appendUnsignedShorts(_ arr: [Int], target: Int?) -> Int {
            padBinTo4()
            let offset = bin.count
            let byteLength = arr.count * 2
            if byteLength > 0 {
                bin.count = offset + byteLength
                bin.withUnsafeMutableBytes { (rawBuf: UnsafeMutableRawBufferPointer) in
                    var dst = offset
                    for value in arr {
                        let clamped = UInt16(clamping: max(0, value))
                        rawBuf[dst] = UInt8(clamped & 0xFF)
                        rawBuf[dst + 1] = UInt8((clamped >> 8) & 0xFF)
                        dst += 2
                    }
                }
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
            let posAccessor: Int
            let normAccessor: Int
            let uvAccessor: Int
            let idxAccessor: Int
            let jointsAccessor: Int?
            let weightsAccessor: Int?
            let materialIdx: Int?
        }
        var primRefs: [GltfPrimRef] = []
        for prim in primitives {
            let sm = prim.submesh
            let vCount = sm.positions.count / 3
            var minX = Float.infinity, minY = Float.infinity, minZ = Float.infinity
            var maxX = -Float.infinity, maxY = -Float.infinity, maxZ = -Float.infinity
            for i in 0 ..< vCount {
                let x = sm.positions[i * 3], y = sm.positions[i * 3 + 1], z = sm.positions[i * 3 + 2]
                guard x.isFinite, y.isFinite, z.isFinite else {
                    throw AssetUploadError.conversionFailed("Non-finite vertex position in glTF accessor bounds")
                }
                minX = min(minX, x); minY = min(minY, y); minZ = min(minZ, z)
                maxX = max(maxX, x); maxY = max(maxY, y); maxZ = max(maxZ, z)
            }
            if vCount == 0 {
                minX = 0; minY = 0; minZ = 0; maxX = 0; maxY = 0; maxZ = 0
            } else {
                guard minX.isFinite, minY.isFinite, minZ.isFinite,
                      maxX.isFinite, maxY.isFinite, maxZ.isFinite else {
                    throw AssetUploadError.conversionFailed("Non-finite glTF accessor min/max bounds")
                }
            }
            // Normalize -0: JSON round-trip through the cache sidecar drops the sign,
            // so cold and warm gltfJson must agree byte-for-byte.
            if minX == 0 { minX = 0 }; if minY == 0 { minY = 0 }; if minZ == 0 { minZ = 0 }
            if maxX == 0 { maxX = 0 }; if maxY == 0 { maxY = 0 }; if maxZ == 0 { maxZ = 0 }
            let posBv = appendFloats(sm.positions, target: targetArrayBuffer)
            let posAcc = accessors.count
            accessors.append(AccessorDef(
                bufferView: posBv,
                componentType: componentFloat,
                count: vCount,
                type: "VEC3",
                min: [minX, minY, minZ],
                max: [maxX, maxY, maxZ]
            ))
            let normBv = appendFloats(sm.normals, target: targetArrayBuffer)
            let normAcc = accessors.count
            accessors.append(AccessorDef(bufferView: normBv, componentType: componentFloat, count: vCount, type: "VEC3", min: nil, max: nil))
            let uvBv = appendFloats(sm.uvs, target: targetArrayBuffer)
            let uvAcc = accessors.count
            accessors.append(AccessorDef(bufferView: uvBv, componentType: componentFloat, count: vCount, type: "VEC2", min: nil, max: nil))
            let (idxBv, idxCompType) = appendIndices(sm.indices, maxVert: max(0, vCount - 1))
            let idxAcc = accessors.count
            accessors.append(AccessorDef(bufferView: idxBv, componentType: idxCompType, count: sm.indices.count, type: "SCALAR", min: nil, max: nil))

            var jointsAcc: Int?
            var weightsAcc: Int?
            if skin != nil,
               let skinJoints = sm.skinJoints,
               let skinWeights = sm.skinWeights,
               skinJoints.count == vCount * 4,
               skinWeights.count == vCount * 4 {
                let jointsBv = appendUnsignedShorts(skinJoints, target: targetArrayBuffer)
                jointsAcc = accessors.count
                accessors.append(AccessorDef(bufferView: jointsBv, componentType: componentUnsignedShort, count: vCount, type: "VEC4", min: nil, max: nil))
                let weightsBv = appendFloats(skinWeights, target: targetArrayBuffer)
                weightsAcc = accessors.count
                accessors.append(AccessorDef(bufferView: weightsBv, componentType: componentFloat, count: vCount, type: "VEC4", min: nil, max: nil))
            }

            primRefs.append(GltfPrimRef(
                posAccessor: posAcc,
                normAccessor: normAcc,
                uvAccessor: uvAcc,
                idxAccessor: idxAcc,
                jointsAccessor: jointsAcc,
                weightsAccessor: weightsAcc,
                materialIdx: prim.materialIndex
            ))
        }

        var ibmAccessor: Int?
        if let skin, !skin.jointNames.isEmpty, skin.inverseBind.count == skin.jointNames.count {
            let flatIbm = skin.inverseBind.flatMap { $0 }
            let ibmBv = appendFloats(flatIbm, target: nil)
            ibmAccessor = accessors.count
            accessors.append(AccessorDef(
                bufferView: ibmBv,
                componentType: componentFloat,
                count: skin.jointNames.count,
                type: "MAT4",
                min: nil,
                max: nil
            ))
        }
        padBinTo4()
        let binBytes = bin

        var root: [String: Any] = [:]
        root["asset"] = ["version": "2.0", "generator": "Linkpoint Collada-to-glTF Converter"]
        root["scene"] = 0
        root["scenes"] = [["name": modelName, "nodes": [0]]]
        if let skin, let ibmAccessor {
            var meshNode: [String: Any] = ["name": modelName, "mesh": 0, "skin": 0]
            meshNode["children"] = Array(1 ... skin.jointNames.count)
            var nodes: [[String: Any]] = [meshNode]
            for jointName in skin.jointNames {
                nodes.append(["name": jointName])
            }
            root["nodes"] = nodes
            var skinDict: [String: Any] = [
                "joints": Array(1 ... skin.jointNames.count),
                "inverseBindMatrices": ibmAccessor,
            ]
            if skin.bindShape.count == 16 {
                skinDict["extras"] = ["bindShapeMatrix": skin.bindShape]
            }
            root["skins"] = [skinDict]
        } else {
            root["nodes"] = [["name": modelName, "mesh": 0]]
        }
        var meshPrims: [[String: Any]] = []
        for pr in primRefs {
            var attrs: [String: Any] = [
                "POSITION": pr.posAccessor,
                "NORMAL": pr.normAccessor,
                "TEXCOORD_0": pr.uvAccessor,
            ]
            if let jAcc = pr.jointsAccessor, let wAcc = pr.weightsAccessor {
                attrs["JOINTS_0"] = jAcc
                attrs["WEIGHTS_0"] = wAcc
            }
            var prim: [String: Any] = [
                "attributes": attrs,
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
        root["bufferViews"] = bufferViews.map { bv -> [String: Any] in
            var dict: [String: Any] = [
                "buffer": 0,
                "byteOffset": bv.byteOffset,
                "byteLength": bv.byteLength,
            ]
            if let target = bv.target {
                dict["target"] = target
            }
            return dict
        }
        root["accessors"] = accessors.map { acc -> [String: Any] in
            var a: [String: Any] = [
                "bufferView": acc.bufferView, "componentType": acc.componentType,
                "count": acc.count, "type": acc.type,
            ]
            if let min = acc.min { a["min"] = min }
            if let max = acc.max { a["max"] = max }
            return a
        }

        guard JSONSerialization.isValidJSONObject(root) else {
            throw AssetUploadError.conversionFailed("Failed to serialize glTF JSON: invalid JSON object")
        }
        let compactJson: Data
        do {
            compactJson = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
        } catch {
            throw AssetUploadError.conversionFailed("Failed to serialize glTF JSON: \(error.localizedDescription)")
        }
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

    private static func parseEffects(_ effectNodes: [XmlElement]) throws -> [String: ColladaMaterialInfo] {
        var out: [String: ColladaMaterialInfo] = [:]
        for eff in effectNodes {
            guard let id = eff.attributes["id"], !id.isEmpty else { continue }
            guard let profile = eff.firstChild(named: "profile_COMMON"),
                  let tech = profile.firstChild(named: "technique") else { continue }
            guard let shader = tech.firstChild(named: "phong") ?? tech.firstChild(named: "blinn")
                ?? tech.firstChild(named: "lambert") ?? tech.firstChild(named: "constant") else { continue }
            let diffuseColor = try (shader.firstChild(named: "diffuse")?.firstChild(named: "color")).map {
                try ColladaMeshParser.parseFloatList($0.text, wrapError: AssetUploadError.conversionFailed)
            }
            let emissionColor = try (shader.firstChild(named: "emission")?.firstChild(named: "color")).map {
                try ColladaMeshParser.parseFloatList($0.text, wrapError: AssetUploadError.conversionFailed)
            }
            let shininess: Float?
            if let shininessText = shader.firstChild(named: "shininess")?.firstChild(named: "float")?.text
                .trimmingCharacters(in: .whitespacesAndNewlines),
               let parsed = Float(shininessText) {
                guard parsed.isFinite else {
                    throw AssetUploadError.conversionFailed("Non-finite shininess value '\(shininessText)' in Collada material")
                }
                shininess = parsed
            } else {
                shininess = nil
            }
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
            &n, eps: 1e-12, fallback: SceneMath.Vec3(0, 1, 0)
        )
        return n
    }

    static func computeNormals(_ p: [Float], indices idx: [Int]) -> [Float] {
        SceneMath.computeSmoothNormals(
            positions: p, indices: idx,
            eps: 1e-12, fallback: SceneMath.Vec3(0, 1, 0)
        )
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
        let geometryId: String
        let positionIndices: [Int]
    }

    struct SkinParseResult {
        let skin: MeshSkin?
        let primitives: [ParsedPrimitive]
    }

    /// Parse raw XML bytes into an `XmlElement` tree. `XmlElement.parse`
    /// enforces full-payload encoding-aware DOCTYPE/ENTITY rejection,
    /// XMLParserDelegate DTD abort callbacks, and XML byte/element/depth/text
    /// resource caps.
    static func parseXmlDocument(
        _ xmlBytes: Data,
        wrapError: (String) -> Error
    ) throws -> XmlElement {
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
        options: Options = Options(),
        wrapError: (String) -> Error = AssetUploadError.conversionFailed
    ) throws -> [ParsedPrimitive] {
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
                let floats = try parseFloatList(fa.text, wrapError: wrapError)
                let accessor = src.firstChild(named: "technique_common")?.firstChild(named: "accessor")
                let stride: Int
                if let strideRaw = accessor?.attributes["stride"] {
                    guard let parsedStride = Int(strideRaw), parsedStride > 0 else {
                        throw wrapError("Invalid Collada accessor stride '\(strideRaw)'")
                    }
                    stride = parsedStride
                } else {
                    stride = 3
                }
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
                    let off: Int
                    if let offRaw = inp.attributes["offset"] {
                        guard let parsedOff = Int(offRaw), parsedOff >= 0 else {
                            throw wrapError("Invalid Collada input offset '\(offRaw)'")
                        }
                        off = parsedOff
                    } else {
                        off = 0
                    }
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
                guard let posSrcId, posOffset >= 0, let posData = floatArrays[posSrcId] else { continue }
                let normData = normSrcId.flatMap { floatArrays[$0] }
                let uvData = uvSrcId.flatMap { floatArrays[$0] }
                let (stride, strideOverflow) = maxOffset.addingReportingOverflow(1)
                guard !strideOverflow, stride > 0 else {
                    throw wrapError("Invalid Collada input stride")
                }
                let (minIndexCount, minCountOverflow) = stride.multipliedReportingOverflow(by: 3)
                guard !minCountOverflow else {
                    throw wrapError("Collada input stride overflow")
                }

                let rawIndices = parseIntList(pg.firstChild(named: "p")?.text ?? "")
                guard rawIndices.count >= minIndexCount else { continue }
                let vcountList: [Int] = pg.name == "polylist"
                    ? parseIntList(pg.firstChild(named: "vcount")?.text ?? "") : []

                let cornerCount = rawIndices.count / stride
                var triCorners: [Int] = []
                triCorners.reserveCapacity(cornerCount)
                if vcountList.isEmpty {
                    for c in 0 ..< (cornerCount - (cornerCount % 3)) { triCorners.append(c) }
                } else {
                    var cursor = 0
                    for vc in vcountList {
                        guard vc >= 0 else {
                            throw wrapError("Negative Collada polylist vcount \(vc)")
                        }
                        let (nextCursor, cursorOverflow) = cursor.addingReportingOverflow(vc)
                        if cursorOverflow || nextCursor > cornerCount { break }
                        if vc >= 3 {
                            for k in 1 ..< (vc - 1) {
                                triCorners.append(cursor)
                                triCorners.append(cursor + k)
                                triCorners.append(cursor + k + 1)
                            }
                        }
                        cursor = nextCursor
                    }
                }
                guard triCorners.count >= 3 else { continue }

                var vertKeyMap: [VertexCornerKey: Int] = [:]
                vertKeyMap.reserveCapacity(triCorners.count)
                var outPos: [Float] = []
                var outNorm: [Float] = []
                var outUv: [Float] = []
                var outPositionIndices: [Int] = []
                var outIdx: [Int] = Array(repeating: 0, count: triCorners.count)

                for (i, corner) in triCorners.enumerated() {
                    let base = corner * stride
                    let pi = rawIndices[base + posOffset]
                    guard pi >= 0 else {
                        throw wrapError("Negative position index \(pi) in Collada <p>")
                    }
                    let ni: Int
                    if normOffset >= 0 {
                        let rawNi = rawIndices[base + normOffset]
                        guard rawNi >= 0 else {
                            throw wrapError("Negative normal index \(rawNi) in Collada <p>")
                        }
                        ni = rawNi
                    } else {
                        ni = -1
                    }
                    let ui: Int
                    if uvOffset >= 0 {
                        let rawUi = rawIndices[base + uvOffset]
                        guard rawUi >= 0 else {
                            throw wrapError("Negative texcoord index \(rawUi) in Collada <p>")
                        }
                        ui = rawUi
                    } else {
                        ui = -1
                    }
                    let key = VertexCornerKey(positionIndex: pi, normalIndex: ni, uvIndex: ui)
                    if let mapped = vertKeyMap[key] {
                        outIdx[i] = mapped
                        continue
                    }
                    let idx = vertKeyMap.count
                    vertKeyMap[key] = idx
                    outPositionIndices.append(pi)
                    let pStride = posData.stride
                    let rx = safeFloat(posData.values, index: pi, stride: pStride, component: 0, default: 0) * options.scale
                    let ry = safeFloat(posData.values, index: pi, stride: pStride, component: 1, default: 0) * options.scale
                    let rz = safeFloat(posData.values, index: pi, stride: pStride, component: 2, default: 0) * options.scale
                    guard rx.isFinite, ry.isFinite, rz.isFinite else {
                        throw wrapError("Non-finite vertex position in Collada geometry")
                    }
                    transformVec3(rx, ry, rz, rotateZUp: options.rotateZUp, rotateXUp: options.rotateXUp, into: &outPos)

                    if let normData, ni >= 0 {
                        let nStride = normData.stride
                        let nx = safeFloat(normData.values, index: ni, stride: nStride, component: 0, default: 0)
                        let ny = safeFloat(normData.values, index: ni, stride: nStride, component: 1, default: 0)
                        let nz = safeFloat(normData.values, index: ni, stride: nStride, component: 2, default: 1)
                        transformVec3(nx, ny, nz, rotateZUp: options.rotateZUp, rotateXUp: options.rotateXUp, into: &outNorm)
                    }
                    if let uvData, ui >= 0 {
                        let uStride = uvData.stride
                        outUv.append(safeFloat(uvData.values, index: ui, stride: uStride, component: 0, default: 0))
                        outUv.append(safeFloat(uvData.values, index: ui, stride: uStride, component: 1, default: 0))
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
                let geomId = geomEl.attributes["id"] ?? ""
                primitives.append(ParsedPrimitive(
                    submesh: SubmeshInput(
                        name: "\(geomName) #\(pIdx)",
                        positions: posArr,
                        normals: normArr,
                        uvs: uvArr,
                        indices: outIdx
                    ),
                    materialSymbol: matSym,
                    geometryId: geomId,
                    positionIndices: outPositionIndices
                ))
            }
        }
        return primitives
    }

    /// Parse `<library_controllers>/<controller>/<skin>` elements into a
    /// `MeshSkin` (transposing COLLADA row-major 4x4 matrices into column-major
    /// order) and attach normalized top-4 per-vertex `(skinJoints, skinWeights)`
    /// onto matching primitives.
    static func parseSkins(
        in doc: XmlElement,
        primitives: [ParsedPrimitive],
        wrapError: (String) -> Error = AssetUploadError.malformedMesh
    ) throws -> SkinParseResult {
        let skinElements = doc.descendants(named: "skin")
        guard !skinElements.isEmpty else {
            return SkinParseResult(skin: nil, primitives: primitives)
        }

        let identityMat4: [Float] = [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]

        var primarySkin: MeshSkin?
        var weightsByGeometryId: [String: (joints: [[(Int, Float)]], jointCount: Int)] = [:]

        for skinEl in skinElements {
            let rawSource = skinEl.attributes["source"] ?? ""
            let geomId = rawSource.hasPrefix("#") ? String(rawSource.dropFirst()) : rawSource

            let bindShape: [Float]
            if let bsmEl = skinEl.firstChild(named: "bind_shape_matrix") {
                let raw = try parseFloatList(bsmEl.text, wrapError: wrapError)
                guard raw.count == 16 else {
                    throw wrapError("Collada <bind_shape_matrix> must contain 16 floats, found \(raw.count)")
                }
                bindShape = transposeRowMajor4x4(raw)
            } else {
                bindShape = identityMat4
            }

            var nameArrays: [String: [String]] = [:]
            var floatArrays: [String: [Float]] = [:]
            for src in skinEl.children(named: "source") {
                guard let srcId = src.attributes["id"], !srcId.isEmpty else { continue }
                if let na = src.firstChild(named: "Name_array") ?? src.firstChild(named: "IDREF_array") {
                    let tokens = na.text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                    nameArrays[srcId] = tokens
                }
                if let fa = src.firstChild(named: "float_array") {
                    floatArrays[srcId] = try parseFloatList(fa.text, wrapError: wrapError)
                }
            }

            guard let jointsEl = skinEl.firstChild(named: "joints") else {
                throw wrapError("Collada <skin> is missing <joints>")
            }
            var jointNamesSrcId: String?
            var invBindSrcId: String?
            for inp in jointsEl.children(named: "input") {
                let sem = inp.attributes["semantic"] ?? ""
                let raw = inp.attributes["source"] ?? ""
                let ref = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
                if sem == "JOINT" {
                    jointNamesSrcId = ref
                } else if sem == "INV_BIND_MATRIX" {
                    invBindSrcId = ref
                }
            }

            guard let jointNamesSrcId, let jointNames = nameArrays[jointNamesSrcId], !jointNames.isEmpty else {
                throw wrapError("Collada <skin> has no valid JOINT name array")
            }
            guard jointNames.count <= 254 else {
                throw wrapError("Collada <skin> joint count \(jointNames.count) exceeds maximum supported (254)")
            }

            var inverseBinds: [[Float]] = []
            if let invBindSrcId, let rawIbm = floatArrays[invBindSrcId] {
                guard rawIbm.count == jointNames.count * 16 else {
                    throw wrapError(
                        "Collada <skin> INV_BIND_MATRIX float count \(rawIbm.count) does not match \(jointNames.count) joints"
                    )
                }
                inverseBinds.reserveCapacity(jointNames.count)
                for j in 0 ..< jointNames.count {
                    let slice = Array(rawIbm[(j * 16) ..< ((j + 1) * 16)])
                    inverseBinds.append(transposeRowMajor4x4(slice))
                }
            } else {
                inverseBinds = Array(repeating: identityMat4, count: jointNames.count)
            }

            guard let vwEl = skinEl.firstChild(named: "vertex_weights") else {
                throw wrapError("Collada <skin> is missing <vertex_weights>")
            }
            var jointOffset = -1
            var weightOffset = -1
            var weightSrcId: String?
            var maxOffset = 0
            for inp in vwEl.children(named: "input") {
                let sem = inp.attributes["semantic"] ?? ""
                let off: Int
                if let offRaw = inp.attributes["offset"] {
                    guard let parsed = Int(offRaw), parsed >= 0 else {
                        throw wrapError("Invalid Collada <vertex_weights> offset '\(offRaw)'")
                    }
                    off = parsed
                } else {
                    off = 0
                }
                maxOffset = max(maxOffset, off)
                let raw = inp.attributes["source"] ?? ""
                let ref = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
                if sem == "JOINT" {
                    jointOffset = off
                } else if sem == "WEIGHT" {
                    weightOffset = off
                    weightSrcId = ref
                }
            }

            guard jointOffset >= 0, weightOffset >= 0,
                  let weightSrcId, let weightValues = floatArrays[weightSrcId] else {
                throw wrapError("Collada <vertex_weights> missing JOINT or WEIGHT source")
            }
            let stride = maxOffset + 1
            let vcounts = parseIntList(vwEl.firstChild(named: "vcount")?.text ?? "")
            let vIndices = parseIntList(vwEl.firstChild(named: "v")?.text ?? "")

            var perPositionInfluences: [[(Int, Float)]] = []
            perPositionInfluences.reserveCapacity(vcounts.count)
            var cursor = 0
            for count in vcounts {
                guard count >= 0 else {
                    throw wrapError("Negative Collada <vertex_weights> vcount \(count)")
                }
                var influences: [(Int, Float)] = []
                influences.reserveCapacity(count)
                for _ in 0 ..< count {
                    guard cursor + stride <= vIndices.count else {
                        throw wrapError("Truncated Collada <vertex_weights> <v> array")
                    }
                    let jIdx = vIndices[cursor + jointOffset]
                    let wIdx = vIndices[cursor + weightOffset]
                    cursor += stride
                    guard jIdx >= 0, jIdx < jointNames.count else {
                        throw wrapError("Collada skin joint index \(jIdx) out of bounds for \(jointNames.count) joints")
                    }
                    guard wIdx >= 0, wIdx < weightValues.count else {
                        throw wrapError("Collada skin weight index \(wIdx) out of bounds for \(weightValues.count) weights")
                    }
                    let w = weightValues[wIdx]
                    guard w.isFinite, w >= 0 else {
                        throw wrapError("Invalid Collada skin weight \(w)")
                    }
                    if w > 0 {
                        influences.append((jIdx, w))
                    }
                }
                perPositionInfluences.append(influences)
            }

            if primarySkin == nil {
                primarySkin = MeshSkin(
                    jointNames: jointNames,
                    bindShape: bindShape,
                    inverseBind: inverseBinds
                )
            }
            weightsByGeometryId[geomId] = (perPositionInfluences, jointNames.count)
        }

        let updatedPrimitives: [ParsedPrimitive] = try primitives.map { prim in
            let lookup = weightsByGeometryId[prim.geometryId] ?? weightsByGeometryId.values.first
            guard let lookup else { return prim }
            let vCount = prim.submesh.positions.count / 3
            var flatJoints = [Int](repeating: 0, count: vCount * 4)
            var flatWeights = [Float](repeating: 0, count: vCount * 4)
            for v in 0 ..< vCount {
                let pi = v < prim.positionIndices.count ? prim.positionIndices[v] : v
                guard pi >= 0, pi < lookup.joints.count else {
                    throw wrapError("Collada skin vertex index \(pi) out of bounds for \(lookup.joints.count) skinned vertices")
                }
                let sorted = lookup.joints[pi].sorted { $0.1 > $1.1 }.prefix(4)
                let totalWeight = sorted.reduce(Float(0)) { $0 + $1.1 }
                if totalWeight > 1e-6 {
                    for (slot, pair) in sorted.enumerated() {
                        flatJoints[v * 4 + slot] = pair.0
                        flatWeights[v * 4 + slot] = pair.1 / totalWeight
                    }
                }
            }
            let skinnedSubmesh = SubmeshInput(
                name: prim.submesh.name,
                positions: prim.submesh.positions,
                normals: prim.submesh.normals,
                uvs: prim.submesh.uvs,
                indices: prim.submesh.indices,
                skinJoints: flatJoints,
                skinWeights: flatWeights
            )
            return ParsedPrimitive(
                submesh: skinnedSubmesh,
                materialSymbol: prim.materialSymbol,
                geometryId: prim.geometryId,
                positionIndices: prim.positionIndices
            )
        }

        return SkinParseResult(skin: primarySkin, primitives: updatedPrimitives)
    }

    private static func transposeRowMajor4x4(_ m: [Float]) -> [Float] {
        var out = [Float](repeating: 0, count: 16)
        for row in 0 ..< 4 {
            for col in 0 ..< 4 {
                out[col * 4 + row] = m[row * 4 + col]
            }
        }
        return out
    }

    static func parseFloatList(
        _ raw: String,
        wrapError: (String) -> Error = AssetUploadError.conversionFailed
    ) throws -> [Float] {
        var out: [Float] = []
        for token in raw.split(whereSeparator: { $0.isWhitespace }) {
            if let value = Float(token) {
                guard value.isFinite else {
                    throw wrapError("Non-finite float value '\(token)' in Collada XML")
                }
                out.append(value)
            }
        }
        return out
    }

    static func parseIntList(_ raw: String) -> [Int] {
        raw.split { $0.isWhitespace }.compactMap { Int($0) }
    }

    private static func safeFloat(
        _ values: [Float],
        index: Int,
        stride: Int,
        component: Int,
        default fallback: Float = 0
    ) -> Float {
        guard index >= 0, stride > 0, component >= 0 else { return fallback }
        let (base, mulOverflow) = index.multipliedReportingOverflow(by: stride)
        guard !mulOverflow else { return fallback }
        let (pos, addOverflow) = base.addingReportingOverflow(component)
        guard !addOverflow, pos >= 0, pos < values.count else { return fallback }
        return values[pos]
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
    struct Limits {
        let maxXmlBytes: Int
        let maxElementCount: Int
        let maxNestingDepth: Int
        let maxTotalTextLength: Int

        static let `default` = Limits(
            maxXmlBytes: 32 * 1024 * 1024,
            maxElementCount: 200_000,
            maxNestingDepth: 128,
            maxTotalTextLength: 32 * 1024 * 1024
        )
    }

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

    static func parse(_ data: Data, limits: Limits = .default) throws -> XmlElement {
        guard data.count <= limits.maxXmlBytes else {
            throw AssetUploadError.conversionFailed(
                "XML payload size (\(data.count) bytes) exceeds maximum allowed (\(limits.maxXmlBytes) bytes)"
            )
        }
        if containsForbiddenDeclaration(data) {
            throw AssetUploadError.conversionFailed("DOCTYPE / ENTITY declarations are not allowed")
        }
        let builder = XmlTreeBuilder(limits: limits)
        let parser = XMLParser(data: data)
        parser.delegate = builder
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), builder.error == nil, let root = builder.root else {
            if let uploadError = builder.error as? AssetUploadError {
                throw uploadError
            }
            throw AssetUploadError.conversionFailed(builder.error?.localizedDescription ?? "parse error")
        }
        return root
    }

    /// Encoding-aware full-payload scan for `<!DOCTYPE` / `<!ENTITY` so bare
    /// DOCTYPE declarations (which do not trigger XMLParser subset callbacks)
    /// cannot bypass hardening via UTF-16/UTF-32 or >8 KiB leading comments.
    private static func containsForbiddenDeclaration(_ data: Data) -> Bool {
        let decoded = decodeXmlTextForScan(data)
        return decoded.range(of: "<!DOCTYPE", options: .caseInsensitive) != nil
            || decoded.range(of: "<!ENTITY", options: .caseInsensitive) != nil
    }

    private static func decodeXmlTextForScan(_ data: Data) -> String {
        let prefix = [UInt8](data.prefix(4))
        if prefix.count >= 4 {
            if prefix[0] == 0x00 && prefix[1] == 0x00 && prefix[2] == 0xFE && prefix[3] == 0xFF,
               let text = String(data: data, encoding: .utf32BigEndian) {
                return text
            }
            if prefix[0] == 0xFF && prefix[1] == 0xFE && prefix[2] == 0x00 && prefix[3] == 0x00,
               let text = String(data: data, encoding: .utf32LittleEndian) {
                return text
            }
        }
        if prefix.count >= 2 {
            if (prefix[0] == 0xFE && prefix[1] == 0xFF) || (prefix[0] == 0xFF && prefix[1] == 0xFE),
               let text = String(data: data, encoding: .utf16) {
                return text
            }
            if prefix[0] == 0x00 && prefix[1] != 0x00,
               let text = String(data: data, encoding: .utf16BigEndian) {
                return text
            }
            if prefix[0] != 0x00 && prefix[1] == 0x00,
               let text = String(data: data, encoding: .utf16LittleEndian) {
                return text
            }
        }
        return String(decoding: data, as: UTF8.self)
    }
}

private final class XmlTreeBuilder: NSObject, XMLParserDelegate {
    private let limits: XmlElement.Limits
    var root: XmlElement?
    private var stack: [XmlElement] = []
    private var elementCount: Int = 0
    private var totalTextLength: Int = 0
    var error: Error?

    init(limits: XmlElement.Limits) {
        self.limits = limits
        super.init()
    }

    private func abort(_ parser: XMLParser, message: String) {
        if error == nil {
            error = AssetUploadError.conversionFailed(message)
        }
        parser.abortParsing()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        guard error == nil else { return }
        elementCount += 1
        if elementCount > limits.maxElementCount {
            abort(parser, message: "XML element count exceeds maximum allowed (\(limits.maxElementCount))")
            return
        }
        if stack.count + 1 > limits.maxNestingDepth {
            abort(parser, message: "XML nesting depth exceeds maximum allowed (\(limits.maxNestingDepth))")
            return
        }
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
        guard error == nil else { return }
        let (nextLength, overflow) = totalTextLength.addingReportingOverflow(string.count)
        if overflow || nextLength > limits.maxTotalTextLength {
            abort(parser, message: "XML cumulative text length exceeds maximum allowed (\(limits.maxTotalTextLength))")
            return
        }
        totalTextLength = nextLength
        stack.last?.text += string
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        if error == nil {
            error = parseError
        }
    }

    // Reject all DTD and entity declarations immediately by aborting parsing.
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
        abort(parser, message: "DOCTYPE / ENTITY declarations are not allowed (internal entity '\(name)')")
    }

    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) {
        abort(parser, message: "DOCTYPE / ENTITY declarations are not allowed (external entity '\(name)')")
    }

    func parser(_ parser: XMLParser, foundUnparsedEntityDeclarationWithName name: String, publicID: String?, systemID: String?, notationName: String?) {
        abort(parser, message: "DOCTYPE / ENTITY declarations are not allowed (unparsed entity '\(name)')")
    }

    func parser(_ parser: XMLParser, foundElementDeclarationWithName elementName: String, model: String) {
        abort(parser, message: "DOCTYPE / ENTITY declarations are not allowed (element declaration '\(elementName)')")
    }

    func parser(_ parser: XMLParser, foundAttributeDeclarationWithName attributeName: String, forElement elementName: String, type: String?, defaultValue: String?) {
        abort(parser, message: "DOCTYPE / ENTITY declarations are not allowed (attribute declaration '\(attributeName)')")
    }

    func parser(_ parser: XMLParser, foundNotationDeclarationWithName name: String, publicID: String?, systemID: String?) {
        abort(parser, message: "DOCTYPE / ENTITY declarations are not allowed (notation declaration '\(name)')")
    }

    // External entities are never resolved; an unresolved entity is a parse
    // failure for our purposes (trunk: external-general-entities = false).
    func parser(_ parser: XMLParser, foundUnresolvedEntityWithName name: String) {
        abort(parser, message: "Unresolved entity &\(name); in Collada XML")
    }
}
