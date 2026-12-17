// Linkpoint for iOS — shared modal sheet chrome modifier.
//
// Centralizes the standard modal sheet presentation shell:
// - Single enclosing `NavigationStack`
// - Inline navigation bar title (`.navigationBarTitleDisplayMode(.inline)` on iOS)
// - Consistent dismiss toolbar button driven by `@Environment(\.dismiss)`
//
// Views that can also be hosted inside docked panels (such as `GroupChatView`
// and `AssetUploadView` in `LinkpointApp.panelBuilders()`) read
// `linkpointSheetPresentationContext` from the environment (or an explicit
// override) so docked panels omit the inert modal dismiss button while modal
// sheets display it.

import SwiftUI

/// Presentation host context for views using `SheetChromeModifier`.
enum SheetPresentationContext: Equatable, Sendable {
    /// Presented as a modal sheet; shows the toolbar dismiss button.
    case modalSheet
    /// Hosted inside a docked panel; omits the modal dismiss button.
    case dockedPanel
}

private struct LinkpointSheetPresentationContextKey: EnvironmentKey {
    static let defaultValue: SheetPresentationContext = .modalSheet
}

extension EnvironmentValues {
    /// Controls whether `SheetChromeModifier` renders a modal dismiss button.
    var linkpointSheetPresentationContext: SheetPresentationContext {
        get { self[LinkpointSheetPresentationContextKey.self] }
        set { self[LinkpointSheetPresentationContextKey.self] = newValue }
    }
}

/// Shared modal sheet navigation chrome: wraps content in a single
/// `NavigationStack`, applies an inline title, and adds a dismiss button when
/// presented as a modal sheet.
struct SheetChromeModifier: ViewModifier {
    private enum LabelText {
        case localized(LocalizedStringKey)
        case verbatim(String)
    }

    private let title: LabelText
    private let dismissLabel: LabelText
    let dismissPlacement: ToolbarItemPlacement
    let presentationContext: SheetPresentationContext?
    let embeddedInNavigationStack: Bool
    let onDismissRequest: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointSheetPresentationContext) private var environmentPresentationContext

    init(
        verbatimTitle: String,
        dismissLabel: L10nKey = L10n.Shell.Common.done,
        dismissPlacement: ToolbarItemPlacement = .confirmationAction,
        presentationContext: SheetPresentationContext? = nil,
        embeddedInNavigationStack: Bool = false,
        onDismissRequest: (() -> Void)? = nil
    ) {
        self.title = .verbatim(verbatimTitle)
        self.dismissLabel = .localized(dismissLabel.key)
        self.dismissPlacement = dismissPlacement
        self.presentationContext = presentationContext
        self.embeddedInNavigationStack = embeddedInNavigationStack
        self.onDismissRequest = onDismissRequest
    }

    init(
        title: L10nKey,
        dismissLabel: L10nKey = L10n.Shell.Common.done,
        dismissPlacement: ToolbarItemPlacement = .confirmationAction,
        presentationContext: SheetPresentationContext? = nil,
        embeddedInNavigationStack: Bool = false,
        onDismissRequest: (() -> Void)? = nil
    ) {
        self.title = .localized(title.key)
        self.dismissLabel = .localized(dismissLabel.key)
        self.dismissPlacement = dismissPlacement
        self.presentationContext = presentationContext
        self.embeddedInNavigationStack = embeddedInNavigationStack
        self.onDismissRequest = onDismissRequest
    }

    /// Resolves whether a dismiss button should be shown for the given
    /// explicit override, environment context, and navigation-stack embedding.
    static func shouldShowDismissButton(
        override: SheetPresentationContext?,
        environment: SheetPresentationContext,
        embeddedInNavigationStack: Bool = false
    ) -> Bool {
        !embeddedInNavigationStack && (override ?? environment) == .modalSheet
    }

    private var showsDismissButton: Bool {
        Self.shouldShowDismissButton(
            override: presentationContext,
            environment: environmentPresentationContext,
            embeddedInNavigationStack: embeddedInNavigationStack
        )
    }

    @ViewBuilder
    private func titled<V: View>(_ view: V) -> some View {
        switch title {
        case .localized(let key):
            view.navigationTitle(key)
        case .verbatim(let text):
            view.navigationTitle(text)
        }
    }

    @ViewBuilder
    private var dismissButtonLabel: some View {
        switch dismissLabel {
        case .localized(let key):
            Text(key)
        case .verbatim(let text):
            Text(text)
        }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if embeddedInNavigationStack {
            titled(content)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
        } else {
            NavigationStack {
                titled(content)
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
                    .toolbar {
                        if showsDismissButton {
                            ToolbarItem(placement: dismissPlacement) {
                                Button(
                                    action: {
                                        if let onDismissRequest {
                                            onDismissRequest()
                                        } else {
                                            dismiss()
                                        }
                                    },
                                    label: { dismissButtonLabel }
                                )
                            }
                        }
                    }
            }
        }
    }
}

extension View {
    /// Wraps this view in Linkpoint's standard modal sheet chrome using an
    /// explicit verbatim (already-formatted or dynamic) title while still
    /// requiring a localized `L10nKey` for the dismiss button.
    func linkpointSheetChrome(
        verbatimTitle: String,
        dismissLabel: L10nKey = L10n.Shell.Common.done,
        dismissPlacement: ToolbarItemPlacement = .confirmationAction,
        presentationContext: SheetPresentationContext? = nil,
        embeddedInNavigationStack: Bool = false,
        onDismissRequest: (() -> Void)? = nil
    ) -> some View {
        modifier(
            SheetChromeModifier(
                verbatimTitle: verbatimTitle,
                dismissLabel: dismissLabel,
                dismissPlacement: dismissPlacement,
                presentationContext: presentationContext,
                embeddedInNavigationStack: embeddedInNavigationStack,
                onDismissRequest: onDismissRequest
            )
        )
    }

    /// Typed `L10nKey` overload of `linkpointSheetChrome` so sheet titles and
    /// dismiss labels follow `.environment(\.locale, ...)`.
    func linkpointSheetChrome(
        title: L10nKey,
        dismissLabel: L10nKey = L10n.Shell.Common.done,
        dismissPlacement: ToolbarItemPlacement = .confirmationAction,
        presentationContext: SheetPresentationContext? = nil,
        embeddedInNavigationStack: Bool = false,
        onDismissRequest: (() -> Void)? = nil
    ) -> some View {
        modifier(
            SheetChromeModifier(
                title: title,
                dismissLabel: dismissLabel,
                dismissPlacement: dismissPlacement,
                presentationContext: presentationContext,
                embeddedInNavigationStack: embeddedInNavigationStack,
                onDismissRequest: onDismissRequest
            )
        )
    }
}
