// ParcelInfoView.swift — Live parcel details, native `AVPlayer` parcel audio
// controls, explicit `SFSafariViewController` handoff for validated `mediaUrl`,
// and per-action `ParcelAdminGatingPolicy` administration (`MoreScreen.parcel`
// and docked `parcel` panel) backed by `ParcelSaveSyncWait` and
// `ParcelAudioPlayerController`.

#if canImport(SafariServices) && canImport(UIKit)
    import SafariServices
#endif
import SwiftUI

struct ParcelInfoView: View {
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(ParcelAudioPlayerController.self) private var parcelAudioPlayer
    @Environment(ParcelMediaFilterStore.self) private var parcelMediaFilterStore
    @Environment(SharedMediaStore.self) private var sharedMediaStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(ExperienceCacheStore.self) private var experienceStore
    @Environment(\.openURL) private var openURL

    @State private var draftName = ""
    @State private var draftDescription = ""
    @State private var draftMusicUrl = ""
    @State private var draftMediaUrl = ""
    @State private var draftFlags: UInt32 = 0
    @State private var draftObscureMusic = false
    @State private var draftObscureMedia = false
    @State private var editDraft: ParcelEditDraftPolicy?
    @State private var loadedParcelLocalId: Int?
    @State private var saving = false
    @State private var statusMessage: String?
    @State private var showingAccessSheet = false
    @State private var showingObjectOwnersSheet = false
    @State private var buyLandPresentation: BuyLandPresentation?
    @State private var showingBuyPassSheet = false
    @State private var sellLandPresentation: SellLandPresentation?
    @State private var showingDeedSheet = false
    @State private var showingAbandonConfirm = false
    @State private var parcelGridMutationMode: ParcelGridMutationMode?
    @State private var refreshingCovenant = false
    @State private var pendingReturnKind: ParcelReturnKind?
    @State private var activeSafariMediaUrl: IdentifiableMediaUrl?
    @State private var activeParcelVideo: ParcelVideoTarget?
    @State private var activeParcelWebSnapshot: ObjectMediaSnapshot?
    @State private var isParcelVideoMuted = false
    @State private var mediaErrorMessage: String?
    @State private var pendingMediaPrompt: PendingParcelMediaPrompt?
    @State private var pendingMediaLaunch: PendingParcelInfoMediaLaunch?
    @State private var experiencesState =
        LandExperiencesPolicy.State()
    @State private var experiencesKind:
        LandExperiencesPolicy.ListKind = .allowed
    @State private var experiencesDraft = ""
    @State private var experiencesMessage: String?
    @State private var estateAllowedExperienceIds: [UUID] = []
    @State private var estateBlockedExperienceIds: [UUID] = []
    @State private var inspectedExperience: ExperienceProfileSheetTarget?

    private var parcel: ParcelSnapshot? {
        teleportStore.currentParcel
    }

    private var regionName: String? {
        teleportStore.minimapSnapshot?.regionName
            ?? lifecycleStore.activeShellSession?.regionName
    }

    private var adminGroups: [ParcelAdminGroup] {
        socialChatStore.groupMemberships.map(\.parcelAdminGroup)
    }

    private var capabilities: LinkpointBaseCapabilities {
        teleportStore.parcelCapabilities
    }

    private var effectiveEstateOwnerId: UUID? {
        teleportStore.estateOwnerId ?? teleportStore.currentRegionEstateOwnerId
    }

    private var effectiveIsGodlike: Bool {
        teleportStore.isGodlike || teleportStore.isCurrentSessionGodlike
    }

    private var authority: ParcelAdminAuthority {
        ParcelAdminGatingPolicy.authority(
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: adminGroups,
            estateOwnerId: effectiveEstateOwnerId,
            isGodlike: effectiveIsGodlike
        )
    }

    private var effectiveRegionFlags: UInt64 {
        teleportStore.currentRegionFlags ?? ParcelAdminGatingPolicy.regionFlagsAllowParcelChanges
    }

    private func canPerform(_ action: ParcelAdminAction) -> Bool {
        ParcelAdminGatingPolicy.canPerform(
            action,
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: adminGroups,
            estateOwnerId: effectiveEstateOwnerId,
            isGodlike: effectiveIsGodlike,
            isEstateManager: teleportStore.isCurrentRegionEstateManager,
            regionFlags: effectiveRegionFlags
        )
    }

    private var canEditIdentity: Bool {
        capabilities.updateParcelProperties && canPerform(.editIdentity)
    }

    private var canEditMedia: Bool {
        capabilities.updateParcelProperties && canPerform(.changeMedia)
    }

    private var canEditFlags: Bool {
        capabilities.updateParcelProperties && canPerform(.changeOptions)
    }

