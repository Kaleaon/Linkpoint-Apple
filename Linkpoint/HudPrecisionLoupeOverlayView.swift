// HudPrecisionLoupeOverlayView.swift — Native SwiftUI 4x circular HUD precision
// loupe overlay and macro naming sheet for iOS 17+, macOS 14+, and visionOS 2.0+.
//
// Renders a safe-area-clamped 4x magnified circular lens above the fingertip or
// near the pointer over a frozen viewport snapshot (world + Metal HUD overlay),
// an edge-clamped crosshair reticle locked to the committed pixel, a 4x badge,
// and a slim action pill with "Release to Tap" and "Pin Macro" controls.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// Platform-neutral bitmap wrapper for frozen viewport snapshots rendered in
/// `HudPrecisionLoupeOverlayView`.
struct HudLoupeSnapshotImage {
    let cgImage: CGImage
    let pixelWidth: Int
    let pixelHeight: Int

    #if canImport(UIKit)
        init?(uiImage: UIImage) {
            guard let cg = uiImage.cgImage else { return nil }
            self.cgImage = cg
            self.pixelWidth = cg.width
            self.pixelHeight = cg.height
        }
    #elseif canImport(AppKit)
        init?(nsImage: NSImage) {
            var rect = CGRect(origin: .zero, size: nsImage.size)
            guard let cg = nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
                return nil
            }
            self.cgImage = cg
            self.pixelWidth = cg.width
            self.pixelHeight = cg.height
        }
    #endif
}

struct HudPrecisionLoupeOverlayView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    let snapshot: HudLoupeSnapshotImage?
    let reticlePoint: CGPoint
    let pinOnRelease: Bool
    let onTogglePinOnRelease: () -> Void
    let onCancel: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let viewportW = max(Double(proxy.size.width), 1.0)
            let viewportH = max(Double(proxy.size.height), 1.0)
            let diameter = HudLoupeGeometryPolicy.defaultDiameterPt
            let radius = diameter * 0.5
            let safeInsets = HudLoupeSafeInsets(
                left: Double(proxy.safeAreaInsets.leading),
                top: Double(proxy.safeAreaInsets.top),
                right: Double(proxy.safeAreaInsets.trailing),
                bottom: Double(proxy.safeAreaInsets.bottom)
            )
            let center = HudLoupeGeometryPolicy.computeCenter(
                fingerX: Double(reticlePoint.x),
                fingerY: Double(reticlePoint.y),
                viewportWidth: viewportW,
                viewportHeight: viewportH,
                loupeRadius: radius,
                offsetAboveFinger: HudLoupeGeometryPolicy.defaultOffsetAboveFingerPt,
                edgeMargin: HudLoupeGeometryPolicy.defaultEdgeMarginPt,
                pillClearance: HudLoupeGeometryPolicy.defaultPillClearancePt,
                safeInsets: safeInsets
            )
            let bmpW = snapshot?.pixelWidth ?? max(Int(viewportW.rounded()), 1)
            let bmpH = snapshot?.pixelHeight ?? max(Int(viewportH.rounded()), 1)
            let projection = HudLoupeGeometryPolicy.computeProjection(
                reticleX: Double(reticlePoint.x),
                reticleY: Double(reticlePoint.y),
                viewportWidth: viewportW,
                viewportHeight: viewportH,
                bitmapWidth: bmpW,
                bitmapHeight: bmpH,
                lensWidth: diameter,
                lensHeight: diameter,
                zoomFactor: HudLoupeGeometryPolicy.defaultZoomFactor
            )

            ZStack(alignment: .topLeading) {
                // Touch-point ring at the raw finger/pointer coordinate.
                Circle()
                    .fill(theme.accent.opacity(0.16))
                    .overlay(
                        Circle()
                            .stroke(theme.accent.opacity(0.85), lineWidth: 2)
                    )
                    .frame(width: 28, height: 28)
                    .position(x: reticlePoint.x, y: reticlePoint.y)
                    .allowsHitTesting(false)

                // Circular 4x loupe lens + attached action pill.
                VStack(spacing: 8) {
                    ZStack(alignment: .top) {
                        loupeCanvas(
                            diameter: diameter,
                            projection: projection
                        )
                        .frame(width: diameter, height: diameter)
                        .clipShape(Circle())
                        .overlay(
                            Circle()
                                .stroke(theme.accent, lineWidth: 2.5)
                        )
                        .shadow(color: theme.onSurface.opacity(0.28), radius: 10, x: 0, y: 4)
                        .accessibilityIdentifier("world_hud_loupe_circle")

                        Text(L10n.World.hudLoupeZoomBadge.key)
                            .linkpointFont(.caption2, weight: .bold)
                            .foregroundStyle(theme.onAccent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(theme.accent, in: Capsule())
                            .padding(.top, 8)
                            .allowsHitTesting(false)
                    }

                    actionPill
                }
                .position(x: center.x, y: center.y + 24)
                .accessibilityIdentifier("world_hud_loupe_lens_group")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.World.hudLoupeOverlayCd.key)
        .accessibilityIdentifier("world_hud_loupe_overlay")
    }

    private func loupeCanvas(
        diameter: Double,
        projection: HudLoupeProjection
    ) -> some View {
        Canvas { context, size in
            context.fill(
                Path(ellipseIn: CGRect(origin: .zero, size: size)),
                with: .color(theme.surface)
            )
            if let snapshot {
                let cropRect = CGRect(
                    x: projection.srcOffset.x,
                    y: projection.srcOffset.y,
                    width: projection.srcSize.width,
                    height: projection.srcSize.height
                )
                if let cropped = snapshot.cgImage.cropping(to: cropRect) {
                    let dstRect = CGRect(
                        x: projection.dstOffset.x,
                        y: projection.dstOffset.y,
                        width: projection.dstSize.width,
                        height: projection.dstSize.height
                    )
                    context.draw(
                        Image(decorative: cropped, scale: 1.0),
                        in: dstRect
                    )
                }
            }

            let cx = projection.crosshairOffset.x
            let cy = projection.crosshairOffset.y
            var hLine = Path()
            hLine.move(to: CGPoint(x: 0, y: cy))
            hLine.addLine(to: CGPoint(x: size.width, y: cy))
            var vLine = Path()
            vLine.move(to: CGPoint(x: cx, y: 0))
            vLine.addLine(to: CGPoint(x: cx, y: size.height))
            context.stroke(hLine, with: .color(theme.accent.opacity(0.8)), lineWidth: 1)
            context.stroke(vLine, with: .color(theme.accent.opacity(0.8)), lineWidth: 1)

            let reticleRect = CGRect(x: cx - 6, y: cy - 6, width: 12, height: 12)
            context.fill(Path(ellipseIn: reticleRect), with: .color(theme.accent.opacity(0.22)))
            context.stroke(Path(ellipseIn: reticleRect), with: .color(theme.accent), lineWidth: 1.5)
        }
    }

    private var actionPill: some View {
        HStack(spacing: 8) {
            Text(
                pinOnRelease
                    ? L10n.World.hudLoupeReleaseToPin.key
                    : L10n.World.hudLoupeReleaseToTap.key
            )
            .linkpointFont(.caption, weight: .semibold)
            .foregroundStyle(theme.onSurface)
            .lineLimit(1)

            Button {
                onTogglePinOnRelease()
            } label: {
                Label(
                    L10n.World.hudLoupePinMacro.key,
                    systemImage: pinOnRelease ? "pin.fill" : "pin"
                )
                .linkpointFont(.caption, weight: .semibold)
                .padding(.horizontal, 10)
                .frame(minWidth: 48, minHeight: 48)
                .background(
                    pinOnRelease ? theme.accent : theme.surfaceVariant,
                    in: Capsule()
                )
                .foregroundStyle(pinOnRelease ? theme.onAccent : theme.onSurface)
            }
            .buttonStyle(.linkpointFocusableCapsule)
            .accessibilityIdentifier("world_hud_loupe_pin_toggle")

            Button {
                onCancel()
            } label: {
                Image(systemName: "xmark")
                    .linkpointFont(.caption, weight: .bold)
                    .frame(minWidth: 48, minHeight: 48)
                    .foregroundStyle(theme.onSurface)
            }
            .buttonStyle(.linkpointFocusableCircle)
            .accessibilityLabel(L10n.World.hudLoupeCancelCd.key)
            .accessibilityIdentifier("world_hud_loupe_cancel")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(theme.surface.opacity(0.92), in: Capsule())
        .overlay(
            Capsule()
                .stroke(theme.border, lineWidth: 1)
        )
    }
}

