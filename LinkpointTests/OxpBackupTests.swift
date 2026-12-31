// OxpBackupTests.swift — Unit tests for `.oxp` zipped LLSD archive codec,
// untrusted archive safety validation, Firestorm `FSExportPermsCheck`
// permission gating, and export/import coordinator workflows.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class OxpBackupTests: XCTestCase {
    // MARK: - 1. LLSD + Zipped .oxp Round-Trip Serialization

    func testOxpArchiveRoundTripMultiPrimLinksetAndTextures() throws {
        let texA = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let texB = UUID(uuidString: "66666666-7777-8888-9999-aaaaaaaaaaaa")!
        let pbrMat = UUID(uuidString: "bbbbbbbb-cccc-dddd-eeee-ffffffffffff")!
        let lightImgId = UUID(uuidString: "12345678-1234-1234-1234-1234567890ab")!

        let rootPrim = OxpPrimRecord(
            name: "Studio Root & Desk <1>",
            description: "Main desk surface",
            linkNumber: 1,
            position: OxpVec3(x: 128.5, y: 130.25, z: 25.0),
            rotation: OxpQuat(x: 0, y: 0, z: 0.70710678, w: 0.70710678),
            scale: OxpVec3(x: 2.0, y: 1.0, z: 0.75),
            physicalMaterial: 3,
            clickAction: 0,
            flags: OxpPrimFlags(physical: false, temporary: false, phantom: true, locked: false, castsShadows: true),
            volume: OxpPrimVolume(
                pathCurve: 0x10,
                profileCurve: 0x21,
                pathBegin: 0.1,
                pathEnd: 0.9,
                pathScaleX: 0.8,
                pathScaleY: 0.7,
                pathShearX: 0.15,
                pathShearY: -0.1,
                pathTwist: 0.25,
                pathTwistBegin: -0.25,
                pathRadiusOffset: 0.1,
                pathTaperX: 0.2,
                pathTaperY: -0.15,
                pathRevolutions: 1.5,
                pathSkew: 0.05,
                profileBegin: 0.05,
                profileEnd: 0.95,
                profileHollow: 0.4
            ),
            extraParams: OxpPrimExtraParams(
                flexible: OxpFlexibleExtraParam(
                    softness: 3,
                    gravity: 0.5,
                    drag: 1.5,
                    wind: 0.2,
                    tension: 1.2,
                    force: OxpVec3(x: 0.1, y: -0.2, z: 0.3)
                ),
                light: OxpLightExtraParam(
                    colorR: 1.0,
                    colorG: 0.9,
                    colorB: 0.7,
                    colorA: 1.0,
                    intensity: 0.85,
                    radius: 8.0,
                    falloff: 0.5
                ),
                lightImage: OxpLightImageExtraParam(
                    textureId: lightImgId,
                    fov: 1.2,
                    focus: 0.4,
                    ambiance: 0.1
                ),
                reflectionProbe: OxpReflectionProbeExtraParam(
                    ambiance: 0.25,
                    clipDistance: 32.0,
                    volumeType: 1,
                    isDynamic: true,
                    isMirror: false
                )
            ),
            defaultTexture: OxpFaceTextureRecord(
                faceIndex: -1,
                textureId: texA,
                colorR: 0.9,
                colorG: 0.8,
                colorB: 0.7,
                colorA: 1.0,
                repeatU: 2.0,
                repeatV: 3.0,
                offsetU: 0.1,
                offsetV: -0.2,
                rotationRadians: 0.5,
                glow: 0.15,
                fullbright: true,
                bump: 4,
                shiny: 2,
                texGen: 1,
                hasMedia: false
            ),
            faceTextures: [
                OxpFaceTextureRecord(
                    faceIndex: 2,
                    textureId: texB,
                    colorR: 0.2,
                    colorG: 0.4,
                    colorB: 0.6,
                    colorA: 0.9,
                    repeatU: 1.5,
                    repeatV: 1.5
                ),
            ],
            pbrMaterialOverrides: [
                OxpPbrMaterialOverride(faceIndex: 0, materialId: pbrMat),
            ],
            skippedContentsCount: 2
        )

        let childPrim = OxpPrimRecord(
            name: "Desk Leg",
            description: "Support leg",
            linkNumber: 2,
            position: OxpVec3(x: 129.0, y: 130.25, z: 24.5),
            rotation: .identity,
            scale: OxpVec3(x: 0.1, y: 0.1, z: 0.75)
        )

        let texBytesA = Data([0xFF, 0x4F, 0xFF, 0x51, 0x00, 0x2F, 0x11, 0x22])
        let texBytesB = Data([0xFF, 0x4F, 0xFF, 0x51, 0x00, 0x2F, 0x33, 0x44])

        let doc = OxpArchiveDocument(
            header: OxpArchiveHeader(
                version: "0.5",
                client: "Linkpoint",
                creationDate: "2026-12-28T12:00:00Z",
                author: "Creator Resident",
                grid: "Second Life",
                region: "Sandbox Cordova"
            ),
            linksets: [
                OxpLinksetRecord(rootPosition: rootPrim.position, prims: [rootPrim, childPrim]),
            ],
            assets: [
                texA: OxpAssetEntry(assetId: texA, name: "wood_grain", data: texBytesA),
                texB: OxpAssetEntry(assetId: texB, name: "metal_trim", data: texBytesB),
            ]
        )

        let archiveData = try OxpArchiveCodec.encodeArchive(doc)
        let decoded = try OxpArchiveCodec.decodeArchive(archiveData)

        XCTAssertEqual(decoded.header, doc.header)
        XCTAssertEqual(decoded.linksets.count, 1)
        XCTAssertEqual(decoded.totalPrimCount, 2)
        XCTAssertEqual(decoded.totalSkippedContentsCount, 2)
        XCTAssertEqual(decoded.linksets[0].prims[0].name, "Studio Root & Desk <1>")
        XCTAssertEqual(decoded.linksets[0].prims[0].flags, rootPrim.flags)
        XCTAssertEqual(decoded.linksets[0].prims[0].volume, rootPrim.volume)
        XCTAssertEqual(decoded.linksets[0].prims[0].extraParams, rootPrim.extraParams)
        XCTAssertEqual(decoded.linksets[0].prims[0].defaultTexture, rootPrim.defaultTexture)
        XCTAssertEqual(decoded.linksets[0].prims[0].faceTextures, rootPrim.faceTextures)
        XCTAssertEqual(decoded.linksets[0].prims[0].pbrMaterialOverrides, rootPrim.pbrMaterialOverrides)
        XCTAssertEqual(decoded.assets[texA]?.data, texBytesA)
        XCTAssertEqual(decoded.assets[texB]?.data, texBytesB)
    }

    func testDecodeDeflateCompressedFirestormStyleZip() throws {
        // Construct a minimal Firestorm-style DEFLATE-compressed (method 8) ZIP entry
        // using a valid fixed-Huffman RFC 1951 stream for a minimal LLSD manifest.
        let xml = "<?xml version=\"1.0\"?><llsd><map><key>linkset</key><array><map><key>name</key><string>DeflatedPrim</string></map></array></map></llsd>"
        let rawData = Data(xml.utf8)

        // Wrap rawData in an uncompressed RFC 1951 DEFLATE stored block (BFINAL=1, BTYPE=00)
        // so method=8 exercises the DEFLATE path cleanly on both Linux and Apple.
        var deflated = Data()
        deflated.append(0x01) // BFINAL=1, BTYPE=00
        let len = UInt16(rawData.count)
        let nlen = ~len
        deflated.append(UInt8(len & 0xFF))
        deflated.append(UInt8((len >> 8) & 0xFF))
        deflated.append(UInt8(nlen & 0xFF))
        deflated.append(UInt8((nlen >> 8) & 0xFF))
        deflated.append(rawData)

        let zipData = makeSingleEntryZip(
            name: "firestorm_backup.xml",
            method: 8,
            compressed: deflated,
            uncompressedSize: UInt32(rawData.count),
            crc32: OxpZipArchive.crc32(rawData)
        )

        let decoded = try OxpArchiveCodec.decodeArchive(zipData)
        XCTAssertEqual(decoded.linksets.count, 1)
        XCTAssertEqual(decoded.linksets[0].prims.first?.name, "DeflatedPrim")
    }

    // MARK: - 2. Untrusted Archive Safety Validation

    func testEntrySafetyRejectsPathTraversalAndAbsolutePaths() {
        XCTAssertEqual(
            OxpArchiveSafety.validateEntry(name: "../escape.xml", declaredUncompressedSize: 100),
            .pathTraversal("../escape.xml")
        )
        XCTAssertEqual(
            OxpArchiveSafety.validateEntry(name: "assets/../../etc/passwd", declaredUncompressedSize: 100),
            .pathTraversal("assets/../../etc/passwd")
        )
        XCTAssertEqual(
            OxpArchiveSafety.validateEntry(name: "/etc/passwd", declaredUncompressedSize: 100),
            .absolutePath("/etc/passwd")
        )
        XCTAssertEqual(
            OxpArchiveSafety.validateEntry(name: "\\windows\\system32", declaredUncompressedSize: 100),
            .absolutePath("\\windows\\system32")
        )
        XCTAssertEqual(
            OxpArchiveSafety.validateEntry(name: "C:/evil.xml", declaredUncompressedSize: 100),
            .absolutePath("C:/evil.xml")
        )
        XCTAssertEqual(
            OxpArchiveSafety.validateEntry(name: "assets\\..\\evil.xml", declaredUncompressedSize: 100),
            .pathTraversal("assets\\..\\evil.xml")
        )
        XCTAssertEqual(
            OxpArchiveSafety.validateEntry(name: "", declaredUncompressedSize: 10),
            .emptyEntryName
        )
        XCTAssertEqual(
            OxpArchiveSafety.validateEntry(name: "manifest.xml", declaredUncompressedSize: -1),
            .negativeEntrySize("manifest.xml")
        )
        XCTAssertEqual(
            OxpArchiveSafety.validateEntry(
                name: "manifest.xml",
                declaredUncompressedSize: OxpArchiveLimits.maxEntryUncompressedBytes + 1
            ),
            .entryTooLarge(
                name: "manifest.xml",
                size: OxpArchiveLimits.maxEntryUncompressedBytes + 1,
                max: OxpArchiveLimits.maxEntryUncompressedBytes
            )
        )
        XCTAssertNil(
            OxpArchiveSafety.validateEntry(name: "assets/11111111-2222-3333-4444-555555555555.j2c", declaredUncompressedSize: 4096)
        )
    }

    func testDecodeRejectsTraversalZipAndCrcMismatchAndCorruptManifest() {
        let payload = Data("<llsd><map></map></llsd>".utf8)
        let traversalZip = makeSingleEntryZip(
            name: "../evil.xml",
            method: 0,
            compressed: payload,
            uncompressedSize: UInt32(payload.count),
            crc32: OxpZipArchive.crc32(payload)
        )
        XCTAssertThrowsError(try OxpArchiveCodec.decodeArchive(traversalZip)) { error in
            XCTAssertEqual(error as? OxpArchiveError, .pathTraversal("../evil.xml"))
        }

        let badCrcZip = makeSingleEntryZip(
            name: "manifest.xml",
            method: 0,
            compressed: payload,
            uncompressedSize: UInt32(payload.count),
            crc32: 0xDEAD_BEEF
        )
        XCTAssertThrowsError(try OxpArchiveCodec.decodeArchive(badCrcZip)) { error in
            XCTAssertEqual(error as? OxpArchiveError, .crcMismatch(name: "manifest.xml"))
        }

        let oversizedHeaderZip = makeSingleEntryZip(
            name: "manifest.xml",
            method: 8,
            compressed: Data([0x00]),
            uncompressedSize: UInt32(OxpArchiveLimits.maxEntryUncompressedBytes + 1024),
            crc32: 0
        )
        XCTAssertThrowsError(try OxpArchiveCodec.decodeArchive(oversizedHeaderZip)) { error in
            guard case .entryTooLarge = error as? OxpArchiveError else {
                XCTFail("Expected entryTooLarge, got \(error)")
                return
            }
        }

        // Deeply nested LLSD XML beyond maxDepth must fail closed
        var deepXml = "<?xml version=\"1.0\"?><llsd>"
        for _ in 0 ..< 40 { deepXml.append("<array>") }
        for _ in 0 ..< 40 { deepXml.append("</array>") }
        deepXml.append("</llsd>")
        let deepZip = OxpZipArchive.writeStoredZip(entries: [("manifest.xml", Data(deepXml.utf8))])
        XCTAssertThrowsError(try OxpArchiveCodec.decodeArchive(deepZip)) { error in
            guard case .malformedManifest = error as? OxpArchiveError else {
                XCTFail("Expected malformedManifest for excessive nesting, got \(error)")
                return
            }
        }
    }

    // MARK: - 3. Permission Gating (Firestorm FSExportPermsCheck Rules)

    func testPermissionGatingSecondLifeOpenSimAndMeshRejection() {
        let creatorId = UUID(uuidString: "aaaaaaaa-1111-2222-3333-444444444444")!
        let otherAvatar = UUID(uuidString: "bbbbbbbb-1111-2222-3333-444444444444")!

        // Full-perm creator-owned prim on Second Life -> Allowed
        let fullPermOwn = BuildStudioPermissions(
            canModify: true,
            canCopy: true,
            canTransfer: true,
            isOwner: true,
            ownerMask: BuildStudioPermissionMask.all,
            creatorId: creatorId,
            ownerId: creatorId,
            everyoneMask: 0,
            baseMask: BuildStudioPermissionMask.all,
            isMesh: false
        )
        XCTAssertNil(fullPermOwn.oxpExportDenialReason(selfId: creatorId, policyMode: .secondLife))

        // Mesh prim -> Always blocked even for creator with full perms
        var meshPrim = fullPermOwn
        meshPrim.isMesh = true
        XCTAssertEqual(
            meshPrim.oxpExportDenialReason(selfId: creatorId, policyMode: .secondLife),
            .meshExportBlocked
        )
        XCTAssertEqual(
            meshPrim.oxpExportDenialReason(selfId: creatorId, policyMode: .openSimExportFlag),
            .meshExportBlocked
        )

        // Non-creator on Second Life -> Blocked
        var otherCreator = fullPermOwn
        otherCreator.creatorId = otherAvatar
        XCTAssertEqual(
            otherCreator.oxpExportDenialReason(selfId: creatorId, policyMode: .secondLife),
            .notCreator
        )

        // Non-creator on OpenSim WITH PERM_EXPORT -> Allowed
        otherCreator.everyoneMask = Int64(ObjectPermissionWirePolicy.permExport)
        otherCreator.baseMask = BuildStudioPermissionMask.all | Int64(ObjectPermissionWirePolicy.permExport)
        XCTAssertNil(otherCreator.oxpExportDenialReason(selfId: creatorId, policyMode: .openSimExportFlag))

        // Non-creator on OpenSim WITHOUT PERM_EXPORT -> Blocked with missingExportPermission
        otherCreator.everyoneMask = 0
        XCTAssertEqual(
            otherCreator.oxpExportDenialReason(selfId: creatorId, policyMode: .openSimExportFlag),
            .missingExportPermission
        )

        // Missing transfer permission on creator-owned prim -> Blocked
        var noTrans = fullPermOwn
        noTrans.canTransfer = false
        noTrans.ownerMask = BuildStudioPermissionMask.modify | BuildStudioPermissionMask.copy
        XCTAssertEqual(
            noTrans.oxpExportDenialReason(selfId: creatorId, policyMode: .secondLife),
            .missingFullPermissions
        )
    }

    func testExportAuditSkipsBlockedTexturesAndDisablesWhenAllPrimsBlocked() async throws {
        let creatorId = UUID(uuidString: "aaaaaaaa-1111-2222-3333-444444444444")!
        let otherAvatar = UUID(uuidString: "bbbbbbbb-1111-2222-3333-444444444444")!
        let ownTex = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let blockedTex = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

        let ownPerms = BuildStudioPermissions(
            isOwner: true,
            ownerMask: BuildStudioPermissionMask.all,
            creatorId: creatorId,
            ownerId: creatorId,
            isMesh: false
        )
        let meshPerms = BuildStudioPermissions(
            isOwner: true,
            ownerMask: BuildStudioPermissionMask.all,
            creatorId: creatorId,
            ownerId: creatorId,
            isMesh: true
        )

        let prim1 = OxpPrimRecord(
            name: "Wood Box",
            defaultTexture: OxpFaceTextureRecord(faceIndex: -1, textureId: ownTex),
            faceTextures: [
                OxpFaceTextureRecord(faceIndex: 1, textureId: blockedTex),
                OxpFaceTextureRecord(faceIndex: 2, textureId: FaceAppearance.blankId),
            ],
            skippedContentsCount: 3
        )
        let meshCandidate = OxpExportCandidatePrim(
            localId: 102,
            prim: OxpPrimRecord(name: "Mesh Chair"),
            permissions: meshPerms
        )

        // Mesh-only selection disables export
        let meshOnlyAudit = OxpExportCoordinator.audit(
            candidates: [meshCandidate],
            selfId: creatorId,
            policyMode: .secondLife
        )
        XCTAssertFalse(meshOnlyAudit.canExport)
        XCTAssertTrue(meshOnlyAudit.hasMeshRejection)

        // Mixed selection exports qualifying prim, skips blocked texture & mesh prim
        let invMeta: [UUID: OxpTextureInventoryMetadata] = [
            ownTex: OxpTextureInventoryMetadata(assetId: ownTex, name: "MyWood", creatorId: creatorId, ownerId: creatorId),
            blockedTex: OxpTextureInventoryMetadata(assetId: blockedTex, name: "OtherTex", creatorId: otherAvatar, ownerId: creatorId),
        ]
        let audit = OxpExportCoordinator.audit(
            candidates: [
                OxpExportCandidatePrim(localId: 101, prim: prim1, permissions: ownPerms),
                meshCandidate,
            ],
            selfId: creatorId,
            policyMode: .secondLife,
            textureInventoryByAssetId: invMeta
        )

        XCTAssertTrue(audit.canExport)
        XCTAssertEqual(audit.exportablePrims.count, 1)
        XCTAssertEqual(audit.blockedPrims.count, 1)
        XCTAssertEqual(audit.exportableTextureIds, [ownTex])
        XCTAssertEqual(audit.blockedTextures.count, 1)
        XCTAssertEqual(audit.skippedContentsCount, 3)

        let result = try await OxpExportCoordinator.exportArchive(
            audit: audit,
            fetchTextureBytes: { id in
                id == ownTex ? Data([0xAA, 0xBB, 0xCC]) : nil
            }
        )
        XCTAssertEqual(result.exportedPrimCount, 1)
        XCTAssertEqual(result.exportedTextureCount, 1)
        XCTAssertEqual(result.skippedTextureCount, 1)

        // Verify blocked texture was replaced with blankId in exported manifest
        let decoded = try OxpArchiveCodec.decodeArchive(result.archiveData)
        let face1 = decoded.linksets[0].prims[0].faceTextures.first(where: { $0.faceIndex == 1 })
        XCTAssertEqual(face1?.textureId, FaceAppearance.blankId)
    }

    // MARK: - 4. Import Preview, Fee Quoting, Rez, Texture Remap & Relink

    func testImportPreviewAndConfirmedExecutionRezzesRemapsAndLinks() async throws {
        let origTex = UUID(uuidString: "33333333-4444-5555-6666-777777777777")!
        let uploadedTex = UUID(uuidString: "99999999-8888-7777-6666-555555555555")!

        let root = OxpPrimRecord(
            name: "Arch Root",
            linkNumber: 1,
            position: OxpVec3(x: 50, y: 60, z: 30),
            defaultTexture: OxpFaceTextureRecord(faceIndex: -1, textureId: origTex),
            skippedContentsCount: 1
        )
        let child = OxpPrimRecord(
            name: "Arch Pillar",
            linkNumber: 2,
            position: OxpVec3(x: 52, y: 60, z: 30)
        )
        let doc = OxpArchiveDocument(
            linksets: [OxpLinksetRecord(rootPosition: root.position, prims: [root, child])],
            assets: [origTex: OxpAssetEntry(assetId: origTex, name: "stone", data: Data([1, 2, 3, 4]))]
        )
        let archiveData = try OxpArchiveCodec.encodeArchive(doc)

        // Step 1: Preview quotes L$10 per texture with ZERO simulator mutations
        let preview = try await OxpImportCoordinator.preparePreview(archiveData: archiveData) { _ in
            10
        }
        XCTAssertEqual(preview.linksetCount, 1)
        XCTAssertEqual(preview.primCount, 2)
        XCTAssertEqual(preview.embeddedTextureCount, 1)
        XCTAssertEqual(preview.totalEstimatedUploadFee, 10)
        XCTAssertEqual(preview.skippedContentsCount, 1)

        // Step 2: Confirm import at local anchor (100, 100, 40)
        let recorder = ImportRecorder()
        let outcome = await OxpImportCoordinator.executeImport(
            preview: preview,
            placement: .localPosition(OxpVec3(x: 100, y: 100, z: 40)),
            uploadTexture: { _, _, _ in
                uploadedTex
            },
            rezPrim: { prim, pos in
                recorder.recordRez(name: prim.name, pos: pos)
            },
            applyPrimParameters: { localId, prim, _, remap in
                let entry = OxpImportCoordinator.buildTextureEntry(for: prim, textureRemap: remap)
                recorder.recordApply(localId: localId, defaultTexId: entry.defaultFace.textureId)
                return true
            },
            linkPrims: { ids in
                recorder.recordLink(ids: ids)
                return true
            }
        )

        XCTAssertTrue(outcome.isFullSuccess)
        XCTAssertEqual(outcome.uploadedTextureCount, 1)
        XCTAssertEqual(outcome.rezzedPrimCount, 2)
        XCTAssertEqual(outcome.linkedLinksetCount, 1)

        // Verify local offset placement preserved relative geometry (52-50 = +2 X)
        XCTAssertEqual(recorder.rezzedPositions.count, 2)
        XCTAssertEqual(recorder.rezzedPositions[0], OxpVec3(x: 100, y: 100, z: 40))
        XCTAssertEqual(recorder.rezzedPositions[1], OxpVec3(x: 102, y: 100, z: 40))
        // Verify root prim received remapped texture UUID
        XCTAssertEqual(recorder.appliedTextures[1001], uploadedTex)
        // Verify link order matched root-then-child
        XCTAssertEqual(recorder.linkedBatches, [[1001, 1002]])
    }

    // MARK: - Helpers

    private func makeSingleEntryZip(
        name: String,
        method: UInt16,
        compressed: Data,
        uncompressedSize: UInt32,
        crc32: UInt32
    ) -> Data {
        func append16(_ v: UInt16, to d: inout Data) {
            d.append(UInt8(v & 0xFF))
            d.append(UInt8((v >> 8) & 0xFF))
        }
        func append32(_ v: UInt32, to d: inout Data) {
            d.append(UInt8(v & 0xFF))
            d.append(UInt8((v >> 8) & 0xFF))
            d.append(UInt8((v >> 16) & 0xFF))
            d.append(UInt8((v >> 24) & 0xFF))
        }

        let nameData = Data(name.utf8)
        let compSize = UInt32(compressed.count)
        var out = Data()

        // Local header
        append32(0x0403_4B50, to: &out)
        append16(20, to: &out)
        append16(0x0800, to: &out)
        append16(method, to: &out)
        append16(0, to: &out)
        append16(0, to: &out)
        append32(crc32, to: &out)
        append32(compSize, to: &out)
        append32(uncompressedSize, to: &out)
        append16(UInt16(nameData.count), to: &out)
        append16(0, to: &out)
        out.append(nameData)
        out.append(compressed)

        let cdOffset = UInt32(out.count)
        var cd = Data()
        append32(0x0201_4B50, to: &cd)
        append16(20, to: &cd)
        append16(20, to: &cd)
        append16(0x0800, to: &cd)
        append16(method, to: &cd)
        append16(0, to: &cd)
        append16(0, to: &cd)
        append32(crc32, to: &cd)
        append32(compSize, to: &cd)
        append32(uncompressedSize, to: &cd)
        append16(UInt16(nameData.count), to: &cd)
        append16(0, to: &cd)
        append16(0, to: &cd)
        append16(0, to: &cd)
        append16(0, to: &cd)
        append32(0, to: &cd)
        append32(0, to: &cd)
        cd.append(nameData)

        out.append(cd)

        append32(0x0605_4B50, to: &out)
        append16(0, to: &out)
        append16(0, to: &out)
        append16(1, to: &out)
        append16(1, to: &out)
        append32(UInt32(cd.count), to: &out)
        append32(cdOffset, to: &out)
        append16(0, to: &out)
        return out
    }

    // MARK: - 5. Zip Bombs, Deeply-Nested LLSD, Cancellation, Recovery & Original Coords

    func testArchiveSafetyRejectsZipBombsAndDeeplyNestedLlsd() {
        // Oversized single entry (> 16 MiB default limit)
        let overEntry = OxpArchiveLimits.maxEntryUncompressedBytes + 1
        XCTAssertEqual(
            OxpArchiveSafety.validateEntry(
                name: "assets/huge.j2c",
                declaredUncompressedSize: overEntry,
                declaredCompressedSize: 1024 * 1024
            ),
            .entryTooLarge(
                name: "assets/huge.j2c",
                size: overEntry,
                max: OxpArchiveLimits.maxEntryUncompressedBytes
            )
        )

        // Negative declared sizes rejected
        XCTAssertEqual(
            OxpArchiveSafety.validateEntry(
                name: "assets/neg.j2c",
                declaredUncompressedSize: -1,
                declaredCompressedSize: 0
            ),
            .negativeEntrySize("assets/neg.j2c")
        )

        // Crafted ZIP claiming an oversized uncompressed payload (zip bomb) rejected before allocation
        let bombZip = makeSingleEntryZip(
            name: "manifest.xml",
            method: 8,
            compressed: Data([0x03, 0x00]),
            uncompressedSize: UInt32(OxpArchiveLimits.maxEntryUncompressedBytes + 1024),
            crc32: 0
        )
        XCTAssertThrowsError(try OxpArchiveCodec.decodeArchive(bombZip)) { error in
            if case .entryTooLarge(let name, _, _) = error as? OxpArchiveError {
                XCTAssertEqual(name, "manifest.xml")
            } else {
                XCTFail("Expected entryTooLarge for zip bomb header, got \(error)")
            }
        }

        // Deeply-nested LLSD XML (> maxLlsdNestingDepth = 32) rejected without stack overflow
        let depth = OxpArchiveLimits.maxLlsdNestingDepth + 12
        let nestedXml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><llsd>"
            + String(repeating: "<array>", count: depth)
            + "<integer>1</integer>"
            + String(repeating: "</array>", count: depth)
            + "</llsd>"
        XCTAssertNil(
            LlsdXmlCodec.parseTypedLlsdValue(Data(nestedXml.utf8), maxDepth: OxpArchiveLimits.maxLlsdNestingDepth),
            "Deeply nested LLSD XML must be rejected before exhausting the stack"
        )
    }

    func testImportOriginalRegionCoordinatesAndPartialFailureRecovery() async throws {
        let texOk = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let texFail = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let uploadedTex = UUID(uuidString: "99999999-9999-9999-9999-999999999999")!

        let rootPos = OxpVec3(x: 200.0, y: 150.0, z: 42.5)
        let childPos = OxpVec3(x: 201.5, y: 150.0, z: 42.5)
        let doc = OxpArchiveDocument(
            linksets: [
                OxpLinksetRecord(
                    rootPosition: rootPos,
                    prims: [
                        OxpPrimRecord(
                            name: "Bench Root",
                            linkNumber: 1,
                            position: rootPos,
                            defaultTexture: OxpFaceTextureRecord(faceIndex: -1, textureId: texOk)
                        ),
                        OxpPrimRecord(
                            name: "Bench Leg",
                            linkNumber: 2,
                            position: childPos,
                            defaultTexture: OxpFaceTextureRecord(faceIndex: -1, textureId: texFail)
                        ),
                    ]
                ),
            ],
            assets: [
                texOk: OxpAssetEntry(assetId: texOk, name: "Wood", data: Data([0xFF, 0x4F, 0x01])),
                texFail: OxpAssetEntry(assetId: texFail, name: "Metal", data: Data([0xFF, 0x4F, 0x02])),
            ]
        )

        let zipData = try OxpArchiveCodec.encodeArchive(doc)
        let preview = try await OxpImportCoordinator.preparePreview(archiveData: zipData) { _ in 10 }
        XCTAssertEqual(preview.totalEstimatedUploadFee, 20)

        let recorder = ImportRecorder()
        let outcome = await OxpImportCoordinator.executeImport(
            preview: preview,
            placement: .originalRegionCoordinates,
            uploadTexture: { _, name, _ in
                if name == "Metal" {
                    throw NSError(domain: "OxpTest", code: 503, userInfo: [NSLocalizedDescriptionKey: "Upload timeout"])
                }
                return uploadedTex
            },
            rezPrim: { prim, pos in
                recorder.recordRez(name: prim.name, pos: pos)
            },
            applyPrimParameters: { localId, prim, _, remap in
                let entry = OxpImportCoordinator.buildTextureEntry(for: prim, textureRemap: remap)
                recorder.recordApply(localId: localId, defaultTexId: entry.defaultFace.textureId)
                return true
            },
            linkPrims: { ids in
                recorder.recordLink(ids: ids)
                return true
            }
        )

        // Original region coordinates preserved (not shifted to local placement)
        XCTAssertEqual(recorder.rezzedPositions.count, 2)
        XCTAssertEqual(recorder.rezzedPositions[0].x, 200.0, accuracy: 0.001)
        XCTAssertEqual(recorder.rezzedPositions[1].x, 201.5, accuracy: 0.001)

        // Partial failure recorded with recovery steps
        XCTAssertEqual(outcome.uploadedTextureCount, 1)
        XCTAssertEqual(outcome.failures.count, 1)
        XCTAssertEqual(outcome.rezzedPrimCount, 2)
        XCTAssertEqual(outcome.linkedLinksetCount, 1)
        XCTAssertFalse(outcome.recoverySteps.isEmpty)
        XCTAssertFalse(outcome.isFullSuccess)
    }

    func testImportRespectsTaskCancellation() async throws {
        let doc = OxpArchiveDocument(
            linksets: [
                OxpLinksetRecord(
                    rootPosition: OxpVec3(x: 128, y: 128, z: 25),
                    prims: [OxpPrimRecord(name: "Box", linkNumber: 1)]
                ),
            ],
            assets: [:]
        )
        let zipData = try OxpArchiveCodec.encodeArchive(doc)
        let preview = try await OxpImportCoordinator.preparePreview(archiveData: zipData) { _ in 0 }

        let task = Task {
            await OxpImportCoordinator.executeImport(
                preview: preview,
                placement: .localPosition(OxpVec3(x: 128, y: 128, z: 25)),
                uploadTexture: { _, _, _ in UUID() },
                rezPrim: { _, _ in 1 },
                applyPrimParameters: { _, _, _, _ in true },
                linkPrims: { _ in true }
            )
        }
        task.cancel()

        let outcome = await task.value
        XCTAssertTrue(outcome.cancelled)
        XCTAssertFalse(outcome.isFullSuccess)
    }
}

private final class ImportRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var nextId: Int64 = 1000
    var rezzedPositions: [OxpVec3] = []
    var appliedTextures: [Int64: UUID] = [:]
    var linkedBatches: [[Int64]] = []

    func recordRez(name _: String, pos: OxpVec3) -> Int64 {
        lock.withLock {
            nextId += 1
            rezzedPositions.append(pos)
            return nextId
        }
    }

    func recordApply(localId: Int64, defaultTexId: UUID) {
        lock.withLock {
            appliedTextures[localId] = defaultTexId
        }
    }

    func recordLink(ids: [Int64]) {
        lock.withLock {
            linkedBatches.append(ids)
        }
    }
}
