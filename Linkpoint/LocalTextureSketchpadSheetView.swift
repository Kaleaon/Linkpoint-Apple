// Linkpoint for Apple — Native CoreGraphics Pressure Canvas with In-Place Hot-Reload.
//
// Provides a power-of-two RGBA8 transparent CoreGraphics sketchpad with:
// - Native Apple Pencil pressure, tilt, azimuth, coalesced touches, and palm rejection on iOS/iPadOS.
// - Native NSEvent tablet/trackpad pressure and tilt input on macOS.
// - SwiftUI spatial drag/magnify gesture fallback on visionOS.
// - Non-destructive Second Life classic avatar UV wireframe overlays (`SecondLifeUvTemplates`)
//   rendered in a SwiftUI `Canvas` above the paint bitmap and never baked into RGBA8 or PNG bytes.
// - 250 ms debounced in-place hot-reload via `CommerceInventoryStore.hotReloadLocalTexture`.
// - One-tap Promote to Upload Studio handoff to `AssetUploadView`.

#if os(macOS)
    import AppKit
#endif
import CoreGraphics
import ImageIO
import SwiftUI
#if os(iOS)
    import UIKit
#endif
import UniformTypeIdentifiers

/// Swatch definition for the sketchpad palette using explicit RGB channels.
private struct SketchpadColorSwatch: Identifiable, Equatable {
    let id: UInt32
    let argb: UInt32
    let red: Double
    let green: Double
    let blue: Double

    init(argb: UInt32) {
        self.id = argb
        self.argb = argb
        self.red = Double((argb >> 16) & 0xFF) / 255.0
        self.green = Double((argb >> 8) & 0xFF) / 255.0
        self.blue = Double(argb & 0xFF) / 255.0
    }

    var color: Color {
        Color(red: red, green: green, blue: blue)
    }
}

private let sketchpadColorSwatches: [SketchpadColorSwatch] = [
    SketchpadColorSwatch(argb: 0xFF1A_1A1A),
    SketchpadColorSwatch(argb: 0xFFFF_FFFF),
    SketchpadColorSwatch(argb: 0xFFE6_3946),
    SketchpadColorSwatch(argb: 0xFFF4_A261),
    SketchpadColorSwatch(argb: 0xFFE9_C46A),
    SketchpadColorSwatch(argb: 0xFF2A_9D8F),
    SketchpadColorSwatch(argb: 0xFF3A_86FF),
    SketchpadColorSwatch(argb: 0xFF83_38EC),
    SketchpadColorSwatch(argb: 0xFFFF_66B3),
    SketchpadColorSwatch(argb: 0xFF8D_5524),
]

/// CoreGraphics power-of-two RGBA8 bitmap rasterizer and clean PNG encoder.
/// Never draws UV wireframe guides into the pixel buffer.
final class SketchpadBitmapSurface {
    let dimension: Int
    private(set) var rgbaBytes: Data
    private(set) var previewImage: CGImage?
    private let baseImage: CGImage?

    init(dimension: Int, baseImage: CGImage? = nil) {
        self.dimension = dimension
        self.rgbaBytes = Data(count: dimension * dimension * 4)
        self.baseImage = baseImage
    }

    /// Rasterize the optional base image and all committed + active strokes from `engine` into `rgbaBytes`.
    @discardableResult
    func rasterize(engine: StylusStrokeEngine) -> CGImage? {
        let width = dimension
        let height = dimension
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        let rendered: CGImage? = rgbaBytes.withUnsafeMutableBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress,
                  let ctx = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return nil
            }
            let fullRect = CGRect(x: 0, y: 0, width: width, height: height)
            ctx.clear(fullRect)

