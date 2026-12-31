// ReliabilityPrimitives.swift — shared SwiftUI confirmation and
// error-feedback primitives for Linkpoint iOS.
//
// Standardizes destructive action confirmations (title, explanatory
// message, .destructive + .cancel roles, explicit VoiceOver labels)
// and recoverable inline/sheet error banners (plain-language message,
// assertive VoiceOver live announcement, 48 pt minimum touch targets
// for Retry / Dismiss, Dynamic Type support).
//
// Pure SwiftUI + Foundation (no UIKit or linkpoint_base imports) so
// both LinkpointCore (SwiftPM macOS unit tests) and Linkpoint.app
// (Xcode iOS) compile and test these primitives directly.

import Foundation
import Observation
import SwiftUI

// MARK: - Destructive confirmation

/// Describes a pending destructive action awaiting explicit user
/// confirmation in a standardized SwiftUI `.alert`.
struct PendingDestructiveAction: Identifiable {
    let id: UUID
    let title: String
    let message: String
    let confirmLabel: String
    let cancelLabel: String
    let confirmAccessibilityLabel: String
    let cancelAccessibilityLabel: String
    let confirmAccessibilityIdentifier: String?
    let cancelAccessibilityIdentifier: String?
    let onConfirm: () -> Void

    init(
        id: UUID = UUID(),
        title: String,
        message: String,
        confirmLabel: String = "Delete",
        cancelLabel: String = "Cancel",
        confirmAccessibilityLabel: String? = nil,
        cancelAccessibilityLabel: String? = nil,
        confirmAccessibilityIdentifier: String? = nil,
        cancelAccessibilityIdentifier: String? = nil,
        onConfirm: @escaping () -> Void
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.confirmLabel = confirmLabel
        self.cancelLabel = cancelLabel
        self.confirmAccessibilityLabel = confirmAccessibilityLabel ?? confirmLabel
        self.cancelAccessibilityLabel = cancelAccessibilityLabel ?? cancelLabel
        self.confirmAccessibilityIdentifier = confirmAccessibilityIdentifier
        self.cancelAccessibilityIdentifier = cancelAccessibilityIdentifier
        self.onConfirm = onConfirm
    }

    init(
        id: UUID = UUID(),
        spec: ConfirmDestructiveSpec,
        cancelLabel: String = "Cancel",
        confirmAccessibilityLabel: String? = nil,
        cancelAccessibilityLabel: String? = nil,
        onConfirm: @escaping () -> Void
    ) {
        self.init(
            id: id,
            title: spec.title,
            message: spec.message,
            confirmLabel: spec.confirmLabel,
            cancelLabel: cancelLabel,
            confirmAccessibilityLabel: confirmAccessibilityLabel ?? spec.confirmLabel,
            cancelAccessibilityLabel: cancelAccessibilityLabel ?? cancelLabel,
            confirmAccessibilityIdentifier: spec.confirmAccessibilityId,
            cancelAccessibilityIdentifier: spec.dismissAccessibilityId,
            onConfirm: onConfirm
        )
    }

    /// Bridges `ConfirmDestructiveUndoPolicy` catalog entries into a
    /// `PendingDestructiveAction` presented by `.destructiveConfirmation`.
    static func fromPolicy(
        _ action: ConfirmDestructiveAction,
        name: String = "",
        secondary: String = "",
        count: Int = 0,
        cancelLabel: String = "Cancel",
        onConfirm: @escaping () -> Void
    ) -> PendingDestructiveAction {
        PendingDestructiveAction(
            spec: ConfirmDestructiveUndoPolicy.spec(
                for: action,
                name: name,
                secondary: secondary,
                count: count
            ),
            cancelLabel: cancelLabel,
            onConfirm: onConfirm
        )
    }

