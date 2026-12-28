// Linkpoint for iOS — Live Debug Settings inspector view.
//
// Presents `DebugSettingsRegistry` with live substring search over key names
// and descriptions, a "Show changed only" filter, category filter chips,
// clear per-row scope badges ("All accounts" vs "Active account"), modified
// indicators, typed inline editors (Bool, Int, Double, String, Choice) with
// immediate persistence, and one-tap "Reset to default" actions.
//
// Adopts `CompactHeaderFoldPolicy.shouldStackDebugFilterToggle` and
// `CompactHeaderFoldPolicy.shouldStackDebugSettingValue` for compact widths
// and large Dynamic Type sizes, while honoring 44 pt minimum touch targets.

import SwiftUI

struct DebugSettingsView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var embeddedInNavigationStack: Bool = false
    var defaults: UserDefaults = .standard

    @State private var searchQuery: String = ""
    @State private var showChangedOnly: Bool = false
    @State private var selectedCategory: DebugSettingCategory?
    @State private var revision: Int = 0
    @State private var availableWidthPt: Double?

    private var accountContext: DebugSettingAccountContext? {
        guard let active = lifecycleStore.activeDraftAccount else { return nil }
        return DebugSettingAccountContext(
            gridKey: active.gridKey,
            accountName: active.name
        )
    }

    private var effectiveFontScale: Double {
        switch dynamicTypeSize {
        case .xSmall: return 0.82
        case .small: return 0.88
        case .medium: return 0.94
        case .large: return 1.0
        case .xLarge: return 1.12
        case .xxLarge: return 1.24
        case .xxxLarge: return 1.35
        case .accessibility1: return 1.60
        case .accessibility2: return 1.85
        case .accessibility3: return 2.15
        case .accessibility4: return 2.45
        case .accessibility5: return 2.80
        @unknown default: return 1.0
        }
    }

    private var shouldStackFilterControls: Bool {
        CompactHeaderFoldPolicy.shouldStackDebugFilterToggle(
            availableWidthPt: availableWidthPt,
            effectiveFontScale: effectiveFontScale
        )
    }

    private var shouldStackSettingValue: Bool {
        CompactHeaderFoldPolicy.shouldStackDebugSettingValue(
            availableWidthPt: availableWidthPt,
            effectiveFontScale: effectiveFontScale
        )
    }

    private var filteredSettings: [DebugSettingDefinition] {
        _ = revision
        return DebugSettingsRegistry.filteredSettings(
            query: searchQuery,
            showChangedOnly: showChangedOnly,
            category: selectedCategory,
            defaults: defaults,
            account: accountContext
        )
    }

    private var modifiedCount: Int {
        _ = revision
        return DebugSettingsRegistry.modifiedCount(
            defaults: defaults,
            account: accountContext
        )
    }

    var body: some View {
        inspectorList
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { availableWidthPt = Double(proxy.size.width) }
                        .onChange(of: proxy.size.width) { _, newWidth in
                            availableWidthPt = Double(newWidth)
                        }
                }
            )
            .linkpointSheetChrome(
                title: L10n.Shell.DebugSettings.screenTitle,
                dismissLabel: L10n.Shell.Common.done,
                embeddedInNavigationStack: embeddedInNavigationStack
            )
            .accessibilityIdentifier("debug_settings_view")
    }

    private var inspectorList: some View {
        List {
            filterHeaderSection

            if filteredSettings.isEmpty {
                emptyStateSection
            } else {
                Section {
                    ForEach(filteredSettings) { setting in
                        DebugSettingInspectorRow(
                            setting: setting,
                            defaults: defaults,
                            account: accountContext,
                            revision: revision,
                            stackValueBelowKey: shouldStackSettingValue,
                            onDidMutate: { revision &+= 1 }
                        )
                    }
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .searchable(
            text: $searchQuery,
            prompt: L10n.Shell.DebugSettings.searchPrompt.key
        )
    }

    private var filterHeaderSection: some View {
        Section {
            if shouldStackFilterControls {
                VStack(alignment: .leading, spacing: 10) {
                    categoryChipStrip
                    changedOnlyToggle
                }
                .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 12) {
                        categoryChipStrip
                        summaryBadge
                    }
                    changedOnlyToggle
                }
                .padding(.vertical, 4)
            }

            if shouldStackFilterControls {
                HStack {
                    summaryBadge
                    Spacer()
                }
                .frame(minHeight: 44)
            }

            if accountContext == nil {
                Text(L10n.Shell.DebugSettings.signInRequiredNote.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.extra.mutedOnSurface.color)
                    .frame(minHeight: 44, alignment: .leading)
                    .accessibilityIdentifier("debug_settings_signin_note")
            }
        }
    }

    private var summaryBadge: some View {
        let label = modifiedCount > 0
            ? L10n.Shell.DebugSettings.summaryModifiedCount.formatted(
                in: locale,
                ["count": "\(modifiedCount)"]
            )
            : L10n.Shell.DebugSettings.summaryAllDefault.localized(in: locale)
        return Text(label)
            .linkpointFont(.caption, weight: .semibold)
            .foregroundStyle(
                modifiedCount > 0
                    ? theme.extra.warn.color
                    : theme.extra.mutedOnSurface.color
            )
            .accessibilityIdentifier("debug_settings_modified_summary")
    }

    private var changedOnlyToggle: some View {
        AccessibleSwitchRow(
            title: L10n.Shell.DebugSettings.showChangedOnly.localized(in: locale),
            isOn: $showChangedOnly,
            summary: L10n.Shell.DebugSettings.showChangedOnlySummary.localized(in: locale)
        )
        .frame(minHeight: 44)
        .accessibilityIdentifier("debug_settings_changed_only_toggle")
    }

    private var categoryChipStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryChip(
                    title: L10n.Shell.DebugSettings.categoryAll.localized(in: locale),
                    isSelected: selectedCategory == nil,
                    accessibilityId: "debug_settings_category_all"
                ) {
                    selectedCategory = nil
                }

                ForEach(DebugSettingCategory.allCases, id: \.self) { category in
                    categoryChip(
                        title: categoryTitle(category),
                        isSelected: selectedCategory == category,
                        accessibilityId: "debug_settings_category_\(category.rawValue)"
                    ) {
                        selectedCategory = (selectedCategory == category) ? nil : category
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func categoryChip(
        title: String,
        isSelected: Bool,
        accessibilityId: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .linkpointFont(.caption, weight: isSelected ? .semibold : .regular)
                .foregroundStyle(
                    isSelected
                        ? theme.scheme.onPrimary.color
                        : theme.scheme.onSurface.color
                )
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(
                    Capsule()
                        .fill(
                            isSelected
                                ? theme.scheme.primary.color
                                : theme.scheme.surfaceContainerHigh.color
                        )
                )
        }
        .buttonStyle(.linkpointFocusableRectangle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(accessibilityId)
    }

    private var emptyStateSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(
                    showChangedOnly && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? L10n.Shell.DebugSettings.emptyModifiedTitle.key
                        : L10n.Shell.DebugSettings.emptySearchTitle.key
                )
                .linkpointFont(.headline)
                .foregroundStyle(theme.scheme.onSurface.color)

                Text(
                    showChangedOnly && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? L10n.Shell.DebugSettings.emptyModifiedMessage.key
                        : L10n.Shell.DebugSettings.emptySearchMessage.key
                )
                .linkpointFont(.footnote)
                .foregroundStyle(theme.extra.mutedOnSurface.color)
            }
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("debug_settings_empty_state")
        }
    }

    private func categoryTitle(_ category: DebugSettingCategory) -> String {
        switch category {
        case .rendering:
            return L10n.Shell.DebugSettings.categoryRendering.localized(in: locale)
        case .hud:
            return L10n.Shell.DebugSettings.categoryHud.localized(in: locale)
        case .cameraAndInput:
            return L10n.Shell.DebugSettings.categoryCameraInput.localized(in: locale)
        case .cacheAndStreaming:
            return L10n.Shell.DebugSettings.categoryCacheStreaming.localized(in: locale)
        case .privacyAndSafety:
            return L10n.Shell.DebugSettings.categoryPrivacySafety.localized(in: locale)
        case .workspace:
            return L10n.Shell.DebugSettings.categoryWorkspace.localized(in: locale)
        }
    }
}

