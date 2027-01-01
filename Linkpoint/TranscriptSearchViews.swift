// TranscriptSearchViews.swift — shared SwiftUI inline transcript search bar,
// header toggle button, and IM inbox filter controls across iOS, macOS, and
// visionOS (mirroring Android TranscriptSearch.kt).

import SwiftUI

/// Header toggle button for opening or closing inline transcript search.
/// Enforces a 48x48 pt minimum touch target, binds `Cmd+F`, and exposes
/// localized accessibility labels and selected state.
struct TranscriptSearchHeaderButton: View {
    @Environment(\.linkpointTheme) private var theme
    let isOpen: Bool
    let accessibilityIdentifierPrefix: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "magnifyingglass")
                .linkpointFont(.body)
                .foregroundStyle(isOpen ? theme.scheme.primary.color : theme.scheme.onSurfaceVariant.color)
                .frame(minWidth: 48, minHeight: 48)
                .background(
                    isOpen
                        ? theme.scheme.primaryContainer.color.opacity(0.45)
                        : Color.clear
                )
                .clipShape(Circle())
        }
        .buttonStyle(.linkpointFocusableCircle)
        .keyboardShortcut("f", modifiers: .command)
        .accessibilityLabel(
            isOpen
                ? L10n.Shell.Chat.inlineSearchCloseA11y.key
                : L10n.Shell.Chat.inlineSearchOpenA11y.key
        )
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityIdentifier("\(accessibilityIdentifierPrefix)_search_toggle")
    }
}

