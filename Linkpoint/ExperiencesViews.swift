// ExperiencesViews.swift — Tabbed Avatar Experiences manager (`MoreScreen.experiences`)
// and Experience Profile inspection sheet (`secondlife:///app/experience/<uuid>/profile`,
// script permission inline inspection, and parcel Experience row inspection).
//
// Excluded from `Package.swift` (app-only SwiftUI view using `#if canImport(UIKit)`
// accessibility modifiers from `AccessibleControls.swift`), registered in
// `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`.

import SwiftUI

/// Identifiable wrapper so SwiftUI `.sheet(item:)` can present an Experience
/// Profile sheet from a raw `UUID`.
struct ExperienceProfileSheetTarget: Identifiable, Equatable {
    let id: UUID
}

// MARK: - Avatar Experiences Hub View

/// Tabbed Avatar Experiences manager mirroring Firestorm's `LLFloaterExperiences`
/// across Allowed, Blocked, Search, Admin, Contributor, and Owned lists.
struct ExperiencesHubView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(ExperienceCacheStore.self) private var experienceStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore

    @State private var selectedTab: ExperienceListTab = .allowed
    @State private var searchQuery = ""
    @State private var inspectedExperience: ExperienceProfileSheetTarget?

    var body: some View {
        VStack(spacing: 0) {
            if experienceStore.capabilityAvailability != .available {
                unavailableNotice
            } else {
                tabSelector
                Divider()
                tabContent
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            verbatimTitle: MoreScreen.experiences.localizedLabel(in: locale),
            showsDismissButton: true
        )
        .sheet(item: $inspectedExperience) { target in
            ExperienceProfileSheetView(experienceId: target.id)
        }
        .task(id: selectedTab) {
            if selectedTab != .search {
                await experienceStore.refreshTab(selectedTab)
            }
        }
        .onChange(of: lifecycleStore.sessionCapabilities) { _, _ in
            if selectedTab != .search {
                Task { await experienceStore.refreshTab(selectedTab) }
            }
        }
        .accessibilityIdentifier("experiences_hub_view")
    }

    private var unavailableNotice: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .linkpointFont(.title2)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .accessibilityHidden(true)
                    Text(LandExperiencesPolicy.resolve(
                        key: LandExperiencesPolicy.unsupportedTitleKey,
                        localized: { AppLocalization.string($0, locale: locale) }
                    ))
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)
                }
                Text(LandExperiencesPolicy.resolve(
                    key: LandExperiencesPolicy.unsupportedBodyKey,
                    localized: { AppLocalization.string($0, locale: locale) }
                ))
                .linkpointFont(.body)
                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("experiences_unavailable_notice")
    }

    private var tabSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ExperienceListTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        selectedTab = tab
                    } label: {
                        Text(tab.title)
                            .linkpointFont(.subheadline, weight: isSelected ? .semibold : .regular)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(
                                isSelected
                                    ? theme.scheme.primary.color
                                    : theme.scheme.surfaceContainer.color,
                                in: Capsule()
                            )
                            .foregroundStyle(
                                isSelected
                                    ? theme.scheme.onPrimary.color
                                    : theme.scheme.onSurface.color
                            )
                    }
                    .buttonStyle(.linkpointFocusableCapsule)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("experiences_tab_\(tab.rawValue)")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        List {
            if selectedTab == .search {
                Section {
                    HStack(spacing: 8) {
                        AccessibleLabeledTextField(
                            L10n.Common.search.localized(in: locale),
                            text: $searchQuery,
                            accessibilityIdentifier: "experiences_search_field"
                        )
                        // Bevel per-field adoption
                        // (s2149): the experiences
                        // search well takes the
                        // s2066 text-field bevel
                        // host (sunken, rimless,
                        // enabled forwarded --
                        // this field is never
                        // disabled; only the
                        // Search button gates on
                        // capability and a
                        // non-empty query),
                        // following s2138-s2148
                        // and c1201-c1206.
                        // Applied on the field
                        // itself so the overlay
                        // matches the well, with
                        // the Search button
                        // outside it. The s2063
                        // gate keeps every
                        // non-skeuomorph pack on
                        // the existing well
                        // unchanged; the overlay
                        // is decorative and
                        // hit-test-transparent, so
                        // entry, search, and the
                        // touch target are
                        // untouched. Corner is
                        // the pack cornerSmall
                        // floored at 8 pt, 0 when
                        // the pack geometry is
                        // rectangular.
                        .textFieldWellBevelHost(
                            enabled: true,
                            isRectangular: theme.layout.cornerSmall == 0,
                            cornerSmallPt: theme.layout.cornerSmall)
                        Button {
                            Task { await experienceStore.search(query: searchQuery) }
                        } label: {
                            Text(L10n.Common.search.key)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(
                            !experienceStore.hasFindByNameCapability
                                || searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                        .accessibilityIdentifier("experiences_search_button")
                    }
                }
            }

            if let error = experienceStore.errorMessage
                ?? experienceStore.errorMessageKey.map({
                    AppLocalization.string($0, locale: locale)
                }), !error.isEmpty {
                Section {
                    Text(error)
                        .linkpointFont(.footnote)
                        .foregroundStyle(theme.scheme.error.color)
                        .linkpointPoliteStatus(error)
                }
            }

            if let status = experienceStore.statusMessage, !status.isEmpty {
                Section {
                    Text(status)
                        .linkpointFont(.footnote)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .linkpointPoliteStatus(status)
                }
            }

            if experienceStore.isLoading {
                Section {
                    AccessibleLoadingRow(
                        LandExperiencesPolicy.resolve(
                            key: LandExperiencesPolicy.loadingKey,
                            localized: { AppLocalization.string($0, locale: locale) }
                        )
                    )
                }
            } else {
                let ids = experienceStore.experienceIds(for: selectedTab)
                if ids.isEmpty {
                    Section {
                        Text(emptyMessage(for: selectedTab))
                            .linkpointFont(.body)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    }
                } else {
                    Section {
                        ForEach(ids, id: \.self) { id in
                            experienceRow(for: id)
                        }
                    }
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
    }

    private func experienceRow(for id: UUID) -> some View {
        let profile = experienceStore.profile(for: id)
        let permission = experienceStore.permissionState(for: id)
        return Button {
            inspectedExperience = ExperienceProfileSheetTarget(id: id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .foregroundStyle(theme.scheme.primary.color)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile?.displayName ?? id.uuidString)
                        .linkpointFont(.body, weight: .semibold)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .lineLimit(1)
                    if let description = profile?.description, !description.isEmpty {
                        Text(description)
                            .linkpointFont(.footnote)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                            .lineLimit(2)
                    }
                    HStack(spacing: 8) {
                        if let maturity = profile?.maturity, maturity != .unknown {
                            Text(maturity.displayLabel)
                                .linkpointFont(.caption)
                                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        }
                        if permission != .none {
                            Text(permission.displayLabel)
                                .linkpointFont(.caption, weight: .semibold)
                                .foregroundStyle(
                                    permission == .allowed
                                        ? theme.scheme.primary.color
                                        : theme.scheme.error.color
                                )
                        }
                    }
                }
                Spacer()
                Image(systemName: "info.circle")
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.linkpointFocusableRectangle)
        .accessibilityIdentifier(
            GroupRowAccessibilityPolicy.entityIdentifier(
                prefix: "experience_row",
                entityId: id.uuidString.lowercased()) ?? "")
    }

    private func emptyMessage(for tab: ExperienceListTab) -> String {
        switch tab {
        case .allowed:
            return "No allowed Experiences yet."
        case .blocked:
            return "No blocked Experiences."
        case .search:
            return searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Search for a Second Life Experience by name."
                : "No Experiences matched your search."
        case .admin:
            return "You are not an administrator for any Experiences."
        case .contributor:
            return "You are not a contributor for any Experiences."
        case .owned:
            return "You do not own any Experiences."
        }
    }
}

// MARK: - Experience Profile Sheet View

/// Experience Profile sheet displaying metadata from `GetExperiences`
/// (title, description, owner, group, maturity rating) and Allow / Forget / Block
/// actions backed by `AgentExperiences`.
struct ExperienceProfileSheetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(ExperienceCacheStore.self) private var experienceStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(TeleportStore.self) private var teleportStore

    let experienceId: UUID
    var onDismissOverride: (() -> Void)?

    @State private var isHydrating = false
    @State private var localStatusMessage: String?

    private var profile: ExperienceProfile? {
        experienceStore.profile(for: experienceId)
    }

    private var permissionState: ExperiencePermissionState {
        experienceStore.permissionState(for: experienceId)
    }

    private var ownerDisplayName: String? {
        guard let ownerId = profile?.ownerId else { return nil }
        return ViewerUriRouter.cachedResidentName(
            for: ownerId,
            socialChatStore: socialChatStore
        ) ?? ownerId.uuidString
    }

    private var groupDisplayName: String? {
        guard let groupId = profile?.groupId else { return nil }
        return ViewerUriRouter.cachedGroupName(
            for: groupId,
            socialChatStore: socialChatStore,
            teleportStore: teleportStore
        ) ?? groupId.uuidString
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection
                if isHydrating, profile == nil {
                    AccessibleLoadingRow(
                        LandExperiencesPolicy.resolve(
                            key: LandExperiencesPolicy.loadingKey,
                            localized: { AppLocalization.string($0, locale: locale) }
                        )
                    )
                }
                metadataSection
                actionsSection
                feedbackSection
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            verbatimTitle: profile?.displayName ?? "Experience Profile",
            showsDismissButton: true,
            onDismiss: {
                onDismissOverride?()
                dismiss()
            }
        )
        .task(id: experienceId) {
            isHydrating = true
            _ = await experienceStore.fetchProfile(id: experienceId)
            isHydrating = false
        }
        .accessibilityIdentifier("experience_profile_sheet")
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(profile?.displayName ?? experienceId.uuidString)
                .linkpointFont(.title2, weight: .semibold)
                .linkpointHeading(.h2)
            HStack(spacing: 10) {
                Text(profile?.maturity.displayLabel ?? ExperienceMaturity.unknown.displayLabel)
                    .linkpointFont(.caption, weight: .semibold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(theme.scheme.surfaceContainer.color, in: Capsule())
                Text(permissionState.displayLabel)
                    .linkpointFont(.caption, weight: .semibold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        (permissionState == .blocked
                            ? theme.scheme.error.color
                            : theme.scheme.primary.color).opacity(0.14),
                        in: Capsule()
                    )
            }
        }
    }

    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let description = profile?.description, !description.isEmpty {
                Text(description)
                    .linkpointFont(.body)
            }
            LabeledContent(L10n.Shell.Experiences.fieldExperienceId.localized(in: locale), value: experienceId.uuidString)
                .linkpointFont(.footnote)
                .textSelection(.enabled)
            if let owner = ownerDisplayName {
                LabeledContent(L10n.Shell.Experiences.fieldOwner.localized(in: locale), value: owner)
                    .linkpointFont(.body)
            }
            if let group = groupDisplayName {
                LabeledContent(L10n.Shell.Experiences.fieldGroup.localized(in: locale), value: group)
                    .linkpointFont(.body)
            }
            if let profile {
                LabeledContent(L10n.Shell.Experiences.fieldMaturity.localized(in: locale), value: profile.maturity.displayLabel)
                    .linkpointFont(.body)
                if let slurl = profile.slurl, !slurl.isEmpty {
                    LabeledContent(L10n.Shell.Experiences.fieldLocation.localized(in: locale), value: slurl)
                        .linkpointFont(.footnote)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.scheme.surfaceContainer.color, in: RoundedRectangle(cornerRadius: 12))
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !experienceStore.hasAgentExperiencesCapability {
                Text(L10n.Shell.Experiences.agentActionsUnavailable.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            }
            HStack(spacing: 10) {
                Button {
                    Task { await performAction(.allow) }
                } label: {
                    Text(L10n.Shell.Experiences.actionAllow.key)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    !experienceStore.hasAgentExperiencesCapability
                        || experienceStore.isUpdatingPermission
                        || permissionState == .allowed
                )
                .accessibilityIdentifier("experience_profile_allow_button")

                Button {
                    Task { await performAction(.forget) }
                } label: {
                    Text(L10n.Shell.Experiences.actionForget.key)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(
                    !experienceStore.hasAgentExperiencesCapability
                        || experienceStore.isUpdatingPermission
                        || permissionState == .none
                )
                .accessibilityIdentifier("experience_profile_forget_button")

                Button(role: .destructive) {
                    Task { await performAction(.block) }
                } label: {
                    Text(L10n.Shell.Experiences.actionBlock.key)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(
                    !experienceStore.hasAgentExperiencesCapability
                        || experienceStore.isUpdatingPermission
                        || permissionState == .blocked
                )
                .accessibilityIdentifier("experience_profile_block_button")
            }
        }
    }

    @ViewBuilder
    private var feedbackSection: some View {
        if let message = localStatusMessage
            ?? experienceStore.errorMessage
            ?? experienceStore.errorMessageKey.map({
                AppLocalization.string($0, locale: locale)
            }), !message.isEmpty {
            Text(message)
                .linkpointFont(.footnote)
                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                .linkpointPoliteStatus(message)
                .accessibilityIdentifier("experience_profile_status")
        }
    }

    private func performAction(_ action: AgentExperienceAction) async {
        let succeeded = await experienceStore.setAgentPermission(id: experienceId, action: action)
        if succeeded {
            localStatusMessage = experienceStore.statusMessage
        } else {
            localStatusMessage = experienceStore.errorMessage
                ?? experienceStore.errorMessageKey.map {
                    AppLocalization.string($0, locale: locale)
                }
        }
    }
}
