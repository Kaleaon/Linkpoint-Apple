// Mirror cycle 438 (STAGED) — XCTest for WeatherPrecipMaterial.
// Mirrors Android WeatherPrecipMaterialTest (2 tests) in iOS terms.
// Apple proof pending: no Xcode in this sandbox.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WeatherPrecipMaterialTests: XCTestCase {
    private let goodSource = """
    material {
        name : weather_precip,
        shadingModel : unlit,
        blending : transparent,
        vertexDomain : world,
        depthCulling : true,
        depthWrite : false,
        doubleSided : true,
        flipUV : false,
        requires : [ uv0, uv1 ],
        parameters : [
            { type : float3, name : uCameraPos },
            { type : float3, name : uVolumeSize },
            { type : float,  name : uTime },
            { type : float,  name : uDensity },
            { type : float,  name : uKind },
            { type : float,  name : uFallSpeed },
            { type : float2, name : uWindDrift },
            { type : float2, name : uDropSize },
            { type : float,  name : uSwayAmp },
            { type : float3, name : uTint },
            { type : float,  name : uLightningBoost }
        ]
    }
    vertex {
        void materialVertex(inout MaterialVertexInputs material) {
            vec2 corner = material.uv0;
            vec2 seed = material.uv1;
            float dropActive = step(seed.x, clamp(materialParams.uDensity, 0.0, 1.0));
        }
    }
    fragment {
        void material(inout MaterialInputs material) {
            prepareMaterial(material);
            vec2 seed = getUV1();
            float dropActive = step(seed.x, clamp(materialParams.uDensity, 0.0, 1.0));
            material.baseColor = vec4(litTint * finalAlpha, finalAlpha);
        }
    }
    """

    func testContractParametersMatchWeatherRenderer() {
        XCTAssertEqual(WeatherPrecipMaterial.parameters.count, 11)
        XCTAssertEqual(WeatherPrecipMaterial.parameters.first?.name, "uCameraPos")
        XCTAssertEqual(WeatherPrecipMaterial.parameters.last?.name, "uLightningBoost")
        XCTAssertEqual(WeatherPrecipMaterial.validate(source: goodSource), [])
    }

    func testShaderHazardsAreRejected() {
        let flipped = goodSource.replacingOccurrences(
            of: "flipUV : false", with: "flipUV : true"
        )
        XCTAssertTrue(WeatherPrecipMaterial.validate(source: flipped)
            .contains(.missingFlipUVFalse))

        let vertexAccessor = goodSource.replacingOccurrences(
            of: "material.uv0", with: "getUV0()"
        )
        XCTAssertTrue(WeatherPrecipMaterial.validate(source: vertexAccessor)
            .contains(.vertexUsesFragmentUVAccessor))

        let reserved = goodSource.replacingOccurrences(
            of: "dropActive", with: "active"
        )
        let issues = WeatherPrecipMaterial.validate(source: reserved)
        XCTAssertTrue(issues.contains(.reservedActiveIdentifier))
        XCTAssertTrue(issues.contains(.missingDropActive))
    }

    func testTimeAdvancesOnlyWhileSceneActive() {
        XCTAssertTrue(WeatherPrecipMaterial.shouldAdvanceTime(sceneIsActive: true))
        XCTAssertFalse(WeatherPrecipMaterial.shouldAdvanceTime(sceneIsActive: false))
    }
}