/// Collapsible inline search bar rendered above a live chat transcript.
/// Supports query entry, `1 / N` match counter, wrapping Previous/Next
/// navigation, `Return` / `Shift+Return` stepping, `Escape` dismissal,
/// polite VoiceOver match announcements, and optional older-log handoff.
struct InlineTranscriptSearchBar: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let isOpen: Bool
    let query: String
    let activeMatchIndex: Int
    let totalMatches: Int
    let accessibilityIdentifierPrefix: String
    let onQueryChange: (String) -> Void
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onClose: () -> Void
    var onSearchOlderLogs: (() -> Void)?

    @FocusState private var queryFocused: Bool

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasQuery: Bool {
        !trimmedQuery.isEmpty
    }

    private var hasMatches: Bool {
        totalMatches > 0
    }

    private var counterText: String {
        TranscriptSearchEngine.formatMatchCounter(
            activeIndex: activeMatchIndex,
            totalMatches: totalMatches
        )
    }

    private var statusAnnouncement: String? {
        guard isOpen, hasQuery else { return nil }
        if !hasMatches {
            return L10n.Shell.Chat.inlineSearchNoMatches.localized(in: locale)
        }
        return L10n.Shell.Chat.inlineSearchMatchAnnouncement.formatted(
            in: locale,
            values: [
                "current": "\(activeMatchIndex + 1)",
                "total": "\(totalMatches)",
            ]
        )
    }

    var body: some View {
        if isOpen {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    searchInputField

                    Text(verbatim: counterText)
                        .linkpointFont(.caption)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityIdentifier("\(accessibilityIdentifierPrefix)_search_counter")

                    Button(action: onPrevious) {
                        Image(systemName: "chevron.up")
                            .linkpointFont(.body)
                            .frame(minWidth: 48, minHeight: 48)
                    }
                    .buttonStyle(.linkpointFocusableCircle)
                    .disabled(!hasMatches)
                    .foregroundStyle(
                        hasMatches
                            ? theme.scheme.onSurface.color
                            : theme.scheme.onSurfaceVariant.color.opacity(0.45)
                    )
                    .accessibilityLabel(L10n.Shell.Chat.inlineSearchPrevA11y.key)
                    .accessibilityIdentifier("\(accessibilityIdentifierPrefix)_search_prev")

                    Button(action: onNext) {
                        Image(systemName: "chevron.down")
                            .linkpointFont(.body)
                            .frame(minWidth: 48, minHeight: 48)
                    }
                    .buttonStyle(.linkpointFocusableCircle)
                    .disabled(!hasMatches)
                    .foregroundStyle(
                        hasMatches
                            ? theme.scheme.onSurface.color
                            : theme.scheme.onSurfaceVariant.color.opacity(0.45)
                    )
                    .accessibilityLabel(L10n.Shell.Chat.inlineSearchNextA11y.key)
                    .accessibilityIdentifier("\(accessibilityIdentifierPrefix)_search_next")

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .linkpointFont(.body)
                            .frame(minWidth: 48, minHeight: 48)
                    }
                    .buttonStyle(.linkpointFocusableCircle)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .accessibilityLabel(L10n.Shell.Chat.inlineSearchCloseA11y.key)
                    .accessibilityIdentifier("\(accessibilityIdentifierPrefix)_search_close")
                }

                if let onSearchOlderLogs {
                    Button(action: onSearchOlderLogs) {
                        Label(
                            L10n.Shell.Chat.inlineSearchOlderLogs.key,
                            systemImage: "doc.text.magnifyingglass"
                        )
                        .linkpointFont(.subheadline)
                        .foregroundStyle(theme.scheme.primary.color)
                        .frame(minHeight: 48)
                    }
                    .buttonStyle(.linkpointFocusable)
                    .accessibilityIdentifier("\(accessibilityIdentifierPrefix)_search_older_logs")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(theme.scheme.surfaceContainerLow.color)
            .overlay(alignment: .bottom) {
                Divider()
            }
            .linkpointPoliteStatus(statusAnnouncement, announceInitial: false)
            .accessibilityIdentifier("\(accessibilityIdentifierPrefix)_search_bar")
            .onAppear {
                queryFocused = true
            }
            .onKeyPress(.escape) {
                onClose()
                return .handled
            }
        }
    }

    private var searchInputField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .linkpointFont(.subheadline)
                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                .accessibilityHidden(true)

            queryTextField

            if !query.isEmpty {
                Button {
                    onQueryChange("")
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .linkpointFont(.subheadline)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .frame(minWidth: 48, minHeight: 48)
                }
                .buttonStyle(.linkpointFocusableCircle)
                .accessibilityLabel(L10n.Shell.Chat.inlineSearchClearA11y.key)
                .accessibilityIdentifier("\(accessibilityIdentifierPrefix)_search_clear")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, query.isEmpty ? 10 : 0)
        .frame(minHeight: 48)
        .background(theme.scheme.surfaceContainerHigh.color)
        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
        // Bevel per-field adoption (c1202):
        // the inline transcript search well
        // takes the s2066 text-field bevel
        // host (sunken, rimless, enabled
        // forwarded -- this field is never
        // disabled), following s2138-s2145
        // and c1201. The s2063 gate keeps
        // every non-skeuomorph pack on the
        // surfaceContainerHigh well above
        // unchanged; the overlay is
        // decorative and
        // hit-test-transparent, so entry,
        // the clear button, focus, a11y
        // label and identifier, the stroke
        // overlay below, and the 48 pt
        // minimum height are untouched.
        // Corner is the pack cornerSmall
        // floored at 8 pt, 0 when the pack
        // geometry is rectangular.
        .textFieldWellBevelHost(
            enabled: true,
            isRectangular: theme.layout.cornerSmall == 0,
            cornerSmallPt: theme.layout.cornerSmall)
        .overlay(
            RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                .stroke(
                    hasQuery ? theme.scheme.secondary.color : theme.scheme.outlineVariant.color,
                    lineWidth: 1
                )
        )
    }

    @ViewBuilder
    private var queryTextField: some View {
        let baseField = TextField(
            L10n.Shell.Chat.inlineSearchPlaceholder.key,
            text: Binding(
                get: { query },
                set: { onQueryChange($0) }
            )
        )
        .linkpointFont(.body)
        .textFieldStyle(.plain)
        .focusEffectDisabled()
        .focused($queryFocused)
        .linkpointFocusRing(isFocused: queryFocused)
        .autocorrectionDisabled()
        .submitLabel(.search)
        .onSubmit {
            if hasMatches {
                onNext()
            }
        }
        .onKeyPress(keys: [.return]) { press in
            guard hasMatches else { return .ignored }
            if press.modifiers.contains(.shift) {
                onPrevious()
            } else {
                onNext()
            }
            return .handled
        }
        .onKeyPress(.escape) {
            onClose()
            return .handled
        }
        .accessibilityLabel(L10n.Shell.Chat.inlineSearchPlaceholder.key)
        .accessibilityIdentifier("\(accessibilityIdentifierPrefix)_search_input")

        #if os(iOS)
            baseField.textInputAutocapitalization(.never)
        #else
            baseField
        #endif
    }
}

