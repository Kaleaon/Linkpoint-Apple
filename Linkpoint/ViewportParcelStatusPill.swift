// ViewportParcelStatusPill.swift — Compact 3D viewport HUD parcel status pill
// displaying live parcel identity, optional provenanced maturity tag, active
// restriction badges with explanatory popovers, and a Copy SLURL action.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

struct ViewportParcelStatusPill: View {
    let presentation: ParcelStatusBarPresentation
    var onOpenParcelInfo: () -> Void
    var onCopySlurl: (String) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @State private var selectedRestriction: ParcelRestrictionBadge?
    @State private var copiedConfirmationActive = false
    @State private var copiedResetTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 6) {
            parcelIdentityButton

            if !presentation.restrictions.isEmpty {
                restrictionsStrip
            }

            if presentation.canCopySlurl, !presentation.isLocationHidden {
                copySlurlControl
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
        .frame(minHeight: CGFloat(ParcelStatusBarPolicy.minTouchTargetPt))
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(theme.scheme.outlineVariant.color, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(ParcelStatusBarPolicy.viewportPillIdentifier)
        .onDisappear {
            copiedResetTask?.cancel()
            copiedResetTask = nil
        }
    }

    private var parcelIdentityButton: some View {
        Button {
            guard presentation.canOpenParcelInfo, !presentation.isLocationHidden else { return }
            onOpenParcelInfo()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: presentation.isLocationHidden ? "lock.shield" : "mappin.and.ellipse")
                    .linkpointFont(.caption, weight: .semibold)
                    .foregroundStyle(
                        presentation.isLocationHidden
                            ? theme.statusColor(.warning)
                            : theme.scheme.primary.color
                    )
                    .accessibilityHidden(true)

                Text(presentation.primaryLocationText)
                    .linkpointFont(.caption, weight: .semibold)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let maturity = presentation.regionMaturity, !presentation.isLocationHidden {
                    Text(maturity)
                        .linkpointFont(.caption2, weight: .bold)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(
                            theme.scheme.surfaceVariant.color,
                            in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall, style: .continuous)
                        )
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 4)
            .frame(minHeight: CGFloat(ParcelStatusBarPolicy.minTouchTargetPt))
            .contentShape(Rectangle())
        }
        .buttonStyle(.linkpointFocusableCapsule)
        .disabled(!presentation.canOpenParcelInfo || presentation.isLocationHidden)
        .accessibilityLabel(presentation.accessibilitySummary)
        .accessibilityHint(
            presentation.isLocationHidden
                ? L10n.Parcel.statusBarLocationHiddenHint.localized(in: locale)
                : L10n.Parcel.statusBarOpenInfoHint.localized(in: locale)
        )
        .accessibilityIdentifier(ParcelStatusBarPolicy.openParcelButtonIdentifier)
    }

    private var restrictionsStrip: some View {
        HStack(spacing: 4) {
            ForEach(presentation.restrictions) { badge in
                Button {
                    selectedRestriction = badge
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: badge.systemImage)
                            .linkpointFont(.caption2, weight: .semibold)
                            .foregroundStyle(theme.statusColor(badge.statusRole))
                        if differentiateWithoutColor {
                            Text(badge.shortLabel)
                                .linkpointFont(.caption2, weight: .semibold)
                                .foregroundStyle(theme.scheme.onSurface.color)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, differentiateWithoutColor ? 6 : 4)
                    .frame(
                        minWidth: CGFloat(ParcelStatusBarPolicy.minTouchTargetPt),
                        minHeight: CGFloat(ParcelStatusBarPolicy.minTouchTargetPt)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.linkpointFocusableCapsule)
                .accessibilityLabel(badge.accessibilityLabel)
                .accessibilityIdentifier(
                    ParcelStatusBarPolicy.restrictionBadgeIdentifier(badge.kind)
                )
                .popover(
                    isPresented: Binding(
                        get: { selectedRestriction?.id == badge.id },
                        set: { isPresented in
                            if !isPresented, selectedRestriction?.id == badge.id {
                                selectedRestriction = nil
                            }
                        }
                    )
                ) {
                    ParcelRestrictionPopoverContent(
                        focusedBadge: badge,
                        allBadges: presentation.restrictions
                    )
                }
            }
        }
    }

    private var copySlurlControl: some View {
        Menu {
            if let schemeSlurl = presentation.schemeSlurl {
                Button {
                    triggerCopy(schemeSlurl)
                } label: {
                    Label(L10n.Parcel.statusBarCopySlurl.key, systemImage: "doc.on.doc")
                }
            }
            if let httpsMapSlurl = presentation.httpsMapSlurl {
                Button {
                    triggerCopy(httpsMapSlurl)
                } label: {
                    Label(L10n.Parcel.statusBarCopyWebSlurl.key, systemImage: "safari")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: copiedConfirmationActive ? "checkmark" : "link")
                    .linkpointFont(.caption, weight: .semibold)
                    .foregroundStyle(
                        copiedConfirmationActive
                            ? theme.statusColor(.positive)
                            : theme.scheme.primary.color
                    )
                if copiedConfirmationActive || differentiateWithoutColor {
                    Text(
                        copiedConfirmationActive
                            ? L10n.Parcel.statusBarSlurlCopied.localized(in: locale)
                            : L10n.Parcel.statusBarCopySlurl.localized(in: locale)
                    )
                    .linkpointFont(.caption2, weight: .semibold)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .lineLimit(1)
                }
            }
            .padding(.horizontal, 6)
            .frame(
                minWidth: CGFloat(ParcelStatusBarPolicy.minTouchTargetPt),
                minHeight: CGFloat(ParcelStatusBarPolicy.minTouchTargetPt)
            )
            .contentShape(Rectangle())
        } primaryAction: {
            if let primary = presentation.primaryCopySlurl {
                triggerCopy(primary)
            }
        }
        .accessibilityLabel(
            copiedConfirmationActive
                ? L10n.Parcel.statusBarSlurlCopied.localized(in: locale)
                : L10n.Parcel.statusBarCopySlurlA11y.localized(in: locale)
        )
        .accessibilityIdentifier(ParcelStatusBarPolicy.copySlurlButtonIdentifier)
    }

    private func triggerCopy(_ slurl: String) {
        guard !presentation.isLocationHidden else { return }
        onCopySlurl(slurl)
        copiedConfirmationActive = true
        #if canImport(UIKit)
            let announcement = L10n.Parcel.statusBarSlurlCopiedAnnouncement.localized(in: locale)
            UIAccessibility.post(notification: .announcement, argument: announcement)
        #endif
        copiedResetTask?.cancel()
        copiedResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled {
                copiedConfirmationActive = false
            }
        }
    }
}

/// Shared popover content explaining active parcel restrictions for both HUD
/// and Desktop Mode.
struct ParcelRestrictionPopoverContent: View {
    let focusedBadge: ParcelRestrictionBadge
    let allBadges: [ParcelRestrictionBadge]

    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.Parcel.statusBarRestrictionsTitle.key)
                .linkpointFont(.subheadline, weight: .semibold)
                .foregroundStyle(theme.scheme.onSurface.color)

            ForEach(orderedBadges) { badge in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: badge.systemImage)
                        .linkpointFont(.subheadline, weight: .semibold)
                        .foregroundStyle(theme.statusColor(badge.statusRole))
                        .frame(width: 20, alignment: .center)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(badge.shortLabel)
                            .linkpointFont(.caption, weight: .semibold)
                            .foregroundStyle(theme.scheme.onSurface.color)
                        Text(badge.explanation)
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(14)
        .frame(minWidth: 220, maxWidth: 300, alignment: .leading)
        .presentationCompactAdaptation(.popover)
    }

    private var orderedBadges: [ParcelRestrictionBadge] {
        var result: [ParcelRestrictionBadge] = [focusedBadge]
        for badge in allBadges where badge.id != focusedBadge.id {
            result.append(badge)
        }
        return result
    }
}
