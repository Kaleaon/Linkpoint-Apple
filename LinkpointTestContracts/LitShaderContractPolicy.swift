// Linkpoint for iOS — lit PBR shader contract policy
// (mirror cycle 554).
//
// Swift translation of Android PR #546, merge
// 7fc0b2a0f9e8a061bcbe2a160845a2e65a76fff3 (head ec0104f0,
// base 671827d3, 14 files +167/-45), read exactly via PAT
// gh.py (GH_LIMIT=1000000): in all six Android lit shaders
// (static + GPU-skinned: opaque, masked, blended) the normal
// map assignment moved strictly BEFORE prepareMaterial, and
// material.emissive's exposure weight changed 1.0 -> 0.0.
//
// Why: Filament's prepareMaterial(material) transforms
// material.normal from tangent space to world space
// (shading_normal). A material.normal assignment after it is
// ignored by directional + IBL lighting — normal maps were
// silently inert. Exposure weight 0.0 makes normalized glTF
// emissive and TextureEntry glow evaluate independently of
// camera exposure, so they can reach the bloom threshold.
//
// iOS parameters (translation, never Android/macOS copy):
// Swift/SwiftUI, Filament on Metal, base iosArm64 /
// iosSimulatorArm64 XCFramework; touch, single-window, safe
// areas owned by the shell, strict lifecycle. The four lit
// .mat sources that exist on iOS (prim_lit, prim_lit_mask,
// prim_lit_skinned, prim_lit_skinned_mask) are fixed in this
// cycle and their Metal .filamat bundles recompiled with
// matc 1.81.0 (--platform=mobile --api=metal
// --optimize-size, the scripts/compile-materials.sh flags;
// the pre-fix bundle reproduced byte-for-byte first). The
// lit-blend pair (prim_lit_blend / prim_lit_skinned_blend)
// has no iOS .mat yet (LitBlendMaterialPolicy catch-up
// G-519-1); their specs are pinned here so the contract
// applies the day they land. This file is the pure
// validator the shell/CI binds to. UNVERIFIED-ON-APPLE
// (no Xcode; Appetize owed on landing).
//
// Credited prior work, not duplicated: LitBlendMaterialPolicy
// (cycle 519/520 lit-blend routing), MaterialBundlePolicy
// (bundle freshness), Glow.swift / GLOW-BLOOM-IOS (bloom
// threshold the emissive weight now reaches).
//
// Defects in the origin not copied: (1) Android's contract
// test searches raw source, so a commented-out
// "material.normal =" after prepareMaterial would false-fail
// and one inside a comment before it would false-pass —
// this validator strips line comments first; (2) Android
// checks only the first normal assignment's position — here
// EVERY assignment must precede prepareMaterial.

import Foundation

public enum LitShaderContractPolicy {
    /// Exposure weight every lit shader must assign:
    /// `material.emissive = vec4(emissive, 0.0);`
    public static let emissiveExposureWeight = 0.0

    public struct LitShaderSpec: Equatable {
        public let fileName: String
        public let normalUseFlag: String
        public let normalSampler: String
        /// True when the .mat source exists on iOS today.
        public let sourceLandedOnIOS: Bool

        public init(fileName: String, normalUseFlag: String,
                    normalSampler: String, sourceLandedOnIOS: Bool) {
            self.fileName = fileName
            self.normalUseFlag = normalUseFlag
            self.normalSampler = normalSampler
            self.sourceLandedOnIOS = sourceLandedOnIOS
        }
    }

