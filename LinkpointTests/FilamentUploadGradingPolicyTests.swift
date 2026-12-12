// Mirror cycle 439 (STAGED behind s896) — tests for
// FilamentUploadGradingPolicy. Apple proof pending (no Xcode here).

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import XCTest

final class FilamentUploadGradingPolicyTests: XCTestCase {
    typealias P = FilamentUploadGradingPolicy

    func testCallSiteInventory() {
        XCTAssertEqual(P.callSites.count, 7)
        XCTAssertEqual(P.callSites.filter { $0.kind == .full2D }.count, 4)
        XCTAssertEqual(P.callSites.filter { $0.kind == .subRect2D }.count, 1)
        XCTAssertEqual(
            P.callSites.filter { $0.kind == .sliceOrCubeFace }.count, 2
        )
        XCTAssertEqual(P.UploadKind.allCases.count, 3)
    }

    func testToneMapperMapping() {
        XCTAssertEqual(P.toneMapper(for: .linear), "ToneMapper.Linear")
        XCTAssertEqual(P.toneMapper(for: .neutral), "ToneMapper.Linear")
        XCTAssertEqual(P.toneMapper(for: .aces), "ToneMapper.ACES")
        XCTAssertEqual(P.toneMapper(for: .filmic), "ToneMapper.Filmic")
    }

    func testOrdering() {
        XCTAssertTrue(P.isOrdered(P.replaceSteps, .assignNewToView,
                                  before: .destroyOldGrading))
        XCTAssertTrue(P.isOrdered(P.disableSteps, .clearViewGrading,
                                  before: .destroyOldGrading))
        XCTAssertTrue(P.isOrdered(P.destroySteps, .clearViewGrading,
                                  before: .destroyOldGrading))
        XCTAssertTrue(P.isOrdered(P.destroySteps, .destroyOldGrading,
                                  before: .destroyView))
    }

    func testGuardAcceptsCleanSources() {
        let sources = [
            P.seamFileName: "// filament-deprecation-suppress\n"
                + "PixelBufferDescriptor(buffer, format, type)",
            "WorldRenderer.swift": "ToneMapper.Linear .toneMapper(t)\n"
                + "func destroy() { view.colorGrading = nil; "
                + "destroyColorGrading(g); destroyView(v) }",
        ]
        XCTAssertEqual(P.validate(sources: sources,
                                  rendererFile: "WorldRenderer.swift"), [])
    }

    func testGuardRejectsLeaksAndDeprecatedAPIs() {
        let sources = [
            P.seamFileName: "PixelBufferDescriptor",
            "WorldRenderer.swift": ".toneMapping(x) setToneMapping(y) "
                + "PixelBufferDescriptor\nfunc destroy() { "
                + "destroyView(v); destroyColorGrading(g); "
                + "view.colorGrading = nil }",
        ]
        let issues = P.validate(sources: sources,
                                rendererFile: "WorldRenderer.swift")
        XCTAssertTrue(issues.contains(.pixelBufferDescriptorOutsideSeam))
        XCTAssertTrue(issues.contains(.seamSuppressionCountNotOne))
        XCTAssertTrue(issues.contains(.deprecatedToneMappingBuilder))
        XCTAssertTrue(issues.contains(.deprecatedSetToneMapping))
        XCTAssertTrue(issues.contains(.missingToneMapperLinear))
        XCTAssertTrue(issues.contains(.clearAfterDestroyGrading))
        XCTAssertTrue(issues.contains(.destroyGradingAfterDestroyView))
    }
}
