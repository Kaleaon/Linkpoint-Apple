import Foundation
import Observation
import SwiftUI

/// Balance sufficiency state evaluated before an L$ purchase or transfer.
enum LindenSpendBalanceStatus: Equatable {
    case sufficient
    case unknownBalance
    case insufficient(available: Int, required: Int)

    var isBlocking: Bool {
        switch self {
        case .sufficient:
            return false
        case .unknownBalance, .insufficient:
            return true
        }
    }

    var shortfall: Int? {
        if case .insufficient(let available, let required) = self {
            return max(required - available, 0)
        }
        return nil
    }
}

/// Snapshot of a proposed L$ spend evaluated and authorized by
/// `LindenSpendGateCoordinator`.
struct LindenSpendGateRequest {
    let amountLinden: Int
    let currentBalance: Int?
    let targetId: UUID?
    let targetName: String
    let ledger: [PaymentNotice]
    let config: LindenSpendGuardrailConfig
    let acknowledged: Bool
    let requireKnownBalance: Bool
    let checkDuplicate: Bool
    let biometricReason: String?

    init(
        amountLinden: Int,
        currentBalance: Int?,
        targetId: UUID?,
        targetName: String,
        ledger: [PaymentNotice],
        config: LindenSpendGuardrailConfig,
        acknowledged: Bool,
        requireKnownBalance: Bool = true,
        checkDuplicate: Bool = true,
        biometricReason: String? = nil
    ) {
        self.amountLinden = amountLinden
        self.currentBalance = currentBalance
        self.targetId = targetId
        self.targetName = targetName
        self.ledger = ledger
        self.config = config
        self.acknowledged = acknowledged
        self.requireKnownBalance = requireKnownBalance
        self.checkDuplicate = checkDuplicate
        self.biometricReason = biometricReason
    }
}

/// Combined pre-submit evaluation across balance sufficiency, spend
/// guardrails, and biometric confirmation policy.
struct LindenSpendGateEvaluation {
    let amountLinden: Int
    let balanceStatus: LindenSpendBalanceStatus
    let guardrailGate: SpendGuardrailSheetGate
    let biometricDecision: BiometricPaymentGateDecision

    var canSubmit: Bool {
        !balanceStatus.isBlocking && guardrailGate.canSend
    }

    var requiresBiometricPrompt: Bool {
        biometricDecision == .requirePrompt
    }

    var preflightBlockingMessage: String? {
        switch balanceStatus {
        case .unknownBalance:
            return "Your L$ balance is currently unavailable. Refresh your balance before continuing."
        case .insufficient(let available, let required):
            return "Insufficient balance: you need L$ \(ObjectBuySheetLogic.formatLinden(required)) "
                + "but have L$ \(ObjectBuySheetLogic.formatLinden(available))."
        case .sufficient:
            break
        }
        if !guardrailGate.canSend {
            return guardrailGate.blockedMessage
                ?? "Please acknowledge the spend-guardrail warning before sending."
        }
        return nil
    }
}

/// Result of running `LindenSpendGateCoordinator.authorize(_:)`.
enum LindenSpendGateOutcome: Equatable {
    /// Balance, spend guardrails, and biometric gate (or clean unenrolled fallback) passed.
    case authorized
    /// Blocked before transmission by balance sufficiency or spend guardrails.
    case blocked(String)
    /// User cancelled Face ID / Touch ID / passcode confirmation.
    case cancelled(String)
    /// LocalAuthentication failed with a system error.
    case failed(String)
    /// The sheet was dismissed or superseded while authenticating; caller must not transmit.
    case stale
    /// An authorization attempt is already in flight.
    case busy
}

/// Shared pre-submit authorization coordinator for all L$ purchase flows
/// (`LindenPaymentModal`, `ObjectBuySheetView`, `BuyLandSheetView`, and
/// `PaidGroupInviteConfirmationSheet`).
///
/// Runs balance validation, `LindenSpendGuardrailEvaluator`,
/// `BiometricPaymentGatePolicy.evaluate`, and `BiometricPaymentGate.authenticate`
/// guarded by `BiometricPaymentAttemptGuard` in one consistent sequence.
@MainActor
@Observable
final class LindenSpendGateCoordinator {
    private(set) var isAuthorizing = false

