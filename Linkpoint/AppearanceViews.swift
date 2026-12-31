// Linkpoint for iOS — Theme & Layout picker (mirror cycle 35,
// collapsible preset groups in mirror cycle 115).
//
// The SwiftUI mirror of Android's AppearancePicker.kt: a
// Layout Pack + Colour Pack switcher, accessible from the Login
// screen and the ConnectedView button list so users can test any
// of the 12 layout packs × 51 colour packs live in place. Layout
// packs (12) in a two-column tile grid; colour packs (51,
// filterable by family) in collapsible preset groups — every
// group starts minimized (cycle 115), with an Expand all /
// Minimize all toggle, an always-visible active-preset summary
// card, and per-group header strips (label, tagline, preview
// swatches while minimized, "N presets" count, active-preset
// badge) over the palette rows.
//
// iOS parameters honoured (translation, never an Android copy):
// - Touch input, single-window phone/tablet form factor: a
//   SwiftUI sheet (NavigationStack + ScrollView), not a
//   ModalBottomSheet; the layout grid is a two-column LazyVGrid,
//   the family filter a horizontal chip scroll. Safe areas /
//   notch are the sheet's own.
// - The wireframe preview is SwiftUI rectangles (Capsule /
//   Rectangle), not a Canvas draw — the same schematic (where
//   navigation & chrome live for each pack) in native shapes.
// - A tap applies immediately and persists to the current
//   account's file (per-account persistence — see Theme.swift);
//   pre-login it persists to the remembered account or holds
//   pending for the next login, the Language sheet's pattern.
//   There is no Apply button: the theme is live the moment a
//   tile is tapped, the same as Android's bottom sheet.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. TODO(first-Xcode-build)
// pins: the sheet renders, tiles + rows tap to apply, the theme
// changes live under the sheet, the wireframe previews draw.

import SwiftUI

private enum AppearanceStudioTab: String, CaseIterable, Identifiable {
    case customize
    case palettes
    case layouts

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .customize: return "slider.horizontal.3"
        case .palettes: return "paintpalette"
        case .layouts: return "square.grid.2x2"
        }
    }

    var titleKey: L10nKey {
        switch self {
        case .customize: return L10n.Shell.Appearance.tabCustomize
        case .palettes: return L10n.Shell.Appearance.tabPalettes
        case .layouts: return L10n.Shell.Appearance.tabLayouts
        }
    }

    var accessibilityID: String {
        "appearance_tab_\(rawValue)"
    }
}

