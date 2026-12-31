// InventoryItemPropertiesSheetView.swift — Native SwiftUI Inventory Item
// Properties inspector and live editor sheet for iOS, macOS, and visionOS.

import SwiftUI

/// Native SwiftUI sheet displaying full inventory item metadata, RLVa-safe
/// creator/owner profile links, sole-owner UUID copy actions, and live
/// editing for name, description, permissions, group sharing, and sale settings.
struct InventoryItemPropertiesSheetView: View {
    let item: InventoryItemInfo
    var onDismiss: () -> Void
    var onNotice: (String) -> Void = { _ in }

    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    @State private var nameDraft: String
    @State private var descriptionDraft: String
    @State private var groupShareEnabled: Bool
    @State private var everyoneCopyEnabled: Bool
    @State private var nextOwnerModify: Bool
    @State private var nextOwnerCopy: Bool
    @State private var nextOwnerTransfer: Bool
    @State private var saleTypeDraft: Int
    @State private var salePriceText: String

    @State private var isSaving = false
    @State private var inlineError: String?
    @State private var inlineNotice: String?

    init(
        item: InventoryItemInfo,
        onDismiss: @escaping () -> Void,
        onNotice: @escaping (String) -> Void = { _ in }
    ) {
        self.item = item
        self.onDismiss = onDismiss
        self.onNotice = onNotice
        _nameDraft = State(initialValue: item.name)
        _descriptionDraft = State(initialValue: item.description)
        _groupShareEnabled = State(
            initialValue: (item.groupMask & InventoryPermissions.permCMT) != 0
        )
        _everyoneCopyEnabled = State(
            initialValue: (item.everyoneMask & InventoryPermissions.permCopy) != 0
        )
        _nextOwnerModify = State(
            initialValue: (item.nextOwnerMask & InventoryPermissions.permModify) != 0
        )
        _nextOwnerCopy = State(
            initialValue: (item.nextOwnerMask & InventoryPermissions.permCopy) != 0
        )
        _nextOwnerTransfer = State(
            initialValue: (item.nextOwnerMask & InventoryPermissions.permTransfer) != 0
        )
        _saleTypeDraft = State(initialValue: item.saleType)
        _salePriceText = State(initialValue: "\(max(0, item.salePrice))")
    }

    private var snapshot: InventorySnapshot {
        commerceInventoryStore.inventorySnapshot
    }

    private var currentItem: InventoryItemInfo {
        snapshot.findItem(id: item.id) ?? item
    }

    private var minTouchTarget: CGFloat {
        CGFloat(InventoryGiveConsolidationPolicy.minimumTouchTargetPoints)
    }

    private var canShowNames: Bool {
        commerceInventoryStore.rlvaRestrictions.canShowNames()
    }

    private var canEditPermissionsAndSale: Bool {
        InventoryPropertiesPolicy.canEditPermissionsAndSale(
            hasActiveSession: commerceInventoryStore.hasActiveSession,
            hasAisV3: commerceInventoryStore.supportsAisItemPropertiesPatch,
            item: currentItem
        )
    }

    private var canEditMetadata: Bool {
        InventoryPropertiesPolicy.canEditNameAndDescription(
            hasActiveSession: commerceInventoryStore.hasActiveSession,
            hasAisV3: commerceInventoryStore.supportsAisItemPropertiesPatch,
            hasBaseUpdateFallback: commerceInventoryStore.supportsBaseItemMetadataUpdate,
            item: currentItem
        )
    }

    private var allowedMask: UInt32 {
        currentItem.effectiveAllowedMask()
    }

    private var readOnlyStatusKey: L10nKey? {
        if !commerceInventoryStore.hasActiveSession {
            return L10n.InventoryProperties.readonlyOffline
        }
        if currentItem.isLink {
            return L10n.InventoryProperties.readonlyLink
        }
        if !currentItem.canOwnerModify {
            return L10n.InventoryProperties.readonlyNoModify
        }
        if !commerceInventoryStore.supportsAisItemPropertiesPatch {
            return commerceInventoryStore.supportsBaseItemMetadataUpdate
                ? L10n.InventoryProperties.readonlyNoAis
                : L10n.InventoryProperties.readonlyUnsupported
        }
        return nil
    }

