import Foundation
import XCTest

/// Contract tests verifying parity between the vendored `screen-catalog.json`
/// catalog (mirrored from `linkpoint-design/docs/screen-catalog.json`) and
/// existing SwiftUI screen/overlay source files under `Linkpoint/`.
final class ScreenCatalogContractTests: XCTestCase {
    private struct ScreenCatalogContract: Decodable {
        struct CanonicalScreen: Decodable {
            let id: String
            let label: String
            let platforms: [String]
            let appleSource: String?
        }

        struct ExtendedScreen: Decodable {
            let id: String
            let platforms: [String]
            let appleSource: String
        }

        struct AppleUnmodeledScreen: Decodable {
            let id: String
            let platforms: [String]
            let appleSource: String
        }

        struct OverlayArchetype: Decodable {
            let id: String
        }

        struct AppleOverlay: Decodable {
            let id: String
            let appleSource: String
            let archetype: String
            let platforms: [String]
        }

        let schemaVersion: Int
        let screens: [CanonicalScreen]
        let extendedScreens: [ExtendedScreen]
        let overlayArchetypes: [OverlayArchetype]
        let appleUnmodeledScreens: [AppleUnmodeledScreen]?
        let appleOverlays: [AppleOverlay]?
    }

    private func loadBundledScreenCatalogData() throws -> Data {
        #if SWIFT_PACKAGE
            let bundle = Bundle.module
        #else
            let bundle = Bundle(for: Self.self)
        #endif
        if let url = bundle.url(
            forResource: "screen-catalog",
            withExtension: "json",
            subdirectory: "Resources"
        ) ?? bundle.url(
            forResource: "screen-catalog",
            withExtension: "json"
        ) {
            return try Data(contentsOf: url)
        }
        let fallbackURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Resources")
            .appendingPathComponent("screen-catalog.json")
        return try Data(contentsOf: fallbackURL)
    }

    private func linkpointSourceDirectory() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Linkpoint")
    }

    func testVendoredScreenCatalogMapsAllCanonicalAndAppleSourcesToExistingFiles() throws {
        let data = try loadBundledScreenCatalogData()
        let catalog = try JSONDecoder().decode(ScreenCatalogContract.self, from: data)

        XCTAssertEqual(catalog.schemaVersion, 1)
        XCTAssertEqual(catalog.screens.count, 23)

        let appleUnmodeled = try XCTUnwrap(catalog.appleUnmodeledScreens)
        let appleOverlays = try XCTUnwrap(catalog.appleOverlays)
        XCTAssertFalse(appleUnmodeled.isEmpty)
        XCTAssertFalse(appleOverlays.isEmpty)

        let archetypeIds = Set(catalog.overlayArchetypes.map(\.id))
        let sourceDir = linkpointSourceDirectory()
        let fm = FileManager.default

        for screen in catalog.screens where screen.platforms.contains("apple") {
            let source = try XCTUnwrap(
                screen.appleSource,
                "Canonical screen '\(screen.id)' tags apple but omits appleSource"
            )
            let path = sourceDir.appendingPathComponent(source).path
            XCTAssertTrue(
                fm.fileExists(atPath: path),
                "Canonical screen '\(screen.id)' references missing Apple source '\(source)'"
            )
        }

        for screen in catalog.extendedScreens where screen.platforms.contains("apple") {
            let path = sourceDir.appendingPathComponent(screen.appleSource).path
            XCTAssertTrue(
                fm.fileExists(atPath: path),
                "Extended screen '\(screen.id)' references missing Apple source '\(screen.appleSource)'"
            )
        }

        for screen in appleUnmodeled {
            XCTAssertTrue(screen.platforms.contains("apple"))
            let path = sourceDir.appendingPathComponent(screen.appleSource).path
            XCTAssertTrue(
                fm.fileExists(atPath: path),
                "Apple unmodeled screen '\(screen.id)' references missing Apple source '\(screen.appleSource)'"
            )
        }

        for overlay in appleOverlays {
            XCTAssertTrue(overlay.platforms.contains("apple"))
            XCTAssertTrue(
                archetypeIds.contains(overlay.archetype),
                "Apple overlay '\(overlay.id)' references unknown archetype '\(overlay.archetype)'"
            )
            let path = sourceDir.appendingPathComponent(overlay.appleSource).path
            XCTAssertTrue(
                fm.fileExists(atPath: path),
                "Apple overlay '\(overlay.id)' references missing Apple source '\(overlay.appleSource)'"
            )
        }
    }
}
