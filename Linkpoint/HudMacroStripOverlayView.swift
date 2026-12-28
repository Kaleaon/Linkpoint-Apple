// HudMacroStripOverlayView.swift — Collapsible floating bottom bar of pinned
// one-tap HUD macro shortcut chips for iOS 17+, macOS 14+, and visionOS 2.0+.
//
// Mirrors Android `HudMacroStripOverlay.kt` (PR #3269, `d6673f081f`, and PR #5899
// clearance gating): single-row translucent pill bar with one-tap macro chips,
// a "+" record-macro toggle button, and a collapse chevron button, with all
// interactive targets >= 48x48 pt.

import SwiftUI

struct HudMacroStripOverlayView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    let macros: [HudTapMacro]
    let canShowHuds: Bool
    let recordModeEnabled: Bool
    let onTriggerMacro: (HudTapMacro) -> Void
    let onDeleteMacro: (HudTapMacro) -> Void
    let onToggleRecordMode: () -> Void
    let onCollapse: () -> Void

    @State private var pendingDeleteMacro: HudTapMacro?

    var body: some View {
        HStack(spacing: 8) {
            if macros.isEmpty {
                Text(L10n.World.hudMacroRecordHint.key)
                    .linkpointFont(.caption, weight: .medium)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 10)
                    .accessibilityIdentifier("world_hud_macro_strip_hint")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(macros) { macro in
                            Button {
                                onTriggerMacro(macro)
                            } label: {
                                Text(macro.label)
                                    .linkpointFont(.caption, weight: .semibold)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .padding(.horizontal, 12)
                                    .frame(minWidth: 48, minHeight: 48)
                                    .background(theme.surfaceVariant, in: Capsule())
                                    .foregroundStyle(theme.onSurface)
                            }
                            .buttonStyle(.linkpointFocusableCapsule)
                            .disabled(!canShowHuds)
                            .contextMenu {
                                Button(role: .destructive) {
                                    pendingDeleteMacro = macro
                                } label: {
                                    Label(L10n.World.hudMacroDeleteAction.key, systemImage: "trash")
                                }
                            }
                            .accessibilityIdentifier("world_hud_macro_chip_\(macro.id)")
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .accessibilityIdentifier("world_hud_macro_strip_list")
            }

            Button {
                onToggleRecordMode()
            } label: {
                Image(systemName: "plus")
                    .linkpointFont(.subheadline, weight: .bold)
                    .frame(minWidth: 48, minHeight: 48)
                    .background(
                        recordModeEnabled ? theme.accent : theme.surfaceVariant,
                        in: Circle()
                    )
                    .foregroundStyle(recordModeEnabled ? theme.onAccent : theme.onSurface)
            }
            .buttonStyle(.linkpointFocusableCircle)
            .disabled(!canShowHuds)
            .accessibilityLabel(L10n.World.hudMacroRecordCd.key)
            .accessibilityIdentifier("world_hud_macro_strip_add")

            Button {
                onCollapse()
            } label: {
                Image(systemName: "chevron.down")
                    .linkpointFont(.subheadline, weight: .semibold)
                    .frame(minWidth: 48, minHeight: 48)
                    .foregroundStyle(theme.onSurface)
            }
            .buttonStyle(.linkpointFocusableCircle)
            .accessibilityLabel(L10n.World.hudMacroStripCollapseCd.key)
            .accessibilityIdentifier("world_hud_macro_strip_collapse")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(theme.surface.opacity(0.92), in: Capsule())
        .overlay(
            Capsule()
                .stroke(theme.border, lineWidth: 1)
        )
        .shadow(color: theme.onSurface.opacity(0.22), radius: 8, x: 0, y: 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("world_hud_macro_strip")
        .confirmationDialog(
            L10n.World.hudMacroDeleteConfirmTitle.key,
            isPresented: Binding(
                get: { pendingDeleteMacro != nil },
                set: { if !$0 { pendingDeleteMacro = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let macro = pendingDeleteMacro {
                Button(L10n.World.hudMacroDeleteAction.key, role: .destructive) {
                    onDeleteMacro(macro)
                    pendingDeleteMacro = nil
                }
            }
            Button(L10n.Common.cancel.key, role: .cancel) {
                pendingDeleteMacro = nil
            }
        }
    }
}