    private var parsedSalePrice: Int? {
        if saleTypeDraft == 0 {
            return 0
        }
        let trimmed = salePriceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Int(trimmed), value >= 0 else {
            return nil
        }
        return value
    }

    private func buildUpdate() -> InventoryItemPropertiesUpdate? {
        let trimmedName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }

        var update = InventoryItemPropertiesUpdate()
        if trimmedName != currentItem.name {
            update.name = trimmedName
        }
        if descriptionDraft != currentItem.description {
            update.description = descriptionDraft
        }

        if canEditPermissionsAndSale {
            var nextMask: UInt32 = currentItem.nextOwnerMask & ~InventoryPermissions.permCMT
            if nextOwnerModify { nextMask |= InventoryPermissions.permModify }
            if nextOwnerCopy { nextMask |= InventoryPermissions.permCopy }
            if nextOwnerTransfer { nextMask |= InventoryPermissions.permTransfer }
            if nextMask != currentItem.nextOwnerMask {
                update.nextOwnerMask = nextMask
            }

            let targetGroupMask: UInt32 = groupShareEnabled
                ? ((InventoryPermissions.permModify | InventoryPermissions.permCopy) & allowedMask)
                : 0
            if (targetGroupMask & InventoryPermissions.permCMT)
                != (currentItem.groupMask & InventoryPermissions.permCMT) {
                update.groupMask = targetGroupMask
            }

            let targetEveryoneMask: UInt32 = everyoneCopyEnabled
                ? (InventoryPermissions.permCopy & allowedMask)
                : 0
            if (targetEveryoneMask & InventoryPermissions.permCopy)
                != (currentItem.everyoneMask & InventoryPermissions.permCopy) {
                update.everyoneMask = targetEveryoneMask
            }

            guard let price = parsedSalePrice else { return nil }
            if saleTypeDraft != currentItem.saleType {
                update.saleType = saleTypeDraft
            }
            if price != currentItem.salePrice {
                update.salePrice = price
            }
        }

