// HudLoupeGeometryPolicy.swift — Pure-Swift 4x HUD precision loupe geometry,
// crosshair projection, and visibility gating policy.
//
// Mirrors Android `HudPrecisionLoupeOverlay.kt` (PR #3269, `d6673f081f`,
// and PR #4218 centered padded projection) in pure Foundation so all geometry
// and edge-clamping invariants are verified directly under `swift test`.

import Foundation

/// Gesture phase reported by viewport touch/pointer recognizers driving the
/// 4x HUD precision loupe.
enum HudLoupeGesturePhase: Equatable, Sendable {
    case began
    case changed
    case ended
    case cancelled
}

/// Pure-Swift 2D floating-point coordinate in viewport or lens point space.
struct HudLoupePoint: Equatable, Hashable, Sendable {
    var x: Double
    var y: Double

    static let zero = HudLoupePoint(x: 0, y: 0)
}

/// Pure-Swift integer pixel offset for bitmap cropping and destination rects.
struct HudLoupeIntOffset: Equatable, Hashable, Sendable {
    var x: Int
    var y: Int

    static let zero = HudLoupeIntOffset(x: 0, y: 0)
}

/// Pure-Swift integer pixel dimensions for bitmap cropping and destination rects.
struct HudLoupeIntSize: Equatable, Hashable, Sendable {
    var width: Int
    var height: Int
}

/// Safe-area and shell overlay insets in viewport points or pixels.
struct HudLoupeSafeInsets: Equatable, Hashable, Sendable {
    var left: Double = 0
    var top: Double = 0
    var right: Double = 0
    var bottom: Double = 0

    static let zero = HudLoupeSafeInsets()
}

/// Computed bitmap crop, destination bounds, and lens-local crosshair
/// projection for the 4x HUD precision loupe.
struct HudLoupeProjection: Equatable, Hashable, Sendable {
    var srcOffset: HudLoupeIntOffset
    var srcSize: HudLoupeIntSize
    var dstOffset: HudLoupeIntOffset
    var dstSize: HudLoupeIntSize
    var crosshairOffset: HudLoupePoint
}

/// Input flags governing whether the 4x HUD loupe or collapsible macro strip
/// may be shown over the world viewport.
struct HudLoupeVisibilityInput: Equatable, Sendable {
    var zenMode: Bool = false
    var suppressedForSnapshot: Bool = false
    var suppressedByMouselook: Bool = false
    var suppressedByRlva: Bool = false
    var suppressedByUser: Bool = false
    var stereoPreviewEnabled: Bool = false
    var visibleHudCount: Int = 0
    var wornHudCount: Int = 0
}

/// Pure-Swift geometry and visibility solver for the 4x circular HUD loupe
/// and collapsible macro strip.
enum HudLoupeGeometryPolicy {
    static let defaultZoomFactor: Double = 4.0
    static let defaultDiameterPt: Double = 144.0
    static let defaultOffsetAboveFingerPt: Double = 96.0
    static let defaultEdgeMarginPt: Double = 12.0
    static let defaultPillClearancePt: Double = 56.0

    /// Places the circular HUD loupe above the fingertip/pointer while keeping
    /// both the lens and its attached action pill inside safe-area bounds.
    /// Flips below the finger if there is insufficient room above `minY`.
    static func computeCenter(
        fingerX: Double,
        fingerY: Double,
        viewportWidth: Double,
        viewportHeight: Double,
        loupeRadius: Double = defaultDiameterPt * 0.5,
        offsetAboveFinger: Double = defaultOffsetAboveFingerPt,
        edgeMargin: Double = defaultEdgeMarginPt,
        pillClearance: Double = defaultPillClearancePt,
        safeInsets: HudLoupeSafeInsets = .zero
    ) -> HudLoupePoint {
        let safeW = max(viewportWidth, 1.0)
        let safeH = max(viewportHeight, 1.0)
        let insetLeft = min(max(safeInsets.left, 0.0), safeW)
        let insetRight = min(max(safeInsets.right, 0.0), max(safeW - insetLeft, 0.0))
        let insetTop = min(max(safeInsets.top, 0.0), safeH)
        let insetBottom = min(max(safeInsets.bottom, 0.0), max(safeH - insetTop, 0.0))

        let safeCenterX = insetLeft + (safeW - insetLeft - insetRight) * 0.5
        let safeCenterY = insetTop + (safeH - insetTop - insetBottom) * 0.5

        let minX = min(insetLeft + loupeRadius + edgeMargin, safeCenterX)
        let maxX = max(safeW - insetRight - loupeRadius - edgeMargin, minX)
        let minY = min(insetTop + loupeRadius + edgeMargin, safeCenterY)
        let maxY = max(safeH - insetBottom - loupeRadius - pillClearance - edgeMargin, minY)

        let desiredY = fingerY - offsetAboveFinger
        let centerY: Double
        if desiredY >= minY {
            centerY = min(max(desiredY, minY), maxY)
        } else {
            centerY = min(max(fingerY + offsetAboveFinger, minY), maxY)
        }
        let centerX = min(max(fingerX, minX), maxX)
        return HudLoupePoint(x: centerX, y: centerY)
    }

