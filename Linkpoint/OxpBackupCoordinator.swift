// OxpBackupCoordinator.swift — Pure-Foundation export audit, `.oxp` packaging,
// import preview/fee quoting, and prim/texture restoration coordinator.
//
// Compiles in `LinkpointCore` (no UIKit/SwiftUI/`linkpoint_base` imports) so
// Linux and macOS unit tests exercise the full export/import pipeline with
// deterministic mock closures.

import Foundation

// MARK: - Export Audit & Coordinator Models

struct OxpExportCandidatePrim: Equatable, Sendable {
    var localId: Int64
    var prim: OxpPrimRecord
    var permissions: BuildStudioPermissions
}

struct OxpTextureInventoryMetadata: Equatable, Sendable {
    var assetId: UUID
    var name: String
    var creatorId: UUID?
    var ownerId: UUID?
    var ownerMask: Int64
    var everyoneMask: Int64
    var baseMask: Int64

    init(
        assetId: UUID,
        name: String = "",
        creatorId: UUID? = nil,
        ownerId: UUID? = nil,
        ownerMask: Int64 = BuildStudioPermissionMask.all,
        everyoneMask: Int64 = 0,
        baseMask: Int64 = BuildStudioPermissionMask.all
    ) {
        self.assetId = assetId
        self.name = name
        self.creatorId = creatorId
        self.ownerId = ownerId
        self.ownerMask = ownerMask
        self.everyoneMask = everyoneMask
        self.baseMask = baseMask
    }
}

struct OxpBlockedItem: Identifiable, Equatable, Sendable {
    var id: String
    var label: String
    var reason: OxpExportDenialReason
}

struct OxpExportAudit: Equatable, Sendable {
    var exportablePrims: [OxpExportCandidatePrim]
    var blockedPrims: [OxpBlockedItem]
    var exportableTextureIds: [UUID]
    var blockedTextures: [OxpBlockedItem]
    var skippedContentsCount: Int
    var rootPosition: OxpVec3
    var suggestedFilename: String

    var canExport: Bool {
        !exportablePrims.isEmpty
    }

    var hasMeshRejection: Bool {
        blockedPrims.contains { $0.reason == .meshExportBlocked }
    }
}

enum OxpTransferPhase: String, Equatable, Sendable {
    case auditing
    case fetchingTextures
    case packagingArchive
    case quotingUploads
    case uploadingTextures
    case rezzingPrims
    case applyingParameters
    case linkingPrims
    case completed
    case cancelled
}

struct OxpTransferProgress: Equatable, Sendable {
    var phase: OxpTransferPhase
    var completedSteps: Int
    var totalSteps: Int
    var message: String

    var fractionCompleted: Double {
        guard totalSteps > 0 else { return 0 }
        return min(max(Double(completedSteps) / Double(totalSteps), 0), 1)
    }
}

struct OxpExportResult: Equatable, Sendable {
    var archiveData: Data
    var suggestedFilename: String
    var exportedPrimCount: Int
    var exportedTextureCount: Int
    var skippedTextureCount: Int
    var skippedContentsCount: Int
    var warnings: [String]
}

enum OxpExportCoordinatorError: Error, Equatable, Sendable {
    case noExportablePrims
    case cancelled
}

// MARK: - Import Preview & Outcome Models

enum OxpImportPlacement: Equatable, Sendable {
    case localPosition(OxpVec3)
    case originalRegionCoordinates
}

struct OxpImportPreview: Equatable, Sendable {
    var document: OxpArchiveDocument
    var linksetCount: Int
    var primCount: Int
    var embeddedTextureCount: Int
    var skippedContentsCount: Int
    var estimatedUnitUploadFee: Int
    var totalEstimatedUploadFee: Int
    var originalRegionPosition: OxpVec3
    var quoteWarning: String?
}

struct OxpImportStepFailure: Identifiable, Equatable, Sendable {
    var id: String
    var stage: OxpTransferPhase
    var label: String
    var detail: String
}

struct OxpImportOutcome: Equatable, Sendable {
    var uploadedTextureCount: Int
    var rezzedPrimCount: Int
    var linkedLinksetCount: Int
    var cancelled: Bool
    var failures: [OxpImportStepFailure]
    var recoverySteps: [String]