            // Flip Y so canvas coordinates match top-left origin `[0, dimension]` from UITouch/NSEvent/SwiftUI.
            ctx.saveGState()
            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: 1, y: -1)

            if let baseImage {
                ctx.saveGState()
                ctx.translateBy(x: 0, y: CGFloat(height))
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(baseImage, in: fullRect)
                ctx.restoreGState()
            }

            for stroke in engine.committedStrokes {
                Self.drawStroke(stroke, in: ctx)
            }
            if let active = engine.activeStroke {
                Self.drawStroke(active, in: ctx)
            }
            ctx.restoreGState()
            return ctx.makeImage()
        }
        previewImage = rendered
        return rendered
    }

    /// Encode the current clean RGBA8 canvas (without UV guides) to PNG bytes.
    func encodeCleanPng() -> Data {
        guard let image = previewImage else { return Data() }
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return Data()
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return Data() }
        return mutableData as Data
    }

    static func decodeBaseImage(from pngBytes: Data) -> CGImage? {
        guard !pngBytes.isEmpty,
              let source = CGImageSourceCreateWithData(pngBytes as CFData, nil) else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func drawStroke(_ stroke: SketchStrokePath, in ctx: CGContext) {
        let pts = stroke.points
        guard !pts.isEmpty else { return }

        ctx.saveGState()
        if stroke.isEraser {
            ctx.setBlendMode(.clear)
        } else {
            ctx.setBlendMode(.normal)
        }

        if pts.count == 1 {
            drawDab(pts[0], colorArgb: stroke.colorArgb, isEraser: stroke.isEraser, in: ctx)
            ctx.restoreGState()
            return
        }

        for idx in 0 ..< (pts.count - 1) {
            let a = pts[idx]
            let b = pts[idx + 1]
            let dist = Float(hypot(Double(b.x - a.x), Double(b.y - a.y)))
            let stepPx = max(1.0, min(a.radiusPx, b.radiusPx) * 0.35)
            let steps = max(1, Int((dist / stepPx).rounded()))
            for step in 0 ... steps {
                let t = Float(step) / Float(steps)
                let interp = SketchStrokePoint(
                    x: a.x + (b.x - a.x) * t,
                    y: a.y + (b.y - a.y) * t,
                    radiusPx: a.radiusPx + (b.radiusPx - a.radiusPx) * t,
                    opacity: a.opacity + (b.opacity - a.opacity) * t,
                    tilt: a.tilt + (b.tilt - a.tilt) * t,
                    orientation: a.orientation + (b.orientation - a.orientation) * t
                )
                drawDab(interp, colorArgb: stroke.colorArgb, isEraser: stroke.isEraser, in: ctx)
            }
        }
        ctx.restoreGState()
    }

    private static func drawDab(
        _ point: SketchStrokePoint,
        colorArgb: UInt32,
        isEraser: Bool,
        in ctx: CGContext
    ) {
        if isEraser {
            ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        } else {
            let baseAlpha = CGFloat((colorArgb >> 24) & 0xFF) / 255.0
            let red = CGFloat((colorArgb >> 16) & 0xFF) / 255.0
            let green = CGFloat((colorArgb >> 8) & 0xFF) / 255.0
            let blue = CGFloat(colorArgb & 0xFF) / 255.0
            let alpha = min(max(baseAlpha * CGFloat(point.opacity), 0), 1)
            ctx.setFillColor(red: red, green: green, blue: blue, alpha: alpha)
        }

        let halfPi = Float.pi / 2.0
        let tiltNorm = min(max(point.tilt, 0), halfPi) / halfPi
        let radius = CGFloat(max(0.75, point.radiusPx))
        if tiltNorm > 0.15 {
            let major = radius
            let minor = CGFloat(max(1.0, point.radiusPx * (1.0 - 0.35 * tiltNorm)))
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(point.x), y: CGFloat(point.y))
            ctx.rotate(by: CGFloat(point.orientation))
            ctx.fillEllipse(in: CGRect(x: -major, y: -minor, width: major * 2, height: minor * 2))
            ctx.restoreGState()
        } else {
            ctx.fillEllipse(
                in: CGRect(
                    x: CGFloat(point.x) - radius,
                    y: CGFloat(point.y) - radius,
                    width: radius * 2,
                    height: radius * 2
                )
            )
        }
    }
}

