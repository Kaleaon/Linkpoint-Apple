// VisualLensImageResolver.swift — Hybrid prim-face UV eligibility policy,
// RGBA8 bottom-up to top-down conversion, and CGImage cropping helpers for
// Visual Lens (`LinkpointCore`).

#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

/// Resolves images for Visual Lens scanning:
/// 1. Evaluates whether a picked prim face's `WorldPrimFaceAppearance` and optional
///    `WorldPrimTextureAnim` are eligible for direct cached texture decoding or must
///    fall back to a cropped viewport snapshot.
/// 2. Converts cached uncompressed RGBA8 `PooledTextureData` (stored bottom-up in
///    Second Life) into a top-down `CGImage`, bounded by `maxDimensionPx`.
/// 3. Crops normalized viewport regions into a `CGImage` off the main actor.
enum VisualLensImageResolver {
    static let uvRepeatEpsilon: Float = 0.05
    static let uvOffsetEpsilon: Float = 0.05
    static let uvRotationEpsilon: Float = 0.05
    static let defaultMaxDimensionPx: Int = 1024

    /// Second Life null UUID (`00000000-0000-0000-0000-000000000000`).
    static let nullTextureId = UUID(uuidString: "00000000-0000-0000-0000-000000000000")
    /// Second Life default blank white texture (`IMG_WHITE`).
    static let blankTextureId = UUID(uuidString: "5748decc-f629-461c-9a36-a35a221fe21f")

    /// Determines whether `appearance` can be decoded directly from cached RGBA8 texture
    /// data or requires falling back to a cropped viewport snapshot.
    static func evaluatePrimFaceForTextureRead(
        appearance: WorldPrimFaceAppearance?,
        textureAnim: WorldPrimTextureAnim? = nil,
        hasSharedMedia: Bool = false
    ) -> VisualLensFallbackReason {
        guard let appearance else {
            return .noTextureEntry
        }
        if hasSharedMedia {
            return .sharedMediaFace
        }
        // Mirror cycle 1019 (Android 3b1e7b45): a BoM
        // sentinel face texture is baked avatar output,
        // not a fetchable prim texture; it falls back
        // like blank/null instead of a direct read.
        guard let textureId = appearance.textureId,
              textureId != nullTextureId,
              textureId != blankTextureId,
              !AvatarTextureSlots.isBomSentinel(textureId)
        else {
            return .blankOrNullTexture
        }
        if let anim = textureAnim,
           anim.isEnabled,
           anim.face == WorldPrimTextureAnim.allSidesFace || anim.face == appearance.faceIndex {
            return .animatedTexture
        }
        if hasNonStandardUvMapping(appearance) {
            return .nonStandardUv
        }
        return .none
    }

    /// Returns `true` when a face's UV repeat, offset, rotation, or PBR texture transform
    /// indicates tiling, sub-atlas cropping, or rotated mapping where viewport framing is
    /// more reliable than decoding the raw uncropped source texture.
    static func hasNonStandardUvMapping(_ appearance: WorldPrimFaceAppearance) -> Bool {
        if abs(appearance.repeatU - 1) > uvRepeatEpsilon { return true }
        if abs(appearance.repeatV - 1) > uvRepeatEpsilon { return true }
        if abs(appearance.offsetU) > uvOffsetEpsilon { return true }
        if abs(appearance.offsetV) > uvOffsetEpsilon { return true }
        if abs(appearance.rotation) > uvRotationEpsilon { return true }

        let pbr = appearance.baseColorTransform
        if abs(pbr.scaleU - 1) > uvRepeatEpsilon { return true }
        if abs(pbr.scaleV - 1) > uvRepeatEpsilon { return true }
        if abs(pbr.offsetU) > uvOffsetEpsilon { return true }
        if abs(pbr.offsetV) > uvOffsetEpsilon { return true }
        if abs(pbr.rotation) > uvRotationEpsilon { return true }
        return false
    }

    /// Pure-Foundation RGBA8 row conversion: flips bottom-up Second Life texture rows
    /// (`v = 0` at row 0) to top-down row order when `isTopDown` is `false`.
    static func flipRgbaRowsIfBottomUp(
        raw: Data,
        width: Int,
        height: Int,
        isTopDown: Bool
    ) -> Data? {
        guard width > 0, height > 0 else { return nil }
        let rowBytes = width * 4
        let totalBytes = rowBytes * height
        guard totalBytes > 0, raw.count >= totalBytes else { return nil }
        if isTopDown || height == 1 {
            return raw.count == totalBytes ? raw : raw.prefix(totalBytes)
        }
        var flipped = Data(count: totalBytes)
        flipped.withUnsafeMutableBytes { dstBuffer in
            raw.withUnsafeBytes { srcBuffer in
                guard let dstBase = dstBuffer.baseAddress,
                      let srcBase = srcBuffer.baseAddress
                else {
                    return
                }
                for y in 0 ..< height {
                    let srcOffset = (height - 1 - y) * rowBytes
                    let dstOffset = y * rowBytes
                    memcpy(dstBase.advanced(by: dstOffset), srcBase.advanced(by: srcOffset), rowBytes)
                }
            }
        }
        return flipped
    }

