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

/// Mirror c983: whether the host currently allows
/// interactive (swipe/backdrop) dismissal. Guarded
/// hosts (`interactiveDismissDisabled`) feed the same
/// predicate here so swipe/backdrop close-cue
/// attribution (s1850) stays silent while dismissal
/// is guarded -- a disappearance then cannot be a
/// user swipe. Default true: unguarded sheets keep
/// s1850 behaviour. Set it OUTSIDE (after)
/// `linkpointSheetChrome` in the modifier chain, or
/// the environment value never reaches the chrome.
/// The chrome resets it to true for its content
/// (s1851), so a guarded sheet's feed never leaks
/// into nested sheets -- each nested host feeds
/// its own guard, or keeps the default.
struct LinkpointSheetCanDismissKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var linkpointSheetCanDismiss: Bool {
        get { self[LinkpointSheetCanDismissKey.self] }
        set { self[LinkpointSheetCanDismissKey.self] = newValue }
    }
}

extension View {
    /// Feed the host's interactive-dismiss guard into
    /// sheet close-cue attribution (c983). Pass the
    /// negation of the `interactiveDismissDisabled`
    /// predicate, outside `linkpointSheetChrome`.
    func linkpointSheetCanDismiss(
        _ canDismiss: Bool
    ) -> some View {
        environment(\.linkpointSheetCanDismiss, canDismiss)
    }
}

/// Shared modal sheet navigation chrome: wraps content in a single
/// `NavigationStack`, applies an inline title, and adds a dismiss button when
/// presented as a modal sheet.
struct SheetChromeModifier: ViewModifier {
    private enum LabelText {
        case localized(L10nKey)
        case verbatim(String)
    }

    private let title: LabelText
    private let dismissLabel: LabelText
    let dismissPlacement: ToolbarItemPlacement
    let presentationContext: SheetPresentationContext?
    let embeddedInNavigationStack: Bool
    let showsDismissButtonOverride: Bool?
    private let onDismiss: (() -> Void)?
    // Session 2056: phone-sheet compact chrome
    // host inputs (s2055 policy). Nil surface
    // keeps every other sheet unchanged.
    let phoneSheetSurface:
        PhoneSheetCompactChromePolicy.Surface?
    private let onDismissBlocked: (() -> Void)?
    private let presentationBackgroundOverride: AnyShapeStyle?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    // Session 1847: optional so docked panels, previews
    // and the visionOS immersive space (no VoiceStore
    // injected) stay silent instead of crashing.
    @Environment(VoiceStore.self) private var voiceStore: VoiceStore?
    @State private var closeAudio = ModalTransitionCloseAudioPolicy()
    // Session 1850 (c982): swipe/backdrop attribution.
    @State private var swipeAttribution =
        SheetSwipeBackdropCloseAttribution()
    @State private var swipeGeneration = 0
    @Environment(\.linkpointSheetPresentationContext) private var environmentPresentationContext
    // Mirror c983: guarded-host canDismiss feed.
    @Environment(\.linkpointSheetCanDismiss)
    private var environmentCanDismiss
    @Environment(\.linkpointTheme) private var theme

    init(
        verbatimTitle: String,
        dismissLabel: L10nKey = L10n.Shell.Common.done,
        dismissPlacement: ToolbarItemPlacement = .confirmationAction,
        presentationContext: SheetPresentationContext? = nil,
        embeddedInNavigationStack: Bool = false,
        showsDismissButton: Bool? = nil,
        onDismiss: (() -> Void)? = nil,
        phoneSheetSurface:
            PhoneSheetCompactChromePolicy.Surface? = nil,
        onDismissBlocked: (() -> Void)? = nil,
        presentationBackground: AnyShapeStyle? = nil
    ) {
        self.title = .verbatim(verbatimTitle)
        self.dismissLabel = .localized(dismissLabel)
        self.dismissPlacement = dismissPlacement
        self.presentationContext = presentationContext
        self.embeddedInNavigationStack = embeddedInNavigationStack
        self.showsDismissButtonOverride = showsDismissButton
        self.onDismiss = onDismiss
        self.phoneSheetSurface = phoneSheetSurface
        self.onDismissBlocked = onDismissBlocked
        self.presentationBackgroundOverride = presentationBackground
    }

