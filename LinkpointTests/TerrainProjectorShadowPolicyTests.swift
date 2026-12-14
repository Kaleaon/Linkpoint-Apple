// Mirror cycle 576 — XCTest vectors for
// TerrainProjectorShadowPolicy (Android PR #582 terrain projector
// shadow-map uniforms, iOS translation).
// UNVERIFIED-ON-APPLE until Xcode/Appetize runs them.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class TerrainProjectorShadowPolicyTests: XCTestCase {
    private typealias Policy = TerrainProjectorShadowPolicy

    private var allDeclared: Set<String> { Set(Policy.allParameters) }

    func testParameterNames() {
        XCTAssertEqual(Policy.paramUseShadowMap, "uUseProjShadowMap")
        XCTAssertEqual(Policy.paramLightSpaceMatrix, "uProjLightSpaceMatrix")
        XCTAssertEqual(Policy.paramShadowMap, "uProjShadowMap")
        XCTAssertEqual(Policy.paramShadowFallback, "uProjShadow")
        XCTAssertEqual(Policy.shadowMapSize, 512)
    }

    func testUndeclaredUniformsAreNeverWritten() {
        // Stale .filamat declaring only the fallback float: the
        // Android #580 crash shape. Only uProjShadow is written.
        let plan = Policy.plan(Policy.Inputs(
            declaredParameters: [Policy.paramShadowFallback],
            shadowTextureAvailable: true,
            lightSpaceMatrix: Policy.identityMatrix
        ))
        XCTAssertFalse(plan.shadowMapEnabled)
        XCTAssertEqual(
            plan.disableReason,
            .partialDeclaration(missing: Policy.shadowMapParameters)
        )
        XCTAssertEqual(
            plan.bindings,
            [.float(name: Policy.paramShadowFallback, value: 1)]
        )
        XCTAssertEqual(plan.skippedUndeclared, Policy.shadowMapParameters)
    }

    func testNothingDeclaredWritesNothing() {
        let plan = Policy.plan(Policy.Inputs(
            declaredParameters: [],
            shadowTextureAvailable: true,
            lightSpaceMatrix: Policy.identityMatrix
        ))
        XCTAssertTrue(plan.bindings.isEmpty)
        XCTAssertEqual(plan.skippedUndeclared, Policy.allParameters)
    }

    func testEnabledBindsShadowMapAndMatrix() {
        var matrix = Policy.identityMatrix
        matrix[12] = 4
        let plan = Policy.plan(Policy.Inputs(
            declaredParameters: allDeclared,
            shadowTextureAvailable: true,
            lightSpaceMatrix: matrix
        ))
        XCTAssertTrue(plan.shadowMapEnabled)
        XCTAssertNil(plan.disableReason)
        XCTAssertEqual(plan.bindings, [
            .float(name: Policy.paramUseShadowMap, value: 1),
            .matrix(name: Policy.paramLightSpaceMatrix, values: matrix),
            .texture(name: Policy.paramShadowMap, role: .shadowMap),
            .float(name: Policy.paramShadowFallback, value: 1),
        ])
    }

    func testDisabledBindsFallbackAndResetsMatrix() {
        let plan = Policy.registrationPlan(declaredParameters: allDeclared)
        XCTAssertFalse(plan.shadowMapEnabled)
        XCTAssertEqual(plan.disableReason, .missingShadowTexture)
        XCTAssertEqual(plan.bindings, [
            .float(name: Policy.paramUseShadowMap, value: 0),
            .matrix(
                name: Policy.paramLightSpaceMatrix,
                values: Policy.identityMatrix
            ),
            .texture(name: Policy.paramShadowMap, role: .fallbackWhite),
            .float(name: Policy.paramShadowFallback, value: 1),
        ])
    }

    func testMatrixMustBeExactlySixteenFinite() {
        XCTAssertTrue(Policy.isValidLightSpaceMatrix(Policy.identityMatrix))
        XCTAssertFalse(Policy.isValidLightSpaceMatrix(nil))
        XCTAssertFalse(Policy.isValidLightSpaceMatrix(
            Array(Policy.identityMatrix.dropLast())
        ))
        XCTAssertFalse(Policy.isValidLightSpaceMatrix(
            Policy.identityMatrix + [0]
        ))
        var nan = Policy.identityMatrix
        nan[0] = .nan
        XCTAssertFalse(Policy.isValidLightSpaceMatrix(nan))
        var inf = Policy.identityMatrix
        inf[5] = .infinity
        XCTAssertFalse(Policy.isValidLightSpaceMatrix(inf))

        let plan = Policy.plan(Policy.Inputs(
            declaredParameters: allDeclared,
            shadowTextureAvailable: true,
            lightSpaceMatrix: nan
        ))
        XCTAssertEqual(plan.disableReason, .invalidLightSpaceMatrix)
        XCTAssertFalse(plan.shadowMapEnabled)
    }

    func testSceneInactiveDefersWholeBind() {
        let plan = Policy.plan(Policy.Inputs(
            declaredParameters: allDeclared,
            shadowTextureAvailable: true,
            lightSpaceMatrix: Policy.identityMatrix,
            sceneActive: false
        ))
        XCTAssertTrue(plan.bindings.isEmpty)
        XCTAssertEqual(plan.disableReason, .sceneInactive)
    }

    func testLowPowerAndThermalDisableShadowMap() {
        for inputs in [
            Policy.Inputs(
                declaredParameters: allDeclared,
                shadowTextureAvailable: true,
                lightSpaceMatrix: Policy.identityMatrix,
                lowPowerMode: true
            ),
            Policy.Inputs(
                declaredParameters: allDeclared,
                shadowTextureAvailable: true,
                lightSpaceMatrix: Policy.identityMatrix,
                thermalSeriousOrWorse: true
            ),
        ] {
            let plan = Policy.plan(inputs)
            XCTAssertFalse(plan.shadowMapEnabled)
            XCTAssertEqual(plan.disableReason, .lowPowerOrThermal)
            XCTAssertEqual(
                plan.bindings.first,
                .float(name: Policy.paramUseShadowMap, value: 0)
            )
        }
    }

    func testFallbackShadowFactor() {
        XCTAssertEqual(Policy.fallbackShadowFactor(0), 1)
        XCTAssertEqual(Policy.fallbackShadowFactor(-0.5), 1)
        XCTAssertEqual(Policy.fallbackShadowFactor(.nan), 1)
        XCTAssertEqual(Policy.fallbackShadowFactor(.infinity), 1)
        XCTAssertEqual(Policy.fallbackShadowFactor(0.25), 0.25)
        XCTAssertEqual(Policy.fallbackShadowFactor(2), 1)
    }

    func testDepthBiasClamps() {
        XCTAssertEqual(
            Policy.depthBias(ndotL: 0, ndcZ: 1), Float(0.005),
            accuracy: 0.000001
        )
        XCTAssertEqual(
            Policy.depthBias(ndotL: 1, ndcZ: 1), Float(0.001),
            accuracy: 0.000001
        )
        XCTAssertEqual(Policy.depthBias(ndotL: 0.5, ndcZ: -1), 0)
        XCTAssertEqual(Policy.depthBias(ndotL: .nan, ndcZ: .nan), 0)
        XCTAssertGreaterThanOrEqual(
            Policy.depthBias(ndotL: -3, ndcZ: 2), 0
        )
    }

    func testPcfFactor() {
        XCTAssertEqual(
            Policy.pcfFactor(
                samples: [0.1, 0.2, 0.3, 0.4], referenceDepth: 0.25
            ),
            0.5
        )
        XCTAssertEqual(
            Policy.pcfFactor(
                samples: [0.1, 0.1, 0.1, 0.1], referenceDepth: 0.1
            ),
            1
        )
        XCTAssertEqual(
            Policy.pcfFactor(
                samples: [0.9, 0.9, 0.9, 0.9], referenceDepth: 0.1
            ),
            0
        )
        XCTAssertNil(Policy.pcfFactor(
            samples: [0.1, 0.2], referenceDepth: 0.25
        ))
        XCTAssertNil(Policy.pcfFactor(
            samples: [0.1, .nan, 0.3, 0.4], referenceDepth: 0.25
        ))
        XCTAssertNil(Policy.pcfFactor(
            samples: [0.1, 0.2, 0.3, 0.4], referenceDepth: .infinity
        ))
    }

    func testTerrainDeclarationContract() {
        let complete = Policy.requiredTerrainDeclarations
            .map { $0.snippet }
            .joined(separator: "\n")
        XCTAssertTrue(Policy.missingTerrainDeclarations(in: complete).isEmpty)
        XCTAssertEqual(
            Policy.missingTerrainDeclarations(in: ""),
            Policy.requiredTerrainDeclarations.map { $0.name }
        )
        let partial = "{ type : float,  name : uProjShadow }"
        XCTAssertEqual(
            Policy.missingTerrainDeclarations(in: partial),
            [Policy.paramUseShadowMap,
             Policy.paramLightSpaceMatrix,
             Policy.paramShadowMap]
        )
    }
}