struct AppearanceView: View {
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    var embeddedInNavigationStack: Bool = false
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.linkpointTheme) private var theme
    @State private var activeTab: AppearanceStudioTab = .customize
    @State private var family: PaletteFamily = .all
    @State private var tabHapticCount = 0
    @State private var customThemeDraft = CustomThemeDraftState()
    @State private var showingUnsavedThemePrompt = false
    @State private var appearanceRevision = RevisionCounter()

    /// Which preset groups are expanded — empty at first, so all
    /// colour preset groups start minimized and clearly labelled,
    /// exactly as the trunk's `rememberSaveable {
    /// mutableStateOf(emptyList<String>()) }` (mirror cycle 115).
    /// Plain `@State`: the sheet re-opens minimized, the same
    /// scope the trunk's saved state has across a sheet
    /// re-creation — expansion is never persisted to the account
    /// file, only the selected palette is.
    @State private var expandedGroups: Set<PaletteFamily> = []
    @State private var expandAllHapticCount = 0

    /// The groups this sheet renders: all four in trunk order
    /// when the filter is All, the single selected family
    /// otherwise — the trunk `groupsToRender` rule.
    private var groupsToRender: [PaletteFamily] {
        family == .all ? PaletteFamily.presetGroupOrder : [family]
    }

    private var activePalette: PaletteDef {
        Palettes.byKey(renderingSettingsStore.appearancePaletteKey)
    }

    private var allVisibleExpanded: Bool {
        !groupsToRender.isEmpty
            && groupsToRender.allSatisfy { expandedGroups.contains($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
                .background(theme.scheme.outlineVariant.color)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LiveDesignPreviewCard(
                        layout: theme.layout,
                        palette: theme.palette,
                        crtEffectsEnabled: CrtEffectsPreference.shared.isEnabled
                    )
                    .id(appearanceRevision.value)
                    switch activeTab {
                    case .customize:
                        CustomThemeStudioView(draftState: $customThemeDraft)
                    case .palettes:
                        palettesTabContent
                    case .layouts:
                        layoutsTabContent
                    }
                }
                .padding()
            }
        }
        .background(theme.scheme.background.color)
        .linkpointSheetChrome(
            verbatimTitle: theme.header(L10n.Shell.Appearance.themeStudioTitle.localized(in: locale)),
            embeddedInNavigationStack: embeddedInNavigationStack,
            onDismiss: handleDismissRequest
        )
        .interactiveDismissDisabled(customThemeDraft.hasUnsavedEdits)
        .linkpointSheetCanDismiss(!customThemeDraft.hasUnsavedEdits)
        .confirmationDialog(
            L10n.Shell.Appearance.unsavedChangesTitle.key,
            isPresented: $showingUnsavedThemePrompt,
            titleVisibility: .visible
        ) {
            Button(L10n.Shell.Appearance.actionSave.key) {
                saveDraftAndDismiss()
            }
            .accessibilityIdentifier("appearance_unsaved_save_button")
            Button(L10n.Shell.Appearance.discardChanges.key, role: .destructive) {
                discardDraftAndDismiss()
            }
            .accessibilityIdentifier("appearance_unsaved_discard_button")
            Button(L10n.Shell.Ui.keepEditing.key, role: .cancel) {
                showingUnsavedThemePrompt = false
            }
            .accessibilityIdentifier("appearance_unsaved_keep_editing_button")
        } message: {
            Text(L10n.Shell.Appearance.unsavedChangesMessage.key)
        }
        .onAppear {
            customThemeDraft.syncFromStore(
                palette: activePalette,
                persistedCustomTheme: renderingSettingsStore.persistedCustomTheme,
                force: customThemeDraft.initializedPaletteKey == nil
            )
        }
        .onChange(of: renderingSettingsStore.appearancePaletteKey) { oldKey, newKey in
            appearanceRevision.bumpIfChanged(oldKey != newKey)
            customThemeDraft.syncFromStore(
                palette: activePalette,
                persistedCustomTheme: renderingSettingsStore.persistedCustomTheme,
                force: true
            )
        }
        .onChange(of: renderingSettingsStore.persistedCustomTheme) { previous, next in
            appearanceRevision.bumpIfChanged(previous != next)
            customThemeDraft.reconcilePersistedChange(next, palette: activePalette)
        }
        .onDisappear {
            renderingSettingsStore.clearCustomThemePreview()
        }
    }

    private func handleDismissRequest() {
        if customThemeDraft.hasUnsavedEdits {
            showingUnsavedThemePrompt = true
        } else {
            dismiss()
        }
    }

    private func saveDraftAndDismiss() {
        let toSave = CustomTheme(
            version: CustomThemeCodec.schemaVersion,
            active: true,
            name: CustomThemeCodec.normalizeThemeName(
                customThemeDraft.draftTheme.name,
                localizedDefaultName: L10n.Shell.Appearance
                    .themeNamePlaceholder.localized(in: locale)
            ),
            colors: customThemeDraft.draftTheme.colors
        )
        customThemeDraft.markSaved(toSave)
        renderingSettingsStore.saveCustomTheme(toSave)
        appearanceRevision.observeCompletion(appearanceRevision.value + 1)
        dismiss()
    }

    private func discardDraftAndDismiss() {
        customThemeDraft.discardUnsavedEdits()
        renderingSettingsStore.clearCustomThemePreview()
        dismiss()
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(AppearanceStudioTab.allCases) { tab in
                let selected = activeTab == tab
                let tabColor = selected
                    ? theme.scheme.primary.color
                    : theme.scheme.onSurfaceVariant.color
                Button {
                    if activeTab != tab {
                        tabHapticCount += 1
                        activeTab = tab
                    }
                } label: {
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: tab.iconName)
                                .linkpointFont(.subheadline)
                                .accessibilityHidden(true)
                            Text(tab.titleKey.key)
                                .linkpointFont(.subheadline)
                                .fontWeight(selected ? .semibold : .medium)
                                .lineLimit(1)
                        }
                        .foregroundStyle(tabColor)
                        .padding(.top, 10)
                        Rectangle()
                            .fill(selected ? theme.scheme.primary.color : Color.clear)
                            .frame(height: 2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                .accessibilityIdentifier(tab.accessibilityID)
            }
        }
        .padding(.horizontal, 12)
        .background(theme.scheme.surface.color)
        .gatedSensoryFeedback(.impact(weight: .light), trigger: tabHapticCount)
    }

    @ViewBuilder
    private var palettesTabContent: some View {
        FeaturedDesignCombosStrip(
            currentLayoutKey: renderingSettingsStore.appearanceLayoutKey,
            currentPaletteKey: renderingSettingsStore.appearancePaletteKey,
            onSelectCombo: { combo in
                renderingSettingsStore.setLayout(combo.layoutKey)
                renderingSettingsStore.setPalette(combo.paletteKey)
            }
        )
        Divider()
            .background(theme.scheme.outlineVariant.color)
        HStack(alignment: .center) {
            AccessibleSectionHeader(
                "Colour Presets (\(Palettes.all.count))",
                level: .h2,
                useThemeHeaderCasing: true,
                font: .headline,
                fontWeight: .semibold,
                foregroundColor: theme.scheme.primary.color
            )
            Spacer()
            Button(allVisibleExpanded ? "Minimize all" : "Expand all") {
                expandAllHapticCount += 1
                if allVisibleExpanded {
                    expandedGroups.subtract(groupsToRender)
                } else {
                    expandedGroups.formUnion(groupsToRender)
                }
            }
            .linkpointFont(.subheadline)
            .foregroundStyle(theme.scheme.primary.color)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("colour_presets_expand_all_toggle")
            .accessibilityHint(allVisibleExpanded
                ? "Collapses all visible colour preset groups"
                : "Expands all visible colour preset groups")
            .gatedSensoryFeedback(.impact(weight: .light), trigger: expandAllHapticCount)
        }
        ActivePresetSummaryCard(
            palette: theme.palette,
            group: activePalette.family
        )
        .accessibilityIdentifier("colour_presets_active_summary")
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(PaletteFamily.allCases, id: \.self) { fam in
                    AccessibleFilterChip(
                        label: fam.label,
                        isSelected: family == fam,
                        tint: theme.scheme.primary.color
                    ) {
                        family = fam
                    }
                    .accessibilityHint(L10n.Shell.Ui.filtersColourPresetsTo.formatted(in: locale, ["v1": "\(fam.label)"]))
                }
            }
        }
        ForEach(groupsToRender, id: \.self) { group in
            PresetGroupSection(
                group: group,
                palettes: Palettes.all.filter { $0.family == group },
                activePalette: activePalette,
                isExpanded: expandedGroups.contains(group),
                onToggle: {
                    if expandedGroups.contains(group) {
                        expandedGroups.remove(group)
                    } else {
                        expandedGroups.insert(group)
                    }
                },
                onSelectPalette: { renderingSettingsStore.setPalette($0) },
                selectedKey: renderingSettingsStore.appearancePaletteKey
            )
        }
    }

    @ViewBuilder
    private var layoutsTabContent: some View {
        AccessibleSectionHeader(
            "Layout pack",
            level: .h2,
            useThemeHeaderCasing: true,
            font: .headline,
            fontWeight: .semibold,
            foregroundColor: theme.scheme.primary.color
        )
        Text(L10n.Shell.Appearance.structuralGeometryAndNavigationChrome.key)
            .linkpointFont(.caption)
            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: 8
        ) {
            ForEach(LayoutPacks.all, id: \.key) { pack in
                LayoutPackTile(
                    pack: pack,
                    selected: renderingSettingsStore.appearanceLayoutKey == pack.key
                ) {
                    renderingSettingsStore.setLayout(pack.key)
                }
            }
        }
        Text(L10n.Shell.Appearance.theLayoutPackChangesGeometry.key)
            .linkpointFont(.footnote)
            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
    }
}