    @ObservationIgnored private var attemptGuard = BiometricPaymentAttemptGuard()
    @ObservationIgnored private let loadBiometricPreference: () -> BiometricPaymentGatePreference
    @ObservationIgnored private let biometricCapability: () -> BiometricPaymentCapability
    @ObservationIgnored private let authenticateBiometric: @Sendable (String) async -> BiometricPaymentAuthResult
    @ObservationIgnored private let nowMsProvider: () -> Int64
    @ObservationIgnored private let timeZone: TimeZone

    init(
        loadBiometricPreference: @escaping () -> BiometricPaymentGatePreference = {
            BiometricPaymentGatePreference.load()
        },
        biometricCapability: @escaping () -> BiometricPaymentCapability = {
            BiometricPaymentGate.capability()
        },
        authenticateBiometric: @escaping @Sendable (String) async -> BiometricPaymentAuthResult = { reason in
            await BiometricPaymentGate.authenticate(reason: reason)
        },
        nowMsProvider: @escaping () -> Int64 = {
            Int64(Date().timeIntervalSince1970 * 1_000)
        },
        timeZone: TimeZone = .current
    ) {
        self.loadBiometricPreference = loadBiometricPreference
        self.biometricCapability = biometricCapability
        self.authenticateBiometric = authenticateBiometric
        self.nowMsProvider = nowMsProvider
        self.timeZone = timeZone
    }

    static func evaluateBalance(
        amountLinden: Int,
        currentBalance: Int?,
        requireKnownBalance: Bool = true
    ) -> LindenSpendBalanceStatus {
        let clampedAmount = max(amountLinden, 0)
        guard clampedAmount > 0 else { return .sufficient }
        guard let currentBalance else {
            return requireKnownBalance ? .unknownBalance : .sufficient
        }
        if currentBalance < clampedAmount {
            return .insufficient(available: currentBalance, required: clampedAmount)
        }
        return .sufficient
    }

    static func biometricPromptReason(
        amountLinden: Int,
        actionLabel: String = "payment"
    ) -> String {
        "Confirm this L$ \(max(amountLinden, 0)) \(actionLabel) with Face ID, "
            + "Touch ID, or your device passcode."
    }

    func evaluate(_ request: LindenSpendGateRequest) -> LindenSpendGateEvaluation {
        let clampedAmount = max(request.amountLinden, 0)
        let balanceStatus = Self.evaluateBalance(
            amountLinden: clampedAmount,
            currentBalance: request.currentBalance,
            requireKnownBalance: request.requireKnownBalance
        )
        let guardrailEvaluation = LindenSpendGuardrailEvaluator.evaluate(
            amount: clampedAmount,
            targetId: request.targetId,
            targetName: request.targetName,
            ledger: request.ledger,
            config: request.config,
            checkDuplicate: request.checkDuplicate,
            nowMs: nowMsProvider(),
            timeZone: timeZone
        )
        let guardrailGate = SpendGuardrailSheetGate(
            evaluation: guardrailEvaluation,
            acknowledged: clampedAmount > 0 && request.acknowledged
        )
        let preference = loadBiometricPreference()
        let biometricDecision: BiometricPaymentGateDecision = clampedAmount > 0
            ? BiometricPaymentGatePolicy.evaluate(
                enabled: preference.enabled,
                amountLinden: clampedAmount,
                thresholdLinden: preference.thresholdLinden,
                capability: biometricCapability()
            )
            : .allowDirectly

        return LindenSpendGateEvaluation(
            amountLinden: clampedAmount,
            balanceStatus: balanceStatus,
            guardrailGate: guardrailGate,
            biometricDecision: biometricDecision
        )
    }

    func authorize(_ request: LindenSpendGateRequest) async -> LindenSpendGateOutcome {
        guard !isAuthorizing else { return .busy }

        let evaluation = evaluate(request)
        if let blockingMessage = evaluation.preflightBlockingMessage {
            return .blocked(blockingMessage)
        }

        switch evaluation.biometricDecision {
        case .allowDirectly, .fallbackUnavailable:
            return .authorized
        case .requirePrompt:
            let attempt = attemptGuard.begin()
            isAuthorizing = true
            let reason = request.biometricReason
                ?? Self.biometricPromptReason(amountLinden: evaluation.amountLinden)
            let authResult = await authenticateBiometric(reason)
            guard attemptGuard.isCurrent(attempt) else {
                isAuthorizing = false
                return .stale
            }
            isAuthorizing = false
            switch authResult {
            case .succeeded, .notAvailable:
                return .authorized
            case .cancelled:
                return .cancelled("Biometric confirmation was cancelled. Payment was not sent.")
            case .failed(let message):
                return .failed("Biometric confirmation failed: \(message)")
            }
        }
    }

