// Linkpoint for iOS — Single Filament v1.81.0 texture-upload seam.
//
// Enforces `FilamentUploadGradingPolicy`: this is the SOLE Swift file in the
// Metal world renderer that references Filament's `PixelBufferDescriptor`
// upload seam (holding the single deprecation-suppression marker) and routes
// all 2D, sub-rect/update, 2D-array layer, cubemap-face, and validated
// ASTC/ETC2 compressed texture uploads through `LPFilamentMetalBridge`.
//
// Guarded with `#if os(iOS) || os(macOS)` and excluded from `Package.swift`
// so pure-Swift `LinkpointCore` stays free of Filament/Metal headers.

#if os(iOS) || os(macOS)
    import Foundation

    /// Single Filament Metal texture-upload seam governed by
    /// `FilamentUploadGradingPolicy` and `TextureCompressionPolicy`.
    enum FilamentTextureUploads {
        // filament-deprecation-suppress
        static let uploadDescriptorKind = "PixelBufferDescriptor"

        /// Policy-governed seam identity and staging slab bounds.
        static let seamFileName = FilamentUploadGradingPolicy.seamFileName
        static let expectedDeprecationSuppressions = FilamentUploadGradingPolicy.deprecationSuppressionsInSeam
        static let registeredCallSites = FilamentUploadGradingPolicy.callSites
        static let gradingBuilderSteps = FilamentUploadGradingPolicy.gradingBuilderSteps
        static let replaceGradingSteps = FilamentUploadGradingPolicy.replaceSteps
        static let disableGradingSteps = FilamentUploadGradingPolicy.disableSteps
        static let destroyGradingSteps = FilamentUploadGradingPolicy.destroySteps

        static let stagingMinSlabBytes = UploadedCpuEvictionPolicy.stagingMinSlabBytes
        static let stagingMaxRetainedSlabBytes = UploadedCpuEvictionPolicy.stagingMaxRetainedSlabBytes
        static let stagingMaxTotalRetainedBytes = UploadedCpuEvictionPolicy.stagingMaxTotalRetainedBytes
        static let uintIndexVertexThreshold = UploadedCpuEvictionPolicy.uintIndexVertexThreshold

        static func requiresUInt32Indices(vertexCount: Int) -> Bool {
            UploadedCpuEvictionPolicy.useUintIndices(isEs3: true, vertexCount: vertexCount)
        }

        static func normalizedSkinningVertex(
            jointIndex: Int,
            maxBoneIndex: Int,
            weights: (Float, Float, Float, Float)
        ) -> (joint: Float, weights: (Float, Float, Float, Float)) {
            (
                UploadedCpuEvictionPolicy.clampedJoint(jointIndex, maxBoneIndex: maxBoneIndex),
                UploadedCpuEvictionPolicy.normalizedWeights(weights)
            )
        }

        /// Full 2D RGBA8 upload (`FilamentUploadGradingPolicy.UploadKind.full2D`).
        /// Any `onUploadComplete` closure fires strictly inside Filament's
        /// `PixelBufferDescriptor` completion callback, never synchronously
        /// after `setImage`.
        static func upload2D(
            bridge: LPFilamentMetalBridge,
            width: Int,
            height: Int,
            pixels: Data,
            generateMipmaps: Bool,
            onUploadComplete: (() -> Void)? = nil
        ) -> LPFilamentTexture? {
            guard width > 0, height > 0, !pixels.isEmpty else { return nil }
            return bridge.create2DRGBA8Texture(
                withWidth: UInt32(width),
                height: UInt32(height),
                pixels: pixels,
                generateMipmaps: generateMipmaps,
                onUploadComplete: onUploadComplete
            )
        }

        /// Validated compressed 2D upload with automatic RGBA8 fallback
        /// (`TextureCompressionPolicy` + `TextureBlockCompression.compressValidated`).
        static func upload2DCompressedOrFallback(
            bridge: LPFilamentMetalBridge,
            width: Int,
            height: Int,
            hasAlpha: Bool,
            rgbaTopDown: Data,
            profile: TextureCompressionProfile,
            compressor: TextureBlockCompressor?,
            generateMipmaps: Bool,
            onUploadComplete: (() -> Void)? = nil
        ) -> (texture: LPFilamentTexture?, format: TexturePixelFormat, gpuBytes: Int64) {
            let targetFormat = profile.formatFor(hasAlpha: hasAlpha)
            if targetFormat.isCompressed,
               let compressor,
               let compressedLevels = TextureBlockCompression.compressValidated(
                   compressor,
                   rgbaTopDown: Array(rgbaTopDown),
                   width: width,
                   height: height,
                   format: targetFormat
               ),
               let compressedTexture = bridge.create2DCompressedTexture(
                   withWidth: UInt32(width),
                   height: UInt32(height),
                   internalFormatName: targetFormat.filamentInternalFormatName,
                   mipLevels: compressedLevels.map { Data($0) },
                   onUploadComplete: onUploadComplete
               ) {
                let bytes = TextureCompressionBytes.gpuBytes(
                    width: width,
                    height: height,
                    format: targetFormat
                )
                return (compressedTexture, targetFormat, bytes)
            }

            let fallbackTexture = upload2D(
                bridge: bridge,
                width: width,
                height: height,
                pixels: rgbaTopDown,
                generateMipmaps: generateMipmaps,
                onUploadComplete: onUploadComplete
            )
            let fallbackBytes = TextureCompressionBytes.gpuBytes(
                width: width,
                height: height,
                format: .rgba8
            )
            return (fallbackTexture, .rgba8, fallbackBytes)
        }

        /// 2D texture in-place update (`FilamentUploadGradingPolicy.UploadKind.subRect2D`).
        static func update2D(
            bridge: LPFilamentMetalBridge,
            texture: LPFilamentTexture,
            width: Int,
            height: Int,
            pixels: Data,
            generateMipmaps: Bool
        ) {
            guard width > 0, height > 0, !pixels.isEmpty else { return }
            bridge.update2DRGBA8Texture(
                texture,
                width: UInt32(width),
                height: UInt32(height),
                pixels: pixels,
                generateMipmaps: generateMipmaps
            )
        }

        /// 2D texture array layer upload (`FilamentUploadGradingPolicy.UploadKind.sliceOrCubeFace`).
        static func uploadArrayLayer(
            bridge: LPFilamentMetalBridge,
            layer: UInt32,
            width: Int,
            height: Int,
            pixels: Data,
            generateMipmaps: Bool,
            to texture: LPFilamentTexture
        ) {
            guard width > 0, height > 0, !pixels.isEmpty else { return }
            bridge.upload2DArrayLayer(
                layer,
                width: UInt32(width),
                height: UInt32(height),
                pixels: pixels,
                generateMipmaps: generateMipmaps,
                to: texture
            )
        }

        /// Cubemap face upload (`FilamentUploadGradingPolicy.UploadKind.sliceOrCubeFace`).
        static func uploadCubeFace(
            bridge: LPFilamentMetalBridge,
            face: UInt32,
            level: UInt32,
            width: Int,
            height: Int,
            packedWords: Data,
            to texture: LPFilamentTexture
        ) {
            guard width > 0, height > 0, !packedWords.isEmpty else { return }
            bridge.uploadCubemapFace(
                face,
                level: level,
                width: UInt32(width),
                height: UInt32(height),
                packedWords: packedWords,
                to: texture
            )
        }

        /// Placeholder 1x1x6 white cubemap (`Materials.whiteCube`).
        static func createSolidWhiteCubemap(
            bridge: LPFilamentMetalBridge
        ) -> LPFilamentTexture? {
            bridge.createSolidWhiteCubemap()
        }
    }
#endif
