// Linkpoint for iOS — Shared attachment point picker sheet used by both
// Inventory ("Attach to…") and Outfits ("Move" worn attachment in place).
//
// Reuses OutfitActionPolicy.attachmentPoints (body + HUD points) and
// OutfitActionPolicy.AttachmentPicker (Add vs. Replace mode).

import SwiftUI

struct AttachmentPointPickerSheet: View {
    @Environment(\.locale) private var locale
    let title: String
    let currentPointId: Int?
    @Binding var picker: OutfitActionPolicy.AttachmentPicker
    let accessibilityPrefix: String
    /// Per-destination gate (session 1981, Android dc7a0d1c):
    /// the Move picker disables destinations the RLVa detach
    /// lock forbids while keeping the current point enabled.
    /// Attach-to for an unworn item leaves every point enabled.
    let isDestinationEnabled: (Int) -> Bool
    let onSelectPoint: (Int) -> Void
    let onCancel: () -> Void

    init(
        title: String,
        currentPointId: Int? = nil,
        picker: Binding<OutfitActionPolicy.AttachmentPicker>,
        accessibilityPrefix: String = "inventory_attach",
        isDestinationEnabled: @escaping (Int) -> Bool = { _ in true },
        onSelectPoint: @escaping (Int) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.title = title
        self.currentPointId = currentPointId
        _picker = picker
        self.accessibilityPrefix = accessibilityPrefix
        self.isDestinationEnabled = isDestinationEnabled
        self.onSelectPoint = onSelectPoint
        self.onCancel = onCancel
    }

    var body: some View {
        List {
            Section {
                Picker(L10n.Shell.InventoryExt.attachModePicker.key, selection: $picker.addMode) {
                    Text(L10n.Shell.InventoryExt.addAction.key).tag(true)
                    Text(L10n.Shell.InventoryExt.replaceAction.key).tag(false)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityIdentifier("\(accessibilityPrefix)_mode_picker")

                Text(picker.helperFallback)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("\(accessibilityPrefix)_mode_helper")
            } header: {
                Text(L10n.Shell.InventoryExt.modeHeader.key)
            }

            Section(L10n.Shell.InventoryExt.bodyPointsSection.key) {
                ForEach(OutfitActionPolicy.bodyAttachmentPoints) { point in
                    pointRow(point)
                }
            }

            Section(L10n.Shell.InventoryExt.hudPointsSection.key) {
                ForEach(OutfitActionPolicy.hudAttachmentPoints) { point in
                    pointRow(point)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: title,
            dismissLabel: L10n.Common.cancel,
            dismissPlacement: .cancellationAction,
            onDismiss: onCancel
        )
    }

    private func pointRow(_ point: OutfitActionPolicy.AttachmentPointOption) -> some View {
        let isCurrentPoint = currentPointId == point.id
        let isEnabled = isDestinationEnabled(point.id)
        return Button {
            onSelectPoint(point.id)
        } label: {
            HStack(spacing: 8) {
                Text(point.label)
                    .linkpointFont(.body, weight: isCurrentPoint ? .semibold : .regular)
                    .foregroundStyle(.primary)
                if isCurrentPoint {
                    Image(systemName: "checkmark")
                        .linkpointFont(.caption, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Spacer()
                if let encoded = picker.encoded(pointId: point.id) {
                    Text(
                        picker.addMode
                            ? L10n.Shell.InventoryExt.addAction.key
                            : L10n.Shell.InventoryExt.replaceAction.key
                    )
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    .accessibilityValue("\(encoded)")
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.linkpointFocusableRectangle)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1.0 : 0.45)
        .accessibilityAddTraits(isCurrentPoint ? .isSelected : [])
        .accessibilityIdentifier("\(accessibilityPrefix)_point_\(point.id)")
    }
}
