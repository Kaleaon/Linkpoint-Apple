// Linkpoint for iOS — Filament texture-upload isolation + glow
// colour-grading policy (mirror cycle 439, STAGED behind s896).
//
// Translation of Android PR58 merge
// e66ea60000914d798d0eaf7a6cbc04d10acc0f68 "Isolate Filament texture
// uploads and use non-deprecated ToneMapper in glow grading"
// (7 files, +176/-21). Android facts pinned verbatim:
// - New FilamentTextureUploads.kt (74 lines) is the SOLE file in
//   viewer/world referencing Texture.PixelBufferDescriptor, holding
//   the single @Suppress("DEPRECATION") (Filament 1.81.0 deprecates
//   the type, yet all three Texture.setImage overloads require it).
//   Three internal uploadImage overloads: full 2D mip level;
//   2D sub-rect (xOffset,yOffset,width,height); 3D slice / cubemap
//   face (x,y,z,width,height,depth; face = zOffset, depth = 1).
// - Call sites rerouted, arguments unchanged: GpuTextures x3
//   (media dirty sub-rect, placeholder full, decoded full — all
//   RGBA/UBYTE, level 0; mipmaps generated after when levels > 1),
//   Materials white 1x1 full + white-cube 6 faces (RGBA/UBYTE),
//   ReflectionsManager per level x face (RGB/UINT_10F_11F_11F_REV),
//   Terrain composition full (R/UBYTE).
// - WorldRenderer.syncGlow drops its @Suppress: ToneMapperCurve
//   LINEAR->ToneMapper.Linear, ACES->ACES, FILMIC->Filmic,
//   NEUTRAL->Linear (no neutral mapper; linear fallback), via
//   ColorGrading.Builder.toneMapper(...) (not deprecated
//   .toneMapping), exposure/contrast/saturation/
//   whiteBalance(temperature, 0), assigned view.colorGrading =
//   (not setColorGrading / setToneMapping). Replace: assign new,
//   then destroy old. Disable: clear, then destroy old.
// - destroy(): view.colorGrading = nil BEFORE
//   engine.destroyColorGrading, which is before destroyView.
// - FilamentDeprecationGuardTest (+83) statically guards all above.
//
// iOS parameters (translation, never Android/macOS copy): Filament
// on Metal via iosArm64/iosSimulatorArm64 XCFramework; the C++
// PixelBufferDescriptor seam is one Swift/C++-interop file, the
// sole deprecation-suppression site. Single-window touch shell:
// uploads/grading are renderer-internal — safe areas/notch do not
// inset them. Strict lifecycle: uploads and grading swaps happen
// only while the scene is active/foreground; backgrounding makes
// no GPU claim, and teardown follows the clear-before-destroy
// order so no view ever references a destroyed grading. No iOS
// WorldRenderer upload/grading wiring exists yet — none faked.

import Foundation

enum FilamentUploadGradingPolicy {
    static let seamFileName = "FilamentTextureUploads.swift"
    static let filamentVersion = "1.81.0"
    static let deprecationSuppressionsInSeam = 1

    enum UploadKind: String, Equatable, CaseIterable {
        case full2D // (level)
        case subRect2D // (level, x, y, width, height)
        case sliceOrCubeFace // (level, x, y, z, width, height, depth)
    }

    struct CallSite: Equatable {
        let owner: String
        let kind: UploadKind
        let format: String
        let type: String
        let note: String
    }

    /// The seven rerouted Android call sites, arguments unchanged.
    static let callSites: [CallSite] = [
        .init(owner: "GpuTextures.mediaDirty", kind: .subRect2D,
              format: "RGBA", type: "UBYTE", note: "dirty rect, level 0"),
        .init(owner: "GpuTextures.placeholder", kind: .full2D,
              format: "RGBA", type: "UBYTE", note: "level 0"),
        .init(owner: "GpuTextures.decoded", kind: .full2D,
              format: "RGBA", type: "UBYTE",
              note: "level 0; generateMipmaps after when levels > 1"),
        .init(owner: "Materials.white", kind: .full2D,
              format: "RGBA", type: "UBYTE", note: "1x1, level 0"),
        .init(owner: "Materials.whiteCube", kind: .sliceOrCubeFace,
              format: "RGBA", type: "UBYTE",
              note: "faces 0..<6 as zOffset, 1x1x1, level 0"),
        .init(owner: "ReflectionsManager.cubemap", kind: .sliceOrCubeFace,
              format: "RGB", type: "UINT_10F_11F_11F_REV",
              note: "every level x face, depth 1"),
        .init(owner: "Terrain.composition", kind: .full2D,
              format: "R", type: "UBYTE", note: "level 0"),
    ]

    enum ToneMapperCurve: String, Equatable, CaseIterable {
        case linear = "LINEAR"
        case aces = "ACES"
        case filmic = "FILMIC"
        case neutral = "NEUTRAL"
    }

