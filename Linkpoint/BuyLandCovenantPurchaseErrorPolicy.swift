// Linkpoint for iOS — Buy Land covenant timeout / retry and
// inline purchase-error policy (mirror cycle 522, STAGED —
// Apple session 1174 START 2026-12-13 ~02:20 CST was still in
// flight with no completion line, so neither the cycle-521
// staged piece nor this slice was landed and no locked file
// (STATE.md, heads.py, Apple remote) was touched).
//
// Swift translation of Android PR #366 "Add covenant timeout,
// reachable retry, and inline purchase error banner in
// BuyLandModal", merge 1b188f0068d1c536332b76c0c0b6f2d30a7efe79
// (head 705bb7a5456b58ac93de466dc0cce737665ed965, base
// fea8865c9b9f31272fa3ee10196a6c05cac631ca, 3 files +128/-29:
// BuyLandModal.kt +85/-27, strings_commerce.xml +3,
// BuyLandAndCommerceUiTest.kt +40/-2), read exactly via PAT
// gh.py (GH_LIMIT=1000000). Merge is an ancestor of Android
// head aaf71c41 (compare ahead 63, behind 0).
//
// Android semantics mirrored: covenant request moved into the
// effect keyed by (covenantId, retryNonce); a thrown request
// fails immediately with its message or a localized fallback;
// no covenant reply within COVENANT_REPLY_TIMEOUT_MS = 8_000
// fails with a localized timeout message; a reply arriving in
// time cancels the pending timeout; Retry is full-width,
// minimum 48dp tall, test-tagged, clears any submission error
// and bumps the retry nonce (the discarded runCatching call
// is gone); a rejected or disconnected purchase shows an
// inline error banner above the divider/action bar (polite
// status semantics, error-container styling) AND still
// forwards the same message to onStatus; the banner clears
// when the user edits ownership mode, group selection or
// covenant acceptance, retries the covenant, or a submission
// is sent; disconnected uses a localized string instead of a
// hardcoded one.
//
// iOS parameters (translation, never Android/macOS copy):
// Swift/SwiftUI, Filament on Metal, base iosArm64 /
// iosSimulatorArm64 XCFramework; touch-first single-window
// phone/tablet sheet, safe areas owned by the shell (banner
// sits above the action bar, inside the bottom safe area),
// strict lifecycle (sheet dismissal / scene deactivation
// cancels the timeout task; no timer fires into a dismissed
// sheet). Retry keeps Android's 48pt floor (above the iOS
// 44pt minimum) and full width. Banner announcement is a
// polite VoiceOver post, never assertive, and the banner is
// not colour-only: icon + text, Dynamic Type friendly.
// UNVERIFIED-ON-APPLE (no Xcode; Appetize owed on landing).
//
// Defects in the origin not copied: (1) Android starts the
// 8s delay only AFTER requestEstateCovenant() returns, so a
// hanging request itself never times out — here the deadline
// is armed at request start; (2) Android relies solely on
// effect cancellation to stop a stale timeout — here a
// generation token must also match, so a superseded request
// can never fail a newer one; (3) Android surfaces raw
// exception messages to the user — here only a sanitized,
// non-blank, length-capped detail may ride along, otherwise
// the localized fallback key is used; (4) Android does not
// clear the banner when the parcel/price target changes —
// here targetChanged is a clearing edit, so an error about
// one parcel never labels another.
//
// Credited prior work, not duplicated: existing iOS commerce /
// parcel surfaces and Localizable.xcstrings (no BuyLand
// covenant-timeout or submission-error policy existed — grep
// found no BuyLand/covenant policy in the local tree or Apple
// STATE). This is the pure decision surface the Buy Land
// sheet binds to; live wiring is catch-up G-522-1.

import Foundation

public enum BuyLandCovenantPurchaseErrorPolicy {
    // MARK: - Constants (Android-exact where shared)

