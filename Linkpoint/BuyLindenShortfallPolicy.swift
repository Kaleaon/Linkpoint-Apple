import Foundation
#if canImport(SwiftUI)
    import SwiftUI
#endif

// Mirror cycle 587 (iOS): inline Buy L$ shortfall actions
// in the object-buy sheet and the L$ payment sheet.
//
// Android PR #697, merge
// 3fc17cbbb56911b9e271278c52e749f938899e01 (head
// 763fd8458c9da40abea530a2dc50f7c7974d19f4, 4 files
// +250/-15): the active grid's validated buyCurrencyUrl
// is offered inline where a balance shortfall blocks
// checkout — ObjectBuySheet's insufficient-balance card
// and below its late BuyObjectResult.InsufficientBalance
// feedback, LindenPaymentModal below the entry shortfall
// and below the confirmation error including a late
// PaymentSubmissionResult.Rejected whose reason is
// InsufficientBalance. Outlined button, 48dp minimum,
// "Buy L$" label with an external-link icon; object-buy
// confirm stays disabled while unaffordable.
//
// iOS audit at 553ac31c: buyCurrencyUrl and
// shouldOfferBuyLinden code search 0/0 — no grid-scoped
// currency URL and no shortfall offer. Credited, not
// duplicated: ObjectBuySheetLogic.isUnaffordable /
// confirmEnabled / feedbackError (cycle 463),
// PaymentValidationResult.insufficientBalance and
// PaymentModalStep (LindenPaymentModal.swift), and the
// existing balance-sheet Buy L$ button — whose URL is a
// hardcoded secondlife.com constant, correct only on
// Second Life grids. This policy takes the active
// grid's own buyCurrencyUrl and never falls back to a
// hardcoded portal on a custom/OpenSim grid: no valid
// grid URL, no button.
//
// iOS parameters: touch, single-window. The offer is a
// full-width outlined button inside the presented
// sheet's safe area, 44pt minimum touch height (Apple
// HIG, not Android's 48dp), Dynamic Type label, SF
// Symbol external-link mark, VoiceOver hint that it
// opens the browser. Opening is openURL out of the app
// (no WKWebView, no entitlement, no associated domain);
// the sheet and its draft survive the trip, and on
// scenePhase returning to active the shell refreshes
// the balance and re-evaluates the shortfall — it never
// auto-resubmits the purchase or payment the resident
// was blocked on. iosArm64 / iosSimulatorArm64 only;
// nothing here is shared with the macOS shell.
//
// Defects not copied: Android's shouldOfferBuyLinden
// predicates check only non-blank and trust every
// caller to have validated (here validation is inside
// the offer); both object-buy placements reuse the
// test tag object_buy_buy_l_button (here the late
// placement has its own accessibility identifier); the
// late object-buy error clears whenever the local
// balance is merely unknown or the price is zero, and
// the payment rejected reason clears on any balance
// change at all (here only a verified balance that now
// covers the amount clears a shortfall); repeated taps
// can launch repeated browser intents (here launch is
// single-flight until the scene returns).

/// Where an inline Buy L$ offer sits. Each placement
/// carries its own accessibility identifier so UI tests
/// and VoiceOver never see two same-named controls.
enum BuyLindenPlacement: Equatable {
    case objectBuyShortfallCard
    case objectBuyLateFeedback
    case paymentEntry
    case paymentConfirm
    case buyLandShortfall
    case paidGroupInviteShortfall

    var accessibilityIdentifier: String {
        switch self {
        case .objectBuyShortfallCard:
            return "object_buy_buy_l_button"
        case .objectBuyLateFeedback:
            return "object_buy_buy_l_button_late"
        case .paymentEntry:
            return "payment_entry_buy_l_button"
        case .paymentConfirm:
            return "payment_confirm_buy_l_button"
        case .buyLandShortfall:
            return "buy_land_buy_l_button"
        case .paidGroupInviteShortfall:
            return "paid_group_invite_buy_l_button"
        }
    }
}

/// A validated inline Buy L$ offer ready to render.
struct BuyLindenOffer: Equatable {
    let url: URL
    let placement: BuyLindenPlacement
    let label: String
    let symbolName: String
    let minTouchHeight: Double
    let accessibilityIdentifier: String
    let accessibilityHint: String
}

