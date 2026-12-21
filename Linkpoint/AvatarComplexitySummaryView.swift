// AvatarComplexitySummaryView.swift — Shared SwiftUI self Avatar Rendering Cost (ARC)
// summary card and metrics component used by OutfitsView and AvatarHealthSheetView.
// Pure SwiftUI (no UIKit dependency), included in LinkpointCore and registered in project.pbxproj.

import Foundation
import SwiftUI

/// Locale-aware integer formatter for ARC scores, ceilings, and triangle estimates.
enum AvatarComplexityNumberFormatter {
    static func format(_ value: Int, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = locale
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

/// WCAG 2.2 AA contrast-safe color tokens for the self ARC pill badge and ceiling overrun marker.
struct AvatarComplexityColors {
    let badgeAccent: Color
    let badgeContainerColor: Color
    let badgeBorderColor: Color
    let badgeTextColor: Color
    let ceilingMarkerColor: Color

    private static let badgeTintAlpha: Double = 0.15

    static func resolve(
        scheme: LinkpointColorScheme,
        isAboveLimit: Bool,
        containerSurface: LinkpointRGB? = nil
    ) -> AvatarComplexityColors {
        let surface = containerSurface ?? scheme.surfaceContainer
        let accent = isAboveLimit ? scheme.secondary : scheme.primary
        let preferredOnAccent = isAboveLimit ? scheme.onSecondary : scheme.onPrimary
        let effectiveBadgeBg = ColorContrast.blend(surface, accent, fraction: badgeTintAlpha)
        let textRgb = ColorContrast.ensureMinContrast(
            fg: accent,
            bg: effectiveBadgeBg,
            minRatio: ColorContrast.wcagAAText
        )
        let borderRgb = ColorContrast.ensureMinContrastAgainstBoth(
            accent,
            bg1: surface,
            bg2: effectiveBadgeBg,
            minRatio: ColorContrast.wcagAAChrome
        )
        let markerRgb = ColorContrast.bestOnColor(
            container: accent,
            preferred: preferredOnAccent,
            alternate: scheme.surface,
            minRatio: ColorContrast.wcagAAChrome
        )
        return AvatarComplexityColors(
            badgeAccent: accent.color,
            badgeContainerColor: accent.color.opacity(badgeTintAlpha),
            badgeBorderColor: borderRgb.color,
            badgeTextColor: textRgb.color,
            ceilingMarkerColor: markerRgb.color
        )
    }
}

/// Self Avatar Rendering Cost (ARC) summary card with unavailable fallback state.
struct AvatarComplexitySummaryCard: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let report: AvatarComplexityReport?
    let maxAvatarComplexity: Int
    var cardIdentifier: String = "outfits_self_arc_card"
    var unavailableIdentifier: String = "outfits_self_arc_unavailable"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let report {
                AvatarComplexityMetricsContent(
                    report: report,
                    maxAvatarComplexity: maxAvatarComplexity,
                    containerSurface: theme.scheme.surfaceContainer
                )
            } else {
                Text(L10n.Shell.Outfits.arcUnavailable.localized(in: locale))
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .accessibilityIdentifier(unavailableIdentifier)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(theme.scheme.surfaceContainer.color)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(theme.scheme.outlineVariant.color.opacity(0.5), lineWidth: 1)
        )
        .accessibilityIdentifier(cardIdentifier)
    }
}

