import Foundation
import SwiftUI

// MARK: - Commerce confirmation, iOS (mirror cycle 700)

//
// Android PR #1474 (02915c14) introduced
// ThemedCommerceConfirmationDialog for the four irreversible
// Linden Dollar flows (BuyLand, SellLand, LindenPayment,
// ObjectBuy): backdrop taps never dismiss
// (dismissOnClickOutside=false), swipe-down on phone is
// off, Back/Escape dismiss only when canDismiss, a 2dp
// warning top border + warning header icon mark the
// surface, widths adapt phone/tablet 440/desktop 460, and
// CommerceLedgerBreakdownCard itemizes Amount / Current
// Balance / Projected Balance with signed L$ formatting.
//
// iOS parameters, never an Android/macOS copy:
// - Touch, single-window sheet: the swipe-down gesture is
//   the backdrop-tap analogue, so the host disables
//   interactive dismissal outright; leaving is an explicit
//   Cancel/Close tap, and only while no purchase is in
//   flight (canDismiss && !submitting). The existing
//   ObjectBuy close button stayed live while submitting —
//   that gap closes here.
// - No desktop width: iOS has no 460pt desktop dialog;
//   phone sheets stay full-width inside system safe-area
//   insets (no copied 24dp margin), regular-width (iPad)
//   content caps at the 440pt tablet measure. Unknown
//   width resolves to the cap, as on Android.
// - Warning chrome is the semantic system orange top
//   border (2pt), decorative only: hidden from VoiceOver
//   and hit-testing, no layout or lifecycle change.
// - Ledger derivation is pure policy; session 1434 wires
//   the full three-row card into the ObjectBuy sheet with
//   catalog keys in 11 locales (G-701-1), replacing its
//   balance/remaining strip.
// - Mirror cycle 701 (G-700-1): two-step flows (the
//   LindenPayment entry -> confirm sheet) are only a
//   confirmation on their confirm step. Entry keeps the
//   ordinary sheet swipe (nothing irreversible is armed
//   yet, abandoning a draft is the user's choice); the
//   confirm step locks swipe/backdrop and shows the
//   warning border. Single-step sheets (ObjectBuy) are
//   confirmations throughout, the default.

/// Ledger row identity (top-level: SwiftLint nesting
/// allows one level, and LedgerRow already nests in
/// CommerceConfirmationPolicy).
enum CommerceLedgerRowKind: Equatable, Hashable {
    case amount
    case currentBalance
    case projectedBalance
}

/// Dismissal + ledger contract for irreversible L$ flows.
enum CommerceConfirmationPolicy {
    /// Warning top-border height, points (Android 2dp).
    static let topWarningBorderHeight: Double = 2
    /// Regular-width (iPad) content cap, points.
    static let regularMaxWidth: Double = 440
    /// Width at/above which the regular cap applies.
    static let regularMinWidth: Double = 600

    /// How a commerce confirmation may be left. On the
    /// confirmation step swipe and backdrop dismissal are
    /// never allowed; before it (amount entry) swipe is
    /// the ordinary sheet gesture. Explicit and Escape
    /// dismissal always require canDismiss and no purchase
    /// in flight.
    struct Dismissal: Equatable {
        let allowsSwipeDismiss: Bool
        let allowsBackdropDismiss: Bool
        let allowsExplicitDismiss: Bool
        let allowsEscapeDismiss: Bool
    }

    static func dismissal(
        canDismiss: Bool = true,
        submitting: Bool = false,
        isConfirmation: Bool = true
    ) -> Dismissal {
        let explicit = canDismiss && !submitting
        let swipe = !isConfirmation && explicit
        return Dismissal(
            allowsSwipeDismiss: swipe,
            allowsBackdropDismiss: swipe,
            allowsExplicitDismiss: explicit,
            allowsEscapeDismiss: explicit
        )
    }

    /// Where an Escape press goes (mirror cycle 708,
    /// Android 10b9dccd shouldRouteOverlayEscapeToDismiss
    /// Handler + onDismissBlocked): Escape always reaches
    /// the handler, even while dismissal is locked, so a
    /// blocked press can surface feedback instead of
    /// silently doing nothing. It dismisses only while
    /// the policy allows Escape dismissal.
    enum EscapeRoute: Equatable {
        case dismiss
        case blockedFeedback
    }