private struct LayoutPackTile: View {
    @Environment(\.locale) private var locale
    var pack: LayoutPack
    var selected: Bool
    var onTap: () -> Void

    @Environment(\.linkpointTheme) private var theme

    /// Session 1769: selected tiles take Android's subtle
    /// primary container tint; unselected tiles keep
    /// surfaceContainerLow. Active-look chrome, never the
    /// tile pack's own surface treatment.
    private var tileContainerColor: Color {
        if let tint = LayoutPackTileChromePolicy
            .selectedContainerTint(
                selected: selected, scheme: theme.scheme
            ) {
            return tint.color.color.opacity(tint.alpha)
        }
        return theme.scheme.surfaceContainerLow.color
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    LayoutWireframePreview(
                        chrome: pack.navChrome,
                        selected: selected
                    )
                    .frame(width: 48, height: 32)
                    .accessibilityHidden(true)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark")
                            .linkpointFont(.caption)
                            .fontWeight(.bold)
                            .foregroundStyle(theme.scheme.onPrimary.color)
                            .padding(4)
                            .background(theme.scheme.primary.color, in: Circle())
                            .accessibilityHidden(true)
                    }
                }
                Text(pack.name)
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .lineLimit(2)
                Text(pack.subtitle)
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .lineLimit(3)
            }
            .padding(10)
            .frame(minHeight: 96, alignment: .topLeading)
            .background(tileContainerColor)
            .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
            .overlay {
                RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                    .stroke(
                        selected ? theme.scheme.primary.color : theme.scheme.outlineVariant.color,
                        lineWidth: LayoutPackTileChromePolicy.borderWidth(
                            selected: selected,
                            activeLayout: theme.layout
                        )
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(pack.name), \(pack.subtitle)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(L10n.Shell.Ui.appliesTheLayoutPack.formatted(in: locale, ["v1": "\(pack.name)"]))
        .accessibilityIdentifier("layout_pack_\(pack.key)")
    }
}

