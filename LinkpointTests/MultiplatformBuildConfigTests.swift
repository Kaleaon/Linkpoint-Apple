import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Verifies multiplatform build configuration invariants across iOS, macOS, and visionOS:
/// per-SDK Info.plist metadata, WebRTC platform filters / search paths, and render engine
/// prim update notifications consumed by the visionOS RealityKit scene host.
final class MultiplatformBuildConfigTests: XCTestCase {
    private func repoRootURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // LinkpointTests
            .deletingLastPathComponent() // repo root
    }

    private func loadPlistDictionary(relativePath: String) throws -> [String: Any] {
        let url = repoRootURL().appendingPathComponent(relativePath)
        let data = try Data(contentsOf: url)
        let raw = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return try XCTUnwrap(raw as? [String: Any])
    }

    func testPerPlatformInfoPlistMetadata() throws {
        let iosPlist = try loadPlistDictionary(relativePath: "Linkpoint/Info.plist")
        XCTAssertEqual(iosPlist["LSRequiresIPhoneOS"] as? Bool, true)

        let macosPlist = try loadPlistDictionary(relativePath: "Linkpoint/Info-macOS.plist")
        XCTAssertNil(macosPlist["LSRequiresIPhoneOS"])
        XCTAssertEqual(
            macosPlist["LSApplicationCategoryType"] as? String,
            "public.app-category.social-networking"
        )
        XCTAssertEqual(macosPlist["NSHighResolutionCapable"] as? Bool, true)

        let visionPlist = try loadPlistDictionary(relativePath: "Linkpoint/Info-visionOS.plist")
        XCTAssertNil(visionPlist["LSRequiresIPhoneOS"])
        XCTAssertFalse((visionPlist["NSWorldSensingUsageDescription"] as? String ?? "").isEmpty)
        XCTAssertFalse((visionPlist["NSHandsTrackingUsageDescription"] as? String ?? "").isEmpty)
    }

    func testPbxprojWebRtcAndFilamentFiltersSearchPathsAndPerSdkInfoPlist() throws {
        let pbxprojURL = repoRootURL().appendingPathComponent("Linkpoint/Linkpoint.xcodeproj/project.pbxproj")
        let contents = try String(contentsOf: pbxprojURL, encoding: .utf8)

        XCTAssertTrue(contents.contains("WebRTC.xcframework in Frameworks */ = {isa = PBXBuildFile; fileRef = D113100000000001 /* WebRTC.xcframework */; platformFilters = (ios, macos, xros, ); };"))
        XCTAssertTrue(contents.contains("WebRTC.xcframework in Embed Frameworks */ = {isa = PBXBuildFile; fileRef = D113100000000001 /* WebRTC.xcframework */; platformFilters = (ios, macos, xros, ); settings ="))
        XCTAssertTrue(contents.contains("WebRTC.xcframework/macos-x86_64_arm64"))
        XCTAssertFalse(contents.contains("WebRTC.xcframework/macos-arm64"))
        XCTAssertTrue(contents.contains("WebRTC.xcframework/xros-arm64"))
        XCTAssertTrue(contents.contains("WebRTC.xcframework/xros-arm64-simulator"))

        XCTAssertTrue(contents.contains("Filament.xcframework in Frameworks */ = {isa = PBXBuildFile; fileRef = F18100000000000000000001 /* Filament.xcframework */; platformFilters = (ios, macos, ); };"))
        XCTAssertTrue(contents.contains("FilamentMetalBridge.mm in Sources */ = {isa = PBXBuildFile; fileRef = F18100000000000000000004 /* FilamentMetalBridge.mm */; platformFilters = (ios, macos, ); };"))
        XCTAssertTrue(contents.contains("Filament.xcframework/macos-arm64/Headers"))
        XCTAssertTrue(contents.contains("Filament.xcframework/macos-arm64"))

        XCTAssertTrue(contents.contains("\"INFOPLIST_FILE[sdk=macosx*]\" = \"Info-macOS.plist\";"))
        XCTAssertTrue(contents.contains("\"INFOPLIST_FILE[sdk=xros*]\" = \"Info-visionOS.plist\";"))
        XCTAssertTrue(contents.contains("\"INFOPLIST_FILE[sdk=xrsimulator*]\" = \"Info-visionOS.plist\";"))

        let filamentPlist = try loadPlistDictionary(relativePath: "Linkpoint/Frameworks/Filament.xcframework/Info.plist")
        let filamentLibs = try XCTUnwrap(filamentPlist["AvailableLibraries"] as? [[String: Any]])
        let filamentIds = Set(filamentLibs.compactMap { $0["LibraryIdentifier"] as? String })
        XCTAssertTrue(filamentIds.contains("ios-arm64"))
        XCTAssertTrue(filamentIds.contains("ios-arm64-simulator"))
        XCTAssertTrue(filamentIds.contains("macos-arm64"))

        let webrtcPlist = try loadPlistDictionary(relativePath: "Linkpoint/Frameworks/WebRTC.xcframework/Info.plist")
        let webrtcLibs = try XCTUnwrap(webrtcPlist["AvailableLibraries"] as? [[String: Any]])
        let webrtcIds = Set(webrtcLibs.compactMap { $0["LibraryIdentifier"] as? String })
        XCTAssertTrue(webrtcIds.contains("ios-arm64"))
        XCTAssertTrue(webrtcIds.contains("ios-x86_64_arm64-simulator"))
        XCTAssertTrue(webrtcIds.contains("macos-x86_64_arm64"))
        XCTAssertTrue(webrtcIds.contains("xros-arm64"))
        XCTAssertTrue(webrtcIds.contains("xros-arm64-simulator"))
    }

    func testBaseWorldRenderEngineNotifiesScenePrimUpdates() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        var receivedPrims: [WorldRenderPrim] = []
        engine.onScenePrimsUpdated = { prims in
            receivedPrims = prims
        }

        let prim = WorldRenderPrim(
            localId: 42,
            name: "Spatial Beacon",
            position: SIMD3<Float>(128, 128, 25),
            scale: SIMD3<Float>(1, 1, 2)
        )
        let snapshot = WorldLiveSceneSnapshot(
            isConnected: true,
            prims: [prim],
            wornHuds: [],
            terrainHeights: [],
            waterState: WorldWaterSurfaceState()
        )
        engine.syncLiveScene(snapshot)

        XCTAssertEqual(receivedPrims.count, 1)
        XCTAssertEqual(receivedPrims.first?.localId, 42)
        XCTAssertEqual(receivedPrims.first?.name, "Spatial Beacon")
    }

    func testFilamentXcframeworkContainsIosAndMacosSlices() throws {
        let infoPlist = try loadPlistDictionary(
            relativePath: "Linkpoint/Frameworks/Filament.xcframework/Info.plist"
        )
        let libraries = try XCTUnwrap(infoPlist["AvailableLibraries"] as? [[String: Any]])
        let identifiers = Set(libraries.compactMap { $0["LibraryIdentifier"] as? String })

        XCTAssertTrue(identifiers.contains("ios-arm64"))
        XCTAssertTrue(identifiers.contains("ios-arm64-simulator"))
        XCTAssertTrue(identifiers.contains("macos-arm64"))
    }

    func testPbxprojFilamentMacosPlatformFiltersAndSearchPaths() throws {
        let pbxprojURL = repoRootURL().appendingPathComponent("Linkpoint/Linkpoint.xcodeproj/project.pbxproj")
        let contents = try String(contentsOf: pbxprojURL, encoding: .utf8)

        XCTAssertTrue(contents.contains("Filament.xcframework in Frameworks */ = {isa = PBXBuildFile; fileRef = F18100000000000000000001 /* Filament.xcframework */; platformFilters = (ios, macos, ); };"))
        XCTAssertTrue(contents.contains("FilamentMetalBridge.mm in Sources */ = {isa = PBXBuildFile; fileRef = F18100000000000000000004 /* FilamentMetalBridge.mm */; platformFilters = (ios, macos, ); };"))
        XCTAssertTrue(contents.contains("\"HEADER_SEARCH_PATHS[sdk=macosx*]\""))
        XCTAssertTrue(contents.contains("Filament.xcframework/macos-arm64/Headers"))
        XCTAssertTrue(contents.contains("\"LIBRARY_SEARCH_PATHS[sdk=macosx*]\""))
        XCTAssertTrue(contents.contains("Filament.xcframework/macos-arm64"))
    }

    func testMacosWorldViewportAndVisionOsPbrSourceInvariants() throws {
        let viewportURL = repoRootURL().appendingPathComponent("Linkpoint/WorldViewportHostView.swift")
        let viewportSource = try String(contentsOf: viewportURL, encoding: .utf8)
        XCTAssertTrue(viewportSource.contains("#if os(iOS) || os(macOS)"))
        let toggleStart = try XCTUnwrap(
            viewportSource.range(of: "private var visionOsImmersiveToggleButton: some View")
        )
        let toggleTail = viewportSource[toggleStart.lowerBound...]
        let toggleEnd = try XCTUnwrap(toggleTail.range(of: "#endif"))
        let toggleBlock = String(toggleTail[..<toggleEnd.lowerBound])
        XCTAssertFalse(toggleBlock.contains("pick.label"))

        let appURL = repoRootURL().appendingPathComponent("Linkpoint/LinkpointApp.swift")
        let appSource = try String(contentsOf: appURL, encoding: .utf8)
        XCTAssertTrue(appSource.contains("PhysicallyBasedMaterial"))
        XCTAssertTrue(appSource.contains("WorldPrimGeometryBuilder"))
        XCTAssertFalse(appSource.contains("MeshResource.generateBox(size: 1.0)"))
    }
}
