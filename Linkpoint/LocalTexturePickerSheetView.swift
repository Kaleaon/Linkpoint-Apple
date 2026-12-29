// Linkpoint for iOS — Session-scoped Local Texture Picker sheet for Build Studio.
//
// Lets builders import a photo, file, or camera capture as a bounded power-of-two
// local texture in `LocalTextureRegistry`, inspect session memory usage, and apply
// or remove local prim face previews at L$0.

import CoreGraphics
import ImageIO
import SwiftUI

/// Request payload for launching `LocalTextureSketchpadSheetView` from the local texture picker.
private struct LocalTexturePickerSketchRequest: Identifiable {
    let id = UUID()
    let displayName: String
    let existingTextureId: UUID?
}

/// SwiftUI sheet for picking, capturing, sketching, managing, and applying session-scoped Local Textures.
struct LocalTexturePickerSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    let onSelectTexture: (LocalTextureEntry) -> Void
    let onPromoteToUpload: ((LocalTextureEntry) -> Void)?

    @State private var showPhotoPicker = false
    @State private var showDocumentPicker = false
    @State private var showCameraCapture = false
    @State private var sketchpadRequest: LocalTexturePickerSketchRequest?
    @State private var errorMessage: String?

    init(
        onSelectTexture: @escaping (LocalTextureEntry) -> Void,
        onPromoteToUpload: ((LocalTextureEntry) -> Void)? = nil
    ) {
        self.onSelectTexture = onSelectTexture
        self.onPromoteToUpload = onPromoteToUpload
    }

    private var entries: [LocalTextureEntry] {
        _ = commerceInventoryStore.localTextureRevision
        return commerceInventoryStore.localTextureRegistry.activeEntries.reversed()
    }

    private var memorySummaryText: String {
        _ = commerceInventoryStore.localTextureRevision
        let registry = commerceInventoryStore.localTextureRegistry
        let usedMb = String(format: "%.1f MB", Double(registry.totalResidentBytes) / (1024.0 * 1024.0))
        let capMb = String(format: "%.0f MB", Double(registry.maxTotalBytes) / (1024.0 * 1024.0))
        return L10n.Shell.LocalCapture.localTextureMemoryFormat.formatted(
            in: locale,
            [
                "count": "\(registry.count)",
                "used": usedMb,
                "cap": capMb,
            ]
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(L10n.Shell.LocalCapture.localTextureSectionHint.key)
                    .linkpointFont(.callout)
                    .foregroundStyle(.secondary)

                importButtons

                Text(memorySummaryText)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("local_texture_memory_summary")

                if let errorMessage {
                    // Session 2076: ThemedInline adoption,
                    // local texture picker error (only
                    // incumbent banner in this file).
                    // Error stays assertive via the
                    // adoption plan, font .callout passes
                    // through (s2071 host font/colourblind
                    // parity), no bottom action (import
                    // buttons stay separate siblings
                    // above), identifier preserved.
                    let plan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: errorMessage,
                        tone: plan.tone,
                        announcementOverride:
                            plan.announcementOverride,
                        font: .callout
                    )
                    .accessibilityIdentifier(
                        "local_texture_picker_error")
                }

                if entries.isEmpty {
                    Text(L10n.Shell.LocalCapture.localTextureEmpty.key)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.scheme.surfaceContainer.color, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("local_texture_empty_state")
                } else {
                    VStack(spacing: 10) {
                        ForEach(entries) { entry in
                            localTextureRow(entry)
                        }
                    }
                }
            }
            .padding(16)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.LocalCapture.localTexturePickerTitle,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction,
            onDismiss: { dismiss() }
        )
        .accessibilityIdentifier("local_texture_picker_sheet")
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPickerView(
                onBeginLoading: {},
                onPickBatch: { files in
                    importPickedFiles(files)
                },
                onError: { message in
                    errorMessage = message
                }
            )
        }
        .sheet(isPresented: $showDocumentPicker) {
            DocumentPickerView(
                onBeginLoading: {},
                onPickBatch: { files in
                    importPickedFiles(files)
                },
                onError: { message in
                    errorMessage = message
                }
            )
        }
        .sheet(isPresented: $showCameraCapture) {
            CameraTextureCaptureSheetView { pngData, fileName in
                importPickedFiles([(pngData, fileName)])
            }
        }
        .sheet(item: $sketchpadRequest) { request in
            LocalTextureSketchpadSheetView(
                displayName: request.displayName,
                initialUvOverlay: .none,
                initialLocalTextureId: request.existingTextureId,
                onBoundLocalTexture: { entry in
                    onSelectTexture(entry)
                },
                onPromoteToUpload: onPromoteToUpload
            )
            .environment(commerceInventoryStore)
        }
    }

    private var importButtons: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button(L10n.Shell.LocalCapture.localTexturePickPhoto.key) {
                    showPhotoPicker = true
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityIdentifier("local_texture_pick_photo_btn")

                Button(L10n.Shell.LocalCapture.localTexturePickFile.key) {
                    showDocumentPicker = true
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityIdentifier("local_texture_pick_file_btn")

                Button(L10n.Shell.LocalCapture.capturePhoto.key) {
                    showCameraCapture = true
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityIdentifier("local_texture_capture_photo_btn")
            }

            Button(L10n.Shell.LocalCapture.sketchpadNewBtn.key) {
                sketchpadRequest = LocalTexturePickerSketchRequest(
                    displayName: L10n.Shell.LocalCapture.sketchpadDefaultName.localized(in: locale),
                    existingTextureId: nil
                )
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("local_texture_new_sketch_btn")
        }
    }

    private func localTextureRow(_ entry: LocalTextureEntry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.displayName)
                    .linkpointFont(.headline)
                    .lineLimit(1)
                Text("\(entry.width)×\(entry.height)")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button(L10n.Shell.LocalCapture.sketchpadEditBtn.key) {
                sketchpadRequest = LocalTexturePickerSketchRequest(
                    displayName: entry.displayName,
                    existingTextureId: entry.id
                )
            }
            .buttonStyle(.bordered)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("local_texture_sketch_\(entry.id.uuidString.lowercased())")

            Button(L10n.Shell.LocalCapture.localTextureApplyBtn.key) {
                onSelectTexture(entry)
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("local_texture_apply_\(entry.id.uuidString.lowercased())")

            Button(L10n.Shell.LocalCapture.localTextureRemoveBtn.key, role: .destructive) {
                commerceInventoryStore.removeLocalTexture(entry.id)
            }
            .buttonStyle(.bordered)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("local_texture_remove_\(entry.id.uuidString.lowercased())")
        }
        .padding(12)
        .background(theme.scheme.surfaceContainer.color, in: RoundedRectangle(cornerRadius: 12))
    }

    private func importPickedFiles(_ files: [(Data, String)]) {
        guard let first = files.first else { return }
        let maxDim = commerceInventoryStore.localTextureRegistry.maxDimension
        guard let decoded = Self.decodeToPowerOfTwoRgba(data: first.0, maxDimension: maxDim) else {
            errorMessage = L10n.Shell.LocalCapture.localTextureDecodeError.localized(in: locale)
            return
        }
        errorMessage = nil
        let displayName = (first.1 as NSString).deletingPathExtension
        if let result = commerceInventoryStore.registerLocalTexture(
            displayName: displayName,
            width: decoded.width,
            height: decoded.height,
            rgbaBytes: decoded.rgbaBytes,
            hasAlpha: decoded.hasAlpha,
            pngBytes: decoded.pngBytes
        ) {
            onSelectTexture(result.entry)
            dismiss()
        }
    }

    /// Decode arbitrary image data to power-of-two RGBA8 bytes + PNG bytes for `LocalTextureRegistry`.
    static func decodeToPowerOfTwoRgba(
        data: Data,
        maxDimension: Int
    ) -> (width: Int, height: Int, rgbaBytes: Data, hasAlpha: Bool, pngBytes: Data)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let targetW = CameraTextureCaptureLogic.nearestPowerOfTwoDimension(cgImage.width, maxDimension: maxDimension)
        let targetH = CameraTextureCaptureLogic.nearestPowerOfTwoDimension(cgImage.height, maxDimension: maxDimension)
        let byteCount = targetW * targetH * 4
        var rgba = Data(count: byteCount)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        let rendered: CGImage? = rgba.withUnsafeMutableBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: targetW,
                      height: targetH,
                      bitsPerComponent: 8,
                      bytesPerRow: targetW * 4,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return nil
            }
            context.interpolationQuality = .high
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            return context.makeImage()
        }
        guard let finalImage = rendered else { return nil }

        let pngBuffer = NSMutableData()
        if let destination = CGImageDestinationCreateWithData(
            pngBuffer as CFMutableData,
            "public.png" as CFString,
            1,
            nil
        ) {
            CGImageDestinationAddImage(destination, finalImage, nil)
            CGImageDestinationFinalize(destination)
        }

        let alphaInfo = cgImage.alphaInfo
        let hasAlpha = alphaInfo != .none && alphaInfo != .noneSkipFirst && alphaInfo != .noneSkipLast
        return (targetW, targetH, rgba, hasAlpha, pngBuffer as Data)
    }
}
