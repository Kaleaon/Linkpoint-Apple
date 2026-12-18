import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class MarketplacePolicyTests: XCTestCase {
    typealias P = MarketplacePolicy

    func testValidatedURLAcceptsHTTPSAndRejectsUnsafeInputs() {
        XCTAssertEqual(
            P.validatedURL(raw: "https://marketplace.secondlife.com/")?.absoluteString,
            "https://marketplace.secondlife.com/"
        )
        XCTAssertEqual(
            P.validatedURL(raw: "  https://market.example.org/store  ")?.absoluteString,
            "https://market.example.org/store"
        )
        for unsafe in [
            nil,
            "",
            "   ",
            "http://marketplace.secondlife.com/",
            "marketplace.secondlife.com",
            "https://",
            "https://user:pass@marketplace.secondlife.com/",
            "https://user@marketplace.secondlife.com/",
            "javascript:alert(1)",
            "https://market.example.org/my store",
        ] {
            XCTAssertNil(P.validatedURL(raw: unsafe), "Expected nil for \(unsafe ?? "nil")")
        }
    }

    func testResolvedMarketplaceURLMapsAgniAndAditi() {
        XCTAssertEqual(
            P.resolvedMarketplaceURL(gridKey: "agni")?.absoluteString,
            "https://marketplace.secondlife.com/"
        )
        XCTAssertEqual(
            P.resolvedMarketplaceURL(gridKey: "ADITI")?.absoluteString,
            "https://marketplace.secondlife.com/"
        )
        XCTAssertEqual(
            P.resolvedMarketplaceURL(gridKey: " agni ")?.absoluteString,
            "https://marketplace.secondlife.com/"
        )
    }

    func testResolvedMarketplaceURLNeverFallsBackToSecondLifeOnCustomOrOpenSimGrids() {
        for gridKey in [nil, "", "osgrid", "kitely", "custom:abc", "local-test"] {
            XCTAssertNil(
                P.resolvedMarketplaceURL(gridKey: gridKey),
                "Custom/OpenSim grid \(gridKey ?? "nil") must not fall back to secondlife.com"
            )
            XCTAssertNil(
                P.resolvedMarketplaceURL(
                    gridKey: gridKey,
                    configuredRawURL: "http://insecure.opensim.example/market"
                ),
                "Invalid HTTP URL must be rejected without falling back"
            )
        }
    }

    func testResolvedMarketplaceURLAcceptsValidCustomGridHTTPSURL() {
        let customURL = "https://market.mygrid.example/items"
        XCTAssertEqual(
            P.resolvedMarketplaceURL(
                gridKey: "custom:mygrid",
                configuredRawURL: customURL
            )?.absoluteString,
            customURL
        )
    }

    func testSingleFlightLaunchDecision() {
        let offer = P.offer(gridKey: "agni", placement: .balanceSheet)
        XCTAssertNotNil(offer)
        XCTAssertEqual(
            P.launchDecision(offer: offer, sheetPresented: false),
            .present(URL(string: "https://marketplace.secondlife.com/")!)
        )
        XCTAssertEqual(
            P.launchDecision(offer: offer, sheetPresented: true),
            .ignoreDuplicateTap
        )
        XCTAssertEqual(
            P.launchDecision(offer: nil, sheetPresented: false),
            .unavailable
        )
    }

    func testPlacementsHaveDistinctIdentifiersAnd44PtTouchTargets() {
        let placements: [MarketplacePlacement] = [
            .inventoryReceivedHeader,
            .inventoryReceivedEmptyState,
            .balanceSheet,
            .moreHub,
        ]
        let offers = placements.compactMap { P.offer(gridKey: "agni", placement: $0) }
        XCTAssertEqual(offers.count, placements.count)
        XCTAssertEqual(Set(offers.map(\.accessibilityIdentifier)).count, placements.count)
        for offer in offers {
            XCTAssertGreaterThanOrEqual(offer.minTouchHeight, 44)
            XCTAssertFalse(offer.label.isEmpty)
            XCTAssertFalse(offer.accessibilityHint.isEmpty)
        }
    }

    func testReturnPlanRefreshesBalanceAndReceivedItems() {
        XCTAssertTrue(P.returnPlan.refreshBalance)
        XCTAssertTrue(P.returnPlan.refreshReceivedItems)
    }

    func testCustomGridRecordPersistsOptionalMarketplaceURL() {
        let suiteName = "MarketplacePolicyTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let withMarket = CustomGridStore.add(
            label: "OpenSim Market Grid",
            loginUrl: "https://grid.example.org/login",
            marketplaceUrl: "  https://market.example.org/shop  ",
            to: defaults
        )
        XCTAssertNotNil(withMarket)
        if let key = withMarket?.key {
            XCTAssertEqual(
                CustomGridStore.marketplaceURL(forGridKey: key, in: defaults),
                "https://market.example.org/shop"
            )
        }

        let withoutMarket = CustomGridStore.add(
            label: "Plain OpenSim Grid",
            loginUrl: "https://plain.example.org/login",
            to: defaults
        )
        XCTAssertNotNil(withoutMarket)
        if let key = withoutMarket?.key {
            XCTAssertNil(CustomGridStore.marketplaceURL(forGridKey: key, in: defaults))
        }

        XCTAssertEqual(
            CustomGridStore.marketplaceURL(forGridKey: "agni", in: defaults),
            "https://marketplace.secondlife.com/"
        )
        XCTAssertEqual(
            CustomGridStore.marketplaceURL(forGridKey: "aditi", in: defaults),
            "https://marketplace.secondlife.com/"
        )
        XCTAssertNil(CustomGridStore.marketplaceURL(forGridKey: "osgrid", in: defaults))
    }
}