    /// Standardized confirmation for switching accounts while a live session
    /// is connected.
    static func switchSavedAccount(
        name: String,
        gridLabel: String,
        onConfirm: @escaping () -> Void
    ) -> PendingDestructiveAction {
        PendingDestructiveAction(
            title: "Switch Account?",
            message: "Disconnect from your active session and open the login screen for \"\(name)\" (\(gridLabel))?",
            confirmLabel: "Switch Account",
            cancelLabel: "Cancel",
            confirmAccessibilityLabel: "Switch to \(name) on \(gridLabel)",
            cancelAccessibilityLabel: "Cancel switching account",
            confirmAccessibilityIdentifier: "alt_switch_confirm",
            cancelAccessibilityIdentifier: "confirm_destructive_dismiss",
            onConfirm: onConfirm
        )
    }

    /// Executes the confirmed mutation.
    func confirm() {
        onConfirm()
    }
}

/// ViewModifier that presents a standardized confirmation `.alert`
/// whenever `action` is non-nil, running `onConfirm` only after the
/// user taps the `.destructive` confirm button.
struct DestructiveConfirmationModifier: ViewModifier {
    @Binding var action: PendingDestructiveAction?

    func body(content: Content) -> some View {
        content.alert(
            action?.title ?? "",
            isPresented: Binding(
                get: { action != nil },
                set: { presented in
                    if !presented { action = nil }
                }
            ),
            presenting: action
        ) { pending in
            confirmButton(for: pending)
            cancelButton(for: pending)
        } message: { pending in
            Text(pending.message)
        }
    }

    @ViewBuilder
    private func confirmButton(for pending: PendingDestructiveAction) -> some View {
        let base = Button(pending.confirmLabel, role: .destructive) {
            action = nil
            pending.confirm()
        }
        .accessibilityLabel(pending.confirmAccessibilityLabel)
        if let id = pending.confirmAccessibilityIdentifier {
            base.accessibilityIdentifier(id)
        } else {
            base
        }
    }

    @ViewBuilder
    private func cancelButton(for pending: PendingDestructiveAction) -> some View {
        let base = Button(pending.cancelLabel, role: .cancel) {
            action = nil
        }
        .accessibilityLabel(pending.cancelAccessibilityLabel)
        if let id = pending.cancelAccessibilityIdentifier {
            base.accessibilityIdentifier(id)
        } else {
            base
        }
    }
}

extension View {
    /// Presents a standardized destructive confirmation alert when
    /// `action` is non-nil.
    func destructiveConfirmation(_ action: Binding<PendingDestructiveAction?>) -> some View {
        modifier(DestructiveConfirmationModifier(action: action))
    }
}

// MARK: - Inline & sheet-level error feedback

/// Immutable value describing a currently displayed action error.
struct ActionErrorItem: Identifiable, Equatable {
    let id: UUID
    let message: String
    let retryLabel: String
    let accessibilityIdentifier: String?

    init(
        id: UUID = UUID(),
        message: String,
        retryLabel: String = "Retry",
        accessibilityIdentifier: String? = nil
    ) {
        self.id = id
        self.message = message
        self.retryLabel = retryLabel
        self.accessibilityIdentifier = accessibilityIdentifier
    }
}

/// `@MainActor` feedback state helper for inline and sheet-level
/// operation failures. Stores the visible `ActionErrorItem` alongside
/// an optional retry callback so views can present `ActionErrorBanner`
/// cleanly without duplicating error/retry state boilerplate.
@MainActor
@Observable
final class ActionErrorFeedbackState {
    private(set) var currentError: ActionErrorItem?
    @ObservationIgnored private var retryHandler: (() -> Void)?

    var hasError: Bool { currentError != nil }
    var canRetry: Bool { retryHandler != nil }

    func show(
        _ message: String,
        retryLabel: String = "Retry",
        accessibilityIdentifier: String? = nil,
        onRetry: (() -> Void)? = nil
    ) {
        currentError = ActionErrorItem(
            message: message,
            retryLabel: retryLabel,
            accessibilityIdentifier: accessibilityIdentifier
        )
        retryHandler = onRetry
    }

    func dismiss() {
        currentError = nil
        retryHandler = nil
    }

    func retry() {
        retryHandler?()
    }
}

