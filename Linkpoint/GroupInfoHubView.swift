// GroupInfoHubView.swift — Unified Group Info hub with General, Members,
// Roles, and Ban List tabs (matching Firestorm LLPanelGroup /
// LLPanelGroupRoles), plus batch invitation and single-resident group
// invite pickers.

import SwiftUI

enum GroupInfoHubTab: String, CaseIterable, Identifiable {
    case general
    case members
    case roles
    case banList
    case landAndMoney

    var id: String { rawValue }

    var labelKey: L10nKey {
        switch self {
        case .general: return L10n.Shell.Groups.tabGeneral
        case .members: return L10n.Shell.Groups.tabMembers
        case .roles: return L10n.Shell.Groups.tabRoles
        case .banList: return L10n.Shell.Groups.tabBanList
        case .landAndMoney: return L10n.Shell.Groups.tabLandAndMoney
        }
    }
}

struct GroupInfoHubSheet: View {
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(NavigationCoordinator.self) private var navigationCoordinator
    @Environment(ShellCommandRouter.self) private var shellCommandRouter

    let groupId: UUID
    let groupName: String
    var hideResidentNames: Bool = false
    var initialProfile: GridSearchGroupResult?
    var isLoadingExternalProfile: Bool = false
    var externalProfileError: String?
    var onRetryExternalProfile: (() -> Void)?
    var onDismissOverride: (() -> Void)?

    @State private var selectedTab: GroupInfoHubTab = .general
    @State private var memberSearchQuery = ""
    @State private var visibleMemberCount = GroupRosterFilter.defaultPageSize
    @State private var selectedMember: GroupMemberRow?
    @State private var showingBatchInvite = false
    @State private var editingRoleDraft: GroupRoleDraft?
    @State private var showingAddBan = false
    @State private var isEditingSettings = false
    @State private var charterDraft = ""
    @State private var openEnrollmentDraft = false
    @State private var membershipFeeText = "0"
    @State private var pendingDestructiveAction: PendingDestructiveAction?
    @State private var localStatus: (message: String, isError: Bool)?
    @State private var contributionDraft = "0"
    @State private var contributionValidationError: String?
    @State private var selectedAccountingTab: GroupAccountSubTab = .planning
    @State private var accountingInterval = 0

    private var membership: GroupMembership? {
        socialChatStore.membership(for: groupId)
    }

    private var isMember: Bool {
        membership != nil
    }

    private var isConnected: Bool {
        socialChatStore.hasActiveSession
    }

    private var isActiveTag: Bool {
        socialChatStore.activeGroupId == groupId
    }

    private var profile: GridSearchGroupResult? {
        socialChatStore.groupProfilesByGroup[groupId] ?? initialProfile
    }

    private var resolvedTitle: String {
        if let profileName = profile?.name, !profileName.isEmpty {
            return profileName
        }
        if let memberName = membership?.name, !memberName.isEmpty {
            return memberName
        }
        if !groupName.isEmpty {
            return groupName
        }
        return groupId.uuidString
    }

    private var members: [GroupMemberRow] {
        socialChatStore.groupMembersByGroup[groupId] ?? []
    }

    private var roles: [GroupRoleRow] {
        socialChatStore.groupRolesByGroup[groupId] ?? []
    }

    private var titles: [GroupTitleChoiceRow] {
        socialChatStore.groupTitlesByGroup[groupId] ?? []
    }

    private var bans: [GroupBanRow] {
        socialChatStore.groupBansByGroup[groupId] ?? []
    }

    private var ownedParcels: [GroupOwnedParcelRow] {
        socialChatStore.groupOwnedParcelsByGroup[groupId] ?? []
    }

    private var landQuota: GroupLandQuotaSummary {
        socialChatStore.groupLandQuotaSummary(for: groupId)
    }

    private var accountSummary: GroupAccountSummarySnapshot? {
        socialChatStore.groupAccountSummaryByGroup[groupId]
    }

    private var accountDetails: GroupAccountDetailsSnapshot? {
        socialChatStore.groupAccountDetailsByGroup[groupId]
    }

    private var accountTransactions: GroupAccountTransactionsSnapshot? {
        socialChatStore.groupAccountTransactionsByGroup[groupId]
    }

    private var statusBanner: GroupNoticeStatusFeedback? {
        if let localStatus {
            return GroupNoticeStatusFeedback(message: localStatus.message, isError: localStatus.isError)
        }
        return socialChatStore.groupAdminStatusByGroup[groupId]
    }

    private var hasAnyAdminPower: Bool {
        guard let membership else { return false }
        return membership.canEditGroupIdentity
            || membership.canInviteMembers
            || membership.canEjectMembers
            || membership.canBanMembers
            || membership.canManageRoles
            || membership.canModifyMemberRoles
    }

    private func displayName(for member: GroupMemberRow) -> String {
        hideResidentNames ? "Resident" : member.displayName
    }

    private func displayFounderName(_ rawName: String) -> String {
        hideResidentNames ? "Resident" : rawName
    }

    var body: some View {
        VStack(spacing: theme.spacing(.none)) {
            if isMember {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: theme.spacing(.cozy)) {
                        ForEach(GroupInfoHubTab.allCases) { tab in
                            let isSelected = selectedTab == tab
                            Button {
                                selectedTab = tab
                            } label: {
                                Text(tab.labelKey.key)
                                    .linkpointFont(.subheadline)
                                    .fontWeight(isSelected ? .semibold : .regular)
                                    .lineLimit(1)
                                    .linkpointPadding(.horizontal, .comfortable)
                                    .frame(minHeight: 48)
                                    .background(
                                        isSelected ? theme.accent.opacity(0.2) : theme.cardSurface,
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(
                                                isSelected ? theme.accent : theme.borderSubtle,
                                                lineWidth: isSelected ? 1.5 : 1
                                            )
                                    )
                            }
                            .buttonStyle(.linkpointFocusableCapsule)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityIdentifier("group_info_tab_\(tab.rawValue)")
                        }
                    }
                    .linkpointPadding(.horizontal, .regular)
                    .linkpointPadding(.vertical, .cozy)
                }
                .accessibilityIdentifier("group_info_tab_picker")
            }