    init(
        title: String,
        dismissLabel: L10nKey,
        dismissPlacement: ToolbarItemPlacement = .confirmationAction,
        presentationContext: SheetPresentationContext? = nil,
        embeddedInNavigationStack: Bool = false,
        showsDismissButton: Bool? = nil,
        onDismiss: (() -> Void)? = nil,
        phoneSheetSurface:
            PhoneSheetCompactChromePolicy.Surface? = nil,
        onDismissBlocked: (() -> Void)? = nil,
        presentationBackground: AnyShapeStyle? = nil
    ) {
        self.title = .verbatim(title)
        self.dismissLabel = .localized(dismissLabel)
        self.dismissPlacement = dismissPlacement
        self.presentationContext = presentationContext
        self.embeddedInNavigationStack = embeddedInNavigationStack
        self.showsDismissButtonOverride = showsDismissButton
        self.onDismiss = onDismiss
        self.phoneSheetSurface = phoneSheetSurface
        self.onDismissBlocked = onDismissBlocked
        self.presentationBackgroundOverride = presentationBackground
    }

    init(
        title: L10nKey,
        dismissLabel: L10nKey = L10n.Shell.Common.done,
        dismissPlacement: ToolbarItemPlacement = .confirmationAction,
        presentationContext: SheetPresentationContext? = nil,
        embeddedInNavigationStack: Bool = false,
        showsDismissButton: Bool? = nil,
        onDismiss: (() -> Void)? = nil,
        phoneSheetSurface:
            PhoneSheetCompactChromePolicy.Surface? = nil,
        onDismissBlocked: (() -> Void)? = nil,
        presentationBackground: AnyShapeStyle? = nil
    ) {
        self.title = .localized(title)
        self.dismissLabel = .localized(dismissLabel)
        self.dismissPlacement = dismissPlacement
        self.presentationContext = presentationContext
        self.embeddedInNavigationStack = embeddedInNavigationStack
        self.showsDismissButtonOverride = showsDismissButton
        self.onDismiss = onDismiss
        self.phoneSheetSurface = phoneSheetSurface
        self.onDismissBlocked = onDismissBlocked
        self.presentationBackgroundOverride = presentationBackground
    }

    /// Resolves whether modal presentation modifiers
    /// (`.presentationCornerRadius`, `.presentationBackground`,
    /// `.linkpointSheetPaneTitle`) should be applied for this host.
    /// Skipped for docked panels and embedded navigation stacks so
    /// split layouts remain intact.
    static func shouldApplyModalPresentationChrome(
        override: SheetPresentationContext?,
        environment: SheetPresentationContext,
        embeddedInNavigationStack: Bool = false
    ) -> Bool {
        !embeddedInNavigationStack && (override ?? environment) == .modalSheet
    }

