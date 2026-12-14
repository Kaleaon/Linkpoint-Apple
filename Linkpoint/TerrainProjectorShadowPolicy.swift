// Mirror cycle 576 — terrain projector shadow-map uniforms, iOS
// translation of Android PR #582 (merge 8a021e53, fix #580).
//
// Android crash: the host wrote uUseProjShadowMap /
// uProjLightSpaceMatrix / uProjShadowMap / uProjShadow into the
// terrain material instance, but terrain.mat declared none of the
// shadow-map uniforms, so Filament's native setParameter
// precondition crashed doFrame. The fix declared the uniforms in
// terrain.mat (2x2 PCF sampling of a 512x512 reversed-Z depth map,
// uProjShadow fallback when disabled) and guarded every write with
// hasParameter.
//
// iOS state before this cycle: materials/terrain.mat declared none
// of the four uniforms and no guarded binding contract existed
// (SpotProjector.swift emits uProjShadow for the lit materials;
// FilamentMetalBridge exposes LPFilamentMaterial.hasParameter).
// This policy is the pure contract the terrain registration /
// per-frame bind must follow; it never writes a parameter the
// compiled material does not declare, so a stale Metal .filamat
// degrades to the fallback factor instead of crashing.
//
// iOS parameters: single-window scene lifecycle (no writes while
// the scene is inactive — the plan defers whole), Low Power Mode
// and serious-or-worse thermal state disable the shadow map (the
// Android Battery Saver analogue), Filament on Metal over the
// base iosArm64/iosSimulatorArm64 XCFramework. No touch/safe-area
// surface: this is a material contract, not UI.
//
// Defects in the origin not copied: a matrix with >= 16 elements
// or NaN/Inf entries was accepted; disabling left a stale
// light-space matrix bound; the shader did not range-check NDC z
// and its bias could go negative. Here the matrix must be exactly
// 16 finite values, disabling resets identity, and terrain.mat
// clamps the bias and checks z in [0, 1].

import Foundation

enum TerrainProjectorShadowPolicy {
    static let paramUseShadowMap = "uUseProjShadowMap"
    static let paramLightSpaceMatrix = "uProjLightSpaceMatrix"
    static let paramShadowMap = "uProjShadowMap"
    static let paramShadowFallback = "uProjShadow"

    /// Shadow-map edge length the terrain shader's PCF texel step
    /// assumes (Android: dedicated 512x512 depth map).
    static let shadowMapSize = 512

    static let identityMatrix: [Float] = [
        1, 0, 0, 0,
        0, 1, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1,
    ]

    enum TextureRole: Equatable {
        case shadowMap
        case fallbackWhite
    }

    /// One guarded uniform write, as data. The Filament host owns
    /// the real setParameter calls and must apply bindings in
    /// order; every name here is declared by construction.
    enum Binding: Equatable {
        case float(name: String, value: Float)
        case matrix(name: String, values: [Float])
        case texture(name: String, role: TextureRole)

        var name: String {
            switch self {
            case .float(let name, _): return name
            case .matrix(let name, _): return name
            case .texture(let name, _): return name
            }
        }
    }

    enum DisableReason: Equatable {
        case sceneInactive
        case lowPowerOrThermal
        case partialDeclaration(missing: [String])
        case missingShadowTexture
        case invalidLightSpaceMatrix
    }

    struct Inputs: Equatable {
        /// Parameter names the compiled material actually declares
        /// (LPFilamentMaterial.hasParameter answers).
        var declaredParameters: Set<String>
        var shadowTextureAvailable: Bool
        var lightSpaceMatrix: [Float]?
        var sceneActive: Bool
        var lowPowerMode: Bool
        var thermalSeriousOrWorse: Bool

        init(
            declaredParameters: Set<String>,
            shadowTextureAvailable: Bool = false,
            lightSpaceMatrix: [Float]? = nil,
            sceneActive: Bool = true,
            lowPowerMode: Bool = false,
            thermalSeriousOrWorse: Bool = false
        ) {
            self.declaredParameters = declaredParameters
            self.shadowTextureAvailable = shadowTextureAvailable
            self.lightSpaceMatrix = lightSpaceMatrix
            self.sceneActive = sceneActive
            self.lowPowerMode = lowPowerMode
            self.thermalSeriousOrWorse = thermalSeriousOrWorse
        }
    }

    struct Plan: Equatable {
        let bindings: [Binding]
        let shadowMapEnabled: Bool
        let disableReason: DisableReason?
        /// Uniforms the material does not declare; never written.
        let skippedUndeclared: [String]
    }

    static var shadowMapParameters: [String] {
        [paramUseShadowMap, paramLightSpaceMatrix, paramShadowMap]
    }