    var isFullSuccess: Bool {
        !cancelled && failures.isEmpty
    }
}

// MARK: - Export Coordinator

enum OxpExportCoordinator {
    /// Audits candidate prims and referenced textures using Firestorm
    /// `FSExportPermsCheck` rules and `CapabilityAssetSentinelPolicy`.
    static func audit(
        candidates: [OxpExportCandidatePrim],
        selfId: UUID?,
        policyMode: OxpExportPolicyMode,
        textureInventoryByAssetId: [UUID: OxpTextureInventoryMetadata] = [:],
        fallbackName: String = "LinkpointBackup"
    ) -> OxpExportAudit {
        var exportablePrims: [OxpExportCandidatePrim] = []
        var blockedPrims: [OxpBlockedItem] = []
        var referencedTextureIds: [UUID] = []
        var skippedContentsCount = 0

        for candidate in candidates {
            skippedContentsCount += candidate.prim.skippedContentsCount
            if let denial = candidate.permissions.oxpExportDenialReason(
                selfId: selfId,
                policyMode: policyMode
            ) {
                blockedPrims.append(
                    OxpBlockedItem(
                        id: "prim-\(candidate.localId)",
                        label: candidate.prim.name.isEmpty ? "Prim #\(candidate.localId)" : candidate.prim.name,
                        reason: denial
                    )
                )
            } else {
                exportablePrims.append(candidate)
                if let defTex = candidate.prim.defaultTexture {
                    referencedTextureIds.append(defTex.textureId)
                }
                for face in candidate.prim.faceTextures {
                    referencedTextureIds.append(face.textureId)
                }
                if let lightImg = candidate.prim.extraParams.lightImage {
                    referencedTextureIds.append(lightImg.textureId)
                }
                if let sculpt = candidate.prim.extraParams.sculpt {
                    referencedTextureIds.append(sculpt.textureId)
                }
            }
        }

        // Filter through CapabilityAssetSentinelPolicy so null/BoM sentinels are
        // excluded and built-in blank/invisible/transparent textures remain allowed.
        let auditableTextures = CapabilityAssetSentinelPolicy.auditableTextureIds(referencedTextureIds)

        // Index only non-sentinel inventory records for creator verification.
        var safeInventoryIndex: [UUID: OxpTextureInventoryMetadata] = [:]
        for (assetId, meta) in textureInventoryByAssetId where
            CapabilityAssetSentinelPolicy.mayIndexInventoryAssetIdForExport(assetId) {
            safeInventoryIndex[assetId] = meta
        }

        var exportableTextureIds: [UUID] = []
        var blockedTextures: [OxpBlockedItem] = []

        for texId in auditableTextures {
            // Built-in standard textures (blank, invisible, transparent) are preserved as
            // grid UUID references without bundling private bytes.
            if CapabilityAssetSentinelPolicy.isSentinelId(texId) {
                continue
            }
            let meta = safeInventoryIndex[texId]
            let allowed = BuildStudioPermissions.canExportTextureAsset(
                assetId: texId,
                selfId: selfId,
                creatorId: meta?.creatorId,
                ownerId: meta?.ownerId,
                ownerMask: meta?.ownerMask ?? 0,
                everyoneMask: meta?.everyoneMask ?? 0,
                baseMask: meta?.baseMask ?? 0,
                policyMode: policyMode
            )
            if allowed {
                exportableTextureIds.append(texId)
            } else {
                blockedTextures.append(
                    OxpBlockedItem(
                        id: "tex-\(texId.uuidString.lowercased())",
                        label: meta?.name.isEmpty == false ? (meta?.name ?? texId.uuidString.lowercased()) : texId.uuidString.lowercased(),
                        reason: .blockedAsset(assetId: texId)
                    )
                )
            }
        }

        let rootPosition = exportablePrims.first?.prim.position
            ?? candidates.first?.prim.position
            ?? OxpVec3(x: 128, y: 128, z: 25)
        let baseName = exportablePrims.first?.prim.name ?? candidates.first?.prim.name ?? fallbackName
        let filename = sanitizeFilename(baseName) + ".oxp"

        return OxpExportAudit(
            exportablePrims: exportablePrims,
            blockedPrims: blockedPrims,
            exportableTextureIds: exportableTextureIds,
            blockedTextures: blockedTextures,
            skippedContentsCount: skippedContentsCount,
            rootPosition: rootPosition,
            suggestedFilename: filename
        )
    }