/// What a tap on the offer does.
enum BuyLindenLaunchDecision: Equatable {
    case open(URL)
    case ignoreDuplicateTap
    case noOffer
}

/// What the shell does when the resident returns from
/// the browser. Refresh and re-evaluate only: the
/// blocked purchase/payment is never auto-resubmitted.
struct BuyLindenReturnPlan: Equatable {
    let refreshBalance: Bool
    let reevaluateShortfall: Bool
    let autoResubmit: Bool
}

enum BuyLindenShortfallPolicy {
    static let label = "Buy L$"
    static let symbolName = DirectionalSymbol.externalLink.systemName
    static let minTouchHeight: Double = 44
    static let accessibilityHint =
        "Opens your grid's Buy L$ page in the browser"
    static let secondLifeBuyCurrencyURLString =
        "https://secondlife.com/my/lindex/buy.php"
    static let secondLifeGridKeys: Set<String> = ["agni", "aditi"]

    /// Resolve the active grid's validated buy-currency URL.
    /// Second Life grids (`agni` / `aditi`) map to LindeX unless
    /// an explicit URL is configured; custom and OpenSim grids
    /// return `nil` unless configured with a valid HTTPS URL and
    /// never fall back to `secondlife.com`.
    static func resolvedBuyCurrencyURL(
        gridKey: String?,
        configuredRawURL: String? = nil
    ) -> URL? {
        if let configuredRawURL {
            return validatedURL(raw: configuredRawURL)
        }
        let normalizedKey = (gridKey ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard secondLifeGridKeys.contains(normalizedKey) else { return nil }
        return validatedURL(raw: secondLifeBuyCurrencyURLString)
    }

    /// Validate the active grid's buy-currency URL:
    /// https only, non-blank host, no userinfo — the
    /// Android sanitizeOptionalHttpsUrl contract, kept
    /// inside the offer instead of trusted to callers.
    static func validatedURL(raw: String?) -> URL? {
        let trimmed = (raw ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains(where: { $0.isWhitespace }),
              let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil,
              components.password == nil,
              let url = components.url
        else { return nil }
        return url
    }

    /// Object-buy offer: locally unaffordable (card)
    /// or late insufficient-balance result (below the
    /// feedback error), only with a validated grid
    /// URL. Card placement wins when both hold.
    static func objectBuyOffer(
        unaffordable: Bool,
        lateInsufficientBalance: Bool,
        rawBuyCurrencyURL: String?
    ) -> BuyLindenOffer? {
        guard unaffordable || lateInsufficientBalance,
              let url = validatedURL(raw: rawBuyCurrencyURL)
        else { return nil }
        return offer(
            url: url,
            placement: unaffordable
                ? .objectBuyShortfallCard
                : .objectBuyLateFeedback
        )
    }

    /// Payment offer: entry step on draft shortfall;
    /// confirm step on current validation or a late
    /// rejected shortfall. Other states never offer.
    static func paymentOffer(
        step: PaymentModalStep,
        validation: PaymentValidationResult?,
        rejectedReason: PaymentValidationResult?,
        rawBuyCurrencyURL: String?
    ) -> BuyLindenOffer? {
        let shortfall: Bool
        switch step {
        case .entry:
            shortfall = isInsufficientBalance(validation)
        case .confirm:
            shortfall = isInsufficientBalance(validation)
                || isInsufficientBalance(rejectedReason)
        }
        guard shortfall,
              let url = validatedURL(raw: rawBuyCurrencyURL)
        else { return nil }
        return offer(
            url: url,
            placement: step == .entry
                ? .paymentEntry : .paymentConfirm
        )
    }

    static func isInsufficientBalance(
        _ result: PaymentValidationResult?
    ) -> Bool {
        switch result {
        case .insufficientBalance: return true
        default: return false
        }
    }

    /// Buy-land offer: shown when a verified balance is below the
    /// parcel sale price and the active grid provides a valid HTTPS
    /// currency URL.
    static func buyLandOffer(
        price: Int,
        balance: Int?,
        rawBuyCurrencyURL: String?
    ) -> BuyLindenOffer? {
        guard shortfall(price: price, balance: balance) != nil,
              let url = validatedURL(raw: rawBuyCurrencyURL)
        else { return nil }
        return offer(url: url, placement: .buyLandShortfall)
    }

    /// Paid group invite offer: shown when a verified balance is below
    /// the enrollment fee and the active grid provides a valid HTTPS
    /// currency URL.
    static func paidGroupInviteOffer(
        fee: Int,
        balance: Int?,
        rawBuyCurrencyURL: String?
    ) -> BuyLindenOffer? {
        guard shortfall(price: fee, balance: balance) != nil,
              let url = validatedURL(raw: rawBuyCurrencyURL)
        else { return nil }
        return offer(url: url, placement: .paidGroupInviteShortfall)
    }

    /// L$ still needed, or nil when unknown/covered.
    static func shortfall(price: Int, balance: Int?) -> Int? {
        guard price > 0, let balance, balance < price
        else { return nil }
        return price - balance
    }

    /// Late object-buy error clears only on a verified
    /// balance covering the price.
    static func objectLateErrorClears(
        balance: Int?, price: Int
    ) -> Bool {
        guard price > 0, let balance else { return false }
        return balance >= price
    }

    /// Late payment rejected reason clears on a balance
    /// change only when it was a shortfall and the new
    /// verified balance covers the requested amount.
    static func rejectedReasonClears(
        _ reason: PaymentValidationResult?,
        newBalance: Int?
    ) -> Bool {
        guard let reason,
              case .insufficientBalance(_, let requested) = reason,
              let newBalance
        else { return false }
        return newBalance >= requested
    }

    /// Single-flight launch while a browser trip is
    /// outstanding.
    static func launchDecision(
        offer: BuyLindenOffer?,
        browserTripOutstanding: Bool
    ) -> BuyLindenLaunchDecision {
        launchDecision(
            url: offer?.url,
            browserTripOutstanding: browserTripOutstanding
        )
    }

    /// Single-flight launch for a validated grid currency URL
    /// while a browser trip is outstanding.
    static func launchDecision(
        url: URL?,
        browserTripOutstanding: Bool
    ) -> BuyLindenLaunchDecision {
        guard let url else { return .noOffer }
        if browserTripOutstanding {
            return .ignoreDuplicateTap
        }
        return .open(url)
    }

    static let returnPlan = BuyLindenReturnPlan(
        refreshBalance: true,
        reevaluateShortfall: true,
        autoResubmit: false
    )

    private static func offer(
        url: URL, placement: BuyLindenPlacement
    ) -> BuyLindenOffer {
        BuyLindenOffer(
            url: url,
            placement: placement,
            label: label,
            symbolName: symbolName,
            minTouchHeight: minTouchHeight,
            accessibilityIdentifier: placement.accessibilityIdentifier,
            accessibilityHint: accessibilityHint
        )
    }
}

#if canImport(SwiftUI)
    /// Shared outlined "Buy L$" shortfall button rendered from a
    /// validated `BuyLindenOffer` (cycle 587).
    struct BuyLindenShortfallButton: View {
        let offer: BuyLindenOffer
        let isDisabled: Bool
        let onTap: () -> Void

        init(
            offer: BuyLindenOffer,
            isDisabled: Bool = false,
            onTap: @escaping () -> Void
        ) {
            self.offer = offer
            self.isDisabled = isDisabled
            self.onTap = onTap
        }

        var body: some View {
            Button(action: onTap) {
                Label {
                    Text(offer.label)
                } icon: {
                    DirectionalIcon(.externalLink)
                }
                .linkpointFont(.subheadline, weight: .semibold)
                .frame(
                    maxWidth: .infinity,
                    minHeight: CGFloat(offer.minTouchHeight)
                )
            }
            .buttonStyle(.bordered)
            .disabled(isDisabled)
            .accessibilityLabel(offer.label)
            .accessibilityHint(offer.accessibilityHint)
            .accessibilityIdentifier(offer.accessibilityIdentifier)
        }
    }
#endif
