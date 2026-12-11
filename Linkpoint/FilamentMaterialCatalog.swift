// Linkpoint for iOS — Filament 1.81.0 v81 Metal material catalog & validator.
//
// Enumerates the 13 shared .filamat material packages compiled with matc 1.81.0
// (`--platform mobile --api metal --feature-level 1`), parses the Filament
// `MAT_VERS` binary chunk header (`SREV_TAM` little-endian tag + uint32 length
// + uint32 version), and validates every package through
// `FilamentVersion.canLoad(materialVersion:)` before handing bytes to the
// native Filament Metal host bridge.

import Foundation

/// Canonical set of 13 shared Filament 1.81.0 material packages bundled in the iOS app.
enum FilamentMaterialName: String, CaseIterable, Equatable, Hashable {
    case clouds
    case flat
    case particle
    case particleAdd = "particle_add"
    case prim
    case primBlend = "prim_blend"
    case primLit = "prim_lit"
    case primLitMask = "prim_lit_mask"
    case sky
    case stars
    case terrain
    case underwater
    case water

    var resourceName: String { rawValue }
    var fileName: String { "\(rawValue).filamat" }
}

/// A loaded and version-validated `.filamat` binary package ready for `LPFilamentMetalBridge`.
struct ValidatedFilamentMaterial: Equatable {
    let name: FilamentMaterialName
    let version: Int
    let data: Data
}

/// Errors emitted while locating or validating bundled `.filamat` material packages.
enum FilamentMaterialCatalogError: Error, Equatable, LocalizedError {
    case missingResource(String)
    case unreadableHeader(String)
    case unsupportedVersion(name: String, found: Int, expected: Int)

    var errorDescription: String? {
        switch self {
        case .missingResource(let name):
            return "Missing bundled Filament material '\(name).filamat'."
        case .unreadableHeader(let name):
            return "Material '\(name).filamat' has an invalid or truncated Filament header."
        case .unsupportedVersion(let name, let found, let expected):
            return "Material '\(name).filamat' has version \(found); Filament \(FilamentVersion.target) requires version \(expected)."
        }
    }
}

/// Parses and validates Filament `.filamat` packages against `FilamentVersion`.
enum FilamentMaterialCatalog {
    /// All 13 required material packages.
    static let requiredMaterials: [FilamentMaterialName] = FilamentMaterialName.allCases

    /// Little-endian 8-byte chunk tag for `MAT_VERS` in Filament `filaflat` packages.
    private static let matVersChunkTag: [UInt8] = Array("SREV_TAM".utf8)

    /// Parses the material version from a `.filamat` binary package by scanning
    /// Filament `filaflat` chunk headers (`8-byte tag + uint32 size + payload`)
    /// for the `MAT_VERS` chunk.
    static func parseMaterialVersion(from data: Data) -> Int? {
        let bytes = [UInt8](data)
        var offset = 0
        while offset + 12 <= bytes.count {
            let size = Int(UInt32(bytes[offset + 8])
                | (UInt32(bytes[offset + 9]) << 8)
                | (UInt32(bytes[offset + 10]) << 16)
                | (UInt32(bytes[offset + 11]) << 24))
            let payloadStart = offset + 12
            guard size >= 0, payloadStart + size <= bytes.count else {
                return nil
            }
            if Array(bytes[offset..<(offset + 8)]) == matVersChunkTag && size >= 4 {
                let version = Int(UInt32(bytes[payloadStart])
                    | (UInt32(bytes[payloadStart + 1]) << 8)
                    | (UInt32(bytes[payloadStart + 2]) << 16)
                    | (UInt32(bytes[payloadStart + 3]) << 24))
                return version
            }
            offset = payloadStart + size
        }
        return nil
    }

    /// Validates raw `.filamat` bytes for `name` through `FilamentVersion.canLoad(materialVersion:)`.
    static func validate(
        name: FilamentMaterialName,
        data: Data
    ) throws -> ValidatedFilamentMaterial {
        guard let version = parseMaterialVersion(from: data) else {
            throw FilamentMaterialCatalogError.unreadableHeader(name.resourceName)
        }
        guard FilamentVersion.canLoad(materialVersion: version) else {
            throw FilamentMaterialCatalogError.unsupportedVersion(
                name: name.resourceName,
                found: version,
                expected: FilamentVersion.targetMaterialVersion
            )
        }
        return ValidatedFilamentMaterial(name: name, version: version, data: data)
    }

    /// Loads and validates all 13 bundled `.filamat` material packages from `bundle`.
    /// Searches both `Materials/` subdirectory and top-level bundle resources so both
    /// folder-referenced and flattened Xcode resource layouts work seamlessly.
    static func loadBundledMaterials(
        from bundle: Bundle = .main
    ) throws -> [ValidatedFilamentMaterial] {
        var loaded: [ValidatedFilamentMaterial] = []
        loaded.reserveCapacity(requiredMaterials.count)
        for material in requiredMaterials {
            let url = bundle.url(
                forResource: material.resourceName,
                withExtension: "filamat",
                subdirectory: "Materials"
            ) ?? bundle.url(
                forResource: material.resourceName,
                withExtension: "filamat"
            )
            guard let resourceURL = url, let data = try? Data(contentsOf: resourceURL) else {
                throw FilamentMaterialCatalogError.missingResource(material.resourceName)
            }
            loaded.append(try validate(name: material, data: data))
        }
        return loaded
    }
}
