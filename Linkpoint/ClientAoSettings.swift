import SwiftUI

// MARK: - Client-side AO settings (D261) — iOS shell side

//
// The "Animation Overrider" sheet: the master toggle,
// the set picker + create / delete, the stand-cycle
// stepper + shuffle + override-sits, the 13-slot picker
// with the assigned animations and inline "Playing now"
// feedback, and the live runtime read-out.
// Touch-first, per-account persistence. The sheet reads
// the app-level client-AO store + adapter; its
// mutations re-evaluate the live session through the
// adapter (the LOD `lodFactor` pattern): until a session
// exists the values persist only, and the adapter pushes
// them on attach / on change.
//
// THIS SHEET IS NOT THE U-52 ANIMATION OVERRIDE PANE.
// iOS has no U-52 pane — only citations (`Poser.swift`
// cites `BuiltInAnimations`, `AnimationOverride.kt:
// 101-117`; `CmdLinePreferences.swift` has the `cao`
// command). This sheet drives the D261 client-side AO
// the Android trunk landed in a60b1d1c: 13 locomotion
// slots, named sets, AoCodec line records. The footer
// below says so in plain words.
//
// iOS parameters: this is a SwiftUI SHEET presented
// from the connected view's settings buttons (see the
// `LinkpointApp.swift` patch in the landing note),
// following the `WorldInputSettingsView` sheet pattern
// (`LinkpointApp.swift:516`) — there are no
// Settings-window tabs on iOS and no menu bar. The
// trunk's drawer shape (420 dp max width, TopStart
// anchored, `ActiveWorldTool.AO`, toolbar chip "AO ·
// <slot>") has no iOS equivalent and is not copied:
// there is no floatPanel / drag / minimise on iOS, and
// the entry point is this sheet, not a toolbar chip.
// Every row is at least 48 pt tall (spec S16 / trap
// T1, the iOS 48 pt touch floor). Touch-first inventory
// picking and ZHAO II notecard import are the primary
// paths when connected with loaded inventory, while
// manual UUID entry stays available inside a collapsed
// disclosure section for offline or external-asset use.

private enum AoInventoryPickerRequest: Identifiable {
    case animation
    case zhaoNotecard

    var id: String {
        switch self {
        case .animation: return "animation"
        case .zhaoNotecard: return "zhao_notecard"
        }
    }
}

struct ClientAoSettingsView: View {
    var store: ClientAoStore
    var adapter: ClientAoSessionAdapter
    var embeddedInNavigationStack: Bool = false
    var onStopAllAnimations: (() -> Void)?
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale

    @State private var selectedSlot: ClientAoSlot = .stand
    @State private var newSetName: String = ""
    @State private var newAnimName: String = ""
    @State private var newAnimAssetId: String = ""
    @State private var showManualUuidEntry: Bool = false
    @State private var activeInventoryPicker: AoInventoryPickerRequest?
    @State private var isImportingZhao: Bool = false
    @State private var zhaoImportStatusMessage: String?
    @State private var zhaoImportError: String?
    @State private var stopAnimationsStatusMessage: String?
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    var body: some View {
        content
            .linkpointSheetChrome(
                title: L10n.Shell.Ui.animationOverrider,
                embeddedInNavigationStack: embeddedInNavigationStack
            )
    }