    /// The six lit variants, Android PR #546 order. Static
    /// shaders gate on uUseNormalMap / uNormalMap; skinned
    /// shaders on useNormalMap / normalMap.
    public static let litShaders: [LitShaderSpec] = [
        LitShaderSpec(fileName: "prim_lit.mat",
                      normalUseFlag: "materialParams.uUseNormalMap > 0.5",
                      normalSampler: "materialParams_uNormalMap",
                      sourceLandedOnIOS: true),
        LitShaderSpec(fileName: "prim_lit_mask.mat",
                      normalUseFlag: "materialParams.uUseNormalMap > 0.5",
                      normalSampler: "materialParams_uNormalMap",
                      sourceLandedOnIOS: true),
        LitShaderSpec(fileName: "prim_lit_blend.mat",
                      normalUseFlag: "materialParams.uUseNormalMap > 0.5",
                      normalSampler: "materialParams_uNormalMap",
                      sourceLandedOnIOS: false),
        LitShaderSpec(fileName: "prim_lit_skinned.mat",
                      normalUseFlag: "materialParams.useNormalMap > 0.5",
                      normalSampler: "materialParams_normalMap",
                      sourceLandedOnIOS: true),
        LitShaderSpec(fileName: "prim_lit_skinned_mask.mat",
                      normalUseFlag: "materialParams.useNormalMap > 0.5",
                      normalSampler: "materialParams_normalMap",
                      sourceLandedOnIOS: true),
        LitShaderSpec(fileName: "prim_lit_skinned_blend.mat",
                      normalUseFlag: "materialParams.useNormalMap > 0.5",
                      normalSampler: "materialParams_normalMap",
                      sourceLandedOnIOS: false),
    ]

    public enum Violation: Equatable {
        case missingMaterialEntryPoint
        case missingNormalGate
        case missingPrepareMaterial
        case missingNormalAssignment
        case normalGateAfterAssignment
        case normalAssignmentAfterPrepareMaterial
        case missingNormalSample
        case normalSampleSrgbDecoded
        case missingExposureIndependentEmissive
        case exposureWeightedEmissivePresent
    }

    /// Strip `//` line comments so commented-out code can
    /// neither satisfy nor break the contract.
    static func stripLineComments(_ source: String) -> String {
        source.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> Substring in
                if let range = line.range(of: "//") {
                    return line[..<range.lowerBound]
                }
                return line
            }
            .joined(separator: "\n")
    }

    /// Validate one lit .mat source against the PR #546
    /// contract. Empty result means the shader complies:
    /// normal gate -> material.normal assignment(s) ->
    /// prepareMaterial, linear normal sampling, and
    /// exposure-independent emissive.
    public static func validate(source: String,
                                spec: LitShaderSpec) -> [Violation] {
        let src = stripLineComments(source)
        var violations: [Violation] = []

        guard let entry = src.range(
            of: "void material(inout MaterialInputs material)"
        )
        else { return [.missingMaterialEntryPoint] }
        let body = String(src[entry.lowerBound...])

        let gate = body.range(of: "if (\(spec.normalUseFlag))")
        let prepare = body.range(of: "prepareMaterial(material);")
        if gate == nil { violations.append(.missingNormalGate) }
        if prepare == nil { violations.append(.missingPrepareMaterial) }

        // Every material.normal assignment, in order.
        var assignments: [Range<String.Index>] = []
        var searchFrom = body.startIndex
        while let hit = body.range(of: "material.normal",
                                   range: searchFrom ..< body.endIndex) {
            let rest = body[hit.upperBound...]
            let trimmed = rest.drop(while: { $0 == " " || $0 == "\t" })
            if trimmed.hasPrefix("=") && !trimmed.hasPrefix("==") {
                assignments.append(hit)
            }
            searchFrom = hit.upperBound
        }
        if assignments.isEmpty {
            violations.append(.missingNormalAssignment)
        }
        if let gate, let first = assignments.first,
           gate.lowerBound > first.lowerBound {
            violations.append(.normalGateAfterAssignment)
        }
        if let prepare,
           assignments.contains(where: { $0.lowerBound > prepare.lowerBound }) {
            violations.append(.normalAssignmentAfterPrepareMaterial)
        }

        // Normal samples are linear data: never sRGB-decoded.
        let sampleLines = src.split(separator: "\n").filter {
            $0.contains(spec.normalSampler) && $0.contains("texture(")
        }
        if sampleLines.isEmpty {
            violations.append(.missingNormalSample)
        } else if sampleLines.contains(where: { $0.contains("srgbToLinear") }) {
            violations.append(.normalSampleSrgbDecoded)
        }

        if !src.contains("material.emissive = vec4(emissive, 0.0);") {
            violations.append(.missingExposureIndependentEmissive)
        }
        if src.contains("material.emissive = vec4(emissive, 1.0);") {
            violations.append(.exposureWeightedEmissivePresent)
        }
        return violations
    }
}