/// Shared inline / sheet-level error banner with assertive VoiceOver
/// announcements, Dynamic Type support, and 48 pt minimum touch targets
/// for optional Retry and Dismiss actions.
struct ActionErrorBanner: View {
    let message: String
    var retryLabel: String = "Retry"
    var onRetry: (() -> Void)?
    var onDismiss: (() -> Void)?
    var messageAccessibilityIdentifier: String?
    var retryAccessibilityIdentifier: String?
    var dismissAccessibilityIdentifier: String?

    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(theme.scheme.error.color)
                    .accessibilityHidden(true)
                messageText
            }
            if onRetry != nil || onDismiss != nil {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if let onRetry {
                        retryButton(action: onRetry)
                    }
                    if let onDismiss {
                        dismissButton(action: onDismiss)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            theme.scheme.error.color.opacity(0.12),
            in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
        )
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                .stroke(theme.scheme.error.color.opacity(0.35), lineWidth: 1)
        }
        .linkpointAssertiveAlert(message)
    }

    @ViewBuilder
    private var messageText: some View {
        let base = Text(message)
            .linkpointFont(.callout)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        if let id = messageAccessibilityIdentifier {
            base.accessibilityIdentifier(id)
        } else {
            base
        }
    }

    @ViewBuilder
    private func retryButton(action: @escaping () -> Void) -> some View {
        let base = Button(retryLabel, action: action)
            .buttonStyle(.borderedProminent)
            .frame(minWidth: 48, minHeight: 48)
            .accessibilityLabel(retryLabel)
        if let id = retryAccessibilityIdentifier {
            base.accessibilityIdentifier(id)
        } else {
            base
        }
    }

    @ViewBuilder
    private func dismissButton(action: @escaping () -> Void) -> some View {
        let base = Button(L10n.Common.dismiss.key, action: action)
            .buttonStyle(.bordered)
            .frame(minWidth: 48, minHeight: 48)
            .accessibilityLabel(L10n.Chrome.dismissError.key)
        if let id = dismissAccessibilityIdentifier {
            base.accessibilityIdentifier(id)
        } else {
            base
        }
    }
}


/// Session 2060: pure gating for the state-block host
/// below, mirroring Android `LinkpointStateBlock`
/// (StatePrimitives.kt, f369bfd3 feedback-card arm):
/// only the error kind is active, the feedback-card
/// border draws only for error or Brutalist (other
/// kinds keep the themed-card default border), and
/// the accent bar shows for error/offline/stale.
enum LinkpointStateBlockChromePolicy {
    static func isActive(kind: StateBlockKind) -> Bool {
        kind == .error
    }

    static func feedbackBorderApplies(
        kind: StateBlockKind, isBrutalist: Bool
    ) -> Bool {
        kind == .error || isBrutalist
    }

    static func accentBarApplies(
        kind: StateBlockKind
    ) -> Bool {
        switch kind {
        case .error, .offline, .stale: return true
        case .empty, .loading: return false
        }
    }
}

