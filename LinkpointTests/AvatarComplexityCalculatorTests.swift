// AvatarComplexityCalculatorTests.swift — Unit tests for weighted Second Life ARC
// evaluation, linkset root grouping, HUD exclusion, descending sort order,
// AvatarPoseCoordinator change suppression, and paused-viewport fallback.

import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AvatarComplexityCalculatorTests: XCTestCase {
    private func makeAvatar(
        localId: Int64 = 100,
        fullId: UUID = UUID(),
        isSelf: Bool = true
    ) -> WorldRenderPrim {
        WorldRenderPrim(
            localId: localId,
            name: isSelf ? "Self Avatar" : "Remote Avatar",
            position: SIMD3<Float>(128, 128, 25),
            isAvatar: true,
            fullId: fullId,
            isSelfAvatar: isSelf
        )
    }

    private func makeAttachment(
        localId: Int64,
        parentId: Int64 = 100,
        name: String = "Attachment",
        attachmentPoint: Int = 2,
        attachItemId: UUID? = nil,
        sculptKind: PoseRiggedUnifyPolicy.SculptKind = .none,
        color: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1),
        faceAppearances: [Int: WorldPrimFaceAppearance] = [:],
        flexibleParams: FlexibleParams? = nil,
        hasParticles: Bool = false,
        isLight: Bool = false
    ) -> WorldRenderPrim {
        WorldRenderPrim(
            localId: localId,
            name: name,
            position: SIMD3<Float>(0, 0, 0),
            color: color,
            isAvatar: false,
            parentId: parentId,
            sculptKind: sculptKind,
            faceAppearances: faceAppearances,
            attachmentPoint: attachmentPoint,
            attachItemId: attachItemId,
            flexibleParams: flexibleParams,
            hasParticles: hasParticles,
            isLight: isLight
        )
    }

    func testBaseAvatarWithoutAttachments() {
        let avatarId = UUID()
        let avatar = makeAvatar(localId: 100, fullId: avatarId, isSelf: true)
        let report = AvatarComplexityCalculator.evaluate(
            avatar: avatar,
            bodyAttachments: [],
            isSelf: true
        )

        XCTAssertEqual(report.avatarId, avatarId)
        XCTAssertEqual(report.localId, 100)
        XCTAssertEqual(report.score, 1_500)
        XCTAssertEqual(report.triangleEstimate, 2_400)
        XCTAssertEqual(report.attachmentCount, 0)
        XCTAssertTrue(report.attachments.isEmpty)
        XCTAssertFalse(report.isJellyDoll)
        XCTAssertFalse(report.isCrasherSpike)
    }

    func testMeshAndPrimMultipliersAndTriangleFloor() {
        let avatar = makeAvatar(localId: 100, isSelf: true)
        let meshItem = UUID()
        let primItem = UUID()
        let tinyPrim = makeAttachment(
            localId: 201,
            name: "Tiny Prim",
            attachItemId: primItem,
            sculptKind: .none
        )
        let riggedMesh = makeAttachment(
            localId: 202,
            name: "Rigged Coat",
            attachItemId: meshItem,
            sculptKind: .mesh
        )

        let report = AvatarComplexityCalculator.evaluate(
            avatar: avatar,
            bodyAttachments: [tinyPrim, riggedMesh],
            triangleLookup: { prim in
                prim.localId == 201 ? 4 : 2_000
            },
            isSelf: true
        )

        // Tiny prim floored to 12 tris: Int(12 * 1.4) + 80 = 16 + 80 = 96
        // Rigged mesh 2000 tris: Int(2000 * 2.5) + 150 = 5150
        XCTAssertEqual(report.score, 1_500 + 96 + 5_150)
        XCTAssertEqual(report.triangleEstimate, 2_400 + 12 + 2_000)
        XCTAssertEqual(report.attachmentCount, 2)
        XCTAssertEqual(report.attachments.count, 2)
        XCTAssertEqual(report.attachments[0].localId, 202)
        XCTAssertEqual(report.attachments[0].score, 5_150)
        XCTAssertEqual(report.attachments[0].attachItemId, meshItem)
        XCTAssertTrue(report.attachments[0].isMesh)
        XCTAssertEqual(report.attachments[1].localId, 201)
        XCTAssertEqual(report.attachments[1].score, 96)
        XCTAssertEqual(report.attachments[1].triangleEstimate, 12)
        XCTAssertFalse(report.attachments[1].isMesh)
    }

    func testDefaultTriangleEstimatesBySculptKind() {
        let meshPrim = makeAttachment(localId: 1, sculptKind: .mesh)
        let sculptPrim = makeAttachment(localId: 2, sculptKind: .other)
        let boxPrim = makeAttachment(localId: 3, sculptKind: .none)

        XCTAssertEqual(AvatarComplexityCalculator.defaultTriangleEstimate(for: meshPrim), 1_800)
        XCTAssertEqual(AvatarComplexityCalculator.defaultTriangleEstimate(for: sculptPrim), 2_048)
        XCTAssertEqual(AvatarComplexityCalculator.defaultTriangleEstimate(for: boxPrim), 108)
    }

    func testWeightedModifiersFlexiParticlesLightAlphaAndGlow() {
        let avatar = makeAvatar(localId: 100, isSelf: true)
        let glowFace = WorldPrimFaceAppearance(
            faceIndex: 0,
            color: SIMD4<Float>(1, 1, 1, 0.5),
            glow: 0.25
        )
        let ornatePrim = makeAttachment(
            localId: 301,
            name: "Ornate Wings",
            sculptKind: .none,
            faceAppearances: [0: glowFace],
            flexibleParams: FlexibleParams(),
            hasParticles: true,
            isLight: true
        )

        let report = AvatarComplexityCalculator.evaluate(
            avatar: avatar,
            bodyAttachments: [ornatePrim],
            triangleLookup: { _ in 100 },
            isSelf: true
        )

        // Base prim: Int(100 * 1.4) + 80 = 220
        // + flexi 500 + particles 400 + light 350 = 1470
        // * alpha 1.25 -> Int(1470 * 1.25) = 1837
        // + glow 120 = 1957
        XCTAssertEqual(report.attachments.count, 1)
        XCTAssertEqual(report.attachments[0].score, 1_957)
        XCTAssertEqual(report.score, 1_500 + 1_957)
    }

    func testLinksetRootGroupingAccumulatesChildPrimsUpTo16Hops() throws {
        let avatar = makeAvatar(localId: 100, isSelf: true)
        let rootItem = UUID()
        let root = makeAttachment(
            localId: 400,
            parentId: 100,
            name: "Hair Root",
            attachmentPoint: 2,
            attachItemId: rootItem,
            sculptKind: .none
        )
        let child1 = makeAttachment(
            localId: 401,
            parentId: 400,
            name: "Hair Strand 1",
            attachmentPoint: 0,
            sculptKind: .mesh
        )
        let child2 = makeAttachment(
            localId: 402,
            parentId: 401,
            name: "Hair Strand 2",
            attachmentPoint: 0,
            sculptKind: .none
        )

        let report = AvatarComplexityCalculator.evaluate(
            avatar: avatar,
            bodyAttachments: [child2, root, child1],
            triangleLookup: { prim in
                switch prim.localId {
                case 400: return 100
                case 401: return 1_000
                default: return 200
                }
            },
            isSelf: true
        )

        // Root: 220, Child1 (mesh): 2650, Child2: 360 -> combined 3230 under root 400
        XCTAssertEqual(report.attachmentCount, 3)
        XCTAssertEqual(report.attachments.count, 1)
        let entry = try XCTUnwrap(report.attachments.first)
        XCTAssertEqual(entry.localId, 400)
        XCTAssertEqual(entry.attachItemId, rootItem)
        XCTAssertEqual(entry.displayName, "Hair Root")
        XCTAssertEqual(entry.score, 220 + 2_650 + 360)
        XCTAssertEqual(entry.triangleEstimate, 1_300)
        XCTAssertTrue(entry.isMesh)
    }

    func testHudAttachmentsAndHudChildrenAreExcluded() {
        let avatar = makeAvatar(localId: 100, isSelf: true)
        let hudRoot = makeAttachment(
            localId: 500,
            parentId: 100,
            name: "AO HUD",
            attachmentPoint: 31, // Center 2 HUD
            sculptKind: .mesh
        )
        let hudChild = makeAttachment(
            localId: 501,
            parentId: 500,
            name: "HUD Button",
            attachmentPoint: 0,
            sculptKind: .mesh
        )
        let bodyMesh = makeAttachment(
            localId: 502,
            parentId: 100,
            name: "Mesh Shoes",
            attachmentPoint: 7,
            sculptKind: .mesh
        )

        let grouped = AvatarComplexityCalculator.bodyAttachmentsByOwner(
            in: [avatar, hudRoot, hudChild, bodyMesh]
        )
        XCTAssertEqual(grouped[100]?.map(\.localId), [502])

        // Direct evaluate() also filters HUDs even if passed explicitly.
        let report = AvatarComplexityCalculator.evaluate(
            avatar: avatar,
            bodyAttachments: [hudRoot, hudChild, bodyMesh],
            triangleLookup: { _ in 1_000 },
            isSelf: true
        )
        XCTAssertEqual(report.attachmentCount, 1)
        XCTAssertEqual(report.attachments.map(\.localId), [502])
    }

    func testDescendingSortOrderByScoreTrianglesAndLocalId() {
        let avatar = makeAvatar(localId: 100, isSelf: true)
        let low = makeAttachment(localId: 10, name: "Low", sculptKind: .none)
        let high = makeAttachment(localId: 20, name: "High", sculptKind: .mesh)
        let tieB = makeAttachment(localId: 30, name: "Tie B", sculptKind: .none)
        let tieA = makeAttachment(localId: 25, name: "Tie A", sculptKind: .none)

        let report = AvatarComplexityCalculator.evaluate(
            avatar: avatar,
            bodyAttachments: [low, tieB, high, tieA],
            triangleLookup: { prim in
                switch prim.localId {
                case 10: return 100
                case 20: return 2_000
                default: return 500
                }
            },
            isSelf: true
        )

        XCTAssertEqual(report.attachments.map(\.localId), [20, 25, 30, 10])
    }

    func testSelfNeverJellyDolledWhileRemoteRespectsCeilingAndUnlimited() {
        let selfAvatar = makeAvatar(localId: 100, isSelf: true)
        let remoteAvatar = makeAvatar(localId: 200, isSelf: false)
        let heavySelfMesh = makeAttachment(localId: 101, parentId: 100, sculptKind: .mesh)
        let heavyRemoteMesh = makeAttachment(localId: 201, parentId: 200, sculptKind: .mesh)

        let selfReport = AvatarComplexityCalculator.evaluate(
            avatar: selfAvatar,
            bodyAttachments: [heavySelfMesh],
            triangleLookup: { _ in 200_000 },
            maxComplexity: 120_000,
            isSelf: true
        )
        XCTAssertFalse(selfReport.isJellyDoll)
        XCTAssertFalse(selfReport.isCrasherSpike)

        let remoteJelly = AvatarComplexityCalculator.evaluate(
            avatar: remoteAvatar,
            bodyAttachments: [heavyRemoteMesh],
            triangleLookup: { _ in 60_000 },
            maxComplexity: 120_000,
            isSelf: false
        )
        XCTAssertTrue(remoteJelly.isJellyDoll)

        let remoteUnlimited = AvatarComplexityCalculator.evaluate(
            avatar: remoteAvatar,
            bodyAttachments: [heavyRemoteMesh],
            triangleLookup: { _ in 60_000 },
            maxComplexity: 0,
            isSelf: false
        )
        XCTAssertFalse(remoteUnlimited.isJellyDoll)
    }

    func testHeavyAttachmentThreshold() {
        // 120,000 / 4 = 30,000
        XCTAssertFalse(AvatarComplexityCalculator.isHeavyAttachment(score: 29_999, maxAvatarComplexity: 120_000))
        XCTAssertTrue(AvatarComplexityCalculator.isHeavyAttachment(score: 30_000, maxAvatarComplexity: 120_000))
        // Floor at 15,000 when ceiling is low (40,000 / 4 = 10,000 -> 15,000)
        XCTAssertFalse(AvatarComplexityCalculator.isHeavyAttachment(score: 14_999, maxAvatarComplexity: 40_000))
        XCTAssertTrue(AvatarComplexityCalculator.isHeavyAttachment(score: 15_000, maxAvatarComplexity: 40_000))
        // Unlimited (0) uses 30,000 threshold
        XCTAssertFalse(AvatarComplexityCalculator.isHeavyAttachment(score: 29_999, maxAvatarComplexity: 0))
        XCTAssertTrue(AvatarComplexityCalculator.isHeavyAttachment(score: 30_000, maxAvatarComplexity: 0))
    }

    func testAvatarPoseCoordinatorSuppressesIdenticalSelfComplexityPublishes() {
        let coordinator = AvatarPoseCoordinator()
        var publishCount = 0
        coordinator.onSelfComplexityChanged = { _ in
            publishCount += 1
        }

        let report = AvatarComplexityReport(
            avatarId: UUID(),
            localId: 100,
            score: 12_500,
            attachmentCount: 1,
            triangleEstimate: 5_000,
            isJellyDoll: false
        )
        XCTAssertTrue(coordinator.updateSelfComplexity(report))
        XCTAssertFalse(coordinator.updateSelfComplexity(report))
        XCTAssertEqual(publishCount, 1)

        let updated = AvatarComplexityReport(
            avatarId: report.avatarId,
            localId: 100,
            score: 8_000,
            attachmentCount: 0,
            triangleEstimate: 2_400,
            isJellyDoll: false
        )
        XCTAssertTrue(coordinator.updateSelfComplexity(updated))
        XCTAssertEqual(publishCount, 2)
    }
}