    /// Packages audited prims and exportable texture payloads into a zipped LLSD `.oxp` archive.
    static func exportArchive(
        audit: OxpExportAudit,
        header: OxpArchiveHeader = OxpArchiveHeader(),
        fetchTextureBytes: @Sendable (UUID) async -> Data?,
        onProgress: @Sendable (OxpTransferProgress) -> Void = { _ in }
    ) async throws -> OxpExportResult {
        guard audit.canExport else {
            throw OxpExportCoordinatorError.noExportablePrims
        }

        let blockedTextureIds = Set(audit.blockedTextures.compactMap { item -> UUID? in
            if case .blockedAsset(let uuid) = item.reason { return uuid }
            return nil
        })

        let totalSteps = audit.exportableTextureIds.count + 1
        var completedSteps = 0
        var assets: [UUID: OxpAssetEntry] = [:]
        var warnings: [String] = []
        var skippedTextureCount = audit.blockedTextures.count

        for texId in audit.exportableTextureIds {
            if Task.isCancelled {
                onProgress(OxpTransferProgress(
                    phase: .cancelled,
                    completedSteps: completedSteps,
                    totalSteps: totalSteps,
                    message: "Export cancelled."
                ))
                throw OxpExportCoordinatorError.cancelled
            }
            onProgress(OxpTransferProgress(
                phase: .fetchingTextures,
                completedSteps: completedSteps,
                totalSteps: totalSteps,
                message: "Fetching texture \(completedSteps + 1) of \(audit.exportableTextureIds.count)..."
            ))

            if CapabilityAssetSentinelPolicy.mayFetchRawTextureForExport(id: texId),
               let bytes = await fetchTextureBytes(texId),
               !bytes.isEmpty {
                assets[texId] = OxpAssetEntry(
                    assetId: texId,
                    assetType: "texture",
                    name: texId.uuidString.lowercased(),
                    data: bytes
                )
            } else {
                skippedTextureCount += 1
                warnings.append("Texture \(texId.uuidString.lowercased()) could not be fetched and was skipped.")
            }
            completedSteps += 1
        }

        if Task.isCancelled {
            throw OxpExportCoordinatorError.cancelled
        }

        onProgress(OxpTransferProgress(
            phase: .packagingArchive,
            completedSteps: completedSteps,
            totalSteps: totalSteps,
            message: "Packaging .oxp archive..."
        ))

        // Strip blocked texture UUIDs (replacing with blank texture) so unauthorized
        // texture references are not leaked into the exported manifest.
        let sanitizedPrims: [OxpPrimRecord] = audit.exportablePrims.enumerated().map { idx, candidate in
            var prim = candidate.prim
            prim.linkNumber = idx + 1
            if var defTex = prim.defaultTexture, blockedTextureIds.contains(defTex.textureId) {
                defTex.textureId = FaceAppearance.blankId
                prim.defaultTexture = defTex
            }
            prim.faceTextures = prim.faceTextures.map { face in
                var copy = face
                if blockedTextureIds.contains(copy.textureId) {
                    copy.textureId = FaceAppearance.blankId
                }
                return copy
            }
            if let lightImage = prim.extraParams.lightImage, blockedTextureIds.contains(lightImage.textureId) {
                prim.extraParams.lightImage = nil
            }
            return prim
        }

        let linkset = OxpLinksetRecord(rootPosition: audit.rootPosition, prims: sanitizedPrims)
        let document = OxpArchiveDocument(header: header, linksets: [linkset], assets: assets)
        let archiveData = try OxpArchiveCodec.encodeArchive(document)

        completedSteps = totalSteps
        onProgress(OxpTransferProgress(
            phase: .completed,
            completedSteps: completedSteps,
            totalSteps: totalSteps,
            message: "Export ready."
        ))

        return OxpExportResult(
            archiveData: archiveData,
            suggestedFilename: audit.suggestedFilename,
            exportedPrimCount: sanitizedPrims.count,
            exportedTextureCount: assets.count,
            skippedTextureCount: skippedTextureCount,
            skippedContentsCount: audit.skippedContentsCount,
            warnings: warnings
        )
    }