    /// Computes an unclamped source window centered on `(reticleX, reticleY)`,
    /// clips it to bitmap bounds (`srcOffset`, `srcSize`), maps the valid
    /// in-bounds region to lens destination bounds (`dstOffset`, `dstSize`),
    /// and projects the crosshair so the target pixel stays locked inside the
    /// circular lens with zero aiming drift even at viewport edges and corners.
    static func computeProjection(
        reticleX: Double,
        reticleY: Double,
        viewportWidth: Double,
        viewportHeight: Double,
        bitmapWidth: Int,
        bitmapHeight: Int,
        lensWidth: Double,
        lensHeight: Double,
        zoomFactor: Double = defaultZoomFactor
    ) -> HudLoupeProjection {
        let safeViewportW = max(viewportWidth, 1.0)
        let safeViewportH = max(viewportHeight, 1.0)
        let safeBmpW = max(bitmapWidth, 1)
        let safeBmpH = max(bitmapHeight, 1)
        let safeLensW = max(lensWidth, 1.0)
        let safeLensH = max(lensHeight, 1.0)
        let safeZoom = max(zoomFactor, 1.0)

        let normX = min(max(reticleX / safeViewportW, 0.0), 1.0)
        let normY = min(max(reticleY / safeViewportH, 0.0), 1.0)
        let targetBmpX = normX * Double(safeBmpW)
        let targetBmpY = normY * Double(safeBmpH)

        let windowW = min(max(Double(safeBmpW) / safeZoom * (safeLensW / safeViewportW), 1.0), Double(safeBmpW))
        let windowH = min(max(Double(safeBmpH) / safeZoom * (safeLensH / safeViewportH), 1.0), Double(safeBmpH))
        let winLeft = targetBmpX - windowW * 0.5
        let winTop = targetBmpY - windowH * 0.5

        let srcLeft = min(max(Int(floor(winLeft)), 0), safeBmpW - 1)
        let srcRight = min(max(Int(ceil(winLeft + windowW)), srcLeft + 1), safeBmpW)
        let srcTop = min(max(Int(floor(winTop)), 0), safeBmpH - 1)
        let srcBottom = min(max(Int(ceil(winTop + windowH)), srcTop + 1), safeBmpH)
        let srcWidth = srcRight - srcLeft
        let srcHeight = srcBottom - srcTop

        let dstLeft = Int(((Double(srcLeft) - winLeft) / windowW * safeLensW).rounded())
        let dstRight = Int(((Double(srcRight) - winLeft) / windowW * safeLensW).rounded())
        let dstTop = Int(((Double(srcTop) - winTop) / windowH * safeLensH).rounded())
        let dstBottom = Int(((Double(srcBottom) - winTop) / windowH * safeLensH).rounded())
        let dstWidth = max(dstRight - dstLeft, 1)
        let dstHeight = max(dstBottom - dstTop, 1)

        let crosshairX = Double(dstLeft) + (targetBmpX - Double(srcLeft)) / Double(srcWidth) * Double(dstWidth)
        let crosshairY = Double(dstTop) + (targetBmpY - Double(srcTop)) / Double(srcHeight) * Double(dstHeight)

        return HudLoupeProjection(
            srcOffset: HudLoupeIntOffset(x: srcLeft, y: srcTop),
            srcSize: HudLoupeIntSize(width: srcWidth, height: srcHeight),
            dstOffset: HudLoupeIntOffset(x: dstLeft, y: dstTop),
            dstSize: HudLoupeIntSize(width: dstWidth, height: dstHeight),
            crosshairOffset: HudLoupePoint(x: crosshairX, y: crosshairY)
        )
    }

    /// Returns `true` iff the 4x HUD loupe is permitted to open or remain
    /// visible under current viewport, RLVa, and stereo preview states.
    static func canActivateLoupe(_ input: HudLoupeVisibilityInput) -> Bool {
        guard !input.zenMode,
              !input.suppressedForSnapshot,
              !input.suppressedByMouselook,
              !input.suppressedByRlva,
              !input.suppressedByUser else {
            return false
        }
        let route = UnifiedHudPresentationPolicy.touchRoute(
            stereoPreviewEnabled: input.stereoPreviewEnabled,
            visibleHudCount: input.visibleHudCount
        )
        return route == .hud
    }

    /// Returns `true` iff the collapsible bottom HUD macro strip should be
    /// rendered over the world viewport.
    static func shouldShowMacroStrip(
        _ input: HudLoupeVisibilityInput,
        stripExpanded: Bool
    ) -> Bool {
        guard stripExpanded,
              !input.zenMode,
              !input.suppressedForSnapshot,
              !input.suppressedByMouselook,
              !input.suppressedByRlva,
              !input.suppressedByUser,
              !input.stereoPreviewEnabled else {
            return false
        }
        return input.wornHudCount > 0 || input.visibleHudCount > 0
    }
}