/// Miniature schematic showing where navigation & chrome live for
/// each layout pack — the Android Canvas preview in SwiftUI shapes.
/// (Cycle 350: internal, not private — the R2
/// `LiveDesignPreviewCard` in `AppearancePreview.swift` renders
/// the same preview at 72x48. Nothing else changes.)
struct LayoutWireframePreview: View {
    var chrome: NavChrome
    var selected: Bool

    @Environment(\.linkpointTheme) private var theme

    private var frameBackground: Color {
        chrome == .lcarsSplitFrame ? .black : theme.scheme.background.color
    }

    private var accent: Color {
        selected ? theme.scheme.primary.color : theme.scheme.secondary.color
    }

    private var muted: Color { theme.scheme.outlineVariant.color }
    private var surface: Color { theme.scheme.surfaceVariant.color }

    /// The Android `LayoutWireframePreview` corner-radius table
    /// (`AppearancePicker.kt:819-827`): BOTTOM_DOCK 6,
    /// ORBITAL_HUD / LIQUID_GLASS 10, M3 9, LCARS 8,
    /// COMPACT_DOCK / STARGATE 3, TOP_PIVOT / BOTTOM_EDITORIAL 0,
    /// else 2. (V-907.3: the cycle-337 frame was 6 for bottomDock /
    /// lcars / orbitalHud and 0 otherwise — wrong for LCARS,
    /// ORBITAL_HUD, LIQUID_GLASS, M3, COMPACT_DOCK / STARGATE and
    /// BOTTOM_TERMINAL.)
    private var wireframeCornerRadius: CGFloat {
        switch chrome {
        case .bottomDock, .skeuomorph: return 6
        case .orbitalHud, .liquidGlass: return 10
        case .m3Expressive: return 9
        case .lcarsSplitFrame: return 8
        case .compactDock, .stargateCommand: return 3
        case .topPivot, .bottomEditorial, .swissGrid, .brutalist, .cyberpunk: return 0
        default: return 2
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: wireframeCornerRadius)
                .fill(frameBackground)
            switch chrome {
            case .bottomDock:
                VStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    RoundedRectangle(cornerRadius: 4) // linkpoint-theme-opt-out: miniature layout wireframe preview
                        .fill(surface)
                        .frame(height: 17)
                    Capsule()
                        .fill(accent)
                        .frame(height: 5)
                        .padding(.horizontal, 3) // linkpoint-theme-opt-out: miniature layout wireframe preview
                }
                .padding(3) // linkpoint-theme-opt-out: miniature layout wireframe preview
            case .bottomTerminal:
                VStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    Rectangle().fill(muted).frame(height: 5)
                    Rectangle().fill(surface)
                    Rectangle().fill(accent).frame(height: 5)
                }
                .padding(2) // linkpoint-theme-opt-out: miniature layout wireframe preview
            case .lcarsSplitFrame:
                HStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    VStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                        RoundedRectangle(cornerRadius: 4) // linkpoint-theme-opt-out: miniature layout wireframe preview
                            .fill(accent)
                            .frame(width: 11, height: 13)
                        RoundedRectangle(cornerRadius: 4) // linkpoint-theme-opt-out: miniature layout wireframe preview
                            .fill(theme.scheme.tertiary.color)
                            .frame(width: 11, height: 11)
                    }
                    VStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                        RoundedRectangle(cornerRadius: 4) // linkpoint-theme-opt-out: miniature layout wireframe preview
                            .fill(accent)
                            .frame(height: 6)
                        Rectangle().fill(surface)
                    }
                }
                .padding(2) // linkpoint-theme-opt-out: miniature layout wireframe preview
            case .topPivot:
                VStack(alignment: .leading, spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    HStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                        Rectangle().fill(accent).frame(width: 20, height: 4)
                        Rectangle().fill(muted).frame(width: 15, height: 4)
                    }
                    Rectangle().fill(accent).frame(width: 16, height: 2)
                    Rectangle().fill(surface)
                }
                .padding(2) // linkpoint-theme-opt-out: miniature layout wireframe preview
            case .leftRail:
                HStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    Rectangle().fill(accent).frame(width: 10)
                    Rectangle().fill(muted).frame(width: 1)
                    Rectangle().fill(surface)
                }
                .padding(2) // linkpoint-theme-opt-out: miniature layout wireframe preview
            case .bottomEditorial:
                VStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    Rectangle().fill(accent).frame(height: 2)
                    Rectangle().fill(surface)
                    Rectangle().fill(accent).frame(height: 2)
                }
                .padding(3) // linkpoint-theme-opt-out: miniature layout wireframe preview
            case .orbitalHud:
                VStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    Capsule()
                        .fill(muted)
                        .frame(height: 3)
                        .padding(.horizontal, 5) // linkpoint-theme-opt-out: miniature layout wireframe preview
                    Rectangle().fill(surface)
                    Capsule()
                        .fill(accent)
                        .frame(height: 4)
                        .padding(.horizontal, 6) // linkpoint-theme-opt-out: miniature layout wireframe preview
                }
                .padding(2) // linkpoint-theme-opt-out: miniature layout wireframe preview
            case .compactDock:
                VStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    Rectangle().fill(muted).frame(height: 3)
                    Rectangle().fill(surface)
                    Rectangle().fill(accent).frame(height: 3)
                }
                .padding(2) // linkpoint-theme-opt-out: miniature layout wireframe preview
            case .pipBoy:
                // Android `LayoutWireframePreview` PIP_BOY arm
                // (`AppearancePicker.kt:901-916`): notched top CRT
                // tab bar + 2 scanlines at 42%/58% α0.25 + 3
                // segmented telemetry blocks, first accent.
                // (V-907.2: the cycle-337 arm drew 3 top tabs + a
                // full-width accent bar and had no scanlines and
                // no segmented footer.)
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let segW = (w - 8) / 3
                    ZStack(alignment: .topLeading) {
                        // Notched tab bar: accent rule + accent
                        // tab (28% wide).
                        Rectangle()
                            .fill(accent)
                            .frame(width: w - 4, height: 1.5)
                            .offset(x: 2, y: 6.25)
                        Rectangle()
                            .fill(accent)
                            .frame(width: w * 0.28, height: 4)
                            .offset(x: 4, y: 3)
                        // Phosphor screen.
                        Rectangle()
                            .fill(surface)
                            .frame(width: w - 4, height: h - 16)
                            .offset(x: 2, y: 9)
                        // Scanlines at 42% / 58% of the frame
                        // height, α0.25.
                        Rectangle()
                            .fill(accent.opacity(0.25))
                            .frame(width: w - 6, height: 1)
                            .offset(x: 3, y: h * 0.42)
                        Rectangle()
                            .fill(accent.opacity(0.25))
                            .frame(width: w - 6, height: 1)
                            .offset(x: 3, y: h * 0.58)
                        // Segmented telemetry footer: first
                        // segment accent, rest muted.
                        ForEach(0 ..< 3, id: \.self) { i in
                            Rectangle()
                                .fill(i == 0 ? accent : muted)
                                .frame(width: segW, height: 3)
                                .offset(x: 2 + CGFloat(i) * (segW + 2), y: h - 5)
                        }
                    }
                }
            case .stargateCommand:
                // Android `:917-925`: 7-chevron strip at top,
                // index 2 accent, rest muted; surface viewport;
                // accent bottom dock. (V-907.2: the cycle-337
                // arm accented all 7 chevrons and drew the
                // bottom bar muted.)
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let segW = (w - 10) / 7
                    ZStack(alignment: .topLeading) {
                        ForEach(0 ..< 7, id: \.self) { i in
                            Rectangle()
                                .fill(i == 2 ? accent : muted)
                                .frame(width: segW, height: 3)
                                .offset(x: 2 + CGFloat(i) * (segW + 1), y: 2)
                        }
                        Rectangle()
                            .fill(surface)
                            .frame(width: w - 4, height: h - 14)
                            .offset(x: 2, y: 7)
                        Rectangle()
                            .fill(accent)
                            .frame(width: w - 4, height: 3)
                            .offset(x: 2, y: h - 5)
                    }
                }
            case .liquidGlass:
                // Android `:926-931`: α0.45 canopy + surface +
                // accent dock pill (radius 8). (V-907.2: the
                // cycle-337 arm had no canopy and drew a muted
                // capsule the trunk does not draw.)
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 6) // linkpoint-theme-opt-out: miniature layout wireframe preview
                            .fill(accent.opacity(0.45))
                            .frame(width: w - 10, height: 5)
                            .offset(x: 5, y: 2)
                        RoundedRectangle(cornerRadius: 6) // linkpoint-theme-opt-out: miniature layout wireframe preview
                            .fill(surface)
                            .frame(width: w - 6, height: h - 17)
                            .offset(x: 3, y: 9)
                        RoundedRectangle(cornerRadius: 8) // linkpoint-theme-opt-out: miniature layout wireframe preview
                            .fill(accent)
                            .frame(width: w - 12, height: 5)
                            .offset(x: 6, y: h - 7)
                    }
                }
            case .m3Expressive:
                // Android `:932-937`: surface viewport + muted
                // bar + accent pill at the BOTTOM (0.16w, 0.28w
                // wide, 3.5 tall). (V-907.2: the cycle-337 arm
                // put the accent pill on TOP.)
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 6) // linkpoint-theme-opt-out: miniature layout wireframe preview
                            .fill(surface)
                            .frame(width: w - 4, height: h - 11)
                            .offset(x: 2, y: 3)
                        Rectangle()
                            .fill(muted.opacity(0.5))
                            .frame(width: w - 4, height: 5)
                            .offset(x: 2, y: h - 7)
                        RoundedRectangle(cornerRadius: 4) // linkpoint-theme-opt-out: miniature layout wireframe preview
                            .fill(accent)
                            .frame(width: w * 0.28, height: 3.5)
                            .offset(x: w * 0.16, y: h - 6)
                    }
                }
            case .winampClassic, .win95Classic, .frutigerAero,
                 .pspXmb, .macAqua:
                // Classic skins: interim generic wireframe
                // (titlebar + surface + taskbar) pending the
                // Android AppearancePicker classic-skin arms.
                VStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    Rectangle().fill(accent).frame(height: 5)
                    Rectangle().fill(surface)
                    Rectangle().fill(muted).frame(height: 5)
                }
                .padding(3) // linkpoint-theme-opt-out: miniature layout wireframe preview
            case .swissGrid:
                HStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    Rectangle().fill(accent).frame(width: 9)
                    VStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                        Rectangle().fill(muted).frame(height: 4)
                        Rectangle().fill(surface)
                    }
                }
                .padding(2) // linkpoint-theme-opt-out: miniature layout wireframe preview
            case .brutalist:
                VStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    Rectangle().fill(accent).frame(height: 5)
                    Rectangle().fill(surface)
                    Rectangle().fill(muted).frame(height: 4)
                }
                .padding(2) // linkpoint-theme-opt-out: miniature layout wireframe preview
            case .skeuomorph:
                VStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    RoundedRectangle(cornerRadius: 4).fill(surface) // linkpoint-theme-opt-out: miniature layout wireframe preview
                    RoundedRectangle(cornerRadius: 5).fill(accent).frame(height: 6) // linkpoint-theme-opt-out: miniature layout wireframe preview
                }
                .padding(3) // linkpoint-theme-opt-out: miniature layout wireframe preview
            case .cyberpunk:
                VStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                    Rectangle().fill(accent).frame(height: 4)
                    Rectangle().fill(surface)
                    HStack(spacing: 2) { // linkpoint-theme-opt-out: miniature layout wireframe preview
                        Rectangle().fill(accent).frame(width: 14, height: 4)
                        Rectangle().fill(muted).frame(height: 4)
                    }
                }
                .padding(2) // linkpoint-theme-opt-out: miniature layout wireframe preview
            }
        }
        .accessibilityHidden(true)
    }
}