    /// Non-deprecated Filament ToneMapper per curve; NEUTRAL has no
    /// mapper and falls back to Linear (Android PR58 verbatim).
    static func toneMapper(for curve: ToneMapperCurve) -> String {
        switch curve {
        case .linear, .neutral: return "ToneMapper.Linear"
        case .aces: return "ToneMapper.ACES"
        case .filmic: return "ToneMapper.Filmic"
        }
    }

    /// Builder chain order in syncGlow (whiteBalance tint is 0).
    static let gradingBuilderSteps = [
        "toneMapper", "exposure", "contrast", "saturation",
        "whiteBalance(temperature, 0)", "build",
    ]

    enum GradingStep: String, Equatable {
        case assignNewToView
        case clearViewGrading
        case destroyOldGrading
        case destroyView
        case enablePostProcessing
    }

    /// Replace path: assign new grading before destroying the old.
    static let replaceSteps: [GradingStep] = [
        .assignNewToView, .destroyOldGrading, .enablePostProcessing,
    ]
    /// Disable path: clear the view before destroying the old.
    static let disableSteps: [GradingStep] = [
        .clearViewGrading, .destroyOldGrading,
    ]
    /// Teardown: clear, then destroy grading, then destroy view.
    static let destroySteps: [GradingStep] = [
        .clearViewGrading, .destroyOldGrading, .destroyView,
    ]

    static func isOrdered(_ steps: [GradingStep],
                          _ first: GradingStep,
                          before second: GradingStep) -> Bool {
        guard let a = steps.firstIndex(of: first),
              let b = steps.firstIndex(of: second) else { return false }
        return a < b
    }

    // MARK: - Deprecation guard (FilamentDeprecationGuardTest analogue)

    enum Issue: String, Equatable {
        case pixelBufferDescriptorOutsideSeam
        case seamMissingPixelBufferDescriptor
        case seamSuppressionCountNotOne
        case deprecatedToneMappingBuilder
        case deprecatedSetToneMapping
        case deprecatedSetColorGrading
        case missingToneMapperLinear
        case missingToneMapperBuilder
        case clearAfterDestroyGrading
        case destroyGradingAfterDestroyView
    }

    /// Scan world-renderer sources by file name. The seam file is
    /// the only one allowed to name PixelBufferDescriptor, with
    /// exactly one deprecation suppression; no source may use the
    /// deprecated toneMapping/setToneMapping/setColorGrading APIs;
    /// the renderer source must use ToneMapper.Linear via
    /// .toneMapper( and clear view grading before destroying it
    /// and the view (checked in the destroy() tail).
    static func validate(sources: [String: String],
                         rendererFile: String) -> [Issue] {
        var issues: [Issue] = []
        for (name, src) in sources where name != seamFileName {
            if src.contains("PixelBufferDescriptor") {
                issues.append(.pixelBufferDescriptorOutsideSeam)
                break
            }
        }
        let seam = sources[seamFileName] ?? ""
        if !seam.contains("PixelBufferDescriptor") {
            issues.append(.seamMissingPixelBufferDescriptor)
        }
        let suppressions = seam.components(
            separatedBy: "@Suppress(\"DEPRECATION\")"
        ).count - 1
            + seam.components(
                separatedBy: "// filament-deprecation-suppress"
            ).count - 1
        if suppressions != deprecationSuppressionsInSeam {
            issues.append(.seamSuppressionCountNotOne)
        }
        let all = sources.values.joined(separator: "\n")
        if all.contains(".toneMapping(") {
            issues.append(.deprecatedToneMappingBuilder)
        }
        if all.contains("setToneMapping(") {
            issues.append(.deprecatedSetToneMapping)
        }
        if all.contains("setColorGrading(") {
            issues.append(.deprecatedSetColorGrading)
        }
        let renderer = sources[rendererFile] ?? ""
        if !renderer.contains("ToneMapper.Linear") {
            issues.append(.missingToneMapperLinear)
        }
        if !renderer.contains(".toneMapper(") {
            issues.append(.missingToneMapperBuilder)
        }
        if let destroyAt = renderer.range(of: "func destroy()") {
            let tail = String(renderer[destroyAt.lowerBound...])
            func pos(_ needle: String) -> Int? {
                tail.range(of: needle).map {
                    tail.distance(from: tail.startIndex, to: $0.lowerBound)
                }
            }
            let clear = pos("view.colorGrading = nil")
                ?? pos("view.colorGrading = null")
            let destroyGrading = pos("destroyColorGrading")
            let destroyView = pos("destroyView")
            if let c = clear, let d = destroyGrading, !(c < d) {
                issues.append(.clearAfterDestroyGrading)
            } else if clear == nil || destroyGrading == nil {
                issues.append(.clearAfterDestroyGrading)
            }
            if let d = destroyGrading, let v = destroyView, !(d < v) {
                issues.append(.destroyGradingAfterDestroyView)
            } else if destroyGrading == nil || destroyView == nil {
                issues.append(.destroyGradingAfterDestroyView)
            }
        } else {
            issues.append(.clearAfterDestroyGrading)
            issues.append(.destroyGradingAfterDestroyView)
        }
        return issues
    }
}
