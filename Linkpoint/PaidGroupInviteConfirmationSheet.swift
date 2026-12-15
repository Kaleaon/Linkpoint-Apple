// PaidGroupInviteConfirmationSheet.swift — Two-step L$ confirmation sheet for
// paid group invitations, matching `LindenPaymentModal` balance-aware protection.
// Excluded from `LinkpointCore` in `Package.swift` because it uses UIKit-gated
// accessibility and navigation bar modifiers; registered in `project.pbxproj`.

import SwiftUI

/// Confirmation modal presented before accepting any paid `.groupInvite` offer
/// (`fee > 0`), showing the resolved group name, inviter, enrollment fee, and
/// current plus projected post-join L$ balance.
struct PaidGroupInviteConfirmationSheet: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss

    let offer: PendingOfferRow

    private var inviteDetails: (groupId: UUID, fromName: String, text: String, fee: Int)? {
        if case .groupInvite(_, let groupId, let fromName, let text, let fee, _, _, _) = offer {
            return (groupId, fromName, text, fee)
        }
        return nil
    }

    private var resolvedGroupName: String {
        guard let details = inviteDetails else { return GroupInviteNameResolver.fallbackGroupName }
        return socialChatStore.resolveGroupName(for: details.groupId, inviteText: details.text)
    }

    private var inviterDisplayName: String {
        guard let details = inviteDetails, !details.fromName.isEmpty else { return "Unknown" }
        return details.fromName
    }

    private var fee: Int {
        inviteDetails?.fee ?? 0
    }

    private var inviteMessage: String {
        inviteDetails?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var confirmButtonLabel: String {
        L10n.Shell.Groups.confirmPayFee.formatted(in: locale, ["fee": "\(fee)"])
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.Shell.Groups.paidInviteHeading.key)
                        .linkpointFont(.subheadline)
                        .bold()
                        .linkpointHeading(.h2)

                    confirmationRow(
                        label: L10n.Shell.Groups.paidInviteGroupLabel.localized(in: locale),
                        value: resolvedGroupName
                    )
                    confirmationRow(
                        label: L10n.Shell.Groups.paidInviteInviterLabel.localized(in: locale),
                        value: inviterDisplayName
                    )
                    confirmationRow(
                        label: L10n.Shell.Groups.paidInviteFeeLabel.localized(in: locale),
                        value: "L$\(fee)",
                        spokenValue: "\(fee) Linden dollars",
                        emphasize: true
                    )
                    confirmationRow(
                        label: L10n.Shell.Groups.paidInviteCurrentBalanceLabel.localized(in: locale),
                        value: commerceInventoryStore.lindenBalance.map { "L$ \($0)" } ?? "L$ —",
                        spokenValue: commerceInventoryStore.lindenBalance.map { "\($0) Linden dollars" } ?? "Balance unavailable"
                    )
                    confirmationRow(
                        label: L10n.Shell.Groups.paidInviteBalanceAfterLabel.localized(in: locale),
                        value: commerceInventoryStore.lindenBalance.map { "L$ \($0 - fee)" } ?? "L$ —",
                        spokenValue: commerceInventoryStore.lindenBalance.map { "\($0 - fee) Linden dollars" } ?? "Balance unavailable"
                    )
                    if !inviteMessage.isEmpty {
                        confirmationRow(
                            label: L10n.Shell.Groups.paidInviteMessageLabel.localized(in: locale),
                            value: inviteMessage
                        )
                    }
                }
                .padding(14)
                .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("paid_group_invite_confirmation_summary")

                Spacer()

                HStack(spacing: 12) {
                    Button(L10n.Common.cancel.key) {
                        socialChatStore.cancelPendingPaidOffer()
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityIdentifier("paid_group_invite_cancel_button")

                    Button(confirmButtonLabel) {
                        socialChatStore.confirmPendingPaidOffer()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityIdentifier("paid_group_invite_confirm_button")
                }
            }
            .padding(16)
            .background(theme.scheme.background.color)
            .navigationTitle(L10n.Shell.Groups.paidInviteTitle.key)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
        .accessibilityIdentifier("paid_group_invite_confirmation_sheet")
        .onChange(of: socialChatStore.pendingPaidOfferConfirmation) { _, current in
            if current?.id != offer.id {
                dismiss()
            }
        }
    }

    private func confirmationRow(
        label: String,
        value: String,
        spokenValue: String? = nil,
        emphasize: Bool = false
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .linkpointFont(emphasize ? .headline : .body)
                .bold(emphasize)
                .multilineTextAlignment(.trailing)
                .lineLimit(3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(spokenValue ?? value)")
    }
}

/// Shared view modifier mounted on both `SessionShellContainer` (`inDrawer: false`)
/// and `NotificationCenterDrawerView` (`inDrawer: true`) so paid group invite
/// confirmation sheets present reliably without SwiftUI stacked-sheet conflicts.
struct PaidGroupInviteConfirmationSheetModifier: ViewModifier {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    let isPresentedInDrawer: Bool

    private var activeOfferBinding: Binding<PendingOfferRow?> {
        Binding(
            get: {
                let shouldPresentHere = isPresentedInDrawer
                    ? socialChatStore.showingNotificationDrawer
                    : !socialChatStore.showingNotificationDrawer
                return shouldPresentHere ? socialChatStore.pendingPaidOfferConfirmation : nil
            },
            set: { offer in
                if offer == nil {
                    socialChatStore.cancelPendingPaidOffer()
                }
            }
        )
    }

    func body(content: Content) -> some View {
        content.sheet(item: activeOfferBinding) { offer in
            PaidGroupInviteConfirmationSheet(offer: offer)
                .environment(socialChatStore)
                .environment(commerceInventoryStore)
        }
    }
}

extension View {
    /// Presents `PaidGroupInviteConfirmationSheet` for `SocialChatStore.pendingPaidOfferConfirmation`.
    func paidGroupInviteConfirmationSheet(inDrawer: Bool = false) -> some View {
        modifier(PaidGroupInviteConfirmationSheetModifier(isPresentedInDrawer: inDrawer))
    }
}
