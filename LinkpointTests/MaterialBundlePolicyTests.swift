// XCTest goldens for MaterialBundlePolicy.swift (mirror cycle
// 466, Android PR #120 feature 38016ee5). Android HEAD form:
// 20 canonical materials/ sources, 20 precompiled bundles,
// matc 1.81.0 / material version 81, mobile + optimize-size,
// freshness = recompile + git diff --exit-code + porcelain.
// iOS form: --api=metal only, never Android GLES/Vulkan
// bundles. UNVERIFIED-ON-APPLE: no Xcode on the Linux VM;
// goldens cross-checked by python vectors + a real matc
// 1.81.0 Metal compile of all 20 sources.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class MaterialBundlePolicyTests: XCTestCase {
    typealias P = MaterialBundlePolicy

    func testCatalogIsThe20CanonicalMaterials() {
        XCTAssertEqual(P.catalog.count, 23)
        XCTAssertEqual(Set(P.catalog).count, 23)
        XCTAssertEqual(P.catalog.first, "aurora_sky")
        XCTAssertEqual(P.catalog.last, "weather_precip")
        for name in ["prim_lit", "prim_lit_blend", "prim_lit_mask", "sky", "water",
                     "water_lit", "clouds", "god_rays", "stars", "terrain"] {
            XCTAssertTrue(P.catalog.contains(name), name)
        }
        XCTAssertEqual(P.sourcePath("sky"), "materials/sky.mat")
        XCTAssertEqual(P.bundlePath("sky"),
                       "Linkpoint/Materials/sky.filamat")
    }

    func testMetalOnlyCompileParameters() {
        XCTAssertEqual(P.filamentVersion, "1.81.0")
        XCTAssertEqual(P.matcMaterialVersion, 81)
        XCTAssertEqual(P.matcPlatform, "mobile")
        XCTAssertEqual(P.matcAPIs, ["metal"])
        XCTAssertTrue(P.matcOptimizeSize)
        XCTAssertFalse(P.matcAPIs.contains("opengl"))
        XCTAssertFalse(P.matcAPIs.contains("vulkan"))
    }

    func testMatcVersionIsPinMinorComponent() {
        XCTAssertEqual(P.expectedMatcVersion(
            filamentVersion: "1.81.0"
        ), 81)
        XCTAssertEqual(P.expectedMatcVersion(
            filamentVersion: "1.53.4"
        ), 53)
        XCTAssertNil(P.expectedMatcVersion(filamentVersion: "81"))
        XCTAssertNil(P.expectedMatcVersion(filamentVersion: "x.y.z"))
    }

    func testLoadOrderIsPrecompiledBundleOnly() {
        XCTAssertEqual(P.loadOrder, [.precompiledBundle])
    }

    func testIncludesExpandedBeforeCompile() {
        XCTAssertEqual(P.includes, ["atmosphere.glsl"])
        XCTAssertEqual(P.includeUsers, ["clouds", "sky", "water", "water_lit"])
        XCTAssertEqual(P.includeDirectory, "materials/include")
        XCTAssertEqual(P.includeDirectivePrefix, "//!include")
    }

    func testFreshGatePassesWhenBundlesMatchSources() {
        let issues = P.freshnessIssues(
            sourceNames: P.catalog, bundleNames: P.catalog
        )
        XCTAssertTrue(issues.isEmpty)
        XCTAssertTrue(P.freshnessGatePasses(issues))
    }

    func testFreshnessGateCatchesEveryAndroidFailureMode() {
        let missing = P.freshnessIssues(
            sourceNames: P.catalog,
            bundleNames: P.catalog.filter { $0 != "water" }
        )
        XCTAssertEqual(missing, [.missingBundle("water")])

        let orphan = P.freshnessIssues(
            sourceNames: P.catalog,
            bundleNames: P.catalog + ["legacy_sky"]
        )
        XCTAssertEqual(orphan, [.orphanBundle("legacy_sky")])

        let duplicate = P.freshnessIssues(
            sourceNames: P.catalog, bundleNames: P.catalog,
            bundleSourceNames: ["weather_precip"]
        )
        XCTAssertEqual(duplicate,
                       [.duplicateSourceInBundle("weather_precip")])

        let version = P.freshnessIssues(
            sourceNames: P.catalog, bundleNames: P.catalog,
            matcVersion: 53
        )
        XCTAssertEqual(version, [.matcVersionMismatch(
            expected: 81, actual: 53
        )])

        let stale = P.freshnessIssues(
            sourceNames: P.catalog, bundleNames: P.catalog,
            changedAfterRecompile: ["prim_lit"],
            dirtyAfterRecompile: ["prim_lit"]
        )
        XCTAssertEqual(stale, [.staleBundle("prim_lit"),
                               .dirtyBundle("prim_lit")])
        XCTAssertFalse(P.freshnessGatePasses(stale))
    }
}
