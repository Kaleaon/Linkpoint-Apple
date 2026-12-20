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
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 10)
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

/// Shared SwiftUI state view adapter mapping `AsyncLoadState` to loading,
/// loaded, empty, timed-out, and error states using `AccessibleLoadingRow`
/// and `ActionErrorBanner`.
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
            let row = AccessibleLoadingRow(resolved, font: .subheadline)
            if let prefix = accessibilityIdentifierPrefix,
               let id = AsyncStateFeedbackPolicy.containerIdentifier(prefix: prefix, kind: .loading) {
                row.accessibilityIdentifier(id)
            } else {
                row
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
            ActionErrorBanner(
                message: resolved,
                retryLabel: retryLabel,
                onRetry: onRetry,
                messageAccessibilityIdentifier: accessibilityIdentifierPrefix.flatMap {
                    AsyncStateFeedbackPolicy.containerIdentifier(prefix: $0, kind: .timedOut)
                },
                retryAccessibilityIdentifier: accessibilityIdentifierPrefix.map { $0 + "_retry" }
            )
        case .error(let message):
            let resolved = AsyncStateFeedbackPolicy.resolveMessage(
                primary: message,
                override: errorMessage,
                fallback: AsyncStateFeedbackPolicy.englishDefaults["async_state_error_default"]
                    ?? "Something went wrong. Please try again."
            )
            ActionErrorBanner(
                message: resolved,
                retryLabel: retryLabel,
                onRetry: onRetry,
                messageAccessibilityIdentifier: accessibilityIdentifierPrefix.flatMap {
                    AsyncStateFeedbackPolicy.containerIdentifier(prefix: $0, kind: .error)
                },
                retryAccessibilityIdentifier: accessibilityIdentifierPrefix.map { $0 + "_retry" }
            )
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
