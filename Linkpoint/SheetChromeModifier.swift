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
    let title: String
    let dismissLabel: String
    let dismissPlacement: ToolbarItemPlacement
    let presentationContext: SheetPresentationContext?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointSheetPresentationContext) private var environmentPresentationContext

    init(
        title: String,
        dismissLabel: String = "Done",
        dismissPlacement: ToolbarItemPlacement = .confirmationAction,
        presentationContext: SheetPresentationContext? = nil
    ) {
        self.title = title
        self.dismissLabel = dismissLabel
        self.dismissPlacement = dismissPlacement
        self.presentationContext = presentationContext
    }

    /// Resolves whether a dismiss button should be shown for the given
    /// explicit override and environment context.
    static func shouldShowDismissButton(
        override: SheetPresentationContext?,
        environment: SheetPresentationContext
    ) -> Bool {
        (override ?? environment) == .modalSheet
    }

    private var showsDismissButton: Bool {
        Self.shouldShowDismissButton(
            override: presentationContext,
            environment: environmentPresentationContext
        )
    }

    func body(content: Content) -> some View {
        NavigationStack {
            content
                .navigationTitle(title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    if showsDismissButton {
                        ToolbarItem(placement: dismissPlacement) {
                            Button(dismissLabel) { dismiss() }
                        }
                    }
                }
        }
    }
}

extension View {
    /// Wraps this view in Linkpoint's standard modal sheet chrome.
    func linkpointSheetChrome(
        title: String,
        dismissLabel: String = "Done",
        dismissPlacement: ToolbarItemPlacement = .confirmationAction,
        presentationContext: SheetPresentationContext? = nil
    ) -> some View {
        modifier(
            SheetChromeModifier(
                title: title,
                dismissLabel: dismissLabel,
                dismissPlacement: dismissPlacement,
                presentationContext: presentationContext
            )
        )
    }
}
