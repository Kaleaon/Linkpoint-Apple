// ScriptDebugAndInfoTests.swift — Unit tests for ScriptDebugStore ring-buffer
// capping, per-object tab grouping, llOwnerSay routing, mute filtering,
// RLVa coordinate redaction, and LinkpointBaseCapabilities / Script Info fallbacks.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ScriptDebugAndInfoTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suiteName = "app.linkpoint.tests.scriptdebug.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    @MainActor
    func testRingBufferCapsRetainedEntriesAtMaxEntries() {
        let store = ScriptDebugStore(maxEntries: 5, userDefaults: makeDefaults())
        let objectId = UUID()
        let batch = (1 ... 8).map { index in
            ScriptDebugEntry(
                id: Int64(index),
                objectId: objectId,
                objectName: "Looping Prim",
                message: "Error #\(index)",
                timestampMs: Int64(index * 1000),
                coordinates: ScriptDebugCoordinates(x: 128, y: 128, z: 24)
            )
        }

        store.ingest(batch)

        XCTAssertEqual(store.retainedEntries.count, 5)
        XCTAssertEqual(store.retainedEntries.map(\.id), [4, 5, 6, 7, 8])
        XCTAssertEqual(store.unreadErrorCount, 8)

        // Re-emitting the same snapshot must be idempotent for both entries and unread count.
        store.ingest(batch)
        XCTAssertEqual(store.retainedEntries.map(\.id), [4, 5, 6, 7, 8])
        XCTAssertEqual(store.unreadErrorCount, 8)
    }

    @MainActor
    func testPerObjectTabGroupingFocusAndClear() {
        let store = ScriptDebugStore(maxEntries: 50, userDefaults: makeDefaults())
        let hudId = UUID()
        let doorId = UUID()

        let entries = [
            ScriptDebugEntry(
                id: 1,
                objectId: hudId,
                objectName: "Builder HUD",
                message: "List out of bounds",
                timestampMs: 1_000,
                coordinates: ScriptDebugCoordinates(x: 10, y: 20, z: 30)
            ),
            ScriptDebugEntry(
                id: 2,
                objectId: doorId,
                objectName: "Front Door",
                message: "Stack-Heap Collision",
                timestampMs: 2_000,
                coordinates: ScriptDebugCoordinates(x: 140, y: 88, z: 25)
            ),
            ScriptDebugEntry(
                id: 3,
                objectId: hudId,
                objectName: "Builder HUD",
                message: "Math Error",
                timestampMs: 3_000,
                coordinates: ScriptDebugCoordinates(x: 10, y: 20, z: 30)
            ),
        ]

        store.ingest(entries)

        // Most recently active object tab comes first.
        XCTAssertEqual(store.objectTabs.map(\.id), [hudId, doorId])
        XCTAssertEqual(store.objectTabs.first?.entryCount, 2)
        XCTAssertEqual(store.entries(for: nil).count, 3)
        XCTAssertEqual(store.entries(for: doorId).map(\.id), [2])

        // Deep-link focus from LSL editor by UUID and by fallback object name.
        store.focusObject(id: doorId)
        XCTAssertEqual(store.selectedObjectId, doorId)
        store.focusObject(id: nil, fallbackName: "builder hud")
        XCTAssertEqual(store.selectedObjectId, hudId)

        // Clearing a single object removes only its entries and prevents resurrection on re-ingest.
        store.clear(objectId: hudId)
        XCTAssertEqual(store.entries(for: nil).map(\.id), [2])
        store.ingest(entries)
        XCTAssertEqual(store.entries(for: nil).map(\.id), [2])

        // Clearing all empties remaining entries and invokes remote clear hook.
        var remoteCleared = false
        store.onClearRemoteDebugLog = { remoteCleared = true }
        store.clear(objectId: nil)
        XCTAssertTrue(remoteCleared)
        XCTAssertTrue(store.visibleEntries.isEmpty)
        XCTAssertEqual(store.unreadErrorCount, 0)
    }

    @MainActor
    func testOwnerSayRoutingToggleAndUnreadBadge() {
        let defaults = makeDefaults()
        let store = ScriptDebugStore(maxEntries: 50, userDefaults: defaults)
        let objectId = UUID()

        XCTAssertFalse(store.routeOwnerSayToConsole)

        store.ingest([
            ScriptDebugEntry(
                id: 1,
                objectId: objectId,
                objectName: "Relay HUD",
                message: "Owner hello",
                timestampMs: 1_000,
                isOwnerSay: true
            ),
            ScriptDebugEntry(
                id: 2,
                objectId: objectId,
                objectName: "Relay HUD",
                message: "Bounds check error",
                timestampMs: 2_000,
                isOwnerSay: false
            ),
        ])

        // By default llOwnerSay is hidden and does not inflate unread error count.
        XCTAssertEqual(store.visibleEntries.map(\.id), [2])
        XCTAssertEqual(store.unreadErrorCount, 1)

        // Enabling the Firestorm-style toggle reveals llOwnerSay entries and persists preference.
        store.routeOwnerSayToConsole = true
        XCTAssertEqual(store.visibleEntries.map(\.id), [1, 2])
        XCTAssertTrue(defaults.bool(forKey: ScriptDebugStore.routeOwnerSayDefaultsKey))

        // Opening the console clears the unread error badge.
        store.setConsoleVisible(true)
        XCTAssertEqual(store.unreadErrorCount, 0)
    }

    @MainActor
    func testMuteFilteringExcludesMutedObjectsAndOwners() {
        let store = ScriptDebugStore(maxEntries: 50, userDefaults: makeDefaults())
        let mutedObjectId = UUID()
        let mutedOwnerId = UUID()
        let allowedObjectId = UUID()
        let allowedOwnerId = UUID()

        let entries = [
            ScriptDebugEntry(
                id: 1,
                objectId: mutedObjectId,
                ownerId: allowedOwnerId,
                objectName: "Noisy Vendor",
                message: "Spam error 1",
                timestampMs: 1_000
            ),
            ScriptDebugEntry(
                id: 2,
                objectId: UUID(),
                ownerId: mutedOwnerId,
                objectName: "Owner's Prim",
                message: "Spam error 2",
                timestampMs: 2_000
            ),
            ScriptDebugEntry(
                id: 3,
                objectId: UUID(),
                ownerId: allowedOwnerId,
                objectName: "Blocked By Name",
                message: "Spam error 3",
                timestampMs: 3_000
            ),
            ScriptDebugEntry(
                id: 4,
                objectId: allowedObjectId,
                ownerId: allowedOwnerId,
                objectName: "Good Script",
                message: "Real warning",
                timestampMs: 4_000
            ),
        ]

        store.ingest(entries) { id, name in
            if id == mutedObjectId || id == mutedOwnerId {
                return true
            }
            if let name, name.caseInsensitiveCompare("Blocked By Name") == .orderedSame {
                return true
            }
            return false
        }

        XCTAssertEqual(store.visibleEntries.map(\.id), [4])
        XCTAssertEqual(store.unreadErrorCount, 1)
    }

    @MainActor
    func testRlvaCoordinateRedactionInTabsAndExport() {
        let store = ScriptDebugStore(maxEntries: 50, userDefaults: makeDefaults())
        let objectId = UUID()
        let coords = ScriptDebugCoordinates(x: 212, y: 95, z: 42)
        store.ingest([
            ScriptDebugEntry(
                id: 1,
                objectId: objectId,
                objectName: "Teleporter",
                message: "Invalid destination",
                timestampMs: 1_700_000_000_000,
                coordinates: coords
            ),
        ])

        guard let tab = store.objectTabs.first else {
            return XCTFail("Expected one object tab")
        }

        // With RLVa location allowed, coordinates are visible in both tab label and export.
        XCTAssertEqual(tab.displayTitle(hideLocation: false), "Teleporter (212, 95, 42)")
        let visibleExport = store.exportText(for: nil, hideLocation: false)
        XCTAssertTrue(visibleExport.contains("(212, 95, 42)"))

        // Under RLVa @showloc=n (hideLocation == true), coordinates are redacted everywhere.
        var rlvaStore = RlvaRestrictionStore(enabled: true)
        _ = rlvaStore.handle(object: UUID(), behaviour: "showloc", option: "", param: "n")
        let decision = RlvaUiGateDecision.decide(store: rlvaStore)
        XCTAssertTrue(decision.hideLocation)

        XCTAssertEqual(tab.displayTitle(hideLocation: decision.hideLocation), "Teleporter (hidden)")
        let redactedExport = store.exportText(for: nil, hideLocation: decision.hideLocation)
        XCTAssertFalse(redactedExport.contains("212"))
        XCTAssertTrue(redactedExport.contains("(hidden)"))
    }

    @MainActor
    func testCapabilityProbingAndScriptInfoFallbackStates() async {
        // Older linkpoint_base build exposes neither selector.
        let legacyCaps = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { _ in false },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertFalse(legacyCaps.scriptDebugStream)
        XCTAssertFalse(legacyCaps.scriptResourceInfo)

        // Newer linkpoint_base build exposes both selectors.
        let modernCaps = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { selector in
                selector == "scriptDebugMessages"
                    || selector == "requestScriptResourceSummaryParcelId:completionHandler:"
            },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(modernCaps.scriptDebugStream)
        XCTAssertTrue(modernCaps.scriptResourceInfo)

        // Without scriptResourceInfo capability, refresh returns an honest unavailable snapshot.
        let store = ScriptDebugStore(maxEntries: 50, userDefaults: makeDefaults())
        store.updateCapabilities(legacyCaps)
        await store.refreshScriptInfo(nowMs: 10_000)
        XCTAssertEqual(store.scriptInfo?.parcel.available, false)
        XCTAssertEqual(store.scriptInfo?.attachments.available, false)
        XCTAssertFalse(store.isLoadingScriptInfo)

        // With scriptResourceInfo capability enabled, simulator lacking LandResources still reports attachments.
        store.updateCapabilities(modernCaps)
        store.onRefreshScriptInfo = {
            ScriptInfoSnapshot(
                parcelName: "Sandbox Plaza",
                parcel: .unavailable,
                attachments: ScriptResourceBudget(
                    available: true,
                    usedMemoryBytes: 131_072,
                    availableMemoryBytes: 524_288,
                    usedUrls: 2,
                    availableUrls: 14,
                    objects: [
                        ScriptResourceObjectItem(
                            id: UUID(),
                            name: "AO HUD",
                            memoryBytes: 131_072,
                            urlCount: 2,
                            location: "HUD Center 2"
                        ),
                    ]
                ),
                updatedAtMs: 20_000
            )
        }
        await store.refreshScriptInfo(nowMs: 20_000)
        XCTAssertEqual(store.scriptInfo?.parcel.available, false)
        XCTAssertEqual(store.scriptInfo?.attachments.available, true)
        XCTAssertEqual(store.scriptInfo?.attachments.usedMemoryBytes, 131_072)
        XCTAssertEqual(store.scriptInfo?.attachments.totalMemoryBytes, 655_360)
        XCTAssertEqual(store.scriptInfo?.attachments.usedUrls, 2)
        XCTAssertEqual(store.scriptInfo?.attachments.totalUrls, 16)
        XCTAssertEqual(ScriptResourceBudget.formatMemoryBytes(131_072), "128 KB")
        XCTAssertEqual(ScriptResourceBudget.formatMemoryBytes(2_097_152), "2.0 MB")
    }
}