/// Session 2060: SwiftUI host for the shared state kit
/// (`StateBlockPlan`, cycle 567 policy, previously
/// hostless -- G-567-1), adopting the s2050
/// `FeedbackCardChromePolicy` exactly as Android
/// `LinkpointStateBlock` does (f369bfd3): accent
/// primary for empty/loading, error for error, warn
/// for offline, onSurfaceVariant for stale (never an
/// ok/live colour); the error kind alone gets the
/// subtle error container tint and is the only active
/// kind; the feedback border draws only for error or
/// Brutalist, other kinds keep the card-style default
/// border; icon box, icon tint and the mono/tracked/
/// uppercase-when-labels title all come from the
/// resolved chrome. iOS parameters: 44 pt CTA floor
/// from the plan, 520 pt maximum content width,
/// Environment locale for title casing, assertive
/// VoiceOver for error and polite otherwise. The
/// indeterminate loader replaces the icon chip for a
/// loading block without progress (Android
/// CrystalLoader arm; ProgressView here).
struct LinkpointStateBlockView: View {
    let plan: StateBlockPlan
    var onPrimaryAction: (() -> Void)?
    var onSecondaryAction: (() -> Void)?
    /// Session 2061: call-site adoption may keep its own
    /// established identifiers (AsyncLoadStateView
    /// prefixes); nil keeps the state-block defaults.
    var containerAccessibilityIdentifier: String?
    var primaryAccessibilityIdentifier: String?

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast)
    private var highContrast
    @Environment(\.locale) private var locale

    private var isBrutalist: Bool {
        SemanticLookPrimitivesPolicy
            .resolveCanonicalKey(theme.layout.key)
            == "brutalist"
    }

    private var accent: LinkpointRGB {
        switch plan.kind {
        case .empty, .loading:
            return theme.scheme.primary
        case .error:
            return theme.scheme.error
        case .offline:
            return theme.extra.warn
        case .stale:
            return theme.scheme.onSurfaceVariant
        }
    }

    private var errorTint: SubtleContainerTint? {
        plan.kind == .error
            ? theme.scheme.subtleContainerTint(tone: .error)
            : nil
    }

    private var chrome: FeedbackCardChromePolicy.Chrome {
        FeedbackCardChromePolicy.resolve(
            isBrutalist: isBrutalist,
            accent: accent,
            isActive: LinkpointStateBlockChromePolicy
                .isActive(kind: plan.kind),
            outlineVariant: theme.scheme.outlineVariant,
            surfaceContainerLowest:
                theme.scheme.surfaceContainerLowest,
            containerColor: errorTint?.color,
            cardSurface: theme.scheme.surface,
            cardContrastSurface:
                theme.scheme.surfaceContainerHigh,
            panelSurface: theme.scheme.surfaceContainer,
            controlBorderWidthPt:
                Double(theme.controlBorderWidth),
            highContrast: highContrast || theme.highContrast,
            uppercaseLabels: theme.layout.uppercaseHeaders,
            headerLetterSpacing:
                Double(theme.layout.headerLetterSpacing),
            cardBorderPresent: theme.layout.borderWidth > 0)
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: theme.layout.cornerMedium)
    }

    @ViewBuilder
    private var messageText: some View {
        let base = Text(plan.message)
            .linkpointFont(14)
            .foregroundStyle(
                theme.scheme.onSurfaceVariant.color)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
        if plan.kind.announcesAssertively {
            base.linkpointAssertiveAlert(plan.message)
        } else {
            base.linkpointPoliteStatus(plan.message)
        }
    }

    var body: some View {
        let resolved = chrome
        let feedbackBorder =
            LinkpointStateBlockChromePolicy
                .feedbackBorderApplies(
                    kind: plan.kind,
                    isBrutalist: isBrutalist)
            ? resolved.border : nil
        let defaultBorder = feedbackBorder == nil
            && SemanticLookPrimitivesPolicy.cardChrome(
                look: theme.layout.semanticLook,
                cornerMedium:
                    Double(theme.layout.cornerMedium),
                borderWidth:
                    Double(theme.layout.borderWidth),
                clickable: false,
                useDefaultBorder: plan.kind != .error
                    && !isBrutalist).hasBorder
        VStack(spacing: 12) {
            if plan.showsIndeterminateLoader {
                ProgressView()
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: plan.kind.symbolName)
                    .foregroundStyle(
                        resolved.iconTint.color
                            .opacity(resolved.iconTintAlpha))
                    .frame(width: 44, height: 44)
                    .background(
                        resolved.iconBoxContainer.color
                            .opacity(resolved.iconBoxAlpha),
                        in: RoundedRectangle(
                            cornerRadius:
                                theme.layout.cornerSmall))
                    .overlay {
                        if let iconBoxBorder =
                            resolved.iconBoxBorder {
                            RoundedRectangle(
                                cornerRadius:
                                    theme.layout.cornerSmall)
                                .strokeBorder(
                                    iconBoxBorder.color.color
                                        .opacity(
                                            iconBoxBorder.alpha),
                                    lineWidth: CGFloat(
                                        iconBoxBorder.widthPt))
                        }
                    }
                    .accessibilityHidden(true)
            }
            if let title = plan.title {
                Text(FeedbackCardChromePolicy.formatTitle(
                    title, chrome: resolved, locale: locale))
                    .linkpointFont(
                        15,
                        design: resolved.headerUsesMono
                            ? .monospaced : nil)
                    .fontWeight(.semibold)
                    .tracking(CGFloat(
                        resolved.headerLetterSpacing ?? 0))
                    .foregroundStyle(
                        theme.scheme.onSurface.color)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            messageText
            if let progress = plan.progress {
                ProgressView(value: progress, total: 1)
                    .tint(accent.color)
                    .frame(maxWidth: .infinity)
            }
            if let diagnosticLog = plan.diagnosticLog {
                Text(diagnosticLog)
                    .linkpointFont(12, design: .monospaced)
                    .foregroundStyle(
                        theme.scheme.onSurfaceVariant.color)
                    .frame(
                        maxWidth: .infinity,
                        alignment: .leading)
                    .padding(12)
                    .background(
                        theme.scheme.surfaceContainerLowest
                            .color,
                        in: RoundedRectangle(
                            cornerRadius:
                                theme.layout.cornerSmall))
                    .overlay {
                        RoundedRectangle(
                            cornerRadius:
                                theme.layout.cornerSmall)
                            .strokeBorder(
                                theme.scheme.outlineVariant
                                    .color,
                                lineWidth: 1)
                    }
            }
            if plan.primaryActionLabel != nil
                || plan.secondaryActionLabel != nil {
                HStack(spacing: 8) {
                    if let label = plan.secondaryActionLabel,
                       let onSecondaryAction {
                        Button(label, action: onSecondaryAction)
                            .buttonStyle(.bordered)
                            .frame(
                                minHeight: CGFloat(
                                    plan.minimumCtaHeightPt))
                            .accessibilityIdentifier(
                                "linkpoint_state_block_secondary_cta")
                    }
                    if let label = plan.primaryActionLabel,
                       let onPrimaryAction {
                        Button(label, action: onPrimaryAction)
                            .buttonStyle(.borderedProminent)
                            .frame(
                                minHeight: CGFloat(
                                    plan.minimumCtaHeightPt))
                            .accessibilityIdentifier(
                                primaryAccessibilityIdentifier
                                    ?? "linkpoint_state_block_primary_cta")
                    }
                }
            }
        }
        .padding(16)
        .frame(
            maxWidth: CGFloat(plan.maximumContentWidthPt))
        .frame(maxWidth: .infinity)
        .background(theme.scheme.surface.color, in: cardShape)
        .background {
            if let errorTint {
                cardShape.fill(
                    errorTint.color.color
                        .opacity(errorTint.alpha))
            }
        }
        .overlay(alignment: .leading) {
            if LinkpointStateBlockChromePolicy
                .accentBarApplies(kind: plan.kind) {
                Rectangle()
                    .fill(accent.color)
                    .frame(width: 3)
                    .clipShape(cardShape)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay {
            if let feedbackBorder {
                cardShape.strokeBorder(
                    feedbackBorder.color.color
                        .opacity(feedbackBorder.alpha),
                    lineWidth: CGFloat(feedbackBorder.widthPt))
                    .allowsHitTesting(false)
            } else if defaultBorder {
                cardShape.strokeBorder(
                    theme.scheme.outlineVariant.color,
                    lineWidth: theme.effectiveCardBorderWidth)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityIdentifier(
            containerAccessibilityIdentifier
                ?? plan.kind.accessibilityIdentifier)
    }
}


/// Session 2061: AsyncLoadStateView call-site adoption
/// of the s2060 state-block host. Loading maps to the
/// loading kind (indeterminate loader, polite), timed
/// out and error both map to the error kind (assertive,
/// feedback border, accent bar) -- timeout is a failure
/// the user can retry, never an empty/offline state.
/// Idle/loaded render caller content and empty keeps
/// the caller's emptyContent, so those map to nil.
/// Retry is offered only on the retryable arms and
/// only with a handler; a blank message or a blank
/// retry label with a handler rejects the plan and the
/// view falls back to its previous row/banner, so no
/// arm can render blank or a dead CTA.
enum AsyncLoadStateBlockPolicy {
    static func blockKind(
        for kind: AsyncStateKind
    ) -> StateBlockKind? {
        switch kind {
        case .loading: return .loading
        case .timedOut, .error: return .error
        case .idle, .loaded, .empty: return nil
        }
    }

    static func plan(
        kind: AsyncStateKind,
        message: String,
        retryLabel: String,
        hasRetryHandler: Bool,
        reduceMotion: Bool,
        sceneActive: Bool
    ) -> StateBlockPlan? {
        guard let blockKind = blockKind(for: kind) else {
            return nil
        }
        let offersRetry = (kind == .timedOut
            || kind == .error) && hasRetryHandler
        return try? SharedStateSimStatsPolicy
            .stateBlockPlan(
                kind: blockKind,
                title: nil,
                message: message,
                progress: nil,
                diagnosticLog: nil,
                primaryActionLabel: offersRetry
                    ? retryLabel : nil,
                hasPrimaryHandler: offersRetry,
                secondaryActionLabel: nil,
                hasSecondaryHandler: false,
                reduceMotion: reduceMotion,
                sceneActive: sceneActive
            ).get()
    }
}

/// Shared SwiftUI state view adapter mapping `AsyncLoadState` to loading,
/// loaded, empty, timed-out, and error states using `AccessibleLoadingRow`
/// and the s2060 `LinkpointStateBlockView` host
/// (s2061 adoption; row/banner remain the fallback
/// when a plan rejects).
struct AsyncLoadStateView<Value, LoadedContent: View, EmptyContent: View>: View {
    let state: AsyncLoadState<Value>
    let loadingMessage: String
    let emptyMessage: String?
    let timeoutMessage: String?
    let errorMessage: String?
    let retryLabel: String
    let accessibilityIdentifierPrefix: String?
    let onRetry: (() -> Void)?
    @ViewBuilder let emptyContent: (String) -> EmptyContent
    @ViewBuilder let content: (Value) -> LoadedContent
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private func stateBlockPlan(
        kind: AsyncStateKind, message: String
    ) -> StateBlockPlan? {
        AsyncLoadStateBlockPolicy.plan(
            kind: kind,
            message: message,
            retryLabel: retryLabel,
            hasRetryHandler: onRetry != nil,
            reduceMotion: reduceMotion,
            sceneActive: scenePhase == .active)
    }

    private func containerId(
        _ kind: AsyncStateKind
    ) -> String? {
        accessibilityIdentifierPrefix.flatMap {
            AsyncStateFeedbackPolicy
                .containerIdentifier(prefix: $0, kind: kind)
        }
    }

    init(
        state: AsyncLoadState<Value>,
        loadingMessage: String = "Loading…",
        emptyMessage: String? = nil,
        timeoutMessage: String? = nil,
        errorMessage: String? = nil,
        retryLabel: String = "Retry",
        accessibilityIdentifierPrefix: String? = nil,
        onRetry: (() -> Void)? = nil,
        @ViewBuilder emptyContent: @escaping (String) -> EmptyContent,
        @ViewBuilder content: @escaping (Value) -> LoadedContent
    ) {
        self.state = state
        self.loadingMessage = loadingMessage
        self.emptyMessage = emptyMessage
        self.timeoutMessage = timeoutMessage
        self.errorMessage = errorMessage
        self.retryLabel = retryLabel
        self.accessibilityIdentifierPrefix = accessibilityIdentifierPrefix
        self.onRetry = onRetry
        self.emptyContent = emptyContent
        self.content = content
    }

    var body: some View {
        switch state {
        case .idle:
            EmptyView()
        case .loading(let label):
            let resolved = AsyncStateFeedbackPolicy.resolveMessage(
                primary: label,
                override: nil,
                fallback: loadingMessage
            )
            if let plan = stateBlockPlan(
                kind: .loading, message: resolved) {
                LinkpointStateBlockView(
                    plan: plan,
                    containerAccessibilityIdentifier:
                        containerId(.loading))
            } else {
                let row = AccessibleLoadingRow(
                    resolved, font: .subheadline)
                if let id = containerId(.loading) {
                    row.accessibilityIdentifier(id)
                } else {
                    row
                }
            }
        case .loaded(let value):
            content(value)
        case .empty(let message):
            let resolved = AsyncStateFeedbackPolicy.resolveMessage(
                primary: message,
                override: emptyMessage,
                fallback: AsyncStateFeedbackPolicy.englishDefaults["async_state_empty_default"]
                    ?? "Nothing to display yet."
            )
            let view = emptyContent(resolved)
            if let prefix = accessibilityIdentifierPrefix,
               let id = AsyncStateFeedbackPolicy.containerIdentifier(prefix: prefix, kind: .empty) {
                view.accessibilityIdentifier(id)
            } else {
                view
            }
        case .timedOut(let message):
            let resolved = AsyncStateFeedbackPolicy.resolveMessage(
                primary: message,
                override: timeoutMessage,
                fallback: AsyncStateFeedbackPolicy.englishDefaults["async_state_timeout_default"]
                    ?? "This request timed out. Please try again."
            )
            if let plan = stateBlockPlan(
                kind: .timedOut, message: resolved) {
                LinkpointStateBlockView(
                    plan: plan,
                    onPrimaryAction: onRetry,
                    containerAccessibilityIdentifier:
                        containerId(.timedOut),
                    primaryAccessibilityIdentifier:
                        accessibilityIdentifierPrefix
                            .map { $0 + "_retry" })
            } else {
                ActionErrorBanner(
                    message: resolved,
                    retryLabel: retryLabel,
                    onRetry: onRetry,
                    messageAccessibilityIdentifier:
                        containerId(.timedOut),
                    retryAccessibilityIdentifier:
                        accessibilityIdentifierPrefix
                            .map { $0 + "_retry" })
            }
        case .error(let message):
            let resolved = AsyncStateFeedbackPolicy.resolveMessage(
                primary: message,
                override: errorMessage,
                fallback: AsyncStateFeedbackPolicy.englishDefaults["async_state_error_default"]
                    ?? "Something went wrong. Please try again."
            )
            if let plan = stateBlockPlan(
                kind: .error, message: resolved) {
                LinkpointStateBlockView(
                    plan: plan,
                    onPrimaryAction: onRetry,
                    containerAccessibilityIdentifier:
                        containerId(.error),
                    primaryAccessibilityIdentifier:
                        accessibilityIdentifierPrefix
                            .map { $0 + "_retry" })
            } else {
                ActionErrorBanner(
                    message: resolved,
                    retryLabel: retryLabel,
                    onRetry: onRetry,
                    messageAccessibilityIdentifier:
                        containerId(.error),
                    retryAccessibilityIdentifier:
                        accessibilityIdentifierPrefix
                            .map { $0 + "_retry" })
            }
        }
    }
}

extension AsyncLoadStateView where EmptyContent == AnyView {
    init(
        state: AsyncLoadState<Value>,
        loadingMessage: String = "Loading…",
        emptyMessage: String? = nil,
        timeoutMessage: String? = nil,
        errorMessage: String? = nil,
        retryLabel: String = "Retry",
        accessibilityIdentifierPrefix: String? = nil,
        onRetry: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Value) -> LoadedContent
    ) {
        self.state = state
        self.loadingMessage = loadingMessage
        self.emptyMessage = emptyMessage
        self.timeoutMessage = timeoutMessage
        self.errorMessage = errorMessage
        self.retryLabel = retryLabel
        self.accessibilityIdentifierPrefix = accessibilityIdentifierPrefix
        self.onRetry = onRetry
        self.emptyContent = { message in
            AnyView(
                Text(message)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            )
        }
        self.content = content
    }
}

// Non-UIKit linkpointPoliteStatus / linkpointAssertiveAlert
// fallbacks live in AccessibleControls.swift (single definition
// site; do not re-add a second one here).
