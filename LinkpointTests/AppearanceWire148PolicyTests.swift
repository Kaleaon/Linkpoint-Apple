// Mirror cycle 488 (iOS): behaviour tests for the PR #148
// appearance wire / legacy bake policy.
// UNVERIFIED-ON-APPLE (no Xcode on the VM; Appetize owed).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AppearanceWire148PolicyTests: XCTestCase {
    typealias P = AppearanceWire148Policy

    func testWirePins() {
        XCTAssertEqual(P.msgAgentSetAppearanceLow, 84)
        XCTAssertEqual(P.msgAvatarAppearanceLow, 158)
        XCTAssertEqual(P.msgAgentCachedTextureResponseLow, 385)
        XCTAssertTrue(P.agentSetAppearanceZeroCoded)
        XCTAssertFalse(P.clientSendsAgentWearablesUpdate)
        XCTAssertEqual(P.transmitVerbs, ["AgentIsNowWearing"])
        XCTAssertTrue(P.serialAdvancesOnTransmit)
    }

    func testBakedIndexToSlotTable() {
        XCTAssertEqual(P.bakedIndexToSlotTable,
                       [8, 9, 10, 11, 19, 20, 40, 41, 42, 43, 44])
        XCTAssertEqual(P.bakedIndexToSlot(0), 8)
        XCTAssertEqual(P.bakedIndexToSlot(4), 19)
        XCTAssertEqual(P.bakedIndexToSlot(5), 20)
        XCTAssertEqual(P.bakedIndexToSlot(10), 44)
        XCTAssertEqual(P.idxHeight, 25)
        XCTAssertNil(P.bakedIndexToSlot(11))
        XCTAssertNil(P.bakedIndexToSlot(-1))
    }

    func testEstimateAvatarSize() {
        XCTAssertEqual(P.estimateAvatarSize(visualParams: []),
                       P.defaultAvatarSize)
        XCTAssertEqual(P.estimateAvatarSize(
            visualParams: [UInt8](repeating: 0, count: 25)
        ),
        P.defaultAvatarSize)
        var params = [UInt8](repeating: 0, count: 249)
        params[P.idxHeight] = 0
        XCTAssertEqual(P.estimateAvatarSize(visualParams: params).height,
                       1.10, accuracy: 0.0001)
        params[P.idxHeight] = 255
        let tall = P.estimateAvatarSize(visualParams: params)
        XCTAssertEqual(tall.height, 2.40, accuracy: 0.0001)
        XCTAssertEqual(tall.width, 0.45, accuracy: 0.0001)
        XCTAssertEqual(tall.depth, 0.6, accuracy: 0.0001)
        params[P.idxHeight] = 128
        XCTAssertEqual(P.estimateAvatarSize(visualParams: params).height,
                       1.75, accuracy: 0.01)
    }

    func testWearableDataSortedByIndex() {
        let a = UUID(), b = UUID(), c = UUID()
        let data = P.wearableData(cacheHashes: [5: c, 0: a, 2: b])
        XCTAssertEqual(data.map(\.textureIndex), [0, 2, 5])
        XCTAssertEqual(data.map(\.cacheId), [a, b, c])
        XCTAssertTrue(P.wearableData(cacheHashes: [:]).isEmpty)
    }

    func testWearablesRequestOnce() {
        XCTAssertTrue(P.shouldSendWearablesRequest(
            syncedFromServer: false, alreadySent: false
        ))
        XCTAssertFalse(P.shouldSendWearablesRequest(
            syncedFromServer: false, alreadySent: true
        ))
        XCTAssertFalse(P.shouldSendWearablesRequest(
            syncedFromServer: true, alreadySent: false
        ))
        XCTAssertFalse(P.shouldSendWearablesRequest(
            syncedFromServer: true, alreadySent: true
        ))
    }

    func testMergeCachedTexturesPreservesOnNull() {
        let known = UUID(), fresh = UUID()
        let merged = P.mergeCachedTextures(
            existing: [0: known, 1: known],
            entries: [(0, P.nullId), (1, fresh), (2, P.imgDefaultAvatar)],
            agentMatchesSelfOrNull: true
        )
        XCTAssertEqual(merged[0], known)
        XCTAssertEqual(merged[1], fresh)
        XCTAssertNil(merged[2])
        let untouched = P.mergeCachedTextures(
            existing: [0: known], entries: [(0, fresh)],
            agentMatchesSelfOrNull: false
        )
        XCTAssertEqual(untouched[0], known)
    }

    func testCachedTextureResponseAction() {
        XCTAssertEqual(P.cachedTextureResponseAction(
            hasWaiter: true, agentMatchesSelfOrNull: true,
            circuitPresent: true
        ), "completeWaiter")
        XCTAssertEqual(P.cachedTextureResponseAction(
            hasWaiter: false, agentMatchesSelfOrNull: true,
            circuitPresent: true
        ), "sendAgentSetAppearance")
        XCTAssertEqual(P.cachedTextureResponseAction(
            hasWaiter: false, agentMatchesSelfOrNull: false,
            circuitPresent: true
        ), "ignore")
        XCTAssertEqual(P.cachedTextureResponseAction(
            hasWaiter: false, agentMatchesSelfOrNull: true,
            circuitPresent: false
        ), "ignore")
    }

    func testDecodeGuards() {
        XCTAssertEqual(P.clampedParamCount(declared: 249, remaining: 10), 10)
        XCTAssertEqual(P.clampedParamCount(declared: 5, remaining: 10), 5)
        XCTAssertEqual(P.decodableEntryCount(declared: 3, remaining: 26,
                                             entryBytes: P.appearanceDataEntryBytes), 2)
        XCTAssertEqual(P.decodableEntryCount(declared: 2, remaining: 12,
                                             entryBytes: P.appearanceHoverEntryBytes), 1)
        XCTAssertEqual(P.decodableEntryCount(declared: 4, remaining: 51,
                                             entryBytes: P.attachmentEntryBytes), 3)
        XCTAssertEqual(P.cachedTextureEntryMinBytes, 17)
    }
}
