// Linkpoint for iOS — Native SwiftUI Gesture Editor sheet matching Firestorm
// `floater_preview_gesture.xml` and `llpreviewgesture.cpp`.
//
// Supports fetching and parsing existing v2 gesture assets via `ViewerAsset`,
// editing description, chat trigger, replace-with text, active state, and
// ordered Animation, Sound, Chat, and Wait steps, previewing playback, and
// saving in place via `UpdateGestureAgentInventory`.

import Foundation
import SwiftUI

/// Wait-step seconds in the active UI locale (Android cc831aae:
/// the gesture-editor wait dialog formats and parses its seconds
/// field with the in-app locale, not the device default). iOS
/// formatted the editable field en_US_POSIX and parsed with
/// `Double(_:)`, so a de_DE user saw "1.50" and typing "1,5"
/// silently failed; the preview readout formatted with no locale
/// at all (device locale). Field text keeps two decimals; parse
/// accepts the locale decimal separator or a pasted "." (never
/// both - ambiguous grouping), rejects negative/non-finite.
enum GestureWaitSecondsFormatter {
    static func fieldText(_ seconds: Double, locale: Locale) -> String {
        String(
            format: "%.2f", locale: locale,
            seconds.isFinite ? seconds : 0
        )
    }

    static func previewText(_ seconds: Double, locale: Locale) -> String {
        String(
            format: "%.1f", locale: locale,
            seconds.isFinite ? seconds : 0
        )
    }

    static func parse(_ raw: String, locale: Locale) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let separator = locale.decimalSeparator ?? "."
        var normalized = trimmed
        if separator != "." {
            let hasSeparator = trimmed.contains(separator)
            let hasDot = trimmed.contains(".")
            if hasSeparator && hasDot { return nil }
            if hasSeparator {
                normalized = trimmed.replacingOccurrences(
                    of: separator, with: "."
                )
            }
        }
        guard let value = Double(normalized),
              value.isFinite, value >= 0 else { return nil }
        return value
    }
}

