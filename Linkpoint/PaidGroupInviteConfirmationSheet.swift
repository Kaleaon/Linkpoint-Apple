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
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    let offer: PendingOfferRow

    @State private var spendGuardrailConfig = LindenSpendGuardrailConfig()
    @State private var spendGuardrailAcknowledged = false
    @State private var showingSpendGuardrails = false
    @State private var submitting = false
    @State private var submissionError: String?
    @State private var browserTripOutstanding = false
    @State private var lindeXQuoteState: LindeXQuoteState = .idle
    @State private var spendGate = LindenSpendGateCoordinator()

    private var isBusy: Bool {
        submitting || spendGate.isAuthorizing
    }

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
        max(0, inviteDetails?.fee ?? 0)
    }

    private var lindenBalance: Int? {
        commerceInventoryStore.lindenBalance
    }

    private var shortfallAmount: Int? {
        BuyLindenShortfallPolicy.shortfall(price: fee, balance: lindenBalance)
    }

    private var buyLindenOffer: BuyLindenOffer? {
        BuyLindenShortfallPolicy.paidGroupInviteOffer(
            fee: fee,
            balance: lindenBalance,
            rawBuyCurrencyURL: commerceInventoryStore.buyCurrencyUrl?.absoluteString
        )
    }

    private var spendGateRequest: LindenSpendGateRequest {
        LindenSpendGateRequest(
            amountLinden: fee,
            currentBalance: lindenBalance,
            targetId: inviteDetails?.groupId,
            targetName: resolvedGroupName,
            ledger: commerceInventoryStore.spendGuardrailLedger,
            config: spendGuardrailConfig,
            acknowledged: spendGuardrailAcknowledged,
            requireKnownBalance: true,
            biometricReason: LindenSpendGateCoordinator.biometricPromptReason(
                amountLinden: fee,
                actionLabel: "group join"
            )
        )
    }

    private var spendGateEvaluation: LindenSpendGateEvaluation {
        spendGate.evaluate(spendGateRequest)
    }

    private var spendGuardrailGate: SpendGuardrailSheetGate {
        spendGateEvaluation.guardrailGate
    }

    private var projectedBalanceDisplay: (value: String, spoken: String, isError: Bool) {
        guard let balance = lindenBalance else {
            return ("L$ —", "Balance unavailable", false)
        }
        guard balance >= fee else {
            return ("Insufficient funds", "Insufficient funds", true)
        }
        let remaining = balance - fee
        return ("L$ \(remaining)", "\(remaining) Linden dollars", false)
    }

    private var inviteMessage: String {
        inviteDetails?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var confirmButtonLabel: String {
        L10n.Shell.Groups.confirmPayFee.formatted(in: locale, ["fee": "\(fee)"])
    }

    var body: some View {
        ScrollView {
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
                        value: lindenBalance.map { "L$ \($0)" } ?? "L$ —",
                        spokenValue: lindenBalance.map { "\($0) Linden dollars" } ?? "Balance unavailable",
                        isError: shortfallAmount != nil
                    )
                    let projected = projectedBalanceDisplay
                    confirmationRow(
                        label: L10n.Shell.Groups.paidInviteBalanceAfterLabel.localized(in: locale),
                        value: projected.value,
                        spokenValue: projected.spoken,
                        isError: projected.isError
                    )
                    if !inviteMessage.isEmpty {
                        confirmationRow(
                            label: L10n.Shell.Groups.paidInviteMessageLabel.localized(in: locale),
                            value: inviteMessage
                        )
                    }
                }
                .padding(14)
                .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                .accessibilityIdentifier("paid_group_invite_confirmation_summary")

                if spendGateEvaluation.balanceStatus == .unknownBalance {
                    // Session 2122: ThemedInline
                    // adoption, first census site
                    // in file; warning tone
                    // announces assertively via
                    // override, Refresh sibling
                    // kept, incumbent default
                    // .footnote explicit,
                    // identifier kept.
                    let balancePlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .warning,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: "Your L$ balance is currently unavailable. Refresh your balance before continuing.",
                        tone: balancePlan.tone,
                        announcementOverride:
                            balancePlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("paid_group_invite_balance_unavailable")
                    Button(L10n.Shell.Common.refresh.key) {
                        commerceInventoryStore.refreshLindenBalance()
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(isBusy)
                    .accessibilityIdentifier("paid_group_invite_refresh_balance")
                } else if let shortfallAmount {
                    // Mirror cycle 1184:
                    // ThemedInline adoption,
                    // insufficient-balance site;
                    // error tone announces
                    // assertively, no override,
                    // BuyLinden sibling kept,
                    // incumbent default
                    // .footnote explicit,
                    // identifier kept.
                    let shortfallPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: "Insufficient balance: you need L$ \(ObjectBuySheetLogic.formatLinden(shortfallAmount)) more to join this group.",
                        tone: shortfallPlan.tone,
                        announcementOverride:
                            shortfallPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("paid_group_invite_insufficient_balance")
                    if let offer = buyLindenOffer {
                        LindeXQuoteInlineView(
                            state: lindeXQuoteState,
                            accessibilityIdentifier: "paid_group_invite_lindex_quote"
                        )
                        BuyLindenShortfallButton(
                            offer: offer,
                            isDisabled: browserTripOutstanding || isBusy
                        ) {
                            launchBuyLinden(offer)
                        }
                    }
                }

                SpendGuardrailSectionView(
                    amountLinden: fee,
                    gate: spendGuardrailGate,
                    acknowledged: $spendGuardrailAcknowledged,
                    accessibilityPrefix: "paid_group_invite",
                    biometricNoticeMessage: spendGateEvaluation.requiresBiometricPrompt
                        ? LindenSpendGateCoordinator.biometricPromptReason(
                            amountLinden: fee,
                            actionLabel: "group join"
                        )
                        : nil,
                    onOpenSpendGuardrails: {
                        showingSpendGuardrails = true
                    },
                    acknowledgeDisabled: isBusy
                )

                if let submissionError {
                    // Session 2123: ThemedInline
                    // adoption, last census site
                    // in file; error tone
                    // announces assertively, no
                    // override, action row
                    // sibling kept, incumbent
                    // default .footnote explicit,
                    // identifier kept.
                    let submissionPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: submissionError,
                        tone: submissionPlan.tone,
                        announcementOverride:
                            submissionPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("paid_group_invite_error")
                }

                HStack(spacing: 12) {
                    Button(L10n.Common.cancel.key) {
                        socialChatStore.cancelPendingPaidOffer()
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .disabled(isBusy)
                    .accessibilityIdentifier("paid_group_invite_cancel_button")

                    Button(confirmButtonLabel) {
                        confirmPaidInvite()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .disabled(isBusy || !spendGateEvaluation.canSubmit)
                    .accessibilityIdentifier("paid_group_invite_confirm_button")
                }
            }
            .padding(16)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Groups.paidInviteTitle,
            showsDismissButton: false
        )
        .presentationDetents([.medium, .large])
        .linkpointCommerceConfirmation(
            canDismiss: !isBusy,
            submitting: isBusy,
            onDismissBlocked: {
                submissionError = spendGate.isAuthorizing
                    ? LindenSpendGateCoordinator.biometricPromptReason(
                        amountLinden: fee,
                        actionLabel: "group join"
                    )
                    : "Processing\u{2026}"
            }
        )
        .accessibilityIdentifier("paid_group_invite_confirmation_sheet")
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
                    .environment(lifecycleStore)
                    .environment(commerceInventoryStore)
            }
        )
        .onChange(of: socialChatStore.pendingPaidOfferConfirmation) { _, current in
            if current?.id != offer.id {
                dismiss()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active, browserTripOutstanding else { return }
            browserTripOutstanding = false
            if BuyLindenShortfallPolicy.returnPlan.refreshBalance {
                commerceInventoryStore.refreshLindenBalance()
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
    }

    private func reloadSpendGuardrailConfig() {
        spendGuardrailConfig = LindenSpendGuardrailStore.load(
            gridKey: commerceInventoryStore.activeGridKey ?? lifecycleStore.lastGridKey,
            name: lifecycleStore.signedInDisplayName
        )
        spendGuardrailAcknowledged = false
    }

    private func confirmPaidInvite() {
        guard !isBusy else { return }
        let request = spendGateRequest
        submissionError = nil
        Task { @MainActor in
            let outcome = await spendGate.authorize(request)
            switch outcome {
            case .authorized:
                submitting = true
                socialChatStore.confirmPendingPaidOffer()
                commerceInventoryStore.recordExternalOutgoingSpend(
                    amount: fee,
                    targetId: inviteDetails?.groupId,
                    targetName: resolvedGroupName,
                    isResident: false
                )
                submitting = false
                dismiss()
            case .blocked(let message), .cancelled(let message), .failed(let message):
                submissionError = message
            case .stale, .busy:
                return
            }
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

    private func confirmationRow(
        label: String,
        value: String,
        spokenValue: String? = nil,
        emphasize: Bool = false,
        isError: Bool = false
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .linkpointFont(emphasize ? .headline : .body)
                .bold(emphasize)
                .foregroundStyle(isError ? theme.scheme.error.color : Color.primary)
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
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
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
                .environment(lifecycleStore)
        }
    }
}

extension View {
    /// Presents `PaidGroupInviteConfirmationSheet` for `SocialChatStore.pendingPaidOfferConfirmation`.
    func paidGroupInviteConfirmationSheet(inDrawer: Bool = false) -> some View {
        modifier(PaidGroupInviteConfirmationSheetModifier(isPresentedInDrawer: inDrawer))
    }
}