// Session 1800: always-show-friends ARC exemption
// (Android e6374d72 precedence).
final class AlwaysShowFriends1800Tests: XCTestCase {
    private func report(
        isFriend: Bool,
        alwaysShowFriends: Bool,
        forceJellyDoll: Bool = false,
        triangles: Int = 45_000
    ) -> AvatarComplexityReport {
        let avatar = WorldRenderPrim(
            localId: 200,
            name: "Remote Avatar",
            position: SIMD3<Float>(128, 128, 25),
            isAvatar: true,
            fullId: UUID(),
            isSelfAvatar: false
        )
        let mesh = WorldRenderPrim(
            localId: 201,
            name: "Mesh",
            position: SIMD3<Float>(0, 0, 0),
            isAvatar: false,
            parentId: 200,
            sculptKind: .mesh,
            attachmentPoint: 2
        )
        return AvatarComplexityCalculator.evaluate(
            avatar: avatar,
            bodyAttachments: [mesh],
            triangleLookup: { _ in triangles },
            maxComplexity: 100_000,
            isSelf: false,
            forceJellyDoll: forceJellyDoll,
            isFriend: isFriend,
            alwaysShowFriends: alwaysShowFriends
        )
    }

    func testFriendAboveCeilingExemptOnlyWhenPrefOn() {
        XCTAssertTrue(report(isFriend: true, alwaysShowFriends: false).isJellyDoll)
        XCTAssertFalse(report(isFriend: true, alwaysShowFriends: true).isJellyDoll)
        XCTAssertTrue(report(isFriend: false, alwaysShowFriends: true).isJellyDoll)
    }