    private var hasParcelPropertiesUpdateCap: Bool {
        guard let raw = lifecycleStore.sessionCapabilities["ParcelPropertiesUpdate"] else {
            return false
        }
        return !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canSaveProperties: Bool {
        !saving && (canEditIdentity || canEditMedia || canEditFlags)
    }

    private var canManageAccessLists: Bool {
        capabilities.updateParcelAccessList && (canPerform(.manageAllowed) || canPerform(.manageBanned))
    }

    private var canReturnOthers: Bool {
        capabilities.returnParcelObjects && canPerform(.returnNonGroup)
    }

    private var canReturnGroup: Bool {
        capabilities.returnParcelObjects && canPerform(.returnGroupOwned)
    }

    private var eligibleDeedGroups: [GroupMembership] {
        socialChatStore.groupMemberships.filter { group in
            ParcelAdminGatingPolicy.canBuyForGroup(groupId: group.id, groups: [group.parcelAdminGroup])
        }
    }

    private var canBuyLand: Bool {
        guard let parcel, parcel.isForSale else { return false }
        return capabilities.buyParcel
            && parcel.isAuthorizedBuyer(lifecycleStore.selfId)
            && canPerform(.buyLand)
    }

    private var canBuyForGroup: Bool {
        guard let parcel, parcel.isForSale else { return false }
        return capabilities.buyParcel
            && parcel.isAuthorizedBuyer(lifecycleStore.selfId)
            && !eligibleDeedGroups.isEmpty
            && canPerform(.buyForGroup)
    }

    private var canBuyPass: Bool {
        guard let parcel, parcel.canBuyPass else { return false }
        return capabilities.buyParcelPass && teleportStore.isSessionConnected
    }

    private var canDeedToGroup: Bool {
        guard let parcel, !parcel.isGroupOwned else { return false }
        return capabilities.deedParcel
            && !eligibleDeedGroups.isEmpty
            && canPerform(.deedToGroup)
    }

    private var canAbandonLand: Bool {
        capabilities.abandonParcel && canPerform(.abandonLand)
    }

    private var canSellLand: Bool {
        capabilities.sellParcel && canPerform(.sellLand)
    }

    private var canSubdivideLand: Bool {
        capabilities.divideParcel && canPerform(.subdivideLand)
    }

    private var canJoinLand: Bool {
        capabilities.joinParcel && canPerform(.joinLand)
    }

    private var canManageAnyLive: Bool {
        canEditIdentity || canEditMedia || canEditFlags || canManageAccessLists
            || canReturnOthers || canReturnGroup || canDeedToGroup || canAbandonLand
            || canSellLand || canSubdivideLand || canJoinLand
    }

    private var controlState: ParcelAdminControlState {
        ParcelAdminGatingPolicy.controlState(canManage: canManageAnyLive, saving: saving)
    }

    private var authorityLabel: String {
        let suffix = capabilities.supportsSlice2AnyParcelMutation ? "" : " (read-only on this build)"
        switch authority {
        case .none: return "Visitor (read-only)"
        case .owner: return "Parcel Owner\(suffix)"
        case .estateOwner: return "Estate Owner\(suffix)"
        case .godlike: return "Godlike\(suffix)"
        case .groupOfficer: return "Group Officer\(suffix)"
        }
    }

    var body: some View {
        AnyView(parcelBodyStage2)
    }

    private var parcelBodyStage1: some View {
        List {
            parcelListContent
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.Common.done.key) { dismiss() }
                    .frame(minHeight: 44)
            }
        }
        .onAppear {
            syncDraftFromParcel(force: true)
        }
        .onChange(of: parcel?.localId) { _, _ in
            syncDraftFromParcel(force: true)
        }
        .onChange(of: draftName) { _, value in
            editDraft?.setName(value)
        }
        .onChange(of: draftDescription) { _, value in
            editDraft?.setDescription(value)
        }
        .onChange(of: draftMusicUrl) { _, value in
            editDraft?.setMusicUrl(value)
        }
        .onChange(of: draftMediaUrl) { _, value in
            editDraft?.setMediaUrl(value)
        }
        .onChange(of: draftFlags) { _, value in
            editDraft?.setFlags(value)
        }
        .onChange(of: draftObscureMusic) { _, value in
            editDraft?.setObscureMusic(value)
        }
        .onChange(of: draftObscureMedia) { _, value in
            editDraft?.setObscureMedia(value)
        }
        .interactiveDismissDisabled(
            editDraft?.interactiveDismissDisabled ?? false
        )
    }

    private var parcelBodyStage2: some View {
        AnyView(parcelBodyStage1)
            .sheet(isPresented: $showingAccessSheet) {
                ParcelAccessListSheetView(
                    canManageAllowed: capabilities.updateParcelAccessList && canPerform(.manageAllowed),
                    canManageBanned: capabilities.updateParcelAccessList && canPerform(.manageBanned),
                    adminGroups: adminGroups
                )
            }
            .sheet(isPresented: $showingObjectOwnersSheet) {
                ParcelObjectOwnersSheetView(
                    parcel: parcel,
                    adminGroups: adminGroups,
                    estateOwnerId: effectiveEstateOwnerId,
                    isGodlike: effectiveIsGodlike,
                    onStatus: { message in
                        statusMessage = message
                    }
                )
            }
            .sheet(item: $buyLandPresentation) { presentation in
                if let parcel {
                    BuyLandSheetView(
                        parcel: parcel,
                        initialForGroup: presentation.forGroup,
                        eligibleGroups: eligibleDeedGroups,
                        adminGroups: adminGroups,
                        selfId: lifecycleStore.selfId,
                        onStatus: { message in
                            statusMessage = message
                        }
                    )
                }
            }
            .sheet(isPresented: $showingBuyPassSheet) {
                if let parcel {
                    BuyParcelPassSheetView(
                        parcel: parcel,
                        onStatus: { message in
                            statusMessage = message
                        }
                    )
                }
            }
            .sheet(item: $sellLandPresentation) { presentation in
                if let parcel {
                    SellLandSheetView(
                        parcel: parcel,
                        initialMode: presentation.mode,
                        adminGroups: adminGroups,
                        onStatus: { message in
                            statusMessage = message
                        }
                    )
                }
            }
            .sheet(isPresented: $showingDeedSheet) {
                if let parcel {
                    DeedParcelSheetView(
                        parcel: parcel,
                        eligibleGroups: eligibleDeedGroups,
                        adminGroups: adminGroups,
                        onCompleted: { message in
                            statusMessage = message
                        }
                    )
                }
            }
            .sheet(item: $parcelGridMutationMode) { mode in
                if let parcel {
                    ParcelGridSelectorSheetView(
                        parcel: parcel,
                        mode: mode,
                        adminGroups: adminGroups,
                        onCompleted: { message in
                            statusMessage = message
                        }
                    )
                }
            }
            .confirmationDialog(
                abandonConfirmSpec.title,
                isPresented: $showingAbandonConfirm,
                titleVisibility: .visible
            ) {
                Button(abandonConfirmSpec.confirmLabel, role: .destructive) {
                    executeAbandonLand()
                }
                .accessibilityIdentifier(abandonConfirmSpec.confirmAccessibilityId)
                Button(L10n.Common.cancel.key, role: .cancel) {}
                    .accessibilityIdentifier(abandonConfirmSpec.dismissAccessibilityId)
            } message: {
                Text(abandonConfirmSpec.message)
            }
            .confirmationDialog(
                returnConfirmSpec(for: pendingReturnKind)?.title ?? "Return Parcel Objects?",
                isPresented: Binding(
                    get: { pendingReturnKind != nil },
                    set: { if !$0 { pendingReturnKind = nil } }
                ),
                titleVisibility: .visible,
                presenting: pendingReturnKind
            ) { kind in
                Button(returnConfirmSpec(for: kind)?.confirmLabel ?? "Return", role: .destructive) {
                    executeReturn(kind: kind)
                    pendingReturnKind = nil
                }
                Button(L10n.Common.cancel.key, role: .cancel) {
                    pendingReturnKind = nil
                }
            } message: { kind in
                Text(returnConfirmSpec(for: kind)?.message ?? "Return objects from this parcel?")
            }
            .linkpointSheetChrome(
                verbatimTitle: MoreScreen.parcel.localizedLabel(
                    in: locale,
                    parcelMutationAvailable: teleportStore.supportsParcelMutation
                ),
                showsDismissButton: false
            )
            // Session 1851 (c983 owed): the draft guard
            // lives inside stage 1, the chrome outside
            // it in stage 2 -- feed its negation here,
            // outside the chrome. Nested parcel sheets
            // reset to unguarded inside the chrome.
            .linkpointSheetCanDismiss(
                !(editDraft?.interactiveDismissDisabled ?? false)
            )
            .accessibilityIdentifier("parcel_info_view")
            .sheet(item: $inspectedExperience) { target in
                ExperienceProfileSheetView(experienceId: target.id)
            }
            .task(id: parcel?.localId) {
                await loadParcelExperiences()
            }
            .onChange(of: lifecycleStore.sessionCapabilities) { _, _ in
                Task { await loadParcelExperiences() }
            }
            .onChange(of: teleportStore.currentParcel?.localId) { _, _ in
                pendingMediaPrompt = nil
                pendingMediaLaunch = nil
                mediaErrorMessage = nil
            }
            .onChange(of: teleportStore.currentParcel?.mediaUrl) { _, _ in
                pendingMediaPrompt = nil
                pendingMediaLaunch = nil
                mediaErrorMessage = nil
            }
            .sheet(item: $activeSafariMediaUrl) { item in
                #if canImport(SafariServices) && canImport(UIKit)
                    SafariMediaSheetView(url: item.url)
                        .ignoresSafeArea()
                #else
                    VStack(spacing: theme.spacing(.regular)) {
                        Text(item.url.absoluteString)
                            .linkpointFont(.footnote)
                        Button(L10n.Shell.Ui.openInBrowser.key) {
                            openURL(item.url)
                            activeSafariMediaUrl = nil
                        }
                    }
                    .padding()
                #endif
            }
            .parcelVideoPlayerSheet(
                activeParcelVideo: $activeParcelVideo,
                isParcelVideoMuted: $isParcelVideoMuted
            )
            .sheet(item: $activeParcelWebSnapshot) { snapshot in
                SharedMediaSheetView(
                    snapshot: snapshot,
                    onDismiss: {
                        activeParcelWebSnapshot = nil
                    }
                )
            }
    }

    @ViewBuilder
    private var parcelListContent: some View {
        if controlState.bannerVisible {
            Section {
                HStack(alignment: .top, spacing: theme.spacing(.regular)) {
                    Image(systemName: LinkpointIcons.System.locked.systemName)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(LocalizedStringKey("parcel.read_only_mode"))
                            .linkpointFont(.subheadline)
                            .fontWeight(.semibold)
                        Text(ParcelAdminGatingPolicy.readOnlyNotice)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .linkpointPadding(.vertical, .micro)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(ParcelAdminGatingPolicy.readOnlyBannerAccessibilityId)
            }
        }

        if let editDraft, editDraft.serverChangedWhileDirty {
            Section {
                Text(L10n.Parcel.editServerChanged.key)
                    .linkpointFont(.footnote)
                Button(L10n.Parcel.editKeepMyEdits.key) {
                    var draft = editDraft
                    draft.keepLocalEdits()
                    self.editDraft = draft
                }
                .frame(minHeight: 44)
                Button(L10n.Parcel.editReloadServerValues.key) {
                    var draft = editDraft
                    draft.reloadServerValues()
                    self.editDraft = draft
                    applyEditDraftToFields()
                }
                .frame(minHeight: 44)
            }
        }

        if let editDraft, editDraft.pendingParcelSwitch != nil {
            Section {
                Text(L10n.Parcel.editUnsavedEdits.key)
                    .linkpointFont(.footnote)
                Button(L10n.Parcel.editDiscardAndLoadNewParcel.key, role: .destructive) {
                    var draft = editDraft
                    draft.discardAndLoadPendingParcel()
                    self.editDraft = draft
                    loadedParcelLocalId = draft.localId
                    applyEditDraftToFields()
                }
                .frame(minHeight: 44)
                Button(L10n.Parcel.editKeepEditing.key) {
                    var draft = editDraft
                    draft.keepEditingAfterParcelSwitch()
                    self.editDraft = draft
                }
                .frame(minHeight: 44)
            }
        }
        parcelMainContent
        Section {
            Button {
                saveParcelSettings()
            } label: {
                Label(
                    saving ? ParcelAdminGatingPolicy.savingMessage
                        : (canSaveProperties ? "Save Parcel Settings" : "Save Parcel Settings (Read-Only)"),
                    systemImage: "square.and.arrow.down"
                )
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(!canSaveProperties)
            .accessibilityIdentifier("parcel_save_button")

            Button {
                showingAccessSheet = true
            } label: {
                Label(
                    canManageAccessLists ? "Manage Access & Ban Lists" : "Manage Access & Ban Lists (Read-Only)",
                    systemImage: "person.2.slash"
                )
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(!canManageAccessLists)
            .accessibilityIdentifier("parcel_access_button")

            Button {
                showingObjectOwnersSheet = true
            } label: {
                Label(
                    ParcelObjectOwnersCopy.manageObjectOwners,
                    systemImage: LinkpointIcons.Avatar.nearbyGroup.systemName
                )
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(parcel == nil)
            .accessibilityIdentifier("parcel_object_owners_button")

            Button(role: .destructive) {
                pendingReturnKind = .others
            } label: {
                Label(
                    canReturnOthers ? "Return Others' Objects" : "Return Others' Objects (Read-Only)",
                    systemImage: "arrow.uturn.backward.circle"
                )
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(!canReturnOthers)
            .accessibilityIdentifier("parcel_return_others_button")

            Button(role: .destructive) {
                pendingReturnKind = .group
            } label: {
                Label(
                    canReturnGroup ? "Return Group Objects" : "Return Group Objects (Read-Only)",
                    systemImage: "person.3.sequence"
                )
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(!canReturnGroup)
            .accessibilityIdentifier("parcel_return_group_button")
        } header: {
            Text(LocalizedStringKey("parcel.section.administration"))
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(capabilities.supportsSlice2AnyParcelMutation
                ? "Each administrative action is gated by your parcel ownership and group power bits."
                : AppLocalization.string("parcel.read_only_note", locale: locale))
                .linkpointFont(.footnote)
        }

        if let statusMessage {
            Section {
                Text(statusMessage)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .linkpointPoliteStatus(statusMessage)
            }
        }
    }

    @ViewBuilder
    private var parcelMainContent: some View {
        if let parcel {
            parcelIdentitySection(parcel)
            parcelAccessSection(parcel)
            parcelExperiencesSection(parcel)
            parcelCovenantSection(parcel)
            parcelMediaSection(parcel)
            parcelAudioPrivacySection(parcel)
            parcelAccessVerificationGatesSection(parcel)
            parcelFlagsSection(parcel)
        } else {
            Section {
                VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                    Text(ParcelAdminGatingPolicy.waitingMessage)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                    if let regionName, !regionName.isEmpty {
                        Text(AppLocalization.string("parcel.current_region_value", locale: locale, placeholders: ["region": regionName]))
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .linkpointPadding(.vertical, .cozy)
                .accessibilityIdentifier("parcel_waiting_message")
            } header: {
                Text(LocalizedStringKey("docked.parcel_details"))
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    private func experiencesText(_ key: String) -> String {
        LandExperiencesPolicy.resolve(
            key: key
        ) {
            AppLocalization.string(
                $0,
                locale: locale
            )
        }
    }

    private func setExperiencesIds(
        _ ids: [UUID],
        for kind: LandExperiencesPolicy.ListKind
    ) {
        switch kind {
        case .key:
            experiencesState.keyIds = ids
        case .allowed:
            experiencesState.allowedIds = ids
        case .blocked:
            experiencesState.blockedIds = ids
        }
    }

    private var parcelAdminAuthorityContext: ParcelAdminAuthorityContext {
        ParcelAdminAuthorityContext(
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: adminGroups,
            estateOwnerId: effectiveEstateOwnerId,
            isGodlike: effectiveIsGodlike,
            isEstateManager: teleportStore.isCurrentRegionEstateManager,
            regionFlags: effectiveRegionFlags
        )
    }

    private var canModifyParcelExperiences: Bool {
        canPerform(.manageAllowed) || canPerform(.manageBanned)
    }

    private func loadParcelExperiences() async {
        let hasRegionCap = lifecycleStore.experienceCapabilities[
            ExperienceCapabilityKey.regionExperiences
        ] != nil
        let hasFindCap = lifecycleStore.experienceCapabilities[
            ExperienceCapabilityKey.findExperienceByName
        ] != nil
        experiencesState.capabilitiesAvailable = hasRegionCap
        experiencesState.findByNameAvailable = hasFindCap
        guard hasRegionCap, let parcel else {
            experiencesState.loading = false
            experiencesState.loaded = false
            experiencesState.allowedIds = []
            experiencesState.blockedIds = []
            experiencesState.keyIds = []
            estateAllowedExperienceIds = []
            estateBlockedExperienceIds = []
            return
        }
        experiencesState.loading = true
        experiencesMessage = nil
        let outcome = await experienceStore.fetchParcelExperiences(parcelLocalId: parcel.localId)
        experiencesState.loading = false
        switch outcome {
        case .live(let snapshot):
            experiencesState.loaded = true
            experiencesState.allowedIds = snapshot.parcelAllowed
            experiencesState.blockedIds = snapshot.parcelBlocked
            experiencesState.keyIds = snapshot.estateKey
            estateAllowedExperienceIds = snapshot.estateAllowed
            estateBlockedExperienceIds = snapshot.estateBlocked
        case .unavailable:
            experiencesState.capabilitiesAvailable = false
            experiencesState.loaded = false
        case .capabilityGone:
            experiencesState.capabilitiesAvailable = false
            experiencesState.loaded = false
            experiencesMessage = "RegionExperiences capability expired on this region."
        case .notAuthorized:
            experiencesMessage = experiencesText(LandExperiencesPolicy.readOnlyNoticeKey)
        case .failed(let message):
            experiencesState.loaded = true
            experiencesMessage = message
        }
    }

    private func persistParcelExperiences(
        allowed: [UUID],
        blocked: [UUID],
        previousAllowed: [UUID],
        previousBlocked: [UUID]
    ) {
        guard let parcel else { return }
        guard canModifyParcelExperiences else {
            experiencesState.allowedIds = previousAllowed
            experiencesState.blockedIds = previousBlocked
            experiencesMessage = experiencesText(LandExperiencesPolicy.readOnlyNoticeKey)
            return
        }
        Task {
            let outcome = await experienceStore.updateParcelExperiences(
                parcelLocalId: parcel.localId,
                allowed: allowed,
                blocked: blocked,
                authority: parcelAdminAuthorityContext
            )
            switch outcome {
            case .live(let snapshot):
                experiencesState.allowedIds = snapshot.parcelAllowed
                experiencesState.blockedIds = snapshot.parcelBlocked
                experiencesMessage = nil
                await experienceStore.prefetchProfiles(
                    ids: snapshot.parcelAllowed + snapshot.parcelBlocked
                )
            case .notAuthorized:
                experiencesState.allowedIds = previousAllowed
                experiencesState.blockedIds = previousBlocked
                experiencesMessage = experiencesText(LandExperiencesPolicy.readOnlyNoticeKey)
            case .capabilityGone:
                experiencesState.capabilitiesAvailable = false
                experiencesState.allowedIds = previousAllowed
                experiencesState.blockedIds = previousBlocked
                experiencesMessage = "RegionExperiences capability expired on this region."
            case .unavailable(let message), .failed(let message):
                experiencesState.allowedIds = previousAllowed
                experiencesState.blockedIds = previousBlocked
                experiencesMessage = message
            }
        }
    }

    private func addExperience() {
        guard canModifyParcelExperiences else {
            experiencesMessage = experiencesText(
                LandExperiencesPolicy.readOnlyNoticeKey
            )
            return
        }
        let kind = experiencesKind
        guard LandExperiencesPolicy.parcelFlag(for: kind) != nil
        else {
            experiencesMessage = experiencesText(
                LandExperiencesPolicy.invalidUuidKey
            )
            return
        }
        let existing = experiencesState.ids(for: kind)
        switch LandExperiencesPolicy.validateAdd(
            input: experiencesDraft,
            existing: existing
        ) {
        case .valid(let uuid):
            let previousAllowed = experiencesState.allowedIds
            let previousBlocked = experiencesState.blockedIds
            setExperiencesIds(
                LandExperiencesPolicy.applyingAdd(
                    uuid,
                    to: existing
                ),
                for: kind
            )
            experiencesDraft = ""
            experiencesMessage = nil
            persistParcelExperiences(
                allowed: experiencesState.allowedIds,
                blocked: experiencesState.blockedIds,
                previousAllowed: previousAllowed,
                previousBlocked: previousBlocked
            )
        case .invalidUuid:
            experiencesMessage = experiencesText(
                LandExperiencesPolicy.invalidUuidKey
            )
        case .alreadyInList:
            experiencesMessage = experiencesText(
                LandExperiencesPolicy.alreadyInListKey
            )
        }
    }

    @ViewBuilder
    private func parcelExperiencesSection(
        _ parcel: ParcelSnapshot
    ) -> some View {
        let presentation = LandExperiencesPolicy.presentation(
            state: experiencesState,
            canModify: canModifyParcelExperiences
        )
        Section {
            switch presentation {
            case .unsupported:
                VStack(
                    alignment: .leading,
                    spacing: 8
                ) {
                    Text(
                        experiencesText(
                            LandExperiencesPolicy
                                .unsupportedTitleKey
                        )
                    )
                    .linkpointFont(.body)
                    Text(
                        experiencesText(
                            LandExperiencesPolicy
                                .unsupportedBodyKey
                        )
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                }
                .linkpointPadding(.vertical, .cozy)
                .accessibilityIdentifier(
                    "parcel_experiences_unsupported"
                )
            case .loading:
                AccessibleLoadingRow(
                    experiencesText(
                        LandExperiencesPolicy.loadingKey
                    )
                )
                .linkpointPadding(.vertical, .cozy)
                .accessibilityIdentifier(
                    "parcel_experiences_loading"
                )
            case .lists(let readOnly):
                Picker(
                    experiencesText(
                        LandExperiencesPolicy.tabKey
                    ),
                    selection: $experiencesKind
                ) {
                    ForEach(
                        LandExperiencesPolicy.listKinds(
                            for: .parcel
                        ),
                        id: \.self
                    ) { kind in
                        Text(
                            LandExperiencesPolicy.chipTitle(
                                kind: kind,
                                count: experiencesState
                                    .ids(for: kind)
                                    .count
                            ) {
                                AppLocalization.string(
                                    $0,
                                    locale: locale
                                )
                            }
                        )
                        .tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(
                    "parcel_experiences_kind_picker"
                )
                Text(
                    experiencesText(
                        LandExperiencesPolicy.helperKey(
                            scope: .parcel,
                            kind: experiencesKind
                        )
                    )
                )
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                let ids = experiencesState.ids(
                    for: experiencesKind
                )
                if ids.isEmpty {
                    Text(
                        experiencesText(
                            LandExperiencesPolicy.emptyKey(
                                for: experiencesKind
                            )
                        )
                    )
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
                } else {
                    ForEach(
                        ids,
                        id: \.self
                    ) { uuid in
                        let resolvedName = experienceStore.profile(for: uuid)?.displayName ?? uuid.uuidString
                        HStack(spacing: theme.spacing(.cozy)) {
                            Button {
                                inspectedExperience = ExperienceProfileSheetTarget(id: uuid)
                            } label: {
                                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                    Text(resolvedName)
                                        .linkpointFont(.body)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if resolvedName != uuid.uuidString {
                                        Text(uuid.uuidString)
                                            .linkpointFont(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                            .buttonStyle(.linkpointFocusableRectangle)
                            if !readOnly {
                                Button(
                                    role: .destructive
                                ) {
                                    let previousAllowed = experiencesState.allowedIds
                                    let previousBlocked = experiencesState.blockedIds
                                    setExperiencesIds(
                                        LandExperiencesPolicy
                                            .applyingRemove(
                                                uuid,
                                                from: ids
                                            ),
                                        for: experiencesKind
                                    )
                                    persistParcelExperiences(
                                        allowed: experiencesState.allowedIds,
                                        blocked: experiencesState.blockedIds,
                                        previousAllowed: previousAllowed,
                                        previousBlocked: previousBlocked
                                    )
                                } label: {
                                    Image(
                                        systemName: "trash"
                                    )
                                    .frame(minWidth: 44, minHeight: 44)
                                }
                                .accessibilityLabel(
                                    resolvedName
                                )
                            }
                        }
                    }
                }
                if readOnly {
                    Text(
                        experiencesText(
                            LandExperiencesPolicy
                                .readOnlyNoticeKey
                        )
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: theme.spacing(.cozy)) {
                        // Bevel per-field adoption
                        // (mirror c1250): the parcel
                        // experiences add-by-UUID
                        // well takes the s2157
                        // AccessibleLabeledTextField
                        // opt-in (sunken, rimless,
                        // bevelEnabled true, no
                        // disabled gate on the
                        // field itself; the add
                        // button empty-draft gate
                        // stays separate), host on
                        // the field control,
                        // caption label outside
                        // the overlay, per field
                        // not to the form body.
                        // The s2063 gate keeps
                        // non-skeuomorph packs
                        // unchanged (host nil on
                        // shipped packs, G-544-1);
                        // the overlay is
                        // decorative and
                        // hit-test-transparent,
                        // label, binding and
                        // identifier untouched.
                        AccessibleLabeledTextField(
                            L10n.Shell.Ao.addByUuid
                                .localized(in: locale),
                            text: $experiencesDraft,
                            accessibilityIdentifier: "parcel_experiences_add_field",
                            bevelEnabled: true,
                            bevelIsRectangular: theme.layout.cornerSmall == 0,
                            bevelCornerSmallPt: theme.layout.cornerSmall
                        )
                        Button(
                            L10n.Shell.Common.add
                                .localized(in: locale)
                        ) {
                            addExperience()
                        }
                        .frame(minHeight: 44)
                        .disabled(
                            experiencesDraft
                                .trimmingCharacters(
                                    in: .whitespacesAndNewlines
                                )
                                .isEmpty
                        )
                        .accessibilityIdentifier(
                            "parcel_experiences_add_button"
                        )
                    }
                }
                if !experiencesState.keyIds.isEmpty
                    || !estateAllowedExperienceIds.isEmpty
                    || !estateBlockedExperienceIds.isEmpty {
                    VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                        Text(L10n.Shell.Experiences.estateReadOnlyTitle.key)
                            .linkpointFont(.subheadline, weight: .semibold)
                            .accessibilityAddTraits(.isHeader)
                        estateExperienceGroup(
                            title: "Key",
                            ids: experiencesState.keyIds
                        )
                        estateExperienceGroup(
                            title: "Allowed",
                            ids: estateAllowedExperienceIds
                        )
                        estateExperienceGroup(
                            title: "Blocked",
                            ids: estateBlockedExperienceIds
                        )
                    }
                    .linkpointPadding(.top, .cozy)
                    .accessibilityIdentifier("parcel_estate_experiences_list")
                }
                if let experiencesMessage {
                    Text(experiencesMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(
                            experiencesMessage
                        )
                }
            }
        } header: {
            Text(
                experiencesText(
                    LandExperiencesPolicy.tabKey
                )
            )
            .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder
    private func estateExperienceGroup(title: String, ids: [UUID]) -> some View {
        if !ids.isEmpty {
            VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                Text("\(title) (\(ids.count))")
                    .linkpointFont(.caption, weight: .semibold)
                    .foregroundStyle(.secondary)
                ForEach(ids, id: \.self) { uuid in
                    let resolvedName = experienceStore.profile(for: uuid)?.displayName ?? uuid.uuidString
                    Button {
                        inspectedExperience = ExperienceProfileSheetTarget(id: uuid)
                    } label: {
                        Text(resolvedName)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.linkpointFocusableRectangle)
                }
            }
        }
    }

    @ViewBuilder
    private func parcelIdentitySection(_ parcel: ParcelSnapshot) -> some View {
        Section {
            if canEditIdentity {
                // Bevel per-field adoption
                // (s2221): the parcel name
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself; the
                // canEditIdentity section
                // gate stays separate),
                // host on the field
                // control, caption label
                // outside the overlay, per
                // field not to the form
                // body. The s2063 gate
                // keeps non-skeuomorph
                // packs unchanged (host
                // nil on shipped packs,
                // G-544-1); the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding and
                // identifier untouched.
                AccessibleLabeledTextField(
                    "Parcel Name",
                    text: $draftName,
                    accessibilityIdentifier: "parcel_name_input",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                // Bevel per-field adoption
                // (c1251): the parcel
                // description well takes
                // the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself; the
                // canEditIdentity section
                // gate stays separate),
                // host on the field
                // control, caption label
                // outside the overlay, per
                // field not to the form
                // body. The s2063 gate
                // keeps non-skeuomorph
                // packs unchanged (host
                // nil on shipped packs,
                // G-544-1); the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding, axis and
                // identifier untouched.
                AccessibleLabeledTextField(
                    "Description",
                    text: $draftDescription,
                    axis: .vertical,
                    accessibilityIdentifier: "parcel_description_input",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .lineLimit(2 ... 5)
            } else {
                infoRow("Parcel", value: parcel.displayName)
                if !parcel.descriptionText.isEmpty {
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(L10n.Parcel.description.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        Text(parcel.descriptionText)
                            .linkpointFont(.body)
                            .textSelection(.enabled)
                    }
                    .linkpointPadding(.vertical, .micro)
                }
            }
            if let regionName, !regionName.isEmpty {
                infoRow("Region", value: regionName)
            }
            infoRow("Local ID", value: "\(parcel.localId)")
            if let area = parcel.area {
                infoRow("Area", value: LandCommerceCopy.areaValue(area, locale: locale))
            }
            if let total = parcel.totalPrims, let max = parcel.maxPrims {
                infoRow("Land Impact", value: "\(total) / \(max)")
            } else if let max = parcel.maxPrims {
                infoRow("Max Land Impact", value: "\(max)")
            }
        } header: {
            Text(LocalizedStringKey("docked.parcel_details"))
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder
    private func parcelAccessSection(_ parcel: ParcelSnapshot) -> some View {
        Section {
            infoRow("Access", value: authorityLabel)
            infoRow("Owner", value: parcel.ownerId?.uuidString ?? "Public / Unowned")
            infoRow("Group Owned", value: parcel.isGroupOwned ? "Yes" : "No")
            if let groupId = parcel.groupId {
                infoRow("Group ID", value: groupId.uuidString)
            }
            if let estateName = effectiveEstateName(for: parcel) {
                infoRow("Estate", value: estateName)
            }
            if parcel.isForSale {
                let saleAmount = max(0, parcel.salePrice ?? 0)
                infoRow("For Sale", value: "L$ \(saleAmount)")
                infoRow(
                    "Sale Includes Objects",
                    value: parcel.includesObjectsInSale ? "Yes" : "Land Only"
                )
                if let authorizedBuyerId = parcel.authorizedBuyerId,
                   authorizedBuyerId.uuidString != "00000000-0000-0000-0000-000000000000" {
                    infoRow("Authorized Buyer", value: authorizedBuyerId.uuidString)
                }
                Button {
                    buyLandPresentation = BuyLandPresentation(forGroup: false)
                } label: {
                    Label(
                        canBuyLand ? "Buy Land" : "Buy Land (Unavailable)",
                        systemImage: LinkpointIcons.Inventory.shoppingCart.systemName
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canBuyLand)
                .accessibilityIdentifier("parcel_buy_land_button")

                Button {
                    buyLandPresentation = BuyLandPresentation(forGroup: true)
                } label: {
                    Label(
                        canBuyForGroup ? "Buy for Group" : "Buy for Group (Unavailable)",
                        systemImage: LinkpointIcons.Avatar.nearbyGroup.systemName
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(!canBuyForGroup)
                .accessibilityIdentifier("parcel_buy_for_group_button")
            }

            if parcel.canBuyPass {
                infoRow("Access Pass", value: "L$ \(max(0, parcel.passPrice ?? 0))")
                if let passDuration = parcel.formattedPassDuration {
                    infoRow("Pass Duration", value: passDuration)
                }
                Button {
                    showingBuyPassSheet = true
                } label: {
                    Label(
                        canBuyPass ? "Buy Pass" : "Buy Pass (Unavailable)",
                        systemImage: LinkpointIcons.World.estateTicket.systemName
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canBuyPass)
                .accessibilityIdentifier("parcel_buy_pass_button")
            }

            if canPerform(.sellLand) {
                Button {
                    sellLandPresentation = SellLandPresentation(mode: .configureSale)
                } label: {
                    Label(
                        (!canSellLand
                            ? L10n.Parcel.sellLandUnavailable
                            : parcel.isForSale ? L10n.Parcel.editLandSale : L10n.Parcel.sellLand)
                            .localized(in: locale),
                        systemImage: LinkpointIcons.Inventory.tag.systemName
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(!canSellLand)
                .accessibilityIdentifier("parcel_sell_land_button")

                if parcel.isForSale {
                    Button(role: .destructive) {
                        sellLandPresentation = SellLandPresentation(mode: .cancelSale)
                    } label: {
                        Label(
                            (canSellLand ? L10n.Parcel.cancelSale : L10n.Parcel.cancelSaleUnavailable)
                                .localized(in: locale),
                            systemImage: LinkpointIcons.Action.clearInput.systemName
                        )
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canSellLand)
                    .accessibilityIdentifier("parcel_cancel_sale_button")
                }
            }

            if !parcel.isGroupOwned && canPerform(.deedToGroup) {
                Button {
                    showingDeedSheet = true
                } label: {
                    Label(
                        canDeedToGroup ? "Deed to Group" : "Deed to Group (Unavailable)",
                        systemImage: LinkpointIcons.Inventory.notecard.systemName
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(!canDeedToGroup)
                .accessibilityIdentifier("parcel_deed_to_group_button")
            }

            if canPerform(.subdivideLand) {
                Button {
                    parcelGridMutationMode = .divide
                } label: {
                    Label(
                        (canSubdivideLand ? L10n.Parcel.subdivideLand : L10n.Parcel.subdivideLandUnavailable)
                            .localized(in: locale),
                        systemImage: "square.split.2x2"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(!canSubdivideLand)
                .accessibilityIdentifier("parcel_subdivide_land_button")
            }

            if canPerform(.joinLand) {
                Button {
                    parcelGridMutationMode = .join
                } label: {
                    Label(
                        (canJoinLand ? L10n.Parcel.joinLand : L10n.Parcel.joinLandUnavailable)
                            .localized(in: locale),
                        systemImage: "rectangle.arrowtriangle.2.inward"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(!canJoinLand)
                .accessibilityIdentifier("parcel_join_land_button")
            }

            if canPerform(.abandonLand) {
                Button(role: .destructive) {
                    showingAbandonConfirm = true
                } label: {
                    Label(
                        canAbandonLand ? "Abandon Land" : "Abandon Land (Unavailable)",
                        systemImage: "flag.slash.fill"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(!canAbandonLand)
                .accessibilityIdentifier("parcel_abandon_land_button")
            }
        } header: {
            Text(LocalizedStringKey("parcel.section.ownership"))
                .accessibilityAddTraits(.isHeader)
        } footer: {
            if !capabilities.supportsAnyLandTransfer {
                Text(LandCommerceCopy.readOnlyNotice)
                    .linkpointFont(.footnote)
                    .accessibilityIdentifier("parcel_land_transfer_readonly_notice")
            }
        }
    }

    @ViewBuilder
    private func parcelCovenantSection(_ parcel: ParcelSnapshot) -> some View {
        if parcel.hasCovenantMetadata || teleportStore.currentCovenant != nil {
            Section {
                if let estateName = effectiveEstateName(for: parcel) {
                    infoRow("Estate", value: estateName)
                }
                if let covenantId = teleportStore.currentCovenant?.covenantId ?? parcel.covenantId {
                    infoRow("Covenant ID", value: covenantId.uuidString)
                }
                let covenantBody = effectiveCovenantText(for: parcel)
                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                    Text(LandCommerceCopy.covenantTermsTitle)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Text(covenantBody.isEmpty ? LandCommerceCopy.covenantTermsEmpty : covenantBody)
                        .linkpointFont(.body)
                        .textSelection(.enabled)
                }
                .linkpointPadding(.vertical, .micro)
                .accessibilityIdentifier("parcel_covenant_text")

                if capabilities.fetchEstateCovenant {
                    Button {
                        refreshCovenant(for: parcel.localId)
                    } label: {
                        Label(
                            refreshingCovenant ? LandCommerceCopy.refreshingCovenant : LandCommerceCopy.refreshCovenant,
                            systemImage: LinkpointIcons.Action.refresh.systemName
                        )
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(refreshingCovenant)
                    .accessibilityIdentifier("parcel_covenant_refresh_button")
                }
            } header: {
                Text(LandCommerceCopy.estateCovenantTitle)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    @ViewBuilder
    private func parcelMediaSection(_ parcel: ParcelSnapshot) -> some View {
        if canEditMedia || parcel.musicUrl != nil || parcel.mediaUrl != nil {
            Section {
                if canEditMedia {
                    // Bevel per-field adoption
                    // (s2222): the parcel audio
                    // stream URL well takes the
                    // s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, no
                    // disabled gate on the
                    // field itself; the
                    // canEditMedia section gate
                    // stays separate), host on
                    // the field control,
                    // caption label outside the
                    // overlay, per field not to
                    // the form body. The s2063
                    // gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is decorative
                    // and hit-test-transparent,
                    // label, binding and
                    // identifier untouched.
                    AccessibleLabeledTextField(
                        "Audio Stream URL",
                        text: $draftMusicUrl,
                        accessibilityIdentifier: "parcel_music_url_input",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    // Bevel per-field adoption
                    // (c1252): the parcel media
                    // URL well takes the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, no
                    // disabled gate on the
                    // field itself; the
                    // canEditMedia section gate
                    // stays separate), host on
                    // the field control,
                    // caption label outside the
                    // overlay, per field not to
                    // the form body. The s2063
                    // gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is decorative
                    // and hit-test-transparent,
                    // label, binding and
                    // identifier untouched.
                    AccessibleLabeledTextField(
                        "Parcel Media URL",
                        text: $draftMediaUrl,
                        accessibilityIdentifier: "parcel_media_url_input",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                }
                if let musicUrl = parcel.musicUrl {
                    parcelAudioStreamSection(musicUrl: musicUrl)
                }
                if let mediaUrl = parcel.mediaUrl {
                    parcelMediaHandoffSection(mediaUrl: mediaUrl)
                }
            } header: {
                Text(LocalizedStringKey("parcel.section.media_audio"))
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    @ViewBuilder
    private func parcelAudioPrivacySection(_ parcel: ParcelSnapshot) -> some View {
        Section {
            if canEditMedia || canEditFlags {
                AccessibleSwitchRow(
                    title: L10n.Parcel.privacyObscureMusicTitle.localized(in: locale),
                    isOn: $draftObscureMusic,
                    summary: L10n.Parcel.privacyObscureMusicSummary.localized(in: locale),
                    enabled: canEditMedia && hasParcelPropertiesUpdateCap,
                    accessibilityIdentifier: "parcel_obscure_music_switch"
                )
                AccessibleSwitchRow(
                    title: L10n.Parcel.privacyObscureMediaTitle.localized(in: locale),
                    isOn: $draftObscureMedia,
                    summary: L10n.Parcel.privacyObscureMediaSummary.localized(in: locale),
                    enabled: canEditMedia && hasParcelPropertiesUpdateCap,
                    accessibilityIdentifier: "parcel_obscure_media_switch"
                )
                if !hasParcelPropertiesUpdateCap {
                    Text(L10n.Parcel.privacyObscureCapUnsupported.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("parcel_obscure_cap_unsupported_notice")
                }
                AccessibleSwitchRow(
                    title: L10n.Parcel.privacySoundLocalTitle.localized(in: locale),
                    isOn: flagBinding(for: ParcelFlags.soundLocal),
                    summary: L10n.Parcel.privacySoundLocalSummary.localized(in: locale),
                    enabled: canEditFlags,
                    accessibilityIdentifier: "parcel_sound_local_switch"
                )
                let voiceEnabled = (draftFlags & ParcelFlags.allowVoiceChat) != 0
                AccessibleSwitchRow(
                    title: L10n.Parcel.privacyVoiceRestrictTitle.localized(in: locale),
                    isOn: Binding(
                        get: {
                            voiceEnabled && (draftFlags & ParcelFlags.useEstateVoiceChan) == 0
                        },
                        set: { restrictToParcel in
                            if restrictToParcel {
                                draftFlags &= ~ParcelFlags.useEstateVoiceChan
                            } else {
                                draftFlags |= ParcelFlags.useEstateVoiceChan
                            }
                        }
                    ),
                    summary: L10n.Parcel.privacyVoiceRestrictSummary.localized(in: locale),
                    enabled: canEditFlags && voiceEnabled,
                    accessibilityIdentifier: "parcel_voice_restrict_switch"
                )
                if !voiceEnabled {
                    Text(L10n.Parcel.privacyVoiceRequiresAllow.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("parcel_voice_requires_allow_notice")
                }
            } else {
                infoRow(
                    L10n.Parcel.privacyObscureMusicTitle.localized(in: locale),
                    value: enabledDisabledText(parcel.obscureMusic)
                )
                infoRow(
                    L10n.Parcel.privacyObscureMediaTitle.localized(in: locale),
                    value: enabledDisabledText(parcel.obscureMedia)
                )
                infoRow(
                    L10n.Parcel.privacySoundLocalTitle.localized(in: locale),
                    value: enabledDisabledText(parcel.isSoundLocal)
                )
                infoRow(
                    L10n.Parcel.privacyVoiceRestrictTitle.localized(in: locale),
                    value: enabledDisabledText(parcel.isVoiceRestrictedToParcel)
                )
            }
        } header: {
            Text(L10n.Parcel.privacySectionTitle.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder
    private func parcelAccessVerificationGatesSection(_ parcel: ParcelSnapshot) -> some View {
        Section {
            if canEditFlags {
                AccessibleSwitchRow(
                    title: L10n.Parcel.accessGatesDenyAnonymousTitle.localized(in: locale),
                    isOn: flagBinding(for: ParcelFlags.denyAnonymous),
                    summary: L10n.Parcel.accessGatesDenyAnonymousSummary.localized(in: locale),
                    accessibilityIdentifier: "parcel_access_deny_anonymous_switch"
                )
                AccessibleSwitchRow(
                    title: L10n.Parcel.accessGatesDenyAgeTitle.localized(in: locale),
                    isOn: flagBinding(for: ParcelFlags.denyAgeUnverified),
                    summary: L10n.Parcel.accessGatesDenyAgeSummary.localized(in: locale),
                    accessibilityIdentifier: "parcel_access_deny_age_switch"
                )
            } else {
                infoRow(
                    L10n.Parcel.accessGatesDenyAnonymousTitle.localized(in: locale),
                    value: enabledDisabledText(parcel.deniesAnonymous)
                )
                infoRow(
                    L10n.Parcel.accessGatesDenyAgeTitle.localized(in: locale),
                    value: enabledDisabledText(parcel.deniesAgeUnverified)
                )
            }
        } header: {
            Text(L10n.Parcel.accessGatesSectionTitle.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder
    private func parcelFlagsSection(_ parcel: ParcelSnapshot) -> some View {
        if canEditFlags {
            Section {
                flagToggleRow(title: ParcelFlagLabels.label(bit: ParcelFlags.allowFly, locale: locale) ?? "Allow Fly", bit: ParcelFlags.allowFly, id: "parcel_flag_fly")
                flagToggleRow(title: ParcelFlagLabels.label(bit: ParcelFlags.allowOtherScripts, locale: locale) ?? "Allow Scripts", bit: ParcelFlags.allowOtherScripts, id: "parcel_flag_scripts")
                flagToggleRow(title: ParcelFlagLabels.label(bit: ParcelFlags.allowLandmark, locale: locale) ?? "Allow Landmark", bit: ParcelFlags.allowLandmark, id: "parcel_flag_landmark")
                flagToggleRow(title: ParcelFlagLabels.label(bit: ParcelFlags.createObjects, locale: locale) ?? "Allow Create Objects", bit: ParcelFlags.createObjects, id: "parcel_flag_create")
                flagToggleRow(title: ParcelFlagLabels.label(bit: ParcelFlags.allowVoiceChat, locale: locale) ?? "Allow Voice", bit: ParcelFlags.allowVoiceChat, id: "parcel_flag_voice")
                flagToggleRow(title: ParcelFlagLabels.label(bit: ParcelFlags.restrictPushObject, locale: locale) ?? "Restrict Push", bit: ParcelFlags.restrictPushObject, id: "parcel_flag_push")
            } header: {
                Text(L10n.Parcel.sectionFlags.key)
                    .accessibilityAddTraits(.isHeader)
            }
        } else if !parcel.flagLabels(locale: locale).isEmpty {
            Section {
                ForEach(parcel.flagLabels(locale: locale), id: \.self) { label in
                    HStack {
                        Image(systemName: LinkpointIcons.Comms.readReceipt.systemName)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(label)
                    }
                    .frame(minHeight: 44)
                }
            } header: {
                Text(LocalizedStringKey("parcel.section.flags"))
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    @ViewBuilder
    private func parcelAudioStreamSection(musicUrl: String) -> some View {
        let state = parcelAudioPlayer.playbackState
        let isPlayingOrLoading = state.isPlayingOrLoading
        let isMuted = parcelAudioPlayer.isParcelMuted
        let streamMetadata = parcelAudioPlayer.streamMetadata

        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            HStack {
                Text(LocalizedStringKey("parcel.audio_stream"))
                    .foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: theme.spacing(.micro)) {
                    if differentiateWithoutColor {
                        Image(systemName: audioStatusIconName(for: state))
                            .linkpointFont(.caption, weight: .semibold)
                            .foregroundStyle(audioStatusColor(for: state))
                            .accessibilityHidden(true)
                    }
                    Text(audioStatusLabel(for: state))
                        .linkpointFont(.caption, weight: .semibold)
                        .foregroundStyle(audioStatusColor(for: state))
                        .accessibilityIdentifier("parcel_audio_status_label")
                }
            }

            if streamMetadata.hasTrackInfo {
                HStack(alignment: .firstTextBaseline, spacing: theme.spacing(.compact)) {
                    Image(systemName: LinkpointIcons.Media.musicNote.systemName)
                        .linkpointFont(.footnote, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        if let trackTitle = streamMetadata.trackTitle {
                            Text(trackTitle)
                                .linkpointFont(.subheadline, weight: .semibold)
                                .lineLimit(2)
                        }
                        if let artist = streamMetadata.artist {
                            Text(artist)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(streamMetadata.accessibilityDescription ?? "")
                .accessibilityIdentifier("parcel_audio_now_playing")
            }

            Text(musicUrl)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)

            if case .awaitingConsent(let host) = state {
                let promptUrl = URL(string: musicUrl)
                    ?? URL(string: "https://\(host)")
                    ?? URL(string: "https://example.invalid")!
                ParcelMediaFilterPromptCard(
                    prompt: PendingParcelMediaPrompt(
                        url: promptUrl,
                        host: host,
                        parcelName: parcel?.displayName ?? "Current Parcel",
                        mediaKind: .audio
                    ),
                    isInline: true,
                    accessibilityPrefix: "parcel_info_audio_filter_prompt"
                ) { action in
                    parcelMediaFilterStore.recordDecision(action, for: host)
                }
            } else if case .blocked(let reason) = state {
                Text(reason)
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                    .accessibilityIdentifier("parcel_audio_blocked_notice")
            } else if case .failed(let message) = state {
                Text(message)
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                    .accessibilityIdentifier("parcel_audio_failed_notice")
            }

            HStack(spacing: theme.spacing(.regular)) {
                Button {
                    let nextEnabled = !isPlayingOrLoading
                    if voiceStore.soundAudioSettings.parcelStreamEnabled != nextEnabled {
                        voiceStore.setParcelStreamEnabled(nextEnabled)
                    }
                    if nextEnabled {
                        if !parcelAudioPlayer.playbackState.isPlayingOrLoading {
                            parcelAudioPlayer.play()
                        }
                    } else if parcelAudioPlayer.isStreamEnabled || parcelAudioPlayer.playbackState.isPlayingOrLoading {
                        parcelAudioPlayer.pause()
                    }
                } label: {
                    Label(
                        isPlayingOrLoading ? "Pause" : "Play",
                        systemImage: isPlayingOrLoading ? "pause.fill" : "play.fill"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isAudioBlocked(state))
                .accessibilityIdentifier("parcel_audio_play_pause_button")

                Button {
                    parcelAudioPlayer.toggleParcelMuted()
                } label: {
                    Label(
                        isMuted ? "Unmute" : "Mute",
                        systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("parcel_audio_mute_button")
            }

            if parcelAudioPlayer.suspensionReason != .none, parcelAudioPlayer.validatedStreamUrl != nil {
                Button {
                    if !voiceStore.soundAudioSettings.parcelStreamEnabled {
                        voiceStore.setParcelStreamEnabled(true)
                    }
                    parcelAudioPlayer.play()
                } label: {
                    Label(L10n.Shell.Ui.resumeAudio.key, systemImage: "arrow.clockwise.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("parcel_audio_recover_button")
            }

            AccessibleLabeledSlider(
                label: L10n.Shell.Ui.streamVolume.localized(in: locale),
                value: Binding(
                    get: { voiceStore.soundAudioSettings.parcelStreamVolume },
                    set: { voiceStore.setParcelStreamVolume($0) }
                ),
                range: 0.0 ... 1.0,
                step: 0.05,
                unit: .percent,
                enabled: !voiceStore.soundAudioSettings.mainMuted
            )
            .accessibilityIdentifier("parcel_audio_stream_volume")
        }
        .linkpointPadding(.vertical, .micro)
    }

    @ViewBuilder
    private func parcelMediaHandoffSection(mediaUrl: String) -> some View {
        let previewValidation = ParcelMediaUrlValidation.validate(
            mediaUrl,
            policy: lifecycleStore.endpointSecurityPolicy
        )
        let isDirectVideo: Bool = {
            if case .allowed(let url, _) = previewValidation {
                return ParcelMediaContentKind.classify(url: url) == .directVideo
            }
            return false
        }()
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            HStack {
                Text(LocalizedStringKey("parcel.media"))
                    .foregroundStyle(.secondary)
                Spacer()
                if case .allowed(_, let host) = previewValidation, !host.isEmpty {
                    Text(host)
                        .linkpointFont(.caption, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("parcel_media_destination_host")
                }
            }

            Text(mediaUrl)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)

            if let mediaErrorMessage {
                Text(mediaErrorMessage)
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                    .accessibilityIdentifier("parcel_media_error_notice")
            }

            if let pendingMediaPrompt {
                ParcelMediaFilterPromptCard(
                    prompt: pendingMediaPrompt,
                    isInline: true,
                    accessibilityPrefix: "parcel_info_media_filter_prompt"
                ) { action in
                    handlePendingMediaPromptAction(action, prompt: pendingMediaPrompt)
                }
            }

            HStack(spacing: theme.spacing(.regular)) {
                Button {
                    openValidatedParcelMedia(mediaUrl)
                } label: {
                    if isDirectVideo {
                        Label(L10n.Shell.SharedMedia.playVideo.key, systemImage: LinkpointIcons.Media.ondemandVideo.systemName)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    } else {
                        Label(L10n.Settings.openMedia.key, systemImage: LinkpointIcons.System.language.systemName)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("parcel_media_open_button")

                Button {
                    openValidatedParcelMediaInSafari(mediaUrl)
                } label: {
                    Label(L10n.Shell.SharedMedia.openInSafariShort.key, systemImage: "safari")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.SharedMedia.openParcelMediaInSafariA11y.key)
                .accessibilityIdentifier("parcel_media_safari_button")
            }
        }
        .linkpointPadding(.vertical, .micro)
    }

    private func openValidatedParcelMedia(_ rawUrl: String) {
        let decision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: rawUrl,
            parcelDisplayName: parcel?.displayName,
            endpointPolicy: lifecycleStore.endpointSecurityPolicy,
            preferences: sharedMediaStore.preferences
        )
        switch decision {
        case .directVideo(let target):
            switch parcelMediaFilterStore.evaluate(url: target.url) {
            case .deny(let reason):
                pendingMediaPrompt = nil
                pendingMediaLaunch = nil
                mediaErrorMessage = reason
            case .prompt(let normalizedHost):
                mediaErrorMessage = nil
                pendingMediaLaunch = .directVideo(target)
                pendingMediaPrompt = PendingParcelMediaPrompt(
                    url: target.url,
                    host: normalizedHost,
                    parcelName: parcel?.displayName ?? "Current Parcel",
                    mediaKind: .video
                )
            case .allow:
                pendingMediaPrompt = nil
                pendingMediaLaunch = nil
                launchApprovedParcelMedia(.directVideo(target))
            }
        case .webPage(let snapshot):
            guard let rawFaceUrl = snapshot.faces.first?.currentUrl,
                  let url = URL(string: rawFaceUrl) else {
                pendingMediaPrompt = nil
                pendingMediaLaunch = nil
                launchApprovedParcelMedia(.webPage(snapshot))
                return
            }
            switch parcelMediaFilterStore.evaluate(url: url) {
            case .deny(let reason):
                pendingMediaPrompt = nil
                pendingMediaLaunch = nil
                mediaErrorMessage = reason
            case .prompt(let normalizedHost):
                mediaErrorMessage = nil
                pendingMediaLaunch = .webPage(snapshot)
                pendingMediaPrompt = PendingParcelMediaPrompt(
                    url: url,
                    host: normalizedHost,
                    parcelName: parcel?.displayName ?? "Current Parcel",
                    mediaKind: .webPage
                )
            case .allow:
                pendingMediaPrompt = nil
                pendingMediaLaunch = nil
                launchApprovedParcelMedia(.webPage(snapshot))
            }
        case .blocked(let reason):
            pendingMediaPrompt = nil
            pendingMediaLaunch = nil
            mediaErrorMessage = reason
        }
    }

    private func openValidatedParcelMediaInSafari(_ rawUrl: String) {
        let validation = ParcelMediaUrlValidation.validate(
            rawUrl,
            policy: lifecycleStore.endpointSecurityPolicy
        )
        switch validation {
        case .allowed(let url, _):
            switch parcelMediaFilterStore.evaluate(url: url) {
            case .deny(let reason):
                pendingMediaPrompt = nil
                pendingMediaLaunch = nil
                mediaErrorMessage = reason
            case .prompt(let normalizedHost):
                mediaErrorMessage = nil
                pendingMediaLaunch = .safari(url: url)
                pendingMediaPrompt = PendingParcelMediaPrompt(
                    url: url,
                    host: normalizedHost,
                    parcelName: parcel?.displayName ?? "Current Parcel",
                    mediaKind: .safari
                )
            case .allow:
                pendingMediaPrompt = nil
                pendingMediaLaunch = nil
                launchApprovedParcelMedia(.safari(url: url))
            }
        case .blocked(let reason):
            pendingMediaPrompt = nil
            pendingMediaLaunch = nil
            mediaErrorMessage = reason
        case .empty:
            pendingMediaPrompt = nil
            pendingMediaLaunch = nil
            mediaErrorMessage = ParcelMediaFeedbackLabels(
                locale: locale
            ).emptyMediaFeedback(
                parcelLabel: parcel?.displayName
            )
        }
    }

    private func handlePendingMediaPromptAction(
        _ action: ParcelMediaFilterAction,
        prompt: PendingParcelMediaPrompt
    ) {
        parcelMediaFilterStore.recordDecision(action, for: prompt.host)
        let launch = pendingMediaLaunch
        pendingMediaPrompt = nil
        pendingMediaLaunch = nil

        switch action {
        case .allowOnce, .alwaysAllow:
            if let launch {
                launchApprovedParcelMedia(launch)
            }
        case .denyOnce, .alwaysDeny:
            if case .deny(let reason) = parcelMediaFilterStore.evaluate(url: prompt.url) {
                mediaErrorMessage = reason
            }
        }
    }

    private func launchApprovedParcelMedia(_ launch: PendingParcelInfoMediaLaunch) {
        mediaErrorMessage = nil
        switch launch {
        case .directVideo(let target):
            parcelAudioPlayer.setParcelVideoActive(true)
            activeParcelVideo = target
        case .webPage(let snapshot):
            activeParcelWebSnapshot = snapshot
        case .safari(let url):
            #if canImport(SafariServices) && canImport(UIKit)
                activeSafariMediaUrl = IdentifiableMediaUrl(url: url)
            #else
                openURL(url)
            #endif
        }
    }

    private func isAudioBlocked(_ state: ParcelAudioPlaybackState) -> Bool {
        switch state {
        case .blocked, .awaitingConsent:
            return true
        case .idle, .stopped, .loading, .playing, .ducked, .pausedByFocus, .failed:
            return false
        }
    }

    private func audioStatusLabel(for state: ParcelAudioPlaybackState) -> String {
        if parcelAudioPlayer.isPausedByDataSaver {
            if let reason = parcelAudioPlayer.dataSaverPauseReason, !reason.isEmpty {
                return "Paused by Data Saver (\(reason))"
            }
            return "Paused by Data Saver"
        }
        return state.statusLabel
    }

    private func audioStatusIconName(for state: ParcelAudioPlaybackState) -> String {
        if parcelAudioPlayer.isPausedByDataSaver {
            return "exclamationmark.triangle.fill"
        }
        switch state {
        case .playing:
            return "speaker.wave.2.fill"
        case .ducked, .awaitingConsent:
            return "speaker.wave.1.fill"
        case .blocked, .failed:
            return "xmark.octagon.fill"
        case .idle, .stopped, .loading, .pausedByFocus:
            return "speaker.slash"
        }
    }

    private func audioStatusColor(for state: ParcelAudioPlaybackState) -> Color {
        if parcelAudioPlayer.isPausedByDataSaver {
            return theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast)
        }
        switch state {
        case .playing:
            return theme.statusColor(.positive, colourblindPreset: colourblindPreset, highContrast: highContrast)
        case .ducked, .awaitingConsent:
            return theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast)
        case .blocked, .failed:
            return theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast)
        case .idle, .stopped, .loading, .pausedByFocus:
            return theme.statusColor(.neutral, colourblindPreset: colourblindPreset, highContrast: highContrast)
        }
    }

    private func flagBinding(for bit: UInt32) -> Binding<Bool> {
        Binding(
            get: { (draftFlags & bit) != 0 },
            set: { enabled in
                if enabled {
                    draftFlags |= bit
                } else {
                    draftFlags &= ~bit
                }
            }
        )
    }

    private func enabledDisabledText(_ enabled: Bool) -> String {
        (enabled ? L10n.Shell.Common.enabled : L10n.Shell.Common.disabled).localized(in: locale)
    }

    private func flagToggleRow(title: String, bit: UInt32, id: String) -> some View {
        AccessibleSwitchRow(
            title: title,
            isOn: flagBinding(for: bit),
            accessibilityIdentifier: id
        )
    }

    private func draftSnapshot(
        for parcel: ParcelSnapshot
    ) -> ParcelDraftSnapshot {
        ParcelDraftSnapshot(
            localId: parcel.localId,
            name: parcel.name,
            description: parcel.descriptionText,
            musicUrl: parcel.musicUrl ?? "",
            mediaUrl: parcel.mediaUrl ?? "",
            parcelFlags: parcel.flags ?? 0,
            obscureMusic: parcel.obscureMusic,
            obscureMedia: parcel.obscureMedia,
            landingTypeCode: 0,
            userLocation: ParcelDraftVec(x: 0, y: 0, z: 0),
            userLookAt: ParcelDraftVec(x: 0, y: 0, z: 0),
            otherCleanTime: 0,
            passPrice: 0,
            passHours: 0
        )
    }

    private func applyEditDraftToFields() {
        guard let editDraft else { return }
        draftName = editDraft.name
        draftDescription = editDraft.description
        draftMusicUrl = editDraft.musicUrl
        draftMediaUrl = editDraft.mediaUrl
        draftFlags = editDraft.flags
        draftObscureMusic = editDraft.obscureMusic
        draftObscureMedia = editDraft.obscureMedia
    }

    private func syncDraftFromParcel(force: Bool) {
        guard let parcel else { return }
        if !force && loadedParcelLocalId == parcel.localId { return }
        let snapshot = draftSnapshot(for: parcel)
        if var draft = editDraft {
            draft.reconcile(snapshot)
            editDraft = draft
            if draft.pendingParcelSwitch != nil {
                return
            }
            loadedParcelLocalId = draft.localId
            applyEditDraftToFields()
            return
        }
        loadedParcelLocalId = parcel.localId
        editDraft = ParcelEditDraftPolicy(parcel: snapshot)
        applyEditDraftToFields()
    }

    private func saveParcelSettings() {
        guard canSaveProperties else { return }
        saving = true
        statusMessage = ParcelAdminGatingPolicy.savingMessage
        let draft = ParcelPropertyUpdateDraft(
            name: canEditIdentity ? draftName : (parcel?.name ?? ""),
            descriptionText: canEditIdentity ? draftDescription : (parcel?.descriptionText ?? ""),
            musicUrl: canEditMedia ? draftMusicUrl : (parcel?.musicUrl ?? ""),
            mediaUrl: canEditMedia ? draftMediaUrl : (parcel?.mediaUrl ?? ""),
            flags: canEditFlags ? draftFlags : (parcel?.flags ?? 0),
            obscureMusic: canEditMedia ? draftObscureMusic : (parcel?.obscureMusic ?? false),
            obscureMedia: canEditMedia ? draftObscureMedia : (parcel?.obscureMedia ?? false)
        )
        Task {
            let outcome = await teleportStore.updateParcelProperties(
                draft: draft,
                selfId: lifecycleStore.selfId,
                groups: adminGroups
            )
            saving = false
            statusMessage = teleportStore.parcelAdminStatusMessage ?? ParcelSaveSyncWait.message(
                for: outcome,
                confirmedMessage: ParcelAdminGatingPolicy.savedMessage
            )
        }
    }

    private func executeReturn(kind: ParcelReturnKind) {
        Task {
            let ok = await teleportStore.returnParcelObjects(
                kind: kind,
                selfId: lifecycleStore.selfId,
                groups: adminGroups
            )
            statusMessage = ok
                ? L10n.Shell.Typed.Status.parcelRequestedReturn.formatted(in: locale, ["action": kind.label.lowercased()])
                : (teleportStore.parcelAdminStatusMessage ?? ParcelAdminGatingPolicy.notAuthorizedMessage)
        }
    }

    private func returnConfirmSpec(for kind: ParcelReturnKind?) -> ConfirmDestructiveSpec? {
        guard let kind else { return nil }
        let action: ConfirmDestructiveAction = kind == .group ? .returnParcelGroup : .returnParcelOthers
        return ConfirmDestructiveUndoPolicy.spec(for: action, name: parcel?.displayName ?? "this parcel")
    }

    private var abandonConfirmSpec: ConfirmDestructiveSpec {
        ConfirmDestructiveUndoPolicy.spec(
            for: .abandonParcel,
            name: parcel?.displayName ?? "this parcel"
        )
    }

    private func effectiveEstateName(for parcel: ParcelSnapshot) -> String? {
        if let liveEstate = teleportStore.currentCovenant?.estateName, !liveEstate.isEmpty {
            return liveEstate
        }
        if let estate = parcel.estateName, !estate.isEmpty {
            return estate
        }
        return nil
    }

    private func effectiveCovenantText(for parcel: ParcelSnapshot) -> String {
        if let liveText = teleportStore.currentCovenant?.covenantText, !liveText.isEmpty {
            return liveText
        }
        return parcel.covenantText ?? ""
    }

    private func refreshCovenant(for parcelLocalId: Int) {
        refreshingCovenant = true
        Task {
            let outcome = await teleportStore.requestEstateCovenant(parcelLocalId: parcelLocalId)
            refreshingCovenant = false
            switch outcome {
            case .loaded:
                statusMessage = "Updated estate covenant."
            case .unsupported(let message), .failed(let message):
                statusMessage = message
            }
        }
    }

    private func executeAbandonLand() {
        let outcome = teleportStore.abandonParcel(
            selfId: lifecycleStore.selfId,
            groups: adminGroups
        )
        switch outcome {
        case .sent:
            statusMessage = teleportStore.parcelAdminStatusMessage ?? "Requested land abandonment."
        case .notAuthorized:
            statusMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
        case .unsupported(let message), .failed(let message):
            statusMessage = message
        }
    }

    private func infoRow(_ label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: theme.spacing(.regular)) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// Sheet for managing a parcel's Allow and Ban access lists (Slice 2).
private struct ParcelAccessListSheetView: View {
    let canManageAllowed: Bool
    let canManageBanned: Bool
    let adminGroups: [ParcelAdminGroup]

    @Environment(\.dismiss) private var dismiss
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    @State private var selectedTab: AccessTab = .allowed
    @State private var newResidentUuid = ""
    @State private var newResidentName = ""
    @State private var statusMessage: String?

    private enum AccessTab: String, CaseIterable {
        case allowed = "Allowed"
        case banned = "Banned"

        var labelKey: L10nKey {
            switch self {
            case .allowed: return L10n.Shell.Typed.EnumLabel.parcelAccessAllowed
            case .banned: return L10n.Shell.Typed.EnumLabel.parcelAccessBanned
            }
        }
    }

    private var activeEntries: [ParcelAccessEntry] {
        selectedTab == .banned ? teleportStore.parcelBanList : teleportStore.parcelAccessList
    }

    private var canEditCurrentTab: Bool {
        selectedTab == .banned ? canManageBanned : canManageAllowed
    }

    var body: some View {
        List {
            Section {
                Picker(L10n.Shell.Ui.accessList.key, selection: $selectedTab) {
                    ForEach(AccessTab.allCases, id: \.self) { tab in
                        Text(tab.labelKey.key).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
            }

            if canEditCurrentTab {
                Section {
                    // Bevel per-field adoption
                    // (s2223): the parcel access
                    // list resident UUID well
                    // takes the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, no
                    // disabled gate on the
                    // field itself; the
                    // canEditCurrentTab section
                    // gate and the add-button
                    // UUID-validity gate stay
                    // separate), host on the
                    // field control, caption
                    // label outside the
                    // overlay, per field not to
                    // the form body. The s2063
                    // gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is decorative
                    // and hit-test-transparent,
                    // label and binding
                    // untouched.
                    AccessibleLabeledTextField(
                        "Resident UUID",
                        text: $newResidentUuid,
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    // Bevel per-field adoption
                    // (s2224): the parcel access
                    // list display name well
                    // takes the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, no
                    // disabled gate on the
                    // field itself; the
                    // canEditCurrentTab section
                    // gate and the add-button
                    // UUID-validity gate stay
                    // separate), host on the
                    // field control, caption
                    // label outside the
                    // overlay, per field not to
                    // the form body. The s2063
                    // gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is decorative
                    // and hit-test-transparent,
                    // label, binding and
                    // prompt untouched.
                    AccessibleLabeledTextField(
                        "Display Name",
                        text: $newResidentName,
                        prompt: "Display Name (optional)",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    Button(L10n.Shell.Ui.addToList.formatted(in: locale, ["v1": selectedTab.labelKey.localized(in: locale)])) {
                        addEntry()
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(UUID(uuidString: newResidentUuid.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
                } header: {
                    Text(L10n.Parcel.addEntry.key)
                        .accessibilityAddTraits(.isHeader)
                }
            }

            Section {
                if teleportStore.parcelAccessListsLoadState.isRetryable {
                    AsyncLoadStateView(
                        state: teleportStore.parcelAccessListsLoadState,
                        accessibilityIdentifierPrefix: "parcel_access_lists",
                        onRetry: {
                            Task { await teleportStore.refreshParcelAccessLists() }
                        },
                        content: { _ in
                            EmptyView()
                        }
                    )
                } else if teleportStore.parcelAccessListsLoadState.kind == .loading && activeEntries.isEmpty {
                    AsyncLoadStateView(
                        state: teleportStore.parcelAccessListsLoadState,
                        accessibilityIdentifierPrefix: "parcel_access_lists"
                    ) { _ in
                        EmptyView()
                    }
                } else if activeEntries.isEmpty {
                    Text(AppLocalization.string("parcel.no_entries_in_list", locale: locale, placeholders: ["tab": selectedTab.labelKey.localized(in: locale)]))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(activeEntries) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                Text(entry.displayName)
                                    .linkpointFont(.body)
                                Text(entry.id.uuidString)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if canEditCurrentTab {
                                Button(L10n.Shell.Common.remove.key, role: .destructive) {
                                    removeEntry(entry)
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 44)
                            }
                        }
                        .linkpointPadding(.vertical, .micro)
                    }
                }
            } header: {
                Text("\(selectedTab.labelKey.localized(in: locale)) (\(activeEntries.count))")
                    .accessibilityAddTraits(.isHeader)
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(statusMessage)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.Common.done.key) { dismiss() }
                    .frame(minHeight: 44)
            }
        }
        .task {
            await teleportStore.refreshParcelAccessLists()
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Ui.accessBanLists,
            showsDismissButton: false
        )
    }

    private func addEntry() {
        let trimmedId = newResidentUuid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let uuid = UUID(uuidString: trimmedId) else { return }
        let entry = ParcelAccessEntry(id: uuid, name: newResidentName)
        var updated = activeEntries
        if !updated.contains(where: { $0.id == uuid }) {
            updated.append(entry)
        }
        let isBan = selectedTab == .banned
        let requestedName = newResidentName
        let tabLabel = selectedTab.labelKey.localized(in: locale)
        Task {
            let ok = await teleportStore.updateParcelAccessList(
                isBanList: isBan,
                entries: updated,
                selfId: lifecycleStore.selfId,
                groups: adminGroups
            )
            if ok {
                newResidentUuid = ""
                newResidentName = ""
                statusMessage = ParcelAccessRequestLabels.message(
                    isBan: isBan, name: requestedName, locale: locale
                )
                    ?? L10n.Shell.Typed.Status.parcelUpdatedList.formatted(in: locale, ["tab": tabLabel])
            } else {
                statusMessage = teleportStore.parcelAdminStatusMessage ?? ParcelAdminGatingPolicy.notAuthorizedMessage
            }
        }
    }

    private func removeEntry(_ entry: ParcelAccessEntry) {
        let updated = activeEntries.filter { $0.id != entry.id }
        let isBan = selectedTab == .banned
        Task {
            let ok = await teleportStore.updateParcelAccessList(
                isBanList: isBan,
                entries: updated,
                selfId: lifecycleStore.selfId,
                groups: adminGroups
            )
            statusMessage = ok
                ? L10n.Shell.Typed.Status.parcelRemovedEntry.formatted(in: locale, ["name": entry.displayName])
                : (teleportStore.parcelAdminStatusMessage ?? ParcelAdminGatingPolicy.notAuthorizedMessage)
        }
    }
}

/// Sheet for inspecting per-owner parcel object counts (`ParcelObjectOwnersRequest`, Low 56)
/// and returning selected owners' prims via `ParcelReturnObjects` `RT_LIST` (`1 << 4`).
private struct ParcelObjectOwnersSheetView: View {
    let parcel: ParcelSnapshot?
    let adminGroups: [ParcelAdminGroup]
    let estateOwnerId: UUID?
    let isGodlike: Bool
    let onStatus: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore

    @State private var sortOrder: ParcelObjectOwnersSortOrder = .count
    @State private var selectedOwnerIds: Set<UUID> = []
    @State private var showingReturnConfirm = false
    @State private var returning = false
    @State private var statusMessage: String?

    private var capabilities: LinkpointBaseCapabilities {
        teleportStore.parcelCapabilities
    }

    private var sortedOwners: [ParcelObjectOwnerEntry] {
        ParcelObjectOwnerEntry.sorted(teleportStore.parcelObjectOwners, by: sortOrder)
    }

    private var selectedEntries: [ParcelObjectOwnerEntry] {
        sortedOwners.filter { selectedOwnerIds.contains($0.ownerId) }
    }

    private var selectedPrimTotal: Int {
        selectedEntries.reduce(0) { $0 + $1.objectCount }
    }

    private func canReturn(entry: ParcelObjectOwnerEntry) -> Bool {
        guard let parcel, capabilities.returnParcelObjectsByOwner else { return false }
        let action = entry.requiredReturnAction(for: parcel.adminParcel)
        return ParcelAdminGatingPolicy.canPerform(
            action,
            parcel: parcel.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: adminGroups,
            estateOwnerId: estateOwnerId,
            isGodlike: isGodlike
        )
    }

    private var canReturnSelected: Bool {
        !returning
            && !selectedEntries.isEmpty
            && capabilities.returnParcelObjectsByOwner
            && selectedEntries.allSatisfy { canReturn(entry: $0) }
    }

    private var returnConfirmSpec: ConfirmDestructiveSpec {
        ConfirmDestructiveUndoPolicy.spec(
            for: .returnParcelSelectedOwners,
            name: parcel?.displayName ?? "this parcel",
            count: selectedEntries.count,
            primCount: selectedPrimTotal
        )
    }

    private var unsupportedNoticeText: String? {
        if !capabilities.parcelObjectOwners && !capabilities.returnParcelObjectsByOwner {
            return "Object owner inspection and per-owner returns (RT_LIST) are not yet exported by this linkpoint-base build."
        }
        if !capabilities.parcelObjectOwners {
            return "Object owner queries (ParcelObjectOwnersRequest) are not yet exported by this linkpoint-base build."
        }
        if !capabilities.returnParcelObjectsByOwner {
            return "Per-owner object returns (RT_LIST) are not yet exported by this linkpoint-base build. Destructive return controls are disabled."
        }
        return nil
    }

    var body: some View {
        List {
            if let notice = unsupportedNoticeText {
                Section {
                    Label(notice, systemImage: LinkpointIcons.Status.warningAmber.systemName)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("parcel_object_owners_unsupported_notice")
                }
            }

            Section {
                Picker(ParcelObjectOwnersCopy.sortBy, selection: $sortOrder) {
                    ForEach(ParcelObjectOwnersSortOrder.allCases, id: \.self) { order in
                        Text(order.label).tag(order)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityIdentifier("parcel_object_owners_sort_picker")
            }

            Section {
                if teleportStore.parcelObjectOwnersLoading {
                    Label(ParcelObjectOwnersCopy.loadingOwners, systemImage: LinkpointIcons.Action.refresh.systemName)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                } else if sortedOwners.isEmpty {
                    Text(teleportStore.parcelObjectOwnersStatusMessage ?? ParcelObjectOwnersCopy.emptyParcel)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44, alignment: .leading)
                } else {
                    ForEach(sortedOwners) { entry in
                        ownerRow(entry)
                    }
                }
            } header: {
                Text(ParcelObjectOwnersCopy.sectionHeader(count: sortedOwners.count))
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                if !selectedEntries.isEmpty {
                    Text(ParcelObjectOwnersCopy.selectedSummary(ownerCount: selectedEntries.count, primCount: selectedPrimTotal))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }

                Button(role: .destructive) {
                    showingReturnConfirm = true
                } label: {
                    Label(
                        returning ? ParcelObjectOwnersCopy.returningObjects : ParcelObjectOwnersCopy.returnSelectedObjects,
                        systemImage: "arrow.uturn.backward.circle"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(!canReturnSelected)
                .accessibilityIdentifier("parcel_return_selected_owners_button")
            }

            if let message = statusMessage ?? teleportStore.parcelObjectOwnersStatusMessage {
                Section {
                    Text(message)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(message)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    refreshOwners()
                } label: {
                    Label(ParcelObjectOwnersCopy.refresh, systemImage: LinkpointIcons.Action.refresh.systemName)
                        .frame(minHeight: 44)
                }
                .disabled(teleportStore.parcelObjectOwnersLoading || !capabilities.parcelObjectOwners)
                .accessibilityIdentifier("parcel_object_owners_refresh_button")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.Common.done.key) { dismiss() }
                    .frame(minHeight: 44)
            }
        }
        .confirmationDialog(
            returnConfirmSpec.title,
            isPresented: $showingReturnConfirm,
            titleVisibility: .visible
        ) {
            Button(returnConfirmSpec.confirmLabel, role: .destructive) {
                executeReturnSelected()
            }
            .accessibilityIdentifier(returnConfirmSpec.confirmAccessibilityId)
            Button(L10n.Common.cancel.key, role: .cancel) {}
                .accessibilityIdentifier(returnConfirmSpec.dismissAccessibilityId)
        } message: {
            Text(returnConfirmSpec.message)
        }
        .task {
            await loadOwners()
        }
        .linkpointSheetChrome(
            verbatimTitle: ParcelObjectOwnersCopy.sheetTitle,
            showsDismissButton: false
        )
    }

    @ViewBuilder
    private func ownerRow(_ entry: ParcelObjectOwnerEntry) -> some View {
        let isSelected = selectedOwnerIds.contains(entry.ownerId)
        let selectable = canReturn(entry: entry)
        Button {
            toggleSelection(entry.ownerId)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? .accentColor : .secondary)
                    .opacity(selectable ? 1.0 : 0.35)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.effectiveDisplayName)
                            .linkpointFont(.body)
                            .foregroundStyle(.primary)
                        if entry.isGroupOwned {
                            Text(ParcelObjectOwnersCopy.groupBadge)
                                .linkpointFont(.caption2, weight: .semibold)
                                .linkpointPadding(.horizontal, .compact)
                                .linkpointPadding(.vertical, .micro)
                                .background(Color.secondary.opacity(0.18), in: Capsule())
                        }
                    }
                    HStack(spacing: 8) {
                        Text(ParcelObjectOwnersCopy.primCount(entry.objectCount))
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        if let timestamp = entry.mostRecentTimestamp {
                            Text(timestamp.formatted(date: .abbreviated, time: .shortened))
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !selectable, capabilities.returnParcelObjectsByOwner {
                            Text(ParcelObjectOwnersCopy.readOnlyBadge)
                                .linkpointFont(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.linkpointFocusableRectangle)
        .disabled(!selectable)
    }

    private func toggleSelection(_ ownerId: UUID) {
        if selectedOwnerIds.contains(ownerId) {
            selectedOwnerIds.remove(ownerId)
        } else {
            selectedOwnerIds.insert(ownerId)
        }
    }

    private func refreshOwners() {
        Task {
            await loadOwners()
        }
    }

    private func loadOwners() async {
        let outcome = await teleportStore.refreshParcelObjectOwners()
        switch outcome {
        case .loaded(let entries):
            let validIds = Set(entries.map(\.ownerId))
            selectedOwnerIds = selectedOwnerIds.intersection(validIds)
            statusMessage = entries.isEmpty
                ? "No objects found on this parcel."
                : "Loaded \(entries.count) object \(entries.count == 1 ? "owner" : "owners")."
        case .unsupported(let message), .failed(let message):
            selectedOwnerIds.removeAll()
            statusMessage = message
        }
    }

    private func executeReturnSelected() {
        let ownerIds = selectedEntries.map(\.ownerId)
        let ownerCount = ownerIds.count
        let primTotal = selectedPrimTotal
        guard !ownerIds.isEmpty else { return }
        returning = true
        Task {
            defer { returning = false }
            let outcome = await teleportStore.returnParcelObjects(
                forOwnerIds: ownerIds,
                selfId: lifecycleStore.selfId,
                groups: adminGroups
            )
            switch outcome {
            case .sent:
                selectedOwnerIds.removeAll()
                let message = "Requested return of \(primTotal) \(primTotal == 1 ? "prim" : "prims") for \(ownerCount) \(ownerCount == 1 ? "owner" : "owners")."
                statusMessage = message
                onStatus(message)
            case .notAuthorized:
                let message = ParcelAdminGatingPolicy.notAuthorizedMessage
                statusMessage = message
                onStatus(message)
            case .unsupported(let message), .failed(let message):
                statusMessage = message
                onStatus(message)
            }
        }
    }
}

private enum ParcelObjectOwnersCopy {
    static let manageObjectOwners = "Manage Object Owners"
    static let sheetTitle = "Object Owners"
    static let sortBy = "Sort By"
    static let loadingOwners = "Loading object owners\u{2026}"
    static let emptyParcel = "No objects found on this parcel."
    static let returnSelectedObjects = "Return Selected Objects"
    static let returningObjects = "Returning Objects\u{2026}"
    static let refresh = "Refresh"
    static let groupBadge = "Group"
    static let readOnlyBadge = "Read-Only"

    static func sectionHeader(count: Int) -> String {
        "Object Owners (\(count))"
    }

    static func primCount(_ count: Int) -> String {
        "\(count) \(count == 1 ? "prim" : "prims")"
    }

    static func selectedSummary(ownerCount: Int, primCount: Int) -> String {
        "Selected: \(ownerCount) \(ownerCount == 1 ? "owner" : "owners") (\(self.primCount(primCount)))"
    }
}

private struct IdentifiableMediaUrl: Identifiable {
    let id = UUID()
    let url: URL
}

private enum LandCommerceCopy {
    static let readOnlyNotice =
        "Land purchase, group deeding, and land abandonment are read-only in this build."
    static let estateCovenantTitle = "Estate Covenant"
    static let covenantTermsTitle = "Covenant Terms"
    static let covenantTermsEmpty = "No estate covenant terms were provided."
    static let refreshCovenant = "Refresh Covenant"
    static let refreshingCovenant = "Refreshing Covenant\u{2026}"
    static let parcelLabel = "Parcel"
    static let priceLabel = "Price"
    static let passPriceLabel = "Pass Price"
    static let passDurationLabel = "Duration"
    static let accessPassSummaryHeader = "Access Pass Summary"
    static let areaLabel = "Area"
    static let objectsIncludedLabel = "Objects Included"
    static let balanceLabel = "Your L$ Balance"
    static let purchaseSummaryHeader = "Purchase Summary"
    static let ownershipHeader = "Ownership"
    static let ownershipModeLabel = "Ownership Mode"
    static let buyForYourself = "Buy for Yourself"
    static let buyForGroup = "Buy for Group"
    static let noDeedGroupNotice = "No active group has Land Deed permission."
    static let targetGroupLabel = "Target Group"
    static let removeOwnerContribution = "Remove Owner Contribution"
    static let loadingCovenant = "Loading estate covenant\u{2026}"
    static let covenantNotRequired = "No estate covenant acceptance is required for this parcel."
    static let covenantAgreeToggle = "I agree to the estate covenant"
    static let retryLabel = "Retry"
    static let deedSummaryHeader = "Deed Summary"
    static let deedOptionsHeader = "Group Deed Options"
    static let deedContributeToggle = "Owner Makes Contribution With Deed"
    static let deedToGroupTitle = "Deed to Group"

    /// Mirror cycle 1130: the shortfall amount groups
    /// per the caller's active UI locale (Environment
    /// locale in the buy-land sheet), never the process
    /// default — c1129 ActiveLocaleAmountPolicy caller
    /// adoption, Android 53239dab buy-land arm.
    /// Mirror cycle 1131: parcel area groups per the
    /// caller's active UI locale (Environment locale in
    /// the parcel-info rows, buy-land sheet and deed
    /// sheet), never the process default — c1130
    /// catch-up, Android 53239dab active-locale arm.
    /// One composed shape for all three callers so the
    /// unit suffix cannot drift between sheets.
    static func areaValue(
        _ area: Int,
        locale: Locale
    ) -> String {
        let formatted = ActiveLocaleAmountPolicy
            .wholeNumber(area, locale: locale)
        return "\(formatted) m\u{00B2}"
    }

    static func shortfallMessage(
        _ amount: Int,
        locale: Locale
    ) -> String {
        let formatted = ActiveLocaleAmountPolicy
            .signedLinden(amount, locale: locale)
        return "You need \(formatted) more to buy this parcel."
    }
}

private struct BuyLandPresentation: Identifiable {
    let id = UUID()
    let forGroup: Bool
}

private enum SellLandPresentationMode: Equatable {
    case configureSale
    case cancelSale
}

private struct SellLandPresentation: Identifiable {
    let id = UUID()
    let mode: SellLandPresentationMode
}

/// Commerce-confirmed sheet for listing a parcel for sale or cancelling an active sale.
/// Enforces `CommerceConfirmationPolicy` (2pt warning top border, locked swipe/backdrop
/// dismissal on confirmation, Escape routing, and 440pt regular-width layout cap) and
/// awaits simulator confirmation via `ParcelSaveSyncWait`.
private struct SellLandSheetView: View {
    let parcel: ParcelSnapshot
    let initialMode: SellLandPresentationMode
    let adminGroups: [ParcelAdminGroup]
    let onStatus: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore

    @State private var priceText: String
    @State private var authorizedBuyerText: String
    @State private var includeObjects: Bool
    @State private var isConfirmStep: Bool
    @State private var isCancellingSale: Bool
    @State private var submitting = false
    @State private var validationError: String?
    @State private var statusBanner: String?

    init(
        parcel: ParcelSnapshot,
        initialMode: SellLandPresentationMode,
        adminGroups: [ParcelAdminGroup],
        onStatus: @escaping (String) -> Void
    ) {
        self.parcel = parcel
        self.initialMode = initialMode
        self.adminGroups = adminGroups
        self.onStatus = onStatus
        let existingPrice = max(0, parcel.salePrice ?? 0)
        _priceText = State(initialValue: "\(existingPrice)")
        let existingBuyer = parcel.authorizedBuyerId.flatMap { id in
            id.uuidString == "00000000-0000-0000-0000-000000000000" ? nil : id.uuidString
        } ?? ""
        _authorizedBuyerText = State(initialValue: existingBuyer)
        _includeObjects = State(initialValue: parcel.includesObjectsInSale)
        _isCancellingSale = State(initialValue: initialMode == .cancelSale)
        _isConfirmStep = State(initialValue: initialMode == .cancelSale)
    }

    private var dismissalPolicy: CommerceConfirmationPolicy.Dismissal {
        CommerceConfirmationPolicy.dismissal(
            canDismiss: !submitting,
            submitting: submitting,
            isConfirmation: isConfirmStep
        )
    }

    private var parsedPrice: Int? {
        if case .success(let value) = ParcelSaleDraftPolicy.parseSalePrice(priceText) {
            return value
        }
        return nil
    }

    private var parsedBuyer: Result<UUID?, ParcelSaleValidationError> {
        ParcelSaleDraftPolicy.parseAuthorizedBuyerInput(authorizedBuyerText)
    }

    private var formattedPrice: String {
        CommerceConfirmationPolicy.formatSignedLinden(parsedPrice ?? 0)
    }

    var body: some View {
        List {
            if isConfirmStep {
                confirmationSection
            } else {
                configurationSection
            }

            if let feedback = validationError ?? statusBanner {
                Section {
                    Text(feedback)
                        .linkpointFont(.footnote)
                        .foregroundStyle(validationError != nil ? theme.scheme.error.color : .secondary)
                        .linkpointPoliteStatus(feedback)
                        .accessibilityIdentifier("sell_land_feedback_banner")
                }
            }

            actionSection
        }
        .frame(
            maxWidth: horizontalSizeClass == .regular
                ? CommerceConfirmationPolicy.regularMaxWidth
                : nil
        )
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: isCancellingSale ? L10n.Parcel.sellLandCancelTitle : L10n.Parcel.sellLandTitle,
            showsDismissButton: false
        )
        .linkpointCommerceConfirmation(
            canDismiss: !submitting,
            submitting: submitting,
            isConfirmation: isConfirmStep,
            onDismissBlocked: {
                statusBanner = L10n.Parcel.sellLandDismissBlocked.localized(in: locale)
            }
        )
        .accessibilityIdentifier("sell_land_sheet")
    }

    @ViewBuilder
    private var configurationSection: some View {
        Section {
            LabeledContent(L10n.Shell.Docked.parcelTitle.key, value: parcel.displayName)
                .frame(minHeight: 44)

            VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                Text(L10n.Parcel.sellLandPriceLabel.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                TextField("0", text: $priceText)
                    .linkpointFont(.body)
                #if canImport(UIKit)
                    .keyboardType(.numberPad)
                #endif
                    .frame(minHeight: 44)
                    .accessibilityLabel(L10n.Parcel.sellLandPriceLabel.localized(in: locale))
                    .accessibilityIdentifier("sell_land_price_field")
            }

            VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                Text(L10n.Parcel.sellLandBuyerLabel.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                TextField(
                    L10n.Parcel.sellLandBuyerPlaceholder.localized(in: locale),
                    text: $authorizedBuyerText
                )
                .linkpointFont(.body)
                #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
                    .accessibilityLabel(L10n.Parcel.sellLandBuyerLabel.localized(in: locale))
                    .accessibilityIdentifier("sell_land_buyer_field")
            }

            AccessibleSwitchRow(
                title: L10n.Parcel.sellLandIncludeObjects.localized(in: locale),
                isOn: $includeObjects,
                accessibilityIdentifier: "sell_land_include_objects_toggle"
            )
        }
    }

    @ViewBuilder
    private var confirmationSection: some View {
        Section {
            HStack(alignment: .top, spacing: theme.spacing(.regular)) {
                Image(systemName: LinkpointIcons.Status.warning.systemName)
                    .foregroundStyle(theme.extra.warn.color)
                    .accessibilityHidden(true)
                Text(
                    isCancellingSale
                        ? L10n.Parcel.sellLandCancelWarning.key
                        : L10n.Parcel.sellLandConfirmWarning.key
                )
                .linkpointFont(.footnote)
            }
            .linkpointPadding(.vertical, .micro)

            LabeledContent(L10n.Shell.Docked.parcelTitle.key, value: parcel.displayName)
                .frame(minHeight: 44)

            if !isCancellingSale {
                LabeledContent(L10n.Parcel.sellLandPriceLabel.key, value: formattedPrice)
                    .frame(minHeight: 44)
                LabeledContent(
                    L10n.Parcel.sellLandBuyerLabel.key,
                    value: authorizedBuyerSummary
                )
                .frame(minHeight: 44)
                LabeledContent(
                    L10n.Parcel.sellLandIncludeObjects.key,
                    value: (includeObjects ? L10n.Parcel.sellLandObjectsYes : L10n.Parcel.sellLandObjectsNo)
                        .localized(in: locale)
                )
                .frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder
    private var actionSection: some View {
        Section {
            if isConfirmStep {
                Button {
                    submitSaleUpdate()
                } label: {
                    HStack(spacing: theme.spacing(.cozy)) {
                        if submitting {
                            ProgressView()
                                .accessibilityHidden(true)
                        }
                        Text(confirmButtonLabel)
                            .linkpointFont(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(submitting || !teleportStore.parcelCapabilities.sellParcel)
                .accessibilityIdentifier("sell_land_confirm_button")

                if !isCancellingSale {
                    Button(L10n.Parcel.sellLandBackToEdit.key) {
                        validationError = nil
                        isConfirmStep = false
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(!dismissalPolicy.allowsExplicitDismiss)
                    .accessibilityIdentifier("sell_land_back_button")
                }
            } else {
                Button {
                    advanceToConfirmation()
                } label: {
                    Text(L10n.Parcel.sellLandReviewButton.key)
                        .linkpointFont(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(submitting)
                .accessibilityIdentifier("sell_land_review_button")
            }

            Button(L10n.Common.cancel.key, role: .cancel) {
                dismiss()
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity, minHeight: 44)
            .disabled(!dismissalPolicy.allowsExplicitDismiss)
            .accessibilityIdentifier("sell_land_cancel_button")
        }
    }

    private var authorizedBuyerSummary: String {
        if case .success(let buyerId) = parsedBuyer, let buyerId {
            return buyerId.uuidString
        }
        return L10n.Parcel.sellLandBuyerAnyone.localized(in: locale)
    }

    private var confirmButtonLabel: String {
        if submitting {
            return L10n.Parcel.sellLandSubmitting.localized(in: locale)
        }
        if isCancellingSale {
            return L10n.Parcel.sellLandConfirmCancelButton.localized(in: locale)
        }
        return L10n.Parcel.sellLandConfirmButton.formatted(
            in: locale,
            ["price": formattedPrice]
        )
    }

    private func advanceToConfirmation() {
        validationError = nil
        switch ParcelSaleDraftPolicy.parseSalePrice(priceText) {
        case .failure:
            validationError = L10n.Parcel.sellLandInvalidPrice.localized(in: locale)
            return
        case .success:
            break
        }
        if case .failure = parsedBuyer {
            validationError = L10n.Parcel.sellLandInvalidBuyer.localized(in: locale)
            return
        }
        isConfirmStep = true
    }

    private func submitSaleUpdate() {
        guard !submitting else { return }
        validationError = nil
        let targetPrice: Int
        let targetBuyer: UUID?
        if isCancellingSale {
            targetPrice = 0
            targetBuyer = nil
        } else {
            switch ParcelSaleDraftPolicy.parseSalePrice(priceText) {
            case .failure:
                validationError = L10n.Parcel.sellLandInvalidPrice.localized(in: locale)
                return
            case .success(let value):
                targetPrice = value
            }
            switch parsedBuyer {
            case .failure:
                validationError = L10n.Parcel.sellLandInvalidBuyer.localized(in: locale)
                return
            case .success(let uuid):
                targetBuyer = uuid
            }
        }

        submitting = true
        statusBanner = ParcelAdminGatingPolicy.savingMessage
        Task {
            let outcome = await teleportStore.updateParcelSale(
                isForSale: !isCancellingSale,
                salePrice: targetPrice,
                includeObjects: isCancellingSale ? false : includeObjects,
                authorizedBuyerId: targetBuyer,
                selfId: lifecycleStore.selfId,
                groups: adminGroups
            )
            submitting = false
            let confirmedCopy = (isCancellingSale ? L10n.Parcel.sellLandCancelConfirmed : L10n.Parcel.sellLandConfirmed)
                .localized(in: locale)
            let message = outcome == .confirmed
                ? confirmedCopy
                : (teleportStore.parcelAdminStatusMessage ?? ParcelSaveSyncWait.message(
                    for: outcome,
                    confirmedMessage: confirmedCopy
                ))
            statusBanner = message
            onStatus(message)
            if outcome == .confirmed || outcome == .timedOut {
                dismiss()
            }
        }
    }
}

/// Sheet for buying a parcel personally or for an active group.
/// Wired to `BuyLandCovenantPurchaseErrorPolicy` for generation-guarded 8s
/// covenant timeouts, 48pt full-width Retry, polite VoiceOver inline error
/// banners above the bottom action bar, and `BuyLindenShortfallPolicy` for
/// in-place L$ balance top-up recovery.
private struct BuyLandSheetView: View {
    let parcel: ParcelSnapshot
    let initialForGroup: Bool
    let eligibleGroups: [GroupMembership]
    let adminGroups: [ParcelAdminGroup]
    let selfId: UUID?
    let onStatus: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore

    @State private var buyForGroup: Bool
    @State private var selectedGroupId: UUID?
    @State private var removeContribution = false
    @State private var covenantAccepted = false
    @State private var covenantGeneration = 0
    @State private var covenantLoadState: BuyLandCovenantPurchaseErrorPolicy.CovenantLoadState
    @State private var covenantReply: ParcelCovenantReply?
    @State private var covenantLoadTask: Task<Void, Never>?
    @State private var covenantTimeoutTask: Task<Void, Never>?
    @State private var submissionErrorBanner: String?
    @State private var submitting = false
    @State private var browserTripOutstanding = false
    @State private var lindeXQuoteState: LindeXQuoteState = .idle
    @State private var spendGuardrailConfig = LindenSpendGuardrailConfig()
    @State private var spendGuardrailAcknowledged = false
    @State private var showingSpendGuardrails = false
    @State private var spendGate = LindenSpendGateCoordinator()

    init(
        parcel: ParcelSnapshot,
        initialForGroup: Bool,
        eligibleGroups: [GroupMembership],
        adminGroups: [ParcelAdminGroup],
        selfId: UUID?,
        onStatus: @escaping (String) -> Void
    ) {
        self.parcel = parcel
        self.initialForGroup = initialForGroup
        self.eligibleGroups = eligibleGroups
        self.adminGroups = adminGroups
        self.selfId = selfId
        self.onStatus = onStatus
        _buyForGroup = State(initialValue: initialForGroup && !eligibleGroups.isEmpty)
        _selectedGroupId = State(initialValue: eligibleGroups.first?.id)
        _covenantLoadState = State(initialValue: BuyLandCovenantPurchaseErrorPolicy.beginRequest(generation: 1))
    }

    private var salePrice: Int {
        max(0, parcel.salePrice ?? 0)
    }

    private var lindenBalance: Int? {
        commerceInventoryStore.lindenBalance
    }

    private var shortfallAmount: Int? {
        BuyLindenShortfallPolicy.shortfall(price: salePrice, balance: lindenBalance)
    }

    private var isUnaffordable: Bool {
        shortfallAmount != nil
    }

    private var buyLindenOffer: BuyLindenOffer? {
        BuyLindenShortfallPolicy.buyLandOffer(
            price: salePrice,
            balance: lindenBalance,
            rawBuyCurrencyURL: commerceInventoryStore.buyCurrencyUrl?.absoluteString
        )
    }

    private var groupSelectionValid: Bool {
        if !buyForGroup { return true }
        guard let selectedGroupId else { return false }
        return ParcelAdminGatingPolicy.canBuyForGroup(groupId: selectedGroupId, groups: adminGroups)
    }

    private var isBusy: Bool {
        submitting || spendGate.isAuthorizing
    }

    private var spendGateRequest: LindenSpendGateRequest {
        LindenSpendGateRequest(
            amountLinden: salePrice,
            currentBalance: lindenBalance,
            targetId: buyForGroup ? selectedGroupId : nil,
            targetName: parcel.displayName,
            ledger: commerceInventoryStore.spendGuardrailLedger,
            config: spendGuardrailConfig,
            acknowledged: spendGuardrailAcknowledged,
            requireKnownBalance: true,
            biometricReason: LindenSpendGateCoordinator.biometricPromptReason(
                amountLinden: salePrice,
                actionLabel: "land purchase"
            )
        )
    }

    private var spendGateEvaluation: LindenSpendGateEvaluation {
        spendGate.evaluate(spendGateRequest)
    }

    private var spendGuardrailGate: SpendGuardrailSheetGate {
        spendGateEvaluation.guardrailGate
    }

    private var canSubmitPurchase: Bool {
        !isBusy
            && validationReason == .valid
            && teleportStore.parcelCapabilities.buyParcel
            && spendGateEvaluation.canSubmit
    }

    /// c808: first blocking validation reason, derived from
    /// live sheet state; gates submit and drives the banner
    /// above the action bar.
    private var validationReason: BuyLandValidationReason {
        BuyLandValidationReason.derive(
            isForSale: parcel.isForSale,
            isAuthorizedBuyer: parcel.isAuthorizedBuyer(selfId),
            rawSalePrice: parcel.salePrice,
            lindenBalance: lindenBalance,
            shortfallAmount: shortfallAmount,
            buyForGroup: buyForGroup,
            selectedGroupName: selectedGroupName,
            selectedGroupHasDeedPower: groupSelectionValid,
            covenantState: covenantLoadState,
            covenantAccepted: covenantAccepted
        )
    }

    private var selectedGroupName: String? {
        guard let selectedGroupId else { return nil }
        return eligibleGroups
            .first(where: { $0.id == selectedGroupId })?.name
            ?? "the selected group"
    }

    private var validationSummary: String {
        BuyLandValidationLabels.localized(in: locale)
            .summary(for: validationReason)
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Text(LandCommerceCopy.parcelLabel)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(parcel.displayName)
                        .multilineTextAlignment(.trailing)
                }
                .frame(minHeight: 44)

                HStack {
                    Text(LandCommerceCopy.priceLabel)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(ActiveLocaleAmountPolicy.signedLinden(salePrice, locale: locale))
                        .linkpointFont(.headline)
                        .foregroundStyle(isUnaffordable ? theme.scheme.error.color : Color.accentColor)
                }
                .frame(minHeight: 44)

                if let area = parcel.area {
                    HStack {
                        Text(LandCommerceCopy.areaLabel)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(LandCommerceCopy.areaValue(area, locale: locale))
                    }
                    .frame(minHeight: 44)
                }

                HStack {
                    Text(LandCommerceCopy.objectsIncludedLabel)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(parcel.includesObjectsInSale ? "Yes" : "Land Only")
                }
                .frame(minHeight: 44)

                HStack {
                    Text(LandCommerceCopy.balanceLabel)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(lindenBalance.map { ActiveLocaleAmountPolicy.signedLinden($0, locale: locale) } ?? "\u{2014}")
                        .foregroundStyle(isUnaffordable ? theme.scheme.error.color : Color.primary)
                }
                .frame(minHeight: 44)
            } header: {
                Text(LandCommerceCopy.purchaseSummaryHeader)
                    .accessibilityAddTraits(.isHeader)
            }

            if let shortfallAmount {
                Section {
                    VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                        HStack(alignment: .top, spacing: theme.spacing(.cozy)) {
                            Image(systemName: LinkpointIcons.Status.badgeAlert.systemName)
                                .foregroundStyle(theme.statusChromeColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                                .accessibilityHidden(true)
                            Text(LandCommerceCopy.shortfallMessage(shortfallAmount, locale: locale))
                                .linkpointFont(.subheadline)
                                .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("buy_land_shortfall_notice")

                        if let offer = buyLindenOffer {
                            LindeXQuoteInlineView(
                                state: lindeXQuoteState,
                                accessibilityIdentifier: "buy_land_lindex_quote"
                            )
                            BuyLindenShortfallButton(
                                offer: offer,
                                isDisabled: browserTripOutstanding
                            ) {
                                launchBuyLinden(offer)
                            }
                        }
                    }
                    .linkpointPadding(.vertical, .micro)
                }
            }

            Section {
                Picker(LandCommerceCopy.ownershipModeLabel, selection: $buyForGroup) {
                    Text(LandCommerceCopy.buyForYourself).tag(false)
                    if !eligibleGroups.isEmpty {
                        Text(LandCommerceCopy.buyForGroup).tag(true)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityIdentifier("buy_land_ownership_mode_picker")

                if buyForGroup {
                    if eligibleGroups.isEmpty {
                        Text(LandCommerceCopy.noDeedGroupNotice)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Picker(LandCommerceCopy.targetGroupLabel, selection: $selectedGroupId) {
                            ForEach(eligibleGroups) { group in
                                Text(group.name).tag(Optional(group.id))
                            }
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("buy_land_group_picker")

                        AccessibleSwitchRow(
                            title: LandCommerceCopy.removeOwnerContribution,
                            isOn: $removeContribution,
                            accessibilityIdentifier: "buy_land_remove_contribution_toggle"
                        )
                    }
                }
            } header: {
                Text(LandCommerceCopy.ownershipHeader)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                covenantSectionBody
            } header: {
                Text(LandCommerceCopy.estateCovenantTitle)
                    .accessibilityAddTraits(.isHeader)
            }

            if salePrice > 0,
               spendGuardrailGate.evaluation.hasAnyAlert || spendGateEvaluation.requiresBiometricPrompt {
                Section {
                    SpendGuardrailSectionView(
                        amountLinden: salePrice,
                        gate: spendGuardrailGate,
                        acknowledged: $spendGuardrailAcknowledged,
                        accessibilityPrefix: "buy_land",
                        biometricNoticeMessage: spendGateEvaluation.requiresBiometricPrompt
                            ? LindenSpendGateCoordinator.biometricPromptReason(
                                amountLinden: salePrice,
                                actionLabel: "land purchase"
                            )
                            : nil,
                        onOpenSpendGuardrails: {
                            showingSpendGuardrails = true
                        },
                        acknowledgeDisabled: isBusy
                    )
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .safeAreaInset(edge: .bottom) {
            bottomActionArea
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) {
                    cancelCovenantTasks()
                    dismiss()
                }
                .disabled(isBusy)
                .frame(minHeight: 44)
            }
        }
        .onAppear {
            reloadSpendGuardrailConfig()
            commerceInventoryStore.refreshLindenBalance()
            startCovenantRequest(isRetry: false)
        }
        .onDisappear {
            spendGate.invalidate()
            cancelCovenantTasks()
        }
        .sheet(
            isPresented: $showingSpendGuardrails,
            onDismiss: { reloadSpendGuardrailConfig() },
            content: {
                LindenSpendGuardrailsSettingsView()
            }
        )
        .onChange(of: buyForGroup) { _, _ in
            applyClearingEdit(.ownershipMode)
        }
        .onChange(of: selectedGroupId) { _, _ in
            applyClearingEdit(.groupSelection)
        }
        .onChange(of: covenantAccepted) { _, _ in
            applyClearingEdit(.covenantAcceptance)
        }
        .onChange(of: parcel.localId) { _, _ in
            spendGuardrailAcknowledged = false
            applyClearingEdit(.targetChanged)
            startCovenantRequest(isRetry: false)
        }
        .onChange(of: parcel.salePrice) { _, _ in
            spendGuardrailAcknowledged = false
            applyClearingEdit(.targetChanged)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                cancelCovenantTasks()
            } else if browserTripOutstanding {
                browserTripOutstanding = false
                if BuyLindenShortfallPolicy.returnPlan.refreshBalance {
                    commerceInventoryStore.refreshLindenBalance()
                }
            }
        }
        .task(id: shortfallAmount) {
            guard let needed = shortfallAmount,
                  LindeXQuoteService.supportsGrid(commerceInventoryStore.activeGridKey) else {
                lindeXQuoteState = .idle
                return
            }
            lindeXQuoteState = .loading(lindenAmount: needed)
            lindeXQuoteState = await commerceInventoryStore.fetchLindeXQuote(amount: needed)
        }
        .linkpointSheetChrome(
            verbatimTitle: buyForGroup ? "Buy Land for Group" : "Buy Land",
            showsDismissButton: false
        )
        .linkpointCommerceConfirmation(
            canDismiss: !isBusy,
            submitting: isBusy,
            onDismissBlocked: {
                // G-701-1: BuyLand is one of the four
                // irreversible L$ flows (mirror cycle 700);
                // lock dismissal while biometric confirmation
                // or submission is active.
                submissionErrorBanner = spendGate.isAuthorizing
                    ? LindenSpendGateCoordinator.biometricPromptReason(
                        amountLinden: salePrice,
                        actionLabel: "land purchase"
                    )
                    : "Submitting Purchase\u{2026}"
            }
        )
        .accessibilityIdentifier("buy_land_sheet")
    }

    @ViewBuilder
    private var covenantSectionBody: some View {
        switch covenantLoadState {
        case .loading:
            HStack(spacing: theme.spacing(.regular)) {
                ProgressView()
                    .accessibilityHidden(true)
                Text(LandCommerceCopy.loadingCovenant)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("buy_land_covenant_loading")

        case .notRequired:
            VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                if let estate = covenantReply?.estateName, !estate.isEmpty {
                    Text(estate)
                        .linkpointFont(.subheadline, weight: .semibold)
                }
                Text(LandCommerceCopy.covenantNotRequired)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            .linkpointPadding(.vertical, .micro)
            .accessibilityIdentifier("buy_land_covenant_not_required")

        case .loaded:
            VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
                if let estate = covenantReply?.estateName ?? parcel.estateName, !estate.isEmpty {
                    Text(estate)
                        .linkpointFont(.subheadline, weight: .semibold)
                }
                let text = covenantReply?.covenantText ?? parcel.covenantText ?? ""
                Text(text.isEmpty ? "Estate covenant applies to this parcel." : text)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("buy_land_covenant_body")

                AccessibleSwitchRow(
                    title: LandCommerceCopy.covenantAgreeToggle,
                    isOn: $covenantAccepted,
                    accessibilityIdentifier: "buy_land_covenant_accept_toggle"
                )
            }
            .linkpointPadding(.vertical, .micro)

        case .failed(let messageKey, let detail):
            VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
                HStack(alignment: .top, spacing: theme.spacing(.cozy)) {
                    Image(systemName: LinkpointIcons.Status.warning.systemName)
                        .foregroundStyle(theme.statusChromeColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                        .accessibilityHidden(true)
                    Text(localizedPolicyMessage(key: messageKey, detail: detail))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.primary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("buy_land_covenant_error")

                Button {
                    applyClearingEdit(.covenantRetry)
                    startCovenantRequest(isRetry: true)
                } label: {
                    Label(LandCommerceCopy.retryLabel, systemImage: LinkpointIcons.Action.refresh.systemName)
                        .linkpointFont(.subheadline, weight: .semibold)
                        .frame(
                            maxWidth: BuyLandCovenantPurchaseErrorPolicy.retryIsFullWidth ? .infinity : nil,
                            minHeight: CGFloat(BuyLandCovenantPurchaseErrorPolicy.retryMinHeightPt)
                        )
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier(BuyLandCovenantPurchaseErrorPolicy.retryAccessibilityIdentifier)
            }
            .linkpointPadding(.vertical, .micro)
        }
    }

    private var bottomActionArea: some View {
        VStack(spacing: theme.spacing(.none)) {
            if !validationSummary.isEmpty {
                let warnTokens = theme.statusTokens(
                    for: .warning,
                    colourblindPreset: colourblindPreset,
                    highContrast: highContrast,
                    containerAlpha: 0.12
                )
                HStack(alignment: .top, spacing: theme.spacing(.cozy)) {
                    Image(systemName: LinkpointIcons.Status.info.systemName)
                        .foregroundStyle(warnTokens.containerForeground.color)
                        .accessibilityHidden(true)
                    Text(validationSummary)
                        .linkpointFont(.footnote, weight: .semibold)
                        .foregroundStyle(warnTokens.containerForeground.color)
                        .frame(
                            maxWidth: .infinity,
                            alignment: .leading
                        )
                }
                .linkpointPadding(.horizontal, .relaxed)
                .linkpointPadding(.vertical, .regular)
                .background(warnTokens.containerBackground.color)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(
                    "buy_land_validation_banner"
                )
                .linkpointPoliteStatus(validationSummary)
            }

            if let submissionErrorBanner {
                let errorTokens = theme.statusTokens(
                    for: .error,
                    colourblindPreset: colourblindPreset,
                    highContrast: highContrast,
                    containerAlpha: 0.12
                )
                HStack(alignment: .top, spacing: theme.spacing(.cozy)) {
                    Image(systemName: LinkpointIcons.Status.warning.systemName)
                        .foregroundStyle(errorTokens.containerForeground.color)
                        .accessibilityHidden(true)
                    Text(submissionErrorBanner)
                        .linkpointFont(.footnote, weight: .semibold)
                        .foregroundStyle(errorTokens.containerForeground.color)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .linkpointPadding(.horizontal, .relaxed)
                .linkpointPadding(.vertical, .regular)
                .background(errorTokens.containerBackground.color)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(BuyLandCovenantPurchaseErrorPolicy.submissionErrorAccessibilityIdentifier)
                .linkpointPoliteStatus(submissionErrorBanner)
            }

            Divider()

            Button {
                submitPurchase()
            } label: {
                let priceLabel = ActiveLocaleAmountPolicy
                    .signedLinden(salePrice, locale: locale)
                let buttonLabel = isBusy
                    ? "Submitting Purchase\u{2026}"
                    : (buyForGroup ? "Buy for Group (\(priceLabel))" : "Buy Land (\(priceLabel))")
                Text(buttonLabel)
                    .linkpointFont(.headline)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: CGFloat(BuyLandCovenantPurchaseErrorPolicy.retryMinHeightPt)
                    )
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canSubmitPurchase)
            .linkpointPadding(.horizontal, .relaxed)
            .linkpointPadding(.vertical, .regular)
            .accessibilityIdentifier("buy_land_confirm_button")
        }
        .background(
            theme.translucentSurfaceStyle(.regularMaterial, reduceTransparency: reduceTransparency)
        )
    }

    private func startCovenantRequest(isRetry: Bool) {
        cancelCovenantTasks()
        if isRetry {
            covenantAccepted = false
        }
        covenantGeneration += 1
        let generation = covenantGeneration
        covenantLoadState = BuyLandCovenantPurchaseErrorPolicy.beginRequest(generation: generation)

        covenantTimeoutTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(BuyLandCovenantPurchaseErrorPolicy.covenantReplyTimeoutMs))
            guard !Task.isCancelled else { return }
            covenantLoadState = BuyLandCovenantPurchaseErrorPolicy.timeoutElapsed(
                current: covenantLoadState,
                generation: generation,
                covenantReplyArrived: false
            )
        }

        covenantLoadTask = Task { @MainActor in
            let outcome = await teleportStore.requestEstateCovenant(parcelLocalId: parcel.localId)
            guard !Task.isCancelled, generation == covenantGeneration else { return }
            covenantTimeoutTask?.cancel()
            covenantTimeoutTask = nil

            switch outcome {
            case .loaded(let reply):
                covenantReply = reply
                let requiresAcceptance = reply.requiresAcceptance || parcel.requiresCovenantAcceptance
                covenantLoadState = BuyLandCovenantPurchaseErrorPolicy.replyArrived(
                    requiresAcceptance: requiresAcceptance
                )
            case .unsupported(let message):
                if parcel.hasCovenantMetadata {
                    covenantReply = ParcelCovenantReply(
                        covenantId: parcel.covenantId,
                        covenantText: parcel.covenantText ?? "",
                        estateName: parcel.estateName ?? ""
                    )
                    covenantLoadState = BuyLandCovenantPurchaseErrorPolicy.replyArrived(
                        requiresAcceptance: parcel.requiresCovenantAcceptance
                    )
                } else {
                    covenantLoadState = BuyLandCovenantPurchaseErrorPolicy.requestThrew(detail: message)
                }
            case .failed(let message):
                covenantLoadState = BuyLandCovenantPurchaseErrorPolicy.requestThrew(detail: message)
            }
        }
    }

    private func cancelCovenantTasks() {
        covenantTimeoutTask?.cancel()
        covenantTimeoutTask = nil
        covenantLoadTask?.cancel()
        covenantLoadTask = nil
    }

    private func applyClearingEdit(_ edit: BuyLandCovenantPurchaseErrorPolicy.ClearingEdit) {
        if BuyLandCovenantPurchaseErrorPolicy.clearsBanner(edit) {
            submissionErrorBanner = nil
        }
    }

    private func reloadSpendGuardrailConfig() {
        spendGuardrailConfig = LindenSpendGuardrailStore.load(
            gridKey: commerceInventoryStore.activeGridKey ?? lifecycleStore.lastGridKey,
            name: lifecycleStore.signedInDisplayName
        )
        spendGuardrailAcknowledged = false
    }

    private func submitPurchase() {
        guard canSubmitPurchase else { return }
        let request = spendGateRequest
        applyClearingEdit(.submissionSent)

        Task { @MainActor in
            let outcome = await spendGate.authorize(request)
            switch outcome {
            case .authorized:
                transmitParcelPurchase()
            case .blocked(let message), .cancelled(let message), .failed(let message):
                submissionErrorBanner = message
            case .stale, .busy:
                return
            }
        }
    }

    private func transmitParcelPurchase() {
        submitting = true

        let submissionResult: BuyLandCovenantPurchaseErrorPolicy.SubmissionResult
        if !teleportStore.isSessionConnected {
            submissionResult = .disconnected
        } else {
            let request = ParcelBuyRequest(
                parcelLocalId: parcel.localId,
                forGroup: buyForGroup,
                groupId: buyForGroup ? selectedGroupId : nil,
                removeContribution: removeContribution,
                parcelArea: parcel.area ?? 0,
                parcelPrice: salePrice
            )
            let outcome = teleportStore.buyParcel(request, groups: adminGroups)
            switch outcome {
            case .sent:
                submissionResult = .sent
            case .notAuthorized:
                submissionResult = .rejected(reasonSummary: ParcelAdminGatingPolicy.notAuthorizedMessage)
            case .unsupported(let message), .failed(let message):
                submissionResult = .rejected(reasonSummary: message)
            }
        }

        submitting = false
        let decision = BuyLandCovenantPurchaseErrorPolicy.decide(result: submissionResult)
        if let bannerKey = decision.bannerMessageKey {
            let rendered = localizedPolicyMessage(key: bannerKey, detail: decision.detail)
            submissionErrorBanner = rendered
            if decision.forwardsToStatus {
                onStatus(rendered)
            }
        } else {
            commerceInventoryStore.recordExternalOutgoingSpend(
                amount: salePrice,
                targetId: buyForGroup ? selectedGroupId : nil,
                targetName: parcel.displayName,
                isResident: false
            )
            submissionErrorBanner = nil
            if decision.forwardsToStatus {
                onStatus(localizedPolicyMessage(
                    key: BuyLandCovenantPurchaseErrorPolicy.sentMessageKey,
                    detail: nil
                ))
            }
            cancelCovenantTasks()
            dismiss()
        }
    }

    private func launchBuyLinden(_ offer: BuyLindenOffer) {
        switch BuyLindenShortfallPolicy.launchDecision(
            offer: offer,
            browserTripOutstanding: browserTripOutstanding
        ) {
        case .open(let url):
            browserTripOutstanding = true
            openURL(url)
        case .ignoreDuplicateTap, .noOffer:
            break
        }
    }

    private func localizedPolicyMessage(key: String, detail: String?) -> String {
        let resolvedDetail: String?
        if let detail {
            if detail == BuyLandCovenantPurchaseErrorPolicy.disconnectedMessageKey {
                resolvedDetail = fallbackString(for: detail)
            } else {
                resolvedDetail = detail
            }
        } else {
            resolvedDetail = nil
        }

        let base = fallbackString(for: key)
        if let resolvedDetail, !resolvedDetail.isEmpty {
            return "\(base) \(resolvedDetail)"
        }
        return base
    }

    private func fallbackString(for key: String) -> String {
        let localized = AppLocalization.string(key, locale: locale)
        if localized != key {
            return localized
        }
        switch key {
        case BuyLandCovenantPurchaseErrorPolicy.timeoutMessageKey:
            return "Estate covenant request timed out. Tap Retry to try again."
        case BuyLandCovenantPurchaseErrorPolicy.requestFailedMessageKey:
            return "Unable to load estate covenant."
        case BuyLandCovenantPurchaseErrorPolicy.disconnectedMessageKey:
            return "Not connected to the grid."
        case BuyLandCovenantPurchaseErrorPolicy.rejectedMessageKey:
            return "Land purchase could not be completed."
        case BuyLandCovenantPurchaseErrorPolicy.sentMessageKey:
            return "Land purchase request sent to the simulator."
        default:
            return key
        }
    }
}

/// Confirmation sheet for buying a temporary parcel access pass (`ParcelBuyPass` Low 206),
/// mirroring `BuyLandSheetView` balance/shortfall, LindeX quote preview, and spend-gate checks.
private struct BuyParcelPassSheetView: View {
    let parcel: ParcelSnapshot
    let onStatus: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore

    @State private var submissionErrorBanner: String?
    @State private var submitting = false
    @State private var browserTripOutstanding = false
    @State private var lindeXQuoteState: LindeXQuoteState = .idle
    @State private var spendGuardrailConfig = LindenSpendGuardrailConfig()
    @State private var spendGuardrailAcknowledged = false
    @State private var showingSpendGuardrails = false
    @State private var spendGate = LindenSpendGateCoordinator()

    private var passPrice: Int {
        max(0, parcel.passPrice ?? 0)
    }

    private var lindenBalance: Int? {
        commerceInventoryStore.lindenBalance
    }

    private var shortfallAmount: Int? {
        BuyLindenShortfallPolicy.shortfall(price: passPrice, balance: lindenBalance)
    }

    private var isUnaffordable: Bool {
        shortfallAmount != nil
    }

    private var buyLindenOffer: BuyLindenOffer? {
        BuyLindenShortfallPolicy.buyLandOffer(
            price: passPrice,
            balance: lindenBalance,
            rawBuyCurrencyURL: commerceInventoryStore.buyCurrencyUrl?.absoluteString
        )
    }

    private var isBusy: Bool {
        submitting || spendGate.isAuthorizing
    }

    private var spendGateRequest: LindenSpendGateRequest {
        LindenSpendGateRequest(
            amountLinden: passPrice,
            currentBalance: lindenBalance,
            targetId: nil,
            targetName: parcel.displayName,
            ledger: commerceInventoryStore.spendGuardrailLedger,
            config: spendGuardrailConfig,
            acknowledged: spendGuardrailAcknowledged,
            requireKnownBalance: true,
            biometricReason: LindenSpendGateCoordinator.biometricPromptReason(
                amountLinden: passPrice,
                actionLabel: "parcel pass purchase"
            )
        )
    }

    private var spendGateEvaluation: LindenSpendGateEvaluation {
        spendGate.evaluate(spendGateRequest)
    }

    private var spendGuardrailGate: SpendGuardrailSheetGate {
        spendGateEvaluation.guardrailGate
    }

    private var canSubmitPassPurchase: Bool {
        !isBusy
            && parcel.canBuyPass
            && teleportStore.isSessionConnected
            && teleportStore.parcelCapabilities.buyParcelPass
            && !isUnaffordable
            && lindenBalance != nil
            && spendGateEvaluation.canSubmit
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Text(LandCommerceCopy.parcelLabel)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(parcel.displayName)
                        .multilineTextAlignment(.trailing)
                }
                .frame(minHeight: 44)

                HStack {
                    Text(LandCommerceCopy.passPriceLabel)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(ActiveLocaleAmountPolicy.signedLinden(passPrice, locale: locale))
                        .linkpointFont(.headline)
                        .foregroundStyle(isUnaffordable ? theme.scheme.error.color : Color.accentColor)
                }
                .frame(minHeight: 44)

                if let duration = parcel.formattedPassDuration {
                    HStack {
                        Text(LandCommerceCopy.passDurationLabel)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(duration)
                    }
                    .frame(minHeight: 44)
                }

                HStack {
                    Text(LandCommerceCopy.balanceLabel)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(lindenBalance.map { ActiveLocaleAmountPolicy.signedLinden($0, locale: locale) } ?? "\u{2014}")
                        .foregroundStyle(isUnaffordable ? theme.scheme.error.color : Color.primary)
                }
                .frame(minHeight: 44)
            } header: {
                Text(LandCommerceCopy.accessPassSummaryHeader)
                    .accessibilityAddTraits(.isHeader)
            }

            if let shortfallAmount {
                Section {
                    VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                        HStack(alignment: .top, spacing: theme.spacing(.cozy)) {
                            Image(systemName: LinkpointIcons.Status.badgeAlert.systemName)
                                .foregroundStyle(theme.statusChromeColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                                .accessibilityHidden(true)
                            Text(LandCommerceCopy.shortfallMessage(shortfallAmount, locale: locale))
                                .linkpointFont(.subheadline)
                                .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("buy_pass_shortfall_notice")

                        if let offer = buyLindenOffer {
                            LindeXQuoteInlineView(
                                state: lindeXQuoteState,
                                accessibilityIdentifier: "buy_pass_lindex_quote"
                            )
                            BuyLindenShortfallButton(
                                offer: offer,
                                isDisabled: browserTripOutstanding
                            ) {
                                launchBuyLinden(offer)
                            }
                        }
                    }
                    .linkpointPadding(.vertical, .micro)
                }
            }

            if spendGuardrailGate.showsCard {
                Section {
                    SpendGuardrailBannerCard(
                        gate: spendGuardrailGate,
                        acknowledged: $spendGuardrailAcknowledged,
                        onOpenSettings: { showingSpendGuardrails = true }
                    )
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            bottomActionArea
        }
        .onAppear {
            reloadSpendGuardrailConfig()
            commerceInventoryStore.refreshLindenBalance()
        }
        .onDisappear {
            spendGate.invalidate()
        }
        .sheet(
            isPresented: $showingSpendGuardrails,
            onDismiss: { reloadSpendGuardrailConfig() },
            content: {
                LindenSpendGuardrailsSettingsView()
            }
        )
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active, browserTripOutstanding {
                browserTripOutstanding = false
                if BuyLindenShortfallPolicy.returnPlan.refreshBalance {
                    commerceInventoryStore.refreshLindenBalance()
                }
            }
        }
        .task(id: shortfallAmount) {
            guard let needed = shortfallAmount,
                  LindeXQuoteService.supportsGrid(commerceInventoryStore.activeGridKey) else {
                lindeXQuoteState = .idle
                return
            }
            lindeXQuoteState = .loading(lindenAmount: needed)
            lindeXQuoteState = await commerceInventoryStore.fetchLindeXQuote(amount: needed)
        }
        .linkpointSheetChrome(
            verbatimTitle: "Buy Parcel Pass",
            showsDismissButton: false
        )
        .linkpointCommerceConfirmation(
            canDismiss: !isBusy,
            submitting: isBusy,
            onDismissBlocked: {
                submissionErrorBanner = spendGate.isAuthorizing
                    ? LindenSpendGateCoordinator.biometricPromptReason(
                        amountLinden: passPrice,
                        actionLabel: "parcel pass purchase"
                    )
                    : "Submitting Pass Purchase\u{2026}"
            }
        )
        .accessibilityIdentifier("buy_pass_sheet")
    }

    private var bottomActionArea: some View {
        VStack(spacing: theme.spacing(.none)) {
            if let submissionErrorBanner {
                let errorTokens = theme.statusTokens(
                    for: .error,
                    colourblindPreset: colourblindPreset,
                    highContrast: highContrast,
                    containerAlpha: 0.12
                )
                HStack(alignment: .top, spacing: theme.spacing(.cozy)) {
                    Image(systemName: LinkpointIcons.Status.warning.systemName)
                        .foregroundStyle(errorTokens.containerForeground.color)
                        .accessibilityHidden(true)
                    Text(submissionErrorBanner)
                        .linkpointFont(.footnote, weight: .semibold)
                        .foregroundStyle(errorTokens.containerForeground.color)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .linkpointPadding(.horizontal, .relaxed)
                .linkpointPadding(.vertical, .regular)
                .background(errorTokens.containerBackground.color)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("buy_pass_error_banner")
                .linkpointPoliteStatus(submissionErrorBanner)
            }

            Divider()

            Button {
                submitPassPurchase()
            } label: {
                let priceLabel = ActiveLocaleAmountPolicy.signedLinden(passPrice, locale: locale)
                let buttonLabel = isBusy
                    ? "Submitting Pass Purchase\u{2026}"
                    : "Buy Pass (\(priceLabel))"
                Text(buttonLabel)
                    .linkpointFont(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canSubmitPassPurchase)
            .linkpointPadding(.horizontal, .relaxed)
            .linkpointPadding(.vertical, .regular)
            .accessibilityIdentifier("buy_pass_confirm_button")
        }
        .background(
            theme.translucentSurfaceStyle(.regularMaterial, reduceTransparency: reduceTransparency)
        )
    }

    private func reloadSpendGuardrailConfig() {
        spendGuardrailConfig = LindenSpendGuardrailStore.load(
            gridKey: commerceInventoryStore.activeGridKey ?? lifecycleStore.lastGridKey,
            name: lifecycleStore.signedInDisplayName
        )
        spendGuardrailAcknowledged = false
    }

    private func submitPassPurchase() {
        guard canSubmitPassPurchase else { return }
        let request = spendGateRequest
        submissionErrorBanner = nil

        Task { @MainActor in
            let outcome = await spendGate.authorize(request)
            switch outcome {
            case .authorized:
                transmitPassPurchase()
            case .blocked(let message), .cancelled(let message), .failed(let message):
                submissionErrorBanner = message
            case .stale, .busy:
                return
            }
        }
    }

    private func transmitPassPurchase() {
        submitting = true
        defer { submitting = false }

        guard teleportStore.isSessionConnected else {
            let message = "Not connected to the grid."
            submissionErrorBanner = message
            onStatus(message)
            return
        }

        let request = ParcelBuyPassRequest(
            parcelLocalId: parcel.localId,
            passPrice: passPrice,
            passHours: parcel.passHours ?? 0
        )
        let outcome = teleportStore.buyParcelPass(request)
        switch outcome {
        case .sent:
            commerceInventoryStore.recordExternalOutgoingSpend(
                amount: passPrice,
                targetId: nil,
                targetName: parcel.displayName,
                isResident: false
            )
            commerceInventoryStore.refreshLindenBalance()
            submissionErrorBanner = nil
            onStatus("Parcel pass purchase request sent to the simulator.")
            dismiss()
        case .notAuthorized:
            let message = ParcelAdminGatingPolicy.notAuthorizedMessage
            submissionErrorBanner = message
            onStatus(message)
        case .unsupported(let message), .failed(let message):
            submissionErrorBanner = message
            onStatus(message)
        }
    }

    private func launchBuyLinden(_ offer: BuyLindenOffer) {
        switch BuyLindenShortfallPolicy.launchDecision(
            offer: offer,
            browserTripOutstanding: browserTripOutstanding
        ) {
        case .open(let url):
            browserTripOutstanding = true
            openURL(url)
        case .ignoreDuplicateTap, .noOffer:
            break
        }
    }
}

/// Sheet for deeding an owned parcel to an eligible group with optional tier
/// contribution and irreversible confirmation via `ConfirmDestructiveUndoPolicy`.
private struct DeedParcelSheetView: View {
    let parcel: ParcelSnapshot
    let eligibleGroups: [GroupMembership]
    let adminGroups: [ParcelAdminGroup]
    let onCompleted: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    @State private var selectedGroupId: UUID?
    @State private var contributeWithDeed: Bool
    @State private var showingConfirmDialog = false
    @State private var errorMessage: String?

    init(
        parcel: ParcelSnapshot,
        eligibleGroups: [GroupMembership],
        adminGroups: [ParcelAdminGroup],
        onCompleted: @escaping (String) -> Void
    ) {
        self.parcel = parcel
        self.eligibleGroups = eligibleGroups
        self.adminGroups = adminGroups
        self.onCompleted = onCompleted
        let initialGroup = eligibleGroups.first(where: { $0.id == parcel.groupId })?.id ?? eligibleGroups.first?.id
        _selectedGroupId = State(initialValue: initialGroup)
        _contributeWithDeed = State(initialValue: parcel.defaultContributeWithDeed)
    }

    private var selectedGroupName: String {
        eligibleGroups.first(where: { $0.id == selectedGroupId })?.name ?? ""
    }

    private var confirmSpec: ConfirmDestructiveSpec {
        ConfirmDestructiveUndoPolicy.spec(
            for: .deedParcelToGroup,
            name: parcel.displayName,
            secondary: selectedGroupName
        )
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Text(LandCommerceCopy.parcelLabel)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(parcel.displayName)
                }
                .frame(minHeight: 44)

                if let area = parcel.area {
                    HStack {
                        Text(LandCommerceCopy.areaLabel)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(LandCommerceCopy.areaValue(area, locale: locale))
                    }
                    .frame(minHeight: 44)
                }
            } header: {
                Text(LandCommerceCopy.deedSummaryHeader)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Picker(LandCommerceCopy.targetGroupLabel, selection: $selectedGroupId) {
                    ForEach(eligibleGroups) { group in
                        Text(group.name).tag(Optional(group.id))
                    }
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("deed_parcel_group_picker")

                AccessibleSwitchRow(
                    title: LandCommerceCopy.deedContributeToggle,
                    isOn: $contributeWithDeed,
                    accessibilityIdentifier: "deed_parcel_contribute_toggle"
                )
            } header: {
                Text(LandCommerceCopy.deedOptionsHeader)
                    .accessibilityAddTraits(.isHeader)
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                        .linkpointPoliteStatus(errorMessage)
                }
            }

            Section {
                Button(role: .destructive) {
                    showingConfirmDialog = true
                } label: {
                    Text(LandCommerceCopy.deedToGroupTitle)
                        .linkpointFont(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedGroupId == nil || !teleportStore.parcelCapabilities.deedParcel)
                .accessibilityIdentifier("deed_parcel_submit_button")
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .frame(minHeight: 44)
            }
        }
        .confirmationDialog(
            confirmSpec.title,
            isPresented: $showingConfirmDialog,
            titleVisibility: .visible
        ) {
            Button(confirmSpec.confirmLabel, role: .destructive) {
                submitDeed()
            }
            .accessibilityIdentifier(confirmSpec.confirmAccessibilityId)
            Button(L10n.Common.cancel.key, role: .cancel) {}
                .accessibilityIdentifier(confirmSpec.dismissAccessibilityId)
        } message: {
            Text(confirmSpec.message)
        }
        .linkpointSheetChrome(
            verbatimTitle: LandCommerceCopy.deedToGroupTitle,
            showsDismissButton: false
        )
        .accessibilityIdentifier("deed_parcel_sheet")
    }

    private func submitDeed() {
        guard let selectedGroupId else { return }
        let request = ParcelDeedRequest(
            parcelLocalId: parcel.localId,
            groupId: selectedGroupId,
            contributeWithDeed: contributeWithDeed
        )
        let outcome = teleportStore.deedParcel(
            request,
            selfId: lifecycleStore.selfId,
            groups: adminGroups
        )
        switch outcome {
        case .sent:
            onCompleted(teleportStore.parcelAdminStatusMessage ?? "Requested deed to group.")
            dismiss()
        case .notAuthorized:
            errorMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
        case .unsupported(let message), .failed(let message):
            errorMessage = message
        }
    }
}

/// Interactive 2D 4-meter grid selector sheet for `ParcelDivide` and `ParcelJoin`
/// backed by `MinimapParcelOverlay` property lines, drag-to-select gestures,
/// accessible 4-meter edge steppers, and `ConfirmDestructiveUndoPolicy`.
private struct ParcelGridSelectorSheetView: View {
    let parcel: ParcelSnapshot
    let mode: ParcelGridMutationMode
    let adminGroups: [ParcelAdminGroup]
    let onCompleted: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    @State private var selection: ParcelGridSelection
    @State private var dragStartMetres: (x: Double, y: Double)?
    @State private var showingConfirmDialog = false
    @State private var errorMessage: String?

    init(
        parcel: ParcelSnapshot,
        mode: ParcelGridMutationMode,
        adminGroups: [ParcelAdminGroup],
        onCompleted: @escaping (String) -> Void
    ) {
        self.parcel = parcel
        self.mode = mode
        self.adminGroups = adminGroups
        self.onCompleted = onCompleted
        _selection = State(initialValue: ParcelGridSelection(west: 0, south: 0, east: 16, north: 16))
    }

    private var activeOverlay: MinimapParcelOverlay? {
        guard let overlay = teleportStore.minimapSnapshot?.parcelOverlay,
              overlay.isValid
        else {
            return nil
        }
        return overlay
    }

    private var sheetTitle: String {
        switch mode {
        case .divide:
            return L10n.Parcel.subdivideLand.localized(in: locale)
        case .join:
            return L10n.Parcel.joinLand.localized(in: locale)
        }
    }

    private var confirmSpec: ConfirmDestructiveSpec {
        ConfirmDestructiveUndoPolicy.spec(
            for: mode == .divide ? .divideParcel : .joinParcel,
            name: parcel.displayName,
            secondary: selection.boundsSummary
        )
    }

    private var canConfirmSelection: Bool {
        activeOverlay != nil && selection.isValid(for: mode)
    }

    var body: some View {
        List {
            Section {
                if let overlay = activeOverlay {
                    parcelMapCanvas(overlay: overlay)
                    Text(L10n.Parcel.gridSelectorDragHint.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: theme.spacing(.regular)) {
                        ProgressView()
                        Text(L10n.Parcel.gridSelectorWaitingOverlay.key)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityIdentifier("parcel_grid_waiting_overlay")
                }
            } header: {
                Text(L10n.Parcel.gridSelectorMapHeader.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                HStack {
                    Text(L10n.Parcel.gridSelectorAreaLabel.key)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(LandCommerceCopy.areaValue(selection.areaSquareMetres, locale: locale))
                        .linkpointFont(.body)
                        .monospacedDigit()
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("parcel_grid_area_value")

                edgeStepperRow(
                    edge: .west,
                    labelKey: L10n.Parcel.gridSelectorWestLabel,
                    value: selection.west
                )
                edgeStepperRow(
                    edge: .south,
                    labelKey: L10n.Parcel.gridSelectorSouthLabel,
                    value: selection.south
                )
                edgeStepperRow(
                    edge: .east,
                    labelKey: L10n.Parcel.gridSelectorEastLabel,
                    value: selection.east
                )
                edgeStepperRow(
                    edge: .north,
                    labelKey: L10n.Parcel.gridSelectorNorthLabel,
                    value: selection.north
                )
            } header: {
                Text(L10n.Parcel.gridSelectorBoundsHeader.key)
                    .accessibilityAddTraits(.isHeader)
            }

            if !selection.isValid(for: mode) {
                Section {
                    let messageKey = mode == .divide
                        ? L10n.Parcel.gridSelectorInvalidDivide
                        : L10n.Parcel.gridSelectorInvalidJoin
                    Text(messageKey.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(
                            theme.statusColor(
                                .warning,
                                colourblindPreset: colourblindPreset,
                                highContrast: highContrast
                            )
                        )
                        .accessibilityIdentifier("parcel_grid_validation_warning")
                }
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(
                            theme.statusColor(
                                .error,
                                colourblindPreset: colourblindPreset,
                                highContrast: highContrast
                            )
                        )
                        .linkpointPoliteStatus(errorMessage)
                }
            }

            Section {
                Button(role: .destructive) {
                    showingConfirmDialog = true
                } label: {
                    Text(sheetTitle)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canConfirmSelection)
                .accessibilityIdentifier("parcel_grid_submit_button")
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .onAppear {
            if let pos = teleportStore.minimapSnapshot?.selfPosition {
                selection = ParcelGridSelection.defaultSelection(near: (x: pos.x, y: pos.y))
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .frame(minHeight: 44)
            }
        }
        .confirmationDialog(
            confirmSpec.title,
            isPresented: $showingConfirmDialog,
            titleVisibility: .visible
        ) {
            Button(confirmSpec.confirmLabel, role: .destructive) {
                submitGridMutation()
            }
            .accessibilityIdentifier(confirmSpec.confirmAccessibilityId)
            Button(L10n.Common.cancel.key, role: .cancel) {}
                .accessibilityIdentifier(confirmSpec.dismissAccessibilityId)
        } message: {
            Text(confirmSpec.message)
        }
        .linkpointSheetChrome(
            verbatimTitle: sheetTitle,
            showsDismissButton: false
        )
        .accessibilityIdentifier("parcel_grid_selector_sheet")
    }

    @ViewBuilder
    private func parcelMapCanvas(overlay: MinimapParcelOverlay) -> some View {
        let geometry = MinimapParcelOverlayGeometry.build(from: overlay)
        let mapPalette = theme.mapCartographicPalette
        let borderInk = mapPalette.overlayInk.color.opacity(0.88)
        let gridInk = theme.scheme.outlineVariant.color.opacity(0.45)
        let selectionStroke = theme.scheme.primary.color
        let selectionFill = theme.scheme.primary.color.opacity(0.28)
        let selfDotColor = theme.extra.ok.color
        let selfPosition = teleportStore.minimapSnapshot?.selfPosition

        GeometryReader { proxy in
            let side = max(1, min(proxy.size.width, proxy.size.height))
            let pxPerMetre = side / Double(ParcelGridSelection.regionMaxMetres)

            Canvas { context, _ in
                let step16 = 16.0
                var gridPath = Path()
                var coord = step16
                while coord < Double(ParcelGridSelection.regionMaxMetres) {
                    let offset = coord * pxPerMetre
                    gridPath.move(to: CGPoint(x: offset, y: 0))
                    gridPath.addLine(to: CGPoint(x: offset, y: side))
                    gridPath.move(to: CGPoint(x: 0, y: offset))
                    gridPath.addLine(to: CGPoint(x: side, y: offset))
                    coord += step16
                }
                context.stroke(gridPath, with: .color(gridInk), lineWidth: 0.5)

                var bordersPath = Path()
                for line in geometry.propertyLines {
                    let start = CGPoint(
                        x: line.startX * pxPerMetre,
                        y: (Double(ParcelGridSelection.regionMaxMetres) - line.startY) * pxPerMetre
                    )
                    let end = CGPoint(
                        x: line.endX * pxPerMetre,
                        y: (Double(ParcelGridSelection.regionMaxMetres) - line.endY) * pxPerMetre
                    )
                    bordersPath.move(to: start)
                    bordersPath.addLine(to: end)
                }
                context.stroke(bordersPath, with: .color(borderInk), lineWidth: 1.5)

                if selection.areaSquareMetres > 0 {
                    let rect = CGRect(
                        x: Double(selection.west) * pxPerMetre,
                        y: Double(ParcelGridSelection.regionMaxMetres - selection.north) * pxPerMetre,
                        width: Double(selection.widthMetres) * pxPerMetre,
                        height: Double(selection.heightMetres) * pxPerMetre
                    )
                    context.fill(Path(rect), with: .color(selectionFill))
                    context.stroke(Path(rect), with: .color(selectionStroke), lineWidth: 2.0)
                }

                if let selfPos = selfPosition {
                    let dotCenter = CGPoint(
                        x: selfPos.x * pxPerMetre,
                        y: (Double(ParcelGridSelection.regionMaxMetres) - selfPos.y) * pxPerMetre
                    )
                    let dotRect = CGRect(x: dotCenter.x - 4, y: dotCenter.y - 4, width: 8, height: 8)
                    context.fill(Path(ellipseIn: dotRect), with: .color(selfDotColor))
                }
            }
            .frame(width: side, height: side)
            .background(theme.scheme.surfaceContainerLow.color)
            .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
            .overlay(
                RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                    .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let start = dragStartMetres ?? canvasPointToMetres(value.startLocation, side: side)
                        dragStartMetres = start
                        let current = canvasPointToMetres(value.location, side: side)
                        selection = ParcelGridSelection.fromDrag(
                            startX: start.x,
                            startY: start.y,
                            endX: current.x,
                            endY: current.y
                        )
                    }
                    .onEnded { _ in
                        dragStartMetres = nil
                    }
            )
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxHeight: 280)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Parcel.gridSelectorMapAccessibilityLabel.localized(in: locale))
        .accessibilityValue(selection.boundsSummary)
        .accessibilityIdentifier("parcel_grid_map_canvas")
    }

    private func canvasPointToMetres(_ point: CGPoint, side: Double) -> (x: Double, y: Double) {
        let clampedX = min(max(Double(point.x), 0), side)
        let clampedY = min(max(Double(point.y), 0), side)
        let metresX = (clampedX / side) * Double(ParcelGridSelection.regionMaxMetres)
        let metresY = (1.0 - (clampedY / side)) * Double(ParcelGridSelection.regionMaxMetres)
        return (x: metresX, y: metresY)
    }

    @ViewBuilder
    private func edgeStepperRow(
        edge: ParcelGridSelection.Edge,
        labelKey: L10nKey,
        value: Int
    ) -> some View {
        let edgeName = labelKey.localized(in: locale)
        HStack(spacing: theme.spacing(.regular)) {
            Text(labelKey.key)
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(value) m")
                .monospacedDigit()
                .frame(minWidth: 52, alignment: .trailing)
                .accessibilityIdentifier("parcel_grid_value_\(edge.rawValue)")
            Button {
                selection = selection.adjusted(edge: edge, deltaMetres: -ParcelGridSelection.gridStepMetres)
            } label: {
                Image(systemName: LinkpointIcons.Action.decrease.systemName)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("\(edgeName): \(L10n.Parcel.gridSelectorDecreaseEdge.localized(in: locale))")
            .accessibilityIdentifier("parcel_grid_step_\(edge.rawValue)_minus")

            Button {
                selection = selection.adjusted(edge: edge, deltaMetres: ParcelGridSelection.gridStepMetres)
            } label: {
                Image(systemName: LinkpointIcons.Action.add.systemName)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("\(edgeName): \(L10n.Parcel.gridSelectorIncreaseEdge.localized(in: locale))")
            .accessibilityIdentifier("parcel_grid_step_\(edge.rawValue)_plus")
        }
        .frame(minHeight: 44)
    }

    private func submitGridMutation() {
        let outcome: ParcelAdminGatewayOutcome
        switch mode {
        case .divide:
            outcome = teleportStore.divideParcel(
                selection,
                selfId: lifecycleStore.selfId,
                groups: adminGroups
            )
        case .join:
            outcome = teleportStore.joinParcel(
                selection,
                selfId: lifecycleStore.selfId,
                groups: adminGroups
            )
        }
        switch outcome {
        case .sent:
            onCompleted(teleportStore.parcelAdminStatusMessage ?? sheetTitle)
            dismiss()
        case .notAuthorized:
            errorMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
        case .unsupported(let message), .failed(let message):
            errorMessage = message
        }
    }
}

#if canImport(SafariServices) && canImport(UIKit)
    private struct SafariMediaSheetView: UIViewControllerRepresentable {
        let url: URL

        func makeUIViewController(context: Context) -> SFSafariViewController {
            let config = SFSafariViewController.Configuration()
            config.entersReaderIfAvailable = false
            let controller = SFSafariViewController(url: url, configuration: config)
            controller.dismissButtonStyle = .close
            return controller
        }

        func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
    }
#endif

private enum PendingParcelInfoMediaLaunch {
    case directVideo(ParcelVideoTarget)
    case webPage(ObjectMediaSnapshot)
    case safari(url: URL)
}