private struct DebugSettingInspectorRow: View {
    let setting: DebugSettingDefinition
    let defaults: UserDefaults
    let account: DebugSettingAccountContext?
    let revision: Int
    let stackValueBelowKey: Bool
    let onDidMutate: () -> Void

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    private var currentValue: DebugSettingValue {
        _ = revision
        return setting.read(defaults: defaults, account: account)
    }

    private var isModified: Bool {
        _ = revision
        return setting.isModified(defaults: defaults, account: account)
    }

    private var isEditable: Bool {
        setting.scope == .global || account != nil
    }

    private var scopeLabel: String {
        switch setting.scope {
        case .global:
            return L10n.Shell.DebugSettings.scopeAllAccounts.localized(in: locale)
        case .perAccount:
            return L10n.Shell.DebugSettings.scopeActiveAccount.localized(in: locale)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerSection

            Text(setting.description)
                .linkpointFont(.footnote)
                .foregroundStyle(theme.extra.mutedOnSurface.color)

            editorControl
                .disabled(!isEditable)

            HStack(spacing: 8) {
                Text(
                    L10n.Shell.DebugSettings.defaultValueLabel.formatted(
                        in: locale,
                        ["value": setting.defaultValue.formattedValue]
                    )
                )
                .linkpointMonospacedFont(.caption2)
                .foregroundStyle(theme.extra.mutedOnSurface.color)

                Spacer()

                if isModified {
                    Button {
                        setting.reset(defaults: defaults, account: account)
                        onDidMutate()
                    } label: {
                        Text(L10n.Shell.DebugSettings.resetToDefault.key)
                            .linkpointFont(.caption, weight: .semibold)
                            .frame(minHeight: 44)
                            .padding(.horizontal, 10)
                    }
                    .buttonStyle(.bordered)
                    .tint(theme.extra.warn.color)
                    .disabled(!isEditable)
                    .accessibilityIdentifier("debug_setting_reset_\(setting.key)")
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityIdentifier("debug_setting_row_\(setting.key)")
    }

    @ViewBuilder
    private var headerSection: some View {
        if stackValueBelowKey {
            VStack(alignment: .leading, spacing: 4) {
                keyTitleView
                badgesRow
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                keyTitleView
                Spacer(minLength: 8)
                badgesRow
            }
        }
    }

    private var keyTitleView: some View {
        HStack(spacing: 4) {
            if isModified {
                Text("*")
                    .linkpointMonospacedFont(.subheadline, weight: .bold)
                    .foregroundStyle(theme.extra.warn.color)
                    .accessibilityHidden(true)
            }
            Text(setting.key)
                .linkpointMonospacedFont(.subheadline, weight: .semibold)
                .foregroundStyle(theme.scheme.onSurface.color)
                .lineLimit(2)
        }
    }

    private var badgesRow: some View {
        HStack(spacing: 6) {
            Text(scopeLabel)
                .linkpointFont(.caption2, weight: .medium)
                .foregroundStyle(
                    setting.scope == .perAccount
                        ? theme.scheme.primary.color
                        : theme.extra.mutedOnSurface.color
                )
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(theme.scheme.surfaceContainerHigh.color)
                )
                .accessibilityIdentifier("debug_setting_scope_\(setting.key)")

            if isModified {
                Text(L10n.Shell.DebugSettings.modifiedBadge.key)
                    .linkpointFont(.caption2, weight: .semibold)
                    .foregroundStyle(theme.extra.warn.color)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .strokeBorder(theme.extra.warn.color, lineWidth: 1)
                    )
                    .accessibilityIdentifier("debug_setting_modified_\(setting.key)")
            }
        }
    }

    @ViewBuilder
    private var editorControl: some View {
        switch setting.valueType {
        case .bool:
            let binding = Binding<Bool>(
                get: {
                    if case .bool(let flag) = currentValue { return flag }
                    return false
                },
                set: { next in
                    if setting.write(.bool(next), defaults: defaults, account: account) {
                        onDidMutate()
                    }
                }
            )
            AccessibleSwitchRow(
                title: currentValue.formattedValue,
                isOn: binding
            )
            .frame(minHeight: 44)
            .accessibilityIdentifier("debug_setting_editor_\(setting.key)")

        case .int(let minVal, let maxVal, let step):
            let currentInt: Int = {
                if case .int(let number) = currentValue { return number }
                return 0
            }()
            let binding = Binding<Int>(
                get: { currentInt },
                set: { next in
                    if setting.write(.int(next), defaults: defaults, account: account) {
                        onDidMutate()
                    }
                }
            )
            Stepper(
                value: binding,
                in: (minVal ?? Int.min) ... (maxVal ?? Int.max),
                step: max(1, step)
            ) {
                Text("\(currentInt)")
                    .linkpointMonospacedFont(.body)
                    .foregroundStyle(theme.scheme.onSurface.color)
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("debug_setting_editor_\(setting.key)")

        case .double(let minVal, let maxVal, let step):
            let currentDouble: Double = {
                if case .double(let number) = currentValue { return number }
                return 0
            }()
            let binding = Binding<Double>(
                get: { currentDouble },
                set: { next in
                    if setting.write(.double(next), defaults: defaults, account: account) {
                        onDidMutate()
                    }
                }
            )
            if let minVal, let maxVal {
                Stepper(
                    value: binding,
                    in: minVal ... maxVal,
                    step: step
                ) {
                    Text(String(format: "%.2f", currentDouble))
                        .linkpointMonospacedFont(.body)
                        .foregroundStyle(theme.scheme.onSurface.color)
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("debug_setting_editor_\(setting.key)")
            } else {
                Stepper(value: binding, step: step) {
                    Text(String(format: "%.2f", currentDouble))
                        .linkpointMonospacedFont(.body)
                        .foregroundStyle(theme.scheme.onSurface.color)
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("debug_setting_editor_\(setting.key)")
            }

        case .string:
            let binding = Binding<String>(
                get: {
                    if case .string(let text) = currentValue { return text }
                    return ""
                },
                set: { next in
                    if setting.write(.string(next), defaults: defaults, account: account) {
                        onDidMutate()
                    }
                }
            )
            TextField(setting.key, text: binding)
                .linkpointMonospacedFont(.body)
                .textFieldStyle(.roundedBorder)
                .frame(minHeight: 44)
                .accessibilityIdentifier("debug_setting_editor_\(setting.key)")

        case .choice(let options):
            let binding = Binding<String>(
                get: {
                    if case .choice(let selected) = currentValue { return selected }
                    return options.first?.value ?? ""
                },
                set: { next in
                    if setting.write(.choice(next), defaults: defaults, account: account) {
                        onDidMutate()
                    }
                }
            )
            Picker(setting.key, selection: binding) {
                ForEach(options, id: \.value) { option in
                    Text(option.label).tag(option.value)
                }
            }
            .pickerStyle(.menu)
            .frame(minHeight: 44, alignment: .leading)
            .accessibilityIdentifier("debug_setting_editor_\(setting.key)")
        }
    }
}
