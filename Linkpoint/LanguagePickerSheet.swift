// Shared searchable language picker sheet driven by `AppLanguagePillPolicy.pickerPlan`.
// Presented from both the login top-bar globe pill (`login_language_button`)
// and `LanguageSettingsView` (`settings_language_picker_button`).

import SwiftUI

struct LanguagePickerSheet: View {
    let selectedTag: String
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(\.locale) private var locale
    @State private var searchQuery = ""

    private var systemTag: String {
        LanguageResolverValue.systemLanguageCode()
    }

    private var systemDisplayName: String {
        LanguageResolverValue.nativeName(
            LanguageResolverValue.resolve(
                LanguagePreferenceValue.defaultCode,
                systemLanguage: systemTag
            )
        )
    }

    private var plan: AppLanguagePillPolicy.PickerPlan {
        AppLanguagePillPolicy.pickerPlan(
            selectedTag: selectedTag,
            query: searchQuery,
            systemDefaultLabel: L10n.Shell.Language.systemDefault.localized(in: locale),
            systemTag: systemTag,
            systemDisplayName: systemDisplayName
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)

            if plan.rows.isEmpty {
                emptyStateView
            } else {
                languageList
            }
        }
        .frame(maxWidth: CGFloat(plan.maxContentWidthPt), maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.close.key) {
                    dismiss()
                }
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier(plan.closeIdentifier)
            }
        }
        .linkpointSheetChrome(title: L10n.Shell.Language.pickerTitle, showsDismissButton: false)
        .accessibilityIdentifier(plan.sheetIdentifier)
        .presentationDetents([.fraction(CGFloat(plan.detentFraction)), .large])
        .presentationDragIndicator(.visible)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField(
                L10n.Shell.Language.pickerSearchPlaceholder.key,
                text: $searchQuery
            )
            .linkpointFont(.body)
            .autocorrectionDisabled(true)
            #if os(iOS)
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            #endif
                .accessibilityIdentifier(plan.searchIdentifier)

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.linkpointFocusableCircle)
                .accessibilityLabel(L10n.Common.clear.key)
                .accessibilityIdentifier(plan.clearSearchIdentifier)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(
            theme.translucentSurfaceStyle(.ultraThinMaterial, reduceTransparency: reduceTransparency),
            in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium, style: .continuous)
        )
        // Bevel per-field adoption (s2138): the search
        // field's well takes the s2066 text-field bevel
        // host (sunken, rimless, enabled forwarded --
        // this field is never disabled). The s2063 gate
        // keeps every non-skeuomorph pack on the
        // translucent well above unchanged; the overlay
        // is decorative and hit-test-transparent, so
        // entry, clear button, focus, VoiceOver and the
        // 44 pt well height are untouched. Corner is
        // the pack cornerSmall floored at 8 pt, 0 when
        // the pack geometry is rectangular.
        .textFieldWellBevelHost(
            enabled: true,
            isRectangular: theme.layout.cornerSmall == 0,
            cornerSmallPt: theme.layout.cornerSmall)
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "globe")
                .linkpointFont(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L10n.Shell.Language.pickerNoResults.key)
                .linkpointFont(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier(plan.emptyIdentifier)
    }

    private var languageList: some View {
        List {
            ForEach(plan.rows, id: \.accessibilityIdentifier) { row in
                Button {
                    onSelect(row.tag)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            LinkpointSpokenText.text(
                                row.primaryLabel,
                                speechLanguageTag: row.tag.isEmpty
                                    ? LocalePackCatalogPolicy.speechLanguageTag(for: locale)
                                    : row.speechLanguageTag
                            )
                            .linkpointFont(.body)
                            .foregroundStyle(.primary)
                            if let secondary = row.secondaryLabel {
                                LinkpointSpokenText.text(
                                    secondary,
                                    speechLanguageTag: row.speechLanguageTag
                                )
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                        if let checkmark = row.checkmarkSymbolName {
                            Image(systemName: checkmark)
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(
                        maxWidth: .infinity,
                        minHeight: CGFloat(row.minTouchTargetPt),
                        alignment: .leading
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.linkpointFocusable)
                .accessibilityIdentifier(row.accessibilityIdentifier)
                .themedButtonStateSemantics(
                    .menuItem(selected: row.isSelected)
                )
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
        .scrollContentBackground(.hidden)
    }
}
