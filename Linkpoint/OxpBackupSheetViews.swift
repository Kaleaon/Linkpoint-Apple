// OxpBackupSheetViews.swift — Native SwiftUI `.oxp` backup export and import
// sheets, `FileDocument` wrapper, and live Build Studio / `CommerceInventoryStore`
// adapter. Excluded from Linux SwiftPM `LinkpointCore` in `Package.swift`;
// registered in `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`.

import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Firestorm / OpenSimulator zipped LLSD `.oxp` object backup archive type.
    static var oxpArchive: UTType {
        UTType(filenameExtension: "oxp") ?? .zip
    }
}

/// Native SwiftUI `FileDocument` wrapper for exporting `.oxp` backup archives.
struct OxpBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.oxpArchive, .zip, .data] }

    var archiveData: Data

    init(archiveData: Data = Data()) {
        self.archiveData = archiveData
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.archiveData = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: archiveData)
    }
}

/// Live runtime closures injected by Build Studio / `WorldViewportHostView` to
/// execute `.oxp` export auditing, texture fetching, `NewFileAgentInventory`
/// fee quoting & uploading, prim rezzing, parameter application, and linking.
@MainActor
struct OxpBackupUiClosures {
    var buildExportAudit: () -> OxpExportAudit
    var exportHeader: () -> OxpArchiveHeader
    var fetchTextureBytes: @Sendable (UUID) async -> Data?
    var quoteTextureUpload: @Sendable (String) async throws -> Int
    var uploadTexture: @Sendable (_ originalId: UUID, _ name: String, _ data: Data) async throws -> UUID
    var rezPrim: @Sendable (_ prim: OxpPrimRecord, _ targetPosition: OxpVec3) async -> Int64?
    var applyPrimParameters: @Sendable (
        _ localId: Int64,
        _ prim: OxpPrimRecord,
        _ targetPosition: OxpVec3,
        _ textureRemap: [UUID: UUID]
    ) async -> Bool
    var linkPrims: @Sendable (_ localIds: [Int64]) async -> Bool
    var localAnchorPosition: () -> OxpVec3
}