    func testSafetyOverridesFriendExemption() {
        XCTAssertTrue(report(
            isFriend: true, alwaysShowFriends: true, forceJellyDoll: true
        ).isJellyDoll)
        let crasher = report(
            isFriend: true, alwaysShowFriends: true, triangles: 150_000
        )
        XCTAssertTrue(crasher.isCrasherSpike)
        XCTAssertTrue(crasher.isJellyDoll)
    }

    func testExplicitDoNotRenderOverridesFriendExemption() {
        let id = UUID()
        let base: (AvatarRenderSetting?) -> Bool = { setting in
            AvatarRenderExceptionPolicy.resolveJellyDolled(
                isAvatar: true,
                isSelf: false,
                avatarId: id,
                estimatedArc: 200_000,
                maxAvatarComplexity: 100_000,
                overrides: setting.map { [id: $0] } ?? [:],
                isFriend: true,
                alwaysShowFriends: true
            )
        }
        XCTAssertFalse(base(nil))
        XCTAssertFalse(base(.alwaysRender))
        XCTAssertTrue(base(.doNotRender))
    }
}

// Mirror cycle 998 ARC summary (session 1869).
final class AvatarComplexitySummary998Tests: XCTestCase {
    private func report(
        _ id: String,
        score: Int,
        jelly: Bool = false,
        crasher: Bool = false
    ) -> AvatarComplexityReport {
        AvatarComplexityReport(
            avatarId: UUID(uuidString: id)!,
            localId: 1,
            score: score,
            attachmentCount: 2,
            triangleEstimate: 300,
            isJellyDoll: jelly,
            isCrasherSpike: crasher
        )
    }