/// The compact active-preset indicator, visible even when all
/// preset groups are minimized — the trunk's
/// `colour_presets_active_summary` card (mirror cycle 115): the
/// active palette's five token swatches (bg / surf / pri / sec /
/// sec2), its name, and its group label with the expand hint.
private struct ActivePresetSummaryCard: View {
    @Environment(\.locale) private var locale
    var palette: PaletteDef
    var group: PaletteFamily

    @Environment(\.linkpointTheme) private var theme

    private static let summaryTokens = ["bg", "surf", "pri", "sec", "sec2"]

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) { // linkpoint-theme-opt-out: miniature palette color swatch
                ForEach(Self.summaryTokens, id: \.self) { token in
                    RoundedRectangle(cornerRadius: 3) // linkpoint-theme-opt-out: miniature palette color swatch
                        .fill(palette.color(token).color)
                        .frame(width: 14, height: 14)
                        .overlay {
                            RoundedRectangle(cornerRadius: 3) // linkpoint-theme-opt-out: miniature palette color swatch
                                .stroke(theme.scheme.outlineVariant.color, lineWidth: 0.75)
                        }
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(AppLocalization.string("appearance.active_palette", locale: locale, placeholders: ["name": palette.name]))
                    .linkpointFont(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .lineLimit(2)
                Text(AppLocalization.string("appearance.group_expand_hint", locale: locale, placeholders: ["name": group.label]))
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .lineLimit(2)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(theme.scheme.surfaceContainerLow.color)
        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.Shell.Ui.activeColourPresetGroup.formatted(in: locale, ["v1": "\(palette.name)", "v2": "\(group.label)"]))
        .accessibilityHint(L10n.Shell.Ui.tapAnyPresetGroupBelowTo.key)
    }
}