/// Live adapter translating `WorldRenderPrim` / `BuildStudioTarget` /
/// `CommerceInventoryStore` state into `OxpBackupUiClosures`.
enum OxpBackupLiveAdapter {
    @MainActor
    static func makeClosures(
        target: BuildStudioTarget,
        store: CommerceInventoryStore,
        selfId: UUID?,
        policyMode: OxpExportPolicyMode,
        regionName: String,
        gridName: String,
        authorName: String,
        anchorPosition: @escaping () -> OxpVec3,
        scenePrimsProvider: @escaping () -> [WorldRenderPrim]
    ) -> OxpBackupUiClosures {
        OxpBackupUiClosures(
            buildExportAudit: {
                let candidates = collectExportCandidates(
                    target: target,
                    store: store,
                    scenePrims: scenePrimsProvider()
                )
                let inventoryMeta = buildTextureInventoryIndex(from: store)
                return OxpExportCoordinator.audit(
                    candidates: candidates,
                    selfId: selfId,
                    policyMode: policyMode,
                    textureInventoryByAssetId: inventoryMeta,
                    fallbackName: target.label
                )
            },
            exportHeader: {
                OxpArchiveHeader(
                    version: "0.5",
                    client: "Linkpoint",
                    creationDate: ISO8601DateFormatter().string(from: Date()),
                    author: authorName,
                    grid: gridName,
                    region: regionName
                )
            },
            fetchTextureBytes: { _ in
                // Raw texture bytes are served from local cache when available;
                // missing remote bytes are reported as warnings by the coordinator.
                nil
            },
            quoteTextureUpload: { textureName in
                let folderId = store.uploadFolderId(forTypeDefault: 0)
                let quote = try await store.requestNewFileAgentInventoryQuote(
                    name: textureName,
                    description: "OXP backup texture",
                    assetType: "texture",
                    inventoryType: "texture",
                    expectedUploadCost: 10,
                    targetFolderId: folderId
                )
                return quote.uploadPrice
            },
            uploadTexture: { _, textureName, data in
                let folderId = store.uploadFolderId(forTypeDefault: 0)
                let quote = try await store.requestNewFileAgentInventoryQuote(
                    name: textureName,
                    description: "OXP backup texture",
                    assetType: "texture",
                    inventoryType: "texture",
                    expectedUploadCost: 10,
                    targetFolderId: folderId
                )
                let completion = try await store.confirmNewFileAgentInventoryUpload(
                    quote: quote,
                    payload: data
                )
                return completion.newAssetId
            },
            rezPrim: { prim, targetPosition in
                let beforeIds = Set(scenePrimsProvider().map(\.localId))
                let preset = resolveCreationPreset(for: prim.volume)
                let pos = SIMD3<Float>(
                    Float(targetPosition.x),
                    Float(targetPosition.y),
                    Float(targetPosition.z)
                )
                let scale = SIMD3<Float>(
                    Float(prim.scale.x),
                    Float(prim.scale.y),
                    Float(prim.scale.z)
                )
                let dispatched = store.createPrim(preset: preset, at: pos, scale: scale)
                guard dispatched else { return nil }
                // Poll briefly for the newly spawned prim localId in the scene snapshot.
                for _ in 0 ..< 15 {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    let current = scenePrimsProvider()
                    if let spawned = current.first(where: { !beforeIds.contains($0.localId) && !$0.isAvatar }) {
                        return spawned.localId
                    }
                }
                return nil
            },
            applyPrimParameters: { localId, prim, targetPosition, textureRemap in
                let shape = buildShapeDraft(from: prim.volume)
                let shapeOk = store.updateObjectShape(localId: localId, shape: shape)

                let quat = simd_quatf(
                    ix: Float(prim.rotation.x),
                    iy: Float(prim.rotation.y),
                    iz: Float(prim.rotation.z),
                    r: Float(prim.rotation.w)
                )
                let transform = BuildStudioObjectTransform(
                    position: SIMD3<Float>(
                        Float(targetPosition.x),
                        Float(targetPosition.y),
                        Float(targetPosition.z)
                    ),
                    rotation: quat,
                    scale: SIMD3<Float>(
                        Float(prim.scale.x),
                        Float(prim.scale.y),
                        Float(prim.scale.z)
                    ),
                    coordinateSpace: .region
                )
                let transformOk = store.updateObjectTransform(localId: localId, transform: transform)

                let nameOk = store.setObjectName(localId: localId, name: prim.name)
                let descOk = prim.description.isEmpty
                    ? true
                    : store.setObjectDescription(localId: localId, description: prim.description)

                let flags = BuildStudioObjectFlags(
                    locked: prim.flags.locked,
                    physical: prim.flags.physical,
                    temporary: prim.flags.temporary,
                    phantom: prim.flags.phantom,
                    castsShadows: prim.flags.castsShadows
                )
                let flagsOk = store.updateObjectFlags(localId: localId, flags: flags)

                let mat = BuildStudioPhysicalMaterial(wireValue: prim.physicalMaterial)
                let matOk = store.setObjectMaterial(localId: localId, material: mat)

                var extraOk = true
                if let flex = prim.extraParams.flexible {
                    let flexParams = FlexibleParams(
                        softness: flex.softness,
                        gravity: Float(flex.gravity),
                        drag: Float(flex.drag),
                        wind: Float(flex.wind),
                        tension: Float(flex.tension),
                        force: SIMD3<Float>(Float(flex.force.x), Float(flex.force.y), Float(flex.force.z))
                    )
                    extraOk = store.updateObjectExtraParams(
                        localId: localId,
                        paramType: BuildStudioExtraParamType.flexible,
                        inUse: true,
                        data: flexParams.clamped().encode()
                    ) && extraOk
                }
                if let light = prim.extraParams.light {
                    let lightParams = LightParams(
                        colorR: light.colorR,
                        colorG: light.colorG,
                        colorB: light.colorB,
                        intensity: light.intensity,
                        radius: light.radius,
                        falloff: light.falloff
                    )
                    extraOk = store.updateObjectExtraParams(
                        localId: localId,
                        paramType: BuildStudioExtraParamType.light,
                        inUse: true,
                        data: Array(BuildStudioFeaturesDraft.clampLight(lightParams).encode())
                    ) && extraOk
                }
                if let lightImg = prim.extraParams.lightImage {
                    let mappedId = textureRemap[lightImg.textureId] ?? lightImg.textureId
                    let imgParams = LightImageParams(
                        textureId: mappedId,
                        fov: lightImg.fov,
                        focus: lightImg.focus,
                        ambiance: lightImg.ambiance
                    )
                    extraOk = store.updateObjectExtraParams(
                        localId: localId,
                        paramType: BuildStudioExtraParamType.lightImage,
                        inUse: true,
                        data: Array(BuildStudioFeaturesDraft.clampLightImage(imgParams).encode())
                    ) && extraOk
                }
                if let probe = prim.extraParams.reflectionProbe {
                    let probeParams = ReflectionProbeParams(
                        ambiance: Float(probe.ambiance),
                        clipDistance: Float(probe.clipDistance),
                        volumeType: probe.volumeType == 1 ? .box : .sphere,
                        isDynamic: probe.isDynamic,
                        isMirror: probe.isMirror
                    )
                    extraOk = store.updateObjectExtraParams(
                        localId: localId,
                        paramType: BuildStudioExtraParamType.reflectionProbe,
                        inUse: true,
                        data: probeParams.clamped().encode()
                    ) && extraOk
                }

                let textureEntry = OxpImportCoordinator.buildTextureEntry(
                    for: prim,
                    textureRemap: textureRemap
                )
                let texOk = store.applyLegacyObjectTexture(
                    localId: localId,
                    faceIndex: -1,
                    textureEntry: textureEntry
                )

                return shapeOk && transformOk && nameOk && descOk && flagsOk && matOk && extraOk && texOk
            },
            linkPrims: { localIds in
                store.linkObjects(localIds: localIds)
            },
            localAnchorPosition: anchorPosition
        )
    }