/// Core self ARC metrics block: tabular score, limit pill badge, ceiling/triangle subtitle,
/// and horizontal ceiling progress bar with overrun marker when above limit.
struct AvatarComplexityMetricsContent: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let report: AvatarComplexityReport
    let maxAvatarComplexity: Int
    var containerSurface: LinkpointRGB?

    var body: some View {
        let hasLimit = maxAvatarComplexity > 0
        let isAboveLimit = hasLimit && report.score > maxAvatarComplexity
        let formattedScore = AvatarComplexityNumberFormatter.format(report.score, locale: locale)
        let formattedTris = AvatarComplexityNumberFormatter.format(report.triangleEstimate, locale: locale)
        let formattedLimit = hasLimit
            ? AvatarComplexityNumberFormatter.format(maxAvatarComplexity, locale: locale)
            : nil

        let badgeLabel: String = {
            guard let formattedLimit else {
                return L10n.Shell.Outfits.arcUnlimited.localized(in: locale)
            }
            if isAboveLimit {
                return L10n.Shell.Outfits.arcAboveLimit.formatted(
                    in: locale,
                    values: ["limit": formattedLimit]
                )
            }
            return L10n.Shell.Outfits.arcWithinLimit.formatted(
                in: locale,
                values: ["limit": formattedLimit]
            )
        }()

        let subtitle: String = {
            guard let formattedLimit else {
                return L10n.Shell.Outfits.arcTrisOnly.formatted(
                    in: locale,
                    values: ["tris": formattedTris]
                )
            }
            if isAboveLimit {
                let overText = AvatarComplexityNumberFormatter.format(
                    report.score - maxAvatarComplexity,
                    locale: locale
                )
                return L10n.Shell.Outfits.arcOverCeilingTris.formatted(
                    in: locale,
                    values: ["over": overText, "tris": formattedTris]
                )
            }
            return L10n.Shell.Outfits.arcCeilingTris.formatted(
                in: locale,
                values: ["limit": formattedLimit, "tris": formattedTris]
            )
        }()

        let colors = AvatarComplexityColors.resolve(
            scheme: theme.scheme,
            isAboveLimit: isAboveLimit,
            containerSurface: containerSurface
        )

        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) {
                    scoreLabel(formattedScore: formattedScore)
                    limitPill(label: badgeLabel, colors: colors)
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 4) {
                    scoreLabel(formattedScore: formattedScore)
                    limitPill(label: badgeLabel, colors: colors)
                }
            }

            Text(subtitle)
                .linkpointFont(.caption)
                .monospacedDigit()
                .foregroundStyle(theme.scheme.onSurfaceVariant.color)

            if hasLimit {
                let scaleMax: Double = isAboveLimit
                    ? max(Double(report.score) * 1.14, Double(maxAvatarComplexity) * 1.15)
                    : Double(maxAvatarComplexity)
                let fillFraction = min(max(Double(report.score) / max(scaleMax, 1.0), 0.0), 1.0)
                let ceilingFraction: Double? = isAboveLimit
                    ? min(max(Double(maxAvatarComplexity) / max(scaleMax, 1.0), 0.05), 0.95)
                    : nil

                GeometryReader { proxy in
                    let totalWidth = max(proxy.size.width, 1)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(theme.scheme.surfaceContainerHighest.color)
                        Capsule()
                            .fill(colors.badgeAccent)
                            .frame(width: totalWidth * fillFraction)
                        if let ceilingFraction {
                            Rectangle()
                                .fill(colors.ceilingMarkerColor)
                                .frame(width: 2)
                                .offset(x: totalWidth * ceilingFraction)
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 8)
                .accessibilityHidden(true)
            }
        }
    }

    private func scoreLabel(formattedScore: String) -> some View {
        Text(
            L10n.Shell.Outfits.arcScore.formatted(
                in: locale,
                values: ["score": formattedScore]
            )
        )
        .linkpointFont(.title3, weight: .bold)
        .monospacedDigit()
        .foregroundStyle(theme.scheme.onSurface.color)
    }

    private func limitPill(label: String, colors: AvatarComplexityColors) -> some View {
        Text(label)
            .linkpointFont(.caption2, weight: .semibold)
            .foregroundStyle(colors.badgeTextColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(colors.badgeContainerColor)
            )
            .overlay(
                Capsule()
                    .stroke(colors.badgeBorderColor, lineWidth: 1)
            )
    }
}
