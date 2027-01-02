import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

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

    private struct ReleaseManifestContract: Decodable {
        struct BundleEntry: Decodable {
            let file: String
            let schemaVersion: Int?
            let sha256: String
            let bytes: Int?
        }

        let schemaVersion: Int
        let sourceRepository: String?
        let sourceCommit: String
        let releaseTag: String?
        let bundles: [String: BundleEntry]
    }

    private func loadBundledResourceData(name: String, extension ext: String) throws -> Data {
        #if SWIFT_PACKAGE
            let bundle = Bundle.module
        #else
            let bundle = Bundle(for: Self.self)
        #endif
        if let url = bundle.url(
            forResource: name,
            withExtension: ext,
            subdirectory: "Resources"
        ) ?? bundle.url(
            forResource: name,
            withExtension: ext
        ) {
            return try Data(contentsOf: url)
        }
        let fallbackURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Resources")
            .appendingPathComponent("\(name).\(ext)")
        return try Data(contentsOf: fallbackURL)
    }

    private func loadBundledScreenCatalogData() throws -> Data {
        try loadBundledResourceData(name: "screen-catalog", extension: "json")
    }

    private func loadBundledReleaseManifestData() throws -> Data {
        try loadBundledResourceData(name: "release-manifest", extension: "json")
    }

    private static func sha256Hex(_ data: Data) -> String {
        AutoBugReporter.sha256Bytes(data)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private static func verifyBundleHash(
        data: Data,
        expectedSha256: String,
        expectedBytes: Int?
    ) -> Bool {
        if let expectedBytes, data.count != expectedBytes {
            return false
        }
        return sha256Hex(data) == expectedSha256.lowercased()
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

    func testVendoredScreenCatalogMatchesReleaseManifestHash() throws {
        let manifestData = try loadBundledReleaseManifestData()
        let manifest = try JSONDecoder().decode(ReleaseManifestContract.self, from: manifestData)

        XCTAssertEqual(manifest.schemaVersion, 1)
        XCTAssertEqual(
            manifest.sourceCommit.count,
            40,
            "release-manifest.json sourceCommit must be a 40-character hexadecimal SHA"
        )
        XCTAssertTrue(
            manifest.sourceCommit.allSatisfy(\.isHexDigit),
            "release-manifest.json sourceCommit must contain only hexadecimal characters"
        )

        let entry = try XCTUnwrap(
            manifest.bundles["screen-catalog.json"],
            "release-manifest.json must declare a 'screen-catalog.json' bundle entry"
        )
        XCTAssertEqual(entry.file, "screen-catalog.json")

        let catalogData = try loadBundledScreenCatalogData()
        if let expectedBytes = entry.bytes {
            XCTAssertEqual(
                catalogData.count,
                expectedBytes,
                "Vendored screen-catalog.json byte count does not match release-manifest.json"
            )
        }
        XCTAssertTrue(
            Self.verifyBundleHash(
                data: catalogData,
                expectedSha256: entry.sha256,
                expectedBytes: entry.bytes
            ),
            "Vendored screen-catalog.json SHA-256 (\(Self.sha256Hex(catalogData))) does not match release-manifest.json (\(entry.sha256))"
        )
    }

    func testReleaseManifestHashVerificationRejectsDivergedPayload() throws {
        let manifestData = try loadBundledReleaseManifestData()
        let manifest = try JSONDecoder().decode(ReleaseManifestContract.self, from: manifestData)
        let entry = try XCTUnwrap(manifest.bundles["screen-catalog.json"])

        var divergedData = try loadBundledScreenCatalogData()
        divergedData.append(contentsOf: "\n".utf8)

        XCTAssertFalse(
            Self.verifyBundleHash(
                data: divergedData,
                expectedSha256: entry.sha256,
                expectedBytes: entry.bytes
            ),
            "Diverged screen-catalog.json payload must fail release-manifest.json verification"
        )
        XCTAssertFalse(
            Self.verifyBundleHash(
                data: divergedData,
                expectedSha256: entry.sha256,
                expectedBytes: nil
            ),
            "Diverged screen-catalog.json payload must fail SHA-256 verification even without byte-length check"
        )
    }
}
