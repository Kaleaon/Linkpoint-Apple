// ScriptDebugConsoleView.swift — Tabbed Script Debug Console for runtime
// LSL `CHAT_TYPE_DEBUG_MSG` output and optional `llOwnerSay` messages.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// Tabbed runtime LSL Script Debug Console reachable from the Diagnostics hub
/// and from `LSLEditorSheetView`.
struct ScriptDebugConsoleView: View {
    var embeddedInNavigationStack: Bool = false
    /// Docked-host close (cycle 1108); nil in sheet/navigation hosts,
    /// which keep their own dismissal. When set, the action bar gains
    /// a Done close button so the non-modal dock can be left directly.
    var onClose: (() -> Void)? = nil

    @Environment(ScriptDebugStore.self) private var scriptDebugStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    @State private var copiedFeedbackVisible = false

    private var hideLocation: Bool {
        RlvaUiGateDecision.decide(store: commerceInventoryStore.rlvaRestrictions).hideLocation
    }

    private var activeEntries: [ScriptDebugEntry] {
        scriptDebugStore.entries(for: scriptDebugStore.selectedObjectId)
    }

    private var ownerSayBinding: Binding<Bool> {
        Binding(
            get: { scriptDebugStore.routeOwnerSayToConsole },
            set: { scriptDebugStore.routeOwnerSayToConsole = $0 }
        )
    }

    var body: some View {
        Group {
            if embeddedInNavigationStack {
                consoleBody
                    .linkpointSheetChrome(
                        title: L10n.Shell.ScriptDebug.consoleTitle,
                        embeddedInNavigationStack: true,
                        showsDismissButton: false
                    )
            } else {
                consoleBody
                    .linkpointSheetChrome(
                        title: L10n.Shell.ScriptDebug.consoleTitle,
                        embeddedInNavigationStack: false,
                        showsDismissButton: false
                    )
                    .presentationDetents([.medium, .large])
            }
        }
        .onAppear {
            scriptDebugStore.setConsoleVisible(true)
        }
        .onDisappear {
            scriptDebugStore.setConsoleVisible(false)
        }
    }