    /// Computes an initial viewport crop box centered around tapped screen coordinates
    /// when available, falling back to `NormalizedCropRect.defaultRect`.
    static func initialCropAroundTap(
        screenX: Float?,
        screenY: Float?,
        viewportWidth: Int,
        viewportHeight: Int
    ) -> NormalizedCropRect {
        guard let screenX, let screenY,
              screenX.isFinite, screenY.isFinite,
              viewportWidth > 0, viewportHeight > 0
        else {
            return .defaultRect
        }
        let normX = min(max(screenX / Float(viewportWidth), 0), 1)
        let normY = min(max(screenY / Float(viewportHeight), 0), 1)
        return NormalizedCropRect.centeredAround(centerX: normX, centerY: normY)
    }

    #if canImport(CoreGraphics)
        /// Converts cached uncompressed RGBA8 `PooledTextureData` into a top-down `CGImage`,
        /// flipping bottom-up rows when `isTopDown == false` and scaling down so the longest
        /// side does not exceed `maxDimensionPx`. Safe to execute off the main actor.
        static func makeCGImage(
            from texture: PooledTextureData,
            maxDimensionPx: Int = defaultMaxDimensionPx,
            isTopDown: Bool = false
        ) -> CGImage? {
            guard texture.width > 0, texture.height > 0, !texture.levels.isEmpty else {
                return nil
            }
            let targetCap = max(maxDimensionPx, 1)

            var selectedIndex: Int?
            var selectedWidth = texture.width
            var selectedHeight = texture.height

            for levelIndex in texture.levels.indices {
                let raw = texture.levels[levelIndex]
                let lw = max(texture.width >> levelIndex, 1)
                let lh = max(texture.height >> levelIndex, 1)
                let requiredBytes = lw * lh * 4
                guard requiredBytes > 0, raw.count >= requiredBytes else { continue }
                if selectedIndex == nil {
                    selectedIndex = levelIndex
                    selectedWidth = lw
                    selectedHeight = lh
                }
                if max(lw, lh) <= targetCap {
                    selectedIndex = levelIndex
                    selectedWidth = lw
                    selectedHeight = lh
                    break
                }
            }

            guard let chosenIndex = selectedIndex,
                  let topDownBytes = flipRgbaRowsIfBottomUp(
                      raw: texture.levels[chosenIndex],
                      width: selectedWidth,
                      height: selectedHeight,
                      isTopDown: isTopDown
                  ),
                  let provider = CGDataProvider(data: topDownBytes as CFData)
            else {
                return nil
            }

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
            guard let baseImage = CGImage(
                width: selectedWidth,
                height: selectedHeight,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: selectedWidth * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
            ) else {
                return nil
            }

            return scaledImageIfNeeded(baseImage, maxDimensionPx: targetCap)
        }

        /// Crops `source` to normalized `crop` coordinates and scales down so the longest
        /// side does not exceed `maxDimensionPx`. Safe to execute off the main actor.
        static func cropCGImage(
            _ source: CGImage,
            crop: NormalizedCropRect,
            maxDimensionPx: Int = defaultMaxDimensionPx
        ) -> CGImage? {
            guard source.width > 0, source.height > 0 else { return nil }
            let bounds = crop.toPixelBounds(imageWidth: source.width, imageHeight: source.height)
            let rect = CGRect(
                x: bounds.left,
                y: bounds.top,
                width: bounds.width,
                height: bounds.height
            )
            guard let cropped = source.cropping(to: rect) else { return nil }
            return scaledImageIfNeeded(cropped, maxDimensionPx: max(maxDimensionPx, 1))
        }

        private static func scaledImageIfNeeded(
            _ image: CGImage,
            maxDimensionPx: Int
        ) -> CGImage? {
            let longest = max(image.width, image.height)
            guard longest > maxDimensionPx else { return image }
            let scale = Double(maxDimensionPx) / Double(longest)
            let dstW = max(1, min(maxDimensionPx, Int((Double(image.width) * scale).rounded())))
            let dstH = max(1, min(maxDimensionPx, Int((Double(image.height) * scale).rounded())))
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil,
                width: dstW,
                height: dstH,
                bitsPerComponent: 8,
                bytesPerRow: dstW * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return image
            }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
            return ctx.makeImage() ?? image
        }
    #endif
}
