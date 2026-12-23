// AnimationExplorerPolicyTests.swift — Unit tests for the docked Animation
// Explorer policy, bounded self-avatar animation history, row projection,
// ownership detection, filtering, relative age formatting, and local preview
// toggle state in `AvatarPoseCoordinator`.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AnimationExplorerPolicyTests: XCTestCase {
    private let selfAvatarId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private let otherAvatarId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    private let wornObjectId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
    private let foreignObjectId = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
    private let animA = UUID(uuidString: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")!
    private let animB = UUID(uuidString: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")!

    // MARK: - Routing & Docked Presentation

    func testWorldToolsMenuAndDockedPresentationContract() {
        XCTAssertEqual(WorldToolsMenuItem.animationExplorer.testTag, "world_animation_explorer_chip")
        XCTAssertTrue(WorldToolsMenu.hostSupportedItems.contains(.animationExplorer))
        XCTAssertEqual(WorldTool.animationExplorer.presentationMode, .dockedViewport)
        XCTAssertEqual(DockedWorldTool.animationExplorer.hostKind, .dockedViewport)
        XCTAssertFalse(DockedWorldTool.animationExplorer.presentsScrim)

        let host = WorldToolHostPolicy.resolve(tool: .animationExplorer, context: .init())
        XCTAssertEqual(host.host, .dockedViewport)
        XCTAssertFalse(host.scrimShown)
        XCTAssertTrue(host.viewportTouchPassesThrough)
    }

    // MARK: - Bounded Self-Avatar History

    func testHistoryIgnoresNonSelfAvatars() {
        var store = AnimationExplorerHistoryStore(selfAvatarId: selfAvatarId)
        let applied = store.applyAvatarAnimation(
            avatarId: otherAvatarId,
            signaled: [
                AnimationExplorerSignaledEntry(
                    animationId: animA,
                    sequenceId: 1,
                    sourceObjectId: foreignObjectId
                ),
            ],
            timestampMs: 1_000
        )
        XCTAssertFalse(applied)
        XCTAssertTrue(store.entries.isEmpty)
    }

    func testHistoryTracksTransitionsNewestFirstAndCapsAt100() {
        var store = AnimationExplorerHistoryStore(selfAvatarId: selfAvatarId)

        XCTAssertTrue(
            store.applyAvatarAnimation(
                avatarId: selfAvatarId,
                signaled: [
                    AnimationExplorerSignaledEntry(
                        animationId: animA,
                        sequenceId: 1,
                        sourceObjectId: wornObjectId
                    ),
                ],
                timestampMs: 10_000
            )
        )
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertEqual(store.entries[0].animationId, animA)
        XCTAssertTrue(store.entries[0].active)
        XCTAssertEqual(store.entries[0].startedAtMs, 10_000)

        // Second packet stops animA and starts animB; animB appears first.
        XCTAssertTrue(
            store.applyAvatarAnimation(
                avatarId: selfAvatarId,
                signaled: [
                    AnimationExplorerSignaledEntry(
                        animationId: animB,
                        sequenceId: 2,
                        sourceObjectId: foreignObjectId
                    ),
                ],
                timestampMs: 20_000
            )
        )
        XCTAssertEqual(store.entries.count, 2)
        XCTAssertEqual(store.entries[0].animationId, animB)
        XCTAssertTrue(store.entries[0].active)
        XCTAssertEqual(store.entries[1].animationId, animA)
        XCTAssertFalse(store.entries[1].active)
        XCTAssertEqual(store.entries[1].startedAtMs, 10_000)

        // Exceed 100-entry cap and confirm newest-first truncation.
        for idx in 1 ... 115 {
            _ = store.applyAvatarAnimation(
                avatarId: selfAvatarId,
                signaled: [
                    AnimationExplorerSignaledEntry(
                        animationId: UUID(),
                        sequenceId: idx + 10,
                        sourceObjectId: foreignObjectId
                    ),
                ],
                timestampMs: Int64(30_000 + idx)
            )
        }
        XCTAssertEqual(store.entries.count, AnimationExplorerHistoryStore.maxEntries)
        XCTAssertTrue(store.entries[0].active)
        XCTAssertEqual(store.entries[0].sequenceId, 125)
    }

    func testOptimisticStopEvictionAndMemoryPressurePruning() {
        var store = AnimationExplorerHistoryStore(selfAvatarId: selfAvatarId)
        _ = store.applyAvatarAnimation(
            avatarId: selfAvatarId,
            signaled: [
                AnimationExplorerSignaledEntry(animationId: animA, sequenceId: 1, sourceObjectId: wornObjectId),
                AnimationExplorerSignaledEntry(animationId: animB, sequenceId: 2, sourceObjectId: foreignObjectId),
            ],
            timestampMs: 5_000
        )

        XCTAssertTrue(store.markAnimationStopped(animA))
        XCTAssertFalse(store.markAnimationStopped(animA))
        XCTAssertEqual(store.entries.first { $0.animationId == animA }?.active, false)
        XCTAssertEqual(store.entries.first { $0.animationId == animB }?.active, true)

        // Memory pressure drops only inactive entries.
        let pruned = store.pruneInactiveForMemoryPressure()
        XCTAssertEqual(pruned, 1)
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertEqual(store.entries[0].animationId, animB)

        // Non-self removal does not evict; self removal does.
        XCTAssertFalse(store.evictOnAvatarRemoved(otherAvatarId))
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertTrue(store.evictOnAvatarRemoved(selfAvatarId))
        XCTAssertTrue(store.entries.isEmpty)

        // Disconnect clears entries and self avatar binding.
        _ = store.applyAvatarAnimation(
            avatarId: selfAvatarId,
            signaled: [AnimationExplorerSignaledEntry(animationId: animA, sequenceId: 3, sourceObjectId: nil)],
            timestampMs: 6_000
        )
        XCTAssertEqual(store.entries.count, 1)
        store.clearOnDisconnect()
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertFalse(
            store.applyAvatarAnimation(
                avatarId: selfAvatarId,
                signaled: [AnimationExplorerSignaledEntry(animationId: animA, sequenceId: 4, sourceObjectId: nil)],
                timestampMs: 7_000
            )
        )
    }

    // MARK: - Row Projection & Ownership Detection

    func testBuildRowsResolvesOwnershipAttachmentsPrioritiesAndGuards() {
        let selfScene = AnimationExplorerSceneObjectInfo(
            fullId: selfAvatarId,
            localId: 77,
            parentId: 0,
            ownerId: selfAvatarId,
            isAvatar: true
        )
        let wornAttachment = AnimationExplorerSceneObjectInfo(
            fullId: wornObjectId,
            localId: 78,
            parentId: 77,
            ownerId: nil,
            isAvatar: false
        )
        let foreignObject = AnimationExplorerSceneObjectInfo(
            fullId: foreignObjectId,
            localId: 99,
            parentId: 0,
            ownerId: otherAvatarId,
            isAvatar: false
        )

        let entries = [
            AnimationExplorerHistoryEntry(
                animationId: animA,
                sequenceId: 1,
                sourceObjectId: wornObjectId,
                startedAtMs: 1_000,
                active: true
            ),
            AnimationExplorerHistoryEntry(
                animationId: animB,
                sequenceId: 2,
                sourceObjectId: foreignObjectId,
                startedAtMs: 2_000,
                active: false
            ),
            AnimationExplorerHistoryEntry(
                animationId: UUID(),
                sequenceId: 3,
                sourceObjectId: selfAvatarId,
                startedAtMs: 3_000,
                active: true
            ),
            AnimationExplorerHistoryEntry(
                animationId: UUID(),
                sequenceId: 4,
                sourceObjectId: AnimationExplorerPolicy.zeroUUID,
                startedAtMs: 4_000,
                active: true
            ),
        ]

        let rows = AnimationExplorerPolicy.buildRows(
            entries: entries,
            selfId: selfAvatarId,
            sceneObjects: [
                selfAvatarId: selfScene,
                wornObjectId: wornAttachment,
                foreignObjectId: foreignObject,
            ],
            objectProperties: [
                wornObjectId: AnimationExplorerObjectPropsInfo(name: "My AO HUD", ownerId: nil),
                foreignObjectId: AnimationExplorerObjectPropsInfo(name: "Dance Ball", ownerId: otherAvatarId),
            ],
            objectOwners: [:],
            avatarNames: [
                otherAvatarId: AnimationExplorerAvatarNameInfo(
                    displayName: "DJ Nova",
                    legacyFullName: "Nova Resident",
                    canonicalUsername: "nova"
                ),
            ],
            activePreviewAnimId: animB,
            blacklistedIds: [foreignObjectId],
            priorityLookup: { id in id == self.animA ? 4 : nil },
            unknownSourceLabel: "Unknown source"
        )

        XCTAssertEqual(rows.count, 4)

        // Row 0: worn attachment detected via parentId == selfLocalId.
        XCTAssertEqual(rows[0].sourceName, "My AO HUD")
        XCTAssertTrue(rows[0].hasKnownSource)
        XCTAssertTrue(rows[0].isOwnedBySelf)
        XCTAssertNil(rows[0].ownerName)
        XCTAssertEqual(rows[0].priority, 4)
        XCTAssertTrue(rows[0].canRevokeOrBlacklist)
        XCTAssertFalse(rows[0].isPreviewing)

        // Row 1: foreign object owned by DJ Nova, previewing and blacklisted.
        XCTAssertEqual(rows[1].sourceName, "Dance Ball")
        XCTAssertFalse(rows[1].isOwnedBySelf)
        XCTAssertEqual(rows[1].ownerName, "DJ Nova")
        XCTAssertNil(rows[1].priority)
        XCTAssertTrue(rows[1].isPreviewing)
        XCTAssertTrue(rows[1].isBlacklisted)
        XCTAssertTrue(rows[1].canRevokeOrBlacklist)

        // Row 2: self avatar cannot be revoked or blacklisted.
        XCTAssertTrue(rows[2].isOwnedBySelf)
        XCTAssertTrue(rows[2].isSourceAvatar)
        XCTAssertFalse(rows[2].canRevokeOrBlacklist)

        // Row 3: zero UUID normalized to unknown source, cannot be revoked/blacklisted.
        XCTAssertNil(rows[3].sourceObjectId)
        XCTAssertEqual(rows[3].sourceName, "Unknown source")
        XCTAssertFalse(rows[3].hasKnownSource)
        XCTAssertFalse(rows[3].canRevokeOrBlacklist)

        // Filtering checks.
        let activeAll = AnimationExplorerPolicy.filterRows(rows, tab: .active, hideOwned: false)
        XCTAssertEqual(activeAll.count, 3)

        let activeHideOwned = AnimationExplorerPolicy.filterRows(rows, tab: .active, hideOwned: true)
        XCTAssertEqual(activeHideOwned.count, 1)
        XCTAssertEqual(activeHideOwned[0].sourceName, "Unknown source")

        let recentHideOwned = AnimationExplorerPolicy.filterRows(rows, tab: .recent, hideOwned: true)
        XCTAssertEqual(recentHideOwned.count, 2)
        XCTAssertEqual(recentHideOwned[0].sourceName, "Dance Ball")
    }

    // MARK: - Relative Age Formatting

    func testFormatRelativeAge() {
        XCTAssertEqual(AnimationExplorerPolicy.formatRelativeAge(startedAtMs: 0, nowMs: 100_000), "—")
        XCTAssertEqual(AnimationExplorerPolicy.formatRelativeAge(startedAtMs: 95_000, nowMs: 100_000), "Just now")
        XCTAssertEqual(AnimationExplorerPolicy.formatRelativeAge(startedAtMs: 100_000, nowMs: 280_000), "3m ago")
        XCTAssertEqual(AnimationExplorerPolicy.formatRelativeAge(startedAtMs: 100_000, nowMs: 7_300_000), "2h ago")
        XCTAssertEqual(AnimationExplorerPolicy.formatRelativeAge(startedAtMs: 100_000, nowMs: 259_300_000), "3d ago")
    }

    // MARK: - Local Preview Toggle (AvatarPoseCoordinator)

    func testAvatarPoseCoordinatorLocalPreviewToggleAndClear() {
        let coordinator = AvatarPoseCoordinator()
        XCTAssertNil(coordinator.selfLocalPreviewAnimationId)
        XCTAssertNil(coordinator.localPreviewAnimationId(isSelf: true))
        XCTAssertNil(coordinator.localPreviewAnimationId(isSelf: false))

        // Zero UUID is ignored.
        XCTAssertFalse(coordinator.toggleLocalPreviewAnimation(AnimationExplorerPolicy.zeroUUID))
        XCTAssertNil(coordinator.selfLocalPreviewAnimationId)

        // Toggle on for self avatar only.
        XCTAssertTrue(coordinator.toggleLocalPreviewAnimation(animA))
        XCTAssertEqual(coordinator.localPreviewAnimationId(isSelf: true), animA)
        XCTAssertNil(coordinator.localPreviewAnimationId(isSelf: false))

        // Switching to a different animation replaces the preview.
        XCTAssertTrue(coordinator.toggleLocalPreviewAnimation(animB))
        XCTAssertEqual(coordinator.localPreviewAnimationId(isSelf: true), animB)

        // Toggling the same animation clears the preview.
        XCTAssertFalse(coordinator.toggleLocalPreviewAnimation(animB))
        XCTAssertNil(coordinator.localPreviewAnimationId(isSelf: true))

        // Clear resets active preview.
        XCTAssertTrue(coordinator.toggleLocalPreviewAnimation(animA))
        coordinator.clearLocalPreviewAnimation()
        XCTAssertNil(coordinator.selfLocalPreviewAnimationId)
    }

    private actor FetchCounter {
        private(set) var decoded = 0
        private(set) var started: [UUID] = []
        func noteDecoded() { decoded += 1 }
        func noteStarted(_ id: UUID) { started.append(id) }
    }

    private struct FetchBoom: Error {}

    func testFetchMissingEmptyAndNilRequestsDecodeNothing() async throws {
        let counter = FetchCounter()
        try await AnimationExplorerPolicy.fetchMissingAnimations(
            missingIds: [],
            request: { _ in true },
            onDecoded: { Task { await counter.noteDecoded() } }
        )
        try await AnimationExplorerPolicy.fetchMissingAnimations(
            missingIds: [animA, animB],
            request: { _ in nil },
            onDecoded: { Task { await counter.noteDecoded() } }
        )
        let decoded = await counter.decoded
        XCTAssertEqual(decoded, 0)
    }

    func testFetchMissingCountsSuccessesAndIsolatesErrors() async throws {
        let counter = FetchCounter()
        let boomId = UUID(uuidString: "cccccccc-cccc-cccc-cccc-cccccccccccc")!
        try await AnimationExplorerPolicy.fetchMissingAnimations(
            missingIds: [animA, boomId, animB],
            request: { id in
                if id == boomId { throw FetchBoom() }
                return id == animA
            },
            onDecoded: { Task { await counter.noteDecoded() } }
        )
        // animA succeeded, animB returned false, boom threw:
        // exactly one incremental decode callback.
        try await Task.sleep(nanoseconds: 50_000_000)
        let decoded = await counter.decoded
        XCTAssertEqual(decoded, 1)
    }

    func testFetchMissingFansOutBeforeAwaiting() async throws {
        let counter = FetchCounter()
        let ids = (0 ..< 5).map { _ in UUID() }
        try await AnimationExplorerPolicy.fetchMissingAnimations(
            missingIds: ids,
            request: { id in
                await counter.noteStarted(id)
                try await Task.sleep(nanoseconds: 20_000_000)
                return true
            },
            onDecoded: { Task { await counter.noteDecoded() } }
        )
        let started = await counter.started
        XCTAssertEqual(Set(started), Set(ids))
        try await Task.sleep(nanoseconds: 50_000_000)
        let decoded = await counter.decoded
        XCTAssertEqual(decoded, ids.count)
    }
}