    private var consoleBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !scriptDebugStore.capabilities.scriptDebugStream {
                // c1188: ThemedInline
                // adoption; script-debug
                // unavailable banner
                // -> .warning assertive,
                // override kept, no
                // bottom action,
                // incumbent default
                // .footnote explicit,
                // identifier kept.
                let scriptDebugUnavailablePlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .warning,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: L10n.Shell.ScriptDebug.unavailableBanner.localized(in: locale),
                    tone: scriptDebugUnavailablePlan.tone,
                    announcementOverride:
                        scriptDebugUnavailablePlan
                        .announcementOverride,
                    font: .footnote
                )
                .padding(.horizontal)
                .accessibilityIdentifier("script_debug_unavailable_banner")
            }

            tabStrip

            actionBar
                .padding(.horizontal)

            AccessibleSwitchRow(
                title: L10n.Shell.ScriptDebug.routeOwnerSayTitle.localized(in: locale),
                isOn: ownerSayBinding,
                summary: L10n.Shell.ScriptDebug.routeOwnerSaySummary.localized(in: locale),
                accessibilityIdentifier: "script_debug_route_owner_say_toggle"
            )
            .padding(.horizontal)

            if copiedFeedbackVisible {
                // s2128: ThemedInline
                // adoption; script-debug
                // copied notice
                // -> .status neutral
                // polite, no override,
                // no bottom action,
                // incumbent default
                // .footnote explicit,
                // identifier kept.
                let scriptDebugCopiedPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .status,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: L10n.Shell.ScriptDebug.copiedNotice.localized(in: locale),
                    tone: scriptDebugCopiedPlan.tone,
                    announcementOverride:
                        scriptDebugCopiedPlan
                        .announcementOverride,
                    font: .footnote
                )
                .padding(.horizontal)
                .accessibilityIdentifier("script_debug_copied_banner")
            }

            Divider()

            logList
        }
        .padding(.vertical, 8)
    }

    private var tabStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                tabButton(
                    title: "\(L10n.Shell.ScriptDebug.allTab.localized(in: locale)) (\(scriptDebugStore.visibleEntries.count))",
                    selected: scriptDebugStore.selectedObjectId == nil,
                    accessibilityId: "script_debug_tab_all"
                ) {
                    scriptDebugStore.selectedObjectId = nil
                }

                ForEach(scriptDebugStore.objectTabs) { tab in
                    tabButton(
                        title: "\(tab.displayTitle(hideLocation: hideLocation)) (\(tab.entryCount))",
                        selected: scriptDebugStore.selectedObjectId == tab.id,
                        accessibilityId: "script_debug_tab_\(tab.id.uuidString.lowercased())"
                    ) {
                        scriptDebugStore.selectedObjectId = tab.id
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private func tabButton(
        title: String,
        selected: Bool,
        accessibilityId: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .linkpointFont(.caption)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .background(
                    selected
                        ? theme.scheme.primary.color.opacity(0.2)
                        : Color.secondary.opacity(0.12),
                    in: Capsule()
                )
                .foregroundStyle(selected ? theme.scheme.primary.color : .primary)
        }
        .buttonStyle(.linkpointFocusableCapsule)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(accessibilityId)
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button {
                let text = scriptDebugStore.exportText(
                    for: scriptDebugStore.selectedObjectId,
                    hideLocation: hideLocation
                )
                guard !text.isEmpty else { return }
                copyToPasteboard(text)
                copiedFeedbackVisible = true
            } label: {
                Label(L10n.Shell.ScriptDebug.copyAction.key, systemImage: "doc.on.doc")
                    .linkpointFont(.subheadline)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            }
            .buttonStyle(.bordered)
            .disabled(activeEntries.isEmpty)
            .accessibilityIdentifier("script_debug_copy_button")

            Button(role: .destructive) {
                scriptDebugStore.clear(objectId: scriptDebugStore.selectedObjectId)
                copiedFeedbackVisible = false
            } label: {
                Label(L10n.Shell.ScriptDebug.clearAction.key, systemImage: "trash")
                    .linkpointFont(.subheadline)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            }
            .buttonStyle(.bordered)
            .disabled(activeEntries.isEmpty)
            .accessibilityIdentifier("script_debug_clear_button")

            Spacer()

            if let onClose {
                Button(action: onClose) {
                    Label(L10n.Shell.Common.done.key, systemImage: "xmark")
                        .linkpointFont(.subheadline)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("script_debug_close_button")
            }
        }
    }

    @ViewBuilder
    private var logList: some View {
        if activeEntries.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "ladybug")
                    .linkpointFont(.title2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(L10n.Shell.ScriptDebug.emptyState.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
            .accessibilityIdentifier("script_debug_empty_state")
        } else {
            List {
                ForEach(activeEntries) { entry in
                    entryRow(entry)
                }
            }
            .listStyle(.plain)
            .linkpointFormSurface()
            .accessibilityIdentifier("script_debug_entries_list")
        }
    }

    private func entryRow(_ entry: ScriptDebugEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(formatTimestamp(entry.timestampMs))
                    .linkpointMonospacedFont(.caption2)
                    .foregroundStyle(.secondary)
                Text(entry.objectName)
                    .linkpointFont(.caption)
                    .foregroundStyle(.primary)
                if let coords = entry.coordinates {
                    Text(coords.formatted(hideLocation: hideLocation))
                        .linkpointMonospacedFont(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if entry.isOwnerSay {
                    Text(L10n.Shell.ScriptDebug.ownerSayBadge.key)
                        .linkpointMonospacedFont(.caption2)
                        .foregroundStyle(theme.scheme.primary.color)
                }
            }
            Text(entry.message)
                .linkpointMonospacedFont(.caption)
                .foregroundStyle(entry.isOwnerSay ? .primary : theme.scheme.error.color)
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
    }

    private func formatTimestamp(_ timestampMs: Int64) -> String {
        let date = Date(timeIntervalSince1970: Double(timestampMs) / 1000.0)
        return date.formatted(date: .omitted, time: .standard)
    }

    private func copyToPasteboard(_ text: String) {
        #if canImport(UIKit)
            UIPasteboard.general.string = text
        #elseif canImport(AppKit)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