/// Native SwiftUI Gesture Editor for creating and editing Second Life v2 gestures.
struct GestureEditorSheetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore

    let item: InventoryItemInfo
    let initialDocument: GestureAsset?
    let onSaved: () -> Void

    @State private var descriptionText: String
    @State private var document: GestureAsset
    @State private var isLoading = false
    @State private var isSaving = false
    @State private var hasUnsavedChanges = false
    @State private var statusMessage: String?
    @State private var statusRole: AccessibleStatusBannerRole = .status
    @State private var loadError: String?
    @State private var previewTask: Task<Void, Never>?

    init(
        item: InventoryItemInfo,
        initialDocument: GestureAsset? = nil,
        onSaved: @escaping () -> Void = {}
    ) {
        self.item = item
        self.initialDocument = initialDocument
        self.onSaved = onSaved
        self._descriptionText = State(initialValue: item.description)
        self._document = State(initialValue: initialDocument ?? .empty)
    }

    private var isActiveBinding: Binding<Bool> {
        Binding(
            get: { commerceInventoryStore.isGestureActive(itemId: item.id) },
            set: { newValue in
                commerceInventoryStore.setGestureActive(itemId: item.id, active: newValue) { error in
                    if let error {
                        statusRole = .error
                        statusMessage = error.localizedDescription
                    } else {
                        syncTriggerToChatStore(isActive: newValue)
                        statusRole = .status
                        statusMessage = newValue
                            ? "Activated gesture “\(item.name)”."
                            : "Deactivated gesture “\(item.name)”."
                    }
                }
            }
        )
    }

    private var rlvaBlockedNotice: String? {
        RlvaUiGateDecision.inventoryBlockedNotice(
            store: commerceInventoryStore.rlvaRestrictions,
            locale: locale
        )
    }

    private var canSave: Bool {
        rlvaBlockedNotice == nil
            && !isLoading
            && !isSaving
            && item.canOwnerModify
            && commerceInventoryStore.hasUpdateGestureCapability
    }

    private var shortcutModifierBinding: Binding<Int> {
        Binding(
            get: { document.mask },
            set: { newValue in
                guard newValue != document.mask else { return }
                document.mask = newValue
                hasUnsavedChanges = true
            }
        )
    }

    private var shortcutKeyBinding: Binding<Int> {
        Binding(
            get: { document.key },
            set: { newValue in
                guard newValue != document.key else { return }
                document.key = newValue
                if newValue == GestureShortcutKey.none.rawValue {
                    document.mask = GestureShortcutModifier.none.rawValue
                }
                hasUnsavedChanges = true
            }
        )
    }

    private var legacyModifierLabel: String? {
        guard GestureShortcutModifier(rawValue: document.mask) == nil else {
            return nil
        }
        return GestureShortcutFormatter.modifierDisplayLabel(mask: document.mask)
            ?? String(document.mask)
    }

    private var legacyKeyLabel: String? {
        guard GestureShortcutKey(rawValue: document.key) == nil else {
            return nil
        }
        return GestureShortcutFormatter.keyDisplayLabel(key: document.key)
            ?? String(document.key)
    }

    private var isReservedShortcutSelected: Bool {
        GestureShortcutConflictDetector.isReservedShortcut(
            key: document.key,
            mask: document.mask
        )
    }

    private var shortcutConflictWarningMessage: String? {
        guard let shortcutLabel = document.shortcutDisplayLabel else {
            return nil
        }
        let conflictingIds = GestureShortcutConflictDetector.conflictingActiveGestureIds(
            key: document.key,
            mask: document.mask,
            excludingItemId: item.id,
            activeGestureIds: commerceInventoryStore.activeGestureIds,
            metadataByItemId: commerceInventoryStore.gestureMetadataByItemId
        )
        guard !conflictingIds.isEmpty else {
            return nil
        }
        let names = conflictingIds
            .compactMap { commerceInventoryStore.inventoryItemForGesture(id: $0)?.name }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        let conflictList = names.isEmpty
            ? String(conflictingIds.count)
            : names.joined(separator: ", ")
        return L10n.Shell.Gestures.editorShortcutConflictWarning.formatted(
            in: locale,
            ["v1": shortcutLabel, "v2": conflictList]
        )
    }

    var body: some View {
        List {
            if let rlvaBlockedNotice {
                RlvaInventoryLockedSectionView(
                    notice: rlvaBlockedNotice,
                    surface: .editor,
                    onEmergencyClear: {
                        commerceInventoryStore
                            .clearAllRlvaRestrictions()
                    },
                    onDisableRlva: {
                        commerceInventoryStore.setRlvaEnabled(false)
                    }
                )
            } else {
                noticesSection
                detailsSection
                stepsSection
                if let statusMessage {
                    Section {
                        // Session 2091: ThemedInline
                        // adoption, gesture-editor
                        // status. Dynamic role:
                        // status maps to neutral
                        // polite, error stays
                        // assertive, no bottom
                        // action; incumbent .footnote
                        // kept explicit (host default
                        // is .subheadline); no
                        // identifier existed.
                        let editorPlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: statusRole,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: statusMessage,
                            tone: editorPlan.tone,
                            announcementOverride:
                                editorPlan
                                .announcementOverride,
                            font: .footnote
                        )
                    }
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(L10n.Shell.Gestures.editorPreview.key) {
                    runPreview()
                }
                .disabled(isLoading || rlvaBlockedNotice != nil)
                .linkpointTouchTarget()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(L10n.Shell.Gestures.editorSave.key) {
                    saveGesture()
                }
                .disabled(!canSave)
                .linkpointTouchTarget()
            }
        }
        .task(id: item.id) {
            await loadExistingAssetIfNeeded()
        }
        .onDisappear {
            previewTask?.cancel()
            previewTask = nil
        }
        .linkpointSheetChrome(verbatimTitle: item.name)
    }

    // MARK: - Sections

    @ViewBuilder
    private var noticesSection: some View {
        if isLoading {
            Section {
                HStack(spacing: 10) {
                    ProgressView()
                        .accessibilityHidden(true)
                    Text(L10n.Shell.Gestures.editorLoadingAsset.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                .linkpointLoadingStatus(
                    L10n.Shell.Gestures.editorLoadingAsset.localized(in: locale)
                )
            }
        }
        if socialChatStore.textModePreferences.noAssetFetch {
            Section {
                // Mirror cycle 1163: ThemedInline
                // adoption, gesture-editor
                // no-asset-fetch warning.
                // Warning tone with assertive
                // override preserved, no bottom
                // action; incumbent .footnote
                // kept explicit; no identifier
                // existed; sibling warnings and
                // loadError kept.
                let assetFetchPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .warning,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: L10n.Shell.Gestures
                        .gesturePlayNeedsTheAsset
                        .localized(in: locale),
                    tone: assetFetchPlan.tone,
                    announcementOverride:
                        assetFetchPlan
                        .announcementOverride,
                    font: .footnote
                )
            }
        }
        if !commerceInventoryStore.hasUpdateGestureCapability {
            Section {
                // Session 2092: ThemedInline
                // adoption, gesture-editor
                // save-capability warning.
                // Warning tone with assertive
                // override preserved, no bottom
                // action; incumbent .footnote
                // kept explicit; no identifier
                // existed; read-only warning
                // and loadError kept.
                let saveCapabilityPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .warning,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: L10n.Shell.Gestures
                        .saveCapabilityMissing
                        .localized(in: locale),
                    tone: saveCapabilityPlan.tone,
                    announcementOverride:
                        saveCapabilityPlan
                        .announcementOverride,
                    font: .footnote
                )
            }
        }
        if !item.canOwnerModify {
            Section {
                // Mirror cycle 1164: ThemedInline
                // adoption, gesture-editor
                // read-only warning. Warning tone
                // with assertive override
                // preserved, no bottom action;
                // incumbent .footnote kept
                // explicit; no identifier
                // existed; loadError kept.
                let readOnlyPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .warning,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: L10n.Shell.Gestures
                        .editorReadOnlyNotice
                        .localized(in: locale),
                    tone: readOnlyPlan.tone,
                    announcementOverride:
                        readOnlyPlan
                        .announcementOverride,
                    font: .footnote
                )
            }
        }
        if let loadError {
            Section {
                // Session 2093: ThemedInline
                // adoption, gesture-editor
                // load error (last site in
                // file). Error tone assertive,
                // no bottom action; incumbent
                // .footnote kept explicit; no
                // identifier existed.
                let loadErrorPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .error,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: loadError,
                    tone: loadErrorPlan.tone,
                    announcementOverride:
                        loadErrorPlan
                        .announcementOverride,
                    font: .footnote
                )
            }
        }
    }

    private var detailsSection: some View {
        Section {
            // Bevel per-field adoption
            // (mirror cycle 1230): the
            // gesture-editor description
            // well takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled forwarded
            // from item.canOwnerModify,
            // matching the disabled
            // gate below), host on the
            // field control inside the
            // min-height frame, caption
            // label outside the
            // overlay, per field not to
            // the section. The s2063
            // gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // label, description
            // binding, disabled gate
            // and onChange untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Gestures.editorDescriptionLabel.key,
                text: $descriptionText,
                bevelEnabled: item.canOwnerModify,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .disabled(!item.canOwnerModify)
            .onChange(of: descriptionText) { hasUnsavedChanges = true }

            // Bevel per-field adoption
            // (session 2190): the
            // gesture-editor trigger
            // well takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled forwarded
            // from item.canOwnerModify,
            // matching the disabled
            // gate below), host on the
            // field control, caption
            // label outside the
            // overlay, per field not to
            // the section. The s2063
            // gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // label, trigger binding,
            // disabled gate and
            // onChange untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Gestures.editorTriggerLabel.key,
                text: $document.trigger,
                bevelEnabled: item.canOwnerModify,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .disabled(!item.canOwnerModify)
            .onChange(of: document.trigger) { hasUnsavedChanges = true }

            // Bevel per-field adoption
            // (session 2191): the
            // gesture-editor
            // replace-with well takes
            // the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled forwarded
            // from item.canOwnerModify,
            // matching the disabled
            // gate below), host on the
            // field control, caption
            // label outside the
            // overlay, per field not to
            // the section. The s2063
            // gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // label, replace-with
            // binding, disabled gate
            // and onChange untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Gestures.editorReplaceWithLabel.key,
                text: $document.replaceWith,
                bevelEnabled: item.canOwnerModify,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .disabled(!item.canOwnerModify)
            .onChange(of: document.replaceWith) { hasUnsavedChanges = true }

            AccessibleSwitchRow(
                title: L10n.Shell.Gestures.editorActiveToggle.localized(in: locale),
                isOn: isActiveBinding
            )

            HStack {
                Text(L10n.Shell.Gestures.editorShortcutLabel.key)
                    .linkpointFont(.body)
                Spacer()
                if let shortcut = document.shortcutDisplayLabel {
                    AccessibleStatusBadge(label: shortcut, tone: .neutral, showsIcon: false)
                }
                Button(L10n.Shell.Gestures.editorShortcutClear.key) {
                    clearShortcut()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!item.canOwnerModify || (document.key == 0 && document.mask == 0))
                .linkpointTouchTarget()
            }

            Picker(
                L10n.Shell.Gestures.editorShortcutModifierLabel.key,
                selection: shortcutModifierBinding
            ) {
                ForEach(GestureShortcutModifier.allCases) { modifier in
                    if let label = modifier.displayName {
                        Text(label)
                            .tag(modifier.rawValue)
                    } else {
                        Text(L10n.Shell.Gestures.editorShortcutNone.key)
                            .tag(modifier.rawValue)
                    }
                }
                if let legacyModifierLabel {
                    Text(legacyModifierLabel)
                        .tag(document.mask)
                }
            }
            .disabled(!item.canOwnerModify)

            Picker(
                L10n.Shell.Gestures.editorShortcutKeyLabel.key,
                selection: shortcutKeyBinding
            ) {
                ForEach(GestureShortcutKey.allCases) { key in
                    if let label = key.displayName {
                        Text(label)
                            .tag(key.rawValue)
                    } else {
                        Text(L10n.Shell.Gestures.editorShortcutNone.key)
                            .tag(key.rawValue)
                    }
                }
                if let legacyKeyLabel {
                    Text(legacyKeyLabel)
                        .tag(document.key)
                }
            }
            .disabled(!item.canOwnerModify)

            if isReservedShortcutSelected {
                AccessibleStatusBanner(
                    L10n.Shell.Gestures.editorShortcutReservedWarning.localized(in: locale),
                    role: .warning
                )
            }

            if let shortcutConflictWarningMessage {
                AccessibleStatusBanner(
                    shortcutConflictWarningMessage,
                    role: .warning
                )
            }
        } header: {
            Text(L10n.Shell.Gestures.editorDetailsSection.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var stepsSection: some View {
        Section {
            if document.steps.isEmpty {
                Text(L10n.Shell.Gestures.editorNoSteps.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(document.steps.enumerated()), id: \.element.id) { index, _ in
                    stepEditorRow(at: index)
                }
                .onMove { source, destination in
                    guard item.canOwnerModify else { return }
                    document.steps.move(fromOffsets: source, toOffset: destination)
                    hasUnsavedChanges = true
                }
                .onDelete { offsets in
                    guard item.canOwnerModify else { return }
                    document.steps.remove(atOffsets: offsets)
                    hasUnsavedChanges = true
                }
            }

            if item.canOwnerModify {
                Menu {
                    Button(L10n.Shell.Gestures.editorStepAnimation.key) {
                        appendStep(.animation(name: "", assetId: GestureAsset.nullUuid, stop: false))
                    }
                    Button(L10n.Shell.Gestures.editorStepSound.key) {
                        appendStep(.sound(name: "", assetId: GestureAsset.nullUuid, flags: 0))
                    }
                    Button(L10n.Shell.Gestures.editorStepChat.key) {
                        appendStep(.chat(text: "", flags: 0))
                    }
                    Button(L10n.Shell.Gestures.editorStepWait.key) {
                        appendStep(.wait(seconds: 1.0, waitForTime: true, waitForAnimations: false))
                    }
                } label: {
                    Label(L10n.Shell.Gestures.editorAddStep.key, systemImage: "plus.circle.fill")
                        .linkpointFont(.body)
                }
                .linkpointTouchTarget()
            }
        } header: {
            Text(L10n.Shell.Gestures.editorStepsSection.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Step Row Editor

    @ViewBuilder
    private func stepEditorRow(at index: Int) -> some View {
        if document.steps.indices.contains(index) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    AccessibleStatusBadge(
                        label: stepKindTitle(document.steps[index].kind),
                        tone: stepKindTone(document.steps[index].kind),
                        showsIcon: false
                    )
                    Spacer()
                    if item.canOwnerModify {
                        Button {
                            moveStep(from: index, offset: -1)
                        } label: {
                            Image(systemName: "arrow.up")
                        }
                        .buttonStyle(.borderless)
                        .disabled(index == 0)
                        .linkpointTouchTarget()
                        .accessibilityLabel(L10n.Shell.Gestures.editorMoveUp.key)

                        Button {
                            moveStep(from: index, offset: 1)
                        } label: {
                            Image(systemName: "arrow.down")
                        }
                        .buttonStyle(.borderless)
                        .disabled(index >= document.steps.count - 1)
                        .linkpointTouchTarget()
                        .accessibilityLabel(L10n.Shell.Gestures.editorMoveDown.key)

                        Button(role: .destructive) {
                            deleteStep(at: index)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .linkpointTouchTarget()
                        .accessibilityLabel(L10n.Shell.Gestures.editorDeleteStep.key)
                    }
                }

                stepFields(at: index)
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func stepFields(at index: Int) -> some View {
        switch document.steps[index].kind {
        case .animation(let name, let assetId, let stop):
            // Bevel per-field adoption
            // (mirror cycle 1231): the
            // gesture-editor animation
            // step asset-name well
            // takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled forwarded
            // from item.canOwnerModify,
            // matching the disabled
            // gate below), host on the
            // field control, caption
            // label outside the
            // overlay, per field not to
            // the step section. The
            // s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // label, asset-name
            // binding and disabled
            // gate untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Gestures.editorAssetNameLabel.key,
                text: Binding(
                    get: { name },
                    set: { updated in
                        updateStep(at: index, to: .animation(name: updated, assetId: assetId, stop: stop))
                    }
                ),
                bevelEnabled: item.canOwnerModify,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .disabled(!item.canOwnerModify)

            // Bevel per-field adoption
            // (session 2192): the
            // gesture-editor animation
            // step asset-id well takes
            // the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled forwarded
            // from item.canOwnerModify,
            // matching the disabled
            // gate below), host on the
            // field control, caption
            // label outside the
            // overlay, per field not to
            // the step section. The
            // s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // label, asset-id binding,
            // monospaced font and
            // disabled gate untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Gestures.editorAssetIdLabel.key,
                text: Binding(
                    get: { assetId.uuidString.lowercased() },
                    set: { raw in
                        if let parsed = UUID(uuidString: raw.trimmingCharacters(in: .whitespacesAndNewlines)) {
                            updateStep(at: index, to: .animation(name: name, assetId: parsed, stop: stop))
                        }
                    }
                ),
                bevelEnabled: item.canOwnerModify,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .linkpointMonospacedFont(.caption)
            .disabled(!item.canOwnerModify)

            AccessibleSwitchRow(
                title: L10n.Shell.Gestures.editorAnimationStop.localized(in: locale),
                isOn: Binding(
                    get: { stop },
                    set: { updated in
                        updateStep(at: index, to: .animation(name: name, assetId: assetId, stop: updated))
                    }
                ),
                enabled: item.canOwnerModify
            )

        case .sound(let name, let assetId, let flags):
            // Bevel per-field adoption
            // (mirror cycle 1232): the
            // gesture-editor sound step
            // asset-name well takes the
            // s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled forwarded
            // from item.canOwnerModify,
            // matching the disabled
            // gate below), host on the
            // field control, caption
            // label outside the
            // overlay, per field not to
            // the step section. The
            // s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // label, asset-name binding
            // and disabled gate
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Gestures.editorAssetNameLabel.key,
                text: Binding(
                    get: { name },
                    set: { updated in
                        updateStep(at: index, to: .sound(name: updated, assetId: assetId, flags: flags))
                    }
                ),
                bevelEnabled: item.canOwnerModify,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .disabled(!item.canOwnerModify)

            // Bevel per-field adoption
            // (session 2193): the
            // gesture-editor sound step
            // asset-id well takes the
            // s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled forwarded
            // from item.canOwnerModify,
            // matching the disabled
            // gate below), host on the
            // field control, caption
            // label outside the
            // overlay, per field not to
            // the step section. The
            // s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // label, asset-id binding,
            // monospaced font and
            // disabled gate untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Gestures.editorAssetIdLabel.key,
                text: Binding(
                    get: { assetId.uuidString.lowercased() },
                    set: { raw in
                        if let parsed = UUID(uuidString: raw.trimmingCharacters(in: .whitespacesAndNewlines)) {
                            updateStep(at: index, to: .sound(name: name, assetId: parsed, flags: flags))
                        }
                    }
                ),
                bevelEnabled: item.canOwnerModify,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .linkpointMonospacedFont(.caption)
            .disabled(!item.canOwnerModify)

        case .chat(let text, let flags):
            // Bevel per-field adoption
            // (session 2194): the
            // gesture-editor chat step
            // message well takes the
            // s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled forwarded
            // from item.canOwnerModify,
            // matching the disabled
            // gate below), host on the
            // field control, caption
            // label outside the
            // overlay, per field not to
            // the step section. The
            // s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // label, message binding
            // and disabled gate
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Gestures.editorChatMessageLabel.key,
                text: Binding(
                    get: { text },
                    set: { updated in
                        updateStep(at: index, to: .chat(text: updated, flags: flags))
                    }
                ),
                bevelEnabled: item.canOwnerModify,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .disabled(!item.canOwnerModify)

        case .wait(let seconds, let waitForTime, let waitForAnimations):
            // Bevel per-field adoption
            // (mirror cycle 1233): the
            // gesture-editor wait step
            // seconds well takes the
            // s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled forwarded
            // from item.canOwnerModify,
            // matching the disabled
            // gate below), host on the
            // field control, caption
            // label outside the
            // overlay, per field not to
            // the step section. The
            // s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // label, seconds binding
            // and disabled gate
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Gestures.editorWaitSecondsLabel.key,
                text: Binding(
                    get: { GestureWaitSecondsFormatter.fieldText(seconds, locale: locale) },
                    set: { raw in
                        if let parsed = GestureWaitSecondsFormatter.parse(raw, locale: locale) {
                            updateStep(
                                at: index,
                                to: .wait(
                                    seconds: parsed,
                                    waitForTime: waitForTime,
                                    waitForAnimations: waitForAnimations
                                )
                            )
                        }
                    }
                ),
                bevelEnabled: item.canOwnerModify,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .disabled(!item.canOwnerModify)

            AccessibleSwitchRow(
                title: L10n.Shell.Gestures.editorWaitForTime.localized(in: locale),
                isOn: Binding(
                    get: { waitForTime },
                    set: { updated in
                        updateStep(
                            at: index,
                            to: .wait(
                                seconds: seconds,
                                waitForTime: updated,
                                waitForAnimations: waitForAnimations
                            )
                        )
                    }
                ),
                enabled: item.canOwnerModify
            )

            AccessibleSwitchRow(
                title: L10n.Shell.Gestures.editorWaitForAnimations.localized(in: locale),
                isOn: Binding(
                    get: { waitForAnimations },
                    set: { updated in
                        updateStep(
                            at: index,
                            to: .wait(
                                seconds: seconds,
                                waitForTime: waitForTime,
                                waitForAnimations: updated
                            )
                        )
                    }
                ),
                enabled: item.canOwnerModify
            )
        }
    }

    // MARK: - Actions

    private func stepKindTitle(_ kind: GestureStepKind) -> String {
        switch kind {
        case .animation: return L10n.Shell.Gestures.editorStepAnimation.localized(in: locale)
        case .sound: return L10n.Shell.Gestures.editorStepSound.localized(in: locale)
        case .chat: return L10n.Shell.Gestures.editorStepChat.localized(in: locale)
        case .wait: return L10n.Shell.Gestures.editorStepWait.localized(in: locale)
        }
    }

    private func stepKindTone(_ kind: GestureStepKind) -> StatusBadgeTone {
        switch kind {
        case .animation: return .primary
        case .sound: return .positive
        case .chat: return .neutral
        case .wait: return .warning
        }
    }

    private func clearShortcut() {
        guard item.canOwnerModify else { return }
        guard document.key != 0 || document.mask != 0 else { return }
        document.key = GestureShortcutKey.none.rawValue
        document.mask = GestureShortcutModifier.none.rawValue
        hasUnsavedChanges = true
    }

    private func appendStep(_ kind: GestureStepKind) {
        document.steps.append(GestureStep(kind: kind))
        hasUnsavedChanges = true
    }

    private func updateStep(at index: Int, to kind: GestureStepKind) {
        guard document.steps.indices.contains(index) else { return }
        document.steps[index].kind = kind
        hasUnsavedChanges = true
    }

    private func moveStep(from index: Int, offset: Int) {
        let target = index + offset
        guard document.steps.indices.contains(index),
              document.steps.indices.contains(target) else {
            return
        }
        document.steps.swapAt(index, target)
        hasUnsavedChanges = true
    }

    private func deleteStep(at index: Int) {
        guard document.steps.indices.contains(index) else { return }
        document.steps.remove(at: index)
        hasUnsavedChanges = true
    }

    private func loadExistingAssetIfNeeded() async {
        guard !RlvaGestureInventoryGatePolicy
            .shouldSuppressInventoryFetch(
                store: commerceInventoryStore.rlvaRestrictions
            ) else { return }
        guard initialDocument == nil else {
            commerceInventoryStore.cacheGestureMetadata(itemId: item.id, from: document)
            return
        }
        guard !socialChatStore.textModePreferences.noAssetFetch else {
            return
        }
        guard let assetId = item.assetId, assetId != InventoryStreaming.nullUuid else {
            return
        }
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            let loaded = try await commerceInventoryStore.fetchGestureAsset(assetId: assetId)
            document = loaded
            hasUnsavedChanges = false
            commerceInventoryStore.cacheGestureMetadata(
                itemId: item.id,
                fetchedAssetId: assetId,
                from: loaded
            )
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func runPreview() {
        previewTask?.cancel()
        if !hasUnsavedChanges && !socialChatStore.textModePreferences.noAssetFetch {
            let played = commerceInventoryStore.playGesture(itemId: item.id.uuidString)
            statusRole = played ? .status : .error
            statusMessage = played
                ? "Playing gesture “\(item.name)”."
                : "Could not play “\(item.name)” — the asset fetch did not start (text mode may be on, or the region has not answered the ViewerAsset capability yet)."
            return
        }

        let steps = document.steps
        if steps.isEmpty {
            statusRole = .status
            statusMessage = "Preview complete: “\(item.name)” has no steps."
            return
        }

        previewTask = Task { @MainActor in
            for (index, step) in steps.enumerated() {
                if Task.isCancelled { return }
                switch step.kind {
                case .animation(let name, _, let stop):
                    let verb = stop ? "Stop animation" : "Start animation"
                    let label = name.isEmpty ? "unnamed" : name
                    statusRole = .status
                    statusMessage = "Preview (\(index + 1)/\(steps.count)): \(verb) “\(label)”."
                case .sound(let name, _, _):
                    let label = name.isEmpty ? "unnamed" : name
                    statusRole = .status
                    statusMessage = "Preview (\(index + 1)/\(steps.count)): Play sound “\(label)”."
                case .chat(let text, _):
                    statusRole = .status
                    statusMessage = "Preview (\(index + 1)/\(steps.count)): Chat “\(text)”."
                case .wait(let seconds, let waitForTime, let waitForAnimations):
                    let clamped = min(max(seconds, 0), 3.0)
                    statusRole = .status
                    if waitForTime && waitForAnimations {
                        statusMessage = "Preview (\(index + 1)/\(steps.count)): Wait \(GestureWaitSecondsFormatter.previewText(seconds, locale: locale))s and animations…"
                    } else if waitForAnimations {
                        statusMessage = "Preview (\(index + 1)/\(steps.count)): Wait for animations…"
                    } else {
                        statusMessage = "Preview (\(index + 1)/\(steps.count)): Wait \(GestureWaitSecondsFormatter.previewText(seconds, locale: locale))s…"
                    }
                    if waitForTime && clamped > 0 {
                        try? await Task.sleep(for: .seconds(clamped))
                    }
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            if !Task.isCancelled {
                statusRole = .status
                statusMessage = "Finished previewing draft “\(item.name)” (save to play in-world)."
            }
        }
    }

    private func saveGesture() {
        guard canSave else { return }
        isSaving = true
        statusMessage = nil
        let snapshotDocument = document
        let snapshotDescription = descriptionText
        Task { @MainActor in
            defer { isSaving = false }
            do {
                _ = try await commerceInventoryStore.saveGestureAsset(
                    item: item,
                    document: snapshotDocument,
                    description: snapshotDescription
                )
                hasUnsavedChanges = false
                syncTriggerToChatStore(isActive: commerceInventoryStore.isGestureActive(itemId: item.id))
                onSaved()
                statusRole = .status
                statusMessage = "Saved gesture “\(item.name)”."
            } catch {
                statusRole = .error
                statusMessage = error.localizedDescription
            }
        }
    }

    private func syncTriggerToChatStore(isActive: Bool) {
        if isActive {
            socialChatStore.upsertGestureTrigger(
                LocalChatGestureTrigger(
                    itemId: item.id,
                    trigger: document.trigger,
                    replaceWith: document.replaceWith
                )
            )
        } else {
            socialChatStore.removeGestureTrigger(itemId: item.id)
        }
    }
}
