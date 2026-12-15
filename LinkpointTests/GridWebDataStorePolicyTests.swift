import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 596: per-grid WKWebView data-store isolation
/// (Android PR #848 translated to iOS WKWebsiteDataStore parameters).
final class GridWebDataStorePolicyTests: XCTestCase {
    private typealias Policy = GridWebDataStorePolicy

    func testSanitizeMirrorsGridCacheKey() {
        XCTAssertEqual(Policy.sanitize("agni"), "agni")
        XCTAssertEqual(Policy.sanitize(" ADITI "), "aditi")
        XCTAssertEqual(Policy.sanitize("osgrid"), "osgrid")
        XCTAssertEqual(Policy.sanitize("kitely"), "kitely")
        XCTAssertEqual(Policy.sanitize("mock"), "local")
        XCTAssertEqual(Policy.sanitize(""), "default")
        XCTAssertEqual(Policy.sanitize("  "), "default")
        XCTAssertEqual(Policy.sanitize("custom-alpha"), "custom-alpha")
        // Unsafe inputs are slug + SHA-256("key:<input>") prefix, the
        // same derivation as base GridCacheKey.sanitize.
        XCTAssertEqual(Policy.sanitize("../evil"), "evil-e1fbb9a23a920c6c")
        XCTAssertEqual(Policy.sanitize("custom grid!"), "custom_grid-ae29eda8a34cacb5")
        XCTAssertNotEqual(Policy.sanitize("../evil"), Policy.sanitize("../other"))
    }

    func testProfileNamingAndRecognition() {
        XCTAssertEqual(Policy.profileName(forGridKey: "agni"), "grid_agni")
        XCTAssertEqual(Policy.profileName(forGridKey: ""), "grid_default")
        XCTAssertTrue(Policy.isGridProfileName("grid_agni"))
        XCTAssertTrue(Policy.isGridProfileName("grid_custom-alpha"))
        XCTAssertFalse(Policy.isGridProfileName("grid_"))
        XCTAssertFalse(Policy.isGridProfileName("Default"))
        XCTAssertFalse(Policy.isGridProfileName("grid_../evil"))
        XCTAssertFalse(Policy.isGridProfileName("other_profile"))
    }

    func testStoreIdentifierDeterministicPerGrid() {
        XCTAssertEqual(Policy.storeIdentifier(forGridKey: "agni").uuidString,
                       "29D3C879-559F-58FF-803A-5DCD833DDF82")
        XCTAssertEqual(Policy.storeIdentifier(forGridKey: "agni"),
                       Policy.storeIdentifier(forGridKey: " AGNI "))
        XCTAssertNotEqual(Policy.storeIdentifier(forGridKey: "agni"),
                          Policy.storeIdentifier(forGridKey: "osgrid"))
        XCTAssertNotEqual(Policy.storeIdentifier(forGridKey: "custom-alpha"),
                          Policy.storeIdentifier(forGridKey: "custom-beta"))
    }

    func testModeSelectionNeverDefaultsToSharedStore() {
        XCTAssertEqual(Policy.mode(osMajorVersion: 17, identifiedStoreAvailable: true),
                       .identifiedPersistent)
        XCTAssertEqual(Policy.mode(osMajorVersion: 18, identifiedStoreAvailable: true),
                       .identifiedPersistent)
        XCTAssertEqual(Policy.mode(osMajorVersion: 16, identifiedStoreAvailable: true),
                       .ephemeralFallback)
        XCTAssertEqual(Policy.mode(osMajorVersion: 17, identifiedStoreAvailable: false),
                       .ephemeralFallback)
    }

    func testAttachBindsIdentifiedStoreAndPurgesLegacyOnce() {
        var registry = GridWebStoreRegistry(mode: .identifiedPersistent,
                                            initialGridKey: "agni")
        let first = registry.attach(viewID: "v1", gridKey: "agni")
        XCTAssertEqual(first, [
            .purgeLegacyDefaultStore(types: Policy.DataType.all),
            .bindIdentifiedStore(gridKey: "agni",
                                 identifier: Policy.storeIdentifier(forGridKey: "agni")),
        ])
        let second = registry.attach(viewID: "v2", gridKey: "osgrid")
        XCTAssertEqual(second, [
            .bindIdentifiedStore(gridKey: "osgrid",
                                 identifier: Policy.storeIdentifier(forGridKey: "osgrid")),
        ])
        XCTAssertEqual(registry.liveViewCount(forGridKey: "agni"), 1)
        XCTAssertEqual(registry.knownGridKeys, ["agni", "osgrid"])
    }

