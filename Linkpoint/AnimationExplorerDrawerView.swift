// AnimationExplorerDrawerView.swift — Native SwiftUI docked Animation Explorer
// panel (`WorldToolPresentationMode.dockedViewport`, no scrim) providing
// Firestorm/Linkpoint-Android parity inspection and targeted recovery of active
// and recent self-avatar animations while keeping the 3D viewport live above.
//
// Excluded from SwiftPM `LinkpointCore` in `Package.swift` because it uses
// UIKit-gated accessibility modifiers (`.linkpointPoliteStatus`). Registered
// in `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`.

import SwiftUI

/// Non-modal docked Animation Explorer drawer mounted over the lower 3D viewport
/// with no dimming scrim so the avatar remains visible and orbitable.
struct AnimationExplorerDrawerView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(ClientAoSessionAdapter.self) private var clientAoAdapter
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var onClose: () -> Void = {}

    @AppStorage(WorldTool.animationExplorer.collapseStorageKey)
    private var isCollapsed = false
    @State private var selectedTab: AnimationExplorerTab = .active
    @State private var hideOwned = false
    @State private var expandedRowKey: String?
    @State private var statusMessage: String?

    private let minTouchTarget: CGFloat = 44

    private var isConnected: Bool {
        commerceInventoryStore.isConnected
    }

    private var blacklistedIds: Set<UUID> {
        let snapshot = socialChatStore.assetBlacklistSnapshot
        return Set(snapshot.temporaryEntries.map(\.id) + snapshot.permanentEntries.map(\.id))
    }

    private var unknownSourceLabel: String {
        L10n.Shell.AnimationExplorer.unknownSource.localized(in: locale)
    }

    private var allRows: [AnimationExplorerRow] {
        _ = commerceInventoryStore.animationExplorerRevision
        return commerceInventoryStore.buildAnimationExplorerRows(
            activePreviewAnimId: renderingSettingsStore.activeLocalPreviewAnimationId,
            blacklistedIds: blacklistedIds,
            unknownSourceLabel: unknownSourceLabel
        )
    }

    private var activeRows: [AnimationExplorerRow] {
        AnimationExplorerPolicy.filterRows(allRows, tab: .active, hideOwned: hideOwned)
    }

    private var recentRows: [AnimationExplorerRow] {
        AnimationExplorerPolicy.filterRows(allRows, tab: .recent, hideOwned: hideOwned)
    }

    private var visibleRows: [AnimationExplorerRow] {
        AnimationExplorerPolicy.filterRows(allRows, tab: selectedTab, hideOwned: hideOwned)
    }

    private func prefetchMissingAnimations(
        _ missingIds: [UUID],
        request: @Sendable @escaping (UUID) async throws -> Bool?,
        onDecoded: @Sendable @escaping () -> Void
    ) async throws {
        try await AnimationExplorerPolicy.fetchMissingAnimations(
            missingIds: missingIds,
            request: request,
            onDecoded: onDecoded
        )
    }

    private var headerForegroundColor: Color {
        ThemedToolChromeGeometry.panelHeaderColors(
            navChrome: theme.layout.navChrome,
            accent: theme.accentRGB(for: .primary),
            accentSlot: .primary,
            scheme: theme.scheme,
            extra: theme.extra
        ).foreground.color
    }

    var body: some View {
        let radii = ThemedToolChromeGeometry.panelCornerRadii(
            navChrome: theme.layout.navChrome,
            pack: theme.layout
        )
        let shape = radii.shape()

        ThemedToolPanel(
            title: L10n.Shell.AnimationExplorer.title.localized(in: locale),
            subtitle: L10n.Shell.AnimationExplorer.subtitle.localized(in: locale),
            accentSlot: .primary,
            onClose: {
                renderingSettingsStore.clearLocalPreviewAnimation()
                onClose()
            },
            closeTestTag: "animation_explorer_close_button",
            showBody: !isCollapsed,
            headerActions: {
                collapseToggleButton
            },
            content: {
                segmentedTabsBar
                AccessibleSwitchRow(
                    title: L10n.Shell.AnimationExplorer.hideOwned.localized(in: locale),
                    isOn: $hideOwned,
                    accessibilityIdentifier: "animation_explorer_hide_owned_toggle"
                )
                Divider()
                rowsSection
                statusFooter
            }
        )
        .background(
            theme.translucentSurfaceStyle(.ultraThinMaterial, reduceTransparency: reduceTransparency),
            in: shape
        )
        .accessibilityIdentifier("animation_explorer_panel")
        .onAppear {
            refreshMetadataIfConnected()
        }
        .onChange(of: commerceInventoryStore.recentSelfAnimations) { _, _ in
            refreshMetadataIfConnected()
        }
        .onChange(of: isConnected) { _, connected in
            if connected {
                refreshMetadataIfConnected()
            } else {
                renderingSettingsStore.clearLocalPreviewAnimation()
            }
        }
        .onDisappear {
            renderingSettingsStore.clearLocalPreviewAnimation()
        }
    }

    // MARK: - Header Collapse Toggle

    private var collapseToggleButton: some View {
        Button {
            isCollapsed.toggle()
        } label: {
            Image(systemName: isCollapsed ? "chevron.up" : "chevron.down")
                .linkpointFont(17)
                .foregroundStyle(headerForegroundColor)
                .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.linkpointFocusable)
        .accessibilityLabel(
            (isCollapsed
                ? L10n.Shell.AnimationExplorer.expandA11y
                : L10n.Shell.AnimationExplorer.collapseA11y).localized(in: locale)
        )
        .accessibilityIdentifier("animation_explorer_collapse_button")
    }

    // MARK: - Segmented Tabs

    private var segmentedTabsBar: some View {
        HStack(spacing: 8) {
            tabButton(
                tab: .active,
                label: formattedCountLabel(L10n.Shell.AnimationExplorer.tabActive, count: activeRows.count),
                identifier: "animation_explorer_tab_active"
            )
            tabButton(
                tab: .recent,
                label: formattedCountLabel(L10n.Shell.AnimationExplorer.tabRecent, count: recentRows.count),
                identifier: "animation_explorer_tab_recent"
            )
        }
        .accessibilityIdentifier("animation_explorer_tabs")
    }

    private func tabButton(
        tab: AnimationExplorerTab,
        label: String,
        identifier: String
    ) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            Text(label)
                .linkpointFont(.subheadline, weight: isSelected ? .semibold : .medium)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                .padding(.horizontal, 10)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.1))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(
                            isSelected ? Color.accentColor : Color.secondary.opacity(0.25),
                            lineWidth: isSelected ? 1.5 : 1
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.linkpointFocusable)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Rows List

    @ViewBuilder
    private var rowsSection: some View {
        let rows = visibleRows
        if rows.isEmpty {
            VStack(spacing: 8) {
                Text(
                    (selectedTab == .active
                        ? L10n.Shell.AnimationExplorer.emptyActive
                        : L10n.Shell.AnimationExplorer.emptyRecent).localized(in: locale)
                )
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
            .accessibilityIdentifier("animation_explorer_empty")
        } else {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        rowItem(row, nowMs: nowMs)
                        Divider()
                    }
                }
            }
            .frame(maxHeight: 280)
            .accessibilityIdentifier("animation_explorer_list")
        }
    }

    @ViewBuilder
    private func rowItem(_ row: AnimationExplorerRow, nowMs: Int64) -> some View {
        let isExpanded = expandedRowKey == row.key
        let statusWord = (row.active
            ? L10n.Shell.AnimationExplorer.statePlaying
            : L10n.Shell.AnimationExplorer.stateStopped).localized(in: locale)
        let priorityLabel: String = {
            if let priority = row.priority {
                return formattedCountLabel(L10n.Shell.AnimationExplorer.priorityValue, count: priority)
            }
            return L10n.Shell.AnimationExplorer.priorityUnknown.localized(in: locale)
        }()
        let tailLabel: String = {
            if row.isOwnedBySelf {
                return L10n.Shell.AnimationExplorer.ownedBadge.localized(in: locale)
            }
            if let owner = row.ownerName, !owner.isEmpty {
                return owner
            }
            return AnimationExplorerPolicy.formatRelativeAge(startedAtMs: row.startedAtMs, nowMs: nowMs)
        }()
        let metadataLine = "\(statusWord) · \(priorityLabel) · \(tailLabel)"

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    expandedRowKey = isExpanded ? nil : row.key
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.sourceName)
                            .linkpointFont(isExpanded ? .body : .subheadline, weight: isExpanded ? .semibold : .medium)
                            .foregroundStyle(row.hasKnownSource ? .primary : .secondary)
                            .lineLimit(1)
                        Text(metadataLine)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.linkpointFocusableRectangle)
                .accessibilityIdentifier("animation_explorer_row_\(row.animationId.uuidString.lowercased())")

                if !isExpanded && row.active {
                    Button {
                        handleStop(row)
                    } label: {
                        Text(L10n.Shell.AnimationExplorer.actionStop.key)
                            .linkpointFont(.caption, weight: .semibold)
                            .padding(.horizontal, 12)
                            .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.secondary.opacity(0.4), lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.linkpointFocusable)
                    .disabled(!isConnected)
                    .accessibilityIdentifier("animation_explorer_quick_stop_\(row.animationId.uuidString.lowercased())")
                }
            }

            if isExpanded {
                expandedActionsRow(for: row)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .background(isExpanded ? Color.secondary.opacity(0.08) : Color.clear)
    }

    private func expandedActionsRow(for row: AnimationExplorerRow) -> some View {
        let animSuffix = row.animationId.uuidString.lowercased()
        let blacklistEnabled = row.canRevokeOrBlacklist && !row.isBlacklisted

        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 112), spacing: 8)],
            alignment: .leading,
            spacing: 8
        ) {
            actionChipButton(
                label: (row.isPreviewing
                    ? L10n.Shell.AnimationExplorer.actionPreviewStop
                    : L10n.Shell.AnimationExplorer.actionPreview).localized(in: locale),
                isEmphasized: row.isPreviewing,
                isDestructive: false,
                isDisabled: false,
                identifier: "animation_explorer_action_preview_\(animSuffix)"
            ) {
                handlePreview(row)
            }

            actionChipButton(
                label: L10n.Shell.AnimationExplorer.actionStop.localized(in: locale),
                isEmphasized: false,
                isDestructive: false,
                isDisabled: !isConnected || !row.active,
                identifier: "animation_explorer_action_stop_\(animSuffix)"
            ) {
                handleStop(row)
            }

            actionChipButton(
                label: L10n.Shell.AnimationExplorer.actionStopRevoke.localized(in: locale),
                isEmphasized: true,
                isDestructive: false,
                isDisabled: !isConnected || !row.canRevokeOrBlacklist,
                identifier: "animation_explorer_action_stop_revoke_\(animSuffix)"
            ) {
                handleStopAndRevoke(row)
            }

            actionChipButton(
                label: (row.isBlacklisted
                    ? L10n.Shell.AnimationExplorer.actionBlacklisted
                    : L10n.Shell.AnimationExplorer.actionBlacklist).localized(in: locale),
                isEmphasized: false,
                isDestructive: true,
                isDisabled: !blacklistEnabled,
                identifier: "animation_explorer_action_blacklist_\(animSuffix)"
            ) {
                handleBlacklist(row)
            }
        }
    }

    private func actionChipButton(
        label: String,
        isEmphasized: Bool,
        isDestructive: Bool,
        isDisabled: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        let fgColor: Color = {
            if isDisabled { return .secondary }
            if isDestructive { return theme.scheme.error.color }
            return isEmphasized ? .accentColor : .primary
        }()
        let borderColor: Color = {
            if isDisabled { return Color.secondary.opacity(0.25) }
            if isDestructive { return theme.scheme.error.color.opacity(0.55) }
            return isEmphasized ? Color.accentColor : Color.secondary.opacity(0.4)
        }()

        return Button(action: action) {
            Text(label)
                .linkpointFont(.caption, weight: .semibold)
                .foregroundStyle(fgColor)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                .padding(.horizontal, 10)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isEmphasized && !isDisabled ? Color.accentColor.opacity(0.14) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(borderColor, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.linkpointFocusable)
        .disabled(isDisabled)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Status Footer

    @ViewBuilder
    private var statusFooter: some View {
        let offlineHint = L10n.Shell.AnimationExplorer.offlineHint.localized(in: locale)
        if let displayStatus = statusMessage ?? (isConnected ? nil : offlineHint) {
            Divider()
            Text(displayStatus)
                .linkpointFont(.caption)
                .foregroundStyle(
                    !isConnected && statusMessage == nil ? theme.scheme.error.color : Color.secondary
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
                .linkpointPoliteStatus()
                .accessibilityIdentifier("animation_explorer_status")
        }
    }

    // MARK: - Actions

    private func refreshMetadataIfConnected() {
        guard isConnected else { return }
        commerceInventoryStore.refreshAnimationExplorerMetadata(
            for: commerceInventoryStore.recentSelfAnimations
        )
    }

    private func handlePreview(_ row: AnimationExplorerRow) {
        let started = renderingSettingsStore.toggleLocalPreviewAnimation(row.animationId)
        if started {
            statusMessage = formattedNameLabel(
                L10n.Shell.AnimationExplorer.statusPreviewing,
                name: row.sourceName
            )
        } else {
            statusMessage = L10n.Shell.AnimationExplorer.statusPreviewStopped.localized(in: locale)
        }
    }

    private func handleStop(_ row: AnimationExplorerRow) {
        guard commerceInventoryStore.stopSingleAnimationForExplorer(row.animationId) else {
            statusMessage = L10n.Shell.AnimationExplorer.offlineHint.localized(in: locale)
            return
        }
        _ = clientAoAdapter.clearPlayingAssetIfMatched(row.animationId)
        statusMessage = formattedNameLabel(
            L10n.Shell.AnimationExplorer.statusStopped,
            name: row.sourceName
        )
    }

    private func handleStopAndRevoke(_ row: AnimationExplorerRow) {
        let result = commerceInventoryStore.stopAndRevokeAnimationSourceForExplorer(
            animationId: row.animationId,
            sourceObjectId: row.sourceObjectId
        )
        guard result.stopped else {
            statusMessage = L10n.Shell.AnimationExplorer.offlineHint.localized(in: locale)
            return
        }
        _ = clientAoAdapter.clearPlayingAssetIfMatched(row.animationId)
        if result.revoked {
            statusMessage = formattedNameLabel(
                L10n.Shell.AnimationExplorer.statusRevoked,
                name: row.sourceName
            )
        } else {
            statusMessage = formattedNameLabel(
                L10n.Shell.AnimationExplorer.statusStopped,
                name: row.sourceName
            )
        }
    }

    private func handleBlacklist(_ row: AnimationExplorerRow) {
        guard let sourceId = row.sourceObjectId else { return }
        if commerceInventoryStore.blacklistAnimationSource(
            sourceObjectId: sourceId,
            sourceName: row.sourceName,
            isAvatar: row.isSourceAvatar
        ) {
            statusMessage = formattedNameLabel(
                L10n.Shell.AnimationExplorer.statusBlacklisted,
                name: row.sourceName
            )
        }
    }

    private func formattedCountLabel(_ key: L10nKey, count: Int) -> String {
        let template = key.localized(in: locale)
        return String(format: template, locale: locale, Int64(count))
    }

    private func formattedNameLabel(_ key: L10nKey, name: String) -> String {
        let template = key.localized(in: locale)
        return String(format: template, locale: locale, name)
    }
}
