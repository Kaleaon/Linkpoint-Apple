// XCTest goldens for AssetBlacklistPolicy.swift
// (mirror cycle 529, Android PR #388 derender /
// Asset Blacklist, merge 2969e570). UNVERIFIED-ON-
// APPLE: no Xcode on this VM; goldens cross-checked
// by python replica.

import Foundation
import Observation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AssetBlacklistPolicyTests: XCTestCase {
    private func entry(
        _ id: UUID,
        _ name: String = "Thing",
        _ type: AssetBlacklistType = .object,
        _ region: String = "Plaza",
        _ stamp: Int64 = 100
    ) -> AssetBlacklistEntry {
        AssetBlacklistEntry(
            id: id, name: name, type: type,
            regionName: region, timestampMs: stamp
        )
    }

    func testSelfAndZeroGuards() {
        let me = UUID()
        let store = AssetBlacklistStore()
        XCTAssertFalse(store.addTemporary(
            entry(me, "Me", .avatar), selfAvatarId: me
        ))
        XCTAssertFalse(store.addPermanent(
            entry(me, "Me", .avatar), selfAvatarId: me
        ))
        XCTAssertFalse(store.addPermanent(
            entry(AssetBlacklistPolicy.zeroUUID),
            selfAvatarId: me
        ))
        XCTAssertTrue(store.snapshot.isEmpty)
        XCTAssertEqual(store.version, 0)
    }

    func testTemporaryPermanentPromotionAndRestore() {
        let a = UUID()
        let b = UUID()
        let store = AssetBlacklistStore()
        XCTAssertTrue(store.addTemporary(entry(a, "Sign")))
        XCTAssertTrue(store.snapshot.isTemporary(a))
        XCTAssertTrue(store.addPermanent(entry(b, "Spam")))
        XCTAssertTrue(store.snapshot.isPermanent(b))
        // Promote: moves, never duplicates.
        XCTAssertTrue(store.addPermanent(
            entry(a, "Sign", .object, "Plaza", 400)
        ))
        XCTAssertFalse(store.snapshot.isTemporary(a))
        XCTAssertTrue(store.snapshot.isPermanent(a))
        XCTAssertEqual(store.snapshot.temporaryEntries.count, 0)
        XCTAssertEqual(store.snapshot.permanentEntries.count, 2)
        // Temporary re-add of a permanent id is refused.
        XCTAssertFalse(store.addTemporary(entry(a, "Sign")))
        // Restore removes immediately.
        XCTAssertTrue(store.remove(b))
        XCTAssertFalse(store.snapshot.contains(b))
        XCTAssertFalse(store.remove(b))
    }

    func testClearTemporaryLeavesPermanent() {
        let temp = UUID()
        let perm = UUID()
        let store = AssetBlacklistStore()
        store.addTemporary(entry(temp, "Passerby", .avatar))
        store.addPermanent(entry(perm, "Grief"))
        XCTAssertTrue(store.clearTemporary())
        XCTAssertFalse(store.snapshot.contains(temp))
        XCTAssertTrue(store.snapshot.contains(perm))
        XCTAssertFalse(store.clearTemporary())
    }

    func testVersionOnlyOnRealChange() {
        let a = UUID()
        let store = AssetBlacklistStore()
        store.addTemporary(entry(a))
        XCTAssertEqual(store.version, 1)
        // Identical re-add: accepted, no cache invalidation.
        XCTAssertTrue(store.addTemporary(entry(a)))
        XCTAssertEqual(store.version, 1)
        // Identical reload: no bump.
        store.loadPermanent([])
        XCTAssertEqual(store.version, 1)
        store.addPermanent(entry(a))
        XCTAssertEqual(store.version, 2)
        store.loadPermanent([entry(a)])
        XCTAssertEqual(store.version, 2)
    }

    func testLoadPermanentDropsSelfAndTempDuplicates() {
        let me = UUID()
        let a = UUID()
        let b = UUID()
        let store = AssetBlacklistStore()
        store.addTemporary(entry(a))
        store.addTemporary(entry(b))
        store.loadPermanent(
            [entry(a), entry(me, "Me", .avatar)],
            selfAvatarId: me
        )
        XCTAssertTrue(store.snapshot.isPermanent(a))
        XCTAssertFalse(store.snapshot.isTemporary(a))
        XCTAssertTrue(store.snapshot.isTemporary(b))
        XCTAssertFalse(store.snapshot.contains(me))
    }

    func testTypeSetsSplitByCategory() {
        let obj = UUID()
        let av = UUID()
        let tex = UUID()
        let snd = UUID()
        let snap = AssetBlacklistSnapshot(
            temporaryEntries: [
                entry(obj), entry(tex, "T", .texture),
            ],
            permanentEntries: [
                entry(av, "A", .avatar),
                entry(snd, "S", .sound),
            ]
        )
        XCTAssertEqual(snap.objectAndAvatarIds, [obj, av])
        XCTAssertEqual(snap.textureIds, [tex])
        XCTAssertEqual(snap.soundIds, [snd])
        XCTAssertEqual(snap.allIds, [obj, av, tex, snd])
    }

    func testCodecRoundTripAllTypes() {
        let entries = [
            entry(UUID(), "Prim \"A\"\nLine2", .object,
                  "Region Alpha", 1_700_000_001),
            entry(UUID(), "Resident B", .avatar,
                  "Region Beta", 1_700_000_002),
            entry(UUID(), "Tex C", .texture,
                  "Region Gamma", 1_700_000_003),
            entry(UUID(), "Sound D", .sound,
                  "Region Delta", 1_700_000_004),
        ]
        let decoded = AssetBlacklistPolicy.decode(
            AssetBlacklistPolicy.encode(entries)
        )
        XCTAssertEqual(decoded, entries)
    }

    func testCodecMalformedZeroDupAndUnknownType() {
        XCTAssertEqual(AssetBlacklistPolicy.decode("nope"), [])
        XCTAssertEqual(AssetBlacklistPolicy.decode(nil), [])
        XCTAssertEqual(AssetBlacklistPolicy.decode("  "), [])
        let good = entry(UUID(), "Good")
        let encoded = AssetBlacklistPolicy.encode([
            entry(AssetBlacklistPolicy.zeroUUID, "Bad"),
            good,
            entry(good.id, "Duplicate"),
        ])
        XCTAssertEqual(
            AssetBlacklistPolicy.decode(encoded), [good]
        )
        // Unknown type is skipped, never becomes Object.
        let raw = "[{\"id\":\"\(UUID().uuidString)\","
            + "\"name\":\"X\",\"type\":\"mesh\","
            + "\"regionName\":\"R\",\"timestampMs\":1}]"
        XCTAssertEqual(AssetBlacklistPolicy.decode(raw), [])
        XCTAssertNil(AssetBlacklistType(wireKey: "mesh"))
        XCTAssertEqual(
            AssetBlacklistType(wireKey: " AVATAR "), .avatar
        )
    }

    func testNormalizationCapsAndTrim() {
        let long = entry(
            UUID(),
            "  " + String(repeating: "a", count: 200) + "  ",
            .object,
            String(repeating: "r", count: 200),
            -5
        )
        XCTAssertEqual(long.name.count, 160)
        XCTAssertEqual(long.regionName.count, 120)
        XCTAssertEqual(long.timestampMs, 0)
    }

    func testParentChainLinksetAndAttachment() {
        let me = UUID()
        let other = UUID()
        let root = UUID()
        let nodes: [UInt64: AssetBlacklistNode] = [
            1: .init(localId: 1, fullId: me, parentId: 0,
                     isAvatar: true),
            2: .init(localId: 2, fullId: other, parentId: 0,
                     isAvatar: true),
            20: .init(localId: 20, fullId: UUID(), parentId: 2,
                      isAvatar: false),
            21: .init(localId: 21, fullId: UUID(), parentId: 20,
                      isAvatar: false),
            100: .init(localId: 100, fullId: root, parentId: 0,
                       isAvatar: false),
            101: .init(localId: 101, fullId: UUID(),
                       parentId: 100, isAvatar: false),
            102: .init(localId: 102, fullId: UUID(),
                       parentId: 101, isAvatar: false),
            200: .init(localId: 200, fullId: UUID(), parentId: 0,
                       isAvatar: false),
        ]
        let store = AssetBlacklistStore()
        store.addTemporary(entry(root, "Grief"), selfAvatarId: me)
        store.addPermanent(
            entry(other, "Bot", .avatar), selfAvatarId: me
        )
        for local: UInt64 in [100, 101, 102, 2, 20, 21] {
            XCTAssertTrue(store.isObjectDerendered(
                nodes[local]!, parentLookup: { nodes[$0] },
                selfAvatarId: me
            ), "local \(local)")
        }
        XCTAssertFalse(store.isObjectDerendered(
            nodes[200]!, parentLookup: { nodes[$0] },
            selfAvatarId: me
        ))
        XCTAssertFalse(store.isObjectDerendered(
            nodes[1]!, parentLookup: { nodes[$0] },
            selfAvatarId: me
        ))
        // Raw set containing self still cannot derender self.
        XCTAssertFalse(AssetBlacklistPolicy.isObjectDerendered(
            nodes[1]!, parentLookup: { nodes[$0] },
            derenderedIds: [me], selfAvatarId: me
        ))
        // Restore root: children visible again.
        store.remove(root)
        XCTAssertFalse(store.isObjectDerendered(
            nodes[102]!, parentLookup: { nodes[$0] },
            selfAvatarId: me
        ))
    }

    func testDeepChainAndCycleGuard() {
        // 20-deep chain: Android depth 8 would miss this.
        let root = UUID()
        var nodes: [UInt64: AssetBlacklistNode] = [
            1: .init(localId: 1, fullId: root, parentId: 0,
                     isAvatar: false),
        ]
        for local: UInt64 in 2 ... 21 {
            nodes[local] = .init(
                localId: local, fullId: UUID(),
                parentId: local - 1, isAvatar: false
            )
        }
        XCTAssertTrue(AssetBlacklistPolicy.isObjectDerendered(
            nodes[21]!, parentLookup: { nodes[$0] },
            derenderedIds: [root]
        ))
        // Parent cycle terminates, no hang, no false hit.
        let cycle: [UInt64: AssetBlacklistNode] = [
            1: .init(localId: 1, fullId: UUID(), parentId: 2,
                     isAvatar: false),
            2: .init(localId: 2, fullId: UUID(), parentId: 1,
                     isAvatar: false),
        ]
        XCTAssertFalse(AssetBlacklistPolicy.isObjectDerendered(
            cycle[1]!, parentLookup: { cycle[$0] },
            derenderedIds: [root]
        ))
    }

    func testManagerFilterScopeTypeSearch() {
        let snap = AssetBlacklistSnapshot(
            temporaryEntries: [
                entry(UUID(), "Sign", .object, "Plaza", 300),
                entry(UUID(), "Tex", .texture, "Plaza", 200),
            ],
            permanentEntries: [
                entry(UUID(), "Bot", .avatar, "Sandbox", 100),
            ]
        )
        XCTAssertEqual(AssetBlacklistPolicy.filter(snap).count, 3)
        XCTAssertEqual(
            AssetBlacklistPolicy.filter(
                snap, scope: .temporary
            ).count, 2
        )
        let perm = AssetBlacklistPolicy.filter(
            snap, scope: .permanent
        )
        XCTAssertEqual(perm.count, 1)
        XCTAssertTrue(perm[0].isPermanent)
        XCTAssertEqual(
            AssetBlacklistPolicy.filter(
                snap, type: .texture
            ).count, 1
        )
        XCTAssertEqual(
            AssetBlacklistPolicy.filter(
                snap, query: "sandbox"
            ).count, 1
        )
        XCTAssertEqual(
            AssetBlacklistPolicy.filter(
                snap, query: "AVATAR"
            ).count, 1
        )
        XCTAssertEqual(
            AssetBlacklistPolicy.filter(
                snap, query: "missing"
            ).count, 0
        )
    }

    func testPersistenceKeySanitized() {
        XCTAssertEqual(
            AssetBlacklistPolicy.persistenceKey(
                accountKey: "Joe Resident@agni"
            ),
            "asset_blacklist_v1_Joe_Resident_agni"
        )
        XCTAssertEqual(
            AssetBlacklistPolicy.persistenceKey(accountKey: "///"),
            "asset_blacklist_v1_default"
        )
    }

    func testSnapshotOrderDeterministicOnTies() {
        let a = UUID(
            uuidString: "00000000-0000-0000-0000-0000000000aa"
        )!
        let b = UUID(
            uuidString: "00000000-0000-0000-0000-0000000000bb"
        )!
        let snap = AssetBlacklistSnapshot(
            permanentEntries: [entry(b), entry(a)]
        )
        XCTAssertEqual(
            snap.permanentEntries.map(\.id), [a, b]
        )
    }

    /// Cycle 616 (G-615-1): the blacklist snapshot is a tracked
    /// `@Observable` property; adding an entry invalidates
    /// snapshot readers, a duplicate add does not.
    @MainActor
    func testBlacklistSnapshotInvalidatesObserversOnlyOnChange() {
        final class Counter: @unchecked Sendable {
            var value = 0
        }
        let defaults = UserDefaults(
            suiteName: "linkpoint.c616.\(UUID().uuidString)"
        )!
        let store = SocialChatStore(
            chatLogStore: nil,
            muteDefaults: defaults
        )
        let id = UUID()
        let invalidations = Counter()
        withObservationTracking {
            _ = store.assetBlacklistSnapshot
        } onChange: {
            invalidations.value += 1
        }
        XCTAssertTrue(store.addAssetBlacklistEntry(
            entry(id), permanent: false
        ))
        XCTAssertEqual(invalidations.value, 1)
        XCTAssertEqual(
            store.assetBlacklistSnapshot.temporaryEntries.map(\.id),
            [id]
        )

        let duplicateInvalidations = Counter()
        withObservationTracking {
            _ = store.assetBlacklistSnapshot
        } onChange: {
            duplicateInvalidations.value += 1
        }
        XCTAssertFalse(store.addAssetBlacklistEntry(
            entry(id), permanent: false
        ))
        XCTAssertEqual(duplicateInvalidations.value, 0)

        XCTAssertTrue(store.clearTemporaryAssetBlacklist())
        XCTAssertEqual(duplicateInvalidations.value, 1)
        XCTAssertTrue(store.assetBlacklistSnapshot.isEmpty)
    }
}
