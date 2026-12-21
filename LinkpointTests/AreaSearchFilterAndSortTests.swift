// AreaSearchFilterAndSortTests.swift — Pure-Swift XCTest suite for Area Search
// permission mask filtering, price bounds, custom distance bounds, sorting
// (Distance, Name, Price, Owner), and capability-gated row action availability.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AreaSearchFilterAndSortTests: XCTestCase {
    // MARK: - Permission Mask Filtering

    func testPermissionMaskFilteringAcrossOwnerBaseAndEveryoneMasks() {
        let copyOnlyMeta = WorldObjectMetadata(
            localId: 1,
            name: "Copy Lamp",
            ownerMask: AreaSearchPermissionFilter.permCopy
        )
        let modTransMeta = WorldObjectMetadata(
            localId: 2,
            name: "ModTrans Chair",
            baseMask: AreaSearchPermissionFilter.permModify | AreaSearchPermissionFilter.permTransfer
        )
        let everyoneCopyMeta = WorldObjectMetadata(
            localId: 3,
            name: "Freebie Box",
            ownerMask: AreaSearchPermissionFilter.permModify,
            everyoneMask: AreaSearchPermissionFilter.permCopy
        )

        let copyFilter = AreaSearchPermissionFilter(requireCopy: true)
        XCTAssertTrue(AreaSearchFilter.matches(
            query: "",
            permissions: copyFilter,
            localId: 1,
            fullId: nil,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: copyOnlyMeta
        ))
        XCTAssertFalse(AreaSearchFilter.matches(
            query: "",
            permissions: copyFilter,
            localId: 2,
            fullId: nil,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: modTransMeta
        ))
        // Everyone copy mask satisfies Copy requirement even when ownerMask only has Modify.
        XCTAssertTrue(AreaSearchFilter.matches(
            query: "",
            permissions: AreaSearchPermissionFilter(requireCopy: true, requireModify: true),
            localId: 3,
            fullId: nil,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: everyoneCopyMeta
        ))
        // Base mask fallback when ownerMask == 0.
        XCTAssertTrue(AreaSearchFilter.matches(
            query: "",
            permissions: AreaSearchPermissionFilter(requireModify: true, requireTransfer: true),
            localId: 2,
            fullId: nil,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: modTransMeta
        ))
        // Nil metadata fails closed when any permission is required.
        XCTAssertFalse(AreaSearchFilter.matches(
            query: "",
            permissions: copyFilter,
            localId: 4,
            fullId: nil,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: nil
        ))
    }

    // MARK: - Price Bounds Filtering

    func testMinAndMaxPriceBoundsFiltering() {
        let cheapItem = WorldObjectMetadata(localId: 10, name: "Cheap Hat", saleType: 2, salePrice: 50)
        let midItem = WorldObjectMetadata(localId: 11, name: "Mid Jacket", saleType: 2, salePrice: 250)
        let priceyItem = WorldObjectMetadata(localId: 12, name: "Luxury Car", saleType: 1, salePrice: 1500)
        let notForSale = WorldObjectMetadata(localId: 13, name: "Decor", saleType: 0, salePrice: 0)

        XCTAssertTrue(AreaSearchFilter.matches(
            query: "",
            minPrice: 100,
            maxPrice: 500,
            localId: 11,
            fullId: nil,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: midItem
        ))
        XCTAssertFalse(AreaSearchFilter.matches(
            query: "",
            minPrice: 100,
            maxPrice: 500,
            localId: 10,
            fullId: nil,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: cheapItem
        ))
        XCTAssertFalse(AreaSearchFilter.matches(
            query: "",
            minPrice: 100,
            maxPrice: 500,
            localId: 12,
            fullId: nil,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: priceyItem
        ))
        // Non-for-sale items are excluded whenever price bounds are active.
        XCTAssertFalse(AreaSearchFilter.matches(
            query: "",
            maxPrice: 100,
            localId: 13,
            fullId: nil,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: notForSale
        ))
        // Inverted bounds (min > max) match nothing.
        XCTAssertFalse(AreaSearchFilter.matches(
            query: "",
            minPrice: 500,
            maxPrice: 100,
            localId: 11,
            fullId: nil,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: midItem
        ))
    }

    // MARK: - Custom Distance Bounds

    func testCustomDistanceBoundsCombinedWithRangePresets() {
        let bounds = AreaSearchDistanceBounds(minMetres: 10, maxMetres: 100)
        XCTAssertFalse(AreaSearchRangeModel.matchesDistance(9.9, filter: .region, customBounds: bounds))
        XCTAssertTrue(AreaSearchRangeModel.matchesDistance(10.0, filter: .region, customBounds: bounds))
        XCTAssertTrue(AreaSearchRangeModel.matchesDistance(100.0, filter: .region, customBounds: bounds))
        XCTAssertFalse(AreaSearchRangeModel.matchesDistance(100.1, filter: .region, customBounds: bounds))
        XCTAssertFalse(AreaSearchRangeModel.matchesDistance(nil, filter: .region, customBounds: bounds))

        // Preset cap (256 m) still applies even if custom max is higher.
        let wideBounds = AreaSearchDistanceBounds(minMetres: 10, maxMetres: 400)
        XCTAssertFalse(AreaSearchRangeModel.matchesDistance(300, filter: .m256, customBounds: wideBounds))
        XCTAssertTrue(AreaSearchRangeModel.matchesDistance(300, filter: .m512, customBounds: wideBounds))
    }

    // MARK: - Sorting (Distance, Name, Price, Owner)

    func testSortByDistanceNamePriceAndOwner() {
        let entries: [AreaSearchSortEntry<Int>] = [
            AreaSearchSortEntry(payload: 1, localId: 1, displayName: "Zebra Lamp", distanceMetres: 40, isForSale: true, salePrice: 300, ownerName: "Charlie"),
            AreaSearchSortEntry(payload: 2, localId: 2, displayName: "Alpha Chair", distanceMetres: nil, isForSale: false, salePrice: 0, ownerName: "Alice"),
            AreaSearchSortEntry(payload: 3, localId: 3, displayName: "Beta Table", distanceMetres: 15, isForSale: true, salePrice: 50, ownerName: nil),
            AreaSearchSortEntry(payload: 4, localId: 4, displayName: "Gamma Sofa", distanceMetres: 80, isForSale: true, salePrice: 120, ownerName: "Bob"),
        ]

        XCTAssertEqual(AreaSearchFilter.sort(entries, by: .distance).map(\.payload), [3, 1, 4, 2])
        XCTAssertEqual(AreaSearchFilter.sort(entries, by: .name).map(\.payload), [2, 3, 4, 1])
        XCTAssertEqual(AreaSearchFilter.sort(entries, by: .price).map(\.payload), [3, 4, 1, 2])
        XCTAssertEqual(AreaSearchFilter.sort(entries, by: .owner).map(\.payload), [2, 4, 1, 3])
    }

    // MARK: - Row Action Capability Gating

    func testRowActionAvailabilityGatingAndDisabledReasons() {
        let full = AreaSearchRowActionAvailability(
            isConnected: true,
            isAvatar: false,
            isForSale: true,
            canBuyCapability: true,
            canTakeCapability: true,
            canTakeCopyCapability: true,
            canDeleteCapability: true
        )
        XCTAssertTrue(full.hasMenu)
        for action in AreaSearchRowActionKind.allCases {
            XCTAssertTrue(full.isEnabled(action))
            XCTAssertNil(full.disabledReason(for: action))
        }

        let limited = AreaSearchRowActionAvailability(
            isConnected: true,
            isAvatar: false,
            isForSale: false,
            canBuyCapability: false,
            canTakeCapability: false,
            canTakeCopyCapability: false,
            canDeleteCapability: false
        )
        XCTAssertTrue(limited.hasMenu)
        XCTAssertTrue(limited.isEnabled(.touch))
        XCTAssertTrue(limited.isEnabled(.derender))
        XCTAssertTrue(limited.isEnabled(.derenderBlacklist))
        XCTAssertFalse(limited.isEnabled(.buy))
        XCTAssertEqual(limited.disabledReason(for: .buy), "This object is not for sale.")
        XCTAssertFalse(limited.isEnabled(.take))
        XCTAssertNotNil(limited.disabledReason(for: .take))
        XCTAssertFalse(limited.isEnabled(.takeCopy))
        XCTAssertNotNil(limited.disabledReason(for: .takeCopy))
        XCTAssertFalse(limited.isEnabled(.delete))
        XCTAssertNotNil(limited.disabledReason(for: .delete))

        let otherAvatarRow = AreaSearchRowActionAvailability(
            isConnected: true,
            isAvatar: true,
            isLocalAvatar: false,
            isForSale: false,
            canBuyCapability: true,
            canTakeCapability: true,
            canTakeCopyCapability: true,
            canDeleteCapability: true
        )
        XCTAssertTrue(otherAvatarRow.hasMenu)
        XCTAssertTrue(otherAvatarRow.isEnabled(.derender))
        XCTAssertTrue(otherAvatarRow.isEnabled(.derenderBlacklist))
        XCTAssertFalse(otherAvatarRow.isEnabled(.touch))
        XCTAssertFalse(otherAvatarRow.isEnabled(.buy))
        XCTAssertFalse(otherAvatarRow.isEnabled(.take))
        XCTAssertFalse(otherAvatarRow.isEnabled(.takeCopy))
        XCTAssertFalse(otherAvatarRow.isEnabled(.delete))

        let localAvatarRow = AreaSearchRowActionAvailability(
            isConnected: true,
            isAvatar: true,
            isLocalAvatar: true,
            isForSale: false,
            canBuyCapability: true,
            canTakeCapability: true,
            canTakeCopyCapability: true,
            canDeleteCapability: true
        )
        XCTAssertFalse(localAvatarRow.hasMenu)
        for action in AreaSearchRowActionKind.allCases {
            XCTAssertFalse(localAvatarRow.isEnabled(action))
            XCTAssertNotNil(localAvatarRow.disabledReason(for: action))
        }

        let disconnectedObject = AreaSearchRowActionAvailability(
            isConnected: false,
            isAvatar: false,
            isForSale: true,
            canBuyCapability: true,
            canTakeCapability: true,
            canTakeCopyCapability: true,
            canDeleteCapability: true
        )
        for action in AreaSearchRowActionKind.allCases {
            XCTAssertFalse(disconnectedObject.isEnabled(action))
            XCTAssertNotNil(disconnectedObject.disabledReason(for: action))
        }

        let disconnectedAvatar = AreaSearchRowActionAvailability(
            isConnected: false,
            isAvatar: true,
            isLocalAvatar: false,
            isForSale: false,
            canBuyCapability: false,
            canTakeCapability: false,
            canTakeCopyCapability: false,
            canDeleteCapability: false
        )
        XCTAssertFalse(disconnectedAvatar.isEnabled(.derender))
        XCTAssertFalse(disconnectedAvatar.isEnabled(.derenderBlacklist))
        XCTAssertFalse(AreaSearchRowActionAvailability.none.hasMenu)
    }
}