    /// Android COVENANT_REPLY_TIMEOUT_MS.
    public static let covenantReplyTimeoutMs = 8_000
    /// Full-width Retry, minimum height in points (Android
    /// 48dp; above the iOS 44pt touch floor).
    public static let retryMinHeightPt = 48.0
    public static let retryIsFullWidth = true
    public static let retryAccessibilityIdentifier =
        "buy_land_covenant_retry_btn"
    public static let submissionErrorAccessibilityIdentifier =
        "buy_land_submission_error"
    /// Cap on any exception detail shown to the user.
    public static let maxErrorDetailCharacters = 160

    // Localized string keys (Android names kept verbatim so
    // the shells share one string table entry per message).
    public static let timeoutMessageKey =
        "commerce_buy_land_covenant_timeout"
    public static let requestFailedMessageKey =
        "commerce_buy_land_covenant_request_failed"
    public static let disconnectedMessageKey =
        "commerce_buy_land_disconnected"
    public static let rejectedMessageKey =
        "commerce_buy_land_rejected"
    public static let sentMessageKey =
        "commerce_buy_land_sent"

    // MARK: - Covenant load state machine

    public enum CovenantLoadState: Equatable {
        case loading(generation: Int)
        case notRequired
        case loaded
        case failed(messageKey: String, detail: String?)
    }

    /// Arm a request: deadline runs from HERE (request start),
    /// not from when the request call returns.
    public static func beginRequest(generation: Int)
        -> CovenantLoadState {
        .loading(generation: generation)
    }

    /// The request call itself threw: fail now, localized
    /// fallback unless a sanitized detail survives.
    public static func requestThrew(detail: String?)
        -> CovenantLoadState {
        .failed(messageKey: requestFailedMessageKey,
                detail: sanitizedDetail(detail))
    }

    /// Deadline reached. Fails only if this generation is
    /// still the loading one and no covenant reply arrived;
    /// a stale generation or an arrived reply is a no-op
    /// returning the current state unchanged.
    public static func timeoutElapsed(
        current: CovenantLoadState,
        generation: Int,
        covenantReplyArrived: Bool
    ) -> CovenantLoadState {
        guard case .loading(let currentGeneration) = current,
              currentGeneration == generation,
              !covenantReplyArrived else {
            return current
        }
        return .failed(messageKey: timeoutMessageKey, detail: nil)
    }

    /// Reply arrived: acceptance required only when a real
    /// (non-zero) covenant id is present.
    public static func replyArrived(requiresAcceptance: Bool)
        -> CovenantLoadState {
        requiresAcceptance ? .loaded : .notRequired
    }

    public static func sanitizedDetail(_ detail: String?)
        -> String? {
        guard let detail else { return nil }
        let trimmed = detail.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxErrorDetailCharacters))
    }

    // MARK: - Inline submission error banner

    public enum SubmissionResult: Equatable {
        case sent
        case rejected(reasonSummary: String)
        case disconnected
    }

    public struct BannerDecision: Equatable {
        /// Message key shown inline; nil hides the banner.
        public let bannerMessageKey: String?
        /// Detail interpolated into the banner/status text.
        public let detail: String?
        /// Same message also forwarded to the status line
        /// (Android forwards rejected/disconnected and sent).
        public let forwardsToStatus: Bool
        /// Polite VoiceOver announcement on appearance.
        public let announcesPolitely: Bool
    }

    public static func decide(result: SubmissionResult)
        -> BannerDecision {
        switch result {
        case .sent:
            return BannerDecision(
                bannerMessageKey: nil, detail: nil,
                forwardsToStatus: true, announcesPolitely: false
            )
        case .rejected(let reasonSummary):
            return BannerDecision(
                bannerMessageKey: rejectedMessageKey,
                detail: sanitizedDetail(reasonSummary),
                forwardsToStatus: true, announcesPolitely: true
            )
        case .disconnected:
            return BannerDecision(
                bannerMessageKey: rejectedMessageKey,
                detail: disconnectedMessageKey,
                forwardsToStatus: true, announcesPolitely: true
            )
        }
    }

    /// Edits that clear a shown banner (Android set plus
    /// targetChanged — see defect 4 above).
    public enum ClearingEdit: Equatable {
        case ownershipMode
        case groupSelection
        case covenantAcceptance
        case covenantRetry
        case targetChanged
        case submissionSent
    }

    public static func clearsBanner(_ edit: ClearingEdit) -> Bool {
        switch edit {
        case .ownershipMode, .groupSelection, .covenantAcceptance,
             .covenantRetry, .targetChanged, .submissionSent:
            return true
        }
    }

    /// Banner placement contract for the sheet: above the
    /// divider/action bar, inside the bottom safe area,
    /// icon + text (never colour-only).
    public static let bannerAboveActionBar = true
    public static let bannerInsideBottomSafeArea = true
    public static let bannerIconPlusText = true
}