    @MainActor
    private static func collectExportCandidates(
        target: BuildStudioTarget,
        store: CommerceInventoryStore,
        scenePrims: [WorldRenderPrim]
    ) -> [OxpExportCandidatePrim] {
        let byLocalId = Dictionary(uniqueKeysWithValues: scenePrims.map { ($0.localId, $0) })
        let orderedIds: [Int64]
        if !target.linksetParts.isEmpty {
            orderedIds = target.linksetParts
                .sorted { $0.linkNumber < $1.linkNumber }
                .map(\.localId)
        } else if !target.selectedLocalIds.isEmpty {
            orderedIds = target.selectedLocalIds
        } else if target.localId > 0 {
            orderedIds = [target.localId]
        } else {
            orderedIds = []
        }

        return orderedIds.enumerated().map { idx, localId in
            let renderPrim = byLocalId[localId]
            let meta = store.objectPropertiesByLocalId[localId]
            let texEntry = store.textureEntryForObject(localId: localId)
                ?? (localId == target.localId ? target.initialTextureEntry : nil)

            var perms = target.permissions
            if let meta {
                perms.creatorId = meta.creatorId
                perms.ownerId = meta.ownerId
                perms.ownerMask = meta.ownerMask
                perms.everyoneMask = meta.everyoneMask
                perms.baseMask = meta.baseMask
                perms.canModify = (meta.ownerMask & BuildStudioPermissionMask.modify) != 0
                perms.canCopy = (meta.ownerMask & BuildStudioPermissionMask.copy) != 0
                perms.canTransfer = (meta.ownerMask & BuildStudioPermissionMask.transfer) != 0
            }
            if let renderPrim, renderPrim.sculptKind == .mesh {
                perms.isMesh = true
            }

            let primRecord = makePrimRecord(
                localId: localId,
                linkNumber: idx + 1,
                renderPrim: renderPrim,
                meta: meta,
                textureEntry: texEntry,
                fallbackTarget: target
            )
            return OxpExportCandidatePrim(localId: localId, prim: primRecord, permissions: perms)
        }
    }