    private var content: some View {
        let activeSet = store.profile.activeSet()
        return Form {
            Section(L10n.Shell.Ao.animationOverrider.key) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Ao.enableClientSideAo.localized(in: locale),
                    isOn: Binding(
                        get: { store.profile.enabled },
                        set: { newValue in
                            store.setEnabled(newValue)
                            adapter.reevaluate(profile: store.profile)
                        }
                    )
                )
                .help(L10n.Shell.Ui.replaceTheBuiltInLocomotionAnimations.key)
                Text(liveSubtitle)
                    .linkpointFont(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L10n.Shell.Ui.aoStatus.formatted(in: locale, ["v1": "\(liveSubtitle)"]))
                if let error = store.lastError ?? adapter.lastError {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }

            Section(L10n.Shell.Ao.aoSets.key) {
                Picker(L10n.Shell.Ao.set.key, selection: Binding(
                    get: { store.profile.activeSetId },
                    set: { newValue in
                        store.selectSet(id: newValue)
                        adapter.reevaluate(profile: store.profile)
                    }
                )) {
                    ForEach(store.profile.sets, id: \.id) { set in
                        Text("\(set.name) (\(set.totalAnimationCount()))").tag(set.id)
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: 48)
                .help(L10n.Shell.Ui.theAoSetToPlaySets.key)
                HStack(alignment: .bottom) {
                    AccessibleLabeledTextField(
                        L10n.Shell.Ao.newSetName.key,
                        text: $newSetName,
                        minHeight: 48
                    )
                    .onSubmit { createSet() }
                    Button(L10n.Shell.Common.create.key) { createSet() }
                        .frame(minHeight: 48)
                        .disabled(newSetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help(L10n.Shell.Ui.createASetWithThisName.key)
                    if store.profile.sets.count > 1 {
                        Button(L10n.Shell.Ao.deleteSet.key, role: .destructive) {
                            let targetId = activeSet.id
                            let targetName = activeSet.name
                            pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
                                .deleteAoSet,
                                name: targetName,
                                cancelLabel: L10n.Common.cancel.localized(in: locale)
                            ) {
                                store.deleteSet(id: targetId)
                                adapter.reevaluate(profile: store.profile)
                            }
                        }
                        .frame(minHeight: 48)
                        .help(L10n.Shell.Ui.deleteTheActiveSetTheLast.key)
                        .accessibilityIdentifier("ao_delete_set_button")
                    }
                }
                Button(L10n.Shell.Ao.importZhaoNotecard.key) {
                    activeInventoryPicker = .zhaoNotecard
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: 48)
                .disabled(!canBrowseInventory || isImportingZhao)
                .help(L10n.Shell.Ao.importZhaoNotecardHelp.key)
                .accessibilityIdentifier("ao_import_zhao_button")
                if isImportingZhao {
                    AccessibleLoadingRow(
                        L10n.Shell.Ao.importingZhaoNotecard.localized(in: locale),
                        font: .footnote
                    )
                }
                if !canBrowseInventory {
                    Text(L10n.Shell.Ao.connectToBrowseInventoryHint.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let zhaoImportStatusMessage {
                    Text(zhaoImportStatusMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(zhaoImportStatusMessage)
                }
                if let zhaoImportError {
                    Text(zhaoImportError)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section(L10n.Shell.Ao.standCycling.key) {
                HStack {
                    Button(L10n.Shell.Ao.nextStand.key) {
                        adapter.cycleStandNow(profile: store.profile)
                    }
                    .frame(minHeight: 48)
                    .disabled(!store.profile.enabled || activeSet.animationsFor(.stand).count <= 1)
                    .help(L10n.Shell.Ui.advanceToTheNextStandAnimation.key)
                    AccessibleInlineToggle(
                        title: L10n.Shell.Ao.shuffleStands.localized(in: locale),
                        isOn: Binding(
                            get: { activeSet.randomizeStands },
                            set: { newValue in
                                store.updateActiveSetOptions(randomizeStands: newValue)
                                adapter.reevaluate(profile: store.profile)
                            }
                        ),
                        accessibilityLabel: L10n.Shell.Ao.shuffleStands.localized(in: locale)
                    )
                    .help(L10n.Shell.Ui.pickTheNextStandAnimationAt.key)
                }
                Stepper(value: Binding(
                    get: { activeSet.standCycleSeconds },
                    set: { newValue in
                        store.updateActiveSetOptions(standCycleSeconds: newValue)
                        adapter.reevaluate(profile: store.profile)
                    }
                ), in: 5 ... 180, step: 5) {
                    Text(AppLocalization.string("ao.stand_cycle_seconds", locale: locale, placeholders: ["seconds": "\(activeSet.standCycleSeconds)"]))
                }
                .frame(minHeight: 48)
                .help(L10n.Shell.Ui.howLongEachStandAnimationPlays.key)
                AccessibleSwitchRow(
                    title: L10n.Shell.Ao.overrideFurnitureSits.localized(in: locale),
                    isOn: Binding(
                        get: { activeSet.overrideSits },
                        set: { newValue in
                            store.updateActiveSetOptions(overrideSits: newValue)
                            adapter.reevaluate(profile: store.profile)
                        }
                    )
                )
                .help(L10n.Shell.Ui.onYourSitAnimationPlaysWhen.key)
            }

            Section(L10n.Shell.Ao.animationSlots.key) {
                Picker(L10n.Shell.Ao.slot.key, selection: $selectedSlot) {
                    ForEach(ClientAoSlot.allCases, id: \.self) { slot in
                        let count = activeSet.animationsFor(slot).count
                        Text(count > 0 ? "\(slot.shortLabel) (\(count))" : slot.shortLabel).tag(slot)
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: 48)
                .help(L10n.Shell.Ui.theLocomotionSlotTheseAnimationsOverride.key)
                let assigned = activeSet.animationsFor(selectedSlot)
                Text("\(selectedSlot.label) (\(assigned.count))")
                    .linkpointFont(.headline)
                    .linkpointHeading(.h3)
                if assigned.isEmpty {
                    Text(AppLocalization.string("ao.slot_empty_hint", locale: locale, placeholders: ["slot": selectedSlot.label.lowercased()]))
                        .linkpointFont(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(assigned, id: \.assetId) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.name)
                                    .lineLimit(1)
                                if adapter.runtime.enabled && adapter.runtime.playingAssetId == entry.assetId {
                                    Text(L10n.Shell.Ao.playingNow.key)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button(L10n.Shell.Common.remove.key) {
                                store.removeAnimation(slot: selectedSlot, assetId: entry.assetId)
                                adapter.reevaluate(profile: store.profile)
                            }
                            .frame(minHeight: 48)
                            .linkpointEntityActionLabel(
                                action: L10n.Shell.Common.remove.localized(in: locale),
                                entity: entry.name,
                                fallbackEntity: "animation"
                            )
                            .help(L10n.Shell.Ui.removeFrom.formatted(in: locale, ["v1": "\(entry.name)", "v2": "\(selectedSlot.label)"]))
                        }
                        .frame(minHeight: 48)
                    }
                }
                Button(L10n.Shell.Ao.pickFromInventory.key) {
                    activeInventoryPicker = .animation
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, minHeight: 48)
                .disabled(!canBrowseInventory)
                .help(L10n.Shell.Ao.pickFromInventoryHelp.key)
                .accessibilityIdentifier("ao_pick_from_inventory_button")
                if !canBrowseInventory {
                    Text(L10n.Shell.Ao.connectToBrowseInventoryHint.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                DisclosureGroup(
                    L10n.Shell.Ao.addByUuid.key,
                    isExpanded: $showManualUuidEntry
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        AccessibleLabeledTextField(
                            L10n.Shell.Ao.animationName.key,
                            text: $newAnimName,
                            minHeight: 48
                        )
                        AccessibleLabeledTextField(
                            L10n.Shell.Ao.assetUuid.key,
                            text: $newAnimAssetId,
                            minHeight: 48
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { addAnimation() }
                        Button(L10n.Shell.Common.add.key) { addAnimation() }
                            .frame(minHeight: 48)
                            .disabled(!canAddAnimation)
                            .help(L10n.Shell.Ui.addThisAnimationToTheSelected.key)
                    }
                    .padding(.top, 4)
                }
                .frame(minHeight: 48)
                .accessibilityIdentifier("ao_add_by_uuid_disclosure")
            }

            Section(L10n.Shell.Ao.nowPlaying.key) {
                if adapter.isConnected {
                    Text(AppLocalization.string("ao.runtime.slot_value", locale: locale, placeholders: ["slot": adapter.runtime.detectedSlot.shortLabel]))
                    Text(AppLocalization.string("ao.runtime.playing_value", locale: locale, placeholders: ["name": adapter.runtime.playingName ?? "—"]))
                } else {
                    Text(L10n.Shell.Ao.notConnectedTheAoApplies.key)
                        .foregroundStyle(.secondary)
                }
            }

            if let onStopAllAnimations {
                Section {
                    Button(L10n.Shell.Docked.stopAllAnimations.key) {
                        onStopAllAnimations()
                        stopAnimationsStatusMessage = L10n.Shell.Docked.stoppedAllAnimations.localized(in: locale)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityIdentifier("ao_stop_all_animations_button")

                    if let stopAnimationsStatusMessage {
                        Text(stopAnimationsStatusMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus(stopAnimationsStatusMessage)
                    }
                } header: {
                    Text(L10n.Shell.Docked.liveControls.key)
                        .accessibilityAddTraits(.isHeader)
                }
            }

            Section {
                Button(L10n.Shell.Ao.resetToViewerDefaults.key, role: .destructive) {
                    pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
                        .resetAoDefaults,
                        cancelLabel: L10n.Common.cancel.localized(in: locale)
                    ) {
                        store.resetToViewerDefaults()
                        adapter.reevaluate(profile: store.profile)
                    }
                }
                .frame(minHeight: 48)
                .help(L10n.Shell.Ui.turnTheAoOffAndRestore.key)
                .accessibilityIdentifier("ao_reset_defaults_button")
            } footer: {
                Text(L10n.Shell.Ao.thisIsTheD261Client.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .destructiveConfirmation($pendingDestructiveAction)
        .sheet(item: $activeInventoryPicker) { request in
            switch request {
            case .animation:
                InventoryAssetPickerSheetView(
                    filterMode: .assetType(InventoryAssetPickerLogic.assetAnimation),
                    title: L10n.Shell.Ao.pickFromInventoryTitle.localized(in: locale),
                    onSelectItem: { item in
                        handlePickedAnimation(item)
                    },
                    onDismiss: {
                        activeInventoryPicker = nil
                    }
                )
                .environment(commerceInventoryStore)
            case .zhaoNotecard:
                InventoryAssetPickerSheetView(
                    filterMode: .assetType(InventoryAssetPickerLogic.assetNotecard),
                    title: L10n.Shell.Ao.importZhaoNotecardTitle.localized(in: locale),
                    onSelectItem: { item in
                        handlePickedZhaoNotecard(item)
                    },
                    onDismiss: {
                        activeInventoryPicker = nil
                    }
                )
                .environment(commerceInventoryStore)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
    }

    /// The live subtitle, mirroring the trunk drawer's
    /// `liveSubtitle` (`WorldAoDrawer.kt:92`).
    private var liveSubtitle: String {
        let activeSet = store.profile.activeSet()
        if !store.profile.enabled {
            return "Off · \(activeSet.name) (\(activeSet.totalAnimationCount()) anims)"
        }
        if !adapter.isConnected {
            return "On · \(activeSet.name) (\(activeSet.totalAnimationCount()) anims) — applies on connect"
        }
        let runtime = adapter.runtime
        if let playingName = runtime.playingName {
            return "\(runtime.detectedSlot.shortLabel) · \(playingName)"
        }
        if runtime.detectedSlot == .sit && !activeSet.overrideSits {
            return "Paused on furniture sit"
        }
        return "Active · \(runtime.detectedSlot.shortLabel) (no override assigned)"
    }

    private var canBrowseInventory: Bool {
        adapter.isConnected && commerceInventoryStore.inventorySnapshot.rootId != nil
    }

    private var canAddAnimation: Bool {
        !newAnimName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && UUID(uuidString: newAnimAssetId.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
    }

    private func createSet() {
        guard store.createSet(name: newSetName) != nil else { return }
        newSetName = ""
        adapter.reevaluate(profile: store.profile)
    }

    private func addAnimation() {
        guard canAddAnimation,
              let assetId = UUID(uuidString: newAnimAssetId.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        let name = newAnimName.trimmingCharacters(in: .whitespacesAndNewlines)
        store.addAnimation(slot: selectedSlot, itemId: nil, assetId: assetId, name: name)
        newAnimName = ""
        newAnimAssetId = ""
        adapter.reevaluate(profile: store.profile)
    }

    private func handlePickedAnimation(_ item: InventoryItemInfo) {
        let snapshot = commerceInventoryStore.inventorySnapshot
        guard let assetId = InventoryAssetPickerLogic.resolveAssetId(in: snapshot, item: item) else {
            return
        }
        let trimmedName = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmedName.isEmpty ? assetId.uuidString.lowercased() : trimmedName
        store.addAnimation(slot: selectedSlot, itemId: item.id, assetId: assetId, name: name)
        adapter.reevaluate(profile: store.profile)
    }

    private func handlePickedZhaoNotecard(_ item: InventoryItemInfo) {
        let snapshot = commerceInventoryStore.inventorySnapshot
        guard let assetId = InventoryAssetPickerLogic.resolveAssetId(in: snapshot, item: item) else {
            zhaoImportStatusMessage = nil
            zhaoImportError = L10n.Shell.Ao.zhaoNotecardMissingAsset.localized(in: locale)
            return
        }
        let setName = ClientAoZhaoParser.defaultSetName(forNotecardName: item.name)
        let parentFolderId = item.parentId
        isImportingZhao = true
        zhaoImportError = nil
        zhaoImportStatusMessage = nil

        Task { @MainActor in
            defer { isImportingZhao = false }
            do {
                let notecardText = try await fetchNotecardTextAsync(assetId: assetId)
                if !commerceInventoryStore.inventorySnapshot.loaded.contains(parentFolderId) {
                    try? await commerceInventoryStore.fetchInventoryFolder(id: parentFolderId)
                }
                let latestSnapshot = commerceInventoryStore.inventorySnapshot
                let parsed = ClientAoZhaoParser.parse(notecardText)
                let result = ClientAoZhaoParser.resolve(
                    parsed,
                    in: latestSnapshot,
                    folderId: parentFolderId
                )
                guard store.importSet(name: setName, slots: result.slots) != nil else {
                    return
                }
                adapter.reevaluate(profile: store.profile)
                zhaoImportStatusMessage = result.summaryMessage(setName: setName)
            } catch {
                zhaoImportError = error.localizedDescription
            }
        }
    }

    private func fetchNotecardTextAsync(assetId: UUID) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            commerceInventoryStore.fetchNotecardText(assetId: assetId) { text, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: text ?? "")
                }
            }
        }
    }
}
