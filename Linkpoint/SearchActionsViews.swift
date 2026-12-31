// Linkpoint for iOS — grid-search group modal + result card
// (mirror cycle 464, Android PR #118 group-modal alignment).
//
// Android GridSearchScreen group dialog translated to iOS
// parameters: a SwiftUI sheet (touch, single window, safe
// areas), semantic system colours, 48pt action targets
// (Android 48dp kept; above the 44pt iOS floor). FlowRow
// button wrap -> LazyVGrid adaptive columns.
//
// HONEST WIRING: iOS has no GridSearchScreen surface and no
// base requestGroupProfileAsync / joinGroup / knownName /
// insignia texture verbs yet (U-67, cycle 433). This view is
// callback-driven: the caller supplies the profile snapshot
// (founderId nil = Android NULL_UUID) and join/founder/leave
// actions; nothing is joined, left or fetched here.
// Teleports launched from search dialogs must run on the
// host scope so sheet dismissal does not cancel them
// (SearchActionsPolicy.teleportLaunchScope).
// UNVERIFIED-ON-APPLE: no Xcode here.

import SwiftUI

/// Group detail sheet: insignia/role header card, CHARTER
/// section, fee banner, Founder Profile / join / leave row.
struct GridSearchGroupModalView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    let profile: SearchActionsPolicy.GroupModalProfile
    let isMember: Bool
    let needsFeeConfirmation: Bool
    let founderKnownName: String?
    let onFounderProfile: (UUID, String) -> Void
    let onJoin: () -> Void
    let onConfirmJoin: () -> Void
    let onCancelFeeConfirmation: () -> Void
    let onActivateTag: () -> Void
    let onGroupChat: () -> Void
    let onDismiss: () -> Void
    var statusMessage: String?
    var isLoadingDetails: Bool = false
    var detailErrorMessage: String?
    var onRetryDetails: (() -> Void)?
    var canAttemptJoin: Bool = true
    var isLoadingProfile: Bool = false
    var joinDisabled: Bool = false

    private var isLoadingGroupDetails: Bool {
        isLoadingDetails || isLoadingProfile
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerCard
            if isLoadingGroupDetails {
                AccessibleLoadingStateView("Loading group details…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            } else {
                if let detailErrorMessage, !detailErrorMessage.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(detailErrorMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        if let onRetryDetails {
                            Button(L10n.Common.retry.key, action: onRetryDetails)
                                .buttonStyle(.bordered)
                                .frame(minHeight: SearchActionsPolicy.actionMinHeightPt)
                                .accessibilityIdentifier("grid_search_group_retry")
                        }
                    }
                }
                charterSection
                if SearchActionsPolicy.feeBannerVisible(
                    profile, isMember: isMember
                ) {
                    feeBanner
                }
            }
            if let statusMessage, !statusMessage.isEmpty {
                Text(statusMessage)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L10n.Shell.Ui.status.formatted(in: locale, ["v1": "\(statusMessage)"]))
            }
            Spacer(minLength: 0)
            actionRow
        }
        .padding(16)
        .linkpointFont(.body)
        .frame(maxHeight: SearchActionsPolicy
            .groupModalScrollMaxHeightPt + 160)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.close.key, action: onDismiss)
                    .frame(minHeight: SearchActionsPolicy
                        .actionMinHeightPt)
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: SearchActionsPolicy.groupTitle(profile),
            showsDismissButton: false
        )
        .accessibilityIdentifier(SearchActionsPolicy.groupDialogTag)
    }

    private var headerCard: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                .fill(Color.secondary.opacity(0.2))
                .frame(width: SearchActionsPolicy.insigniaSizePt,
                       height: SearchActionsPolicy.insigniaSizePt)
                .overlay {
                    Image(systemName: "person.3.fill")
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel(SearchActionsPolicy
                    .insigniaContentDescription(profile))
            VStack(alignment: .leading, spacing: 2) {
                Text(SearchActionsPolicy.memberTitleLine(profile))
                    .linkpointFont(.body)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(SearchActionsPolicy.rolesLine(profile))
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(SearchActionsPolicy.insigniaCardPaddingPt)
        .background(Color.secondary.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
        }
    }

    private var charterSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(SearchActionsPolicy.charterHeading)
                .linkpointFont(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            Text(SearchActionsPolicy.charterText(profile))
                .linkpointFont(.body)
            Text(SearchActionsPolicy.groupSubtitle(profile))
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var feeBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .linkpointFont(CGFloat(SearchActionsPolicy
                        .feeBannerIconSizePt))
                .foregroundStyle(
                    SearchActionsPolicy.feeBannerTint(
                        needsFeeConfirmation: needsFeeConfirmation
                    )
                        == .tertiary ? theme.extra.warn.color : Color.accentColor
                )
                .accessibilityHidden(true)
            Text(SearchActionsPolicy.feeBannerText(
                profile,
                needsFeeConfirmation: needsFeeConfirmation
            ))
            .linkpointFont(.subheadline)
            .foregroundStyle(needsFeeConfirmation
                ? theme.extra.warn.color : Color.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
        }
    }

    private var actionRow: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 140), spacing: 8)],
            alignment: .trailing, spacing: 8
        ) {
            if SearchActionsPolicy.founderButtonVisible(
                   profile,
                   needsFeeConfirmation: needsFeeConfirmation
               ),
               let founderId = profile.founderId {
                Button(SearchActionsPolicy.founderButtonLabel) {
                    onFounderProfile(
                        founderId,
                        SearchActionsPolicy.founderDisplayName(
                            knownName: founderKnownName
                        )
                    )
                }
                .buttonStyle(.bordered)
                .frame(minHeight: SearchActionsPolicy
                    .actionMinHeightPt)
                .accessibilityIdentifier(
                    SearchActionsPolicy.groupFounderProfileTag
                )
            }
            if isMember {
                Button(SearchActionsPolicy.activateTagLabel,
                       action: onActivateTag)
                    .buttonStyle(.bordered)
                    .frame(minHeight: SearchActionsPolicy
                        .actionMinHeightPt)
                    .accessibilityIdentifier(
                        SearchActionsPolicy.groupActivateTag
                    )
                Button(SearchActionsPolicy.groupChatLabel,
                       action: onGroupChat)
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: SearchActionsPolicy
                        .actionMinHeightPt)
                    .accessibilityIdentifier(
                        SearchActionsPolicy.groupChatTag
                    )
            } else if !isLoadingProfile, !profile.openEnrollment {
                Button(SearchActionsPolicy.inviteOnlyLabel) {}
                    .buttonStyle(.bordered)
                    .disabled(true)
                    .frame(minHeight: SearchActionsPolicy
                        .actionMinHeightPt)
                    .accessibilityIdentifier(
                        SearchActionsPolicy.groupInviteOnlyTag
                    )
            } else if needsFeeConfirmation {
                Button(L10n.Common.cancel.key, action: onCancelFeeConfirmation)
                    .buttonStyle(.bordered)
                    .frame(minHeight: SearchActionsPolicy
                        .actionMinHeightPt)
                Button(SearchActionsPolicy.confirmJoinLabel(profile),
                       action: onConfirmJoin)
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: SearchActionsPolicy
                        .actionMinHeightPt)
                    .accessibilityIdentifier(
                        SearchActionsPolicy.groupJoinConfirmTag
                    )
            } else {
                Button(SearchActionsPolicy.joinLabel(profile),
                       action: onJoin)
                    .buttonStyle(.borderedProminent)
                    .disabled(isLoadingGroupDetails || joinDisabled || !canAttemptJoin)
                    .frame(minHeight: SearchActionsPolicy
                        .actionMinHeightPt)
                    .accessibilityIdentifier(
                        SearchActionsPolicy.groupJoinTag
                    )
            }
        }
    }
}

