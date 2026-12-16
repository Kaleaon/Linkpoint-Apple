// Linkpoint for iOS — lit shader contract tests
// (mirror cycle 554, Android PR #546). UNVERIFIED-ON-APPLE
// until an Xcode/Appetize run executes them.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
    @testable import LinkpointTestContracts
#else
    @testable import Linkpoint
#endif

final class LitShaderContractPolicyTests: XCTestCase {
    private func compliantStaticSource() -> String {
        """
        fragment {
            void material(inout MaterialInputs material) {
                vec2 uv = getUV0();
                if (materialParams.uUseNormalMap > 0.5) {
                    material.normal = normalize(
                        texture(materialParams_uNormalMap, uv).rgb * 2.0 - 1.0);
                }
                prepareMaterial(material);
                vec3 emissive = materialParams.uEmissive;
                material.emissive = vec4(emissive, 0.0);
            }
        }
        """
    }

    func testSixLitVariantsPinnedFourLandedOnIOS() {
        let specs = LitShaderContractPolicy.litShaders
        XCTAssertEqual(specs.count, 6)
        XCTAssertEqual(specs.filter { $0.sourceLandedOnIOS }.count, 4)
        XCTAssertEqual(
            specs.filter { !$0.sourceLandedOnIOS }.map { $0.fileName },
            ["prim_lit_blend.mat", "prim_lit_skinned_blend.mat"]
        )
        XCTAssertEqual(LitShaderContractPolicy.emissiveExposureWeight, 0.0)
    }

    func testCompliantShaderPasses() {
        let spec = LitShaderContractPolicy.litShaders[0]
        XCTAssertEqual(
            LitShaderContractPolicy.validate(
                source: compliantStaticSource(), spec: spec
            ),
            []
        )
    }

    func testNormalAfterPrepareMaterialIsThePR546Defect() {
        // The pre-#546 ordering: prepare first, normal last.
        let broken = """
        fragment {
            void material(inout MaterialInputs material) {
                prepareMaterial(material);
                vec3 emissive = materialParams.uEmissive;
                material.emissive = vec4(emissive, 1.0);
                if (materialParams.uUseNormalMap > 0.5) {
                    material.normal = normalize(
                        texture(materialParams_uNormalMap, getUV0()).rgb * 2.0 - 1.0);
                }
            }
        }
        """
        let violations = LitShaderContractPolicy.validate(
            source: broken, spec: LitShaderContractPolicy.litShaders[0]
        )
        XCTAssertTrue(violations.contains(.normalAssignmentAfterPrepareMaterial))
        XCTAssertTrue(violations.contains(.missingExposureIndependentEmissive))
        XCTAssertTrue(violations.contains(.exposureWeightedEmissivePresent))
    }

    func testSecondNormalAssignmentAfterPrepareAlsoFails() {
        let src = compliantStaticSource().replacingOccurrences(
            of: "material.emissive = vec4(emissive, 0.0);",
            with: "material.normal = vec3(0.0, 0.0, 1.0);\n"
                + "                material.emissive = vec4(emissive, 0.0);"
        )
        let violations = LitShaderContractPolicy.validate(
            source: src, spec: LitShaderContractPolicy.litShaders[0]
        )
        XCTAssertEqual(violations, [.normalAssignmentAfterPrepareMaterial])
    }

    func testCommentedOutCodeNeitherPassesNorFails() {
        let src = compliantStaticSource()
            + "\n// material.normal = vec3(0.0);\n"
            + "// material.emissive = vec4(emissive, 1.0);\n"
        XCTAssertEqual(
            LitShaderContractPolicy.validate(
                source: src, spec: LitShaderContractPolicy.litShaders[0]
            ),
            []
        )
    }

    func testSrgbDecodedNormalSampleFails() {
        let src = compliantStaticSource().replacingOccurrences(
            of: "texture(materialParams_uNormalMap, uv).rgb",
            with: "srgbToLinear(texture(materialParams_uNormalMap, uv).rgb)"
        )
        let violations = LitShaderContractPolicy.validate(
            source: src, spec: LitShaderContractPolicy.litShaders[0]
        )
        XCTAssertEqual(violations, [.normalSampleSrgbDecoded])
    }

    func testSkinnedSpecUsesSkinnedNames() {
        let spec = LitShaderContractPolicy.litShaders[3]
        XCTAssertEqual(spec.fileName, "prim_lit_skinned.mat")
        let src = """
        fragment {
            void material(inout MaterialInputs material) {
                vec2 uv = getUV0();
                if (materialParams.useNormalMap > 0.5) {
                    material.normal = normalize(
                        texture(materialParams_normalMap, uv).rgb * 2.0 - 1.0);
                }
                prepareMaterial(material);
                vec3 emissive = materialParams.emissiveFactor;
                material.emissive = vec4(emissive, 0.0);
            }
        }
        """
        XCTAssertEqual(
            LitShaderContractPolicy.validate(source: src, spec: spec), []
        )
    }

    func testMissingEntryPointShortCircuits() {
        let violations = LitShaderContractPolicy.validate(
            source: "material { name : prim_lit }",
            spec: LitShaderContractPolicy.litShaders[0]
        )
        XCTAssertEqual(violations, [.missingMaterialEntryPoint])
    }
}