    static func sanitizeFilename(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let filtered = String(raw.unicodeScalars.filter { allowed.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "_")
        return filtered.isEmpty ? "LinkpointBackup" : String(filtered.prefix(64))
    }
}

// MARK: - Import Coordinator

enum OxpImportCoordinator {
    /// Parses and validates an untrusted `.oxp` archive and queries the server
    /// for the per-texture L$ upload fee via `NewFileAgentInventory` without
    /// performing any simulator mutations or charges.
    static func preparePreview(
        archiveData: Data,
        quoteTextureUpload: @Sendable (String) async throws -> Int
    ) async throws -> OxpImportPreview {
        let document = try OxpArchiveCodec.decodeArchive(archiveData)
        let textureCount = document.assets.count

        var unitFee = 0
        var quoteWarning: String?
        if textureCount > 0 {
            do {
                let sampleName = document.assets.values.first?.name ?? "OXP Texture"
                let quotedFee = try await quoteTextureUpload(sampleName)
                unitFee = max(0, quotedFee)
            } catch {
                unitFee = 10
                quoteWarning = "Could not fetch live L$ fee quote (\(error.localizedDescription)); showing standard L$10/texture estimate."
            }
        }

        return OxpImportPreview(
            document: document,
            linksetCount: document.linksets.count,
            primCount: document.totalPrimCount,
            embeddedTextureCount: textureCount,
            skippedContentsCount: document.totalSkippedContentsCount,
            estimatedUnitUploadFee: unitFee,
            totalEstimatedUploadFee: unitFee * textureCount,
            originalRegionPosition: document.primaryRootPosition ?? OxpVec3(x: 128, y: 128, z: 25),
            quoteWarning: quoteWarning
        )
    }