    private static func makePrimRecord(
        localId: Int64,
        linkNumber: Int,
        renderPrim: WorldRenderPrim?,
        meta: WorldObjectMetadata?,
        textureEntry: TextureEntry?,
        fallbackTarget: BuildStudioTarget
    ) -> OxpPrimRecord {
        let name = meta?.name.isEmpty == false ? (meta?.name ?? fallbackTarget.label)
            : (renderPrim?.name ?? fallbackTarget.label)
        let desc = meta?.descriptionText ?? ""

        let pos: OxpVec3
        let rot: OxpQuat
        let scale: OxpVec3
        let volume: OxpPrimVolume
        var extraParams = OxpPrimExtraParams()
        var flags = OxpPrimFlags()

        if let rp = renderPrim {
            pos = OxpVec3(x: Double(rp.position.x), y: Double(rp.position.y), z: Double(rp.position.z))
            rot = OxpQuat(
                x: Double(rp.rotation.imag.x),
                y: Double(rp.rotation.imag.y),
                z: Double(rp.rotation.imag.z),
                w: Double(rp.rotation.real)
            )
            scale = OxpVec3(x: Double(rp.scale.x), y: Double(rp.scale.y), z: Double(rp.scale.z))
            let p = rp.primParams
            volume = OxpPrimVolume(
                pathCurve: p.pathCurve,
                profileCurve: p.profileCurve,
                pathBegin: Double(p.pathBegin),
                pathEnd: Double(p.pathEnd),
                pathScaleX: Double(p.pathScaleX),
                pathScaleY: Double(p.pathScaleY),
                pathShearX: Double(p.shearX),
                pathShearY: Double(p.shearY),
                pathTwist: Double(p.twist),
                pathTwistBegin: Double(p.twistBegin),
                pathRadiusOffset: Double(p.radiusOffset),
                pathTaperX: Double(p.taperX),
                pathTaperY: Double(p.taperY),
                pathRevolutions: Double(p.revolutions),
                pathSkew: Double(p.skew),
                profileBegin: Double(p.profileBegin),
                profileEnd: Double(p.profileEnd),
                profileHollow: Double(p.profileHollow)
            )
            flags.physical = rp.isPhysical
            if let flex = rp.flexibleParams {
                extraParams.flexible = OxpFlexibleExtraParam(
                    softness: flex.softness,
                    gravity: Double(flex.gravity),
                    drag: Double(flex.drag),
                    wind: Double(flex.wind),
                    tension: Double(flex.tension),
                    force: OxpVec3(x: Double(flex.force.x), y: Double(flex.force.y), z: Double(flex.force.z))
                )
            }
            if rp.isLight, let light = rp.lightParams {
                extraParams.light = OxpLightExtraParam(
                    colorR: light.colorR,
                    colorG: light.colorG,
                    colorB: light.colorB,
                    colorA: 1.0,
                    intensity: light.intensity,
                    radius: light.radius,
                    falloff: light.falloff
                )
            }
            if let lightImg = rp.lightImageParams, lightImg.isSpotlight {
                extraParams.lightImage = OxpLightImageExtraParam(
                    textureId: lightImg.textureId,
                    fov: lightImg.fov,
                    focus: lightImg.focus,
                    ambiance: lightImg.ambiance
                )
            }
            if let probe = rp.reflectionProbeParams {
                extraParams.reflectionProbe = OxpReflectionProbeExtraParam(
                    ambiance: Double(probe.ambiance),
                    clipDistance: Double(probe.clipDistance),
                    volumeType: probe.volumeType.rawValue,
                    isDynamic: probe.isDynamic,
                    isMirror: probe.isMirror
                )
            }
            if rp.sculptKind == .other, let sculptId = rp.sculptAssetId {
                extraParams.sculpt = OxpSculptExtraParam(textureId: sculptId, sculptType: rp.sculptType)
            }
        } else {
            let t = fallbackTarget.initialTransform
            let q = t.quaternion
            pos = OxpVec3(x: Double(t.position.x), y: Double(t.position.y), z: Double(t.position.z))
            rot = OxpQuat(x: Double(q.imag.x), y: Double(q.imag.y), z: Double(q.imag.z), w: Double(q.real))
            scale = OxpVec3(x: Double(t.scale.x), y: Double(t.scale.y), z: Double(t.scale.z))
            let s = fallbackTarget.initialShape
            volume = OxpPrimVolume(
                pathCurve: s.pathCurve,
                profileCurve: s.profileCurve,
                pathBegin: Double(s.pathBegin),
                pathEnd: Double(s.pathEnd),
                pathScaleX: Double(s.holeSizeX),
                pathScaleY: Double(s.holeSizeY),
                pathShearX: Double(s.shearX),
                pathShearY: Double(s.shearY),
                pathTwist: Double(s.twistEndDegrees / 180.0),
                pathTwistBegin: Double(s.twistBeginDegrees / 180.0),
                pathRadiusOffset: Double(s.radiusOffset),
                pathTaperX: Double(s.taperX),
                pathTaperY: Double(s.taperY),
                pathRevolutions: Double(s.revolutions),
                pathSkew: Double(s.skew),
                profileBegin: Double(s.profileBegin),
                profileEnd: Double(s.profileEnd),
                profileHollow: Double(s.profileHollow)
            )
            flags = OxpPrimFlags(
                physical: fallbackTarget.initialFlags.physical,
                temporary: fallbackTarget.initialFlags.temporary,
                phantom: fallbackTarget.initialFlags.phantom,
                locked: fallbackTarget.initialFlags.locked,
                castsShadows: fallbackTarget.initialFlags.castsShadows
            )
        }

        var defaultTexture: OxpFaceTextureRecord?
        var faceTextures: [OxpFaceTextureRecord] = []
        if let entry = textureEntry {
            defaultTexture = mapFaceAppearance(entry.defaultFace, faceIndex: -1)
            for faceIdx in entry.explicitFaces.sorted() {
                faceTextures.append(mapFaceAppearance(entry.face(faceIdx), faceIndex: faceIdx))
            }
        }

        var pbrOverrides: [OxpPbrMaterialOverride] = []
        if localId == fallbackTarget.localId {
            for (faceIdx, matId) in fallbackTarget.initialMaterialIds.enumerated()
                where CapabilityAssetSentinelPolicy.mayAuditMaterialId(matId) {
                pbrOverrides.append(OxpPbrMaterialOverride(faceIndex: faceIdx, materialId: matId))
            }
        }

        return OxpPrimRecord(
            name: name,
            description: desc,
            linkNumber: linkNumber,
            position: pos,
            rotation: rot,
            scale: scale,
            physicalMaterial: renderPrim?.physicalMaterial ?? BuildStudioPhysicalMaterial.wood.rawValue,
            clickAction: meta?.clickAction ?? renderPrim?.clickAction ?? 0,
            flags: flags,
            volume: volume,
            extraParams: extraParams,
            defaultTexture: defaultTexture,
            faceTextures: faceTextures,
            pbrMaterialOverrides: pbrOverrides,
            skippedContentsCount: (renderPrim?.isScripted == true ? 1 : 0)
        )
    }