/// One collapsible preset group — the SwiftUI translation of the
/// trunk's `AppearancePicker` group card (mirror cycle 115): a
/// `DisclosureGroup` (the native expand/collapse control — its
/// chevron replaces Android's ExpandLess / ExpandMore icons and
/// its expanded state is VoiceOver-visible, replacing the trunk's
/// `stateDescription`) whose label is the group header strip
/// (label, active-preset badge, tagline, minimized preview
/// swatches, preset-count badge). The group card takes the
/// container surface when expanded and the low container when
/// minimized; its border is the group accent when the group holds
/// the active preset or is expanded, the outline variant
/// otherwise. All groups start minimized; the picker never
/// expands one on its own.
private struct PresetGroupSection: View {
    var group: PaletteFamily
    var palettes: [PaletteDef]
    var activePalette: PaletteDef
    var isExpanded: Bool
    var onToggle: () -> Void
    var onSelectPalette: (String) -> Void
    var selectedKey: String

    @Environment(\.linkpointTheme) private var theme
    @State private var toggleHapticCount = 0

    private var containsActive: Bool { activePalette.family == group }
    private var groupAccent: Color { theme.presetGroupAccent(group).color }

    /// The header preview swatches — the trunk rule: the active
    /// palette's five tokens when this group holds the active
    /// preset, else the first six palettes' primary tokens.
    /// Shown only while the group is minimized.
    private var previewSwatches: [Color] {
        if containsActive {
            return ["bg", "surf", "pri", "sec", "sec2"].map { activePalette.color($0).color }
        }
        return palettes.prefix(6).map { $0.color("pri").color }
    }