// MARK: - Buy-land validation labels (mirror cycle 808)

/// First blocking validation reason for the buy-land sheet,
/// mirroring Android a9d51b36 ParcelPurchaseValidationResult
/// as surfaced by BuyLandModalDefaults.validationSummary.
/// Only reasons the iOS sheet can actually derive land here:
/// no-parcel-selected (sheet always has a parcel) and
/// pass-not-enabled (no access-pass purchase surface) stay
/// queued with their staged strings; no fake callers.
public enum BuyLandValidationReason: Equatable, Sendable {
    case valid
    case notForSale
    case invalidPrice
    case restrictedToAnotherBuyer
    case balanceUnavailable
    case insufficientBalance(shortfall: String)
    case covenantNotLoaded
    case covenantNotAccepted
    case noEligibleGroupSelected
    case missingGroupLandDeedPower(groupName: String)

    /// Sheet-top-to-bottom precedence: parcel/sale/buyer/price,
    /// balance, ownership group, then covenant. A zero price is
    /// a legitimate free parcel, so balance checks only apply
    /// above zero and only a negative raw price is invalid.
    public static func derive(
        isForSale: Bool,
        isAuthorizedBuyer: Bool,
        rawSalePrice: Int?,
        lindenBalance: Int?,
        shortfallAmount: Int?,
        buyForGroup: Bool,
        selectedGroupName: String?,
        selectedGroupHasDeedPower: Bool,
        covenantState: BuyLandCovenantPurchaseErrorPolicy
            .CovenantLoadState,
        covenantAccepted: Bool
    ) -> BuyLandValidationReason {
        if !isForSale {
            return .notForSale
        }
        if !isAuthorizedBuyer {
            return .restrictedToAnotherBuyer
        }
        if let rawSalePrice, rawSalePrice < 0 {
            return .invalidPrice
        }
        let price = max(0, rawSalePrice ?? 0)
        if price > 0, lindenBalance == nil {
            return .balanceUnavailable
        }
        if let shortfallAmount, shortfallAmount > 0 {
            return .insufficientBalance(
                shortfall: "L$ \(shortfallAmount)"
            )
        }
        if buyForGroup {
            guard let selectedGroupName else {
                return .noEligibleGroupSelected
            }
            if !selectedGroupHasDeedPower {
                return .missingGroupLandDeedPower(
                    groupName: selectedGroupName
                )
            }
        }
        switch covenantState {
        case .loading, .failed:
            return .covenantNotLoaded
        case .loaded:
            return covenantAccepted ? .valid : .covenantNotAccepted
        case .notRequired:
            return .valid
        }
    }
}

/// Localized validation summaries mirroring Android
/// commerce_buy_land_validation_* x11, adapted to the dotted
/// catalog convention as shell.buy_land.validation_*.
public struct BuyLandValidationLabels: Equatable, Sendable {
    public var notForSale: String
    public var invalidPrice: String
    public var restrictedBuyer: String
    public var balanceUnavailable: String
    /// Template containing one {shortfall} placeholder.
    public var insufficientBalance: String
    public var covenantNotLoaded: String
    public var covenantNotAccepted: String
    public var noEligibleGroup: String
    /// Template containing one {group} placeholder.
    public var missingGroupPower: String