    func testSummary998NilWhenNoReports() {
        XCTAssertNil(
            AvatarComplexitySummary.fromReports(
                nearbyReports: [:],
                selfReport: nil
            )
        )
    }

    func testSummary998TotalsCountsAndOrdering() {
        let a = report(
            "00000000-0000-0000-0000-00000000000A",
            score: 130_000,
            jelly: true
        )
        let b = report(
            "00000000-0000-0000-0000-00000000000B",
            score: 130_000
        )
        let c = report(
            "00000000-0000-0000-0000-00000000000C",
            score: -5,
            crasher: true
        )
        let summary = AvatarComplexitySummary.fromReports(
            nearbyReports: [
                a.avatarId: a, b.avatarId: b, c.avatarId: c,
            ],
            selfReport: b,
            topLimit: 2
        )
        XCTAssertEqual(summary?.nearbyAvatarCount, 3)
        XCTAssertEqual(summary?.totalNearbyArc, 260_000)
        XCTAssertEqual(summary?.selfArc, 130_000)
        XCTAssertEqual(summary?.jellyDollCount, 1)
        XCTAssertEqual(summary?.overLimitCount, 3)
        XCTAssertEqual(
            summary?.topHeaviestAvatars.map(\.avatarId),
            [a.avatarId, b.avatarId]
        )
        XCTAssertEqual(
            summary?.topHeaviestAvatars.map(\.isSelf),
            [false, true]
        )
        XCTAssertTrue(summary?.hasAnyData == true)
    }