    /// Executes a user-confirmed `.oxp` import: uploads embedded textures,
    /// rezzes each prim at the selected placement, applies shape/transform/flags/
    /// extra-params/textures/PBR overrides, and links each linkset in order.
    static func executeImport(
        preview: OxpImportPreview,
        placement: OxpImportPlacement,
        uploadTexture: @Sendable (_ originalId: UUID, _ name: String, _ data: Data) async throws -> UUID,
        rezPrim: @Sendable (_ prim: OxpPrimRecord, _ targetPosition: OxpVec3) async -> Int64?,
        applyPrimParameters: @Sendable (
            _ localId: Int64,
            _ prim: OxpPrimRecord,
            _ targetPosition: OxpVec3,
            _ textureRemap: [UUID: UUID]
        ) async -> Bool,
        linkPrims: @Sendable (_ localIds: [Int64]) async -> Bool,
        onProgress: @Sendable (OxpTransferProgress) -> Void = { _ in }
    ) async -> OxpImportOutcome {
        let sortedAssets = preview.document.assets.values.sorted {
            $0.assetId.uuidString < $1.assetId.uuidString
        }
        let totalSteps = sortedAssets.count + preview.primCount + preview.linksetCount
        var completedSteps = 0

        var textureRemap: [UUID: UUID] = [:]
        var uploadedTextureCount = 0
        var rezzedPrimCount = 0
        var linkedLinksetCount = 0
        var failures: [OxpImportStepFailure] = []

        // Step 1: Upload embedded textures
        for (idx, asset) in sortedAssets.enumerated() {
            if Task.isCancelled {
                return cancelledOutcome(
                    uploaded: uploadedTextureCount,
                    rezzed: rezzedPrimCount,
                    linked: linkedLinksetCount,
                    failures: failures
                )
            }
            onProgress(OxpTransferProgress(
                phase: .uploadingTextures,
                completedSteps: completedSteps,
                totalSteps: totalSteps,
                message: "Uploading texture \(idx + 1) of \(sortedAssets.count)..."
            ))
            do {
                let newAssetId = try await uploadTexture(asset.assetId, asset.name, asset.data)
                textureRemap[asset.assetId] = newAssetId
                uploadedTextureCount += 1
            } catch {
                failures.append(OxpImportStepFailure(
                    id: "upload-\(asset.assetId.uuidString.lowercased())",
                    stage: .uploadingTextures,
                    label: asset.name,
                    detail: "Texture upload failed: \(error.localizedDescription)"
                ))
            }
            completedSteps += 1
        }

        // Step 2 & 3: Rez prims and apply parameters for each linkset
        for (lsIdx, linkset) in preview.document.linksets.enumerated() {
            let offset: OxpVec3
            switch placement {
            case .originalRegionCoordinates:
                offset = .zero
            case .localPosition(let anchor):
                offset = OxpVec3(
                    x: anchor.x - linkset.rootPosition.x,
                    y: anchor.y - linkset.rootPosition.y,
                    z: anchor.z - linkset.rootPosition.z
                )
            }

            var rezzedIdsInOrder: [Int64] = []
            for (primIdx, prim) in linkset.prims.enumerated() {
                if Task.isCancelled {
                    return cancelledOutcome(
                        uploaded: uploadedTextureCount,
                        rezzed: rezzedPrimCount,
                        linked: linkedLinksetCount,
                        failures: failures
                    )
                }

                let targetPos = clampRegionPosition(OxpVec3(
                    x: prim.position.x + offset.x,
                    y: prim.position.y + offset.y,
                    z: prim.position.z + offset.z
                ))

                onProgress(OxpTransferProgress(
                    phase: .rezzingPrims,
                    completedSteps: completedSteps,
                    totalSteps: totalSteps,
                    message: "Rezzing prim \(primIdx + 1) of \(linkset.prims.count)..."
                ))

                guard let localId = await rezPrim(prim, targetPos), localId > 0 else {
                    failures.append(OxpImportStepFailure(
                        id: "rez-\(lsIdx)-\(primIdx)",
                        stage: .rezzingPrims,
                        label: prim.name,
                        detail: "Simulator did not rez prim '\(prim.name)'."
                    ))
                    completedSteps += 1
                    continue
                }

                rezzedPrimCount += 1
                rezzedIdsInOrder.append(localId)

                onProgress(OxpTransferProgress(
                    phase: .applyingParameters,
                    completedSteps: completedSteps,
                    totalSteps: totalSteps,
                    message: "Applying shape and textures to '\(prim.name)'..."
                ))

                let applied = await applyPrimParameters(localId, prim, targetPos, textureRemap)
                if !applied {
                    failures.append(OxpImportStepFailure(
                        id: "apply-\(localId)",
                        stage: .applyingParameters,
                        label: prim.name,
                        detail: "Some parameters or textures could not be applied to '\(prim.name)'."
                    ))
                }
                completedSteps += 1
            }

            // Step 4: Link prims in order if linkset has >= 2 prims
            if Task.isCancelled {
                return cancelledOutcome(
                    uploaded: uploadedTextureCount,
                    rezzed: rezzedPrimCount,
                    linked: linkedLinksetCount,
                    failures: failures
                )
            }
            if rezzedIdsInOrder.count >= 2 {
                onProgress(OxpTransferProgress(
                    phase: .linkingPrims,
                    completedSteps: completedSteps,
                    totalSteps: totalSteps,
                    message: "Linking \(rezzedIdsInOrder.count) prims..."
                ))
                let linked = await linkPrims(rezzedIdsInOrder)
                if linked {
                    linkedLinksetCount += 1
                } else {
                    failures.append(OxpImportStepFailure(
                        id: "link-\(lsIdx)",
                        stage: .linkingPrims,
                        label: "Linkset #\(lsIdx + 1)",
                        detail: "Could not link \(rezzedIdsInOrder.count) rezzed prims."
                    ))
                }
            } else if rezzedIdsInOrder.count == 1 {
                linkedLinksetCount += 1
            }
            completedSteps += 1
        }

        onProgress(OxpTransferProgress(
            phase: .completed,
            completedSteps: totalSteps,
            totalSteps: totalSteps,
            message: failures.isEmpty ? "Import complete." : "Import finished with warnings."
        ))

        return OxpImportOutcome(
            uploadedTextureCount: uploadedTextureCount,
            rezzedPrimCount: rezzedPrimCount,
            linkedLinksetCount: linkedLinksetCount,
            cancelled: false,
            failures: failures,
            recoverySteps: buildRecoverySteps(for: failures, cancelled: false)
        )
    }

