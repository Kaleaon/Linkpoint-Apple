// Linkpoint for iOS — Tabbed Shared Media (Media on a Prim) authoring sheet.
//
// Mirrors Second Life Viewer (`LLFloaterMediaSettings`) and Firestorm Media Settings
// with General, Customize, and Security tabs, LLMediaEntry protocol validation,
// and explicit read-only/unavailable guardrails when session, permissions, or the
// `ObjectMedia` capability are unavailable.

import SwiftUI

/// Tabs inside `MediaSettingsSheetView`, matching Second Life Viewer / Firestorm.
enum MediaSettingsTab: String, CaseIterable, Identifiable, Equatable, Sendable {
    case general
    case customize
    case security

    var id: String { rawValue }

    func title(in locale: Locale) -> String {
        switch self {
        case .general:
            return L10n.Shell.MediaSettings.tabGeneral.localized(in: locale)
        case .customize:
            return L10n.Shell.MediaSettings.tabCustomize.localized(in: locale)
        case .security:
            return L10n.Shell.MediaSettings.tabSecurity.localized(in: locale)
        }
    }
}

/// Dedicated tabbed sheet for authoring, updating, and clearing Shared Media
/// (`ObjectMedia` `UPDATE`) on a single prim face from Build Studio.
struct MediaSettingsSheetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    let objectId: UUID?
    let faceIndex: Int
    let permissions: BuildStudioPermissions
    let existingFace: ObjectMediaFace?
    let isLoadingInitial: Bool
    let onSaveFace: (_ face: ObjectMediaFace) async -> BuildStudioStatus
    let onRemoveFace: (_ faceIndex: Int) async -> BuildStudioStatus

    @State private var selectedTab: MediaSettingsTab = .general

    // General tab state
    @State private var homeUrl: String
    @State private var currentUrl: String
    @State private var autoPlay: Bool
    @State private var autoLoop: Bool
    @State private var autoScale: Bool
    @State private var autoZoom: Bool
    @State private var firstClickInteract: Bool
    @State private var widthText: String
    @State private var heightText: String

    // Customize tab state
    @State private var controlStyle: ObjectMediaControlStyle
    @State private var permsInteract: Int
    @State private var permsControl: Int
    @State private var altImageEnabled: Bool

    // Security tab state
    @State private var whitelistEnabled: Bool
    @State private var whitelist: [String]
    @State private var newPatternText = ""

    // Action & feedback state
    @State private var validationMessage: String?
    @State private var statusBanner: BuildStudioStatus?
    @State private var saveInFlight = false
    @State private var removeInFlight = false
    @State private var hasSavedMedia: Bool
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    init(
        objectId: UUID?,
        faceIndex: Int,
        permissions: BuildStudioPermissions,
        existingFace: ObjectMediaFace?,
        isLoadingInitial: Bool = false,
        onSaveFace: @escaping (_ face: ObjectMediaFace) async -> BuildStudioStatus,
        onRemoveFace: @escaping (_ faceIndex: Int) async -> BuildStudioStatus
    ) {
        self.objectId = objectId
        self.faceIndex = max(faceIndex, 0)
        self.permissions = permissions
        self.existingFace = existingFace
        self.isLoadingInitial = isLoadingInitial
        self.onSaveFace = onSaveFace
        self.onRemoveFace = onRemoveFace

        let seed = existingFace ?? ObjectMediaFace(faceIndex: max(faceIndex, 0))
        _homeUrl = State(initialValue: seed.homeUrl)
        _currentUrl = State(initialValue: seed.currentUrl)
        _autoPlay = State(initialValue: seed.autoPlay)
        _autoLoop = State(initialValue: seed.autoLoop)
        _autoScale = State(initialValue: seed.autoScale)
        _autoZoom = State(initialValue: seed.autoZoom)
        _firstClickInteract = State(initialValue: seed.firstClickInteract)
        _widthText = State(initialValue: "\(seed.widthPixels)")
        _heightText = State(initialValue: "\(seed.heightPixels)")
        _controlStyle = State(initialValue: seed.controls)
        _permsInteract = State(initialValue: seed.permsInteract)
        _permsControl = State(initialValue: seed.permsControl)
        _altImageEnabled = State(initialValue: seed.altImageEnabled)
        _whitelistEnabled = State(initialValue: seed.whitelistEnabled)
        _whitelist = State(initialValue: seed.whitelist)
        _hasSavedMedia = State(initialValue: existingFace?.hasNavigableUrl == true)
    }

    private var minTouchTarget: CGFloat {
        CGFloat(BuildStudioAssetPickerPolicy.minTouchTarget)
    }

    private var readOnlyReason: String? {
        if !commerceInventoryStore.hasActiveSession {
            return L10n.Shell.MediaSettings.readonlyNoSession.localized(in: locale)
        }
        if objectId == nil {
            return L10n.Shell.MediaSettings.readonlyNoObjectId.localized(in: locale)
        }
        if let denial = permissions.modifyDenialStatus() {
            return denial.message
        }
        if !commerceInventoryStore.hasObjectMediaCapability,
           commerceInventoryStore.onUpdateObjectMedia == nil {
            return L10n.Shell.MediaSettings.readonlyNoCapability.localized(in: locale)
        }
        return nil
    }

    private var canMutateMedia: Bool {
        readOnlyReason == nil && !saveInFlight && !removeInFlight && !isLoadingInitial
    }

    private var whitelistTotalBytes: Int {
        ObjectMediaValidator.totalWhitelistBytes(whitelist)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if isLoadingInitial {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(L10n.Shell.MediaSettings.loadingStatus.key)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityIdentifier("media_settings_loading")
                }

                if let readOnlyReason {
                    BuildStudioStatusBanner(
                        status: BuildStudioStatus(message: readOnlyReason, isError: true)
                    )
                    .accessibilityIdentifier("media_settings_readonly_banner")
                }

                Picker(L10n.Shell.MediaSettings.tabPicker.key, selection: $selectedTab) {
                    ForEach(MediaSettingsTab.allCases) { tab in
                        Text(tab.title(in: locale)).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("media_settings_tab_picker")

                switch selectedTab {
                case .general:
                    generalTabSection
                case .customize:
                    customizeTabSection
                case .security:
                    securityTabSection
                }

                if let validationMessage {
                    BuildStudioStatusBanner(
                        status: BuildStudioStatus(message: validationMessage, isError: true)
                    )
                    .accessibilityIdentifier("media_settings_validation_error")
                }

                if let statusBanner {
                    BuildStudioStatusBanner(status: statusBanner)
                        .accessibilityIdentifier("media_settings_status_banner")
                }

                actionButtonsSection
            }
            .padding(16)
        }
        .linkpointSheetChrome(
            verbatimTitle: L10n.Shell.MediaSettings.sheetTitle.formatted(
                in: locale,
                ["face": "\(faceIndex)"]
            ),
            dismissLabel: L10n.Shell.Common.done,
            dismissPlacement: .confirmationAction
        )
        .linkpointScreenSurface()
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("media_settings_sheet")
        .destructiveConfirmation($pendingDestructiveAction)
    }

    // MARK: - General Tab

    private var generalTabSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Shell.MediaSettings.homeUrl.key)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.secondary)
                urlTextField(
                    placeholder: L10n.Shell.MediaSettings.urlPlaceholder,
                    text: $homeUrl,
                    identifier: "media_settings_home_url"
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Shell.MediaSettings.currentUrl.key)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.secondary)
                urlTextField(
                    placeholder: L10n.Shell.MediaSettings.urlPlaceholder,
                    text: $currentUrl,
                    identifier: "media_settings_current_url"
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Shell.MediaSettings.dimensionsSection.key)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.Shell.MediaSettings.widthPixels.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        integerTextField(
                            placeholder: L10n.Shell.MediaSettings.widthPixels,
                            text: $widthText,
                            identifier: "media_settings_width_pixels"
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.Shell.MediaSettings.heightPixels.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        integerTextField(
                            placeholder: L10n.Shell.MediaSettings.heightPixels,
                            text: $heightText,
                            identifier: "media_settings_height_pixels"
                        )
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Shell.MediaSettings.playbackSection.key)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.secondary)

                AccessibleSwitchRow(
                    title: L10n.Shell.MediaSettings.autoPlay.localized(in: locale),
                    isOn: $autoPlay,
                    accessibilityIdentifier: "media_settings_auto_play"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.MediaSettings.autoLoop.localized(in: locale),
                    isOn: $autoLoop,
                    accessibilityIdentifier: "media_settings_auto_loop"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.MediaSettings.autoScale.localized(in: locale),
                    isOn: $autoScale,
                    accessibilityIdentifier: "media_settings_auto_scale"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.MediaSettings.autoZoom.localized(in: locale),
                    isOn: $autoZoom,
                    accessibilityIdentifier: "media_settings_auto_zoom"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.MediaSettings.firstClickInteract.localized(in: locale),
                    isOn: $firstClickInteract,
                    accessibilityIdentifier: "media_settings_first_click_interact"
                )
            }
        }
    }

    // MARK: - Customize Tab

    private var customizeTabSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Shell.MediaSettings.controlsSection.key)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.secondary)

                Picker(L10n.Shell.MediaSettings.controlStyle.key, selection: $controlStyle) {
                    Text(L10n.Shell.MediaSettings.controlStyleStandard.key)
                        .tag(ObjectMediaControlStyle.standard)
                    Text(L10n.Shell.MediaSettings.controlStyleMini.key)
                        .tag(ObjectMediaControlStyle.mini)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("media_settings_control_style_picker")
            }

            permissionGroupSection(
                title: L10n.Shell.MediaSettings.interactPermissions,
                mask: $permsInteract,
                identifierPrefix: "media_settings_interact"
            )

            permissionGroupSection(
                title: L10n.Shell.MediaSettings.controlPermissions,
                mask: $permsControl,
                identifierPrefix: "media_settings_control"
            )

            AccessibleSwitchRow(
                title: L10n.Shell.MediaSettings.altImageEnable.localized(in: locale),
                isOn: $altImageEnabled,
                accessibilityIdentifier: "media_settings_alt_image_enable"
            )
        }
    }

    private func permissionGroupSection(
        title: L10nKey,
        mask: Binding<Int>,
        identifierPrefix: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.key)
                .linkpointFont(.subheadline, weight: .semibold)
                .foregroundStyle(.secondary)

            AccessibleSwitchRow(
                title: L10n.Shell.MediaSettings.permOwner.localized(in: locale),
                isOn: permissionBitBinding(mask, flag: ObjectMediaPermissions.owner),
                accessibilityIdentifier: "\(identifierPrefix)_owner"
            )
            AccessibleSwitchRow(
                title: L10n.Shell.MediaSettings.permGroup.localized(in: locale),
                isOn: permissionBitBinding(mask, flag: ObjectMediaPermissions.group),
                accessibilityIdentifier: "\(identifierPrefix)_group"
            )
            AccessibleSwitchRow(
                title: L10n.Shell.MediaSettings.permEveryone.localized(in: locale),
                isOn: permissionBitBinding(mask, flag: ObjectMediaPermissions.anyone),
                accessibilityIdentifier: "\(identifierPrefix)_everyone"
            )
        }
    }

    private func permissionBitBinding(_ mask: Binding<Int>, flag: Int) -> Binding<Bool> {
        Binding(
            get: { ObjectMediaPermissions.contains(mask.wrappedValue, flag: flag) },
            set: { enabled in
                mask.wrappedValue = ObjectMediaPermissions.toggling(
                    mask.wrappedValue,
                    flag: flag,
                    enabled: enabled
                )
            }
        )
    }

    // MARK: - Security Tab

    private var securityTabSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            AccessibleSwitchRow(
                title: L10n.Shell.MediaSettings.whitelistEnable.localized(in: locale),
                isOn: $whitelistEnabled,
                accessibilityIdentifier: "media_settings_whitelist_enable"
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.Shell.MediaSettings.whitelistSection.key)
                        .linkpointFont(.subheadline, weight: .semibold)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(
                        L10n.Shell.MediaSettings.whitelistUsage.formatted(
                            in: locale,
                            [
                                "count": "\(whitelist.count)",
                                "maxCount": "\(ObjectMediaLimits.maxWhitelistEntries)",
                                "bytes": "\(whitelistTotalBytes)",
                                "maxBytes": "\(ObjectMediaLimits.maxWhitelistTotalBytes)",
                            ]
                        )
                    )
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("media_settings_whitelist_usage")
                }

                HStack(spacing: 8) {
                    urlTextField(
                        placeholder: L10n.Shell.MediaSettings.whitelistPlaceholder,
                        text: $newPatternText,
                        identifier: "media_settings_whitelist_input"
                    )

                    Button(L10n.Shell.MediaSettings.whitelistAdd.key) {
                        addWhitelistPattern()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: minTouchTarget)
                    .disabled(!canMutateMedia)
                    .accessibilityIdentifier("media_settings_whitelist_add")
                }

                if whitelist.isEmpty {
                    Text(L10n.Shell.MediaSettings.whitelistEmpty.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                        .accessibilityIdentifier("media_settings_whitelist_empty")
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(whitelist.enumerated()), id: \.offset) { index, pattern in
                            HStack(spacing: 8) {
                                Text(pattern)
                                    .linkpointFont(.footnote)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Button(role: .destructive) {
                                    removeWhitelistPattern(at: index)
                                } label: {
                                    Image(systemName: "trash")
                                        .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                                }
                                .buttonStyle(.bordered)
                                .disabled(!canMutateMedia)
                                .accessibilityLabel(
                                    L10n.Shell.MediaSettings.removePatternA11y.formatted(
                                        in: locale,
                                        ["pattern": pattern]
                                    )
                                )
                                .accessibilityIdentifier("media_settings_whitelist_remove_\(index)")
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                Color.primary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private var actionButtonsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                submitSave()
            } label: {
                HStack(spacing: 8) {
                    if saveInFlight {
                        ProgressView()
                    }
                    Text(
                        saveInFlight
                            ? L10n.Shell.MediaSettings.savingProgress.key
                            : L10n.Shell.MediaSettings.applyAction.key
                    )
                }
                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canMutateMedia)
            .accessibilityIdentifier("media_settings_apply")

            if hasSavedMedia {
                Button(role: .destructive) {
                    confirmRemoveMedia()
                } label: {
                    HStack(spacing: 8) {
                        if removeInFlight {
                            ProgressView()
                        }
                        Text(
                            removeInFlight
                                ? L10n.Shell.MediaSettings.removingProgress.key
                                : L10n.Shell.MediaSettings.removeAction.key
                        )
                    }
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.bordered)
                .disabled(!canMutateMedia)
                .accessibilityIdentifier("media_settings_remove")
            }
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private func urlTextField(
        placeholder: L10nKey,
        text: Binding<String>,
        identifier: String
    ) -> some View {
        #if os(iOS)
            TextField(placeholder.key, text: text)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)
                .frame(minHeight: minTouchTarget)
                .disabled(readOnlyReason != nil)
                .accessibilityIdentifier(identifier)
        #else
            TextField(placeholder.key, text: text)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled(true)
                .frame(minHeight: minTouchTarget)
                .disabled(readOnlyReason != nil)
                .accessibilityIdentifier(identifier)
        #endif
    }

    @ViewBuilder
    private func integerTextField(
        placeholder: L10nKey,
        text: Binding<String>,
        identifier: String
    ) -> some View {
        #if os(iOS)
            TextField(placeholder.key, text: text)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.numberPad)
                .frame(minHeight: minTouchTarget)
                .disabled(readOnlyReason != nil)
                .accessibilityIdentifier(identifier)
        #else
            TextField(placeholder.key, text: text)
                .textFieldStyle(.roundedBorder)
                .frame(minHeight: minTouchTarget)
                .disabled(readOnlyReason != nil)
                .accessibilityIdentifier(identifier)
        #endif
    }

    private func addWhitelistPattern() {
        validationMessage = nil
        guard let normalized = SharedMediaDomainMatcher.normalizePattern(newPatternText) else {
            validationMessage = ObjectMediaValidationError
                .invalidWhitelistPattern(newPatternText)
                .message
            return
        }
        if whitelist.contains(normalized) {
            validationMessage = L10n.Shell.MediaSettings.duplicatePattern.localized(in: locale)
            return
        }
        let nextCount = whitelist.count + 1
        if nextCount > ObjectMediaLimits.maxWhitelistEntries {
            validationMessage = ObjectMediaValidationError.whitelistTooManyEntries(
                count: nextCount,
                maxEntries: ObjectMediaLimits.maxWhitelistEntries
            ).message
            return
        }
        let nextBytes = whitelistTotalBytes + normalized.utf8.count
        if nextBytes > ObjectMediaLimits.maxWhitelistTotalBytes {
            validationMessage = ObjectMediaValidationError.whitelistTooLarge(
                bytes: nextBytes,
                maxBytes: ObjectMediaLimits.maxWhitelistTotalBytes
            ).message
            return
        }
        whitelist.append(normalized)
        newPatternText = ""
    }

    private func removeWhitelistPattern(at index: Int) {
        guard whitelist.indices.contains(index) else { return }
        whitelist.remove(at: index)
        validationMessage = nil
    }

    private func submitSave() {
        validationMessage = nil
        statusBanner = nil

        let trimmedWidth = widthText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedHeight = heightText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let width = Int(trimmedWidth), let height = Int(trimmedHeight) else {
            validationMessage = L10n.Shell.MediaSettings.invalidDimension.localized(in: locale)
            return
        }

        let draft = ObjectMediaFace(
            faceIndex: faceIndex,
            currentUrl: currentUrl,
            homeUrl: homeUrl,
            autoPlay: autoPlay,
            autoLoop: autoLoop,
            autoScale: autoScale,
            autoZoom: autoZoom,
            firstClickInteract: firstClickInteract,
            widthPixels: width,
            heightPixels: height,
            controls: controlStyle,
            whitelistEnabled: whitelistEnabled,
            whitelist: whitelist,
            permsInteract: permsInteract,
            permsControl: permsControl,
            altImageEnabled: altImageEnabled
        )

        switch ObjectMediaValidator.validate(draft) {
        case .failure(let error):
            validationMessage = error.message
            return
        case .success(let validated):
            saveInFlight = true
            Task {
                let result = await onSaveFace(validated)
                saveInFlight = false
                statusBanner = result
                if !result.isError {
                    hasSavedMedia = true
                    homeUrl = validated.homeUrl
                    currentUrl = validated.currentUrl
                    whitelist = validated.whitelist
                }
            }
        }
    }

    private func confirmRemoveMedia() {
        pendingDestructiveAction = PendingDestructiveAction(
            title: L10n.Shell.MediaSettings.removeConfirmTitle.localized(in: locale),
            message: L10n.Shell.MediaSettings.removeConfirmMessage.formatted(
                in: locale,
                ["face": "\(faceIndex)"]
            ),
            confirmLabel: L10n.Shell.MediaSettings.removeAction.localized(in: locale),
            cancelLabel: L10n.Common.cancel.localized(in: locale),
            confirmAccessibilityIdentifier: "media_settings_remove_confirm",
            onConfirm: {
                performRemoveMedia()
            }
        )
    }

    private func performRemoveMedia() {
        validationMessage = nil
        statusBanner = nil
        removeInFlight = true
        Task {
            let result = await onRemoveFace(faceIndex)
            removeInFlight = false
            statusBanner = result
            if !result.isError {
                hasSavedMedia = false
                homeUrl = ""
                currentUrl = ""
                whitelistEnabled = false
                whitelist = []
            }
        }
    }
}