/// Filter bar rendered at the top of `ImConversationListView` to filter 1:1 IM
/// threads, active conferences, and pending conference invitations in real time.
struct ImInboxFilterBar: View {
    @Environment(\.linkpointTheme) private var theme
    @Binding var query: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .linkpointFont(.subheadline)
                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                .accessibilityHidden(true)

            filterTextField

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .linkpointFont(.subheadline)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .frame(minWidth: 48, minHeight: 48)
                }
                .buttonStyle(.linkpointFocusableCircle)
                .accessibilityLabel(L10n.Shell.Chat.imInboxFilterClearA11y.key)
                .accessibilityIdentifier("im_inbox_search_clear")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, query.isEmpty ? 12 : 0)
        .frame(minHeight: 48)
        .background(theme.scheme.surfaceContainerHigh.color)
        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
        // Bevel per-field adoption
        // (s2146): the IM inbox filter
        // well takes the s2066
        // text-field bevel host
        // (sunken, rimless, enabled
        // forwarded -- this field is
        // never disabled), following
        // s2138-s2145, c1201 and c1202.
        // The s2063 gate keeps every
        // non-skeuomorph pack on the
        // surfaceContainerHigh well
        // above unchanged; the overlay
        // is decorative and
        // hit-test-transparent, so
        // entry, the clear button,
        // focus, a11y label and
        // identifier, the stroke
        // overlay below, and the
        // 48 pt minimum height are
        // untouched. Corner is the
        // pack cornerSmall floored at
        // 8 pt, 0 when the pack
        // geometry is rectangular.
        .textFieldWellBevelHost(
            enabled: true,
            isRectangular: theme.layout.cornerSmall == 0,
            cornerSmallPt: theme.layout.cornerSmall)
        .overlay(
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var filterTextField: some View {
        let baseField = TextField(
            L10n.Shell.Chat.imInboxFilterPlaceholder.key,
            text: $query
        )
        .linkpointFont(.body)
        .textFieldStyle(.plain)
        .focusEffectDisabled()
        .focused($isFocused)
        .linkpointFocusRing(isFocused: isFocused)
        .autocorrectionDisabled()
        .submitLabel(.search)
        .accessibilityLabel(L10n.Shell.Chat.imInboxFilterPlaceholder.key)
        .accessibilityIdentifier("im_inbox_search_input")

        #if os(iOS)
            baseField.textInputAutocapitalization(.never)
        #else
            baseField
        #endif
    }
}

/// Empty-state view displayed in `ImConversationListView` when a non-blank
/// inbox filter excludes every 1:1 IM thread, conference, and invitation.
struct ImInboxEmptyFilterState: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let query: String
    let onReset: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(
                L10n.Shell.Chat.imInboxFilterEmpty.formatted(
                    in: locale,
                    values: ["query": query.trimmingCharacters(in: .whitespacesAndNewlines)]
                )
            )
            .linkpointFont(.body)
            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            .multilineTextAlignment(.center)

            Button(action: onReset) {
                Text(L10n.Shell.Chat.imInboxFilterReset.key)
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                    .frame(minHeight: 48)
                    .padding(.horizontal, 16)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("im_inbox_filter_reset_button")
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 24)
        .accessibilityIdentifier("im_inbox_empty_filter_state")
    }
}