    func testEphemeralFallbackAndSensitivePurposesNeverUseGridStore() {
        var fallback = GridWebStoreRegistry(mode: .ephemeralFallback,
                                            legacyDefaultPurged: true)
        XCTAssertEqual(fallback.attach(viewID: "v1", gridKey: "agni"),
                       [.bindNonPersistent(gridKey: "agni")])
        var identified = GridWebStoreRegistry(mode: .identifiedPersistent,
                                              legacyDefaultPurged: true)
        XCTAssertEqual(identified.attach(viewID: "join", gridKey: "agni",
                                         purpose: .accountCreation),
                       [.bindNonPersistent(gridKey: "agni")])
        XCTAssertEqual(identified.attach(viewID: "tos", gridKey: "agni",
                                         purpose: .legalDocument),
                       [.bindNonPersistent(gridKey: "agni")])
        XCTAssertTrue(identified.knownGridKeys.isEmpty)
    }

    func testBindFailureFailsClosedToEphemeral() {
        var registry = GridWebStoreRegistry(mode: .identifiedPersistent,
                                            legacyDefaultPurged: true)
        _ = registry.attach(viewID: "v1", gridKey: "agni")
        XCTAssertEqual(registry.bindFailed(viewID: "v1"),
                       [.bindNonPersistent(gridKey: "agni")])
        XCTAssertEqual(registry.mode, .ephemeralFallback)
        XCTAssertEqual(registry.attach(viewID: "v2", gridKey: "osgrid"),
                       [.bindNonPersistent(gridKey: "osgrid")])
    }

    func testClearGridOnlyTouchesTargetAndDeletesWhenIdle() {
        var registry = GridWebStoreRegistry(mode: .identifiedPersistent,
                                            knownGridKeys: ["agni", "osgrid"],
                                            legacyDefaultPurged: true)
        let actions = registry.clearGrid("agni")
        XCTAssertEqual(actions, [
            .clearData(gridKey: "agni", types: Policy.DataType.all),
            .deleteStore(gridKey: "agni",
                         identifier: Policy.storeIdentifier(forGridKey: "agni")),
        ])
        XCTAssertEqual(registry.knownGridKeys, ["osgrid"])
    }

    func testDeleteDefersWhileViewLiveAndCompletesOnLastDetach() {
        var registry = GridWebStoreRegistry(mode: .identifiedPersistent,
                                            legacyDefaultPurged: true)
        _ = registry.attach(viewID: "v1", gridKey: "agni")
        _ = registry.attach(viewID: "v2", gridKey: "agni")
        XCTAssertEqual(registry.deleteGrid("agni"), [
            .clearData(gridKey: "agni", types: Policy.DataType.all),
            .deferDelete(gridKey: "agni"),
        ])
        XCTAssertTrue(registry.isPendingDeletion("agni"))
        XCTAssertEqual(registry.detach(viewID: "v1"), [])
        XCTAssertEqual(registry.detach(viewID: "v2"), [
            .deleteStore(gridKey: "agni",
                         identifier: Policy.storeIdentifier(forGridKey: "agni")),
        ])
        XCTAssertFalse(registry.isPendingDeletion("agni"))
        XCTAssertTrue(registry.knownGridKeys.isEmpty)
    }

    func testReattachCancelsPendingDeleteAndMovesViewBetweenGrids() {
        var registry = GridWebStoreRegistry(mode: .identifiedPersistent,
                                            legacyDefaultPurged: true)
        _ = registry.attach(viewID: "v1", gridKey: "agni")
        _ = registry.deleteGrid("agni")
        XCTAssertTrue(registry.isPendingDeletion("agni"))
        _ = registry.attach(viewID: "v2", gridKey: "agni")
        XCTAssertFalse(registry.isPendingDeletion("agni"))
        // Moving v1 to another grid detaches it from agni first; it is
        // never tracked under two grids at once.
        _ = registry.attach(viewID: "v1", gridKey: "osgrid")
        XCTAssertEqual(registry.liveViewCount(forGridKey: "agni"), 1)
        XCTAssertEqual(registry.liveViewCount(forGridKey: "osgrid"), 1)
    }

