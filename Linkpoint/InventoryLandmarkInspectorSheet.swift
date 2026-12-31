// InventoryLandmarkInspectorSheet.swift — Reusable native SwiftUI About Landmark
// inspector sheet and CoreImage QR code share sheet for iOS, macOS, and visionOS.

import SwiftUI
#if canImport(CoreImage)
    import CoreImage
    import CoreImage.CIFilterBuiltins
#endif
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// Identifiable payload presented in `LandmarkQRCodeShareSheet`.
struct LandmarkQRSharePayload: Identifiable, Equatable, Hashable {
    var id: String { "\(title)|\(slurl)" }
    let title: String
    let slurl: String
}

/// Native QR code share sheet backed by `CoreImage` (`CIQRCodeGenerator`) with
/// `#if canImport(UIKit)` and `#if canImport(AppKit)` image rendering guards.
struct LandmarkQRCodeShareSheet: View {
    let payload: LandmarkQRSharePayload
    var onDismiss: () -> Void = {}

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    @State private var copiedSlurl = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(payload.title)
                    .linkpointFont(.headline, weight: .semibold)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("landmark_qr_title")

                qrCodePreview

                Text(payload.slurl)
                    .linkpointMonospacedFont(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("landmark_qr_slurl")

                Text(L10n.Shell.Places.shareQrHint.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button {
                    PlatformBridge.copyToClipboard(payload.slurl)
                    copiedSlurl = true
                } label: {
                    Label(
                        copiedSlurl
                            ? L10n.Shell.Places.slurlCopied.key
                            : L10n.Shell.Places.copySlurl.key,
                        systemImage: copiedSlurl ? "checkmark" : "doc.on.doc"
                    )
                    .linkpointFont(.subheadline, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(
                    copiedSlurl
                        ? L10n.Shell.Places.slurlCopied.key
                        : L10n.Shell.Places.copySlurl.key
                )
                .accessibilityIdentifier("landmark_qr_copy_slurl")
            }
            .padding()
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Places.shareQrTitle.localized(in: locale),
            dismissLabel: L10n.Shell.Common.done,
            dismissPlacement: .confirmationAction,
            onDismiss: onDismiss
        )
        .accessibilityIdentifier("landmark_qr_share_sheet")
    }

    @ViewBuilder
    private var qrCodePreview: some View {
        #if canImport(CoreImage) && canImport(UIKit)
            if let uiImage = Self.makeUIKitQRImage(from: payload.slurl) {
                Image(uiImage: uiImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 220, height: 220)
                    .padding(14)
                    .background(
                        // linkpoint-theme-opt-out: QR code scanner quiet zone requires white background
                        Color.white,
                        in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                    )
                    .accessibilityLabel(L10n.Shell.Places.shareQrTitle.key)
                    .accessibilityIdentifier("landmark_qr_image")
            } else {
                qrUnavailableView
            }
        #elseif canImport(CoreImage) && canImport(AppKit)
            if let nsImage = Self.makeAppKitQRImage(from: payload.slurl) {
                Image(nsImage: nsImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 220, height: 220)
                    .padding(14)
                    .background(
                        // linkpoint-theme-opt-out: QR code scanner quiet zone requires white background
                        Color.white,
                        in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                    )
                    .accessibilityLabel(L10n.Shell.Places.shareQrTitle.key)
                    .accessibilityIdentifier("landmark_qr_image")
            } else {
                qrUnavailableView
            }
        #else
            qrUnavailableView
        #endif
    }

    private var qrUnavailableView: some View {
        Text(L10n.Shell.Places.shareQrUnavailable.key)
            .linkpointFont(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding()
            .accessibilityIdentifier("landmark_qr_unavailable")
    }

    #if canImport(CoreImage)
        private static func makeCGQRImage(from text: String) -> CGImage? {
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(text.utf8)
            filter.correctionLevel = "M"
            guard let outputImage = filter.outputImage else { return nil }
            let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
            let context = CIContext()
            return context.createCGImage(scaled, from: scaled.extent)
        }
    #endif

    #if canImport(CoreImage) && canImport(UIKit)
        private static func makeUIKitQRImage(from text: String) -> UIImage? {
            guard let cgImage = makeCGQRImage(from: text) else { return nil }
            return UIImage(cgImage: cgImage)
        }
    #endif

    #if canImport(CoreImage) && canImport(AppKit)
        private static func makeAppKitQRImage(from text: String) -> NSImage? {
            guard let cgImage = makeCGQRImage(from: text) else { return nil }
            return NSImage(cgImage: cgImage, size: NSSize(width: 220, height: 220))
        }
    #endif
}

/// Shared About Landmark inspector sheet opened from Inventory primary taps,
/// embedded notecard landmarks, the Inventory action sheet, and Places rows.
struct InventoryLandmarkInspectorSheet: View {
    let landmark: InventoryItemInfo
    var onDismiss: () -> Void
    var onNotice: (String) -> Void = { _ in }

    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(ShellCommandRouter.self) private var shellCommandRouter
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    @State private var resolvedInfo: ResolvedLandmarkDestinationInfo?
    @State private var isResolving = false
    @State private var copiedSlurl = false
    @State private var qrPayload: LandmarkQRSharePayload?
    @State private var inlineFeedback: String?

    private var snapshot: InventorySnapshot {
        commerceInventoryStore.inventorySnapshot
    }

    private var resolvedItem: InventoryItemInfo {
        snapshot.resolveLinkedItem(landmark)
    }

    private var effectiveAssetId: UUID? {
        resolvedItem.assetId ?? landmark.assetId
    }

    private var favoritesStore: LandmarkFavoritesStore {
        commerceInventoryStore.landmarkFavoritesStore
    }

    private var canToggleFavorite: Bool {
        LandmarkOrganizationPolicy.canToggleLandmarkFavorite(landmark, in: snapshot)
    }

    private var isPinned: Bool {
        favoritesStore.isPinned(landmark.id.uuidString)
            || favoritesStore.isPinned(resolvedItem.id.uuidString)
    }

    private var activeGridHost: String? {
        let customUrl = lifecycleStore.lastCustomGridUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !customUrl.isEmpty,
              let host = URL(string: customUrl)?.host,
              !host.isEmpty
        else {
            return nil
        }
        return host
    }

    private var cachedOrHintNow: ResolvedLandmarkDestinationInfo? {
        LandmarkOrganizationPolicy.resolveCachedOrHintDestination(
            item: landmark,
            snapshot: snapshot,
            cachedDestinations: commerceInventoryStore.cachedLandmarkDestinations,
            gridHost: activeGridHost
        )
    }

    private var effectiveResolved: ResolvedLandmarkDestinationInfo? {
        resolvedInfo ?? cachedOrHintNow
    }

    private var unknownPlaceholder: String { "—" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerSection
                destinationSummaryCard
                statusNoticeSection
                primaryTeleportButton
                secondaryActionButtons
            }
            .padding()
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Places.aboutLandmark.localized(in: locale),
            dismissLabel: L10n.Shell.Common.done,
            dismissPlacement: .confirmationAction,
            onDismiss: onDismiss
        )
        .accessibilityIdentifier("inventory_landmark_inspector_sheet")
        .task(id: landmark.id) {
            await resolveDestinationIfNeeded()
        }
        .sheet(item: $qrPayload) { payload in
            LandmarkQRCodeShareSheet(payload: payload) {
                qrPayload = nil
            }
            .linkpointScreenSurface()
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "mappin.and.ellipse")
                    .linkpointFont(.title3, weight: .semibold)
                    .foregroundStyle(theme.scheme.primary.color)
                    .accessibilityHidden(true)

                Text(landmark.name)
                    .linkpointFont(.headline, weight: .semibold)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("inventory_landmark_inspector_name")
            }