    /// Resolves the sheet presentation corner radius for the given layout
    /// pack and host context: `layout.cornerLarge` for modal sheets, `nil`
    /// for docked panels or embedded navigation stacks.
    static func resolvedPresentationCornerRadius(
        layout: LayoutPack,
        override: SheetPresentationContext?,
        environment: SheetPresentationContext,
        embeddedInNavigationStack: Bool = false
    ) -> CGFloat? {
        guard shouldApplyModalPresentationChrome(
            override: override,
            environment: environment,
            embeddedInNavigationStack: embeddedInNavigationStack
        ) else {
            return nil
        }
        return layout.cornerLarge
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

    /// Session 2056: phone-sheet host verdicts
    /// (Android a51712c8 via s2055 policy). A nil
    /// surface is not a phone sheet: no close
    /// identifier is imposed and the close stays
    /// enabled exactly as before. A phone sheet
    /// carries ONE close identifier (explicit in
    /// its spec, else tool_panel_close) and its
    /// close is enabled when the host can dismiss
    /// or a dismiss-blocked handler can explain
    /// the refusal; only a sheet that can neither
    /// dismiss nor explain disables it.
    static func phoneSheetCloseIdentifier(
        surface: PhoneSheetCompactChromePolicy.Surface?,
        fontScale: Double = 1
    ) -> String? {
        guard let surface else { return nil }
        return PhoneSheetCompactChromePolicy
            .resolvedCloseIdentifier(
                PhoneSheetCompactChromePolicy.spec(
                    for: surface, fontScale: fontScale
                ).closeIdentifier
            )
    }

    static func phoneSheetCloseEnabled(
        surface: PhoneSheetCompactChromePolicy.Surface?,
        canDismiss: Bool,
        hasDismissBlockedHandler: Bool
    ) -> Bool {
        guard surface != nil else { return true }
        return PhoneSheetCompactChromePolicy
            .closeEnabled(
                canDismiss: canDismiss,
                hasDismissBlockedHandler:
                    hasDismissBlockedHandler
            )
    }

    private var closeIdentifier: String? {
        Self.phoneSheetCloseIdentifier(
            surface: phoneSheetSurface
        )
    }

    private var closeEnabled: Bool {
        Self.phoneSheetCloseEnabled(
            surface: phoneSheetSurface,
            canDismiss: environmentCanDismiss,
            hasDismissBlockedHandler:
                onDismissBlocked != nil
        )
    }

    private var showsDismissButton: Bool {
        if let showsDismissButtonOverride {
            return !embeddedInNavigationStack && showsDismissButtonOverride
        }
        return Self.shouldShowDismissButton(
            override: presentationContext,
            environment: environmentPresentationContext,
            embeddedInNavigationStack: embeddedInNavigationStack
        )
    }

    /// Session 1764: c917 sheet-chrome caller. A modal
    /// sheet is the active floater (LCARS badge); a
    /// docked panel or embedded stack is inactive
    /// (SYS). Mirrors the dismiss-button override and
    /// environment resolution.
    static func isChromeActive(
        override: SheetPresentationContext?,
        environment: SheetPresentationContext,
        embeddedInNavigationStack: Bool = false
    ) -> Bool {
        !embeddedInNavigationStack
            && (override ?? environment) == .modalSheet
    }

    private var chromePlan: SheetChromePlan {
        SheetChromeAdaptationPolicy.plan(
            look: theme.layout.semanticLook,
            isActive: Self.isChromeActive(
                override: presentationContext,
                environment: environmentPresentationContext,
                embeddedInNavigationStack: embeddedInNavigationStack
            ),
            adaptation: .resolved(
                paletteKey: theme.palette.key,
                layoutKey: theme.layout.key
            ),
            shadowPolicy: theme.layout.shadowPolicy,
            navChrome: theme.layout.navChrome
        )
    }

    /// Sweep-desk elbow badge bar (c917 plan); empty
    /// for every other pack, so non-sweep sheets keep
    /// their existing layout exactly.
    @ViewBuilder
    private var elbowBadge: some View {
        let plan = chromePlan
        if plan.elbowBadgeVisible {
            HStack(spacing: 0) {
                Text(verbatim: plan.elbowBadgeLabel)
                    .linkpointFont(.caption, weight: .bold)
                    .tracking(
                        plan.titleLetterSpacingEm * 12
                    )
                    .foregroundStyle(
                        theme.scheme.onPrimary.color
                    )
                    .padding(.horizontal, 12)
                    .frame(height: plan.headerHeight)
                    .background(
                        theme.scheme.primary.color,
                        in: Capsule()
                    )
                Spacer(minLength: 0)
            }
            .padding(
                .leading, plan.headerLeadingPadding
            )
            .accessibilityIdentifier(
                "sheet_elbow_badge"
            )
        }
    }

    @ViewBuilder
    private func adapted<V: View>(
        _ view: V
    ) -> some View {
        view.safeAreaInset(edge: .top, spacing: 0) {
            elbowBadge
        }
    }

    /// Dismiss label in plan chrome: 44 pt touch
    /// floor; raised bevel on titlebar (win95, s1770),
    /// pill on sweep-desk, outlined otherwise.
    /// Titlebar foreground is bestOnColor over the
    /// window surface at alpha 1 (Android
    /// L1682-1704); other packs keep the c917
    /// 0.85-preferred AA alpha search.
    @ViewBuilder
    private var styledDismissLabel: some View {
        let plan = chromePlan
        let isBevel = plan.actionButtonStyle == .bevel
        let foreground = isBevel
            ? ColorContrast.bestOnColor(
                container: theme.scheme.surface,
                preferred: theme.scheme.onSurface,
                alternate: theme.scheme.onBackground
            )
            : theme.scheme.primary
        let alpha = plan.actionButtonAlphaIsOpaque
            ? 1
            : SheetChromeAdaptationPolicy
            .actionButtonAlpha(
                foreground: theme.scheme.primary,
                background: theme.scheme.surface
            )
        dismissButtonLabel
            .foregroundStyle(
                foreground.color.opacity(alpha)
            )
            .padding(.horizontal, 12)
            .frame(
                minWidth: plan.actionButtonSize,
                minHeight: plan.actionButtonSize
            )
            .background {
                if plan.actionButtonStyle == .pill {
                    Capsule().fill(
                        theme.scheme
                            .primaryContainer.color
                    )
                } else if isBevel {
                    Rectangle().fill(
                        theme.scheme.surface.color
                    )
                } else if plan.actionButtonShapeKind
                    == .cutCorner {
                    ChamferedRectangleShape(
                        cut: plan.actionButtonCornerRadius
                    ).fill(Color.clear)
                } else {
                    RoundedRectangle(
                        cornerRadius: plan.actionButtonCornerRadius
                    ).fill(Color.clear)
                }
            }
            .overlay {
                if plan.actionButtonStyle == .pill {
                    Capsule().strokeBorder(
                        theme.scheme.primary.color,
                        lineWidth: plan.borderWidth
                    )
                } else if isBevel {
                    // Raised bevel: light top/leading,
                    // dark bottom/trailing, 2 pt edges;
                    // no border stroke (Android
                    // actionButtonBorderWidth 0).
                    ZStack {
                        VStack(spacing: 0) {
                            Rectangle().fill(
                                theme.scheme
                                    .surfaceContainerHighest
                                    .color
                            )
                            .frame(height: 2)
                            Spacer(minLength: 0)
                            Rectangle().fill(
                                theme.scheme.outline.color
                            )
                            .frame(height: 2)
                        }
                        HStack(spacing: 0) {
                            Rectangle().fill(
                                theme.scheme
                                    .surfaceContainerHighest
                                    .color
                            )
                            .frame(width: 2)
                            Spacer(minLength: 0)
                            Rectangle().fill(
                                theme.scheme.outline.color
                            )
                            .frame(width: 2)
                        }
                    }
                } else if plan.actionButtonShapeKind
                    == .cutCorner {
                    ChamferedRectangleShape(
                        cut: plan.actionButtonCornerRadius
                    ).strokeBorder(
                        theme.scheme.outlineVariant.color,
                        lineWidth: plan.actionButtonBorderWidth
                    )
                } else {
                    RoundedRectangle(
                        cornerRadius: plan.actionButtonCornerRadius
                    ).strokeBorder(
                        theme.scheme.outlineVariant.color,
                        lineWidth: plan.actionButtonBorderWidth
                    )
                }
            }
    }

    @ViewBuilder
    private func titled<V: View>(_ view: V) -> some View {
        switch title {
        case .localized(let key):
            view.navigationTitle(key.key)
        case .verbatim(let text):
            view.navigationTitle(text)
        }
    }

    private var resolvedPaneTitle: String {
        switch title {
        case .localized(let key):
            return key.localized(in: locale)
        case .verbatim(let text):
            return text
        }
    }

    @ViewBuilder
    private var dismissButtonLabel: some View {
        switch dismissLabel {
        case .localized(let key):
            Text(key.key)
        case .verbatim(let text):
            Text(text)
        }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        let barColorScheme: ColorScheme = theme.extra.isLight ? .light : .dark
        if embeddedInNavigationStack {
            adapted(titled(content)
                .linkpointScreenSurface())
                // Session 1851: nested sheets start
                // unguarded; see key doc above.
                .environment(\.linkpointSheetCanDismiss, true)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarColorScheme(barColorScheme, for: .navigationBar)
            #endif
        } else {
            NavigationStack {
                adapted(titled(content)
                    .linkpointScreenSurface())
                    // Session 1851: nested sheets start
                    // unguarded; see key doc above.
                    .environment(
                        \.linkpointSheetCanDismiss, true
                    )
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarColorScheme(barColorScheme, for: .navigationBar)
                #endif
                    .toolbar {
                        if showsDismissButton {
                            ToolbarItem(placement: dismissPlacement) {
                                Button(
                                    action: {
                                        // Session 2056: a guarded
                                        // phone sheet explains the
                                        // blocked close instead of
                                        // dismissing or sounding
                                        // the close cue.
                                        if phoneSheetSurface != nil,
                                            !environmentCanDismiss {
                                            onDismissBlocked?()
                                            return
                                        }
                                        // Session 1850: mark the
                                        // header ending so the
                                        // disappearance is not
                                        // attributed to a swipe.
                                        swipeAttribution.mark(
                                            .explicitHeaderClose,
                                            generation: swipeGeneration
                                        )
                                        // Session 1847 (c980): explicit
                                        // header close sounds once,
                                        // before the dismiss callback.
                                        if let settings = voiceStore?
                                            .soundAudioSettings {
                                            closeAudio.enabled =
                                                UiInteractionCuePolicy
                                                .isEnabled(settings: settings)
                                            for cue in closeAudio.closeCues(
                                                source: .explicitHeaderClose
                                            ) {
                                                UiInteractionCuePlayer.shared
                                                    .play(cue, settings: settings)
                                            }
                                        }
                                        if let onDismiss {
                                            onDismiss()
                                        } else {
                                            dismiss()
                                        }
                                    },
                                    label: { styledDismissLabel }
                                )
                                .disabled(!closeEnabled)
                                .modifier(
                                    OptionalAccessibilityIdentifier(
                                        identifier: closeIdentifier
                                    )
                                )
                            }
                        }
                    }
            }
            .onAppear {
                // Session 1850: only a true modal sheet
                // begins an attribution generation;
                // docked/embedded hosts stay at 0 and
                // can never attribute a swipe.
                if Self.isChromeActive(
                    override: presentationContext,
                    environment:
                        environmentPresentationContext,
                    embeddedInNavigationStack:
                        embeddedInNavigationStack
                ) {
                    swipeGeneration =
                        swipeAttribution
                        .beginPresentation()
                }
                // Mirror c981: a true modal sheet sounds
                // its open cue exactly once per
                // presentation; docked/embedded hosts
                // stay silent (policy host gate).
                closeAudio.reset()
                closeAudio.canDismiss =
                    environmentCanDismiss
                if let settings = voiceStore?
                    .soundAudioSettings {
                    closeAudio.enabled =
                        UiInteractionCuePolicy
                        .isEnabled(settings: settings)
                    let host: ModalOpenAudioHost =
                        Self.isChromeActive(
                            override: presentationContext,
                            environment:
                                environmentPresentationContext,
                            embeddedInNavigationStack:
                                embeddedInNavigationStack
                        ) ? .modalSheet : .dockedPanel
                    for cue in closeAudio.openCues(
                        host: host
                    ) {
                        UiInteractionCuePlayer.shared
                            .play(cue, settings: settings)
                    }
                }
            }
            .onDisappear {
                // Session 1850 (c982): an unmarked
                // disappearance of the current modal
                // generation is swipe/backdrop user
                // dismissal; sound drawerClose once.
                // Header closes marked themselves above.
                // Known limit: nested/programmatic sites
                // do not mark yet (none emit a nested cue
                // today, so no double-sound; a programmatic
                // clear sounds once) -- marker plumbing
                // is owed. Guarded hosts feed canDismiss
                // via linkpointSheetCanDismiss (c983);
                // read fresh here so a guard raised
                // mid-presentation still silences it.
                if let settings = voiceStore?
                    .soundAudioSettings {
                    for cue in swipeAttribution
                        .disappearanceCues(
                            generation: swipeGeneration,
                            enabled:
                                UiInteractionCuePolicy
                                .isEnabled(
                                    settings: settings
                                ),
                            canDismiss:
                                environmentCanDismiss
                        ) {
                        UiInteractionCuePlayer.shared
                            .play(cue, settings: settings)
                    }
                }
            }
            .tint(theme.scheme.primary.color)
            .preferredColorScheme(barColorScheme)
            .modifier(
                SheetModalPresentationChromeModifier(
                    applyModalChrome: Self.shouldApplyModalPresentationChrome(
                        override: presentationContext,
                        environment: environmentPresentationContext,
                        embeddedInNavigationStack: embeddedInNavigationStack
                    ),
                    cornerRadius: theme.layout.cornerLarge,
                    background: presentationBackgroundOverride
                        ?? AnyShapeStyle(theme.scheme.background.color),
                    paneTitle: resolvedPaneTitle
                )
            )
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
        showsDismissButton: Bool? = nil,
        onDismiss: (() -> Void)? = nil,
        phoneSheetSurface:
            PhoneSheetCompactChromePolicy.Surface? = nil,
        onDismissBlocked: (() -> Void)? = nil,
        presentationBackground: AnyShapeStyle? = nil
    ) -> some View {
        modifier(
            SheetChromeModifier(
                verbatimTitle: verbatimTitle,
                dismissLabel: dismissLabel,
                dismissPlacement: dismissPlacement,
                presentationContext: presentationContext,
                embeddedInNavigationStack: embeddedInNavigationStack,
                showsDismissButton: showsDismissButton,
                onDismiss: onDismiss,
                phoneSheetSurface: phoneSheetSurface,
                onDismissBlocked: onDismissBlocked,
                presentationBackground: presentationBackground
            )
        )
    }

    /// Mixed overload of `linkpointSheetChrome` for dynamic `String` titles
    /// paired with a typed `L10nKey` dismiss label.
    func linkpointSheetChrome(
        title: String,
        dismissLabel: L10nKey,
        dismissPlacement: ToolbarItemPlacement = .confirmationAction,
        presentationContext: SheetPresentationContext? = nil,
        embeddedInNavigationStack: Bool = false,
        showsDismissButton: Bool? = nil,
        onDismiss: (() -> Void)? = nil,
        phoneSheetSurface:
            PhoneSheetCompactChromePolicy.Surface? = nil,
        onDismissBlocked: (() -> Void)? = nil,
        presentationBackground: AnyShapeStyle? = nil
    ) -> some View {
        modifier(
            SheetChromeModifier(
                title: title,
                dismissLabel: dismissLabel,
                dismissPlacement: dismissPlacement,
                presentationContext: presentationContext,
                embeddedInNavigationStack: embeddedInNavigationStack,
                showsDismissButton: showsDismissButton,
                onDismiss: onDismiss,
                phoneSheetSurface: phoneSheetSurface,
                onDismissBlocked: onDismissBlocked,
                presentationBackground: presentationBackground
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
        showsDismissButton: Bool? = nil,
        onDismiss: (() -> Void)? = nil,
        phoneSheetSurface:
            PhoneSheetCompactChromePolicy.Surface? = nil,
        onDismissBlocked: (() -> Void)? = nil,
        presentationBackground: AnyShapeStyle? = nil
    ) -> some View {
        modifier(
            SheetChromeModifier(
                title: title,
                dismissLabel: dismissLabel,
                dismissPlacement: dismissPlacement,
                presentationContext: presentationContext,
                embeddedInNavigationStack: embeddedInNavigationStack,
                showsDismissButton: showsDismissButton,
                onDismiss: onDismiss,
                phoneSheetSurface: phoneSheetSurface,
                onDismissBlocked: onDismissBlocked,
                presentationBackground: presentationBackground
            )
        )
    }
}

/// Session 1810: Android CutCornerShape analog --
/// rectangle with all four corners cut at `cut`
/// points (clamped to half the shorter side).
struct ChamferedRectangleShape: Shape {
    var cut: Double

    func path(in rect: CGRect) -> Path {
        let c = min(
            max(cut, 0),
            Double(min(rect.width, rect.height)) / 2
        )
        var path = Path()
        path.move(to: CGPoint(
            x: rect.minX + c, y: rect.minY
        ))
        path.addLine(to: CGPoint(
            x: rect.maxX - c, y: rect.minY
        ))
        path.addLine(to: CGPoint(
            x: rect.maxX, y: rect.minY + c
        ))
        path.addLine(to: CGPoint(
            x: rect.maxX, y: rect.maxY - c
        ))
        path.addLine(to: CGPoint(
            x: rect.maxX - c, y: rect.maxY
        ))
        path.addLine(to: CGPoint(
            x: rect.minX + c, y: rect.maxY
        ))
        path.addLine(to: CGPoint(
            x: rect.minX, y: rect.maxY - c
        ))
        path.addLine(to: CGPoint(
            x: rect.minX, y: rect.minY + c
        ))
        path.closeSubpath()
        return path
    }
}

/// Session 1848: popover close-cue host. Observes
/// the same `isPresented` binding the `.popover`
/// uses; the policy decides (open silent, close
/// once). Optional VoiceStore environment, like
/// SheetChromeModifier: absent (docked/preview/
/// visionOS) stays silent instead of crashing.
struct PopoverCloseAudioModifier: ViewModifier {
    let isPresented: Bool

    @Environment(VoiceStore.self)
    private var voiceStore: VoiceStore?
    @State private var closeAudio =
        ModalTransitionCloseAudioPolicy()

    func body(content: Content) -> some View {
        content.onChange(of: isPresented) { was, now in
            let settings = voiceStore?
                .soundAudioSettings
            closeAudio.enabled = settings.map {
                UiInteractionCuePolicy
                    .isEnabled(settings: $0)
            } ?? false
            for cue in closeAudio
                .popoverPresentationCues(
                    wasPresented: was,
                    isPresented: now
                ) {
                if let settings {
                    UiInteractionCuePlayer.shared
                        .play(cue, settings: settings)
                }
            }
        }
    }
}

extension View {
    /// Sounds the popover close cue once when the
    /// bound popover is dismissed by the user.
    /// Apply beside `.popover(isPresented:)` with
    /// the same binding value.
    func popoverCloseAudio(
        isPresented: Bool
    ) -> some View {
        modifier(
            PopoverCloseAudioModifier(
                isPresented: isPresented
            )
        )
    }
}

/// Applies modal-only presentation modifiers (corner radius, background,
/// and VoiceOver pane title) while leaving docked panels and embedded
/// navigation stacks untouched.
private struct SheetModalPresentationChromeModifier: ViewModifier {
    let applyModalChrome: Bool
    let cornerRadius: CGFloat
    let background: AnyShapeStyle
    let paneTitle: String

    @ViewBuilder
    func body(content: Content) -> some View {
        if applyModalChrome {
            content
                .presentationCornerRadius(cornerRadius)
                .presentationBackground(background)
                .linkpointSheetPaneTitle(headerTitle: paneTitle)
        } else {
            content
        }
    }
}

/// Session 2056: applies an accessibility
/// identifier only when one is resolved, so
/// non-phone sheets keep having none instead
/// of an empty identifier.
private struct OptionalAccessibilityIdentifier:
    ViewModifier {
    let identifier: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