    func testGridSwitchPreservesStoresInBothModes() {
        var identified = GridWebStoreRegistry(mode: .identifiedPersistent,
                                              initialGridKey: "agni",
                                              legacyDefaultPurged: true)
        XCTAssertEqual(identified.gridSwitched(to: "osgrid"), [])
        XCTAssertEqual(identified.gridSwitched(to: "osgrid"), [])
        var ephemeral = GridWebStoreRegistry(mode: .ephemeralFallback,
                                             initialGridKey: "agni",
                                             legacyDefaultPurged: true)
        XCTAssertEqual(ephemeral.gridSwitched(to: "osgrid"), [])
        // The legacy purge fires exactly once, on the first switch.
        var legacy = GridWebStoreRegistry(mode: .ephemeralFallback,
                                          initialGridKey: "agni")
        XCTAssertEqual(legacy.gridSwitched(to: "agni"), [])
        XCTAssertEqual(legacy.gridSwitched(to: "osgrid"),
                       [.purgeLegacyDefaultStore(types: Policy.DataType.all)])
        XCTAssertEqual(legacy.gridSwitched(to: "agni"), [])
    }

    func testClearAllDefersLiveGridsAndPurgesLegacy() {
        var registry = GridWebStoreRegistry(mode: .identifiedPersistent,
                                            knownGridKeys: ["agni", "osgrid"],
                                            legacyDefaultPurged: true)
        _ = registry.attach(viewID: "v1", gridKey: "osgrid")
        let actions = registry.clearAllGrids()
        XCTAssertTrue(actions.contains(.deleteStore(
            gridKey: "agni", identifier: Policy.storeIdentifier(forGridKey: "agni")
        )))
        XCTAssertTrue(actions.contains(.deferDelete(gridKey: "osgrid")))
        XCTAssertEqual(actions.last,
                       .purgeLegacyDefaultStore(types: Policy.DataType.all))
    }

    func testReconcileOrphansNeverDeletesForeignOrLiveStores() {
        var registry = GridWebStoreRegistry(mode: .identifiedPersistent,
                                            knownGridKeys: ["agni", "osgrid"],
                                            legacyDefaultPurged: true)
        _ = registry.attach(viewID: "v1", gridKey: "osgrid")
        _ = registry.deleteGrid("agni")
        _ = registry.deleteGrid("osgrid")
        let foreign = UUID()
        let actions = registry.reconcileOrphans(discoveredIdentifiers: [
            Policy.storeIdentifier(forGridKey: "agni"),
            Policy.storeIdentifier(forGridKey: "osgrid"),
            foreign,
        ])
        XCTAssertEqual(actions, [.deleteStore(
            gridKey: "agni", identifier: Policy.storeIdentifier(forGridKey: "agni")
        )])
    }

    func testLifecycleActionsAreScopedToLiveGrids() {
        var registry = GridWebStoreRegistry(mode: .identifiedPersistent,
                                            legacyDefaultPurged: true)
        _ = registry.attach(viewID: "v1", gridKey: "osgrid")
        _ = registry.attach(viewID: "v2", gridKey: "agni")
        XCTAssertEqual(registry.sceneDidEnterBackground(),
                       [.flushCookies(gridKey: "agni"), .flushCookies(gridKey: "osgrid")])
        XCTAssertEqual(registry.memoryWarning(),
                       [.dropMemoryCache(gridKey: "agni"), .dropMemoryCache(gridKey: "osgrid")])
    }

    func testRegistryBoundsFailClosed() {
        var registry = GridWebStoreRegistry(mode: .ephemeralFallback,
                                            legacyDefaultPurged: true)
        for i in 0 ..< Policy.maxTrackedViews {
            _ = registry.attach(viewID: "v\(i)", gridKey: "agni")
        }
        XCTAssertEqual(registry.attach(viewID: "overflow", gridKey: "agni"),
                       [.rejectAttach(viewID: "overflow", reason: "view-registry-full")])
    }
}