        return update
    }

    private var hasPendingChanges: Bool {
        guard canEditMetadata else { return false }
        let trimmedName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName != currentItem.name || descriptionDraft != currentItem.description {
            return true
        }
        guard canEditPermissionsAndSale else { return false }
        if groupShareEnabled != ((currentItem.groupMask & InventoryPermissions.permCMT) != 0) {
            return true
        }
        if everyoneCopyEnabled != ((currentItem.everyoneMask & InventoryPermissions.permCopy) != 0) {
            return true
        }
        if nextOwnerModify != ((currentItem.nextOwnerMask & InventoryPermissions.permModify) != 0)
            || nextOwnerCopy != ((currentItem.nextOwnerMask & InventoryPermissions.permCopy) != 0)
            || nextOwnerTransfer != ((currentItem.nextOwnerMask & InventoryPermissions.permTransfer) != 0) {
            return true
        }
        if saleTypeDraft != currentItem.saleType {
            return true
        }
        if saleTypeDraft != 0, parsedSalePrice != currentItem.salePrice {
            return true
        }
        return false
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                statusBannersSection
                detailsSection
                peopleSection
                permissionsSection
                saleSection
                identifiersSection
                if canEditMetadata {
                    saveButtonSection
                }
            }
            .padding()
        }
        .linkpointSheetChrome(
            title: L10n.InventoryProperties.title.localized(in: locale),
            dismissLabel: L10n.Shell.Common.done,
            dismissPlacement: .confirmationAction,
            onDismiss: onDismiss
        )
        .accessibilityIdentifier("inventory_item_properties_sheet")
        .task(id: item.id) {
            prefetchResidentNamesIfAllowed()
        }
    }

    @ViewBuilder
    private var statusBannersSection: some View {
        if let readOnlyKey = readOnlyStatusKey {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lock.fill")
                    .linkpointFont(.subheadline)
                    .foregroundStyle(theme.scheme.secondary.color)
                    .accessibilityHidden(true)
                Text(readOnlyKey.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(
                theme.scheme.surfaceContainerHigh.color,
                in: RoundedRectangle(cornerRadius: 10)
            )
            .accessibilityIdentifier("inventory_properties_readonly_banner")
        }

        if let inlineError {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .linkpointFont(.subheadline)
                    .foregroundStyle(theme.scheme.error.color)
                    .accessibilityHidden(true)
                Text(inlineError)
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.scheme.error.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(
                theme.scheme.errorContainer.color,
                in: RoundedRectangle(cornerRadius: 10)
            )
            .accessibilityIdentifier("inventory_properties_error_banner")
        }

        if let inlineNotice {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .linkpointFont(.subheadline)
                    .foregroundStyle(theme.scheme.primary.color)
                    .accessibilityHidden(true)
                Text(inlineNotice)
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(
                theme.scheme.surfaceContainerHigh.color,
                in: RoundedRectangle(cornerRadius: 10)
            )
            .accessibilityIdentifier("inventory_properties_notice_banner")
        }
    }

    private var detailsSection: some View {
        sectionCard(titleKey: L10n.InventoryProperties.sectionDetails) {
            VStack(alignment: .leading, spacing: 10) {
                if currentItem.isLink {
                    Label(L10n.InventoryProperties.linkBadge.key, systemImage: "link")
                        .linkpointFont(.caption, weight: .semibold)
                        .foregroundStyle(theme.scheme.primary.color)
                        .accessibilityIdentifier("inventory_properties_link_badge")
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.InventoryProperties.name.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    if canEditMetadata {
                        TextField(
                            L10n.InventoryProperties.name.localized(in: locale),
                            text: $nameDraft
                        )
                        .linkpointFont(.body)
                        .textFieldStyle(.roundedBorder)
                        .frame(minHeight: minTouchTarget)
                        .accessibilityLabel(L10n.InventoryProperties.name.key)
                        .accessibilityIdentifier("inventory_properties_name_field")
                        // Bevel per-field adoption
                        // (session 2247): the
                        // inventory properties name
                        // field takes the s2066
                        // text-field bevel host
                        // (sunken, rimless), applied
                        // on the field control,
                        // caption outside. One
                        // hundred seventy-sixth
                        // per-field adoption site,
                        // ninth plain-TextField
                        // census gap after the
                        // labeled census completed
                        // at 144 opt-in call sites
                        // (c1266 abuse coordinate,
                        // s2243 radar IM, c1267 local
                        // chat input, s2244 custom
                        // channel, s2245 crash notes,
                        // c1268 EEP preset name, s2246
                        // inventory picker search,
                        // c1269 Director focus-
                        // distance first; AO rename
                        // and Graphics preset-name
                        // alert fields deferred,
                        // system alert chrome).
                        // Enabled true: the field
                        // only renders when
                        // canEditMetadata, no
                        // disabled gate; theme env
                        // already present. The s2063
                        // gate keeps non-skeuomorph
                        // packs unchanged (host nil
                        // on shipped packs, G-544-1);
                        // overlay decorative and hit-
                        // test-transparent, label,
                        // binding, font, style,
                        // frame and accessibility
                        // untouched.
                        .textFieldWellBevelHost(
                            enabled: true,
                            isRectangular: theme.layout.cornerSmall == 0,
                            cornerSmallPt: theme.layout.cornerSmall)
                    } else {
                        Text(currentItem.name)
                            .linkpointFont(.body, weight: .medium)
                            .foregroundStyle(theme.scheme.onSurface.color)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("inventory_properties_name_value")
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.InventoryProperties.description.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    if canEditMetadata {
                        TextField(
                            L10n.InventoryProperties.descriptionPlaceholder.localized(in: locale),
                            text: $descriptionDraft
                        )
                        .linkpointFont(.body)
                        .textFieldStyle(.roundedBorder)
                        .frame(minHeight: minTouchTarget)
                        .accessibilityLabel(L10n.InventoryProperties.description.key)
                        .accessibilityIdentifier("inventory_properties_description_field")
                        // Bevel per-field adoption
                        // (mirror cycle 1270): the
                        // inventory properties
                        // description field takes
                        // the s2066 text-field
                        // bevel host (sunken,
                        // rimless), applied on the
                        // field control, caption
                        // outside. One hundred
                        // seventy-seventh per-field
                        // adoption site, tenth
                        // plain-TextField census
                        // gap after the labeled
                        // census completed at 144
                        // opt-in call sites (c1266
                        // abuse coordinate, s2243
                        // radar IM, c1267 local chat
                        // input, s2244 custom
                        // channel, s2245 crash
                        // notes, c1268 EEP preset
                        // name, s2246 inventory
                        // picker search, c1269
                        // Director focus-distance,
                        // s2247 inventory properties
                        // name first; AO rename and
                        // Graphics preset-name alert
                        // fields deferred, system
                        // alert chrome). Enabled
                        // true: the field only
                        // renders when
                        // canEditMetadata, no
                        // disabled gate; theme env
                        // already present. The s2063
                        // gate keeps non-skeuomorph
                        // packs unchanged (host nil
                        // on shipped packs, G-544-1);
                        // overlay decorative and hit-
                        // test-transparent, label,
                        // binding, font, style,
                        // frame and accessibility
                        // untouched.
                        .textFieldWellBevelHost(
                            enabled: true,
                            isRectangular: theme.layout.cornerSmall == 0,
                            cornerSmallPt: theme.layout.cornerSmall)
                    } else {
                        let desc = currentItem.description.trimmingCharacters(in: .whitespacesAndNewlines)
                        Text(desc.isEmpty ? L10n.InventoryProperties.unknownValue.localized(in: locale) : desc)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(theme.scheme.onSurface.color)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("inventory_properties_description_value")
                    }
                }

                Divider()

                metadataRow(
                    labelKey: L10n.InventoryProperties.assetType,
                    value: AssetTypeLabels.localized(in: locale).inventoryLabel(for: currentItem.assetType)
                )
                metadataRow(
                    labelKey: L10n.InventoryProperties.location,
                    value: snapshot.folderBreadcrumb(currentItem.parentId)
                )
                metadataRow(
                    labelKey: L10n.InventoryProperties.acquired,
                    value: formattedCreationDate
                )
            }
        }
    }

    private var peopleSection: some View {
        sectionCard(titleKey: L10n.InventoryProperties.sectionPeople) {
            VStack(alignment: .leading, spacing: 8) {
                residentRow(
                    labelKey: L10n.InventoryProperties.creator,
                    residentId: currentItem.creatorId,
                    identifier: "inventory_properties_creator_row"
                )
                Divider()
                residentRow(
                    labelKey: L10n.InventoryProperties.owner,
                    residentId: currentItem.ownerId,
                    identifier: "inventory_properties_owner_row"
                )
                Divider()
                HStack(alignment: .center, spacing: 8) {
                    Text(L10n.InventoryProperties.group.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(resolvedGroupLabel)
                            .linkpointFont(.subheadline, weight: .medium)
                            .foregroundStyle(theme.scheme.onSurface.color)
                            .multilineTextAlignment(.trailing)
                        if currentItem.groupOwned {
                            Text(L10n.InventoryProperties.groupOwned.key)
                                .linkpointFont(.caption2, weight: .semibold)
                                .foregroundStyle(theme.scheme.primary.color)
                        }
                    }
                }
                .frame(minHeight: minTouchTarget)
            }
        }
    }

    private var permissionsSection: some View {
        sectionCard(titleKey: L10n.InventoryProperties.sectionPermissions) {
            VStack(alignment: .leading, spacing: 10) {
                metadataRow(
                    labelKey: L10n.InventoryProperties.ownerPermissions,
                    value: permissionSummary(for: currentItem.ownerMask)
                )
                metadataRow(
                    labelKey: L10n.InventoryProperties.basePermissions,
                    value: permissionSummary(for: currentItem.baseMask)
                )

                Divider()

                AccessibleSwitchRow(
                    title: L10n.InventoryProperties.shareWithGroup.localized(in: locale),
                    isOn: $groupShareEnabled,
                    enabled: canEditPermissionsAndSale
                        && (allowedMask & (InventoryPermissions.permModify | InventoryPermissions.permCopy)) != 0,
                    accessibilityIdentifier: "inventory_properties_group_share_toggle"
                )

                AccessibleSwitchRow(
                    title: L10n.InventoryProperties.allowEveryoneCopy.localized(in: locale),
                    isOn: $everyoneCopyEnabled,
                    enabled: canEditPermissionsAndSale
                        && (allowedMask & InventoryPermissions.permCopy) != 0,
                    accessibilityIdentifier: "inventory_properties_everyone_copy_toggle"
                )

                Divider()

                Text(L10n.InventoryProperties.nextOwnerHeading.key)
                    .linkpointFont(.caption, weight: .semibold)
                    .foregroundStyle(.secondary)

                AccessibleSwitchRow(
                    title: L10n.InventoryProperties.permModify.localized(in: locale),
                    isOn: $nextOwnerModify,
                    enabled: canEditPermissionsAndSale
                        && (allowedMask & InventoryPermissions.permModify) != 0,
                    accessibilityIdentifier: "inventory_properties_next_owner_modify_toggle"
                )

                AccessibleSwitchRow(
                    title: L10n.InventoryProperties.permCopy.localized(in: locale),
                    isOn: $nextOwnerCopy,
                    enabled: canEditPermissionsAndSale
                        && (allowedMask & InventoryPermissions.permCopy) != 0,
                    accessibilityIdentifier: "inventory_properties_next_owner_copy_toggle"
                )

                AccessibleSwitchRow(
                    title: L10n.InventoryProperties.permTransfer.localized(in: locale),
                    isOn: $nextOwnerTransfer,
                    enabled: canEditPermissionsAndSale
                        && (allowedMask & InventoryPermissions.permTransfer) != 0,
                    accessibilityIdentifier: "inventory_properties_next_owner_transfer_toggle"
                )
            }
        }
    }

    private var saleSection: some View {
        sectionCard(titleKey: L10n.InventoryProperties.sectionSale) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L10n.InventoryProperties.saleType.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker(
                        L10n.InventoryProperties.saleType.localized(in: locale),
                        selection: $saleTypeDraft
                    ) {
                        Text(L10n.InventoryProperties.saleNotForSale.key).tag(0)
                        Text(L10n.InventoryProperties.saleOriginal.key).tag(1)
                        Text(L10n.InventoryProperties.saleCopy.key).tag(2)
                        Text(L10n.InventoryProperties.saleContents.key).tag(3)
                    }
                    .labelsHidden()
                    .disabled(!canEditPermissionsAndSale)
                    .accessibilityIdentifier("inventory_properties_sale_type_picker")
                }
                .frame(minHeight: minTouchTarget)

                if saleTypeDraft != 0 {
                    HStack(spacing: 12) {
                        Text(L10n.InventoryProperties.salePrice.key)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        TextField(
                            L10n.InventoryProperties.salePrice.localized(in: locale),
                            text: $salePriceText
                        )
                        .linkpointMonospacedFont(.subheadline)
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 120, minHeight: minTouchTarget)
                        #if canImport(UIKit)
                            .keyboardType(.numberPad)
                        #endif
                        .disabled(!canEditPermissionsAndSale)
                        .accessibilityLabel(L10n.InventoryProperties.salePrice.key)
                        .accessibilityIdentifier("inventory_properties_sale_price_field")
                        // Bevel per-field adoption
                        // (session 2248): the
                        // inventory properties sale
                        // price field takes the
                        // s2066 text-field bevel
                        // host (sunken, rimless),
                        // applied on the field
                        // control, caption outside.
                        // One hundred seventy-
                        // eighth per-field adoption
                        // site, eleventh plain-
                        // TextField census gap after
                        // the labeled census
                        // completed at 144 opt-in
                        // call sites (c1266 abuse
                        // coordinate, s2243 radar
                        // IM, c1267 local chat
                        // input, s2244 custom
                        // channel, s2245 crash
                        // notes, c1268 EEP preset
                        // name, s2246 inventory
                        // picker search, c1269
                        // Director focus-distance,
                        // s2247 inventory properties
                        // name, c1270 inventory
                        // properties description
                        // first; AO rename and
                        // Graphics preset-name alert
                        // fields deferred, system
                        // alert chrome). Enabled
                        // forwarded from
                        // canEditPermissionsAndSale,
                        // matching the field's
                        // disabled gate; theme env
                        // already present. The s2063
                        // gate keeps non-skeuomorph
                        // packs unchanged (host nil
                        // on shipped packs, G-544-1);
                        // overlay decorative and
                        // hit-test-transparent,
                        // label, binding, font,
                        // style, alignment, frame,
                        // keyboard, disabled and
                        // accessibility untouched.
                        .textFieldWellBevelHost(
                            enabled: canEditPermissionsAndSale,
                            isRectangular: theme.layout.cornerSmall == 0,
                            cornerSmallPt: theme.layout.cornerSmall)
                    }
                }
            }
        }
    }

    private var identifiersSection: some View {
        sectionCard(titleKey: L10n.InventoryProperties.sectionIdentifiers) {
            VStack(alignment: .leading, spacing: 10) {
                uuidCopyRow(
                    titleKey: L10n.InventoryProperties.itemUuid,
                    buttonKey: L10n.InventoryProperties.copyItemUuid,
                    uuid: currentItem.id,
                    identifier: "inventory_properties_copy_item_uuid"
                )

                if InventoryGiveConsolidationPolicy.showsCopyAssetUuid(assetId: currentItem.assetId),
                   let assetId = currentItem.assetId {
                    Divider()
                    uuidCopyRow(
                        titleKey: L10n.InventoryProperties.assetUuid,
                        buttonKey: L10n.InventoryProperties.copyAssetUuid,
                        uuid: assetId,
                        identifier: "inventory_properties_copy_asset_uuid"
                    )
                }
            }
        }
    }

    private var saveButtonSection: some View {
        Button {
            Task { await saveChanges() }
        } label: {
            HStack(spacing: 8) {
                if isSaving {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(
                    isSaving
                        ? L10n.InventoryProperties.saving.key
                        : L10n.InventoryProperties.saveChanges.key
                )
                .linkpointFont(.subheadline, weight: .semibold)
            }
            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!hasPendingChanges || isSaving)
        .accessibilityLabel(
            isSaving
                ? L10n.InventoryProperties.saving.key
                : L10n.InventoryProperties.saveChanges.key
        )
        .accessibilityIdentifier("inventory_properties_save_button")
    }

    private func sectionCard<Content: View>(
        titleKey: L10nKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(titleKey.key)
                .linkpointFont(.subheadline, weight: .semibold)
                .foregroundStyle(theme.scheme.onSurface.color)
                .linkpointHeading(.h3)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            theme.scheme.surfaceContainerLow.color,
            in: RoundedRectangle(cornerRadius: 12)
        )
    }

    private func metadataRow(labelKey: L10nKey, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(labelKey.key)
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .linkpointFont(.subheadline)
                .foregroundStyle(theme.scheme.onSurface.color)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private func residentRow(
        labelKey: L10nKey,
        residentId: UUID,
        identifier: String
    ) -> some View {
        let isNull = residentId == InventoryStreaming.nullUuid
        let displayValue: String = {
            if !canShowNames {
                return L10n.InventoryProperties.redactedName.localized(in: locale)
            }
            if isNull {
                return L10n.InventoryProperties.unknownValue.localized(in: locale)
            }
            return socialChatStore.resolveViewerUriAgentName(for: residentId)
                ?? residentId.uuidString.lowercased()
        }()

        if canShowNames && !isNull {
            Button {
                socialChatStore.openProfile(id: residentId, name: displayValue)
            } label: {
                HStack(spacing: 8) {
                    Text(labelKey.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(displayValue)
                        .linkpointFont(.subheadline, weight: .medium)
                        .foregroundStyle(theme.scheme.primary.color)
                        .multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.forward")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: minTouchTarget)
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityLabel(
                L10n.InventoryProperties.openProfileA11y.formatted(
                    in: locale,
                    values: ["name": displayValue]
                )
            )
            .accessibilityIdentifier(identifier)
        } else {
            HStack(spacing: 8) {
                Text(labelKey.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(displayValue)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .multilineTextAlignment(.trailing)
            }
            .frame(minHeight: minTouchTarget)
            .accessibilityIdentifier(identifier)
        }
    }

    private func uuidCopyRow(
        titleKey: L10nKey,
        buttonKey: L10nKey,
        uuid: UUID,
        identifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titleKey.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            Text(uuid.uuidString.lowercased())
                .linkpointMonospacedFont(.footnote)
                .foregroundStyle(theme.scheme.onSurface.color)
                .textSelection(.enabled)
            Button {
                copyUuid(uuid, labelKey: titleKey)
            } label: {
                Label(buttonKey.key, systemImage: "doc.on.doc")
                    .linkpointFont(.subheadline, weight: .medium)
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(buttonKey.key)
            .accessibilityIdentifier(identifier)
        }
    }

    private var formattedCreationDate: String {
        guard currentItem.creationDate > 0 else {
            return L10n.InventoryProperties.unknownValue.localized(in: locale)
        }
        let date = Date(timeIntervalSince1970: TimeInterval(currentItem.creationDate))
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private var resolvedGroupLabel: String {
        guard currentItem.groupId != InventoryStreaming.nullUuid else {
            return L10n.InventoryProperties.groupNone.localized(in: locale)
        }
        return socialChatStore.resolveViewerUriGroupName(for: currentItem.groupId)
            ?? currentItem.groupId.uuidString.lowercased()
    }

    private func permissionSummary(for mask: UInt32) -> String {
        var parts: [String] = []
        if (mask & InventoryPermissions.permModify) != 0 {
            parts.append(L10n.InventoryProperties.permModify.localized(in: locale))
        }
        if (mask & InventoryPermissions.permCopy) != 0 {
            parts.append(L10n.InventoryProperties.permCopy.localized(in: locale))
        }
        if (mask & InventoryPermissions.permTransfer) != 0 {
            parts.append(L10n.InventoryProperties.permTransfer.localized(in: locale))
        }
        if parts.isEmpty {
            return L10n.InventoryProperties.permNone.localized(in: locale)
        }
        return parts.joined(separator: " · ")
    }

    private func prefetchResidentNamesIfAllowed() {
        guard canShowNames else { return }
        if currentItem.creatorId != InventoryStreaming.nullUuid {
            socialChatStore.requestViewerUriAgentNameIfNeeded(for: currentItem.creatorId)
        }
        if currentItem.ownerId != InventoryStreaming.nullUuid {
            socialChatStore.requestViewerUriAgentNameIfNeeded(for: currentItem.ownerId)
        }
    }

    private func copyUuid(_ uuid: UUID, labelKey: L10nKey) {
        PlatformBridge.copyToClipboard(uuid.uuidString.lowercased())
        let template = L10n.InventoryProperties.copiedUuid.localized(in: locale)
        let label = labelKey.localized(in: locale)
        if let notice = InventoryGiveConsolidationPolicy.copiedUuidNotice(
            template: template,
            label: label
        ) {
            inlineNotice = notice
            inlineError = nil
            onNotice(notice)
        }
    }

    @MainActor
    private func saveChanges() async {
        guard !isSaving else { return }
        inlineError = nil
        inlineNotice = nil

        guard let draftUpdate = buildUpdate(),
              let sanitized = InventoryPropertiesPolicy.sanitized(
                  item: currentItem,
                  update: draftUpdate
              )
        else {
            inlineError = L10n.InventoryProperties.errorInvalid.localized(in: locale)
            return
        }

        isSaving = true
        defer { isSaving = false }

        do {
            let updated = try await commerceInventoryStore.updateInventoryItemProperties(
                itemId: currentItem.id,
                update: sanitized
            )
            syncDrafts(from: updated)
            let savedMessage = L10n.InventoryProperties.savedNotice.localized(in: locale)
            inlineNotice = savedMessage
            onNotice(savedMessage)
        } catch let error as CommerceInventoryStore.InventoryPropertiesError {
            switch error {
            case .invalidUpdate:
                inlineError = L10n.InventoryProperties.errorInvalid.localized(in: locale)
            case .unsupportedPermissionsMutation:
                inlineError = L10n.InventoryProperties.errorUnsupportedPerms.localized(in: locale)
            default:
                inlineError = L10n.InventoryProperties.errorSaveFailed.localized(in: locale)
            }
        } catch {
            inlineError = L10n.InventoryProperties.errorSaveFailed.localized(in: locale)
        }
    }

    private func syncDrafts(from updated: InventoryItemInfo) {
        nameDraft = updated.name
        descriptionDraft = updated.description
        groupShareEnabled = (updated.groupMask & InventoryPermissions.permCMT) != 0
        everyoneCopyEnabled = (updated.everyoneMask & InventoryPermissions.permCopy) != 0
        nextOwnerModify = (updated.nextOwnerMask & InventoryPermissions.permModify) != 0
        nextOwnerCopy = (updated.nextOwnerMask & InventoryPermissions.permCopy) != 0
        nextOwnerTransfer = (updated.nextOwnerMask & InventoryPermissions.permTransfer) != 0
        saleTypeDraft = updated.saleType
        salePriceText = "\(max(0, updated.salePrice))"
    }
}
