// Pure-Swift procedural geometry generator and species catalog for Second Life system trees
// (`PCode.tree`, `PCode.newTree`) and grass patches (`PCode.grass`).
//
// Geometry is generated in unit local space (`[-0.5, +0.5]` along X, Y, Z) so identical tree
// species and detail tiers share cached GPU buffers and qualify for Filament hardware instancing.
// Free of UIKit and Metal imports so it compiles and tests in SwiftPM (`LinkpointCore`).

import Foundation
import simd

/// Silhouette archetype for procedural system tree generation.
enum FoliageCanopyStyle: Equatable, Hashable {
    case conifer
    case deciduous
    case palm
    case bush
    case aquatic
}

/// Deterministic morphological and appearance specification for a Second Life system tree species.
struct TreeSpeciesSpec: Equatable {
    let speciesId: Int
    let name: String
    let canopyStyle: FoliageCanopyStyle
    let trunkBaseRadius: Float
    let trunkTopRadius: Float
    let trunkHeightFraction: Float
    let maxBranchDepth: Int
    let branchSpread: Float
    let canopyStartFraction: Float
    let canopySpread: Float
    let highDetailCards: Int
    let trunkColor: SIMD4<Float>
    let foliageColor: SIMD4<Float>
}

/// Deterministic morphological and appearance specification for a Second Life system grass species.
struct GrassSpeciesSpec: Equatable {
    let speciesId: Int
    let name: String
    let bladeHeightFraction: Float
    let bladeWidth: Float
    let highDetailClusters: Int
    let grassColor: SIMD4<Float>
}

enum FoliageMeshGenerator {
    static let faceTrunk: Int = 0
    static let faceFoliage: Int = 1
    static let faceGrass: Int = 0

    static let treeFaceCount: Int = 2
    static let grassFaceCount: Int = 1

    static let defaultTreeSpeciesId: Int = 0
    static let defaultGrassSpeciesId: Int = 0

    /// Alpha cutout threshold for foliage cards and grass blades (matches `prim_lit_mask`).
    static let foliageAlphaCutoff: Float = 0.5

    /// Strict per-LOD vertex caps (`0 = lowest`, `3 = highest`).
    static let maxVerticesByTier: [Int] = [64, 160, 320, 512]

    /// Strict per-LOD triangle caps (`0 = lowest`, `3 = highest`).
    static let maxTrianglesByTier: [Int] = [48, 128, 256, 420]

    static let maxLocalTerrainZOffset: Float = 4.0
    private static let minScaleEps: Float = 1e-4
    private static let twoPi: Float = Float.pi * 2.0

