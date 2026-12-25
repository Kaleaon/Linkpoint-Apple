// Mirror cycle 466 (iOS): pure policy mirror of Android PR #120
// feature 38016ee55af625088090c4998b7330415557b971 "build:
// pre-compile all Filament materials and verify freshness in CI"
// (merge 000442d8, 60 files +350/-1281), HEAD form at Android
// 22052949a39d8829f791f165bf2b80cf4faab151. Canonical .mat
// sources consolidate in materials/ (+ materials/include/);
// duplicate .mat copies beside the compiled bundles are removed
// (Android removed 12; iOS removes its one, Linkpoint/
// weather_precip.mat, now canonical-only); every material is
// pre-compiled offline with Filament 1.81.0 matc (material
// version 81); tools/compile_materials.sh expands //!include
// directives and verifies the matc version; CI + publish run a
// freshness gate (recompile, then git diff --exit-code and a
// porcelain check over the bundle directory) with a SHA-256-
// verified matc download; Materials.kt's preferSourceOverAsset
// is gone — the precompiled bundle is the load path, on-device
// compilation is fallback-only where it exists at all.
// Credit cycle 369 (depth culling / sky clipping material
// params) and cycle 438 (weather_precip contract).
//
// iOS translation (never an Android/macOS copy): the bundles in
// Linkpoint/Materials/ are compiled HERE from the canonical
// .mat sources with matc --platform=mobile --api=metal
// --optimize-size. Android's GLES+Vulkan .filamat binaries are
// NEVER copied — a Metal Filament backend cannot load them.
// Touch/single-window/safe-area parameters are unaffected (no
// new surface); strict lifecycle: no on-device shader compile
// at launch or in background, bundles load from the app bundle
// (sandbox read-only) when the Metal world view lands.
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM; the Metal
// bundles are matc-verified, not device/Appetize-verified.
import Foundation

public enum MaterialBundlePolicy {
    /// Filament pin (FilamentVersion.target) and the matc
    /// material-format version it emits. matc --version must
    /// equal this or compilation refuses (Android script rule:
    /// expected version is the minor component of the pin).
    public static let filamentVersion = "1.81.0"
    public static let matcMaterialVersion = 81

    /// Compile parameters, iOS/Metal form of Android's
    /// --platform=mobile --api=opengl --api=vulkan
    /// --optimize-size. Exactly one API: metal.
    public static let matcPlatform = "mobile"
    public static let matcAPIs = ["metal"]
    public static let matcOptimizeSize = true

    /// Canonical source directory (repo root) and compiled
    /// bundle directory (app bundle resource folder). Sources
    /// never ship; bundles never live beside sources.
    public static let sourceDirectory = "materials"
    public static let includeDirectory = "materials/include"
    public static let bundleDirectory = "Linkpoint/Materials"
    public static let includeDirectivePrefix = "//!include"

    /// The 25 canonical materials, alphabetical order
    /// (materials/*.mat == Linkpoint/Materials/*.filamat).
    public static let catalog: [String] = [
        "aurora_sky", "beacon", "clouds", "flat", "god_rays",
        "particle", "particle_add", "particle_multiply",
        "particle_screen", "prim", "prim_blend",
        "prim_blend_highlight", "prim_lit", "prim_lit_blend", "prim_lit_mask",
        "prim_lit_skinned", "prim_lit_skinned_mask", "prim_unlit_skinned",
        "sky", "stars", "terrain", "underwater", "water",
        "water_lit", "weather_precip",
    ]

    /// Shared GLSL includes expanded before matc runs.
    public static let includes: [String] = ["atmosphere.glsl"]

    /// Materials whose source uses a //!include directive
    /// (all include atmosphere.glsl at Android HEAD).
    public static let includeUsers: [String] = ["clouds", "sky", "water", "water_lit"]

    public static func sourcePath(_ name: String) -> String {
        "\(sourceDirectory)/\(name).mat"
    }

    public static func bundlePath(_ name: String) -> String {
        "\(bundleDirectory)/\(name).filamat"
    }

    /// Load order: precompiled bundle only. There is no
    /// prefer-source-over-bundle path (PR #120 removed the
    /// Android equivalent); a missing bundle is a build
    /// defect caught by the freshness gate, not a runtime
    /// compile trigger. iOS bundles no filamat on-device
    /// compiler, so there is no fallback to prefer.
    public enum LoadSource: Equatable {
        case precompiledBundle
    }

    public static let loadOrder: [LoadSource] = [.precompiledBundle]

    /// Expected matc --version for a Filament pin: the minor
    /// component ("1.81.0" -> 81), exactly Android's rule.
    public static func expectedMatcVersion(
        filamentVersion pin: String
    ) -> Int? {
        let parts = pin.split(separator: ".")
        guard parts.count == 3 else { return nil }
        return Int(parts[1])
    }

    public enum FreshnessIssue: Equatable {
        /// A canonical source has no compiled bundle.
        case missingBundle(String)
        /// A bundle exists with no canonical source.
        case orphanBundle(String)
        /// A .mat duplicate sits in the bundle directory
        /// (the divergence PR #120 consolidated away).
        case duplicateSourceInBundle(String)
        /// matc version does not match the Filament pin.
        case matcVersionMismatch(expected: Int, actual: Int)
        /// Recompilation changed a bundle (git diff gate).
        case staleBundle(String)
        /// Untracked/modified bundle after recompile
        /// (git status --porcelain gate).
        case dirtyBundle(String)
    }

    /// Freshness-gate semantics, mirroring Android CI/publish:
    /// recompile everything, then fail on any diff or dirty
    /// path in the bundle directory. Inputs are the observed
    /// source/bundle name sets, any .mat names found in the
    /// bundle directory, the matc version used, and the
    /// post-recompile changed/dirty bundle names.
    public static func freshnessIssues(
        sourceNames: [String],
        bundleNames: [String],
        bundleSourceNames: [String] = [],
        matcVersion: Int = matcMaterialVersion,
        changedAfterRecompile: [String] = [],
        dirtyAfterRecompile: [String] = []
    ) -> [FreshnessIssue] {
        var issues: [FreshnessIssue] = []
        if matcVersion != matcMaterialVersion {
            issues.append(.matcVersionMismatch(
                expected: matcMaterialVersion, actual: matcVersion
            ))
        }
        let sources = Set(sourceNames)
        let bundles = Set(bundleNames)
        for name in catalog where sources.contains(name)
            && !bundles.contains(name) {
            issues.append(.missingBundle(name))
        }
        for name in bundleNames.sorted() where !sources.contains(name) {
            issues.append(.orphanBundle(name))
        }
        for name in bundleSourceNames.sorted() {
            issues.append(.duplicateSourceInBundle(name))
        }
        for name in changedAfterRecompile.sorted() {
            issues.append(.staleBundle(name))
        }
        for name in dirtyAfterRecompile.sorted() {
            issues.append(.dirtyBundle(name))
        }
        return issues
    }

    /// The gate passes only with zero issues — Android fails
    /// the build (exit 1) on the first stale/missing bundle.
    public static func freshnessGatePasses(
        _ issues: [FreshnessIssue]
    ) -> Bool {
        issues.isEmpty
    }
}
