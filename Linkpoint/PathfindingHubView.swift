// PathfindingHubView.swift — Native SwiftUI Pathfinding management hub
// (`MoreScreen.pathfinding`, `WorldToolsMenuItem.pathfinding`) with Linksets
// and Characters tabs, walkability coefficient A–D editing, terrain walkability,
// character CPU sorting, and capability-gated object actions with confirmation.
//
// Excluded from `Package.swift` (app-only SwiftUI view using `#if canImport(UIKit)`
// accessibility modifiers from `AccessibleControls.swift`), registered in
// `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`.

import SwiftUI

private enum PathfindingCharacterConfirmation: Identifiable, Equatable {
    case returnCharacter(PathfindingCharacterRecord)
    case deleteCharacter(PathfindingCharacterRecord)

    var id: String {
        switch self {
        case .returnCharacter(let record): return "return_\(record.id.uuidString)"
        case .deleteCharacter(let record): return "delete_\(record.id.uuidString)"
        }
    }
}

struct PathfindingHubView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(PathfindingStore.self) private var pathfindingStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    @State private var selectedTab: PathfindingHubTab = .linksets
    @State private var searchQuery = ""
    @State private var selectedTypeFilter: PathfindingLinksetUseType?
    @State private var characterSortOrder: PathfindingCharacterSortOrder = .cpuDescending
    @State private var pendingDrafts: [UUID: PathfindingLinksetUpdate] = [:]
    @State private var terrainDraft: PathfindingWalkabilityCoefficients = .default
    @State private var pendingConfirmation: PathfindingCharacterConfirmation?

    private var capabilities: LinkpointBaseCapabilities {
        teleportStore.parcelCapabilities
    }

    private var filteredLinksets: [PathfindingLinksetRecord] {
        PathfindingPolicy.filterLinksets(
            pathfindingStore.linksets,
            filter: PathfindingLinksetFilter(
                query: searchQuery,
                useType: selectedTypeFilter
            )
        )
    }

    private var sortedCharacters: [PathfindingCharacterRecord] {
        PathfindingPolicy.sortCharacters(
            pathfindingStore.characters,
            query: searchQuery,
            sortOrder: characterSortOrder
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            if pathfindingStore.capabilityAvailability != .available {
                unavailableNotice
            } else {
                tabPicker
                Divider()
                contentList
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            verbatimTitle: MoreScreen.pathfinding.localizedLabel(in: locale),
            showsDismissButton: true
        )
        .accessibilityIdentifier("pathfinding_hub_view")
        .confirmationDialog(
            L10n.Shell.RegionEstate.confirmTitle.key,
            isPresented: Binding(
                get: { pendingConfirmation != nil },
                set: { if !$0 { pendingConfirmation = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingConfirmation
        ) { confirmation in
            Button(L10n.Shell.RegionEstate.confirmProceed.key, role: .destructive) {
                executeCharacterConfirmation(confirmation)
                pendingConfirmation = nil
            }
            .accessibilityIdentifier("pathfinding_confirm_proceed_button")
            Button(L10n.Common.cancel.key, role: .cancel) {
                pendingConfirmation = nil
            }
        } message: { confirmation in
            switch confirmation {
            case .returnCharacter:
                Text(L10n.Shell.Pathfinding.confirmReturnMessage.key)
            case .deleteCharacter:
                Text(L10n.Shell.Pathfinding.confirmDeleteMessage.key)
            }
        }
        .task {
            await pathfindingStore.refreshAll()
            if let terrain = pathfindingStore.terrainCoefficients {
                terrainDraft = terrain
            }
        }
        .onChange(of: lifecycleStore.sessionCapabilities) { _, _ in
            Task {
                await pathfindingStore.refreshAll()
            }
        }
    }

    // MARK: - Unavailable State

    private var unavailableNotice: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                        .linkpointFont(.title2)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .accessibilityHidden(true)
                    Text(L10n.Shell.Pathfinding.unavailableTitle.key)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                }
                Text(L10n.Shell.Pathfinding.unavailableBody.key)
                    .linkpointFont(.body)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("pathfinding_unavailable_notice")
    }

    // MARK: - Tab Picker

    private var tabPicker: some View {
        Picker(L10n.Shell.Pathfinding.tabLinksets.key, selection: $selectedTab) {
            Text(L10n.Shell.Pathfinding.tabLinksets.key).tag(PathfindingHubTab.linksets)
            Text(L10n.Shell.Pathfinding.tabCharacters.key).tag(PathfindingHubTab.characters)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityIdentifier("pathfinding_tab_picker")
    }

    // MARK: - Tab Content

    private var contentList: some View {
        List {
            Section {
                AccessibleLabeledTextField(
                    L10n.Shell.Pathfinding.filterPlaceholder.localized(in: locale),
                    text: $searchQuery,
                    accessibilityIdentifier: "pathfinding_search_field"
                )
                Button {
                    Task {
                        await pathfindingStore.refreshAll()
                        if let terrain = pathfindingStore.terrainCoefficients {
                            terrainDraft = terrain
                        }
                    }
                } label: {
                    Label(L10n.Shell.Pathfinding.refreshAction.key, systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(pathfindingStore.isLoading)
                .accessibilityIdentifier("pathfinding_refresh_button")

                if let errorKind = pathfindingStore.lastError {
                    Text(AppLocalization.string(errorKind.spec.key, locale: locale))
                        .linkpointFont(.footnote)
                        .foregroundStyle(theme.statusColor(.error))
                        .accessibilityIdentifier("pathfinding_error_banner")
                }
            }

            switch selectedTab {
            case .linksets:
                linksetsSections
            case .characters:
                charactersSections
            }
        }
    }

    // MARK: - Linksets Tab

    @ViewBuilder
    private var linksetsSections: some View {
        Section {
            Picker(L10n.Shell.Pathfinding.useTypeLabel.key, selection: $selectedTypeFilter) {
                Text(L10n.Shell.Pathfinding.filterAllTypes.key).tag(PathfindingLinksetUseType?.none)
                ForEach(PathfindingLinksetUseType.allCases) { useType in
                    Text(useType.displayLabel).tag(PathfindingLinksetUseType?.some(useType))
                }
            }
            .pickerStyle(.menu)
            .frame(minHeight: 44)
            .accessibilityIdentifier("pathfinding_use_type_filter")

            if !pendingDrafts.isEmpty {
                Button {
                    let updates = Array(pendingDrafts.values)
                    Task {
                        let ok = await pathfindingStore.updateLinksets(updates)
                        if ok {
                            pendingDrafts.removeAll()
                        }
                    }
                } label: {
                    Label(L10n.Shell.Pathfinding.applyChanges.key, systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .disabled(pathfindingStore.isUpdating || !pathfindingStore.hasObjectPropertiesCapability)
                .accessibilityIdentifier("pathfinding_apply_batch_button")
            }
        }

        Section {
            if filteredLinksets.isEmpty {
                Text(L10n.Shell.Pathfinding.linksetsEmpty.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("pathfinding_linksets_empty")
            } else {
                ForEach(filteredLinksets) { record in
                    linksetRow(for: record)
                }
            }
        } header: {
            Text(L10n.Shell.Pathfinding.tabLinksets.key)
                .accessibilityAddTraits(.isHeader)
        }

        if pathfindingStore.hasTerrainPropertiesCapability {
            Section {
                coefficientSteppers(
                    coefficients: $terrainDraft,
                    identifierPrefix: "pathfinding_terrain"
                )
                Button {
                    Task {
                        _ = await pathfindingStore.updateTerrainWalkability(terrainDraft)
                    }
                } label: {
                    Label(L10n.Shell.Pathfinding.applyTerrain.key, systemImage: "mountain.2.fill")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(pathfindingStore.isUpdating)
                .accessibilityIdentifier("pathfinding_apply_terrain_button")
            } header: {
                Text(L10n.Shell.Pathfinding.terrainTitle.key)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    @ViewBuilder
    private func linksetRow(for record: PathfindingLinksetRecord) -> some View {
        let draft = pendingDrafts[record.id] ?? PathfindingLinksetUpdate(
            objectId: record.id,
            useType: record.useType,
            coefficients: record.coefficients
        )
        let useTypeBinding = Binding<PathfindingLinksetUseType>(
            get: { draft.useType },
            set: { newType in
                pendingDrafts[record.id] = PathfindingLinksetUpdate(
                    objectId: record.id,
                    useType: newType,
                    coefficients: draft.coefficients
                )
            }
        )
        let coeffBinding = Binding<PathfindingWalkabilityCoefficients>(
            get: { draft.coefficients },
            set: { newCoeffs in
                pendingDrafts[record.id] = PathfindingLinksetUpdate(
                    objectId: record.id,
                    useType: draft.useType,
                    coefficients: newCoeffs
                )
            }
        )

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(record.displayName)
                    .linkpointFont(.subheadline, weight: .semibold)
                Spacer()
                Text(PathfindingPolicy.formattedPosition(
                    x: record.positionX,
                    y: record.positionY,
                    z: record.positionZ
                ))
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            }

            if !record.descriptionText.isEmpty {
                Text(record.descriptionText)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker(L10n.Shell.Pathfinding.useTypeLabel.key, selection: useTypeBinding) {
                ForEach(PathfindingLinksetUseType.allCases) { useType in
                    Text(useType.displayLabel).tag(useType)
                }
            }
            .pickerStyle(.menu)
            .frame(minHeight: 44)
            .disabled(!record.isModifiable || !pathfindingStore.hasObjectPropertiesCapability)
            .accessibilityIdentifier("pathfinding_linkset_type_\(record.id.uuidString)")

            coefficientSteppers(
                coefficients: coeffBinding,
                identifierPrefix: "pathfinding_linkset_\(record.id.uuidString)"
            )
            .disabled(!record.isModifiable || !pathfindingStore.hasObjectPropertiesCapability)
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("pathfinding_linkset_row_\(record.id.uuidString)")
    }

    @ViewBuilder
    private func coefficientSteppers(
        coefficients: Binding<PathfindingWalkabilityCoefficients>,
        identifierPrefix: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.Shell.Pathfinding.coefficientsTitle.key)
                .linkpointFont(.caption, weight: .semibold)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Stepper("A: \(coefficients.wrappedValue.a)", value: coefficients.a, in: 0 ... 100, step: 5)
                    .linkpointFont(.caption)
                    .accessibilityIdentifier("\(identifierPrefix)_coeff_a")
                Stepper("B: \(coefficients.wrappedValue.b)", value: coefficients.b, in: 0 ... 100, step: 5)
                    .linkpointFont(.caption)
                    .accessibilityIdentifier("\(identifierPrefix)_coeff_b")
            }
            HStack(spacing: 8) {
                Stepper("C: \(coefficients.wrappedValue.c)", value: coefficients.c, in: 0 ... 100, step: 5)
                    .linkpointFont(.caption)
                    .accessibilityIdentifier("\(identifierPrefix)_coeff_c")
                Stepper("D: \(coefficients.wrappedValue.d)", value: coefficients.d, in: 0 ... 100, step: 5)
                    .linkpointFont(.caption)
                    .accessibilityIdentifier("\(identifierPrefix)_coeff_d")
            }
        }
    }

    // MARK: - Characters Tab

    @ViewBuilder
    private var charactersSections: some View {
        Section {
            Picker(L10n.Shell.Pathfinding.sortCpu.key, selection: $characterSortOrder) {
                Text(L10n.Shell.Pathfinding.sortCpu.key).tag(PathfindingCharacterSortOrder.cpuDescending)
                Text(L10n.Shell.Pathfinding.sortName.key).tag(PathfindingCharacterSortOrder.nameAscending)
                Text(L10n.Shell.Pathfinding.sortOwner.key).tag(PathfindingCharacterSortOrder.ownerAscending)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("pathfinding_characters_sort_picker")
        }

        Section {
            if sortedCharacters.isEmpty {
                Text(L10n.Shell.Pathfinding.charactersEmpty.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("pathfinding_characters_empty")
            } else {
                ForEach(sortedCharacters) { character in
                    characterRow(for: character)
                }
            }
        } header: {
            Text(L10n.Shell.Pathfinding.tabCharacters.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder
    private func characterRow(for character: PathfindingCharacterRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(character.displayName)
                    .linkpointFont(.subheadline, weight: .semibold)
                Spacer()
                Text(PathfindingPolicy.formattedCpuTime(character.cpuTimeMs))
                    .linkpointFont(.caption, weight: .semibold)
                    .foregroundStyle(character.cpuTimeMs >= 0.5 ? theme.statusColor(.warning) : theme.scheme.onSurfaceVariant)
                    .accessibilityIdentifier("pathfinding_character_cpu_\(character.id.uuidString)")
            }

            HStack {
                if !character.ownerName.isEmpty {
                    Text(character.ownerName)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(PathfindingPolicy.formattedPosition(
                    x: character.positionX,
                    y: character.positionY,
                    z: character.positionZ
                ))
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        teleportToCharacter(character)
                    } label: {
                        Label(L10n.Shell.Pathfinding.actionTeleport.key, systemImage: "location.fill")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("pathfinding_character_teleport_\(character.id.uuidString)")

                    Button {
                        if let localId = character.localId {
                            Task { _ = await commerceInventoryStore.takeObject(localId: localId) }
                        }
                    } label: {
                        Label(L10n.Shell.Pathfinding.actionTake.key, systemImage: "tray.and.arrow.down")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!capabilities.takeObject || character.localId == nil)
                    .accessibilityIdentifier("pathfinding_character_take_\(character.id.uuidString)")

                    Button {
                        if let localId = character.localId {
                            Task { _ = await commerceInventoryStore.takeObjectCopy(localId: localId) }
                        }
                    } label: {
                        Label(L10n.Shell.Pathfinding.actionTakeCopy.key, systemImage: "doc.on.doc")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!capabilities.takeObjectCopy || character.localId == nil)
                    .accessibilityIdentifier("pathfinding_character_take_copy_\(character.id.uuidString)")

                    Button(role: .destructive) {
                        pendingConfirmation = .returnCharacter(character)
                    } label: {
                        Label(L10n.Shell.Pathfinding.actionReturn.key, systemImage: "arrow.uturn.backward")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!capabilities.returnParcelObjects)
                    .accessibilityIdentifier("pathfinding_character_return_\(character.id.uuidString)")

                    Button(role: .destructive) {
                        pendingConfirmation = .deleteCharacter(character)
                    } label: {
                        Label(L10n.Shell.Pathfinding.actionDelete.key, systemImage: "trash")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!capabilities.deleteObject || character.localId == nil)
                    .accessibilityIdentifier("pathfinding_character_delete_\(character.id.uuidString)")
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("pathfinding_character_row_\(character.id.uuidString)")
    }

    private func teleportToCharacter(_ character: PathfindingCharacterRecord) {
        let entry = TopObjectEntry(
            taskId: character.id,
            localId: UInt32(max(0, character.localId ?? 0)),
            name: character.displayName,
            ownerName: character.ownerName,
            ownerId: character.ownerId,
            score: character.cpuTimeMs,
            locationX: character.positionX,
            locationY: character.positionY,
            locationZ: character.positionZ
        )
        teleportStore.teleportToTopObject(entry)
    }

    private func executeCharacterConfirmation(_ confirmation: PathfindingCharacterConfirmation) {
        let authority = teleportStore.regionEstateAuthority(selfId: lifecycleStore.selfId)
        switch confirmation {
        case .returnCharacter(let character):
            let entry = TopObjectEntry(
                taskId: character.id,
                localId: UInt32(max(0, character.localId ?? 0)),
                name: character.displayName,
                ownerName: character.ownerName,
                ownerId: character.ownerId,
                score: character.cpuTimeMs,
                locationX: character.positionX,
                locationY: character.positionY,
                locationZ: character.positionZ
            )
            _ = teleportStore.returnTopObject(entry, authority: authority)
        case .deleteCharacter(let character):
            if let localId = character.localId {
                Task {
                    _ = await commerceInventoryStore.deleteObject(localId: localId)
                    await pathfindingStore.refreshAll()
                }
            }
        }
    }
}
