// BeaconsPanelView.swift — Dedicated Firestorm-parity six-category Beacons panel.

#if !SWIFT_PACKAGE && canImport(SwiftUI)

    import SwiftUI

    /// Floating tool panel for configuring the six Firestorm-parity beacon categories,
    /// beacon beam lines, object highlight boxes, and beam width (1–16).
    struct BeaconsPanelView: View {
        @Environment(\.locale) private var locale
        @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

        var onClose: () -> Void = {}

        var body: some View {
            ThemedToolPanel(
                title: L10n.Shell.Beacons.title.localized(in: locale),
                subtitle: L10n.Shell.Beacons.subtitle.localized(in: locale),
                onClose: onClose
            ) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L10n.Shell.Beacons.categoriesHeader.key)
                            .linkpointFont(.caption, weight: .semibold)
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)

                        ForEach(BeaconCategory.allCases, id: \.self) { category in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(categorySwatchColor(for: category))
                                    .frame(width: 10, height: 10)
                                    .accessibilityHidden(true)

                                AccessibleSwitchRow(
                                    title: categoryLabel(for: category),
                                    isOn: Binding(
                                        get: { renderingSettingsStore.beaconSettings.isEnabled(category) },
                                        set: { renderingSettingsStore.setBeaconCategory(category, enabled: $0) }
                                    ),
                                    accessibilityIdentifier: "beacon_category_\(category.rawValue)_toggle"
                                )
                            }
                        }

                        Divider()

                        Text(L10n.Shell.Beacons.displayHeader.key)
                            .linkpointFont(.caption, weight: .semibold)
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)

                        AccessibleSwitchRow(
                            title: L10n.Shell.Beacons.showBeaconLines.localized(in: locale),
                            isOn: Binding(
                                get: { renderingSettingsStore.beaconSettings.showBeaconLines },
                                set: { renderingSettingsStore.setBeaconShowLines($0) }
                            ),
                            accessibilityIdentifier: "beacon_show_lines_toggle"
                        )

                        AccessibleSwitchRow(
                            title: L10n.Shell.Beacons.showHighlights.localized(in: locale),
                            isOn: Binding(
                                get: { renderingSettingsStore.beaconSettings.showHighlights },
                                set: { renderingSettingsStore.setBeaconShowHighlights($0) }
                            ),
                            accessibilityIdentifier: "beacon_show_highlights_toggle"
                        )

                        AccessibleLabeledSlider(
                            label: L10n.Shell.Beacons.beamWidth.localized(in: locale),
                            value: Binding<Double>(
                                get: { Double(renderingSettingsStore.beaconSettings.lineWidth) },
                                set: { renderingSettingsStore.setBeaconLineWidth(Int($0.rounded())) }
                            ),
                            range: Double(BeaconOverlaySettings.minLineWidth) ... Double(BeaconOverlaySettings.maxLineWidth),
                            step: 1,
                            unit: .integer,
                            accessibilityIdentifier: "beacon_line_width_slider"
                        )

                        if renderingSettingsStore.hasActiveBeacon {
                            Button(role: .destructive) {
                                renderingSettingsStore.clearAllBeacons()
                            } label: {
                                Label(
                                    L10n.Shell.Beacons.clearAllBeacons.localized(in: locale),
                                    systemImage: "xmark.circle.fill"
                                )
                                .linkpointFont(.callout, weight: .semibold)
                                .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("beacon_clear_all_button")
                        }
                    }
                }
                .frame(maxHeight: 420)
            }
            .linkpointFont(.body)
            .accessibilityIdentifier("world_beacons_panel")
        }

        private func categorySwatchColor(for category: BeaconCategory) -> Color {
            let rgba = category.colorRGBA
            return Color(red: Double(rgba.x), green: Double(rgba.y), blue: Double(rgba.z))
        }

        private func categoryLabel(for category: BeaconCategory) -> String {
            switch category {
            case .physical:
                return L10n.Shell.Beacons.physicalObjects.localized(in: locale)
            case .scripted:
                return L10n.Shell.Beacons.scriptedObjects.localized(in: locale)
            case .touchOnly:
                return L10n.Shell.Beacons.touchOnlyObjects.localized(in: locale)
            case .sound:
                return L10n.Shell.Beacons.soundSources.localized(in: locale)
            case .particles:
                return L10n.Shell.Beacons.particleSources.localized(in: locale)
            case .media:
                return L10n.Shell.Beacons.mediaSources.localized(in: locale)
            }
        }
    }

#endif