    /// Standard Second Life `trees.xml` / `LLTreeSpecies` catalog (`0..20`).
    static let treeSpeciesCatalog: [Int: TreeSpeciesSpec] = {
        let specs: [TreeSpeciesSpec] = [
            TreeSpeciesSpec(
                speciesId: 0, name: "Pine 1", canopyStyle: .conifer,
                trunkBaseRadius: 0.075, trunkTopRadius: 0.015, trunkHeightFraction: 0.88,
                maxBranchDepth: 1, branchSpread: 0.24, canopyStartFraction: 0.22,
                canopySpread: 0.42, highDetailCards: 14,
                trunkColor: SIMD4<Float>(0.36, 0.25, 0.16, 1),
                foliageColor: SIMD4<Float>(0.18, 0.36, 0.20, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 1, name: "Oak", canopyStyle: .deciduous,
                trunkBaseRadius: 0.11, trunkTopRadius: 0.035, trunkHeightFraction: 0.62,
                maxBranchDepth: 2, branchSpread: 0.34, canopyStartFraction: 0.42,
                canopySpread: 0.48, highDetailCards: 16,
                trunkColor: SIMD4<Float>(0.38, 0.28, 0.19, 1),
                foliageColor: SIMD4<Float>(0.24, 0.46, 0.20, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 2, name: "Tropical Bush 1", canopyStyle: .bush,
                trunkBaseRadius: 0.06, trunkTopRadius: 0.02, trunkHeightFraction: 0.40,
                maxBranchDepth: 1, branchSpread: 0.28, canopyStartFraction: 0.12,
                canopySpread: 0.46, highDetailCards: 12,
                trunkColor: SIMD4<Float>(0.35, 0.26, 0.17, 1),
                foliageColor: SIMD4<Float>(0.20, 0.50, 0.22, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 3, name: "Palm 1", canopyStyle: .palm,
                trunkBaseRadius: 0.065, trunkTopRadius: 0.032, trunkHeightFraction: 0.84,
                maxBranchDepth: 0, branchSpread: 0.10, canopyStartFraction: 0.78,
                canopySpread: 0.46, highDetailCards: 10,
                trunkColor: SIMD4<Float>(0.47, 0.37, 0.26, 1),
                foliageColor: SIMD4<Float>(0.26, 0.52, 0.21, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 4, name: "Dogwood", canopyStyle: .deciduous,
                trunkBaseRadius: 0.08, trunkTopRadius: 0.025, trunkHeightFraction: 0.58,
                maxBranchDepth: 2, branchSpread: 0.30, canopyStartFraction: 0.38,
                canopySpread: 0.44, highDetailCards: 14,
                trunkColor: SIMD4<Float>(0.42, 0.34, 0.27, 1),
                foliageColor: SIMD4<Float>(0.76, 0.82, 0.72, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 5, name: "Tropical Bush 2", canopyStyle: .bush,
                trunkBaseRadius: 0.055, trunkTopRadius: 0.02, trunkHeightFraction: 0.36,
                maxBranchDepth: 1, branchSpread: 0.30, canopyStartFraction: 0.10,
                canopySpread: 0.48, highDetailCards: 14,
                trunkColor: SIMD4<Float>(0.34, 0.25, 0.16, 1),
                foliageColor: SIMD4<Float>(0.18, 0.47, 0.24, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 6, name: "Palm 2", canopyStyle: .palm,
                trunkBaseRadius: 0.058, trunkTopRadius: 0.028, trunkHeightFraction: 0.88,
                maxBranchDepth: 0, branchSpread: 0.10, canopyStartFraction: 0.80,
                canopySpread: 0.48, highDetailCards: 12,
                trunkColor: SIMD4<Float>(0.50, 0.40, 0.29, 1),
                foliageColor: SIMD4<Float>(0.24, 0.49, 0.20, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 7, name: "Cypress 1", canopyStyle: .conifer,
                trunkBaseRadius: 0.065, trunkTopRadius: 0.014, trunkHeightFraction: 0.92,
                maxBranchDepth: 1, branchSpread: 0.14, canopyStartFraction: 0.16,
                canopySpread: 0.26, highDetailCards: 12,
                trunkColor: SIMD4<Float>(0.34, 0.24, 0.16, 1),
                foliageColor: SIMD4<Float>(0.16, 0.34, 0.19, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 8, name: "Cypress 2", canopyStyle: .conifer,
                trunkBaseRadius: 0.07, trunkTopRadius: 0.016, trunkHeightFraction: 0.90,
                maxBranchDepth: 1, branchSpread: 0.17, canopyStartFraction: 0.18,
                canopySpread: 0.31, highDetailCards: 12,
                trunkColor: SIMD4<Float>(0.36, 0.26, 0.17, 1),
                foliageColor: SIMD4<Float>(0.19, 0.38, 0.21, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 9, name: "Pine 2", canopyStyle: .conifer,
                trunkBaseRadius: 0.085, trunkTopRadius: 0.018, trunkHeightFraction: 0.86,
                maxBranchDepth: 1, branchSpread: 0.28, canopyStartFraction: 0.20,
                canopySpread: 0.45, highDetailCards: 14,
                trunkColor: SIMD4<Float>(0.38, 0.26, 0.16, 1),
                foliageColor: SIMD4<Float>(0.16, 0.33, 0.18, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 10, name: "Plumeria", canopyStyle: .deciduous,
                trunkBaseRadius: 0.075, trunkTopRadius: 0.028, trunkHeightFraction: 0.52,
                maxBranchDepth: 2, branchSpread: 0.32, canopyStartFraction: 0.36,
                canopySpread: 0.45, highDetailCards: 14,
                trunkColor: SIMD4<Float>(0.46, 0.39, 0.31, 1),
                foliageColor: SIMD4<Float>(0.32, 0.54, 0.26, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 11, name: "Winter Pine 1", canopyStyle: .conifer,
                trunkBaseRadius: 0.075, trunkTopRadius: 0.015, trunkHeightFraction: 0.88,
                maxBranchDepth: 1, branchSpread: 0.24, canopyStartFraction: 0.22,
                canopySpread: 0.42, highDetailCards: 14,
                trunkColor: SIMD4<Float>(0.34, 0.26, 0.20, 1),
                foliageColor: SIMD4<Float>(0.58, 0.68, 0.64, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 12, name: "Winter Aspen", canopyStyle: .deciduous,
                trunkBaseRadius: 0.072, trunkTopRadius: 0.022, trunkHeightFraction: 0.76,
                maxBranchDepth: 2, branchSpread: 0.26, canopyStartFraction: 0.44,
                canopySpread: 0.38, highDetailCards: 12,
                trunkColor: SIMD4<Float>(0.76, 0.74, 0.70, 1),
                foliageColor: SIMD4<Float>(0.72, 0.76, 0.74, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 13, name: "Winter Pine 2", canopyStyle: .conifer,
                trunkBaseRadius: 0.085, trunkTopRadius: 0.018, trunkHeightFraction: 0.86,
                maxBranchDepth: 1, branchSpread: 0.28, canopyStartFraction: 0.20,
                canopySpread: 0.45, highDetailCards: 14,
                trunkColor: SIMD4<Float>(0.35, 0.27, 0.21, 1),
                foliageColor: SIMD4<Float>(0.62, 0.72, 0.68, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 14, name: "Eucalyptus", canopyStyle: .deciduous,
                trunkBaseRadius: 0.082, trunkTopRadius: 0.026, trunkHeightFraction: 0.72,
                maxBranchDepth: 2, branchSpread: 0.30, canopyStartFraction: 0.40,
                canopySpread: 0.44, highDetailCards: 14,
                trunkColor: SIMD4<Float>(0.56, 0.50, 0.42, 1),
                foliageColor: SIMD4<Float>(0.34, 0.49, 0.39, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 15, name: "Fern", canopyStyle: .bush,
                trunkBaseRadius: 0.035, trunkTopRadius: 0.015, trunkHeightFraction: 0.22,
                maxBranchDepth: 0, branchSpread: 0.12, canopyStartFraction: 0.05,
                canopySpread: 0.48, highDetailCards: 10,
                trunkColor: SIMD4<Float>(0.28, 0.24, 0.14, 1),
                foliageColor: SIMD4<Float>(0.22, 0.48, 0.18, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 16, name: "Eelgrass", canopyStyle: .aquatic,
                trunkBaseRadius: 0.025, trunkTopRadius: 0.010, trunkHeightFraction: 0.20,
                maxBranchDepth: 0, branchSpread: 0.08, canopyStartFraction: 0.0,
                canopySpread: 0.36, highDetailCards: 10,
                trunkColor: SIMD4<Float>(0.20, 0.34, 0.18, 1),
                foliageColor: SIMD4<Float>(0.18, 0.42, 0.24, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 17, name: "Sea Sword", canopyStyle: .aquatic,
                trunkBaseRadius: 0.030, trunkTopRadius: 0.012, trunkHeightFraction: 0.22,
                maxBranchDepth: 0, branchSpread: 0.10, canopyStartFraction: 0.0,
                canopySpread: 0.40, highDetailCards: 10,
                trunkColor: SIMD4<Float>(0.18, 0.32, 0.18, 1),
                foliageColor: SIMD4<Float>(0.16, 0.44, 0.28, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 18, name: "Kelp 1", canopyStyle: .aquatic,
                trunkBaseRadius: 0.028, trunkTopRadius: 0.012, trunkHeightFraction: 0.35,
                maxBranchDepth: 0, branchSpread: 0.08, canopyStartFraction: 0.0,
                canopySpread: 0.34, highDetailCards: 10,
                trunkColor: SIMD4<Float>(0.25, 0.30, 0.14, 1),
                foliageColor: SIMD4<Float>(0.28, 0.38, 0.16, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 19, name: "Beach Grass 1", canopyStyle: .aquatic,
                trunkBaseRadius: 0.025, trunkTopRadius: 0.010, trunkHeightFraction: 0.16,
                maxBranchDepth: 0, branchSpread: 0.08, canopyStartFraction: 0.0,
                canopySpread: 0.42, highDetailCards: 10,
                trunkColor: SIMD4<Float>(0.45, 0.42, 0.24, 1),
                foliageColor: SIMD4<Float>(0.50, 0.54, 0.28, 1)
            ),
            TreeSpeciesSpec(
                speciesId: 20, name: "Kelp 2", canopyStyle: .aquatic,
                trunkBaseRadius: 0.030, trunkTopRadius: 0.014, trunkHeightFraction: 0.38,
                maxBranchDepth: 0, branchSpread: 0.10, canopyStartFraction: 0.0,
                canopySpread: 0.38, highDetailCards: 12,
                trunkColor: SIMD4<Float>(0.24, 0.29, 0.14, 1),
                foliageColor: SIMD4<Float>(0.26, 0.36, 0.15, 1)
            ),
        ]
        var map: [Int: TreeSpeciesSpec] = [:]
        for spec in specs {
            map[spec.speciesId] = spec
        }
        return map
    }()

    /// Standard Second Life `grass.xml` catalog (`0..5`).
    static let grassSpeciesCatalog: [Int: GrassSpeciesSpec] = {
        let specs: [GrassSpeciesSpec] = [
            GrassSpeciesSpec(
                speciesId: 0, name: "Grass 0", bladeHeightFraction: 0.72, bladeWidth: 0.26,
                highDetailClusters: 9, grassColor: SIMD4<Float>(0.28, 0.48, 0.19, 1)
            ),
            GrassSpeciesSpec(
                speciesId: 1, name: "Grass 1", bladeHeightFraction: 0.80, bladeWidth: 0.28,
                highDetailClusters: 10, grassColor: SIMD4<Float>(0.32, 0.52, 0.21, 1)
            ),
            GrassSpeciesSpec(
                speciesId: 2, name: "Grass 2", bladeHeightFraction: 0.92, bladeWidth: 0.25,
                highDetailClusters: 10, grassColor: SIMD4<Float>(0.36, 0.50, 0.22, 1)
            ),
            GrassSpeciesSpec(
                speciesId: 3, name: "Grass 3", bladeHeightFraction: 0.86, bladeWidth: 0.27,
                highDetailClusters: 9, grassColor: SIMD4<Float>(0.46, 0.49, 0.23, 1)
            ),
            GrassSpeciesSpec(
                speciesId: 4, name: "Grass 4", bladeHeightFraction: 0.96, bladeWidth: 0.28,
                highDetailClusters: 11, grassColor: SIMD4<Float>(0.25, 0.46, 0.18, 1)
            ),
            GrassSpeciesSpec(
                speciesId: 5, name: "Undergrowth 1", bladeHeightFraction: 0.88, bladeWidth: 0.34,
                highDetailClusters: 10, grassColor: SIMD4<Float>(0.22, 0.41, 0.17, 1)
            ),
        ]
        var map: [Int: GrassSpeciesSpec] = [:]
        for spec in specs {
            map[spec.speciesId] = spec
        }
        return map
    }()

    /// Resolve a tree species specification, falling back to `defaultTreeSpeciesId` for unknown IDs.
    static func treeSpecies(_ speciesId: Int?) -> TreeSpeciesSpec {
        if let id = speciesId, let spec = treeSpeciesCatalog[id] {
            return spec
        }
        return treeSpeciesCatalog[defaultTreeSpeciesId]!
    }

    /// Resolve a grass species specification, falling back to `defaultGrassSpeciesId` for unknown IDs.
    static func grassSpecies(_ speciesId: Int?) -> GrassSpeciesSpec {
        if let id = speciesId, let spec = grassSpeciesCatalog[id] {
            return spec
        }
        return grassSpeciesCatalog[defaultGrassSpeciesId]!
    }

    /// Normalize a wire species byte for cache keys so unknown IDs collapse onto the shared fallback mesh.
    static func normalizedSpeciesId(pcode: Int, speciesId: Int?) -> Int {
        if PCode.isTree(pcode) {
            return treeSpecies(speciesId).speciesId
        }
        if PCode.isGrass(pcode) {
            return grassSpecies(speciesId).speciesId
        }
        return 0
    }

    /// True when `faceIndex` on a foliage object represents alpha-masked foliage cards or grass blades.
    static func isFoliageCardFace(pcode: Int, faceIndex: Int) -> Bool {
        if PCode.isTree(pcode) {
            return faceIndex == faceFoliage
        }
        if PCode.isGrass(pcode) {
            return faceIndex == faceGrass
        }
        return false
    }

    /// Resolve effective `WorldPrimFaceAppearance` for a foliage face, honoring any explicit non-blank
    /// texture or non-white tint on `prim` and otherwise supplying the species default tint.
    static func defaultFaceAppearance(for prim: WorldRenderPrim, faceIndex: Int) -> WorldPrimFaceAppearance {
        if let existing = prim.faceAppearances[faceIndex],
           existing.textureId != nil || !isDefaultWhiteTint(existing.color) {
            var resolved = existing
            if isFoliageCardFace(pcode: prim.pcode, faceIndex: faceIndex), resolved.alphaMode == .opaque {
                resolved.alphaMode = .mask
                resolved.alphaCutoff = foliageAlphaCutoff
            }
            return resolved
        }
        let color: SIMD4<Float>
        if PCode.isTree(prim.pcode) {
            let spec = treeSpecies(prim.treeSpecies)
            color = faceIndex == faceTrunk ? spec.trunkColor : spec.foliageColor
        } else if PCode.isGrass(prim.pcode) {
            color = grassSpecies(prim.treeSpecies).grassColor
        } else {
            color = SIMD4<Float>(1, 1, 1, 1)
        }
        let isCard = isFoliageCardFace(pcode: prim.pcode, faceIndex: faceIndex)
        return WorldPrimFaceAppearance(
            faceIndex: faceIndex,
            textureId: prim.defaultTextureId,
            color: color,
            alphaMode: isCard ? .mask : .opaque,
            alphaCutoff: foliageAlphaCutoff,
            doubleSided: isCard
        )
    }

    /// Generate procedural `WorldBuiltSubmesh` geometry for a system tree or grass `WorldRenderPrim`.
    static func build(
        for prim: WorldRenderPrim,
        detailTier: Int = 3,
        sampleTerrainHeight: ((Float, Float) -> Float?)? = nil
    ) -> [WorldBuiltSubmesh] {
        if PCode.isTree(prim.pcode) {
            return buildTree(speciesId: prim.treeSpecies, detailTier: detailTier)
        }
        if PCode.isGrass(prim.pcode) {
            return buildGrass(
                speciesId: prim.treeSpecies,
                position: prim.position,
                rotation: prim.rotation,
                scale: prim.scale,
                detailTier: detailTier,
                sampleTerrainHeight: sampleTerrainHeight
            )
        }
        return []
    }

    /// Generate multi-face procedural tree geometry (`faceTrunk = 0`, `faceFoliage = 1`) in unit
    /// local space `[-0.5, +0.5]` within strict per-LOD vertex and triangle caps.
    static func buildTree(speciesId: Int?, detailTier: Int = 3) -> [WorldBuiltSubmesh] {
        let tier = min(max(detailTier, 0), 3)
        let spec = treeSpecies(speciesId)
        let maxVerts = maxVerticesByTier[tier]
        let maxTris = maxTrianglesByTier[tier]

        var trunkBuilder = FaceBuilder(faceIndex: faceTrunk, defaultColor: spec.trunkColor)
        var foliageBuilder = FaceBuilder(faceIndex: faceFoliage, defaultColor: spec.foliageColor)
        var rng = DeterministicRng(seed: spec.speciesId &* 7919 &+ 104729)

        let trunkSides: Int
        let trunkRings: Int
        switch tier {
        case 0:
            trunkSides = 4
            trunkRings = 2
        case 1:
            trunkSides = 5
            trunkRings = 3
        case 2:
            trunkSides = 6
            trunkRings = 4
        default:
            trunkSides = 8
            trunkRings = 5
        }

        let trunkBaseZ: Float = -0.5
        let trunkTopZ: Float = -0.5 + min(max(spec.trunkHeightFraction, 0.15), 0.96)
        let palmLeanX: Float = spec.canopyStyle == .palm ? 0.08 : 0.0

        addTaperedTube(
            builder: &trunkBuilder,
            start: SIMD3<Float>(0, 0, trunkBaseZ),
            end: SIMD3<Float>(palmLeanX, 0, trunkTopZ),
            baseRadius: spec.trunkBaseRadius,
            topRadius: spec.trunkTopRadius,
            sides: trunkSides,
            rings: trunkRings,
            curveAmount: spec.canopyStyle == .palm ? 0.05 : 0.0
        )

        let tierBranchLimit = tier == 0 ? 0 : (tier <= 2 ? 1 : 2)
        let branchDepth = min(spec.maxBranchDepth, tierBranchLimit)
        let primaryBranchCount: Int
        if branchDepth <= 0 {
            primaryBranchCount = 0
        } else if tier == 1 {
            primaryBranchCount = 3
        } else if tier == 2 {
            primaryBranchCount = 4
        } else {
            primaryBranchCount = 5
        }
        var branchTips: [SIMD3<Float>] = []
        branchTips.reserveCapacity(primaryBranchCount * 2 + 1)
        let branchSides = tier >= 3 ? 4 : 3

        for b in 0 ..< primaryBranchCount {
            let frac: Float = primaryBranchCount == 1
                ? 0.65
                : 0.45 + 0.42 * (Float(b) / Float(primaryBranchCount - 1))
            let originZ = trunkBaseZ + (trunkTopZ - trunkBaseZ) * frac
            let angle = Float(b) * (twoPi / Float(primaryBranchCount)) + rng.nextFloat() * 0.45
            let reach = spec.branchSpread * (1.0 - 0.25 * frac)
            let rise: Float
            switch spec.canopyStyle {
            case .conifer:
                rise = -0.04
            case .bush:
                rise = 0.14
            default:
                rise = 0.16 + rng.nextFloat() * 0.08
            }
            let start = SIMD3<Float>(0, 0, originZ)
            let tip = SIMD3<Float>(
                clamp(cos(angle) * reach, -0.46, 0.46),
                clamp(sin(angle) * reach, -0.46, 0.46),
                clamp(originZ + rise, -0.45, 0.46)
            )
            let bRad = spec.trunkBaseRadius * max(0.42 - 0.15 * frac, 0.012)
            if canFit(trunkBuilder, foliageBuilder, addVerts: (branchSides + 1) * 2, addTris: branchSides * 2, maxVerts: maxVerts, maxTris: maxTris) {
                addTaperedTube(
                    builder: &trunkBuilder,
                    start: start,
                    end: tip,
                    baseRadius: bRad,
                    topRadius: bRad * 0.35,
                    sides: branchSides,
                    rings: 2
                )
                branchTips.append(tip)

                if branchDepth >= 2 {
                    let subAngle = angle + (b % 2 == 0 ? 0.65 : -0.65)
                    let subMid = (start + tip) * 0.55
                    let subTip = SIMD3<Float>(
                        clamp(subMid.x + cos(subAngle) * reach * 0.55, -0.46, 0.46),
                        clamp(subMid.y + sin(subAngle) * reach * 0.55, -0.46, 0.46),
                        clamp(subMid.z + 0.10, -0.45, 0.47)
                    )
                    if canFit(trunkBuilder, foliageBuilder, addVerts: (branchSides + 1) * 2, addTris: branchSides * 2, maxVerts: maxVerts, maxTris: maxTris) {
                        addTaperedTube(
                            builder: &trunkBuilder,
                            start: subMid,
                            end: subTip,
                            baseRadius: bRad * 0.55,
                            topRadius: bRad * 0.22,
                            sides: branchSides,
                            rings: 2
                        )
                        branchTips.append(subTip)
                    }
                }
            }
        }

        let targetCards: Int
        switch tier {
        case 0: targetCards = 2
        case 1: targetCards = min(spec.highDetailCards, 4)
        case 2: targetCards = min(spec.highDetailCards, 8)
        default: targetCards = spec.highDetailCards
        }
        let canopyBottomZ: Float = -0.5 + clamp(spec.canopyStartFraction, 0, 0.85)
        let canopyTopZ: Float = 0.5

        switch spec.canopyStyle {
        case .conifer:
            emitConiferCards(&foliageBuilder, trunkBuilder, spec, targetCards, canopyBottomZ, canopyTopZ, &rng, maxVerts, maxTris)
        case .palm:
            emitPalmCards(&foliageBuilder, trunkBuilder, spec, targetCards, SIMD3<Float>(palmLeanX, 0, trunkTopZ), maxVerts, maxTris)
        case .bush:
            emitBushCards(&foliageBuilder, trunkBuilder, spec, targetCards, canopyBottomZ, canopyTopZ, &rng, maxVerts, maxTris)
        case .aquatic:
            emitAquaticCards(&foliageBuilder, trunkBuilder, spec, targetCards, &rng, maxVerts, maxTris)
        case .deciduous:
            emitDeciduousCards(&foliageBuilder, trunkBuilder, spec, targetCards, canopyBottomZ, canopyTopZ, branchTips, &rng, maxVerts, maxTris)
        }

        var faces: [WorldBuiltSubmesh] = []
        if trunkBuilder.indexCount > 0 {
            faces.append(trunkBuilder.build())
        }
        if foliageBuilder.indexCount > 0 {
            faces.append(foliageBuilder.build())
        }
        return faces
    }

    /// Generate crossed double-sided grass blade clusters on `faceGrass` (`0`) in unit local space.
    /// When `sampleTerrainHeight` is nil, generates a shared unit-space grass mesh suitable for
    /// hardware instancing across all grass patches of the same species and detail tier.
    static func buildGrass(
        speciesId: Int?,
        position: SIMD3<Float> = .zero,
        rotation: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
        scale: SIMD3<Float> = SIMD3<Float>(1, 1, 1),
        detailTier: Int = 3,
        sampleTerrainHeight: ((Float, Float) -> Float?)? = nil
    ) -> [WorldBuiltSubmesh] {
        let tier = min(max(detailTier, 0), 3)
        let spec = grassSpecies(speciesId)
        let maxVerts = maxVerticesByTier[tier]
        let maxTris = maxTrianglesByTier[tier]

        let clusterCount: Int
        switch tier {
        case 0: clusterCount = 2
        case 1: clusterCount = min(spec.highDetailClusters, 4)
        case 2: clusterCount = min(spec.highDetailClusters, 7)
        default: clusterCount = spec.highDetailClusters
        }
        var builder = FaceBuilder(faceIndex: faceGrass, defaultColor: spec.grassColor)
        var rng = DeterministicRng(seed: spec.speciesId &* 3571 &+ 29173)
        let scaleX = max(abs(scale.x), minScaleEps)
        let scaleY = max(abs(scale.y), minScaleEps)
        let scaleZ = max(abs(scale.z), minScaleEps)

        for i in 0 ..< clusterCount {
            if builder.vertexCount + 16 > maxVerts || builder.triangleCount + 8 > maxTris {
                break
            }
            let lx: Float
            let ly: Float
            if i == 0 {
                lx = 0
                ly = 0
            } else {
                let angle = Float(i) * 2.3999632 + rng.nextFloat() * 0.35
                let dist = min(0.14 + 0.30 * sqrt(Float(i) / Float(clusterCount)), 0.42)
                lx = cos(angle) * dist
                ly = sin(angle) * dist
            }
            let baseZ = computeGrassLocalBaseZ(
                position: position,
                rotation: rotation,
                localX: lx,
                localY: ly,
                scaleX: scaleX,
                scaleY: scaleY,
                scaleZ: scaleZ,
                sampleHeight: sampleTerrainHeight
            )
            let bladeHeight = spec.bladeHeightFraction * (0.80 + rng.nextFloat() * 0.32)
            let halfW = clamp(spec.bladeWidth * (0.85 + rng.nextFloat() * 0.30) * 0.5, 0.04, 0.24)
            let yaw = rng.nextFloat() * Float.pi

            addDoubleSidedCard(
                builder: &builder,
                center: SIMD3<Float>(lx, ly, baseZ + bladeHeight * 0.5),
                right: SIMD3<Float>(cos(yaw) * halfW, sin(yaw) * halfW, 0),
                up: SIMD3<Float>(0, 0, bladeHeight * 0.5)
            )
            let yaw2 = yaw + Float.pi * 0.5
            addDoubleSidedCard(
                builder: &builder,
                center: SIMD3<Float>(lx, ly, baseZ + bladeHeight * 0.5),
                right: SIMD3<Float>(cos(yaw2) * halfW, sin(yaw2) * halfW, 0),
                up: SIMD3<Float>(0, 0, bladeHeight * 0.5)
            )
        }
        return builder.indexCount > 0 ? [builder.build()] : []
    }

    private static func computeGrassLocalBaseZ(
        position: SIMD3<Float>,
        rotation: simd_quatf,
        localX: Float,
        localY: Float,
        scaleX: Float,
        scaleY: Float,
        scaleZ: Float,
        sampleHeight: ((Float, Float) -> Float?)?
    ) -> Float {
        guard let sampleHeight else { return -0.5 }
        let localOffset = SIMD3<Float>(localX * scaleX, localY * scaleY, 0)
        let worldOffset = rotation.act(localOffset)
        let wx = position.x + worldOffset.x
        let wy = position.y + worldOffset.y
        guard let terrainZ = sampleHeight(wx, wy), terrainZ.isFinite else { return -0.5 }
        let localDeltaZ = clamp((terrainZ - position.z) / scaleZ, -maxLocalTerrainZOffset, maxLocalTerrainZOffset)
        return localDeltaZ.isFinite ? localDeltaZ : -0.5
    }

    private static func emitConiferCards(
        _ foliage: inout FaceBuilder,
        _ trunk: FaceBuilder,
        _ spec: TreeSpeciesSpec,
        _ targetCards: Int,
        _ canopyBottomZ: Float,
        _ canopyTopZ: Float,
        _ rng: inout DeterministicRng,
        _ maxVerts: Int,
        _ maxTris: Int
    ) {
        let layers = max(1, targetCards / 2)
        for layer in 0 ..< layers {
            let t: Float = layers == 1 ? 0.5 : Float(layer) / Float(layers - 1)
            let z = canopyBottomZ + (canopyTopZ - canopyBottomZ) * (0.12 + 0.80 * t)
            let layerRadius = max(spec.canopySpread * (1.0 - 0.72 * t), 0.10)
            let cardHalfH = clamp((canopyTopZ - canopyBottomZ) / Float(layers + 1) * 0.85, 0.08, 0.34)
            let baseYaw = Float(layer) * 1.1 + rng.nextFloat() * 0.3
            for c in 0 ..< 2 {
                guard canFit(trunk, foliage, addVerts: 8, addTris: 4, maxVerts: maxVerts, maxTris: maxTris) else { return }
                let yaw = baseYaw + Float(c) * Float.pi * 0.5
                addDoubleSidedCard(
                    builder: &foliage,
                    center: SIMD3<Float>(0, 0, clamp(z, -0.42, 0.44)),
                    right: SIMD3<Float>(cos(yaw) * layerRadius, sin(yaw) * layerRadius, 0),
                    up: SIMD3<Float>(0, 0, cardHalfH)
                )
            }
        }
    }

    private static func emitPalmCards(
        _ foliage: inout FaceBuilder,
        _ trunk: FaceBuilder,
        _ spec: TreeSpeciesSpec,
        _ targetCards: Int,
        _ crownCenter: SIMD3<Float>,
        _ maxVerts: Int,
        _ maxTris: Int
    ) {
        let fronds = max(2, targetCards)
        for i in 0 ..< fronds {
            guard canFit(trunk, foliage, addVerts: 8, addTris: 4, maxVerts: maxVerts, maxTris: maxTris) else { return }
            let angle = Float(i) * (twoPi / Float(fronds))
            let droop: Float = i % 2 == 0 ? -0.05 : 0.04
            let length = spec.canopySpread * 0.92
            let center = SIMD3<Float>(
                clamp(crownCenter.x + cos(angle) * length * 0.5, -0.45, 0.45),
                clamp(crownCenter.y + sin(angle) * length * 0.5, -0.45, 0.45),
                clamp(crownCenter.z + droop, -0.42, 0.46)
            )
            let radial = SIMD3<Float>(cos(angle) * (length * 0.5), sin(angle) * (length * 0.5), droop * 0.5)
            let tangent = SIMD3<Float>(-sin(angle) * 0.11, cos(angle) * 0.11, 0.06)
            addDoubleSidedCard(builder: &foliage, center: center, right: radial, up: tangent)
        }
    }

    private static func emitBushCards(
        _ foliage: inout FaceBuilder,
        _ trunk: FaceBuilder,
        _ spec: TreeSpeciesSpec,
        _ targetCards: Int,
        _ canopyBottomZ: Float,
        _ canopyTopZ: Float,
        _ rng: inout DeterministicRng,
        _ maxVerts: Int,
        _ maxTris: Int
    ) {
        let centerZ = (canopyBottomZ + canopyTopZ) * 0.5
        let halfH = clamp((canopyTopZ - canopyBottomZ) * 0.46, 0.12, 0.44)
        for i in 0 ..< max(2, targetCards) {
            guard canFit(trunk, foliage, addVerts: 8, addTris: 4, maxVerts: maxVerts, maxTris: maxTris) else { return }
            let angle = Float(i) * 2.3999632 + rng.nextFloat() * 0.3
            let offsetDist: Float = i < 2 ? 0 : spec.canopySpread * 0.34 * rng.nextFloat()
            let cardW = spec.canopySpread * (i < 2 ? 0.92 : 0.58)
            let cardH = halfH * (i < 2 ? 0.95 : 0.68 + rng.nextFloat() * 0.25)
            let yaw = angle + Float.pi * 0.25
            addDoubleSidedCard(
                builder: &foliage,
                center: SIMD3<Float>(
                    clamp(cos(angle) * offsetDist, -0.36, 0.36),
                    clamp(sin(angle) * offsetDist, -0.36, 0.36),
                    clamp(centerZ + (rng.nextFloat() - 0.5) * 0.14, -0.38, 0.42)
                ),
                right: SIMD3<Float>(cos(yaw) * cardW, sin(yaw) * cardW, 0),
                up: SIMD3<Float>(0, 0, cardH)
            )
        }
    }

    private static func emitAquaticCards(
        _ foliage: inout FaceBuilder,
        _ trunk: FaceBuilder,
        _ spec: TreeSpeciesSpec,
        _ targetCards: Int,
        _ rng: inout DeterministicRng,
        _ maxVerts: Int,
        _ maxTris: Int
    ) {
        let count = max(2, targetCards)
        for i in 0 ..< count {
            guard canFit(trunk, foliage, addVerts: 8, addTris: 4, maxVerts: maxVerts, maxTris: maxTris) else { return }
            let angle = Float(i) * (Float.pi / Float(count)) + rng.nextFloat() * 0.2
            let offsetR: Float = i < 2 ? 0 : spec.canopySpread * 0.36 * rng.nextFloat()
            let halfW = spec.canopySpread * (0.45 + 0.25 * rng.nextFloat())
            let halfH = 0.42 + 0.06 * rng.nextFloat()
            addDoubleSidedCard(
                builder: &foliage,
                center: SIMD3<Float>(
                    clamp(cos(angle * 2) * offsetR, -0.34, 0.34),
                    clamp(sin(angle * 2) * offsetR, -0.34, 0.34),
                    -0.5 + halfH
                ),
                right: SIMD3<Float>(cos(angle) * halfW, sin(angle) * halfW, 0),
                up: SIMD3<Float>(0, 0, halfH)
            )
        }
    }

    private static func emitDeciduousCards(
        _ foliage: inout FaceBuilder,
        _ trunk: FaceBuilder,
        _ spec: TreeSpeciesSpec,
        _ targetCards: Int,
        _ canopyBottomZ: Float,
        _ canopyTopZ: Float,
        _ branchTips: [SIMD3<Float>],
        _ rng: inout DeterministicRng,
        _ maxVerts: Int,
        _ maxTris: Int
    ) {
        let crownCenterZ = (canopyBottomZ + canopyTopZ) * 0.52
        let crownHalfH = clamp((canopyTopZ - canopyBottomZ) * 0.48, 0.14, 0.34)
        var emitted = 0

        for i in 0 ..< min(2, targetCards) {
            guard canFit(trunk, foliage, addVerts: 8, addTris: 4, maxVerts: maxVerts, maxTris: maxTris) else { return }
            let yaw = Float(i) * Float.pi * 0.5
            addDoubleSidedCard(
                builder: &foliage,
                center: SIMD3<Float>(0, 0, clamp(crownCenterZ, -0.35, 0.40)),
                right: SIMD3<Float>(cos(yaw) * spec.canopySpread * 0.85, sin(yaw) * spec.canopySpread * 0.85, 0),
                up: SIMD3<Float>(0, 0, crownHalfH)
            )
            emitted += 1
        }

        for tip in branchTips {
            if emitted >= targetCards { return }
            guard canFit(trunk, foliage, addVerts: 8, addTris: 4, maxVerts: maxVerts, maxTris: maxTris) else { return }
            let yaw = rng.nextFloat() * Float.pi
            let cardW = spec.canopySpread * 0.48
            let cardH = crownHalfH * 0.65
            addDoubleSidedCard(
                builder: &foliage,
                center: SIMD3<Float>(
                    clamp(tip.x, -0.36, 0.36),
                    clamp(tip.y, -0.36, 0.36),
                    clamp(tip.z + 0.04, -0.30, 0.42)
                ),
                right: SIMD3<Float>(cos(yaw) * cardW, sin(yaw) * cardW, 0),
                up: SIMD3<Float>(0, 0, cardH)
            )
            emitted += 1
        }

        while emitted < targetCards {
            guard canFit(trunk, foliage, addVerts: 8, addTris: 4, maxVerts: maxVerts, maxTris: maxTris) else { return }
            let angle = Float(emitted) * 2.3999632 + rng.nextFloat() * 0.35
            let radialDist = spec.canopySpread * (0.22 + 0.34 * rng.nextFloat())
            let z = canopyBottomZ + (canopyTopZ - canopyBottomZ) * (0.24 + 0.60 * rng.nextFloat())
            let cardW = spec.canopySpread * (0.42 + 0.20 * rng.nextFloat())
            let cardH = crownHalfH * (0.55 + 0.25 * rng.nextFloat())
            let yaw = angle + Float.pi * 0.35
            addDoubleSidedCard(
                builder: &foliage,
                center: SIMD3<Float>(
                    clamp(cos(angle) * radialDist, -0.38, 0.38),
                    clamp(sin(angle) * radialDist, -0.38, 0.38),
                    clamp(z, -0.32, 0.43)
                ),
                right: SIMD3<Float>(cos(yaw) * cardW, sin(yaw) * cardW, 0),
                up: SIMD3<Float>(0, 0, cardH)
            )
            emitted += 1
        }
    }

    private static func canFit(
        _ trunk: FaceBuilder,
        _ foliage: FaceBuilder,
        addVerts: Int,
        addTris: Int,
        maxVerts: Int,
        maxTris: Int
    ) -> Bool {
        trunk.vertexCount + foliage.vertexCount + addVerts <= maxVerts &&
            trunk.triangleCount + foliage.triangleCount + addTris <= maxTris
    }

    private static func addTaperedTube(
        builder: inout FaceBuilder,
        start: SIMD3<Float>,
        end: SIMD3<Float>,
        baseRadius: Float,
        topRadius: Float,
        sides: Int,
        rings: Int,
        curveAmount: Float = 0
    ) {
        let axis = end - start
        let axisLen = simd_length(axis)
        guard axisLen >= 1e-5 else { return }
        let dir = axis / axisLen
        let ref = abs(dir.z) < 0.92 ? SIMD3<Float>(0, 0, 1) : SIMD3<Float>(1, 0, 0)
        let rawT = simd_cross(dir, ref)
        let tLen = simd_length(rawT)
        let tangent = tLen > 1e-6 ? (rawT / tLen) : SIMD3<Float>(1, 0, 0)
        let rawB = simd_cross(dir, tangent)
        let bLen = simd_length(rawB)
        let bitangent = bLen > 1e-6 ? (rawB / bLen) : SIMD3<Float>(0, 1, 0)

        let ringStride = sides + 1
        let baseVertex = builder.vertexCount

        for r in 0 ..< rings {
            let v: Float = rings <= 1 ? 0 : Float(r) / Float(rings - 1)
            let rad = baseRadius + (topRadius - baseRadius) * v
            let curve = sin(v * Float.pi) * curveAmount
            let center = SIMD3<Float>(
                start.x + axis.x * v + curve,
                start.y + axis.y * v,
                start.z + axis.z * v
            )
            for s in 0 ... sides {
                let u = Float(s) / Float(sides)
                let theta = u * twoPi
                let ct = cos(theta)
                let st = sin(theta)
                let nRaw = tangent * ct + bitangent * st
                let nLen = max(simd_length(nRaw), 1e-6)
                let n = nRaw / nLen
                builder.addVertex(position: center + nRaw * rad, normal: n, uv: SIMD2<Float>(u, v))
            }
        }

        for r in 0 ..< (rings - 1) {
            let row0 = baseVertex + r * ringStride
            let row1 = baseVertex + (r + 1) * ringStride
            for s in 0 ..< sides {
                let i00 = UInt32(row0 + s)
                let i10 = UInt32(row0 + s + 1)
                let i01 = UInt32(row1 + s)
                let i11 = UInt32(row1 + s + 1)
                builder.addTriangle(i00, i10, i11)
                builder.addTriangle(i00, i11, i01)
            }
        }
    }

    private static func addDoubleSidedCard(
        builder: inout FaceBuilder,
        center: SIMD3<Float>,
        right: SIMD3<Float>,
        up: SIMD3<Float>
    ) {
        let rawN = simd_cross(right, up)
        let nLen = simd_length(rawN)
        let n = nLen > 1e-6 ? (rawN / nLen) : SIMD3<Float>(0, 0, 1)
        let bl = center - right - up
        let br = center + right - up
        let tr = center + right + up
        let tl = center - right + up

        let f0 = builder.addVertex(position: bl, normal: n, uv: SIMD2<Float>(0, 0))
        let f1 = builder.addVertex(position: br, normal: n, uv: SIMD2<Float>(1, 0))
        let f2 = builder.addVertex(position: tr, normal: n, uv: SIMD2<Float>(1, 1))
        let f3 = builder.addVertex(position: tl, normal: n, uv: SIMD2<Float>(0, 1))
        builder.addTriangle(f0, f1, f2)
        builder.addTriangle(f0, f2, f3)

        let b0 = builder.addVertex(position: bl, normal: -n, uv: SIMD2<Float>(0, 0))
        let b1 = builder.addVertex(position: br, normal: -n, uv: SIMD2<Float>(1, 0))
        let b2 = builder.addVertex(position: tr, normal: -n, uv: SIMD2<Float>(1, 1))
        let b3 = builder.addVertex(position: tl, normal: -n, uv: SIMD2<Float>(0, 1))
        builder.addTriangle(b0, b2, b1)
        builder.addTriangle(b0, b3, b2)
    }

    private static func isDefaultWhiteTint(_ color: SIMD4<Float>) -> Bool {
        abs(color.x - 1) < 1e-3 &&
            abs(color.y - 1) < 1e-3 &&
            abs(color.z - 1) < 1e-3 &&
            abs(color.w - 1) < 1e-3
    }

    private static func clamp(_ value: Float, _ lo: Float, _ hi: Float) -> Float {
        min(max(value, lo), hi)
    }

    private struct DeterministicRng {
        private var state: UInt32

        init(seed: Int) {
            let truncated = UInt32(truncatingIfNeeded: seed)
            state = truncated == 0 ? 0x6D2B_79F5 : truncated
        }

        mutating func nextFloat() -> Float {
            var x = state
            x ^= x << 13
            x ^= x >> 17
            x ^= x << 5
            state = x
            return Float(x >> 8) / 16_777_216.0
        }
    }

    private struct FaceBuilder {
        let faceIndex: Int
        let defaultColor: SIMD4<Float>
        private var vertices: [WorldLitVertex] = []
        private var indices: [UInt32] = []

        var vertexCount: Int { vertices.count }
        var indexCount: Int { indices.count }
        var triangleCount: Int { indices.count / 3 }

        @discardableResult
        mutating func addVertex(position: SIMD3<Float>, normal: SIMD3<Float>, uv: SIMD2<Float>) -> UInt32 {
            let idx = UInt32(vertices.count)
            vertices.append(WorldLitVertex(position: position, normal: normal, color: defaultColor, uv: uv))
            return idx
        }

        mutating func addTriangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
            indices.append(a)
            indices.append(b)
            indices.append(c)
        }

        func build() -> WorldBuiltSubmesh {
            WorldBuiltSubmesh(faceIndex: faceIndex, vertices: vertices, indices: indices)
        }
    }
}