/// Accessible label prompt sheet shown after releasing a HUD loupe tap in Pin Macro mode.
struct HudMacroNamePromptSheet: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss

    let hudLabel: String
    let suggestedLabel: String
    let onSave: (String) -> Void
    let onCancel: () -> Void

    @State private var labelDraft: String

    init(
        hudLabel: String,
        suggestedLabel: String,
        onSave: @escaping (String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.hudLabel = hudLabel
        self.suggestedLabel = suggestedLabel
        self.onSave = onSave
        self.onCancel = onCancel
        _labelDraft = State(initialValue: suggestedLabel)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.World.hudMacroSaveTitle.key)
                .linkpointFont(.headline, weight: .semibold)
                .foregroundStyle(theme.onSurface)

            Text(
                L10n.World.hudMacroSaveSubtitle.formatted(
                    in: locale,
                    ["hud": hudLabel]
                )
            )
            .linkpointFont(.footnote)
            .foregroundStyle(theme.onSurfaceVariant)

            // Bevel per-field adoption
            // (session 2203): the HUD
            // macro name well takes
            // the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, no
            // disabled gate on the
            // field), host on the
            // field control, caption
            // label outside the
            // overlay, per field not
            // to the macro-name sheet.
            // The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is
            // decorative and
            // hit-test-transparent,
            // label, binding, font
            // and identifier
            // untouched.
            AccessibleLabeledTextField(
                L10n.World.hudMacroNamePlaceholder.key,
                text: $labelDraft,
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .linkpointFont(.body)
            .accessibilityIdentifier("world_hud_macro_name_field")

            HStack(spacing: 12) {
                Button {
                    onCancel()
                    dismiss()
                } label: {
                    Text(L10n.Common.cancel.key)
                        .linkpointFont(.body, weight: .medium)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("world_hud_macro_cancel_button")

                Button {
                    let finalLabel = labelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    onSave(finalLabel.isEmpty ? suggestedLabel : finalLabel)
                    dismiss()
                } label: {
                    Text(L10n.World.hudMacroSaveConfirm.key)
                        .linkpointFont(.body, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("world_hud_macro_save_button")
            }
        }
        .padding(20)
        .linkpointScreenSurface()
    }
}