    var body: some View {
        DisclosureGroup(
            isExpanded: Binding(
                get: { isExpanded },
                set: { _ in
                    toggleHapticCount += 1
                    onToggle()
                }
            )
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                    .background(theme.scheme.outlineVariant.color.opacity(0.6))
                ForEach(palettes, id: \.key) { palette in
                    PaletteRow(
                        palette: palette,
                        selected: selectedKey == palette.key
                    ) {
                        onSelectPalette(palette.key)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        } label: {
            PresetGroupHeaderStrip(
                group: group,
                count: palettes.count,
                isExpanded: isExpanded,
                activePresetName: containsActive ? activePalette.name : nil,
                previewColors: isExpanded ? [] : previewSwatches
            )
            .frame(minHeight: 56)
        }
        .accessibilityIdentifier("preset_group_toggle_\(group.tagName)")
        .gatedSensoryFeedback(.impact(weight: .light), trigger: toggleHapticCount)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            (isExpanded ? theme.scheme.surfaceContainer : theme.scheme.surfaceContainerLow).color
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                .stroke(
                    (containsActive || isExpanded)
                        ? groupAccent.opacity(0.72)
                        : theme.scheme.outlineVariant.color,
                    lineWidth: (containsActive || isExpanded) ? 1.5 : 1
                )
        }
    }
}

/// The group header strip — the trunk `PresetGroupHeaderStrip`
/// in SwiftUI shapes: the group accent mark, the label with an
/// optional active-preset badge, the tagline, the minimized
/// preview swatches, and the preset-count badge. The
/// expand/collapse chevron is the `DisclosureGroup`'s own — no
/// custom chevron is drawn. The count reads "N presets" (the
/// trunk's cycle-115 wording, replacing the bare count).
private struct PresetGroupHeaderStrip: View {
    @Environment(\.locale) private var locale
    var group: PaletteFamily
    var count: Int
    var isExpanded: Bool
    var activePresetName: String?
    var previewColors: [Color]

    @Environment(\.linkpointTheme) private var theme

    private var groupAccentRGB: LinkpointRGB { theme.presetGroupAccent(group) }
    private var groupAccent: Color { groupAccentRGB.color }
    private var headerSurface: LinkpointRGB {
        isExpanded ? theme.scheme.surfaceContainer : theme.scheme.surfaceContainerLow
    }