    func testSummary998ZeroTopLimitAndUnlimitedHeavy() {
        let a = report(
            "00000000-0000-0000-0000-00000000000A",
            score: 999_999
        )
        let summary = AvatarComplexitySummary.fromReports(
            nearbyReports: [a.avatarId: a],
            selfReport: nil,
            maxComplexityLimit: 0,
            topLimit: 0
        )
        XCTAssertEqual(summary?.topHeaviestAvatars.count, 0)
        XCTAssertEqual(summary?.overLimitCount, 0)
        XCTAssertFalse(
            AvatarComplexityCalculator.isHeavy(
                report: a,
                maxComplexity: 0
            )
        )
    }
}

// Mirror cycle 1000 stage tests, landed cycle 1001.
// Appended to AvatarComplexityCalculatorTests.swift
// (already imports the app module; no pbxproj change).


final class Mirror1000DiagnosticsArcTests: XCTestCase {
    private let en = Locale(identifier: "en_US")

    func test1000UnavailableForNilAndEmptySummary() {
        let nilCase = DiagnosticsArcPresentation.make(
            summary: nil, locale: en
        )
        XCTAssertNotNil(nilCase.unavailableText)
        XCTAssertTrue(nilCase.rows.isEmpty)
        XCTAssertTrue(nilCase.topRows.isEmpty)
        XCTAssertNil(nilCase.topTitle)

        let empty = DiagnosticsArcPresentation.make(
            summary: AvatarComplexitySummary(), locale: en
        )
        XCTAssertNotNil(empty.unavailableText)
        XCTAssertTrue(empty.rows.isEmpty)
    }

