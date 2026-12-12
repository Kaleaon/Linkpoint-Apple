// Linkpoint for iOS — weather_precip material contract
// (mirror cycle 438, STAGED behind the s896 execution-risk flag).
//
// Translation of Android PR63 merge
// e3118eced080e630a28cb6dcabab593f97370035 "fix(materials): fix
// weather_precip.mat GLSL ES 3.00 compilation for filamat-android
// (#47)" (2 files, +116/-6: weather_precip.mat +7/-6, new
// WeatherPrecipMaterialTest +109). The corrected .mat is staged
// beside this file verbatim; this Swift pins its contract so the
// iOS landing cannot regress it. No weather renderer / .mat
// resource exists in the iOS shell yet, so none is faked here.
//
// iOS parameters (translation, never an Android/macOS copy):
// - Backend is Filament on Metal, compiled with filamat for iOS,
//   not filamat-android / GLSL ES 3.00. The three Android fixes are
//   backend-independent Filament material-language rules and carry
//   over verbatim: (1) `flipUV : false` preserves the signed quad
//   corners in UV0 ([-0.5, +0.5]^2) and per-drop seeds in UV1;
//   (2) the vertex stage reads `material.uv0` / `material.uv1` —
//   `getUV0()` / `getUV1()` exist only in the fragment stage;
//   (3) no variable named `active` (GLSL ES 3.00 reserved keyword;
//   renamed `dropActive` in both stages) so the shared .mat stays
//   compilable on every backend.
// - Single-window touch shell: precipitation is a world-space
//   camera volume (vertexDomain : world), so safe areas / notch /
//   rotation do not inset it; only uCameraPos tracks the camera.
// - Strict lifecycle: uTime advances only while the scene is
//   active/foreground (CADisplayLink); no background GPU claim.

import Foundation

enum WeatherPrecipMaterial {
    static let resourceName = "weather_precip"
    static let resourceExtension = "mat"

    /// The 11 WeatherRenderer uniforms, in declaration order.
    static let parameters: [(name: String, type: String)] = [
        ("uCameraPos", "float3"),
        ("uVolumeSize", "float3"),
        ("uTime", "float"),
        ("uDensity", "float"),
        ("uKind", "float"),
        ("uFallSpeed", "float"),
        ("uWindDrift", "float2"),
        ("uDropSize", "float2"),
        ("uSwayAmp", "float"),
        ("uTint", "float3"),
        ("uLightningBoost", "float"),
    ]

    enum Issue: String, Equatable {
        case missingFlipUVFalse
        case vertexUsesFragmentUVAccessor
        case vertexMissingMaterialUV
        case reservedActiveIdentifier
        case missingDropActive
        case missingPremultipliedAlpha
        case parameterMismatch
        case headerMismatch
    }

    /// uTime is foreground-only under iOS lifecycle limits.
    static func shouldAdvanceTime(sceneIsActive: Bool) -> Bool {
        sceneIsActive
    }

    /// Source-level regression check mirroring Android's
    /// WeatherPrecipMaterialTest, for the bundled .mat at landing.
    static func validate(source: String) -> [Issue] {
        var issues: [Issue] = []
        let vertex = section(source, from: "vertex {", to: "fragment {")
        let fragment = section(source, from: "fragment {", to: nil)

        for needle in ["name : weather_precip", "shadingModel : unlit",
                       "blending : transparent", "vertexDomain : world",
                       "depthCulling : true", "depthWrite : false",
                       "doubleSided : true", "requires : [ uv0, uv1 ]"]
            where !source.contains(needle) {
            issues.append(.headerMismatch)
            break
        }
        if !source.contains("flipUV : false") {
            issues.append(.missingFlipUVFalse)
        }
        for parameter in parameters
            where !source.contains("name : \(parameter.name)") {
            issues.append(.parameterMismatch)
            break
        }
        if vertex.contains("getUV0(") || vertex.contains("getUV1(") {
            issues.append(.vertexUsesFragmentUVAccessor)
        }
        if !vertex.contains("material.uv0") || !vertex.contains("material.uv1") {
            issues.append(.vertexMissingMaterialUV)
        }
        if containsWord(source, "active") {
            issues.append(.reservedActiveIdentifier)
        }
        if !vertex.contains("dropActive") || !fragment.contains("dropActive") {
            issues.append(.missingDropActive)
        }
        if !fragment.contains(
            "material.baseColor = vec4(litTint * finalAlpha, finalAlpha);"
        ) {
            issues.append(.missingPremultipliedAlpha)
        }
        return issues
    }

    private static func section(_ source: String, from: String,
                                to: String?) -> String {
        guard let start = source.range(of: from) else { return "" }
        let rest = source[start.lowerBound...]
        if let to, let end = rest.range(of: to) {
            return String(rest[..<end.lowerBound])
        }
        return String(rest)
    }

    private static func containsWord(_ source: String, _ word: String) -> Bool {
        source.range(of: "\\b\(word)\\b", options: .regularExpression) != nil
    }
}
