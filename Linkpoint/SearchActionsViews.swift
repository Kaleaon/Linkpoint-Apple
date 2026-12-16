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

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                headerCard
                if isLoadingDetails {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Loading group details...")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Loading group details")
                } else if let detailErrorMessage, !detailErrorMessage.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(detailErrorMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        if let onRetryDetails {
                            Button("Retry", action: onRetryDetails)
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
                if let statusMessage, !statusMessage.isEmpty {
                    Text(statusMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Status: \(statusMessage)")
                }
                Spacer(minLength: 0)
                actionRow
            }
            .padding(16)
            .linkpointScreenSurface()
            .linkpointFont(.body)
            .frame(maxHeight: SearchActionsPolicy
                .groupModalScrollMaxHeightPt + 160)
            .navigationTitle(SearchActionsPolicy.groupTitle(profile))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: onDismiss)
                        .frame(minHeight: SearchActionsPolicy
                            .actionMinHeightPt)
                }
            }
        }
        .accessibilityIdentifier(SearchActionsPolicy.groupDialogTag)
    }

    private var headerCard: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8)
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
                    in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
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
                        == .tertiary ? Color.orange : Color.accentColor
                )
                .accessibilityHidden(true)
            Text(SearchActionsPolicy.feeBannerText(
                profile,
                needsFeeConfirmation: needsFeeConfirmation
            ))
            .linkpointFont(.subheadline)
            .foregroundStyle(needsFeeConfirmation
                ? Color.orange : Color.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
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
            } else if !profile.openEnrollment {
                Button(SearchActionsPolicy.inviteOnlyLabel) {}
                    .buttonStyle(.bordered)
                    .disabled(true)
                    .frame(minHeight: SearchActionsPolicy
                        .actionMinHeightPt)
                    .accessibilityIdentifier(
                        SearchActionsPolicy.groupInviteOnlyTag
                    )
            } else if needsFeeConfirmation {
                Button("Cancel", action: onCancelFeeConfirmation)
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
                    .disabled(isLoadingDetails || !canAttemptJoin)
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