    private static func mapFaceAppearance(
        _ face: FaceAppearance,
        faceIndex: Int
    ) -> OxpFaceTextureRecord {
        OxpFaceTextureRecord(
            faceIndex: faceIndex,
            textureId: face.textureId,
            colorR: face.color.count > 0 ? Double(face.color[0]) : 1.0,
            colorG: face.color.count > 1 ? Double(face.color[1]) : 1.0,
            colorB: face.color.count > 2 ? Double(face.color[2]) : 1.0,
            colorA: face.color.count > 3 ? Double(face.color[3]) : 1.0,
            repeatU: Double(face.repeatU),
            repeatV: Double(face.repeatV),
            offsetU: Double(face.offsetU),
            offsetV: Double(face.offsetV),
            rotationRadians: Double(face.rotation),
            glow: Double(face.glow),
            fullbright: face.fullbright,
            bump: face.bump,
            shiny: face.shiny,
            texGen: face.texGen,
            hasMedia: face.hasMedia
        )
    }

    @MainActor
    private static func buildTextureInventoryIndex(
        from store: CommerceInventoryStore
    ) -> [UUID: OxpTextureInventoryMetadata] {
        var index: [UUID: OxpTextureInventoryMetadata] = [:]
        for item in store.inventorySnapshot.items.values {
            guard let assetId = item.assetId,
                  CapabilityAssetSentinelPolicy.mayIndexInventoryAssetIdForExport(assetId) else {
                continue
            }
            index[assetId] = OxpTextureInventoryMetadata(
                assetId: assetId,
                name: item.name,
                creatorId: item.creatorId,
                ownerId: item.ownerId,
                ownerMask: Int64(item.ownerMask),
                everyoneMask: Int64(item.everyoneMask),
                baseMask: Int64(item.baseMask)
            )
        }
        return index
    }

    private static func resolveCreationPreset(for volume: OxpPrimVolume) -> PrimCreationPreset {
        switch BuildStudioPrimType(pathCurve: volume.pathCurve, profileCurve: volume.profileCurve) {
        case .cylinder: return .cylinder
        case .prism: return .prism
        case .sphere: return .sphere
        case .torus: return .torus
        case .tube: return .tube
        case .ring: return .ring
        default: return .box
        }
    }