    /// Rebuilds a `TextureEntry` from an `OxpPrimRecord`, remapping any uploaded
    /// texture UUIDs from `textureRemap`.
    static func buildTextureEntry(
        for prim: OxpPrimRecord,
        textureRemap: [UUID: UUID]
    ) -> TextureEntry {
        func mapFace(_ rec: OxpFaceTextureRecord) -> FaceAppearance {
            let resolvedId = textureRemap[rec.textureId] ?? rec.textureId
            return FaceAppearance(
                textureId: resolvedId,
                color: [Float(rec.colorR), Float(rec.colorG), Float(rec.colorB), Float(rec.colorA)],
                repeatU: Float(rec.repeatU),
                repeatV: Float(rec.repeatV),
                glow: Float(rec.glow),
                offsetU: Float(rec.offsetU),
                offsetV: Float(rec.offsetV),
                rotation: Float(rec.rotationRadians),
                fullbright: rec.fullbright,
                bump: rec.bump,
                shiny: rec.shiny,
                hasMedia: rec.hasMedia,
                texGen: rec.texGen
            )
        }

        let defaultAppearance: FaceAppearance
        if let defTex = prim.defaultTexture {
            defaultAppearance = mapFace(defTex)
        } else if let firstFace = prim.faceTextures.first {
            defaultAppearance = mapFace(firstFace)
        } else {
            defaultAppearance = FaceAppearance(
                textureId: FaceAppearance.blankId,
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
        }

        var faceMap: [Int: FaceAppearance] = [:]
        for face in prim.faceTextures where face.faceIndex >= 0 {
            faceMap[face.faceIndex] = mapFace(face)
        }
        return TextureEntry(defaultFace: defaultAppearance, faces: faceMap)
    }

    private static func clampRegionPosition(_ pos: OxpVec3) -> OxpVec3 {
        let s = pos.sanitized
        return OxpVec3(
            x: min(max(s.x, 0.0), 256.0),
            y: min(max(s.y, 0.0), 256.0),
            z: min(max(s.z, 0.0), 4096.0)
        )
    }

    private static func cancelledOutcome(
        uploaded: Int,
        rezzed: Int,
        linked: Int,
        failures: [OxpImportStepFailure]
    ) -> OxpImportOutcome {
        OxpImportOutcome(
            uploadedTextureCount: uploaded,
            rezzedPrimCount: rezzed,
            linkedLinksetCount: linked,
            cancelled: true,
            failures: failures,
            recoverySteps: buildRecoverySteps(for: failures, cancelled: true)
        )
    }

    private static func buildRecoverySteps(
        for failures: [OxpImportStepFailure],
        cancelled: Bool
    ) -> [String] {
        var steps: [String] = []
        if cancelled {
            steps.append("Import was cancelled mid-way. Select and delete any partially rezzed prims in-world before retrying.")
        }
        if failures.contains(where: { $0.stage == .uploadingTextures }) {
            steps.append("Verify your L$ balance and NewFileAgentInventory capability, then re-apply failed textures from Inventory.")
        }
        if failures.contains(where: { $0.stage == .rezzingPrims }) {
            steps.append("Check parcel build permissions and available Land Impact, then retry importing.")
        }
        if failures.contains(where: { $0.stage == .linkingPrims }) {
            steps.append("Select the rezzed prims in Build Studio and tap Link in the Object tab to join them manually.")
        }
        if failures.contains(where: { $0.stage == .applyingParameters }) {
            steps.append("Inspect affected prims in Build Studio Shape/Texture tabs to re-apply any missed parameters.")
        }
        return steps
    }
}
