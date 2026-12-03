// Linkpoint for iOS — Theme & Layout picker (mirror cycle 35).
//
// The SwiftUI mirror of Android's AppearancePicker.kt: a
// Layout Pack + Colour Pack switcher, accessible from the Login
// screen and the ConnectedView button list so users can test any
// of the 8 layout packs × 30 colour packs live in place. Layout
// packs (8) in a two-column tile grid; colour packs (30,
// filterable by family) as rows with token swatches.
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

struct AppearanceView: View {
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.linkpointTheme) private var theme
    @State private var family: PaletteFamily = .all

    private var filteredPalettes: [PaletteDef] {
        family == .all ? Palettes.all : Palettes.all.filter { $0.family == family }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(theme.header("Layout pack"))
                        .font(.headline)
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.scheme.primary.color)
                    Text("Structural geometry and navigation chrome — pairs independently with any colour pack.")
                        .font(.caption)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    LazyVGrid(
                        columns: [GridItem(.flexible()), GridItem(.flexible())],
                        spacing: 8
                    ) {
                        ForEach(LayoutPacks.all, id: \.key) { pack in
                            LayoutPackTile(
                                pack: pack,
                                selected: bridge.appearanceLayoutKey == pack.key
                            ) {
                                bridge.setLayout(pack.key)
                            }
                        }
                    }
                    Divider()
                        .background(theme.scheme.outlineVariant.color)
                    Text(theme.header("Colour pack"))
                        .font(.headline)
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.scheme.primary.color)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(PaletteFamily.allCases, id: \.self) { fam in
                                Button(fam.label) {
                                    family = fam
                                }
                                .buttonStyle(.bordered)
                                .tint(family == fam
                                      ? theme.scheme.primary.color
                                      : theme.scheme.onSurfaceVariant.color)
                            }
                        }
                    }
                    ForEach(filteredPalettes, id: \.key) { palette in
                        PaletteRow(
                            palette: palette,
                            selected: bridge.appearancePaletteKey == palette.key
                        ) {
                            bridge.setPalette(palette.key)
                        }
                    }
                    // The honest limit, carried on the sheet itself:
                    // the full nav shells (a dock / rail / pivot bar
                    // in the world view) arrive with the renderer —
                    // the picker changes geometry, type and colour
                    // on the screens that exist today.
                    Text("The layout pack changes geometry, type and colour on the login and connected screens now; the full navigation shells arrive with the 3D world view.")
                        .font(.footnote)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                }
                .padding()
            }
            .navigationTitle(theme.header("Theme & Layout"))
            .background(theme.scheme.background.color)
        }
    }
}

private struct LayoutPackTile: View {
    var pack: LayoutPack
    var selected: Bool
    var onTap: () -> Void

    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    LayoutWireframePreview(
                        chrome: pack.navChrome,
                        selected: selected
                    )
                    .frame(width: 48, height: 32)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.caption)
                            .fontWeight(.bold)
                            .foregroundStyle(theme.scheme.onPrimary.color)
                            .padding(4)
                            .background(theme.scheme.primary.color, in: Circle())
                    }
                }
                Text(pack.name)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .lineLimit(1)
                Text(pack.subtitle)
                    .font(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .lineLimit(2)
            }
            .padding(10)
            .frame(minHeight: 96, alignment: .topLeading)
            .background(theme.scheme.surfaceContainerLow.color)
            .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
            .overlay(
                RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                    .stroke(
                        selected ? theme.scheme.primary.color : theme.scheme.outlineVariant.color,
                        lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("layout_pack_\(pack.key)")
    }
}

/// Miniature schematic showing where navigation & chrome live for
/// each layout pack — the Android Canvas preview in SwiftUI shapes.
private struct LayoutWireframePreview: View {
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

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: chrome == .bottomDock || chrome == .lcarsSplitFrame || chrome == .orbitalHud ? 6 : 0)
                .fill(frameBackground)
            switch chrome {
            case .bottomDock:
                VStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(surface)
                        .frame(height: 17)
                    Capsule()
                        .fill(accent)
                        .frame(height: 5)
                        .padding(.horizontal, 3)
                }
                .padding(3)
            case .bottomTerminal:
                VStack(spacing: 2) {
                    Rectangle().fill(muted).frame(height: 5)
                    Rectangle().fill(surface)
                    Rectangle().fill(accent).frame(height: 5)
                }
                .padding(2)
            case .lcarsSplitFrame:
                HStack(spacing: 2) {
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(accent)
                            .frame(width: 11, height: 13)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(theme.scheme.tertiary.color)
                            .frame(width: 11, height: 11)
                    }
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(accent)
                            .frame(height: 6)
                        Rectangle().fill(surface)
                    }
                }
                .padding(2)
            case .topPivot:
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 2) {
                        Rectangle().fill(accent).frame(width: 20, height: 4)
                        Rectangle().fill(muted).frame(width: 15, height: 4)
                    }
                    Rectangle().fill(accent).frame(width: 16, height: 2)
                    Rectangle().fill(surface)
                }
                .padding(2)
            case .leftRail:
                HStack(spacing: 2) {
                    Rectangle().fill(accent).frame(width: 10)
                    Rectangle().fill(muted).frame(width: 1)
                    Rectangle().fill(surface)
                }
                .padding(2)
            case .bottomEditorial:
                VStack(spacing: 2) {
                    Rectangle().fill(accent).frame(height: 2)
                    Rectangle().fill(surface)
                    Rectangle().fill(accent).frame(height: 2)
                }
                .padding(3)
            case .orbitalHud:
                VStack(spacing: 2) {
                    Capsule()
                        .fill(muted)
                        .frame(height: 3)
                        .padding(.horizontal, 5)
                    Rectangle().fill(surface)
                    Capsule()
                        .fill(accent)
                        .frame(height: 4)
                        .padding(.horizontal, 6)
                }
                .padding(2)
            case .compactDock:
                VStack(spacing: 2) {
                    Rectangle().fill(muted).frame(height: 3)
                    Rectangle().fill(surface)
                    Rectangle().fill(accent).frame(height: 3)
                }
                .padding(2)
            }
        }
    }
}

private struct PaletteRow: View {
    var palette: PaletteDef
    var selected: Bool
    var onTap: () -> Void

    @Environment(\.linkpointTheme) private var theme

    private static let swatchTokens = ["bg", "surf", "pri", "sec", "sec2"]

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(
                        selected ? theme.scheme.primary.color : theme.scheme.onSurfaceVariant.color)
                HStack(spacing: 3) {
                    ForEach(Self.swatchTokens, id: \.self) { token in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(palette.color(token).color)
                            .frame(width: 18, height: 18)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3)
                                    .stroke(theme.scheme.outlineVariant.color, lineWidth: 0.75))
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(palette.name)
                            .font(.body)
                            .fontWeight(selected ? .bold : .medium)
                            .foregroundStyle(theme.scheme.onSurface.color)
                            .lineLimit(1)
                        Image(systemName: palette.light ? "sun.max.fill" : "moon.fill")
                            .font(.caption2)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    }
                    Text(palette.note)
                        .font(.caption)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .background(
                selected
                    ? theme.scheme.primaryContainer.color.opacity(0.30)
                    : theme.scheme.surfaceContainerLow.color)
            .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
            .overlay(
                RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                    .stroke(
                        selected ? theme.scheme.primary.color : theme.scheme.outlineVariant.color,
                        lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("palette_\(palette.key)")
    }
}