    func test1000RowsSelfLimitAndTopBadges() {
        let heavyId = UUID(
            uuidString: "00000000-0000-0000-0000-0000000000AA"
        )!
        let summary = AvatarComplexitySummary(
            nearbyAvatarCount: 3,
            totalNearbyArc: 1_234_567,
            selfArc: 42_000,
            jellyDollCount: 1,
            overLimitCount: 2,
            maxComplexityLimit: 100_000,
            topHeaviestAvatars: [
                AvatarComplexityEntry(
                    avatarId: heavyId,
                    score: 900_000,
                    attachmentCount: 12,
                    triangleEstimate: 345_678,
                    isJellyDoll: true,
                    isOverLimit: true,
                    isCrasherSpike: true,
                    isSelf: true
                )
            ]
        )
        let pres = DiagnosticsArcPresentation.make(
            summary: summary, locale: en
        )
        XCTAssertNil(pres.unavailableText)
        XCTAssertEqual(
            pres.rows.map(\.identifier),
            [
                "diagnostics_arc_nearby_row",
                "diagnostics_arc_total_row",
                "diagnostics_arc_self_row",
                "diagnostics_arc_jelly_row",
                "diagnostics_arc_over_row",
                "diagnostics_arc_limit_row",
            ]
        )
        XCTAssertEqual(pres.rows[1].value, "1,234,567")
        XCTAssertEqual(pres.rows[5].value, "100,000")
        XCTAssertEqual(pres.topRows.count, 1)
        XCTAssertEqual(pres.topRows[0].scoreText, "900,000")
        XCTAssertEqual(
            pres.topRows[0].badges,
            ["You", "JellyDoll", "Over limit", "Crasher spike"]
        )
        XCTAssertTrue(
            pres.topRows[0].identifier.hasSuffix(heavyId.uuidString)
        )
    }

    func test1000NoSelfRowAndUnlimitedLimit() {
        let summary = AvatarComplexitySummary(
            nearbyAvatarCount: 1,
            totalNearbyArc: 10,
            selfArc: nil,
            maxComplexityLimit: 0
        )
        let pres = DiagnosticsArcPresentation.make(
            summary: summary, locale: en
        )
        XCTAssertFalse(
            pres.rows.contains {
                $0.identifier == "diagnostics_arc_self_row"
            }
        )
        XCTAssertEqual(pres.rows.last?.value, "Unlimited")
        XCTAssertNil(pres.topTitle)
        XCTAssertTrue(pres.topRows.isEmpty)
    }
}

final class Mirror1002DiagnosticsArcHostTests: XCTestCase {
    private func report(
        _ id: UUID,
        score: Int,
        triangles: Int = 0,
        jelly: Bool = false
    ) -> AvatarComplexityReport {
        AvatarComplexityReport(
            avatarId: id,
            localId: 1,
            score: score,
            attachmentCount: 0,
            triangleEstimate: triangles,
            isJellyDoll: jelly
        )
    }

    func test1002EmptyReportsYieldNilSummary() {
        XCTAssertNil(
            DiagnosticsArcHostSnapshot.summary(
                nearbyReports: [],
                selfReport: nil
            )
        )
    }