/// Search result card action button: 48pt minimum height
/// (Android SearchResultCard 40dp -> 48dp in PR #118).
struct SearchResultActionButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(label, action: action)
            .buttonStyle(.bordered)
            .frame(minHeight: SearchActionsPolicy.actionMinHeightPt)
    }
}

/// Horizontal chip bar for Area Search distance filtering (`Region`, `256 m`, `512 m`).
/// Defaults to `.region` (`.infinity`) so 4096 m skyboxes and high-altitude avatars appear immediately.
struct AreaSearchRangeFilterBar: View {
    @Environment(\.linkpointTheme) private var theme
    @Binding var selection: AreaSearchRangeFilter

    var body: some View {
        HStack(spacing: 8) {
            ForEach(AreaSearchRangeFilter.allCases) { filter in
                let isSelected = selection == filter
                Button {
                    selection = filter
                } label: {
                    Text(filter.chipLabel)
                        .linkpointFont(.subheadline)
                        .fontWeight(isSelected ? .semibold : .regular)
                        .frame(maxWidth: .infinity, minHeight: SearchActionsPolicy.actionMinHeightPt)
                        .background(
                            isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                                .stroke(
                                    isSelected ? Color.accentColor : Color.secondary.opacity(0.30),
                                    lineWidth: isSelected ? 1.5 : 1
                                )
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(filter.accessibilityLabel)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .accessibilityIdentifier("area_search_range_\(filter.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AreaSearchRangeModel.rangeFilterGroupLabel)
    }
}

/// Area Search result row showing name, owner/ID, distance + rounded `(x, y, z)` coordinates,
/// sale price or kind badge, an optional one-tap Focus camera button when coordinates are valid,
/// a one-tap Teleport button (omitted for the local avatar), and a capability-gated row action menu
/// (Touch, Buy, Take, Take Copy, Derender, Blacklist, Delete).
struct AreaSearchResultRowView: View {
    let displayName: String
    let secondaryText: String?
    let distanceAndCoordinates: String?
    let badgeText: String
    let isForSale: Bool
    let teleportAvailability: AreaSearchTeleportAvailability
    var actionAvailability: AreaSearchRowActionAvailability = .none
    let onInspect: () -> Void
    let onFocus: (() -> Void)?
    let onTeleport: () -> Void
    var onTouch: (() -> Void)?
    var onBuy: (() -> Void)?
    var onTake: (() -> Void)?
    var onTakeCopy: (() -> Void)?
    var onDerender: (() -> Void)?
    var onDerenderBlacklist: (() -> Void)?
    var onDelete: (() -> Void)?

    init(
        displayName: String,
        secondaryText: String?,
        distanceAndCoordinates: String?,
        badgeText: String,
        isForSale: Bool,
        teleportAvailability: AreaSearchTeleportAvailability,
        actionAvailability: AreaSearchRowActionAvailability = .none,
        onInspect: @escaping () -> Void,
        onFocus: (() -> Void)? = nil,
        onTeleport: @escaping () -> Void,
        onTouch: (() -> Void)? = nil,
        onBuy: (() -> Void)? = nil,
        onTake: (() -> Void)? = nil,
        onTakeCopy: (() -> Void)? = nil,
        onDerender: (() -> Void)? = nil,
        onDerenderBlacklist: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil
    ) {
        self.displayName = displayName
        self.secondaryText = secondaryText
        self.distanceAndCoordinates = distanceAndCoordinates
        self.badgeText = badgeText
        self.isForSale = isForSale
        self.teleportAvailability = teleportAvailability
        self.actionAvailability = actionAvailability
        self.onInspect = onInspect
        self.onFocus = onFocus
        self.onTeleport = onTeleport
        self.onTouch = onTouch
        self.onBuy = onBuy
        self.onTake = onTake
        self.onTakeCopy = onTakeCopy
        self.onDerender = onDerender
        self.onDerenderBlacklist = onDerenderBlacklist
        self.onDelete = onDelete
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: onInspect) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayName)
                            .linkpointFont(.body)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if let secondaryText, !secondaryText.isEmpty {
                            Text(secondaryText)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let distanceAndCoordinates, !distanceAndCoordinates.isEmpty {
                            Text(distanceAndCoordinates)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(badgeText)
                        .linkpointFont(.caption)
                        .foregroundStyle(isForSale ? Color.accentColor : .secondary)
                        .lineLimit(1)
                }
                .frame(minHeight: SearchActionsPolicy.actionMinHeightPt)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let onFocus {
                Button(action: onFocus) {
                    Label(AreaSearchRangeModel.focusButtonLabel, systemImage: "viewfinder")
                        .linkpointFont(.caption)
                        .labelStyle(.titleAndIcon)
                        .padding(.horizontal, 10)
                        .frame(minHeight: SearchActionsPolicy.actionMinHeightPt)
                }
                .buttonStyle(.bordered)
                .tint(Color.accentColor)
                .accessibilityLabel(
                    AreaSearchRangeModel.focusButtonAccessibilityLabel(for: displayName)
                )
                .accessibilityIdentifier("area_search_focus_button")
            }

            if teleportAvailability.isVisible {
                Button(action: onTeleport) {
                    Label(AreaSearchRangeModel.teleportButtonLabel, systemImage: "location.fill")
                        .linkpointFont(.caption)
                        .labelStyle(.titleAndIcon)
                        .padding(.horizontal, 10)
                        .frame(minHeight: SearchActionsPolicy.actionMinHeightPt)
                }
                .buttonStyle(.bordered)
                .tint(teleportAvailability.isAllowed ? Color.accentColor : Color.secondary)
                .accessibilityLabel(
                    AreaSearchRangeModel.teleportButtonAccessibilityLabel(for: displayName)
                )
                .accessibilityIdentifier("area_search_teleport_button")
            }

            if actionAvailability.hasMenu {
                rowActionMenu
            }
        }
    }

    private var rowActionMenu: some View {
        Menu {
            if !actionAvailability.isAvatar {
                if let onTouch {
                    Button(action: onTouch) {
                        Label(L10n.Shell.Docked.touch.key, systemImage: "hand.tap")
                    }
                }
                if isForSale, let onBuy {
                    Button(action: onBuy) {
                        Label(L10n.Shell.Docked.areaBuyAction.key, systemImage: "cart")
                    }
                }
                if let onTake {
                    Button(action: onTake) {
                        Label(L10n.Shell.Docked.takeObject.key, systemImage: "tray.and.arrow.down")
                    }
                }
                if let onTakeCopy {
                    Button(action: onTakeCopy) {
                        Label(L10n.Shell.Docked.takeObjectCopy.key, systemImage: "doc.on.doc")
                    }
                }
            }
            if onDerender != nil || onDerenderBlacklist != nil {
                if !actionAvailability.isAvatar {
                    Divider()
                }
                if let onDerender {
                    Button(action: onDerender) {
                        Label(L10n.Shell.Ui.derender.key, systemImage: "eye.slash")
                    }
                }
                if let onDerenderBlacklist {
                    Button(role: .destructive, action: onDerenderBlacklist) {
                        Label(L10n.Shell.Ui.blacklist.key, systemImage: "eye.slash.fill")
                    }
                }
            }
            if !actionAvailability.isAvatar, let onDelete {
                Divider()
                Button(role: .destructive, action: onDelete) {
                    Label(L10n.Shell.Docked.deleteObject.key, systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .linkpointFont(.body)
                .frame(minWidth: SearchActionsPolicy.actionMinHeightPt, minHeight: SearchActionsPolicy.actionMinHeightPt)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("\(L10n.Shell.Docked.areaRowActions.localized(in: .current)): \(displayName)")
        .accessibilityIdentifier("area_search_row_actions_menu")
    }
}