            if !isConnected {
                // ThemedInline adoption
                // (mirror c1171): .status
                // -> neutral tone, polite,
                // no override, no bottom
                // action; incumbent
                // default .footnote kept
                // explicit (host default
                // is .subheadline);
                // identifier kept.
                let offlinePlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .status,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: L10n.Shell.Groups
                        .offlineAdminNotice
                        .localized(in: locale),
                    tone: offlinePlan.tone,
                    announcementOverride:
                        offlinePlan
                        .announcementOverride,
                    font: .footnote
                )
                .linkpointPadding(.horizontal, .regular)
                .linkpointPadding(.bottom, .compact)
                .accessibilityIdentifier("group_info_offline_banner")
            }

            if let banner = statusBanner {
                // ThemedInline adoption
                // (s2104): dynamic
                // error/status -> error
                // assertive / neutral
                // polite, no override,
                // no bottom action;
                // incumbent default
                // .footnote kept explicit
                // (host default is
                // .subheadline);
                // identifier kept.
                let statusPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: banner.isError
                            ? .error : .status,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: banner.message,
                    tone: statusPlan.tone,
                    announcementOverride:
                        statusPlan
                        .announcementOverride,
                    font: .footnote
                )
                .linkpointPadding(.horizontal, .regular)
                .linkpointPadding(.bottom, .compact)
                .accessibilityIdentifier("group_info_status_banner")
            }

            Group {
                switch selectedTab {
                case .general:
                    generalTab
                case .members:
                    membersTab
                case .roles:
                    rolesTab
                case .banList:
                    banListTab
                case .landAndMoney:
                    landAndMoneyTab
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.close.key) {
                    onDismissOverride?()
                    dismiss()
                }
                .frame(minHeight: 48)
                .accessibilityIdentifier("group_info_close_button")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    refreshCurrentTab()
                } label: {
                    Label(L10n.Shell.Groups.refreshInfo.key, systemImage: LinkpointIcons.Action.refresh.systemName)
                }
                .frame(minHeight: 48)
                .disabled(!isConnected)
                .accessibilityIdentifier("group_info_refresh_button")
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: resolvedTitle,
            showsDismissButton: false
        )
        .accessibilityIdentifier("group_info_hub_sheet")
        .onAppear {
            if let initialProfile {
                socialChatStore.applyGroupProfile(initialProfile)
            }
            refreshGeneralData()
        }
        .onChange(of: selectedTab) { _, tab in
            switch tab {
            case .general:
                refreshGeneralData()
            case .members:
                if members.isEmpty && isConnected {
                    socialChatStore.refreshGroupMembers(groupId: groupId)
                }
                if roles.isEmpty && isConnected {
                    socialChatStore.refreshGroupRoles(groupId: groupId)
                }
            case .roles:
                if roles.isEmpty && isConnected {
                    socialChatStore.refreshGroupRoles(groupId: groupId)
                }
            case .banList:
                if bans.isEmpty && isConnected {
                    socialChatStore.refreshGroupBans(groupId: groupId)
                }
            case .landAndMoney:
                contributionDraft = "\(membership?.contribution ?? 0)"
                contributionValidationError = nil
                if isConnected {
                    if ownedParcels.isEmpty {
                        socialChatStore.refreshGroupOwnedParcels(groupId: groupId)
                    }
                    if members.isEmpty {
                        socialChatStore.refreshGroupMembers(groupId: groupId)
                    }
                    if membership?.canViewAccounting == true {
                        refreshSelectedAccountingSubTab(force: false)
                    }
                }
            }
        }
        .onChange(of: selectedAccountingTab) { _, _ in
            if selectedTab == .landAndMoney && isConnected && membership?.canViewAccounting == true {
                refreshSelectedAccountingSubTab(force: false)
            }
        }
        .sheet(item: $selectedMember) { member in
            GroupMemberDetailSheet(
                groupId: groupId,
                member: member,
                roles: roles,
                membership: membership,
                isConnected: isConnected,
                hideResidentNames: hideResidentNames,
                onActionOutcome: { outcome in
                    localStatus = (outcome.message, !outcome.isSuccess)
                }
            )
        }
        .sheet(isPresented: $showingBatchInvite) {
            GroupBatchInviteSheet(
                groupId: groupId,
                groupName: resolvedTitle,
                roles: roles,
                onCompleted: { outcome in
                    localStatus = (outcome.message, !outcome.isSuccess)
                }
            )
        }
        .sheet(item: $editingRoleDraft) { draft in
            GroupRoleEditorSheet(
                groupId: groupId,
                initialDraft: draft,
                canEditProperties: draft.isCreate
                    ? (membership?.canCreateRoles == true)
                    : (membership?.canChangeRoleProperties == true),
                canEditAbilities: draft.isCreate
                    ? (membership?.canCreateRoles == true)
                    : (membership?.canChangeRoleAbilities == true),
                isConnected: isConnected,
                onSaved: { outcome in
                    localStatus = (outcome.message, !outcome.isSuccess)
                }
            )
        }
        .sheet(isPresented: $showingAddBan) {
            GroupBanAddSheet(
                groupId: groupId,
                groupName: resolvedTitle,
                members: members,
                onCompleted: { outcome in
                    localStatus = (outcome.message, !outcome.isSuccess)
                }
            )
        }
        .destructiveConfirmation($pendingDestructiveAction)
    }

    // MARK: - General Tab

    private var generalTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing(.comfortable)) {
                if isLoadingExternalProfile || socialChatStore.loadingGroupProfileIds.contains(groupId) {
                    AccessibleLoadingRow(L10n.Common.loading.localized(in: locale))
                } else if let errorMessage = externalProfileError ?? socialChatStore.groupProfileErrorByGroup[groupId],
                          !errorMessage.isEmpty {
                    VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                        Text(errorMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        Button(L10n.Common.retry.key) {
                            if let onRetryExternalProfile, externalProfileError != nil {
                                onRetryExternalProfile()
                            } else {
                                socialChatStore.refreshGroupProfile(groupId: groupId)
                            }
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 48)
                        .disabled(!isConnected && onRetryExternalProfile == nil)
                        .accessibilityIdentifier("viewer_uri_group_retry")
                    }
                }

                if let profile {
                    if !profile.charter.isEmpty {
                        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                            Text(L10n.Shell.Groups.charterHeading.key)
                                .linkpointFont(.headline)
                                .linkpointHeading(.h2)
                            Text(profile.charter)
                                .linkpointFont(.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                        LabeledContent {
                            Text("\(profile.memberCount)")
                        } label: {
                            Text(L10n.Shell.Groups.tabMembers.key)
                        }
                        LabeledContent {
                            Text("\(profile.roleCount)")
                        } label: {
                            Text(L10n.Shell.Groups.tabRoles.key)
                        }
                        LabeledContent {
                            Text(profile.openEnrollment ? L10n.Shell.Groups.enrollmentOpen.key : L10n.Shell.Groups.enrollmentClosed.key)
                        } label: {
                            Text(L10n.Shell.Groups.enrollmentLabel.key)
                        }
                        LabeledContent {
                            if profile.membershipFee > 0 {
                                Text("L$\(profile.membershipFee)")
                            } else {
                                Text(L10n.Shell.Groups.feeFree.key)
                            }
                        } label: {
                            Text(L10n.Shell.Groups.feeLabel.key)
                        }
                        if let founderName = profile.founderName, !founderName.isEmpty {
                            let resolvedFounder = displayFounderName(founderName)
                            LabeledContent {
                                Text(resolvedFounder)
                            } label: {
                                Text(L10n.Shell.Groups.founderLabel.key)
                            }
                        }
                    }
                    .linkpointPadding(.regular)
                    .linkpointCardSurface(cornerRole: .small)

                    if membership?.canEditGroupIdentity == true {
                        if isEditingSettings {
                            VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
                                Text(L10n.Shell.Groups.editGroupSettings.key)
                                    .linkpointFont(.headline)
                                    .linkpointHeading(.h2)

                                // Bevel per-field adoption
                                // (mirror cycle 1235): the
                                // group charter well takes
                                // the s2157
                                // AccessibleLabeledTextField
                                // opt-in (sunken, rimless,
                                // bevelEnabled true -- this
                                // field has no disabled
                                // gate; editing itself is
                                // gated by
                                // canEditGroupIdentity and
                                // isEditingSettings), host
                                // on the field control,
                                // caption label outside
                                // the overlay, per field
                                // not to the settings
                                // section. The s2063 gate
                                // keeps non-skeuomorph
                                // packs unchanged (host
                                // nil on shipped packs,
                                // G-544-1); the overlay is
                                // decorative and
                                // hit-test-transparent,
                                // label, prompt, binding,
                                // axis, identifier and
                                // minHeight untouched.
                                AccessibleLabeledTextField(
                                    L10n.Shell.Groups.charterHeading.key,
                                    text: $charterDraft,
                                    prompt: L10n.Shell.Groups.charterPlaceholder.key,
                                    axis: .vertical,
                                    accessibilityIdentifier: "group_info_charter_field",
                                    minHeight: 48,
                                    bevelEnabled: true,
                                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                                    bevelCornerSmallPt: theme.layout.cornerSmall
                                )

                                AccessibleSwitchRow(
                                    title: L10n.Shell.Groups.openEnrollmentToggle.localized(in: locale),
                                    isOn: $openEnrollmentDraft,
                                    summary: L10n.Shell.Groups.openEnrollmentSummary.localized(in: locale),
                                    enabled: isConnected,
                                    accessibilityIdentifier: "group_info_open_enrollment_toggle"
                                )

                                // Bevel per-field adoption
                                // (session 2198): the
                                // group membership fee
                                // well takes the s2157
                                // AccessibleLabeledTextField
                                // opt-in (sunken, rimless,
                                // bevelEnabled true -- this
                                // field has no disabled
                                // gate; editing itself is
                                // gated by
                                // canEditGroupIdentity and
                                // isEditingSettings), host
                                // on the field control,
                                // caption label outside
                                // the overlay, per field
                                // not to the settings
                                // section. The s2063 gate
                                // keeps non-skeuomorph
                                // packs unchanged (host
                                // nil on shipped packs,
                                // G-544-1); the overlay is
                                // decorative and
                                // hit-test-transparent,
                                // label, prompt, binding,
                                // identifier and
                                // minHeight untouched.
                                AccessibleLabeledTextField(
                                    L10n.Shell.Groups.feeLabel.key,
                                    text: $membershipFeeText,
                                    prompt: L10n.Shell.Groups.membershipFeePlaceholder.key,
                                    accessibilityIdentifier: "group_info_fee_field",
                                    minHeight: 48,
                                    bevelEnabled: true,
                                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                                    bevelCornerSmallPt: theme.layout.cornerSmall
                                )

                                HStack(spacing: theme.spacing(.regular)) {
                                    Button(L10n.Shell.Groups.saveGroupSettings.key) {
                                        let trimmedFee = membershipFeeText.trimmingCharacters(in: .whitespacesAndNewlines)
                                        guard let parsedFee = Int(trimmedFee) else {
                                            localStatus = ("Enter a whole-number L$ membership fee.", true)
                                            return
                                        }
                                        let draft = GroupInfoEditDraft(
                                            charter: charterDraft,
                                            openEnrollment: openEnrollmentDraft,
                                            membershipFee: parsedFee,
                                            showInList: profile.showInList,
                                            allowPublish: profile.allowPublish,
                                            maturePublish: profile.maturePublish,
                                            insigniaId: profile.insigniaId
                                        )
                                        socialChatStore.updateGroupInfo(groupId: groupId, draft: draft) { outcome in
                                            localStatus = (outcome.message, !outcome.isSuccess)
                                            if outcome.isSuccess {
                                                isEditingSettings = false
                                            }
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .frame(minHeight: 48)
                                    .disabled(!isConnected)
                                    .accessibilityIdentifier("group_info_save_settings_button")

                                    Button(L10n.Common.cancel.key) {
                                        isEditingSettings = false
                                    }
                                    .buttonStyle(.bordered)
                                    .frame(minHeight: 48)
                                    .accessibilityIdentifier("group_info_cancel_settings_button")
                                }
                            }
                            .linkpointPadding(.regular)
                            .linkpointCardSurface(cornerRole: .small)
                        } else {
                            Button {
                                charterDraft = profile.charter
                                openEnrollmentDraft = profile.openEnrollment
                                membershipFeeText = "\(profile.membershipFee)"
                                isEditingSettings = true
                            } label: {
                                Label(L10n.Shell.Groups.editGroupSettings.key, systemImage: LinkpointIcons.Action.edit.systemName)
                                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!isConnected)
                            .accessibilityIdentifier("group_info_edit_settings_button")
                        }
                    }
                }

                if let membership {
                    VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                        AccessibleSwitchRow(
                            title: L10n.Shell.Groups.receiveNotices.localized(in: locale),
                            isOn: Binding(
                                get: { membership.acceptNotices },
                                set: { enabled in
                                    let updated = socialChatStore.setGroupAcceptNotices(
                                        groupId: groupId,
                                        acceptNotices: enabled
                                    )
                                    if updated {
                                        localStatus = (
                                            enabled ? "Receiving group notices." : "Group notices muted.",
                                            false
                                        )
                                    } else {
                                        localStatus = (
                                            "Updating group notice preferences is not supported on this grid or base build.",
                                            true
                                        )
                                    }
                                }
                            ),
                            summary: L10n.Shell.Groups.receiveNoticesSummary.localized(in: locale),
                            enabled: isConnected && socialChatStore.supportsSetGroupAcceptNotices,
                            accessibilityIdentifier: "group_info_receive_notices_toggle"
                        )

                        AccessibleSwitchRow(
                            title: L10n.Shell.Groups.showInProfile.localized(in: locale),
                            isOn: Binding(
                                get: { membership.listInProfile },
                                set: { enabled in
                                    let updated = socialChatStore.setGroupListInProfile(
                                        groupId: groupId,
                                        listInProfile: enabled
                                    )
                                    if updated {
                                        localStatus = (
                                            enabled ? "Group shown in your profile." : "Group hidden from your profile.",
                                            false
                                        )
                                    } else {
                                        localStatus = (
                                            "Updating profile visibility is not supported on this grid or base build.",
                                            true
                                        )
                                    }
                                }
                            ),
                            summary: L10n.Shell.Groups.showInProfileSummary.localized(in: locale),
                            enabled: isConnected && socialChatStore.supportsSetGroupAcceptNotices,
                            accessibilityIdentifier: "group_info_show_in_profile_toggle"
                        )
                    }
                    .linkpointPadding(.regular)
                    .linkpointCardSurface(cornerRole: .small)

                    Button {
                        socialChatStore.activateGroupTag(groupId: groupId, name: resolvedTitle) { ok, message in
                            localStatus = (message, !ok)
                        }
                    } label: {
                        Label(
                            isActiveTag ? L10n.Shell.Groups.activeTag.key : L10n.Shell.Groups.activateTag.key,
                            systemImage: isActiveTag ? "checkmark.seal.fill" : "tag.fill"
                        )
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!isConnected || isActiveTag)
                    .accessibilityIdentifier("group_info_activate_tag_button")

                    VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                        Text(L10n.Shell.Groups.activeRoleTitleHeading.key)
                            .linkpointFont(.headline)
                            .linkpointHeading(.h2)

                        if let activeTitle = socialChatStore.activeGroupTitle(for: groupId) {
                            LabeledContent {
                                Text(activeTitle)
                            } label: {
                                Text(L10n.Shell.Groups.currentActiveTitle.key)
                            }
                            .accessibilityIdentifier("group_info_current_active_title")
                        }

                        if socialChatStore.loadingGroupTitlesIds.contains(groupId) {
                            AccessibleLoadingRow(L10n.Common.loading.localized(in: locale))
                        } else if let titleError = socialChatStore.groupTitlesErrorByGroup[groupId], titles.isEmpty {
                            VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                                Text(titleError)
                                    .linkpointFont(.footnote)
                                    .foregroundStyle(.secondary)
                                Button(L10n.Common.retry.key) {
                                    socialChatStore.refreshGroupTitles(groupId: groupId)
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 48)
                                .disabled(!isConnected)
                                .accessibilityIdentifier("group_info_titles_retry_button")
                            }
                        } else if titles.isEmpty {
                            Text(L10n.Shell.Groups.noRoleTitlesLoaded.key)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(titles) { choice in
                                Button {
                                    socialChatStore.setActiveGroupTitle(
                                        groupId: groupId,
                                        roleId: choice.roleId
                                    ) { outcome in
                                        localStatus = (outcome.message, !outcome.isSuccess)
                                    }
                                } label: {
                                    HStack {
                                        Text(choice.title)
                                            .linkpointFont(.body)
                                        Spacer()
                                        if choice.isSelected {
                                            Image(systemName: LinkpointIcons.Comms.readReceipt.systemName)
                                                .foregroundStyle(theme.extra.ok.color)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                }
                                .buttonStyle(.bordered)
                                .disabled(!isConnected || choice.isSelected)
                                .accessibilityIdentifier("group_info_title_\(choice.roleId.uuidString)")
                            }
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("group_info_general_tab")
    }

    // MARK: - Members Tab

    private var membersTab: some View {
        let page = GroupRosterFilter.filterAndPaginate(
            members: members,
            query: memberSearchQuery,
            visibleCount: visibleMemberCount
        )

        return VStack(spacing: theme.spacing(.cozy)) {
            HStack(spacing: theme.spacing(.cozy)) {
                TextField(
                    L10n.Shell.Groups.searchMembersPlaceholder.key,
                    text: $memberSearchQuery
                )
                .textFieldStyle(.roundedBorder)
                .frame(minHeight: 48)
                .accessibilityIdentifier("group_info_members_search_field")
                // Bevel per-field adoption
                // (s2151): the group info
                // members search well in
                // GroupInfoHubSheet takes
                // the s2066 text-field
                // bevel host (sunken,
                // rimless, enabled
                // forwarded -- this field
                // is never disabled),
                // following s2138-s2150
                // and c1201-c1207. Applied
                // on the field itself so
                // the overlay matches the
                // well, with the invite
                // sibling outside it.
                // The s2063 gate keeps
                // every non-skeuomorph
                // pack on the existing
                // well unchanged; the
                // overlay is decorative
                // and hit-test-transparent,
                // so entry, filtering,
                // and the 48 pt touch
                // target are untouched.
                // Corner is the pack
                // cornerSmall floored at
                // 8 pt, 0 when the pack
                // geometry is rectangular.
                .textFieldWellBevelHost(
                    enabled: true,
                    isRectangular: theme.layout.cornerSmall == 0,
                    cornerSmallPt: theme.layout.cornerSmall)

                if membership?.canInviteMembers == true {
                    Button {
                        showingBatchInvite = true
                    } label: {
                        Label(L10n.Shell.Groups.inviteMembers.key, systemImage: LinkpointIcons.Avatar.addFriend.systemName)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 48)
                    .disabled(!isConnected)
                    .accessibilityIdentifier("group_info_members_invite_button")
                }
            }
            .linkpointPadding(.horizontal, .regular)
            .linkpointPadding(.top, .micro)

            if !hasAnyAdminPower {
                Text(L10n.Shell.Groups.readOnlyNotice.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .linkpointPadding(.horizontal, .regular)
                    .accessibilityIdentifier("group_info_members_readonly_notice")
            }

            List {
                if socialChatStore.loadingGroupMembersIds.contains(groupId) && members.isEmpty {
                    AccessibleLoadingRow(L10n.Common.loading.localized(in: locale))
                } else if let membersError = socialChatStore.groupMembersErrorByGroup[groupId], members.isEmpty {
                    VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                        Text(membersError)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        Button(L10n.Common.retry.key) {
                            socialChatStore.refreshGroupMembers(groupId: groupId)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 48)
                        .disabled(!isConnected)
                        .accessibilityIdentifier("group_info_members_retry_button")
                    }
                } else if members.isEmpty {
                    Text(L10n.Shell.Groups.noMembersLoaded.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else if page.items.isEmpty {
                    Text(L10n.Shell.Groups.noMatchingMembers.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(page.items) { member in
                        let resolvedMemberName = displayName(for: member)
                        Button {
                            selectedMember = member
                        } label: {
                            HStack(spacing: theme.spacing(.regular)) {
                                Circle()
                                    .fill(member.isOnline ? theme.extra.ok.color : Color.secondary.opacity(0.4))
                                    .frame(width: 10, height: 10)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                    HStack(spacing: theme.spacing(.compact)) {
                                        Text(resolvedMemberName)
                                            .linkpointFont(.body)
                                            .fontWeight(.semibold)
                                        if member.isOwner {
                                            Text(L10n.Shell.Groups.ownerBadge.key)
                                                .linkpointFont(.caption2)
                                                .linkpointPadding(.horizontal, .compact)
                                                .linkpointPadding(.vertical, .micro)
                                                .background(Color.accentColor.opacity(0.18))
                                                .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                                        }
                                    }
                                    if !member.title.isEmpty {
                                        Text(member.title)
                                            .linkpointFont(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if !member.onlineStatus.isEmpty {
                                    Text(member.onlineStatus)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(minHeight: 48)
                        }
                        .buttonStyle(.linkpointFocusable)
                        .accessibilityIdentifier(
                                GroupRowAccessibilityPolicy.personIdentifier(
                                    prefix: "group_info_member_row",
                                    personId: member.id.uuidString) ?? "")
                    }

                    if page.hasMore {
                        Button {
                            visibleMemberCount += GroupRosterFilter.defaultPageSize
                        } label: {
                            Text(L10n.Shell.Groups.loadMoreMembers.key)
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("group_info_members_load_more")
                    }
                }
            }
            .listStyle(.plain)
        }
        .accessibilityIdentifier("group_info_members_tab")
    }

    // MARK: - Roles Tab

    private var rolesTab: some View {
        VStack(spacing: theme.spacing(.cozy)) {
            if membership?.canCreateRoles == true {
                HStack {
                    Spacer()
                    Button {
                        editingRoleDraft = GroupRoleDraft(isCreate: true)
                    } label: {
                        Label(L10n.Shell.Groups.createRole.key, systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 48)
                    .disabled(!isConnected)
                    .accessibilityIdentifier("group_info_roles_create_button")
                }
                .linkpointPadding(.horizontal, .regular)
                .linkpointPadding(.top, .micro)
            } else {
                Text(L10n.Shell.Groups.readOnlyNotice.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .linkpointPadding(.horizontal, .regular)
                    .linkpointPadding(.top, .micro)
            }

            List {
                if socialChatStore.loadingGroupRolesIds.contains(groupId) && roles.isEmpty {
                    AccessibleLoadingRow(L10n.Common.loading.localized(in: locale))
                } else if let rolesError = socialChatStore.groupRolesErrorByGroup[groupId], roles.isEmpty {
                    VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                        Text(rolesError)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        Button(L10n.Common.retry.key) {
                            socialChatStore.refreshGroupRoles(groupId: groupId)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 48)
                        .disabled(!isConnected)
                        .accessibilityIdentifier("group_info_roles_retry_button")
                    }
                } else if roles.isEmpty {
                    Text(L10n.Shell.Groups.noRolesLoaded.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(roles) { role in
                        VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                            HStack {
                                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                    Text(role.name)
                                        .linkpointFont(.headline)
                                    if !role.title.isEmpty {
                                        Text(role.title)
                                            .linkpointFont(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text("\(role.memberCount)")
                                    .linkpointFont(.caption)
                                    .linkpointPadding(.horizontal, .cozy)
                                    .linkpointPadding(.vertical, .micro)
                                    .background(Color.secondary.opacity(0.16))
                                    .clipShape(Capsule())
                            }

                            if !role.description.isEmpty {
                                Text(role.description)
                                    .linkpointFont(.footnote)
                                    .foregroundStyle(.secondary)
                            }

                            let abilities = GroupRoleAbilityDescriptor.activeAbilities(for: role.powers)
                            if !abilities.isEmpty {
                                Text(abilities.map(\.name).joined(separator: " · "))
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            if membership?.canManageRoles == true {
                                HStack(spacing: theme.spacing(.cozy)) {
                                    if membership?.canChangeRoleProperties == true || membership?.canChangeRoleAbilities == true {
                                        Button {
                                            editingRoleDraft = GroupRoleDraft.editing(role)
                                        } label: {
                                            Label(L10n.Shell.Groups.editRole.key, systemImage: LinkpointIcons.Action.edit.systemName)
                                        }
                                        .buttonStyle(.bordered)
                                        .frame(minHeight: 48)
                                        .disabled(!isConnected || role.isOwnerRole)
                                        .accessibilityIdentifier("group_info_role_edit_\(role.id.uuidString)")
                                    }

                                    if membership?.canCreateRoles == true {
                                        Button {
                                            editingRoleDraft = GroupRoleDraft.copy(from: role)
                                        } label: {
                                            Label(L10n.Shell.Groups.copyRole.key, systemImage: "doc.on.doc")
                                        }
                                        .buttonStyle(.bordered)
                                        .frame(minHeight: 48)
                                        .disabled(!isConnected)
                                        .accessibilityIdentifier("group_info_role_copy_\(role.id.uuidString)")
                                    }

                                    if membership?.canDeleteRoles == true && role.isDeletable {
                                        Button(role: .destructive) {
                                            pendingDestructiveAction = PendingDestructiveAction(
                                                title: L10n.Shell.Groups.deleteRole.localized(in: locale),
                                                message: role.name,
                                                confirmLabel: L10n.Shell.Groups.deleteRole.localized(in: locale),
                                                confirmAccessibilityLabel: "\(L10n.Shell.Groups.deleteRole.localized(in: locale)) \(role.name)",
                                                onConfirm: {
                                                    socialChatStore.deleteGroupRole(
                                                        groupId: groupId,
                                                        roleId: role.id
                                                    ) { outcome in
                                                        localStatus = (outcome.message, !outcome.isSuccess)
                                                    }
                                                }
                                            )
                                        } label: {
                                            Label(L10n.Shell.Groups.deleteRole.key, systemImage: LinkpointIcons.Action.deleteOutline.systemName)
                                        }
                                        .buttonStyle(.bordered)
                                        .frame(minHeight: 48)
                                        .disabled(!isConnected)
                                        .accessibilityIdentifier("group_info_role_delete_\(role.id.uuidString)")
                                    }
                                }
                            }
                        }
                        .linkpointPadding(.vertical, .micro)
                        .accessibilityIdentifier("group_info_role_row_\(role.id.uuidString)")
                    }
                }
            }
            .listStyle(.plain)
        }
        .accessibilityIdentifier("group_info_roles_tab")
    }

    // MARK: - Ban List Tab

    private var banListTab: some View {
        VStack(spacing: theme.spacing(.cozy)) {
            if membership?.canBanMembers == true {
                HStack {
                    Spacer()
                    Button {
                        showingAddBan = true
                    } label: {
                        Label(L10n.Shell.Groups.banMember.key, systemImage: LinkpointIcons.Status.doNotDisturb.systemName)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 48)
                    .disabled(!isConnected)
                    .accessibilityIdentifier("group_info_bans_add_button")
                }
                .linkpointPadding(.horizontal, .regular)
                .linkpointPadding(.top, .micro)
            } else {
                Text(L10n.Shell.Groups.readOnlyNotice.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .linkpointPadding(.horizontal, .regular)
                    .linkpointPadding(.top, .micro)
            }

            List {
                if socialChatStore.loadingGroupBansIds.contains(groupId) && bans.isEmpty {
                    AccessibleLoadingRow(L10n.Common.loading.localized(in: locale))
                } else if let bansError = socialChatStore.groupBansErrorByGroup[groupId], bans.isEmpty {
                    VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                        Text(bansError)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        Button(L10n.Common.retry.key) {
                            socialChatStore.refreshGroupBans(groupId: groupId)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 48)
                        .disabled(!isConnected)
                        .accessibilityIdentifier("group_info_bans_retry_button")
                    }
                } else if bans.isEmpty {
                    Text(L10n.Shell.Groups.noBansLoaded.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(bans) { ban in
                        HStack {
                            VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                Text(ban.displayName)
                                    .linkpointFont(.body)
                                    .fontWeight(.semibold)
                                if ban.bannedAtMs > 0 {
                                    Text(
                                        Date(timeIntervalSince1970: TimeInterval(ban.bannedAtMs) / 1000.0)
                                            .formatted(date: .abbreviated, time: .shortened)
                                    )
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if membership?.canBanMembers == true {
                                Button(role: .destructive) {
                                    pendingDestructiveAction = PendingDestructiveAction(
                                        title: L10n.Shell.Groups.removeBan.localized(in: locale),
                                        message: ban.displayName,
                                        confirmLabel: L10n.Shell.Groups.removeBan.localized(in: locale),
                                        confirmAccessibilityLabel: "\(L10n.Shell.Groups.removeBan.localized(in: locale)) \(ban.displayName)",
                                        onConfirm: {
                                            socialChatStore.removeGroupBans(
                                                groupId: groupId,
                                                residentIds: [ban.residentId]
                                            ) { outcome in
                                                localStatus = (outcome.message, !outcome.isSuccess)
                                            }
                                        }
                                    )
                                } label: {
                                    Text(L10n.Shell.Groups.removeBan.key)
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 48)
                                .disabled(!isConnected)
                                .accessibilityIdentifier(
                                GroupRowAccessibilityPolicy.personIdentifier(
                                    prefix: "group_info_unban",
                                    personId: ban.residentId.uuidString) ?? "")
                            }
                        }
                        .frame(minHeight: 48)
                        .accessibilityIdentifier(
                                GroupRowAccessibilityPolicy.personIdentifier(
                                    prefix: "group_info_ban_row",
                                    personId: ban.residentId.uuidString) ?? "")
                    }
                }
            }
            .listStyle(.plain)
        }
        .accessibilityIdentifier("group_info_bans_tab")
    }

    // MARK: - Land & L$ Tab

    private var landAndMoneyTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing(.relaxed)) {
                groupOwnedParcelsSection
                groupLandQuotaSection
                groupAccountingSection
            }
            .linkpointPadding(.regular)
        }
        .accessibilityIdentifier("group_info_land_money_tab")
    }

    private var groupOwnedParcelsSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            Text(L10n.Shell.Groups.landParcelsHeading.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h2)

            if socialChatStore.loadingGroupLandIds.contains(groupId) && ownedParcels.isEmpty {
                AccessibleLoadingRow(L10n.Common.loading.localized(in: locale))
            }

            if let landError = socialChatStore.groupLandErrorByGroup[groupId], !landError.isEmpty {
                VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                    // ThemedInline adoption
                    // (c1172): land error
                    // .error assertive, no
                    // override, no bottom
                    // action (Retry stays
                    // sibling); incumbent
                    // default .footnote
                    // kept explicit (host
                    // default .subheadline);
                    // no banner identifier
                    // existed, Retry id kept.
                    let landErrorPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: landError,
                        tone: landErrorPlan.tone,
                        announcementOverride:
                            landErrorPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    Button(L10n.Common.retry.key) {
                        socialChatStore.refreshGroupOwnedParcels(groupId: groupId)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 48)
                    .disabled(!isConnected)
                    .accessibilityIdentifier("group_info_land_retry_button")
                }
            }

            if ownedParcels.isEmpty && !socialChatStore.loadingGroupLandIds.contains(groupId) {
                Text(L10n.Shell.Groups.noParcelsOwned.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(ownedParcels) { parcel in
                    VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(parcel.name.isEmpty ? parcel.simName : parcel.name)
                                .linkpointFont(.body)
                                .fontWeight(.semibold)
                            Spacer()
                            Text("\(parcel.actualArea) m²")
                                .linkpointFont(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Text(parcel.locationDisplay)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)

                        HStack(spacing: theme.spacing(.cozy)) {
                            Button {
                                showParcelOnMap(parcel)
                            } label: {
                                Label(L10n.Shell.Groups.showOnMap.key, systemImage: "map")
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 48)
                            .disabled(!parcel.directoryCoords.hasPosition)
                            .accessibilityIdentifier(
                                GroupRowAccessibilityPolicy.entityIdentifier(
                                    prefix: "group_info_parcel_map",
                                    entityId: parcel.id) ?? "")

                            Button {
                                teleportToParcel(parcel)
                            } label: {
                                Label(L10n.Shell.Groups.teleportToParcel.key, systemImage: LinkpointIcons.World.navigation.systemName)
                            }
                            .buttonStyle(.borderedProminent)
                            .frame(minHeight: 48)
                            .disabled(!isConnected || !parcel.directoryCoords.hasPosition)
                            .accessibilityIdentifier(
                                GroupRowAccessibilityPolicy.entityIdentifier(
                                    prefix: "group_info_parcel_teleport",
                                    entityId: parcel.id) ?? "")
                        }
                    }
                    .linkpointPadding(.regular)
                    .linkpointCardSurface(cornerRole: .small)
                    .accessibilityIdentifier(
                                GroupRowAccessibilityPolicy.entityIdentifier(
                                    prefix: "group_info_parcel_row",
                                    entityId: parcel.id) ?? "")
                }
            }
        }
    }

    private var groupLandQuotaSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            Text(L10n.Shell.Groups.landQuotaHeading.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h2)

            if landQuota.isOverLimit {
                // ThemedInline adoption
                // (s2105): land over-limit
                // .error assertive, no
                // override, no bottom
                // action; incumbent
                // default .footnote
                // kept explicit (host
                // default .subheadline);
                // identifier kept.
                let overLimitPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .error,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: "\(L10n.Shell.Groups.overLimitWarning.localized(in: locale)) (-\(landQuota.overLimitDeficit) m²)",
                    tone: overLimitPlan.tone,
                    announcementOverride:
                        overLimitPlan
                        .announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier("group_info_land_over_limit_banner")
            }

            VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                LabeledContent {
                    Text("\(landQuota.totalLandInUse) m²")
                } label: {
                    Text(L10n.Shell.Groups.totalLandInUse.key)
                }
                LabeledContent {
                    Text("\(landQuota.landAvailable) m²")
                } label: {
                    Text(L10n.Shell.Groups.landAvailable.key)
                }
                LabeledContent {
                    Text("\(landQuota.totalContribution) m²")
                } label: {
                    Text(L10n.Shell.Groups.totalContribution.key)
                }
                LabeledContent {
                    Text("\(landQuota.yourContribution) m²")
                } label: {
                    Text(L10n.Shell.Groups.yourContribution.key)
                }
                LabeledContent {
                    if let maxQuota = landQuota.maxAvailableContribution {
                        Text("\(maxQuota) m²")
                    } else {
                        Text("—")
                    }
                } label: {
                    Text(L10n.Shell.Groups.maxAvailableContribution.key)
                }
            }
            .linkpointPadding(.regular)
            .linkpointCardSurface(cornerRole: .small)
            .accessibilityIdentifier("group_info_land_quota_summary")

            VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                // Bevel per-field adoption
                // (mirror cycle 1236): the
                // group land contribution
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true -- this
                // field has no disabled
                // gate; submission itself
                // is gated by connection
                // and updating state), host
                // on the field control,
                // caption label outside
                // the overlay, per field
                // not to the quota card.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, prompt, binding,
                // identifier and
                // minHeight untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Groups.contributionInputLabel.key,
                    text: $contributionDraft,
                    prompt: L10n.Shell.Groups.contributionInputPlaceholder.key,
                    accessibilityIdentifier: "group_info_contribution_field",
                    minHeight: 48,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )

                if let contributionValidationError {
                    // ThemedInline adoption
                    // (s2106): contribution
                    // validation .error
                    // assertive, no override,
                    // no bottom action;
                    // incumbent default
                    // .footnote kept explicit
                    // (host default
                    // .subheadline);
                    // identifier kept.
                    let contributionPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message:
                            contributionValidationError,
                        tone: contributionPlan.tone,
                        announcementOverride:
                            contributionPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("group_info_contribution_validation_error")
                }

                Button {
                    submitContributionDraft()
                } label: {
                    Text(L10n.Shell.Groups.updateContribution.key)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 48)
                .disabled(!isConnected || socialChatStore.updatingGroupContributionIds.contains(groupId))
                .accessibilityIdentifier("group_info_contribution_update_button")
            }
            .linkpointPadding(.regular)
            .linkpointCardSurface(cornerRole: .small)
        }
    }

    private var groupAccountingSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            Text(L10n.Shell.Groups.accountingHeading.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h2)

            if membership?.canViewAccounting != true {
                // ThemedInline adoption
                // (c1173): accounting
                // permission .status
                // neutral polite, no
                // override, no bottom
                // action; incumbent
                // default .footnote
                // kept explicit (host
                // default .subheadline);
                // identifier kept.
                let accountingPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .status,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: L10n.Shell.Groups.accountingPermissionRequired.localized(in: locale),
                    tone: accountingPlan.tone,
                    announcementOverride:
                        accountingPlan
                        .announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier("group_info_accounting_permission_notice")
            } else {
                Picker(L10n.Shell.Groups.accountingHeading.key, selection: $selectedAccountingTab) {
                    Text(L10n.Shell.Groups.accountingTabPlanning.key).tag(GroupAccountSubTab.planning)
                    Text(L10n.Shell.Groups.accountingTabDetails.key).tag(GroupAccountSubTab.details)
                    Text(L10n.Shell.Groups.accountingTabSales.key).tag(GroupAccountSubTab.sales)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("group_info_accounting_subtab_picker")

                HStack(spacing: theme.spacing(.cozy)) {
                    Button {
                        accountingInterval += 1
                        refreshSelectedAccountingSubTab(force: true)
                    } label: {
                        Label(L10n.Shell.Groups.accountingPeriodPrevious.key, systemImage: LinkpointIcons.Nav.back.systemName)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 48)
                    .disabled(!isConnected)
                    .accessibilityIdentifier("group_info_accounting_prev_period")

                    Spacer()

                    Button {
                        accountingInterval = max(0, accountingInterval - 1)
                        refreshSelectedAccountingSubTab(force: true)
                    } label: {
                        Label(L10n.Shell.Groups.accountingPeriodNext.key, systemImage: LinkpointIcons.Nav.forward.systemName)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 48)
                    .disabled(!isConnected || accountingInterval == 0)
                    .accessibilityIdentifier("group_info_accounting_next_period")
                }

                switch selectedAccountingTab {
                case .planning:
                    accountingPlanningContent
                case .details:
                    accountingDetailsContent
                case .sales:
                    accountingSalesContent
                }
            }
        }
    }

    @ViewBuilder
    private var accountingPlanningContent: some View {
        if socialChatStore.loadingGroupAccountSummaryIds.contains(groupId) && accountSummary == nil {
            AccessibleLoadingRow(L10n.Common.loading.localized(in: locale))
        }
        if let err = socialChatStore.groupAccountSummaryErrorByGroup[groupId], !err.isEmpty {
            accountingErrorRetryBlock(message: err)
        }
        if let summary = accountSummary {
            VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                if !summary.startDate.isEmpty {
                    LabeledContent {
                        Text(summary.startDate)
                    } label: {
                        Text(L10n.Shell.Groups.accountingPeriodStart.key)
                    }
                }
                LabeledContent {
                    Text("L$\(summary.balance)")
                } label: {
                    Text(L10n.Shell.Groups.accountingBalance.key)
                }
                LabeledContent {
                    Text("L$\(summary.totalCredits)")
                } label: {
                    Text(L10n.Shell.Groups.accountingTotalCredits.key)
                }
                LabeledContent {
                    Text("L$\(summary.totalDebits)")
                } label: {
                    Text(L10n.Shell.Groups.accountingTotalDebits.key)
                }
                LabeledContent {
                    Text("L$\(summary.netBalance)")
                } label: {
                    Text(L10n.Shell.Groups.accountingNetBalance.key)
                }
                Divider()
                LabeledContent {
                    Text("L$\(summary.currentTotalTax)")
                } label: {
                    Text(L10n.Shell.Groups.accountingCurrentTaxes.key)
                }
                LabeledContent {
                    Text("L$\(summary.landTaxCurrent)")
                } label: {
                    Text(L10n.Shell.Groups.accountingLandTax.key)
                }
                LabeledContent {
                    Text("L$\(summary.parcelDirFeeCurrent)")
                } label: {
                    Text(L10n.Shell.Groups.accountingParcelDirFee.key)
                }
                LabeledContent {
                    Text("L$\(summary.objectTaxCurrent)")
                } label: {
                    Text(L10n.Shell.Groups.accountingObjectTax.key)
                }
                LabeledContent {
                    Text("L$\(summary.groupTaxCurrent)")
                } label: {
                    Text(L10n.Shell.Groups.accountingGroupTax.key)
                }
                LabeledContent {
                    Text("L$\(summary.estimatedTotalTax)")
                } label: {
                    Text(L10n.Shell.Groups.accountingEstimatedTaxes.key)
                }
                LabeledContent {
                    Text("\(summary.nonExemptMembers)")
                } label: {
                    Text(L10n.Shell.Groups.accountingNonExemptMembers.key)
                }
                if !summary.lastTaxDate.isEmpty {
                    LabeledContent {
                        Text(summary.lastTaxDate)
                    } label: {
                        Text(L10n.Shell.Groups.accountingLastTaxDate.key)
                    }
                }
                if !summary.taxDate.isEmpty {
                    LabeledContent {
                        Text(summary.taxDate)
                    } label: {
                        Text(L10n.Shell.Groups.accountingNextTaxDate.key)
                    }
                }
            }
            .linkpointPadding(.regular)
            .linkpointCardSurface(cornerRole: .small)
            .accessibilityIdentifier("group_info_accounting_planning_card")
        } else if !socialChatStore.loadingGroupAccountSummaryIds.contains(groupId) {
            Text(L10n.Shell.Groups.accountingNoSummary.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var accountingDetailsContent: some View {
        if socialChatStore.loadingGroupAccountDetailsIds.contains(groupId) && accountDetails == nil {
            AccessibleLoadingRow(L10n.Common.loading.localized(in: locale))
        }
        if let err = socialChatStore.groupAccountDetailsErrorByGroup[groupId], !err.isEmpty {
            accountingErrorRetryBlock(message: err)
        }
        if let details = accountDetails {
            VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                if !details.startDate.isEmpty {
                    LabeledContent {
                        Text(details.startDate)
                    } label: {
                        Text(L10n.Shell.Groups.accountingPeriodStart.key)
                    }
                }
                if details.items.isEmpty {
                    Text(L10n.Shell.Groups.accountingNoDetails.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(details.items) { row in
                        HStack {
                            Text(row.description)
                                .linkpointFont(.body)
                            Spacer()
                            Text("L$\(row.amount)")
                                .linkpointFont(.subheadline)
                                .fontWeight(.semibold)
                        }
                        .frame(minHeight: 32)
                    }
                }
            }
            .linkpointPadding(.regular)
            .linkpointCardSurface(cornerRole: .small)
            .accessibilityIdentifier("group_info_accounting_details_card")
        } else if !socialChatStore.loadingGroupAccountDetailsIds.contains(groupId) {
            Text(L10n.Shell.Groups.accountingNoDetails.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var accountingSalesContent: some View {
        if socialChatStore.loadingGroupAccountTransactionsIds.contains(groupId) && accountTransactions == nil {
            AccessibleLoadingRow(L10n.Common.loading.localized(in: locale))
        }
        if let err = socialChatStore.groupAccountTransactionsErrorByGroup[groupId], !err.isEmpty {
            accountingErrorRetryBlock(message: err)
        }
        if let sales = accountTransactions {
            VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                if !sales.startDate.isEmpty {
                    LabeledContent {
                        Text(sales.startDate)
                    } label: {
                        Text(L10n.Shell.Groups.accountingPeriodStart.key)
                    }
                }
                if sales.items.isEmpty {
                    Text(L10n.Shell.Groups.accountingNoSales.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sales.items) { row in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                Text(row.item.isEmpty ? row.user : row.item)
                                    .linkpointFont(.body)
                                    .fontWeight(.semibold)
                                Text(hideResidentNames ? row.time : "\(row.user) • \(row.time)")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("L$\(row.amount)")
                                .linkpointFont(.subheadline)
                                .fontWeight(.semibold)
                        }
                        .frame(minHeight: 36)
                    }
                }
            }
            .linkpointPadding(.regular)
            .linkpointCardSurface(cornerRole: .small)
            .accessibilityIdentifier("group_info_accounting_sales_card")
        } else if !socialChatStore.loadingGroupAccountTransactionsIds.contains(groupId) {
            Text(L10n.Shell.Groups.accountingNoSales.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func accountingErrorRetryBlock(message: String) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            // ThemedInline adoption
            // (s2107): accounting
            // error .error assertive,
            // no override, no bottom
            // action (Retry stays a
            // sibling); incumbent
            // default .footnote kept
            // explicit (host default
            // .subheadline); no banner
            // identifier existed.
            let accountingErrorPlan =
                ThemedInlineStatusBannerPolicy
                .adoptionPlan(
                    for: .error,
                    hasBottomAction: false)
            ThemedInlineStatusBanner(
                message: message,
                tone: accountingErrorPlan.tone,
                announcementOverride:
                    accountingErrorPlan
                    .announcementOverride,
                font: .footnote
            )
            Button(L10n.Common.retry.key) {
                refreshSelectedAccountingSubTab(force: true)
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 48)
            .disabled(!isConnected)
            .accessibilityIdentifier("group_info_accounting_retry_button")
        }
    }

    private func showParcelOnMap(_ parcel: GroupOwnedParcelRow) {
        let coords = parcel.directoryCoords
        guard coords.hasPosition else { return }
        navigationCoordinator.focusWorldMap(
            name: parcel.name,
            simName: parcel.simName,
            coords: coords
        )
        onDismissOverride?()
        dismiss()
        shellCommandRouter.send(.openWorldMap)
    }

    private func teleportToParcel(_ parcel: GroupOwnedParcelRow) {
        let coords = parcel.directoryCoords
        guard coords.hasPosition else { return }
        onDismissOverride?()
        dismiss()
        navigationCoordinator.teleportFromInspector(
            name: parcel.name,
            simName: parcel.simName,
            coords: coords
        )
    }

    private func submitContributionDraft() {
        switch GroupContributionValidation.validate(
            rawText: contributionDraft,
            maxAvailableContribution: landQuota.maxAvailableContribution
        ) {
        case .invalid(let reason):
            contributionValidationError = reason
        case .valid(let parsed):
            contributionValidationError = nil
            let title = L10n.Shell.Groups.confirmContributionTitle.localized(in: locale)
            let confirmLabel = L10n.Shell.Groups.confirmContributionAction.localized(in: locale)
            pendingDestructiveAction = PendingDestructiveAction(
                title: title,
                message: "\(resolvedTitle): \(parsed) m²",
                confirmLabel: confirmLabel,
                confirmAccessibilityLabel: "\(confirmLabel) \(parsed) m²",
                onConfirm: {
                    socialChatStore.setGroupContribution(
                        groupId: groupId,
                        rawContributionText: "\(parsed)"
                    ) { outcome in
                        localStatus = (outcome.message, !outcome.isSuccess)
                        if outcome.isSuccess {
                            contributionDraft = "\(parsed)"
                            socialChatStore.refreshGroupOwnedParcels(groupId: groupId)
                        }
                    }
                }
            )
        }
    }

    private func refreshSelectedAccountingSubTab(force: Bool) {
        guard isConnected, membership?.canViewAccounting == true else { return }
        switch selectedAccountingTab {
        case .planning:
            if force || accountSummary == nil || accountSummary?.currentInterval != accountingInterval {
                socialChatStore.refreshGroupAccountSummary(
                    groupId: groupId,
                    intervalDays: 7,
                    currentInterval: accountingInterval
                )
            }
        case .details:
            if force || accountDetails == nil || accountDetails?.currentInterval != accountingInterval {
                socialChatStore.refreshGroupAccountDetails(
                    groupId: groupId,
                    intervalDays: 7,
                    currentInterval: accountingInterval
                )
            }
        case .sales:
            if force || accountTransactions == nil || accountTransactions?.currentInterval != accountingInterval {
                socialChatStore.refreshGroupAccountTransactions(
                    groupId: groupId,
                    intervalDays: 7,
                    currentInterval: accountingInterval
                )
            }
        }
    }

    // MARK: - Refresh Helpers

    private func refreshGeneralData() {
        guard isConnected else { return }
        if profile == nil {
            socialChatStore.refreshGroupProfile(groupId: groupId)
        }
        if isMember && titles.isEmpty {
            socialChatStore.refreshGroupTitles(groupId: groupId)
        }
    }

    private func refreshCurrentTab() {
        localStatus = nil
        switch selectedTab {
        case .general:
            socialChatStore.refreshGroupProfile(groupId: groupId)
            if isMember {
                socialChatStore.refreshGroupTitles(groupId: groupId)
            }
        case .members:
            socialChatStore.refreshGroupMembers(groupId: groupId)
            socialChatStore.refreshGroupRoles(groupId: groupId)
        case .roles:
            socialChatStore.refreshGroupRoles(groupId: groupId)
        case .banList:
            socialChatStore.refreshGroupBans(groupId: groupId)
        case .landAndMoney:
            socialChatStore.refreshGroupOwnedParcels(groupId: groupId)
            socialChatStore.refreshGroupMembers(groupId: groupId)
            if membership?.canViewAccounting == true {
                refreshSelectedAccountingSubTab(force: true)
            }
        }
    }
}

extension GroupRoleDraft: Identifiable {
    var id: String {
        if let roleId {
            return "edit-\(roleId.uuidString)"
        }
        return "create-\(name)-\(powers)"
    }
}

// MARK: - Member Detail Sheet

private struct GroupMemberDetailSheet: View {
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(SocialChatStore.self) private var socialChatStore

    let groupId: UUID
    let member: GroupMemberRow
    let roles: [GroupRoleRow]
    let membership: GroupMembership?
    let isConnected: Bool
    let hideResidentNames: Bool
    let onActionOutcome: (GroupAdminActionOutcome) -> Void

    @State private var selectedRoleIds: Set<UUID>
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    init(
        groupId: UUID,
        member: GroupMemberRow,
        roles: [GroupRoleRow],
        membership: GroupMembership?,
        isConnected: Bool,
        hideResidentNames: Bool = false,
        onActionOutcome: @escaping (GroupAdminActionOutcome) -> Void
    ) {
        self.groupId = groupId
        self.member = member
        self.roles = roles
        self.membership = membership
        self.isConnected = isConnected
        self.hideResidentNames = hideResidentNames
        self.onActionOutcome = onActionOutcome
        self._selectedRoleIds = State(initialValue: member.roleIds)
    }

    private var resolvedMemberName: String {
        hideResidentNames ? "Resident" : member.displayName
    }

    private var canEditRoles: Bool {
        isConnected && !member.isOwner && (membership?.canModifyMemberRoles == true)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(resolvedMemberName)
                        .linkpointFont(.title3, weight: .semibold)
                        .linkpointHeading(.h1)
                    if !member.title.isEmpty {
                        Text(member.title)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if !member.onlineStatus.isEmpty {
                        Text(member.onlineStatus)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if !roles.isEmpty {
                    Text(L10n.Shell.Groups.memberRolesHeading.key)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)

                    ForEach(roles.filter { !$0.isEveryoneRole && !$0.isOwnerRole }) { role in
                        AccessibleSwitchRow(
                            title: role.name,
                            isOn: Binding(
                                get: { selectedRoleIds.contains(role.id) },
                                set: { assigned in
                                    if assigned {
                                        selectedRoleIds.insert(role.id)
                                    } else {
                                        selectedRoleIds.remove(role.id)
                                    }
                                }
                            ),
                            summary: role.title.isEmpty ? nil : role.title,
                            enabled: canEditRoles,
                            accessibilityIdentifier: "group_member_role_toggle_\(role.id.uuidString)"
                        )
                    }

                    if canEditRoles {
                        Button {
                            let added = Array(selectedRoleIds.subtracting(member.roleIds))
                            let removed = Array(member.roleIds.subtracting(selectedRoleIds))
                            let applyChanges = {
                                socialChatStore.updateGroupMemberRoles(
                                    groupId: groupId,
                                    memberId: member.id,
                                    addRoleIds: added,
                                    removeRoleIds: removed
                                ) { outcome in
                                    onActionOutcome(outcome)
                                    if outcome.isSuccess {
                                        dismiss()
                                    }
                                }
                            }
                            if !removed.isEmpty && socialChatStore.signedInAgentId == member.id {
                                pendingDestructiveAction = PendingDestructiveAction(
                                    title: L10n.Shell.Groups.removeOwnRoleTitle.localized(in: locale),
                                    message: L10n.Shell.Groups.removeOwnRoleMessage.localized(in: locale),
                                    confirmLabel: L10n.Shell.Groups.removeOwnRoleConfirm.localized(in: locale),
                                    confirmAccessibilityLabel: L10n.Shell.Groups.removeOwnRoleConfirm.localized(in: locale),
                                    onConfirm: applyChanges
                                )
                            } else {
                                applyChanges()
                            }
                        } label: {
                            Text(L10n.Shell.Groups.saveRoles.key)
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(selectedRoleIds == member.roleIds)
                        .accessibilityIdentifier("group_member_save_roles_button")
                    }
                }

                if !member.isOwner {
                    if membership?.canEjectMembers == true {
                        Button(role: .destructive) {
                            pendingDestructiveAction = PendingDestructiveAction(
                                title: L10n.Shell.Groups.ejectMember.localized(in: locale),
                                message: resolvedMemberName,
                                confirmLabel: L10n.Shell.Groups.ejectMember.localized(in: locale),
                                confirmAccessibilityLabel: "\(L10n.Shell.Groups.ejectMember.localized(in: locale)) \(resolvedMemberName)",
                                onConfirm: {
                                    socialChatStore.ejectGroupMembers(
                                        groupId: groupId,
                                        memberIds: [member.id]
                                    ) { outcome in
                                        onActionOutcome(outcome)
                                        if outcome.isSuccess {
                                            dismiss()
                                        }
                                    }
                                }
                            )
                        } label: {
                            Label(L10n.Shell.Groups.ejectMember.key, systemImage: LinkpointIcons.Avatar.removeBlock.systemName)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!isConnected)
                        .accessibilityIdentifier("group_member_eject_button")
                    }

                    if membership?.canBanMembers == true {
                        Button(role: .destructive) {
                            pendingDestructiveAction = PendingDestructiveAction(
                                title: L10n.Shell.Groups.banMember.localized(in: locale),
                                message: resolvedMemberName,
                                confirmLabel: L10n.Shell.Groups.banMember.localized(in: locale),
                                confirmAccessibilityLabel: "\(L10n.Shell.Groups.banMember.localized(in: locale)) \(resolvedMemberName)",
                                onConfirm: {
                                    socialChatStore.addGroupBans(
                                        groupId: groupId,
                                        residentIds: [member.id],
                                        residentNames: [member.id: member.displayName]
                                    ) { outcome in
                                        onActionOutcome(outcome)
                                        if outcome.isSuccess {
                                            dismiss()
                                        }
                                    }
                                }
                            )
                        } label: {
                            Label(L10n.Shell.Groups.banMember.key, systemImage: LinkpointIcons.Status.doNotDisturb.systemName)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!isConnected)
                        .accessibilityIdentifier("group_member_ban_button")
                    }
                }
            }
            .padding()
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(title: L10n.Shell.Groups.memberDetailsTitle)
        .destructiveConfirmation($pendingDestructiveAction)
        .accessibilityIdentifier("group_member_detail_sheet")
    }
}

// MARK: - Batch Invite Sheet (Up to 100 Residents)

private struct GroupBatchInviteSheet: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(SocialChatStore.self) private var socialChatStore

    let groupId: UUID
    let groupName: String
    let roles: [GroupRoleRow]
    let onCompleted: (GroupAdminActionOutcome) -> Void

    @State private var selectedRoleId: UUID = GroupAdminPowers.everyoneRoleId
    @State private var selectedResidentIds: Set<UUID> = []
    @State private var customUuidInput = ""
    @State private var validationMessage: String?

    private var candidateResidents: [(id: UUID, name: String)] {
        var byId: [UUID: String] = [:]
        for friend in socialChatStore.friendsList {
            byId[friend.id] = friend.name
        }
        for nearby in socialChatStore.nearbyResidents where byId[nearby.id] == nil {
            byId[nearby.id] = nearby.name
        }
        for id in selectedResidentIds where byId[id] == nil {
            byId[id] = socialChatStore.cachedViewerUriAgentNames[id] ?? id.uuidString
        }
        return byId.map { (id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var assignableRoles: [GroupRoleRow] {
        let filtered = roles.filter { !$0.isOwnerRole }
        if filtered.isEmpty {
            return [
                GroupRoleRow(
                    id: GroupAdminPowers.everyoneRoleId,
                    groupId: groupId,
                    name: "Everyone",
                    title: ""
                ),
            ]
        }
        return filtered
    }

    var body: some View {
        VStack(spacing: theme.spacing(.regular)) {
            if let validationMessage {
                // ThemedInline adoption
                // (c1174): batch-invite
                // validation .error
                // assertive, no override,
                // no bottom action;
                // incumbent default
                // .footnote kept explicit
                // (host default
                // .subheadline); no banner
                // identifier existed;
                // horizontal padding kept.
                let batchInvitePlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .error,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: validationMessage,
                    tone: batchInvitePlan.tone,
                    announcementOverride:
                        batchInvitePlan
                        .announcementOverride,
                    font: .footnote
                )
                .linkpointPadding(.horizontal, .regular)
            }

            Text(L10n.Shell.Groups.batchInviteHint.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .linkpointPadding(.horizontal, .regular)

            Picker(L10n.Shell.Groups.selectRoleLabel.key, selection: $selectedRoleId) {
                ForEach(assignableRoles) { role in
                    Text(role.name).tag(role.id)
                }
            }
            .pickerStyle(.menu)
            .linkpointPadding(.horizontal, .regular)
            .accessibilityIdentifier("group_batch_invite_role_picker")

            HStack(spacing: theme.spacing(.cozy)) {
                // Bevel per-field adoption
                // (session 2199): the
                // group batch-invite UUID
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true -- this
                // field has no disabled
                // gate), host on the field
                // control, caption label
                // outside the overlay, per
                // field not to the invite
                // sheet. The s2063 gate
                // keeps non-skeuomorph
                // packs unchanged (host
                // nil on shipped packs,
                // G-544-1); the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding,
                // rounded-border style,
                // identifier and minHeight
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Groups.addResidentUuidPlaceholder.key,
                    text: $customUuidInput,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("group_batch_invite_uuid_field")
                Button(L10n.Shell.Groups.addResidentButton.key) {
                    if let parsed = UUID(uuidString: customUuidInput.trimmingCharacters(in: .whitespacesAndNewlines)) {
                        selectedResidentIds.insert(parsed)
                        customUuidInput = ""
                        validationMessage = nil
                    }
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
                .accessibilityIdentifier("group_batch_invite_add_uuid_button")
            }
            .linkpointPadding(.horizontal, .regular)

            List(candidateResidents, id: \.id) { candidate in
                AccessibleSwitchRow(
                    title: candidate.name,
                    isOn: Binding(
                        get: { selectedResidentIds.contains(candidate.id) },
                        set: { selected in
                            if selected {
                                selectedResidentIds.insert(candidate.id)
                            } else {
                                selectedResidentIds.remove(candidate.id)
                            }
                        }
                    ),
                    enabled: socialChatStore.hasActiveSession,
                    accessibilityIdentifier: GroupRowAccessibilityPolicy.personIdentifier(
                                    prefix: "group_batch_invite_candidate",
                                    personId: candidate.id.uuidString) ?? ""
                )
            }
            .listStyle(.plain)

            Button {
                let ids = Array(selectedResidentIds)
                switch GroupInviteBatchValidation.validate(residentIds: ids) {
                case .invalid(let reason):
                    validationMessage = reason
                case .valid(let validIds):
                    validationMessage = nil
                    socialChatStore.inviteGroupMembers(
                        groupId: groupId,
                        roleId: selectedRoleId,
                        residentIds: validIds
                    ) { outcome in
                        onCompleted(outcome)
                        if outcome.isSuccess {
                            dismiss()
                        } else {
                            validationMessage = outcome.message
                        }
                    }
                }
            } label: {
                Text("\(L10n.Shell.Groups.sendInvites.localized(in: locale)) (\(selectedResidentIds.count))")
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!socialChatStore.hasActiveSession || selectedResidentIds.isEmpty)
            .linkpointPadding(.horizontal, .regular)
            .linkpointPadding(.bottom, .regular)
            .accessibilityIdentifier("group_batch_invite_send_button")
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(title: L10n.Shell.Groups.inviteToGroup)
        .onAppear {
            if let first = assignableRoles.first {
                selectedRoleId = first.id
            }
        }
        .accessibilityIdentifier("group_batch_invite_sheet")
    }
}

// MARK: - Role Editor Sheet

private struct GroupRoleEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore

    let groupId: UUID
    let canEditProperties: Bool
    let canEditAbilities: Bool
    let isConnected: Bool
    let onSaved: (GroupAdminActionOutcome) -> Void

    @State private var draft: GroupRoleDraft
    @State private var validationMessage: String?

    init(
        groupId: UUID,
        initialDraft: GroupRoleDraft,
        canEditProperties: Bool,
        canEditAbilities: Bool,
        isConnected: Bool,
        onSaved: @escaping (GroupAdminActionOutcome) -> Void
    ) {
        self.groupId = groupId
        self.canEditProperties = canEditProperties
        self.canEditAbilities = canEditAbilities
        self.isConnected = isConnected
        self.onSaved = onSaved
        self._draft = State(initialValue: initialDraft)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
                if let validationMessage {
                    // ThemedInline adoption
                    // (s2108): role-editor
                    // validation .error
                    // assertive, no override,
                    // no bottom action;
                    // incumbent default
                    // .footnote kept explicit
                    // (host default
                    // .subheadline); no banner
                    // identifier existed.
                    let roleEditorPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: validationMessage,
                        tone: roleEditorPlan.tone,
                        announcementOverride:
                            roleEditorPlan
                            .announcementOverride,
                        font: .footnote
                    )
                }

                // Bevel per-field adoption
                // (session 2200): the
                // group role name well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled forwarded
                // from canEditProperties
                // && isConnected, matching
                // .disabled(!canEditProperties
                // || !isConnected)), host
                // on the field control,
                // caption label outside
                // the overlay, per field
                // not to the role-editor
                // sheet. The s2063 gate
                // keeps non-skeuomorph
                // packs unchanged (host
                // nil on shipped packs,
                // G-544-1); the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding,
                // rounded-border style,
                // disabled gate,
                // identifier and minHeight
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Groups.roleNamePlaceholder.key,
                    text: $draft.name,
                    bevelEnabled: canEditProperties && isConnected,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                    .textFieldStyle(.roundedBorder)
                    .disabled(!canEditProperties || !isConnected)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("group_role_name_field")

                // Bevel per-field adoption
                // (mirror cycle 1237): the
                // group role title well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled forwarded
                // from canEditProperties
                // && isConnected, matching
                // .disabled(!canEditProperties
                // || !isConnected)), host
                // on the field control,
                // caption label outside
                // the overlay, per field
                // not to the role-editor
                // sheet. The s2063 gate
                // keeps non-skeuomorph
                // packs unchanged (host
                // nil on shipped packs,
                // G-544-1); the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding,
                // rounded-border style,
                // disabled gate,
                // identifier and minHeight
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Groups.roleTitlePlaceholder.key,
                    text: $draft.title,
                    bevelEnabled: canEditProperties && isConnected,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                    .textFieldStyle(.roundedBorder)
                    .disabled(!canEditProperties || !isConnected)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("group_role_title_field")

                // Bevel per-field adoption
                // (session 2201): the
                // group role description
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled forwarded
                // from canEditProperties
                // && isConnected, matching
                // .disabled(!canEditProperties
                // || !isConnected)), host
                // on the field control,
                // caption label outside
                // the overlay, per field
                // not to the role-editor
                // sheet. The s2063 gate
                // keeps non-skeuomorph
                // packs unchanged (host
                // nil on shipped packs,
                // G-544-1); the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding,
                // rounded-border style,
                // disabled gate,
                // identifier and minHeight
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Groups.roleDescriptionPlaceholder.key,
                    text: $draft.description,
                    bevelEnabled: canEditProperties && isConnected,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                    .textFieldStyle(.roundedBorder)
                    .disabled(!canEditProperties || !isConnected)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("group_role_description_field")

                Text(L10n.Shell.Groups.roleAbilitiesHeading.key)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                ForEach(GroupRoleAbilityDescriptor.standardAbilities) { ability in
                    AccessibleSwitchRow(
                        title: ability.name,
                        isOn: Binding(
                            get: { (draft.powers & ability.bit) != 0 },
                            set: { enabled in
                                if enabled {
                                    draft.powers |= ability.bit
                                } else {
                                    draft.powers &= ~ability.bit
                                }
                            }
                        ),
                        summary: ability.summary,
                        enabled: canEditAbilities && isConnected,
                        accessibilityIdentifier: "group_role_ability_\(ability.id)"
                    )
                }

                Button {
                    socialChatStore.saveGroupRole(groupId: groupId, draft: draft) { outcome in
                        onSaved(outcome)
                        if outcome.isSuccess {
                            dismiss()
                        } else {
                            validationMessage = outcome.message
                        }
                    }
                } label: {
                    Text(L10n.Shell.Groups.saveRole.key)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isConnected)
                .accessibilityIdentifier("group_role_save_button")
            }
            .padding()
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(title: draft.isCreate ? L10n.Shell.Groups.createRole : L10n.Shell.Groups.editRole)
        .accessibilityIdentifier("group_role_editor_sheet")
    }
}

// MARK: - Ban Add Sheet

private struct GroupBanAddSheet: View {
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore

    let groupId: UUID
    let groupName: String
    let members: [GroupMemberRow]
    let onCompleted: (GroupAdminActionOutcome) -> Void

    @State private var uuidInput = ""
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    private var candidates: [(id: UUID, name: String)] {
        var byId: [UUID: String] = [:]
        for member in members where !member.isOwner {
            byId[member.id] = member.displayName
        }
        for nearby in socialChatStore.nearbyResidents where byId[nearby.id] == nil {
            byId[nearby.id] = nearby.name
        }
        return byId.map { (id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: theme.spacing(.regular)) {
            HStack(spacing: theme.spacing(.cozy)) {
                // Bevel per-field adoption
                // (session 2202): the
                // group ban UUID well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the ban-add sheet.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding,
                // rounded-border style,
                // identifier and minHeight
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Groups.addResidentUuidPlaceholder.key,
                    text: $uuidInput,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("group_ban_uuid_field")
                Button(role: .destructive) {
                    let trimmed = uuidInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let parsed = UUID(uuidString: trimmed) {
                        stageBan(residentId: parsed, residentName: trimmed)
                    }
                } label: {
                    Text(L10n.Shell.Groups.banMember.key)
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 48)
                .disabled(!socialChatStore.hasActiveSession || UUID(uuidString: uuidInput.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
                .accessibilityIdentifier("group_ban_uuid_submit_button")
            }
            .linkpointPadding(.horizontal, .regular)
            .linkpointPadding(.top, .cozy)

            List(candidates, id: \.id) { candidate in
                HStack {
                    Text(candidate.name)
                        .linkpointFont(.body)
                    Spacer()
                    Button(role: .destructive) {
                        stageBan(residentId: candidate.id, residentName: candidate.name)
                    } label: {
                        Text(L10n.Shell.Groups.banMember.key)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 48)
                    .disabled(!socialChatStore.hasActiveSession)
                }
            }
            .listStyle(.plain)
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(title: L10n.Shell.Groups.banMember)
        .destructiveConfirmation($pendingDestructiveAction)
        .accessibilityIdentifier("group_ban_add_sheet")
    }

    private func stageBan(residentId: UUID, residentName: String) {
        pendingDestructiveAction = PendingDestructiveAction(
            title: L10n.Shell.Groups.banMember.localized(in: locale),
            message: residentName,
            confirmLabel: L10n.Shell.Groups.banMember.localized(in: locale),
            confirmAccessibilityLabel: "\(L10n.Shell.Groups.banMember.localized(in: locale)) \(residentName)",
            onConfirm: {
                socialChatStore.addGroupBans(
                    groupId: groupId,
                    residentIds: [residentId],
                    residentNames: [residentId: residentName]
                ) { outcome in
                    onCompleted(outcome)
                    if outcome.isSuccess {
                        dismiss()
                    }
                }
            }
        )
    }
}

// MARK: - Single-Resident Group Invite Picker Sheet (for ResidentSocialActionsSection)

struct ResidentGroupInvitePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SocialChatStore.self) private var socialChatStore

    let residentId: UUID
    let residentName: String
    var onCompleted: ((GroupAdminActionOutcome) -> Void)?

    @State private var selectedGroupId: UUID?
    @State private var selectedRoleId: UUID = GroupAdminPowers.everyoneRoleId
    @State private var statusFeedback: (message: String, isError: Bool)?

    private var invitableGroups: [GroupMembership] {
        socialChatStore.invitableGroups
    }

    private var availableRoles: [GroupRoleRow] {
        guard let groupId = selectedGroupId else { return [] }
        let roles = (socialChatStore.groupRolesByGroup[groupId] ?? []).filter { !$0.isOwnerRole }
        if roles.isEmpty {
            return [
                GroupRoleRow(
                    id: GroupAdminPowers.everyoneRoleId,
                    groupId: groupId,
                    name: "Everyone",
                    title: ""
                ),
            ]
        }
        return roles
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(residentName)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h1)

                if let statusFeedback {
                    // ThemedInline adoption
                    // (s2109): invite dynamic
                    // error/status -> error
                    // assertive / neutral
                    // polite, no override,
                    // no bottom action;
                    // incumbent default
                    // .footnote kept explicit
                    // (host default
                    // .subheadline); no banner
                    // identifier existed.
                    let invitePlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: statusFeedback.isError
                                ? .error : .status,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: statusFeedback.message,
                        tone: invitePlan.tone,
                        announcementOverride:
                            invitePlan
                            .announcementOverride,
                        font: .footnote
                    )
                }

                if invitableGroups.isEmpty {
                    Text(L10n.Shell.Groups.readOnlyNotice.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Picker(
                        L10n.Shell.Groups.selectGroupLabel.key,
                        selection: Binding(
                            get: { selectedGroupId ?? invitableGroups.first?.id ?? GroupAdminPowers.everyoneRoleId },
                            set: { newId in
                                selectedGroupId = newId
                                selectedRoleId = GroupAdminPowers.everyoneRoleId
                                if socialChatStore.hasActiveSession {
                                    socialChatStore.refreshGroupRoles(groupId: newId)
                                }
                            }
                        )
                    ) {
                        ForEach(invitableGroups) { group in
                            Text(group.name).tag(group.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("resident_invite_group_picker")

                    Picker(L10n.Shell.Groups.selectRoleLabel.key, selection: $selectedRoleId) {
                        ForEach(availableRoles) { role in
                            Text(role.name).tag(role.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("resident_invite_role_picker")

                    Button {
                        guard let groupId = selectedGroupId ?? invitableGroups.first?.id else { return }
                        socialChatStore.inviteGroupMembers(
                            groupId: groupId,
                            roleId: selectedRoleId,
                            residentIds: [residentId]
                        ) { outcome in
                            statusFeedback = (outcome.message, !outcome.isSuccess)
                            onCompleted?(outcome)
                            if outcome.isSuccess {
                                dismiss()
                            }
                        }
                    } label: {
                        Label(L10n.Shell.Groups.sendInvite.key, systemImage: LinkpointIcons.Comms.send.systemName)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!socialChatStore.hasActiveSession)
                    .accessibilityIdentifier("resident_invite_send_button")
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(title: L10n.Shell.Groups.inviteToGroup)
        .onAppear {
            if selectedGroupId == nil, let first = invitableGroups.first {
                selectedGroupId = first.id
                if socialChatStore.hasActiveSession {
                    socialChatStore.refreshGroupRoles(groupId: first.id)
                }
            }
        }
        .accessibilityIdentifier("resident_group_invite_picker_sheet")
    }
}