    /// Invalidates any in-flight biometric attempt so a callback arriving
    /// after sheet dismissal can never authorize a purchase.
    func invalidate() {
        attemptGuard.invalidate()
        isAuthorizing = false
    }
}

/// Reusable SwiftUI guardrail section rendering `SpendGuardrailSheetGate`
/// warning banners, explicit acknowledgement toggle, hard-block stop message,
/// Review Spend Guardrails shortcut, and optional biometric prompt notice.
struct SpendGuardrailSectionView: View {
    @Environment(\.locale) private var locale

    let amountLinden: Int
    let gate: SpendGuardrailSheetGate
    let acknowledged: Binding<Bool>?
    let accessibilityPrefix: String
    var biometricNoticeMessage: String?
    var onOpenSpendGuardrails: (() -> Void)?
    var acknowledgeDisabled: Bool = false

    var body: some View {
        if amountLinden > 0, !gate.bannerMessages.isEmpty {
            // ThemedInline adoption
            // (s2118): spend-guardrail
            // banner, dynamic
            // error/warning via
            // adoptionPlan (both
            // assertive; warning keeps
            // its override), no bottom
            // action; incumbent default
            // .footnote explicit (host
            // default .subheadline);
            // banner identifier kept.
            let spendGuardrailPlan =
                ThemedInlineStatusBannerPolicy
                .adoptionPlan(
                    for: gate.evaluation
                        .isHardBlocked
                        ? .error : .warning,
                    hasBottomAction: false)
            ThemedInlineStatusBanner(
                message: gate.bannerMessages
                    .joined(separator: "\n"),
                tone: spendGuardrailPlan.tone,
                announcementOverride:
                    spendGuardrailPlan
                    .announcementOverride,
                font: .footnote
            )
            .accessibilityIdentifier("\(accessibilityPrefix)_spend_guardrail_banner")
        }
        if let acknowledged, gate.evaluation.requiresExplicitConfirmation {
            AccessibleInlineToggle(
                title: L10n.Shell.Payment.spendGuardrailAcknowledge.localized(in: locale),
                isOn: acknowledged,
                accessibilityLabel: L10n.Shell.Payment.spendGuardrailAcknowledge.localized(in: locale),
                enabled: !acknowledgeDisabled,
                accessibilityIdentifier: "\(accessibilityPrefix)_spend_guardrail_acknowledge"
            )
        }
        if acknowledged != nil, let blocked = gate.blockedMessage {
            // ThemedInline adoption
            // (c1181): spend-guardrail
            // blocked banner via
            // adoptionPlan (.error
            // assertive, no override),
            // no bottom action (review
            // button stays a sibling);
            // incumbent default
            // .footnote explicit (host
            // default .subheadline);
            // banner identifier kept.
            let spendGuardrailBlockedPlan =
                ThemedInlineStatusBannerPolicy
                .adoptionPlan(
                    for: .error,
                    hasBottomAction: false)
            ThemedInlineStatusBanner(
                message: blocked,
                tone: spendGuardrailBlockedPlan
                    .tone,
                announcementOverride:
                    spendGuardrailBlockedPlan
                    .announcementOverride,
                font: .footnote
            )
            .accessibilityIdentifier("\(accessibilityPrefix)_spend_guardrail_blocked")
            if let onOpenSpendGuardrails {
                Button {
                    onOpenSpendGuardrails()
                } label: {
                    Label(L10n.Shell.Payment.reviewSpendGuardrails.key, systemImage: "shield.lefthalf.filled")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(acknowledgeDisabled)
                .accessibilityIdentifier("\(accessibilityPrefix)_open_spend_guardrails_button")
            }
        }
        if let biometricNoticeMessage, !biometricNoticeMessage.isEmpty {
            // ThemedInline adoption
            // (s2119): biometric-required
            // notice via adoptionPlan
            // (.warning assertive,
            // override kept), no bottom
            // action; incumbent default
            // .footnote explicit (host
            // default .subheadline);
            // banner identifier kept.
            let biometricNoticePlan =
                ThemedInlineStatusBannerPolicy
                .adoptionPlan(
                    for: .warning,
                    hasBottomAction: false)
            ThemedInlineStatusBanner(
                message: biometricNoticeMessage,
                tone: biometricNoticePlan.tone,
                announcementOverride:
                    biometricNoticePlan
                    .announcementOverride,
                font: .footnote
            )
            .accessibilityIdentifier("\(accessibilityPrefix)_biometric_required_notice")
        }
    }
}