    private static func buildShapeDraft(from volume: OxpPrimVolume) -> BuildStudioPrimShapeDraft {
        BuildStudioPrimShapeDraft(
            pathCurve: volume.pathCurve,
            profileCurve: volume.profileCurve,
            pathBegin: Float(volume.pathBegin),
            pathEnd: Float(volume.pathEnd),
            profileHollow: Float(volume.profileHollow),
            twistBeginDegrees: Float(volume.pathTwistBegin * 180.0),
            twistEndDegrees: Float(volume.pathTwist * 180.0),
            taperX: Float(volume.pathTaperX),
            taperY: Float(volume.pathTaperY),
            shearX: Float(volume.pathShearX),
            shearY: Float(volume.pathShearY),
            revolutions: Float(volume.pathRevolutions),
            skew: Float(volume.pathSkew),
            radiusOffset: Float(volume.pathRadiusOffset),
            profileBegin: Float(volume.profileBegin),
            profileEnd: Float(volume.profileEnd),
            holeSizeX: Float(volume.pathScaleX),
            holeSizeY: Float(volume.pathScaleY)
        )
    }
}

// MARK: - Export Sheet View

struct OxpExportSheetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let closures: OxpBackupUiClosures
    let onDismiss: () -> Void
    let onCompleted: (BuildStudioStatus) -> Void

    @State private var audit: OxpExportAudit?
    @State private var progress: OxpTransferProgress?
    @State private var exportTask: Task<Void, Never>?
    @State private var exportDocument = OxpBackupDocument()
    @State private var exportFilename = "LinkpointBackup.oxp"
    @State private var showingFileExporter = false
    @State private var errorMessage: String?

    private let minTouchTarget: CGFloat = 48

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let errorMessage {
                        BuildStudioStatusBanner(status: BuildStudioStatus(message: errorMessage, isError: true))
                    }

                    if let audit {
                        summarySection(audit)
                        if !audit.blockedPrims.isEmpty || !audit.blockedTextures.isEmpty {
                            blockedItemsSection(audit)
                        }
                        if audit.skippedContentsCount > 0 {
                            Text(
                                L10n.Shell.BuildStudio.oxpSkippedContentsNotice.formatted(
                                    in: locale,
                                    values: ["count": "\(audit.skippedContentsCount)"]
                                )
                            )
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        }
                    }

                    if let progress {
                        progressSection(progress)
                    }

                    actionControls
                }
                .padding(16)
            }
        }
        .onAppear {
            audit = closures.buildExportAudit()
        }
        .onDisappear {
            exportTask?.cancel()
        }
        .fileExporter(
            isPresented: $showingFileExporter,
            document: exportDocument,
            contentType: .oxpArchive,
            defaultFilename: exportFilename
        ) { result in
            switch result {
            case .success(let url):
                onCompleted(BuildStudioStatus(
                    message: "Saved OXP backup to \(url.lastPathComponent).",
                    isError: false
                ))
                onDismiss()
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .accessibilityIdentifier("oxp_export_sheet")
    }

    private var headerBar: some View {
        HStack {
            Text(L10n.Shell.BuildStudio.oxpExportTitle.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h1)
            Spacer()
            Button(L10n.Common.close.key) {
                exportTask?.cancel()
                onDismiss()
            }
            .buttonStyle(.bordered)
            .frame(minHeight: minTouchTarget)
            .accessibilityIdentifier("oxp_export_close")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func summarySection(_ audit: OxpExportAudit) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(
                L10n.Shell.BuildStudio.oxpExportablePrims.formatted(
                    in: locale,
                    values: ["count": "\(audit.exportablePrims.count)"]
                )
            )
            .linkpointFont(.subheadline, weight: .semibold)
            .accessibilityIdentifier("oxp_export_prim_count")

            Text(
                L10n.Shell.BuildStudio.oxpExportableTextures.formatted(
                    in: locale,
                    values: ["count": "\(audit.exportableTextureIds.count)"]
                )
            )
            .linkpointFont(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("oxp_export_texture_count")

            if !audit.canExport {
                Text(L10n.Shell.BuildStudio.oxpExportDisabledHint.key)
                    .linkpointFont(.footnote, weight: .semibold)
                    .foregroundStyle(theme.scheme.error.color)
            }
        }
    }

    private func blockedItemsSection(_ audit: OxpExportAudit) -> some View {
        let allBlocked = audit.blockedPrims + audit.blockedTextures
        return VStack(alignment: .leading, spacing: 8) {
            Text(
                L10n.Shell.BuildStudio.oxpBlockedItems.formatted(
                    in: locale,
                    values: ["count": "\(allBlocked.count)"]
                )
            )
            .linkpointFont(.subheadline, weight: .semibold)
            .foregroundStyle(theme.scheme.error.color)

            ForEach(allBlocked) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.label)
                        .linkpointFont(.caption, weight: .semibold)
                    Text(item.reason.message)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    theme.scheme.error.color.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 8)
                )
            }
        }
    }

    private func progressSection(_ progress: OxpTransferProgress) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: progress.fractionCompleted)
            Text(progress.message)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var actionControls: some View {
        HStack(spacing: 10) {
            if exportTask != nil {
                Button(L10n.Common.cancel.key, role: .cancel) {
                    exportTask?.cancel()
                    exportTask = nil
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                .accessibilityIdentifier("oxp_export_cancel")
            } else {
                Button {
                    startExport()
                } label: {
                    Text(L10n.Shell.BuildStudio.oxpConfirmExport.key)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.borderedProminent)
                .disabled(audit?.canExport != true)
                .accessibilityIdentifier("oxp_export_confirm")
            }
        }
    }

    private func startExport() {
        guard let audit, audit.canExport else { return }
        errorMessage = nil
        let header = closures.exportHeader()
        let fetcher = closures.fetchTextureBytes

        exportTask = Task {
            do {
                let result = try await OxpExportCoordinator.exportArchive(
                    audit: audit,
                    header: header,
                    fetchTextureBytes: fetcher
                ) { update in
                    Task { @MainActor in
                        progress = update
                    }
                }
                await MainActor.run {
                    exportTask = nil
                    exportDocument = OxpBackupDocument(archiveData: result.archiveData)
                    exportFilename = result.suggestedFilename
                    showingFileExporter = true
                }
            } catch OxpExportCoordinatorError.cancelled {
                await MainActor.run {
                    exportTask = nil
                    progress = nil
                }
            } catch {
                await MainActor.run {
                    exportTask = nil
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Import Sheet View

struct OxpImportSheetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let archiveData: Data
    let closures: OxpBackupUiClosures
    let onDismiss: () -> Void
    let onCompleted: (BuildStudioStatus) -> Void

    @State private var preview: OxpImportPreview?
    @State private var parseError: String?
    @State private var isQuoting = true
    @State private var useOriginalCoordinates = false
    @State private var progress: OxpTransferProgress?
    @State private var outcome: OxpImportOutcome?
    @State private var importTask: Task<Void, Never>?

    private let minTouchTarget: CGFloat = 48

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if isQuoting {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(L10n.Shell.BuildStudio.oxpImportQuoting.key)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else if let parseError {
                        BuildStudioStatusBanner(status: BuildStudioStatus(message: parseError, isError: true))
                    } else if let preview {
                        previewSection(preview)
                    }

                    if let progress {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: progress.fractionCompleted)
                            Text(progress.message)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let outcome {
                        outcomeSection(outcome)
                    }

                    actionControls
                }
                .padding(16)
            }
        }
        .task {
            await loadPreview()
        }
        .onDisappear {
            importTask?.cancel()
        }
        .accessibilityIdentifier("oxp_import_sheet")
    }

    private var headerBar: some View {
        HStack {
            Text(L10n.Shell.BuildStudio.oxpImportTitle.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h1)
            Spacer()
            Button(L10n.Common.close.key) {
                importTask?.cancel()
                onDismiss()
            }
            .buttonStyle(.bordered)
            .frame(minHeight: minTouchTarget)
            .accessibilityIdentifier("oxp_import_close")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func previewSection(_ preview: OxpImportPreview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(
                L10n.Shell.BuildStudio.oxpImportLinksets.formatted(
                    in: locale,
                    values: ["count": "\(preview.linksetCount)"]
                )
            )
            .linkpointFont(.subheadline, weight: .semibold)
            .accessibilityIdentifier("oxp_import_linkset_count")

            Text(
                L10n.Shell.BuildStudio.oxpImportPrims.formatted(
                    in: locale,
                    values: ["count": "\(preview.primCount)"]
                )
            )
            .linkpointFont(.subheadline)
            .accessibilityIdentifier("oxp_import_prim_count")

            Text(
                L10n.Shell.BuildStudio.oxpImportTextures.formatted(
                    in: locale,
                    values: ["count": "\(preview.embeddedTextureCount)"]
                )
            )
            .linkpointFont(.subheadline)
            .accessibilityIdentifier("oxp_import_texture_count")

            Text(
                L10n.Shell.BuildStudio.oxpImportEstimatedFee.formatted(
                    in: locale,
                    values: ["amount": "\(preview.totalEstimatedUploadFee)"]
                )
            )
            .linkpointFont(.subheadline, weight: .semibold)
            .foregroundStyle(Color.accentColor)
            .accessibilityIdentifier("oxp_import_fee_estimate")

            if let quoteWarning = preview.quoteWarning {
                Text(quoteWarning)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }

            if preview.skippedContentsCount > 0 {
                Text(
                    L10n.Shell.BuildStudio.oxpSkippedContentsNotice.formatted(
                        in: locale,
                        values: ["count": "\(preview.skippedContentsCount)"]
                    )
                )
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            }

            AccessibleSwitchRow(
                title: L10n.Shell.BuildStudio.oxpImportUseOriginalCoords.localized(in: locale),
                isOn: $useOriginalCoordinates,
                enabled: importTask == nil && outcome == nil,
                accessibilityIdentifier: "oxp_import_use_original_coords"
            )
        }
    }

    private func outcomeSection(_ outcome: OxpImportOutcome) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let banner = outcome.isFullSuccess
                ? BuildStudioStatus(
                    message: "Imported \(outcome.rezzedPrimCount) prim(s) and \(outcome.uploadedTextureCount) texture(s).",
                    isError: false
                )
                : BuildStudioStatus(
                    message: outcome.cancelled
                        ? "Import cancelled after rezzing \(outcome.rezzedPrimCount) prim(s)."
                        : "Import completed with \(outcome.failures.count) warning(s).",
                    isError: true
                )
            BuildStudioStatusBanner(status: banner)

            ForEach(outcome.failures) { failure in
                VStack(alignment: .leading, spacing: 2) {
                    Text(failure.label)
                        .linkpointFont(.caption, weight: .semibold)
                    Text(failure.detail)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !outcome.recoverySteps.isEmpty {
                Text(L10n.Shell.BuildStudio.oxpRecoverySteps.key)
                    .linkpointFont(.caption, weight: .semibold)
                ForEach(outcome.recoverySteps, id: \.self) { step in
                    Text("• \(step)")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var actionControls: some View {
        HStack(spacing: 10) {
            if importTask != nil {
                Button(L10n.Common.cancel.key, role: .cancel) {
                    importTask?.cancel()
                    importTask = nil
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                .accessibilityIdentifier("oxp_import_cancel")
            } else if let preview, outcome == nil {
                Button {
                    startImport(preview: preview)
                } label: {
                    Text(
                        L10n.Shell.BuildStudio.oxpImportConfirmCharge.formatted(
                            in: locale,
                            values: ["amount": "\(preview.totalEstimatedUploadFee)"]
                        )
                    )
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("oxp_import_confirm")
            }
        }
    }

    private func loadPreview() async {
        isQuoting = true
        parseError = nil
        do {
            let loaded = try await OxpImportCoordinator.preparePreview(
                archiveData: archiveData,
                quoteTextureUpload: closures.quoteTextureUpload
            )
            await MainActor.run {
                preview = loaded
                isQuoting = false
            }
        } catch let archiveError as OxpArchiveError {
            await MainActor.run {
                parseError = archiveError.userFacingDescription
                isQuoting = false
            }
        } catch {
            await MainActor.run {
                parseError = error.localizedDescription
                isQuoting = false
            }
        }
    }

    private func startImport(preview: OxpImportPreview) {
        let placement: OxpImportPlacement = useOriginalCoordinates
            ? .originalRegionCoordinates
            : .localPosition(closures.localAnchorPosition())

        importTask = Task {
            let result = await OxpImportCoordinator.executeImport(
                preview: preview,
                placement: placement,
                uploadTexture: closures.uploadTexture,
                rezPrim: closures.rezPrim,
                applyPrimParameters: closures.applyPrimParameters,
                linkPrims: closures.linkPrims
            ) { update in
                Task { @MainActor in
                    progress = update
                }
            }
            await MainActor.run {
                importTask = nil
                outcome = result
                if result.isFullSuccess {
                    onCompleted(BuildStudioStatus(
                        message: "Imported \(result.rezzedPrimCount) prim(s) from .oxp backup.",
                        isError: false
                    ))
                }
            }
        }
    }
}