/// SwiftUI sheet hosting the CoreGraphics pressure- and tilt-sensitive UV sketchpad.
struct LocalTextureSketchpadSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    let displayName: String
    let initialUvOverlay: SecondLifeUvOverlay
    let initialLocalTextureId: UUID?
    let onBoundLocalTexture: (LocalTextureEntry) -> Void
    let onPromoteToUpload: ((LocalTextureEntry) -> Void)?

    @State private var strokeEngine = StylusStrokeEngine()
    @State private var surface: SketchpadBitmapSurface?
    @State private var previewImage: CGImage?
    @State private var activeLocalTextureId: UUID?
    @State private var selectedColorArgb: UInt32 = 0xFFE6_3946
    @State private var brushRadius: Double = 8
    @State private var brushOpacity: Double = 1.0
    @State private var isEraser: Bool = false
    @State private var uvOverlay: SecondLifeUvOverlay
    @State private var canvasScale: CGFloat = 1.0
    @State private var canvasOffset: CGSize = .zero
    @State private var canUndo: Bool = false
    @State private var canRedo: Bool = false
    @State private var errorMessage: String?
    @State private var debouncedCommitTask: Task<Void, Never>?
    @State private var promotedEntryForUpload: LocalTextureEntry?

    init(
        displayName: String,
        initialUvOverlay: SecondLifeUvOverlay = .none,
        initialLocalTextureId: UUID? = nil,
        onBoundLocalTexture: @escaping (LocalTextureEntry) -> Void,
        onPromoteToUpload: ((LocalTextureEntry) -> Void)? = nil
    ) {
        self.displayName = displayName
        self.initialUvOverlay = initialUvOverlay
        self.initialLocalTextureId = initialLocalTextureId
        self.onBoundLocalTexture = onBoundLocalTexture
        self.onPromoteToUpload = onPromoteToUpload
        _uvOverlay = State(initialValue: initialUvOverlay)
        _activeLocalTextureId = State(initialValue: initialLocalTextureId)
    }

    private var currentBrushConfig: SketchBrushConfig {
        SketchBrushConfig(
            colorArgb: selectedColorArgb,
            baseRadiusPx: Float(brushRadius),
            baseOpacity: Float(brushOpacity),
            isEraser: isEraser
        )
    }

    private var canvasDimension: Int {
        resolveSketchpadCanvasDimension(maxDimension: commerceInventoryStore.localTextureRegistry.maxDimension)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                canvasStage
                toolModeRow
                colorPaletteRow
                slidersSection
                uvOverlayRow
                actionButtonsRow

                if let errorMessage {
                    let plan = ThemedInlineStatusBannerPolicy.adoptionPlan(
                        for: .error,
                        hasBottomAction: false
                    )
                    ThemedInlineStatusBanner(
                        message: errorMessage,
                        tone: plan.tone,
                        announcementOverride: plan.announcementOverride,
                        font: .callout
                    )
                    .accessibilityIdentifier("sketchpad_error_banner")
                }
            }
            .padding(16)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.LocalCapture.sketchpadTitle,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction,
            onDismiss: {
                debouncedCommitTask?.cancel()
                commitHotReloadNow(includePng: true)
                dismiss()
            }
        )
        .accessibilityIdentifier("local_texture_sketchpad_sheet")
        .onAppear {
            initializeSurfaceIfNeeded()
        }
        .onDisappear {
            debouncedCommitTask?.cancel()
        }
        .sheet(item: $promotedEntryForUpload) { entry in
            AssetUploadView(
                initialFolderId: nil,
                initialKind: .image,
                prequeuedFiles: [(entry.pngBytes, "\(entry.displayName).png")],
                onUploadCompleted: { receipts in
                    if let first = receipts.first {
                        _ = commerceInventoryStore.promoteLocalTexture(
                            entry.id,
                            toServerAssetId: first.assetId
                        )
                    }
                    promotedEntryForUpload = nil
                }
            )
            .environment(commerceInventoryStore)
        }
    }

    private var canvasStage: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                checkerboardBackdrop
                    .frame(width: side, height: side)

                if let previewImage {
                    Image(decorative: previewImage, scale: 1.0, orientation: .up)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: side, height: side)
                        .scaleEffect(canvasScale)
                        .offset(canvasOffset)
                }

                // Non-destructive UV wireframe guide overlay (never baked into RGBA8 or PNG).
                if uvOverlay != .none {
                    uvWireframeOverlay()
                        .frame(width: side, height: side)
                        .scaleEffect(canvasScale)
                        .offset(canvasOffset)
                        .allowsHitTesting(false)
                }

                nativeInputOverlay(side: side)
                    .frame(width: side, height: side)
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
            .overlay(
                RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                    .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(minHeight: 260, maxHeight: 460)
        .accessibilityIdentifier("sketchpad_canvas_stage")
    }

    private var checkerboardBackdrop: some View {
        Canvas { ctx, size in
            let tile: CGFloat = 16
            let light = Color(red: 0.88, green: 0.88, blue: 0.90)
            let dark = Color(red: 0.72, green: 0.72, blue: 0.76)
            let cols = Int(ceil(size.width / tile))
            let rows = Int(ceil(size.height / tile))
            for row in 0 ..< rows {
                for col in 0 ..< cols {
                    let rect = CGRect(x: CGFloat(col) * tile, y: CGFloat(row) * tile, width: tile, height: tile)
                    ctx.fill(Path(rect), with: .color((row + col).isMultiple(of: 2) ? light : dark))
                }
            }
        }
    }

    private func uvWireframeOverlay() -> some View {
        Canvas { ctx, size in
            let polylines = SecondLifeUvTemplates.polylines(for: uvOverlay)
            let guideColor = Color(red: 0.0, green: 0.85, blue: 0.95).opacity(0.75)
            for polyline in polylines where polyline.points.count >= 2 {
                var path = Path()
                let first = polyline.points[0]
                path.move(to: CGPoint(x: CGFloat(first.u) * size.width, y: CGFloat(first.v) * size.height))
                for point in polyline.points.dropFirst() {
                    path.addLine(to: CGPoint(x: CGFloat(point.u) * size.width, y: CGFloat(point.v) * size.height))
                }
                if polyline.closed {
                    path.closeSubpath()
                }
                ctx.stroke(path, with: .color(guideColor), lineWidth: max(1.0 / canvasScale, 0.75))
            }
        }
    }

    @ViewBuilder
    private func nativeInputOverlay(side: CGFloat) -> some View {
        #if os(iOS)
            SketchpadUIKitCanvasBridge(
                canvasDimension: surface?.dimension ?? canvasDimension,
                viewSide: side,
                canvasScale: canvasScale,
                canvasOffset: canvasOffset,
                strokeEngine: strokeEngine,
                brushConfig: currentBrushConfig,
                onStrokeVisualUpdate: {
                    rasterizeAndScheduleDebouncedCommit()
                },
                onStrokeEnded: {
                    rasterizeAndFlushImmediateCommit()
                },
                onPanZoomChanged: { deltaOffset, scaleFactor in
                    applyPanZoom(deltaOffset: deltaOffset, scaleFactor: scaleFactor)
                }
            )
        #elseif os(macOS)
            SketchpadAppKitCanvasBridge(
                canvasDimension: surface?.dimension ?? canvasDimension,
                viewSide: side,
                canvasScale: canvasScale,
                canvasOffset: canvasOffset,
                strokeEngine: strokeEngine,
                brushConfig: currentBrushConfig,
                onStrokeVisualUpdate: {
                    rasterizeAndScheduleDebouncedCommit()
                },
                onStrokeEnded: {
                    rasterizeAndFlushImmediateCommit()
                },
                onPanZoomChanged: { deltaOffset, scaleFactor in
                    applyPanZoom(deltaOffset: deltaOffset, scaleFactor: scaleFactor)
                }
            )
        #else
            // visionOS spatial gesture fallback
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let pt = viewPointToCanvas(
                                value.location,
                                viewSide: side,
                                canvasDimension: surface?.dimension ?? canvasDimension
                            )
                            let sample = StylusPointerSample(
                                x: pt.x,
                                y: pt.y,
                                pressure: 0.75,
                                tilt: 0,
                                orientation: 0,
                                toolType: .finger,
                                isPrimaryButtonPressed: false,
                                eventTimeMs: Int64(Date().timeIntervalSince1970 * 1000.0)
                            )
                            if !strokeEngine.isStrokeInProgress {
                                strokeEngine.beginStroke(sample: sample, config: currentBrushConfig)
                            } else {
                                strokeEngine.appendSamples([sample], config: currentBrushConfig)
                            }
                            rasterizeAndScheduleDebouncedCommit()
                        }
                        .onEnded { _ in
                            _ = strokeEngine.endStroke()
                            rasterizeAndFlushImmediateCommit()
                        }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let clamped = min(max(value.magnification, 0.75), 6.0)
                            canvasScale = clamped
                        }
                )
        #endif
    }

    private var toolModeRow: some View {
        HStack(spacing: 8) {
            Button(L10n.Shell.LocalCapture.sketchpadBrushTool.key) {
                isEraser = false
            }
            .buttonStyle(.borderedProminent)
            .tint(isEraser ? theme.scheme.surfaceContainerHigh.color : theme.scheme.primary.color)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("sketchpad_brush_btn")

            Button(L10n.Shell.LocalCapture.sketchpadEraserTool.key) {
                isEraser = true
            }
            .buttonStyle(.borderedProminent)
            .tint(isEraser ? theme.scheme.primary.color : theme.scheme.surfaceContainerHigh.color)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("sketchpad_eraser_btn")

            Spacer(minLength: 4)

            Button(L10n.Shell.LocalCapture.sketchpadUndo.key) {
                if strokeEngine.undo() {
                    rasterizeAndFlushImmediateCommit()
                }
            }
            .buttonStyle(.bordered)
            .disabled(!canUndo)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("sketchpad_undo_btn")

            Button(L10n.Shell.LocalCapture.sketchpadRedo.key) {
                if strokeEngine.redo() {
                    rasterizeAndFlushImmediateCommit()
                }
            }
            .buttonStyle(.bordered)
            .disabled(!canRedo)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("sketchpad_redo_btn")

            Button(L10n.Shell.LocalCapture.sketchpadClear.key, role: .destructive) {
                if strokeEngine.clearAll() {
                    rasterizeAndFlushImmediateCommit()
                }
            }
            .buttonStyle(.bordered)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("sketchpad_clear_btn")
        }
    }

    private var colorPaletteRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sketchpadColorSwatches) { swatch in
                    let isSelected = !isEraser && selectedColorArgb == swatch.argb
                    Button {
                        selectedColorArgb = swatch.argb
                        isEraser = false
                    } label: {
                        Circle()
                            .fill(swatch.color)
                            .frame(width: 28, height: 28)
                            .overlay(
                                Circle()
                                    .stroke(
                                        isSelected ? theme.scheme.primary.color : theme.scheme.outlineVariant.color,
                                        lineWidth: isSelected ? 3 : 1
                                    )
                            )
                    }
                    .buttonStyle(.bordered)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("sketchpad_swatch_\(String(swatch.argb, radix: 16))")
                }
            }
        }
    }

    private var slidersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            AccessibleLabeledSlider(
                label: L10n.Shell.LocalCapture.sketchpadBrushSize.localized(in: locale),
                value: $brushRadius,
                range: 1 ... 48,
                step: 1,
                unit: .integer,
                accessibilityIdentifier: "sketchpad_brush_size_slider"
            )

            AccessibleLabeledSlider(
                label: L10n.Shell.LocalCapture.sketchpadBrushOpacity.localized(in: locale),
                value: $brushOpacity,
                range: 0.05 ... 1.0,
                step: 0.05,
                unit: .percent,
                accessibilityIdentifier: "sketchpad_brush_opacity_slider"
            )
        }
    }

    private var uvOverlayRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.Shell.LocalCapture.sketchpadUvGuideLabel.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                uvOverlayButton(.none, label: L10n.Shell.LocalCapture.sketchpadUvNone)
                uvOverlayButton(.head, label: L10n.Shell.LocalCapture.sketchpadUvHead)
                uvOverlayButton(.upper, label: L10n.Shell.LocalCapture.sketchpadUvUpper)
                uvOverlayButton(.lower, label: L10n.Shell.LocalCapture.sketchpadUvLower)
            }
        }
    }

    private func uvOverlayButton(_ overlay: SecondLifeUvOverlay, label: L10nKey) -> some View {
        Button(label.key) {
            uvOverlay = overlay
        }
        .buttonStyle(.bordered)
        .tint(uvOverlay == overlay ? theme.scheme.primary.color : theme.scheme.onSurfaceVariant.color)
        .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
        .accessibilityIdentifier("sketchpad_uv_\(overlay.rawValue)")
    }

    private var actionButtonsRow: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Button(L10n.Shell.LocalCapture.sketchpadZoomOut.key) {
                    canvasScale = max(0.75, canvasScale - 0.5)
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityIdentifier("sketchpad_zoom_out_btn")

                Button(L10n.Shell.LocalCapture.sketchpadZoomReset.key) {
                    canvasScale = 1.0
                    canvasOffset = .zero
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityIdentifier("sketchpad_zoom_reset_btn")

                Button(L10n.Shell.LocalCapture.sketchpadZoomIn.key) {
                    canvasScale = min(6.0, canvasScale + 0.5)
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityIdentifier("sketchpad_zoom_in_btn")
            }

            Button(L10n.Shell.LocalCapture.sketchpadPromoteBtn.key) {
                promoteCurrentCanvas()
            }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("sketchpad_promote_btn")
        }
    }

    // MARK: - Surface & Hot-Reload Lifecycle

    private func initializeSurfaceIfNeeded() {
        guard surface == nil else { return }
        let existingEntry = initialLocalTextureId.flatMap {
            commerceInventoryStore.localTextureRegistry.entry(for: $0)
        }
        let dim = existingEntry.map { min(max($0.width, 64), LocalTextureRegistry.maxDimensionCeiling) }
            ?? canvasDimension
        let baseImg = existingEntry.flatMap { SketchpadBitmapSurface.decodeBaseImage(from: $0.pngBytes) }
        let newSurface = SketchpadBitmapSurface(dimension: dim, baseImage: baseImg)
        previewImage = newSurface.rasterize(engine: strokeEngine)
        surface = newSurface
        syncHistoryFlags()
    }

    private func syncHistoryFlags() {
        canUndo = strokeEngine.canUndo
        canRedo = strokeEngine.canRedo
    }

    private func applyPanZoom(deltaOffset: CGSize, scaleFactor: CGFloat) {
        canvasScale = min(max(canvasScale * scaleFactor, 0.75), 6.0)
        canvasOffset = CGSize(
            width: canvasOffset.width + deltaOffset.width,
            height: canvasOffset.height + deltaOffset.height
        )
    }

    private func viewPointToCanvas(_ point: CGPoint, viewSide: CGFloat, canvasDimension: Int) -> (x: Float, y: Float) {
        guard viewSide > 0 else { return (0, 0) }
        let center = viewSide * 0.5
        let unshiftedX = (point.x - center - canvasOffset.width) / canvasScale + center
        let unshiftedY = (point.y - center - canvasOffset.height) / canvasScale + center
        let scale = CGFloat(canvasDimension) / viewSide
        return (Float(unshiftedX * scale), Float(unshiftedY * scale))
    }

    private func rasterizeAndScheduleDebouncedCommit() {
        guard let surface else { return }
        previewImage = surface.rasterize(engine: strokeEngine)
        syncHistoryFlags()
        debouncedCommitTask?.cancel()
        debouncedCommitTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            commitHotReloadNow(includePng: false)
        }
    }

    private func rasterizeAndFlushImmediateCommit() {
        guard let surface else { return }
        previewImage = surface.rasterize(engine: strokeEngine)
        syncHistoryFlags()
        debouncedCommitTask?.cancel()
        debouncedCommitTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            commitHotReloadNow(includePng: true)
        }
    }

    @discardableResult
    private func commitHotReloadNow(includePng: Bool) -> LocalTextureEntry? {
        guard let surface else { return nil }
        let pngBytes = includePng ? surface.encodeCleanPng() : Data()
        if let existingId = activeLocalTextureId,
           let updated = commerceInventoryStore.hotReloadLocalTexture(
               localTextureId: existingId,
               width: surface.dimension,
               height: surface.dimension,
               rgbaBytes: surface.rgbaBytes,
               hasAlpha: true,
               pngBytes: pngBytes
           ) {
            errorMessage = nil
            return updated
        }
        guard let registered = commerceInventoryStore.registerLocalTexture(
            displayName: displayName,
            width: surface.dimension,
            height: surface.dimension,
            rgbaBytes: surface.rgbaBytes,
            hasAlpha: true,
            pngBytes: pngBytes
        ) else {
            errorMessage = L10n.Shell.LocalCapture.sketchpadReloadError.localized(in: locale)
            return nil
        }
        errorMessage = nil
        activeLocalTextureId = registered.entry.id
        onBoundLocalTexture(registered.entry)
        return registered.entry
    }

    private func promoteCurrentCanvas() {
        debouncedCommitTask?.cancel()
        guard let entry = commitHotReloadNow(includePng: true), !entry.pngBytes.isEmpty else {
            errorMessage = L10n.Shell.LocalCapture.sketchpadReloadError.localized(in: locale)
            return
        }
        if let onPromoteToUpload {
            onPromoteToUpload(entry)
            dismiss()
        } else {
            promotedEntryForUpload = entry
        }
    }
}