    /// The Android `PresetGroupHeaderStrip` marker — the trunk `when`
    /// arms, via `SettingsThemeStyle.headerMark(for:)` (cycle 349):
    /// LCARS 22x10 pill, TERMINAL "::", PIP_BOY "[::]",
    /// STARGATE 14x6 rounded-2 bar, LEFT_RAIL / BOTTOM_EDITORIAL
    /// 3x16 bar, else a 10 pt square in `badgeShape`. The old code
    /// rendered one fixed 10x10 radius-3 rect for every chrome.
    /// V-910.1 note: this is the preset-group header, NOT the chat
    /// bar — no chat-bar radii are touched here (see LANDING-NOTE).
    @ViewBuilder
    private var headerMarkView: some View {
        switch SettingsThemeStyle.headerMark(for: theme.layout) {
        case .pillBar(let width, let height):
            Capsule()
                .fill(groupAccent)
                .frame(width: width, height: height)
        case .text(let mark):
            Text(mark)
                .linkpointFont(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(groupAccent)
        case .roundedBar(let width, let height, let radius):
            RoundedRectangle(cornerRadius: radius)
                .fill(groupAccent)
                .frame(width: width, height: height)
        case .verticalBar(let width, let height):
            Rectangle()
                .fill(groupAccent)
                .frame(width: width, height: height)
        case .shapedSquare(let size, let shape):
            Rectangle()
                .fill(groupAccent)
                .frame(width: size, height: size)
                .clipToSettingsShape(shape)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            headerMarkView
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(theme.header(group.label))
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(groupAccent)
                        .lineLimit(2)
                        .linkpointHeading(.h3)
                    if let name = activePresetName {
                        Text(name)
                            .linkpointFont(.caption2)
                            .fontWeight(.semibold)
                            .foregroundStyle(
                                theme.tintedCapsuleForeground(
                                    theme.scheme.primary,
                                    on: headerSurface
                                ).color
                            )
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.scheme.primary.color.opacity(0.15), in: Capsule())
                    }
                }
                Text(group.localizedTagline(locale: locale))
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .lineLimit(3)
                if !isExpanded && !previewColors.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(Array(previewColors.prefix(6).enumerated()), id: \.offset) { _, swatch in
                            RoundedRectangle(cornerRadius: SettingsThemeStyle.badgeShape(theme.layout).cornerRadius(forHeight: 8))
                                .fill(swatch)
                                .frame(width: 16, height: 8)
                                .overlay {
                                    RoundedRectangle(cornerRadius: SettingsThemeStyle.badgeShape(theme.layout).cornerRadius(forHeight: 8))
                                        .stroke(theme.scheme.outlineVariant.color, lineWidth: 0.75)
                                }
                        }
                    }
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                }
            }
            Spacer()
            Text(AppLocalization.plural(
                "appearance.preset_count", count: count, locale: locale
            ))
            .linkpointFont(.caption2)
            .fontWeight(.semibold)
            .foregroundStyle(
                theme.tintedCapsuleForeground(
                    groupAccentRGB,
                    on: headerSurface
                ).color
            )
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(groupAccent.opacity(0.15), in: Capsule())
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityHint(isExpanded ? "Double-tap to collapse preset group" : "Double-tap to expand preset group")
    }

    private var accessibilitySummary: String {
        let presetCount = AppLocalization.plural(
            "appearance.preset_count", count: count, locale: locale
        )
        var parts = ["\(group.label), \(presetCount)",
                     group.localizedTagline(locale: locale)]
        if let name = activePresetName {
            parts.append("active preset \(name)")
        }
        return parts.joined(separator: ", ")
    }
}

private struct PaletteRow: View {
    @Environment(\.locale) private var locale
    var palette: PaletteDef
    var selected: Bool
    var onTap: () -> Void

    @Environment(\.linkpointTheme) private var theme
    @State private var selectHapticCount = 0

    private static let swatchTokens = ["bg", "surf", "pri", "sec", "sec2"]

    var body: some View {
        Button(
            action: {
                selectHapticCount += 1
                onTap()
            },
            label: {
                HStack(spacing: 10) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(
                            selected ? theme.scheme.primary.color : theme.scheme.onSurfaceVariant.color
                        )
                        .accessibilityHidden(true)
                    HStack(spacing: 3) { // linkpoint-theme-opt-out: miniature palette color swatch
                        ForEach(Self.swatchTokens, id: \.self) { token in
                            RoundedRectangle(cornerRadius: 3) // linkpoint-theme-opt-out: miniature palette color swatch
                                .fill(palette.color(token).color)
                                .frame(width: 18, height: 18)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 3) // linkpoint-theme-opt-out: miniature palette color swatch
                                        .stroke(theme.scheme.outlineVariant.color, lineWidth: 0.75)
                                }
                        }
                    }
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(palette.name)
                                .linkpointFont(.body)
                                .fontWeight(selected ? .bold : .medium)
                                .foregroundStyle(theme.scheme.onSurface.color)
                                .lineLimit(2)
                            Image(systemName: palette.light ? "sun.max.fill" : "moon.fill")
                                .linkpointFont(.caption2)
                                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                                .accessibilityLabel(AppearanceStatusLabels(locale: locale)
                                    .paletteContentDescription(
                                        light: palette.light
                                    ))
                        }
                        Text(palette.note)
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                            .lineLimit(2)
                    }
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(minHeight: 56)
                .background(
                    selected
                        ? theme.scheme.primaryContainer.color.opacity(0.30)
                        : theme.scheme.surfaceContainerLow.color
                )
                .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                .overlay {
                    RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                        .stroke(
                            selected ? theme.scheme.primary.color : theme.scheme.outlineVariant.color,
                            lineWidth: selected ? 2 : 1
                        )
                }
            }
        )
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.Shell.Ui.label.formatted(in: locale, ["v1": "\(palette.name)", "v2": "\(AppearanceStatusLabels(locale: locale)
            .paletteContentDescription(
                light: palette.light))", "v3": "\(palette.note)"]))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(L10n.Shell.Ui.appliesTheColourPalette.formatted(in: locale, ["v1": "\(palette.name)"]))
        .accessibilityIdentifier("palette_\(palette.key)")
        .gatedSensoryFeedback(.selection, trigger: selectHapticCount)
    }
}