    func test1002DuplicateAvatarKeepsHighestScore() {
        let id = UUID()
        let summary = DiagnosticsArcHostSnapshot.summary(
            nearbyReports: [
                report(id, score: 10_000, triangles: 500),
                report(id, score: 40_000, triangles: 100),
                report(id, score: 40_000, triangles: 900),
            ],
            selfReport: nil,
            maxComplexityLimit: 30_000
        )
        XCTAssertEqual(summary?.nearbyAvatarCount, 1)
        XCTAssertEqual(summary?.totalNearbyArc, 40_000)
        XCTAssertEqual(summary?.overLimitCount, 1)
        XCTAssertEqual(
            summary?.topHeaviestAvatars.first?
                .triangleEstimate,
            900
        )
        XCTAssertNil(summary?.selfArc)
    }

    func test1002SelfReportAndLimitPassThrough() {
        let selfId = UUID()
        let otherId = UUID()
        let summary = DiagnosticsArcHostSnapshot.summary(
            nearbyReports: [
                report(selfId, score: 5_000),
                report(otherId, score: 7_000, jelly: true),
            ],
            selfReport: report(selfId, score: 5_000),
            maxComplexityLimit: 0
        )
        XCTAssertEqual(summary?.nearbyAvatarCount, 2)
        XCTAssertEqual(summary?.totalNearbyArc, 12_000)
        XCTAssertEqual(summary?.selfArc, 5_000)
        XCTAssertEqual(summary?.jellyDollCount, 1)
        XCTAssertEqual(summary?.maxComplexityLimit, 0)
        XCTAssertEqual(
            summary?.topHeaviestAvatars.last?.isSelf,
            true
        )
    }

    func test1002HostSummaryFeedsPresentationRows() {
        let summary = DiagnosticsArcHostSnapshot.summary(
            nearbyReports: [report(UUID(), score: 2_500)],
            selfReport: nil,
            maxComplexityLimit: 100_000
        )
        let pres = DiagnosticsArcPresentation.make(
            summary: summary,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertNil(pres.unavailableText)
        XCTAssertEqual(
            pres.rows.map(\.identifier),
            [
                "diagnostics_arc_nearby_row",
                "diagnostics_arc_total_row",
                "diagnostics_arc_jelly_row",
                "diagnostics_arc_over_row",
                "diagnostics_arc_limit_row",
            ]
        )
        XCTAssertEqual(pres.rows[1].value, "2,500")
    }
}

final class Session1876DiagnosticsArcFeedTests: XCTestCase {
    private func selfReport(
        score: Int
    ) -> AvatarComplexityReport {
        AvatarComplexityReport(
            avatarId: UUID(),
            localId: 1,
            score: score,
            attachmentCount: 0,
            triangleEstimate: 0,
            isJellyDoll: false
        )
    }

    func test1876DisconnectedYieldsNilDespiteSelfReport() {
        XCTAssertNil(
            DiagnosticsArcHostSnapshot.summary(
                isConnected: false,
                prims: [],
                selfAvatarLocalId: 1,
                selfReport: selfReport(score: 5_000),
                maxComplexityLimit: 100_000
            )
        )
    }

    func test1876ConnectedEmptySceneKeepsSelfReport() {
        let summary = DiagnosticsArcHostSnapshot.summary(
            isConnected: true,
            prims: [],
            selfAvatarLocalId: 1,
            selfReport: selfReport(score: 5_000),
            maxComplexityLimit: 100_000
        )
        XCTAssertEqual(summary?.selfArc, 5_000)
        XCTAssertEqual(summary?.nearbyAvatarCount, 0)
        XCTAssertEqual(summary?.maxComplexityLimit, 100_000)
    }

    func test1876ConnectedNoDataYieldsNil() {
        XCTAssertNil(
            DiagnosticsArcHostSnapshot.summary(
                isConnected: true,
                prims: [],
                selfAvatarLocalId: nil,
                selfReport: nil,
                maxComplexityLimit: 100_000
            )
        )
    }
}