// MARK: - Native iOS / iPadOS Apple Pencil Bridge (`UITouch`)

#if os(iOS)
    private struct SketchpadUIKitCanvasBridge: UIViewRepresentable {
        let canvasDimension: Int
        let viewSide: CGFloat
        let canvasScale: CGFloat
        let canvasOffset: CGSize
        let strokeEngine: StylusStrokeEngine
        let brushConfig: SketchBrushConfig
        let onStrokeVisualUpdate: () -> Void
        let onStrokeEnded: () -> Void
        let onPanZoomChanged: (CGSize, CGFloat) -> Void

        func makeUIView(context: Context) -> SketchpadTouchView {
            let view = SketchpadTouchView()
            view.backgroundColor = .clear
            view.isMultipleTouchEnabled = true
            updateView(view)
            return view
        }

        func updateUIView(_ uiView: SketchpadTouchView, context: Context) {
            updateView(uiView)
        }

        private func updateView(_ view: SketchpadTouchView) {
            view.canvasDimension = canvasDimension
            view.viewSide = viewSide
            view.canvasScale = canvasScale
            view.canvasOffset = canvasOffset
            view.strokeEngine = strokeEngine
            view.brushConfig = brushConfig
            view.onStrokeVisualUpdate = onStrokeVisualUpdate
            view.onStrokeEnded = onStrokeEnded
            view.onPanZoomChanged = onPanZoomChanged
        }
    }

    private final class SketchpadTouchView: UIView {
        var canvasDimension: Int = 512
        var viewSide: CGFloat = 320
        var canvasScale: CGFloat = 1.0
        var canvasOffset: CGSize = .zero
        var strokeEngine: StylusStrokeEngine?
        var brushConfig = SketchBrushConfig()
        var onStrokeVisualUpdate: (() -> Void)?
        var onStrokeEnded: (() -> Void)?
        var onPanZoomChanged: ((CGSize, CGFloat) -> Void)?

        private var lastPanPoint: CGPoint?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let strokeEngine, let primary = selectPrimaryTouch(touches) else { return }
            let totalTouches = event?.allTouches?.count ?? touches.count
            let toolType = mapToolType(primary)
            let route = strokeEngine.routePointer(phase: .began, toolType: toolType, pointerCount: totalTouches)
            switch route {
            case .rejectPalm:
                return
            case .panZoom:
                strokeEngine.cancelStroke()
                lastPanPoint = primary.location(in: self)
            case .draw:
                lastPanPoint = nil
                let sample = makeSample(from: primary, toolType: toolType)
                strokeEngine.beginStroke(sample: sample, config: brushConfig)
                onStrokeVisualUpdate?()
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let strokeEngine, let primary = selectPrimaryTouch(touches) else { return }
            let totalTouches = event?.allTouches?.count ?? touches.count
            let toolType = mapToolType(primary)
            let route = strokeEngine.routePointer(phase: .moved, toolType: toolType, pointerCount: totalTouches)
            switch route {
            case .rejectPalm:
                return
            case .panZoom:
                let loc = primary.location(in: self)
                if let prev = lastPanPoint {
                    onPanZoomChanged?(CGSize(width: loc.x - prev.x, height: loc.y - prev.y), 1.0)
                }
                lastPanPoint = loc
            case .draw:
                let coalesced = event?.coalescedTouches(for: primary) ?? [primary]
                let samples = coalesced.map { makeSample(from: $0, toolType: toolType) }
                if strokeEngine.appendSamples(samples, config: brushConfig) {
                    onStrokeVisualUpdate?()
                }
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let strokeEngine, let primary = selectPrimaryTouch(touches) else { return }
            let toolType = mapToolType(primary)
            _ = strokeEngine.routePointer(phase: .ended, toolType: toolType, pointerCount: 0)
            lastPanPoint = nil
            if strokeEngine.endStroke() != nil {
                onStrokeEnded?()
            }
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let strokeEngine else { return }
            if let primary = selectPrimaryTouch(touches) {
                _ = strokeEngine.routePointer(phase: .cancelled, toolType: mapToolType(primary), pointerCount: 0)
            }
            lastPanPoint = nil
            strokeEngine.cancelStroke()
            onStrokeVisualUpdate?()
        }

        private func selectPrimaryTouch(_ touches: Set<UITouch>) -> UITouch? {
            if let pencil = touches.first(where: { $0.type == .pencil }) {
                return pencil
            }
            return touches.first
        }

        private func mapToolType(_ touch: UITouch) -> StylusPointerToolType {
            touch.type == .pencil ? .stylus : .finger
        }

        private func makeSample(from touch: UITouch, toolType: StylusPointerToolType) -> StylusPointerSample {
            let loc = touch.location(in: self)
            let side = max(min(bounds.width, bounds.height), 1)
            let center = side * 0.5
            let unshiftedX = (loc.x - center - canvasOffset.width) / canvasScale + center
            let unshiftedY = (loc.y - center - canvasOffset.height) / canvasScale + center
            let scale = CGFloat(canvasDimension) / side

            let pressure: Float
            if touch.maximumPossibleForce > 0 {
                pressure = Float(min(max(touch.force / touch.maximumPossibleForce, 0), 1))
            } else {
                pressure = toolType == .stylus ? 0.5 : 0.65
            }
            let tilt = toolType == .stylus ? max(0, (Float.pi / 2.0) - Float(touch.altitudeAngle)) : 0
            let azimuth = toolType == .stylus ? Float(touch.azimuthAngle(in: self)) : 0
            return StylusPointerSample(
                x: Float(unshiftedX * scale),
                y: Float(unshiftedY * scale),
                pressure: pressure,
                tilt: tilt,
                orientation: azimuth,
                toolType: toolType,
                isPrimaryButtonPressed: false,
                eventTimeMs: Int64(touch.timestamp * 1000.0)
            )
        }
    }
#endif

// MARK: - Native macOS Tablet & Trackpad Bridge (`NSEvent`)

#if os(macOS)
    private struct SketchpadAppKitCanvasBridge: NSViewRepresentable {
        let canvasDimension: Int
        let viewSide: CGFloat
        let canvasScale: CGFloat
        let canvasOffset: CGSize
        let strokeEngine: StylusStrokeEngine
        let brushConfig: SketchBrushConfig
        let onStrokeVisualUpdate: () -> Void
        let onStrokeEnded: () -> Void
        let onPanZoomChanged: (CGSize, CGFloat) -> Void

        func makeNSView(context: Context) -> SketchpadMouseTabletView {
            let view = SketchpadMouseTabletView()
            updateView(view)
            return view
        }

        func updateNSView(_ nsView: SketchpadMouseTabletView, context: Context) {
            updateView(nsView)
        }

        private func updateView(_ view: SketchpadMouseTabletView) {
            view.canvasDimension = canvasDimension
            view.viewSide = viewSide
            view.canvasScale = canvasScale
            view.canvasOffset = canvasOffset
            view.strokeEngine = strokeEngine
            view.brushConfig = brushConfig
            view.onStrokeVisualUpdate = onStrokeVisualUpdate
            view.onStrokeEnded = onStrokeEnded
            view.onPanZoomChanged = onPanZoomChanged
        }
    }

    private final class SketchpadMouseTabletView: NSView {
        var canvasDimension: Int = 512
        var viewSide: CGFloat = 320
        var canvasScale: CGFloat = 1.0
        var canvasOffset: CGSize = .zero
        var strokeEngine: StylusStrokeEngine?
        var brushConfig = SketchBrushConfig()
        var onStrokeVisualUpdate: (() -> Void)?
        var onStrokeEnded: (() -> Void)?
        var onPanZoomChanged: ((CGSize, CGFloat) -> Void)?

        private var isTabletEraserActive: Bool = false

        override var isFlipped: Bool { true }

        override func tabletProximity(with event: NSEvent) {
            isTabletEraserActive = event.isEnteringProximity && event.pointingDeviceType == .eraser
        }

        override func mouseDown(with event: NSEvent) {
            guard let strokeEngine else { return }
            let sample = makeSample(from: event)
            _ = strokeEngine.routePointer(phase: .began, toolType: sample.toolType, pointerCount: 1)
            strokeEngine.beginStroke(sample: sample, config: brushConfig)
            onStrokeVisualUpdate?()
        }

        override func mouseDragged(with event: NSEvent) {
            guard let strokeEngine else { return }
            let sample = makeSample(from: event)
            _ = strokeEngine.routePointer(phase: .moved, toolType: sample.toolType, pointerCount: 1)
            if strokeEngine.appendSamples([sample], config: brushConfig) {
                onStrokeVisualUpdate?()
            }
        }

        override func mouseUp(with event: NSEvent) {
            guard let strokeEngine else { return }
            let sample = makeSample(from: event)
            _ = strokeEngine.routePointer(phase: .ended, toolType: sample.toolType, pointerCount: 0)
            if strokeEngine.endStroke() != nil {
                onStrokeEnded?()
            }
        }

        override func magnify(with event: NSEvent) {
            let factor = max(0.5, 1.0 + event.magnification)
            onPanZoomChanged?(.zero, factor)
        }

        override func scrollWheel(with event: NSEvent) {
            onPanZoomChanged?(CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY), 1.0)
        }

        private func makeSample(from event: NSEvent) -> StylusPointerSample {
            let loc = convert(event.locationInWindow, from: nil)
            let side = max(min(bounds.width, bounds.height), 1)
            let center = side * 0.5
            let unshiftedX = (loc.x - center - canvasOffset.width) / canvasScale + center
            let unshiftedY = (loc.y - center - canvasOffset.height) / canvasScale + center
            let scale = CGFloat(canvasDimension) / side

            let toolType: StylusPointerToolType
            if event.subtype == .tabletProximity {
                switch event.pointingDeviceType {
                case .eraser:
                    toolType = .eraser
                case .pen:
                    toolType = .stylus
                default:
                    toolType = .mouse
                }
            } else if event.subtype == .tabletPoint {
                toolType = isTabletEraserActive ? .eraser : .stylus
            } else {
                toolType = .mouse
            }

            let pressure = event.pressure > 0 ? event.pressure : 0.65
            let tiltPoint = event.tilt
            let tiltMag = Float(min(hypot(tiltPoint.x, tiltPoint.y), 1.0)) * (Float.pi / 2.0)
            let orientation = Float(atan2(tiltPoint.y, tiltPoint.x))
            return StylusPointerSample(
                x: Float(unshiftedX * scale),
                y: Float(unshiftedY * scale),
                pressure: pressure,
                tilt: tiltMag,
                orientation: orientation,
                toolType: toolType,
                isPrimaryButtonPressed: false,
                eventTimeMs: Int64(event.timestamp * 1000.0)
            )
        }
    }
#endif