            let trimmedDescription = landmark.description.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedDescription.isEmpty {
                Text(trimmedDescription)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 30)
                    .accessibilityIdentifier("inventory_landmark_inspector_description")
            }
        }
    }

    private var destinationSummaryCard: some View {
        VStack(spacing: 0) {
            if isResolving {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                        .linkpointLoadingStatus(L10n.Shell.Places.landmarkResolving.localized(in: locale))
                    Text(L10n.Shell.Places.landmarkResolving.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .accessibilityIdentifier("inventory_landmark_inspector_loading")

                Divider()
            }

            summaryRow(
                label: L10n.Shell.Places.regionLabel.key,
                value: effectiveResolved?.destination.region ?? unknownPlaceholder,
                identifier: "inventory_landmark_inspector_region"
            )
            Divider()
            summaryRow(
                label: L10n.Shell.Places.landmarkCoordinatesLabel.key,
                value: effectiveResolved.map {
                    "\($0.destination.x), \($0.destination.y), \($0.destination.z)"
                } ?? unknownPlaceholder,
                identifier: "inventory_landmark_inspector_coordinates",
                monospaced: true
            )
            Divider()
            summaryRow(
                label: L10n.Shell.Places.landmarkSlurlLabel.key,
                value: effectiveResolved?.slurl ?? unknownPlaceholder,
                identifier: "inventory_landmark_inspector_slurl",
                secondaryStyle: true
            )
        }
        .background(
            theme.scheme.surfaceVariant.color.opacity(0.45),
            in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
        )
    }

    private func summaryRow(
        label: LocalizedStringKey,
        value: String,
        identifier: String,
        monospaced: Bool = false,
        secondaryStyle: Bool = false
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .linkpointFont(.subheadline, weight: .semibold)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Group {
                if monospaced {
                    Text(value)
                        .linkpointMonospacedFont(.subheadline)
                } else if secondaryStyle {
                    Text(value)
                        .linkpointFont(.caption)
                } else {
                    Text(value)
                        .linkpointFont(.subheadline)
                }
            }
            .foregroundStyle(secondaryStyle ? .secondary : theme.scheme.onSurface.color)
            .lineLimit(1)
            .truncationMode(.middle)
            .multilineTextAlignment(.trailing)
            .accessibilityIdentifier(identifier)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var statusNoticeSection: some View {
        if effectiveAssetId == nil && effectiveResolved == nil {
            Text(L10n.Shell.Inventory.thisLandmarkHasNoDestination.key)
                .linkpointFont(.caption)
                .foregroundStyle(theme.scheme.error.color)
                .accessibilityIdentifier("inventory_landmark_inspector_no_asset")
        } else if !isResolving && effectiveResolved == nil {
            Text(L10n.Shell.Places.landmarkUnresolved.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("inventory_landmark_inspector_unresolved")
        }

        if let inlineFeedback {
            Text(inlineFeedback)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("inventory_landmark_inspector_feedback")
        }
    }

    private var primaryTeleportButton: some View {
        Button {
            teleportToLandmark()
        } label: {
            Label(L10n.Screen.teleport.key, systemImage: "paperplane.fill")
                .linkpointFont(.subheadline, weight: .semibold)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .disabled(effectiveAssetId == nil && effectiveResolved == nil)
        .accessibilityLabel(
            L10n.Shell.Places.teleportToNameA11y.formatted(
                in: locale,
                values: ["name": landmark.name]
            )
        )
        .accessibilityIdentifier("inventory_landmark_inspector_teleport")
    }

    private var secondaryActionButtons: some View {
        VStack(spacing: 8) {
            Button {
                showOnMap()
            } label: {
                Label(L10n.Shell.Places.showOnMap.key, systemImage: "map")
                    .linkpointFont(.subheadline, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(effectiveResolved == nil)
            .accessibilityLabel(L10n.Shell.Places.showOnMap.key)
            .accessibilityIdentifier("inventory_landmark_inspector_show_on_map")

            Button {
                copySlurl()
            } label: {
                Label(
                    copiedSlurl
                        ? L10n.Shell.Places.slurlCopied.key
                        : L10n.Shell.Places.copySlurl.key,
                    systemImage: copiedSlurl ? "checkmark" : "doc.on.doc"
                )
                .linkpointFont(.subheadline, weight: .semibold)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(effectiveResolved == nil)
            .accessibilityLabel(
                copiedSlurl
                    ? L10n.Shell.Places.slurlCopied.key
                    : L10n.Shell.Places.copySlurl.key
            )
            .accessibilityIdentifier("inventory_landmark_inspector_copy_slurl")

            Button {
                guard let resolved = effectiveResolved else { return }
                qrPayload = LandmarkQRSharePayload(title: landmark.name, slurl: resolved.slurl)
            } label: {
                Label(L10n.Shell.Places.shareQr.key, systemImage: "qrcode")
                    .linkpointFont(.subheadline, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(effectiveResolved == nil)
            .accessibilityLabel(L10n.Shell.Places.shareQr.key)
            .accessibilityIdentifier("inventory_landmark_inspector_share_qr")

            if canToggleFavorite {
                Button {
                    toggleFavorite()
                } label: {
                    Label(
                        isPinned
                            ? L10n.Shell.Places.unpinFromFavorites.key
                            : L10n.Shell.Places.pinToFavorites.key,
                        systemImage: isPinned ? "star.fill" : "star"
                    )
                    .linkpointFont(.subheadline, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(
                    isPinned
                        ? L10n.Shell.Places.unpinFromFavorites.key
                        : L10n.Shell.Places.pinToFavorites.key
                )
                .accessibilityIdentifier("inventory_landmark_inspector_favorite")
            }
        }
    }

    // MARK: - Actions & Resolution

    private func teleportToLandmark() {
        onDismiss()
        if effectiveAssetId != nil {
            navigation.teleportToLandmark(id: landmark.id.uuidString, name: landmark.name)
        } else if let dest = effectiveResolved?.destination {
            navigation.teleport(to: .namedRegion(
                regionName: dest.region,
                x: Float(dest.x),
                y: Float(dest.y),
                z: Float(dest.z),
                gridHost: dest.gridHost
            ))
        }
    }

    private func showOnMap() {
        guard let resolved = effectiveResolved else { return }
        let focused = navigation.focusWorldMap(
            destination: resolved.destination,
            label: landmark.name,
            regionHandle: resolved.regionHandle
        )
        if focused {
            onDismiss()
            shellCommandRouter.send(.openWorldMap)
        } else {
            let message = L10n.Shell.Places.showOnMapUnavailable.localized(in: locale)
            inlineFeedback = message
            onNotice(message)
        }
    }

    private func copySlurl() {
        guard let slurl = effectiveResolved?.slurl else { return }
        PlatformBridge.copyToClipboard(slurl)
        copiedSlurl = true
        let message = L10n.Shell.Places.slurlCopiedFeedback.localized(in: locale)
        inlineFeedback = message
        onNotice(message)
    }

    private func toggleFavorite() {
        let wasPinned = isPinned
        let targetId = landmark.id.uuidString
        if wasPinned {
            favoritesStore.unpin(targetId)
            favoritesStore.unpin(resolvedItem.id.uuidString)
            let message = L10n.Shell.Places.unpinnedFavoriteFeedback.formatted(
                in: locale,
                values: ["name": landmark.name]
            )
            inlineFeedback = message
            onNotice(message)
        } else {
            favoritesStore.pin(targetId)
            let message = L10n.Shell.Places.pinnedFavoriteFeedback.formatted(
                in: locale,
                values: ["name": landmark.name]
            )
            inlineFeedback = message
            onNotice(message)
        }
    }

    private func resolveDestinationIfNeeded() async {
        if let cached = cachedOrHintNow {
            resolvedInfo = cached
            isResolving = false
            return
        }
        guard let assetId = effectiveAssetId else {
            isResolving = false
            return
        }
        isResolving = true
        defer { isResolving = false }

        guard let parsed = await commerceInventoryStore.fetchLandmarkAsset(assetId: assetId) else {
            return
        }
        let regionName: String? = {
            if let gx = parsed.gridX, let gy = parsed.gridY,
               let block = navigation.mapBlocks["\(gx),\(gy)"],
               !block.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return block.name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let currentRegion = currentConnectedRegionName,
               let gx = parsed.gridX, let gy = parsed.gridY {
                let key = "\(gx),\(gy)"
                if navigation.mapBlocks[key] != nil {
                    return currentRegion
                }
            }
            if let gx = parsed.gridX, let gy = parsed.gridY {
                return "Region \(gx), \(gy)"
            }
            return nil
        }()

        guard let regionName, !regionName.isEmpty else { return }
        let destination = SlurlDestination(
            region: regionName,
            x: Int(parsed.localX),
            y: Int(parsed.localY),
            z: Int(parsed.localZ),
            gridHost: activeGridHost
        )
        commerceInventoryStore.recordResolvedLandmarkDestination(
            itemId: landmark.id,
            label: landmark.name,
            destination: destination
        )
        resolvedInfo = ResolvedLandmarkDestinationInfo(
            destination: destination,
            slurl: LandmarkOrganizationPolicy.formatSlurl(for: destination),
            regionHandle: parsed.regionHandle
        )
    }

    private var currentConnectedRegionName: String? {
        switch lifecycleStore.state {
        case .connected(let session):
            return session.regionName
        case .disconnected(let disconnected):
            return disconnected.session.regionName
        default:
            return nil
        }
    }
}
