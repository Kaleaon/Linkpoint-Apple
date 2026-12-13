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
    let onConfirm: () -> Void

    init(
        id: UUID = UUID(),
        title: String,
        message: String,
        confirmLabel: String = "Delete",
        cancelLabel: String = "Cancel",
        confirmAccessibilityLabel: String? = nil,
        cancelAccessibilityLabel: String? = nil,
        onConfirm: @escaping () -> Void
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.confirmLabel = confirmLabel
        self.cancelLabel = cancelLabel
        self.confirmAccessibilityLabel = confirmAccessibilityLabel ?? confirmLabel
        self.cancelAccessibilityLabel = cancelAccessibilityLabel ?? cancelLabel
        self.onConfirm = onConfirm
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
            Button(pending.confirmLabel, role: .destructive) {
                action = nil
                pending.confirm()
            }
            .accessibilityLabel(pending.confirmAccessibilityLabel)
            Button(pending.cancelLabel, role: .cancel) {
                action = nil
            }
            .accessibilityLabel(pending.cancelAccessibilityLabel)
        } message: { pending in
            Text(pending.message)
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
final class ActionErrorFeedbackState: ObservableObject {
    @Published private(set) var currentError: ActionErrorItem?
    private var retryHandler: (() -> Void)?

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
    var onRetry: (() -> Void)? = nil
    var onDismiss: (() -> Void)? = nil
    var messageAccessibilityIdentifier: String? = nil
    var retryAccessibilityIdentifier: String? = nil
    var dismissAccessibilityIdentifier: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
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
            Color.red.opacity(0.12),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.red.opacity(0.35), lineWidth: 1)
        )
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
        let base = Button("Dismiss", action: action)
            .buttonStyle(.bordered)
            .frame(minWidth: 48, minHeight: 48)
            .accessibilityLabel("Dismiss error")
        if let id = dismissAccessibilityIdentifier {
            base.accessibilityIdentifier(id)
        } else {
            base
        }
    }
}

#if canImport(SwiftUI) && !canImport(UIKit)
// s1128: linkpointAssertiveAlert and linkpointPoliteStatus are defined
// in AccessibleControls.swift inside
// #if canImport(SwiftUI) && canImport(UIKit), so they do not
// exist in the SwiftPM macOS build that also compiles
// ReliabilityPrimitives.swift and SharedChatComponents.swift.
// Non-UIKit fallbacks with the same signatures: one combined
// accessibility element labelled with the announcement (there is
// no UIAccessibility announcement post off UIKit; the iOS build
// keeps the live regions from AccessibleControls).
extension View {
    @ViewBuilder
    func linkpointAssertiveAlert(_ announcement: String? = nil) -> some View {
        if let announcement, !announcement.isEmpty {
            self
                .accessibilityElement(children: .combine)
                .accessibilityLabel(announcement)
        } else {
            self
        }
    }

    @ViewBuilder
    func linkpointPoliteStatus(_ announcement: String? = nil) -> some View {
        if let announcement, !announcement.isEmpty {
            self
                .accessibilityElement(children: .combine)
                .accessibilityLabel(announcement)
        } else {
            self
        }
    }
}
#endif
