// Linkpoint for iOS — Metal Filament GPU texture cache for legacy Second Life bumpiness
// tangent-space normal maps (procedural presets 3..17 and diffuse luminance brightness/darkness).
//
// Excluded from SwiftPM `LinkpointCore` (depends on `LPFilamentMetalBridge`).
// Pure-Swift normal map generation and LRU eviction live in `LegacySurfaceMaterial.swift`.

#if (os(iOS) || os(macOS)) && !os(visionOS)
    import Foundation

    /// GPU cache for legacy Second Life bumpiness normal maps backed by `LegacyBumpCacheCore`.
    /// Procedural bump presets (3..17) are generated lazily once and retained until `destroy()`.
    /// Luminance-derived bump maps (`BRIGHTNESS = 1`, `DARKNESS = 2`) are LRU-evicted when
    /// `maxLuminanceEntries` is exceeded, destroying evicted Metal textures through the bridge.
    final class FilamentLegacyBumpCache {
        private let bridge: LPFilamentMetalBridge
        private let core: LegacyBumpCacheCore<LPFilamentTexture>

        init(
            bridge: LPFilamentMetalBridge,
            maxLuminanceEntries: Int = LegacyBumpCacheCore<LPFilamentTexture>.defaultMaxLuminanceEntries
        ) {
            self.bridge = bridge
            self.core = LegacyBumpCacheCore<LPFilamentTexture>(
                maxLuminanceEntries: maxLuminanceEntries,
                destroy: { [weak bridge] texture in
                    bridge?.destroyTexture(texture)
                }
            )
        }

        /// Resolves a tangent-space normal map texture for a legacy prim face.
        /// Returns `nil` when `bump == 0` (NONE) or for luminance bump when `diffuseSource` is nil.
        func resolveNormalTexture(
            bump: Int,
            diffuseTextureId: UUID?,
            diffuseSource: (width: Int, height: Int, rgbaBytes: Data)? = nil
        ) -> LPFilamentTexture? {
            let normalized = LegacySurfaceMaterial.normalizedBumpiness(bump)
            if LegacySurfaceMaterial.isProceduralBump(normalized) {
                return core.proceduralTexture(for: normalized) { image in
                    self.uploadNormalMap(image)
                }
            }
            if LegacySurfaceMaterial.isLuminanceBump(normalized),
               let texId = diffuseTextureId,
               !LegacySurfaceMaterial.isDisallowedLuminanceBumpDiffuseId(texId),
               let source = diffuseSource {
                return core.luminanceTexture(
                    textureId: texId,
                    invert: normalized == LegacySurfaceMaterial.bumpDarkness,
                    sourceWidth: source.width,
                    sourceHeight: source.height,
                    sourceRgba: source.rgbaBytes
                ) { image in
                    self.uploadNormalMap(image)
                }
            }
            return nil
        }

        func destroy() {
            core.destroyAll()
        }

        private func uploadNormalMap(_ image: LegacyNormalMapImage) -> LPFilamentTexture? {
            bridge.create2DRGBA8Texture(
                withWidth: UInt32(image.width),
                height: UInt32(image.height),
                pixels: image.rgbaBytes,
                generateMipmaps: true
            )
        }
    }
#endif