    static var allParameters: [String] {
        shadowMapParameters + [paramShadowFallback]
    }

    static func isValidLightSpaceMatrix(_ matrix: [Float]?) -> Bool {
        guard let matrix, matrix.count == 16 else { return false }
        return matrix.allSatisfy { $0.isFinite }
    }

    static func plan(_ inputs: Inputs) -> Plan {
        let declared = inputs.declaredParameters
        let skipped = allParameters.filter { !declared.contains($0) }
        let missing = shadowMapParameters.filter { !declared.contains($0) }

        // Scene lifecycle first: while inactive/backgrounded the
        // whole bind defers; the host re-plans on scene-active.
        if !inputs.sceneActive {
            return Plan(
                bindings: [],
                shadowMapEnabled: false,
                disableReason: .sceneInactive,
                skippedUndeclared: skipped
            )
        }

        let reason: DisableReason?
        if inputs.lowPowerMode || inputs.thermalSeriousOrWorse {
            reason = .lowPowerOrThermal
        } else if !missing.isEmpty {
            reason = .partialDeclaration(missing: missing)
        } else if !inputs.shadowTextureAvailable {
            reason = .missingShadowTexture
        } else if !isValidLightSpaceMatrix(inputs.lightSpaceMatrix) {
            reason = .invalidLightSpaceMatrix
        } else {
            reason = nil
        }
        let enabled = reason == nil

        var bindings: [Binding] = []
        if missing.isEmpty {
            bindings.append(.float(
                name: paramUseShadowMap, value: enabled ? 1 : 0
            ))
            bindings.append(.matrix(
                name: paramLightSpaceMatrix,
                values: enabled
                    ? (inputs.lightSpaceMatrix ?? identityMatrix)
                    : identityMatrix
            ))
            bindings.append(.texture(
                name: paramShadowMap,
                role: enabled ? .shadowMap : .fallbackWhite
            ))
        }
        if declared.contains(paramShadowFallback) {
            bindings.append(.float(name: paramShadowFallback, value: 1))
        }
        return Plan(
            bindings: bindings,
            shadowMapEnabled: enabled,
            disableReason: reason,
            skippedUndeclared: skipped
        )
    }

    /// Registration-time plan: shadow map disabled, fallback
    /// texture bound, so the sampler is never unbound and the
    /// first frame cannot sample garbage (Android
    /// registerTerrainInstance initialisation).
    static func registrationPlan(declaredParameters: Set<String>) -> Plan {
        plan(Inputs(declaredParameters: declaredParameters))
    }

    /// Shader fallback factor: an unbound (0), negative, or
    /// non-finite uProjShadow means "no shadow term", never black
    /// terrain; a real factor clamps to [0, 1].
    static func fallbackShadowFactor(_ value: Float) -> Float {
        guard value.isFinite, value > 0 else { return 1 }
        return min(value, 1)
    }

    /// PCF depth bias, mirroring terrain.mat: slope-scaled, with
    /// NdotL and NDC z clamped so it can never go negative.
    static func depthBias(ndotL: Float, ndcZ: Float) -> Float {
        let n = ndotL.isFinite ? min(max(ndotL, 0), 1) : 0
        let z = ndcZ.isFinite ? min(max(ndcZ, 0), 1) : 0
        return max(Float(0.005) * (1 - n), Float(0.001)) * z
    }

    /// CPU reference for the shader 2x2 PCF: fraction of taps whose
    /// stored depth is at or behind the reference depth. Nil for
    /// anything but exactly four finite samples and a finite
    /// reference, so callers fall back instead of guessing.
    static func pcfFactor(samples: [Float], referenceDepth: Float) -> Float? {
        guard samples.count == 4, referenceDepth.isFinite,
              samples.allSatisfy({ $0.isFinite }) else { return nil }
        let lit = samples.filter { referenceDepth >= $0 }.count
        return Float(lit) * Float(0.25)
    }

    /// Exact declaration snippets materials/terrain.mat must carry
    /// (Android TerrainMaterialTest contract, iOS source).
    static var requiredTerrainDeclarations: [(name: String, snippet: String)] {
        [
            (paramShadowFallback, "{ type : float,  name : uProjShadow }"),
            (paramUseShadowMap, "{ type : float,  name : uUseProjShadowMap }"),
            (paramLightSpaceMatrix, "{ type : mat4,   name : uProjLightSpaceMatrix }"),
            (paramShadowMap, "{ type : sampler2d, name : uProjShadowMap }"),
        ]
    }

    static func missingTerrainDeclarations(in source: String) -> [String] {
        requiredTerrainDeclarations
            .filter { !source.contains($0.snippet) }
            .map { $0.name }
    }
}
