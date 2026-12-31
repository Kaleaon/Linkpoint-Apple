// VisualLensCropOverlayView.swift — Interactive full-viewport crop overlay
// displayed over a HUD-free frozen 3D viewport frame for Visual Lens OCR & QR scanning.

import Foundation
import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

#if canImport(UIKit)
    /// Interactive full-viewport crop overlay over a frozen 3D viewport frame.
    ///
    /// Supports dragging inside the frame to reposition, dragging any of the four
    /// corner handles to resize, single-pointer nudge/resize/reset controls,
    /// VoiceOver custom accessibility actions, recapture, and scan confirmation.
    struct VisualLensCropOverlayView: View {
        let snapshotImage: UIImage
        @Binding var cropRect: NormalizedCropRect
        let fallbackBannerKey: L10nKey?
        let onConfirmScan: () -> Void
        let onRecapture: () -> Void
        let onCancel: () -> Void

        @Environment(\.linkpointTheme) private var theme
        @Environment(\.locale) private var locale

        @State private var dragStartCrop: NormalizedCropRect?
        @State private var activeHandle: VisualLensCropDragHandle = .none

        var body: some View {
            ZStack {
                theme.scheme.scrim.color
                    .ignoresSafeArea()

                GeometryReader { proxy in
                    let size = proxy.size
                    let norm = cropRect.clamped()
                    let left = CGFloat(norm.left) * size.width
                    let top = CGFloat(norm.top) * size.height
                    let right = CGFloat(norm.right) * size.width
                    let bottom = CGFloat(norm.bottom) * size.height
                    let boxWidth = max(right - left, 1)
                    let boxHeight = max(bottom - top, 1)

                    ZStack {
                        Image(uiImage: snapshotImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: size.width, height: size.height)
                            .clipped()
                            .accessibilityHidden(true)

                        cropScrimOverlay(
                            size: size,
                            left: left,
                            top: top,
                            right: right,
                            bottom: bottom
                        )
                        .allowsHitTesting(false)

                        cropFrameOverlay(
                            left: left,
                            top: top,
                            width: boxWidth,
                            height: boxHeight
                        )
                        .allowsHitTesting(false)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { value in
                                if dragStartCrop == nil {
                                    dragStartCrop = cropRect.clamped()
                                    activeHandle = hitTestHandle(
                                        point: value.startLocation,
                                        crop: cropRect.clamped(),
                                        size: size
                                    )
                                }
                                guard let startCrop = dragStartCrop,
                                      size.width > 0,
                                      size.height > 0
                                else {
                                    return
                                }
                                let dx = Float(value.translation.width / size.width)
                                let dy = Float(value.translation.height / size.height)
                                cropRect = startCrop.applyingDrag(
                                    handle: activeHandle,
                                    dx: dx,
                                    dy: dy
                                )
                            }
                            .onEnded { _ in
                                dragStartCrop = nil
                                activeHandle = .none
                            }
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L10n.Shell.VisualLens.cropSurfaceA11y.key)
                    .accessibilityValue(cropAccessibilityValue(norm))
                    .accessibilityAction(named: L10n.Shell.VisualLens.cropMoveLeft.localized(in: locale)) {
                        cropRect = cropRect.nudged(dx: -NormalizedCropRect.nudgeStep, dy: 0)
                    }
                    .accessibilityAction(named: L10n.Shell.VisualLens.cropMoveRight.localized(in: locale)) {
                        cropRect = cropRect.nudged(dx: NormalizedCropRect.nudgeStep, dy: 0)
                    }
                    .accessibilityAction(named: L10n.Shell.VisualLens.cropMoveUp.localized(in: locale)) {
                        cropRect = cropRect.nudged(dx: 0, dy: -NormalizedCropRect.nudgeStep)
                    }
                    .accessibilityAction(named: L10n.Shell.VisualLens.cropMoveDown.localized(in: locale)) {
                        cropRect = cropRect.nudged(dx: 0, dy: NormalizedCropRect.nudgeStep)
                    }
                    .accessibilityAction(named: L10n.Shell.VisualLens.cropExpand.localized(in: locale)) {
                        cropRect = cropRect.expanded()
                    }
                    .accessibilityAction(named: L10n.Shell.VisualLens.cropShrink.localized(in: locale)) {
                        cropRect = cropRect.shrunk()
                    }
                    .accessibilityAction(named: L10n.Shell.VisualLens.cropReset.localized(in: locale)) {
                        cropRect = .defaultRect
                    }
                    .accessibilityAction(named: L10n.Shell.VisualLens.cropScan.localized(in: locale)) {
                        onConfirmScan()
                    }
                    .accessibilityIdentifier("visual_lens_crop_canvas")
                }
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    topInstructionBanner
                    Spacer(minLength: 0)
                    bottomControlBar
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
            }
            .accessibilityIdentifier("visual_lens_crop_overlay")
        }

        private var topInstructionBanner: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.Shell.VisualLens.cropTitle.key)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)
                    .foregroundStyle(theme.scheme.onSurface.color)
                Text((fallbackBannerKey ?? L10n.Shell.VisualLens.cropHint).key)
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .accessibilityIdentifier(
                        fallbackBannerKey != nil
                            ? "visual_lens_crop_fallback_banner"
                            : "visual_lens_crop_hint"
                    )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(theme.scheme.surfaceContainerHigh.color.opacity(0.94))
            .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
        }

        private var bottomControlBar: some View {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    cropAdjustButton(
                        title: L10n.Shell.VisualLens.cropMoveLeft,
                        systemImage: "arrow.left",
                        id: "visual_lens_crop_move_left"
                    ) {
                        cropRect = cropRect.nudged(dx: -NormalizedCropRect.nudgeStep, dy: 0)
                    }
                    cropAdjustButton(
                        title: L10n.Shell.VisualLens.cropMoveRight,
                        systemImage: "arrow.right",
                        id: "visual_lens_crop_move_right"
                    ) {
                        cropRect = cropRect.nudged(dx: NormalizedCropRect.nudgeStep, dy: 0)
                    }
                    cropAdjustButton(
                        title: L10n.Shell.VisualLens.cropMoveUp,
                        systemImage: "arrow.up",
                        id: "visual_lens_crop_move_up"
                    ) {
                        cropRect = cropRect.nudged(dx: 0, dy: -NormalizedCropRect.nudgeStep)
                    }
                    cropAdjustButton(
                        title: L10n.Shell.VisualLens.cropMoveDown,
                        systemImage: "arrow.down",
                        id: "visual_lens_crop_move_down"
                    ) {
                        cropRect = cropRect.nudged(dx: 0, dy: NormalizedCropRect.nudgeStep)
                    }
                    cropAdjustButton(
                        title: L10n.Shell.VisualLens.cropShrink,
                        systemImage: "minus.magnifyingglass",
                        id: "visual_lens_crop_shrink"
                    ) {
                        cropRect = cropRect.shrunk()
                    }
                    cropAdjustButton(
                        title: L10n.Shell.VisualLens.cropExpand,
                        systemImage: "plus.magnifyingglass",
                        id: "visual_lens_crop_expand"
                    ) {
                        cropRect = cropRect.expanded()
                    }
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 96), spacing: 8)],
                    spacing: 8
                ) {
                    Button(action: onCancel) {
                        Label(L10n.Shell.VisualLens.cropCancel.key, systemImage: "xmark")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.VisualLens.cropCancel.key)
                    .accessibilityIdentifier("visual_lens_crop_cancel")

                    Button {
                        cropRect = .defaultRect
                    } label: {
                        Label(L10n.Shell.VisualLens.cropReset.key, systemImage: "arrow.counterclockwise")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.VisualLens.cropReset.key)
                    .accessibilityIdentifier("visual_lens_crop_reset")

                    Button(action: onRecapture) {
                        Label(L10n.Shell.VisualLens.recaptureViewport.key, systemImage: "camera")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.VisualLens.recaptureViewport.key)
                    .accessibilityIdentifier("visual_lens_crop_recapture")

                    Button(action: onConfirmScan) {
                        Label(L10n.Shell.VisualLens.cropScan.key, systemImage: "viewfinder")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel(L10n.Shell.VisualLens.cropScan.key)
                    .accessibilityIdentifier("visual_lens_crop_scan")
                }
            }
            .padding(12)
            .background(theme.scheme.surfaceContainerHigh.color.opacity(0.95))
            .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
        }

        private func cropAdjustButton(
            title: L10nKey,
            systemImage: String,
            id: String,
            action: @escaping () -> Void
        ) -> some View {
            Button(action: action) {
                Image(systemName: systemImage)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .frame(minWidth: 48, minHeight: 48)
            .accessibilityLabel(title.key)
            .accessibilityIdentifier(id)
        }

        private func cropScrimOverlay(
            size: CGSize,
            left: CGFloat,
            top: CGFloat,
            right: CGFloat,
            bottom: CGFloat
        ) -> some View {
            let scrimColor = theme.scheme.scrim.color.opacity(0.58)
            return Canvas { context, _ in
                context.fill(
                    Path(CGRect(x: 0, y: 0, width: size.width, height: top)),
                    with: .color(scrimColor)
                )
                context.fill(
                    Path(CGRect(x: 0, y: bottom, width: size.width, height: max(size.height - bottom, 0))),
                    with: .color(scrimColor)
                )
                context.fill(
                    Path(CGRect(x: 0, y: top, width: left, height: max(bottom - top, 0))),
                    with: .color(scrimColor)
                )
                context.fill(
                    Path(
                        CGRect(
                            x: right,
                            y: top,
                            width: max(size.width - right, 0),
                            height: max(bottom - top, 0)
                        )
                    ),
                    with: .color(scrimColor)
                )
            }
        }

        private func cropFrameOverlay(
            left: CGFloat,
            top: CGFloat,
            width: CGFloat,
            height: CGFloat
        ) -> some View {
            let accent = theme.scheme.primary.color
            let right = left + width
            let bottom = top + height
            let cornerLen: CGFloat = 22
            let handleSize: CGFloat = 14

            return ZStack {
                Canvas { context, _ in
                    let rect = CGRect(x: left, y: top, width: width, height: height)
                    context.stroke(Path(rect), with: .color(accent), lineWidth: 2.5)

                    var corners = Path()
                    corners.move(to: CGPoint(x: left, y: top + cornerLen))
                    corners.addLine(to: CGPoint(x: left, y: top))
                    corners.addLine(to: CGPoint(x: left + cornerLen, y: top))

                    corners.move(to: CGPoint(x: right - cornerLen, y: top))
                    corners.addLine(to: CGPoint(x: right, y: top))
                    corners.addLine(to: CGPoint(x: right, y: top + cornerLen))

                    corners.move(to: CGPoint(x: left, y: bottom - cornerLen))
                    corners.addLine(to: CGPoint(x: left, y: bottom))
                    corners.addLine(to: CGPoint(x: left + cornerLen, y: bottom))

                    corners.move(to: CGPoint(x: right - cornerLen, y: bottom))
                    corners.addLine(to: CGPoint(x: right, y: bottom))
                    corners.addLine(to: CGPoint(x: right, y: bottom - cornerLen))

                    context.stroke(corners, with: .color(accent), lineWidth: 4.5)
                }

                ForEach(
                    Array(
                        [
                            CGPoint(x: left, y: top),
                            CGPoint(x: right, y: top),
                            CGPoint(x: left, y: bottom),
                            CGPoint(x: right, y: bottom),
                        ].enumerated()
                    ),
                    id: \.offset
                ) { _, pt in
                    Circle()
                        .fill(accent)
                        .frame(width: handleSize, height: handleSize)
                        .position(pt)
                }
            }
        }

        private func hitTestHandle(
            point: CGPoint,
            crop: NormalizedCropRect,
            size: CGSize
        ) -> VisualLensCropDragHandle {
            let left = CGFloat(crop.left) * size.width
            let top = CGFloat(crop.top) * size.height
            let right = CGFloat(crop.right) * size.width
            let bottom = CGFloat(crop.bottom) * size.height
            let threshold = max(28, min(size.width, size.height) * 0.10)

            if hypot(point.x - left, point.y - top) <= threshold { return .topLeft }
            if hypot(point.x - right, point.y - top) <= threshold { return .topRight }
            if hypot(point.x - left, point.y - bottom) <= threshold { return .bottomLeft }
            if hypot(point.x - right, point.y - bottom) <= threshold { return .bottomRight }
            if point.x >= left && point.x <= right && point.y >= top && point.y <= bottom {
                return .move
            }
            return .none
        }

        private func cropAccessibilityValue(_ norm: NormalizedCropRect) -> String {
            let wPct = Int((norm.width * 100).rounded())
            let hPct = Int((norm.height * 100).rounded())
            let xPct = Int((norm.left * 100).rounded())
            let yPct = Int((norm.top * 100).rounded())
            return "\(wPct)% by \(hPct)% at \(xPct)%, \(yPct)%"
        }
    }
#endif