    public static let english = BuyLandValidationLabels(
        notForSale: "This parcel is not marked for sale.",
        invalidPrice: "Parcel sale price is invalid.",
        restrictedBuyer:
            "This parcel is reserved for another buyer.",
        balanceUnavailable:
            "Live L$ balance is currently unavailable.",
        insufficientBalance:
            "Insufficient L$ balance (short by {shortfall}).",
        covenantNotLoaded:
            "Estate covenant has not finished loading.",
        covenantNotAccepted:
            "You must accept the estate covenant "
            + "before purchasing.",
        noEligibleGroup:
            "Select an eligible group with land-deed powers.",
        missingGroupPower: "You lack land-deed powers in {group}."
    )

    /// Resolve every label in `locale` from the catalog.
    public static func localized(
        in locale: Locale
    ) -> BuyLandValidationLabels {
        BuyLandValidationLabels(
            notForSale: L10n.Shell.BuyLandValidation
                .notForSale.localized(in: locale),
            invalidPrice: L10n.Shell.BuyLandValidation
                .invalidPrice.localized(in: locale),
            restrictedBuyer: L10n.Shell.BuyLandValidation
                .restrictedBuyer.localized(in: locale),
            balanceUnavailable: L10n.Shell.BuyLandValidation
                .balanceUnavailable.localized(in: locale),
            insufficientBalance: L10n.Shell.BuyLandValidation
                .insufficientBalance.localized(in: locale),
            covenantNotLoaded: L10n.Shell.BuyLandValidation
                .covenantNotLoaded.localized(in: locale),
            covenantNotAccepted: L10n.Shell.BuyLandValidation
                .covenantNotAccepted.localized(in: locale),
            noEligibleGroup: L10n.Shell.BuyLandValidation
                .noEligibleGroup.localized(in: locale),
            missingGroupPower: L10n.Shell.BuyLandValidation
                .missingGroupPower.localized(in: locale)
        )
    }

    /// Valid summarizes to empty, exactly like Android.
    public func summary(
        for reason: BuyLandValidationReason
    ) -> String {
        switch reason {
        case .valid:
            return ""
        case .notForSale:
            return Self.plain(
                notForSale,
                fallback: Self.english.notForSale
            )
        case .invalidPrice:
            return Self.plain(
                invalidPrice,
                fallback: Self.english.invalidPrice
            )
        case .restrictedToAnotherBuyer:
            return Self.plain(
                restrictedBuyer,
                fallback: Self.english.restrictedBuyer
            )
        case .balanceUnavailable:
            return Self.plain(
                balanceUnavailable,
                fallback: Self.english.balanceUnavailable
            )
        case .insufficientBalance(let shortfall):
            return Self.interpolate(
                Self.plain(
                    insufficientBalance,
                    fallback: Self.english.insufficientBalance
                ),
                shortfall
            )
        case .covenantNotLoaded:
            return Self.plain(
                covenantNotLoaded,
                fallback: Self.english.covenantNotLoaded
            )
        case .covenantNotAccepted:
            return Self.plain(
                covenantNotAccepted,
                fallback: Self.english.covenantNotAccepted
            )
        case .noEligibleGroupSelected:
            return Self.plain(
                noEligibleGroup,
                fallback: Self.english.noEligibleGroup
            )
        case .missingGroupLandDeedPower(let groupName):
            return Self.interpolate(
                Self.plain(
                    missingGroupPower,
                    fallback: Self.english.missingGroupPower
                ),
                groupName
            )
        }
    }

    /// Blank or raw-key catalog values degrade to English.
    private static func plain(
        _ value: String,
        fallback: String
    ) -> String {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty
            || trimmed.hasPrefix("shell.buy_land.")
            || trimmed.hasPrefix("commerce_buy_land_")
        {
            return fallback
        }
        return value
    }

    /// Replace the first placeholder only; a template without
    /// one is returned unchanged rather than trapping.
    private static func interpolate(
        _ template: String,
        _ arg: String
    ) -> String {
        for token in ["{shortfall}", "{group}", "%1$@", "%@"] {
            if let range = template.range(of: token) {
                return template.replacingCharacters(
                    in: range,
                    with: arg
                )
            }
        }
        return template
    }
}