    static func escapeRoute(
        canDismiss: Bool = true,
        submitting: Bool = false,
        isConfirmation: Bool = true
    ) -> EscapeRoute {
        dismissal(
            canDismiss: canDismiss,
            submitting: submitting,
            isConfirmation: isConfirmation
        ).allowsEscapeDismiss ? .dismiss : .blockedFeedback
    }

    /// Content width cap for a window width: nil on phone
    /// (full-width sheet, system insets), 440 at regular
    /// width, 440 when the width is unknown (<= 0).
    static func contentMaxWidth(windowWidth: Double) -> Double? {
        if windowWidth <= 0 || windowWidth >= regularMinWidth {
            return regularMaxWidth
        }
        return nil
    }

    /// Signed L$ amount, preserving "-L$ X" for negative
    /// balances (Android formatSignedLinden). Grouping is
    /// injected so callers/tests own locale formatting.
    static func formatSignedLinden(
        _ amount: Int,
        formatNumber: (Int) -> String = { "\($0)" }
    ) -> String {
        if amount < 0 {
            return "-L$ \(formatNumber(-amount))"
        }
        return "L$ \(formatNumber(amount))"
    }

    /// One itemized ledger row (Amount / Current Balance /
    /// Projected Balance, Android CommerceLedgerBreakdownCard).
    struct LedgerRow: Equatable {
        let kind: CommerceLedgerRowKind
        let value: Int?
        let formatted: String
        let isError: Bool
    }

    /// Ledger rows for a purchase: amount (clamped at
    /// zero), current balance (error when it cannot cover
    /// a positive amount), projected balance (error when
    /// negative). Unknown balance stays unknown, never
    /// invented; its rows format as an em dash, matching
    /// the existing ObjectBuy balance strip.
    static func ledgerRows(
        amount: Int,
        currentBalance: Int?,
        formatNumber: (Int) -> String = { "\($0)" }
    ) -> [LedgerRow] {
        let clampedAmount = max(amount, 0)
        let projected = currentBalance.map { $0 - clampedAmount }
        func row(
            _ kind: CommerceLedgerRowKind,
            _ value: Int?,
            _ isError: Bool
        ) -> LedgerRow {
            LedgerRow(
                kind: kind,
                value: value,
                formatted: value.map {
                    formatSignedLinden($0, formatNumber: formatNumber)
                } ?? "—",
                isError: isError
            )
        }
        return [
            row(.amount, clampedAmount, false),
            row(
                .currentBalance,
                currentBalance,
                clampedAmount > 0
                    && (currentBalance ?? clampedAmount) < clampedAmount
            ),
            row(.projectedBalance, projected, (projected ?? 0) < 0),
        ]
    }
}

/// Host modifier: explicit-dismissal-only commerce sheet
/// with the warning top border on its confirmation step.
/// Before that step the sheet keeps its ordinary swipe
/// and no warning border; explicit controls stay the
/// caller's, gated by `CommerceConfirmationPolicy.dismissal`.
/// Escape (hardware keyboard) dismisses through the sheet's
/// own dismiss action only while the policy allows it, so
/// a purchase in flight can never be escaped out of; while
/// locked, Escape routes to `onDismissBlocked` so the
/// caller can say why (mirror cycle 708). Swipe has no
/// blocked callback in SwiftUI and stays silent.
struct CommerceConfirmationModifier: ViewModifier {
    let canDismiss: Bool
    let submitting: Bool
    let isConfirmation: Bool
    var onDismissBlocked: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme

    func body(content: Content) -> some View {
        let dismissal = CommerceConfirmationPolicy.dismissal(
            canDismiss: canDismiss,
            submitting: submitting,
            isConfirmation: isConfirmation
        )
        let borderHeight = isConfirmation
            ? CommerceConfirmationPolicy.topWarningBorderHeight
            : 0
        return content
            .interactiveDismissDisabled(!dismissal.allowsSwipeDismiss)
            // Session 1851: hosts apply this modifier
            // outside linkpointSheetChrome, so feeding
            // here reaches that chrome (c983 contract)
            // for every commerce sheet at once.
            .linkpointSheetCanDismiss(dismissal.allowsSwipeDismiss)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(theme.extra.warn.color)
                    .frame(height: borderHeight)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            .background {
                Button("") {
                    switch CommerceConfirmationPolicy.escapeRoute(
                        canDismiss: canDismiss,
                        submitting: submitting,
                        isConfirmation: isConfirmation
                    ) {
                    case .dismiss:
                        dismiss()
                    case .blockedFeedback:
                        onDismissBlocked?()
                    }
                }
                .keyboardShortcut(.escape, modifiers: [])
                .opacity(0)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

extension View {
    /// Applies the commerce-confirmation contract:
    /// no swipe/backdrop dismissal, warning top border,
    /// Escape dismissal only while the policy allows it.
    /// Gate explicit Cancel/Close controls with
    /// `CommerceConfirmationPolicy.dismissal(...)`.
    func linkpointCommerceConfirmation(
        canDismiss: Bool = true,
        submitting: Bool = false,
        isConfirmation: Bool = true,
        onDismissBlocked: (() -> Void)? = nil
    ) -> some View {
        modifier(
            CommerceConfirmationModifier(
                canDismiss: canDismiss,
                submitting: submitting,
                isConfirmation: isConfirmation,
                onDismissBlocked: onDismissBlocked
            )
        )
    }
}

// MARK: - Active-locale amounts (mirror cycle 1129)
//
// Android 53239dab ("chat, conference and buy-land
// formatting follow active UI locale") threads the
// active UI locale — not the process default — into
// buy-land area, price, balance, projected balance and
// shortfall amounts, grouping whole numbers per that
// locale (LocaleFormatters.formatInteger/formatLinden,
// projected balance via the formatSignedLinden seam).
//
// iOS audit at 1cf00085: chat timestamps already render
// through SwiftUI Text(Date, format:) under the
// Environment locale (SharedChatComponents), and the
// commerce seam above accepts an injected grouping
// closure — but its default is the ungrouped plain
// interpolation, and no locale-aware amount policy
// existed for buy-land/commerce callers to pass. That
// default is the genuine gap mirrored here; the seam
// itself is unchanged so existing callers keep their
// formatting until they adopt this policy.
//
// iOS parameters, never an Android/macOS copy: the
// caller passes the SwiftUI Environment locale (the
// active UI locale on iOS, single-window touch sheet
// included); Foundation NumberFormatter does the
// grouping in that locale. No process-default locale
// is read here, matching the Android contract that a
// UI-language switch re-formats amounts immediately.
enum ActiveLocaleAmountPolicy {
    /// Whole number grouped per `locale` (parcel area,
    /// sale price, shortfall): 12500 -> "12,500" in
    /// en_US, "12.500" in de_DE. Falls back to the
    /// plain interpolation only if Foundation cannot
    /// format the value.
    static func wholeNumber(
        _ value: Int,
        locale: Locale
    ) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = locale
        formatter.usesGroupingSeparator = true
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 0
        return formatter.string(
            from: NSNumber(value: value)
        ) ?? "\(value)"
    }

    /// Signed L$ amount grouped per `locale`, keeping
    /// the "-L$ X" negative shape of
    /// `CommerceConfirmationPolicy.formatSignedLinden`.
    static func signedLinden(
        _ amount: Int,
        locale: Locale
    ) -> String {
        CommerceConfirmationPolicy.formatSignedLinden(
            amount
        ) { wholeNumber($0, locale: locale) }
    }

    /// Commerce ledger rows (amount / current balance /
    /// projected balance) grouped per `locale` — the
    /// buy-land projected-balance arm of Android
    /// 53239dab, through the existing ledger seam.
    static func ledgerRows(
        amount: Int,
        currentBalance: Int?,
        locale: Locale
    ) -> [CommerceConfirmationPolicy.LedgerRow] {
        CommerceConfirmationPolicy.ledgerRows(
            amount: amount,
            currentBalance: currentBalance
        ) { wholeNumber($0, locale: locale) }
    }
}
