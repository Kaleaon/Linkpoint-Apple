import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Contract tests verifying parity between the vendored `icon-registry.v1.json`
/// catalog (mirrored from `linkpoint-design/docs/icon-registry.v1.json`) and
/// Apple's typed `CanonicalIcon`, `DesignPackTab`, and `MoreScreen` symbols.
final class IconRegistryContractTests: XCTestCase {
    private struct IconRegistryContract: Decodable {
        struct Metadata: Decodable {
            struct Source: Decodable {
                let webIconComponent: String
                let androidDrawablesDir: String
                let appleIconRegistry: String?
            }

            let id: String
            let version: String
            let source: Source
        }

        struct AppleSfSymbol: Decodable {
            let name: String
            let minIosVersion: String
            let renderingMode: String
            let mirrorsInRtl: Bool
        }

        struct IconEntry: Decodable {
            let key: String
            let lucide: String
            let appleSfSymbol: AppleSfSymbol
        }

        let schemaVersion: Int
        let metadata: Metadata
        let icons: [IconEntry]
    }

    private func loadBundledIconRegistryData() throws -> Data {
        #if SWIFT_PACKAGE
            let bundle = Bundle.module
        #else
            let bundle = Bundle(for: Self.self)
        #endif
        if let url = bundle.url(
            forResource: "icon-registry.v1",
            withExtension: "json",
            subdirectory: "Resources"
        ) ?? bundle.url(
            forResource: "icon-registry.v1",
            withExtension: "json"
        ) {
            return try Data(contentsOf: url)
        }
        let fallbackURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Resources")
            .appendingPathComponent("icon-registry.v1.json")
        return try Data(contentsOf: fallbackURL)
    }

    func testVendoredIconRegistryHasValidAppleSfSymbolMappings() throws {
        let data = try loadBundledIconRegistryData()
        let registry = try JSONDecoder().decode(IconRegistryContract.self, from: data)

        XCTAssertEqual(registry.schemaVersion, 1)
        let expectedRegistryPath = ["Linkpoint/CanonicalIcon", "swift"].joined(separator: ".")
        XCTAssertEqual(registry.metadata.source.appleIconRegistry, expectedRegistryPath)
        XCTAssertGreaterThanOrEqual(registry.icons.count, 163)

        let validModes: Set<String> = ["monochrome", "hierarchical", "palette", "multicolor"]
        for entry in registry.icons {
            XCTAssertFalse(entry.appleSfSymbol.name.isEmpty, "Empty SF Symbol for \(entry.key)")
            XCTAssertTrue(
                validModes.contains(entry.appleSfSymbol.renderingMode),
                "Invalid renderingMode '\(entry.appleSfSymbol.renderingMode)' for \(entry.key)"
            )
            XCTAssertFalse(entry.appleSfSymbol.minIosVersion.isEmpty, "Empty minIosVersion for \(entry.key)")
        }
    }

    func testCanonicalIconCasesMatchVendoredRegistrySymbols() throws {
        let data = try loadBundledIconRegistryData()
        let registry = try JSONDecoder().decode(IconRegistryContract.self, from: data)
        let byKey = Dictionary(uniqueKeysWithValues: registry.icons.map { ($0.key, $0.appleSfSymbol) })

        for icon in CanonicalIcon.allCases {
            let entry = try XCTUnwrap(
                byKey[icon.semanticKey],
                "CanonicalIcon.\(icon) semantic key '\(icon.semanticKey)' missing from icon-registry.v1.json"
            )
            XCTAssertEqual(
                icon.sfSymbolName,
                entry.name,
                "CanonicalIcon.\(icon) sfSymbolName '\(icon.sfSymbolName)' drifts from registry '\(entry.name)'"
            )
        }

        for tab in DesignPackTab.allCases {
            XCTAssertEqual(tab.systemImage, tab.canonicalIcon.sfSymbolName)
            XCTAssertNotNil(byKey[tab.canonicalIcon.semanticKey])
        }

        for screen in MoreScreen.allCases {
            XCTAssertEqual(screen.sfSymbol, screen.canonicalIcon.sfSymbolName)
            XCTAssertNotNil(byKey[screen.canonicalIcon.semanticKey])
        }
    }
}
