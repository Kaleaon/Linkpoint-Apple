import Foundation
import SwiftUI

// MARK: - Sheet pane title, iOS (mirror cycle 699)

//
// Android 72a653c3 fixed a release-compile failure:
// ThemedBottomSheet requires a title or paneTitleText for
// TalkBack pane semantics, and InventoryCreateMenuBottomSheet
// passed neither. The fix passes the same localized
// create-menu title the sheet header already shows
// (R.string.inventory_create_menu_title with the folder
// name) — the pane announcement and the visible header are
// one string, never two diverging labels. (The other commit
// in 7c463ad8..72a653c3, eb4578e0, is an RLVa @tpto
// test-only fix with production code unchanged; nothing to
// mirror from it.)
//
// iOS parameters, never an Android/macOS copy:
// - iOS has no inventory create-menu sheet and no localized
//   create-menu key (only shell.inventory.new_folder for
//   the new-folder alert/button), so no string is invented
//   here. The contract travels instead: every modal sheet
//   resolves ONE pane title — an explicit pane title when
//   the sheet has one, otherwise the visible header title
//   verbatim (user folder/item names included, untruncated).
// - Touch, single-window: the host applies the resolved
//   title as a VoiceOver container label with
//   `.accessibilityElement(children: .contain)`, so the
//   sheet announces as a named pane on presentation while
//   every row/button inside stays individually reachable
//   by swipe — the label never collapses the children.
// - Safe areas / lifecycle are untouched: this is a pure
//   accessibility-semantics modifier on the sheet content,
//   no layout, presentation, or dismissal change.
// Defect not copied: Android enforces the contract at
// compile time; SwiftUI cannot. `isSatisfied` makes the
// requirement testable, and the host is a no-op when both
// titles are blank rather than announcing an empty pane.

/// Resolves the single VoiceOver pane title for a modal
/// sheet, mirroring Android's title-or-paneTitleText rule.
enum SheetPaneTitlePolicy {
    /// Collapses a candidate title to one announcement line:
    /// trims ends and folds internal whitespace/newline runs
    /// to single spaces. Returns nil for blank input. User
    /// names are never truncated.
    static func normalized(_ title: String?) -> String? {
        guard let title else { return nil }
        let folded = title
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return folded.isEmpty ? nil : folded
    }

    /// The pane title for a sheet: the explicit pane title
    /// when present, otherwise the visible header title —
    /// the same string the header shows, per Android
    /// 72a653c3. Nil when neither is usable.
    static func resolve(
        paneTitle: String? = nil,
        headerTitle: String? = nil
    ) -> String? {
        normalized(paneTitle) ?? normalized(headerTitle)
    }

    /// Whether a sheet satisfies the pane-title contract
    /// (Android: title OR paneTitleText, never neither).
    static func isSatisfied(
        paneTitle: String? = nil,
        headerTitle: String? = nil
    ) -> Bool {
        resolve(paneTitle: paneTitle, headerTitle: headerTitle) != nil
    }
}

/// Host modifier: names the sheet as a VoiceOver pane
/// without collapsing its children. No-op when the policy
/// resolves no title.
struct SheetPaneTitleModifier: ViewModifier {
    let paneTitle: String?
    let headerTitle: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let resolved = SheetPaneTitlePolicy.resolve(
            paneTitle: paneTitle,
            headerTitle: headerTitle
        ) {
            content
                .accessibilityElement(children: .contain)
                .accessibilityLabel(resolved)
        } else {
            content
        }
    }
}

extension View {
    /// Applies the sheet pane-title contract: VoiceOver
    /// announces the sheet by `paneTitle`, or by the visible
    /// `headerTitle` when no explicit pane title exists.
    func linkpointSheetPaneTitle(
        paneTitle: String? = nil,
        headerTitle: String? = nil
    ) -> some View {
        modifier(
            SheetPaneTitleModifier(
                paneTitle: paneTitle,
                headerTitle: headerTitle
            )
        )
    }
}

// MARK: - Bottom-sheet top inset (session 1927)

// Android 480aef3f "Fix bottom sheet top insets and
// remove scrim gap": the sheet host zeroes its content
// window insets so the scrim covers the full window
// with no gap, then applies the top safe-area inset
// as padding INSIDE the sheet and bounds the sheet
// height to window height minus that inset (clamped
// at zero). In a foldable pane the clearance still
// owed is the top inset minus what the pane's own
// top offset already clears, and the bound is pane
// height minus that remainder. A non-positive window
// or pane height means no bound at all.
//
// iOS translation: SwiftUI sheets already manage
// their own safe area, so this is the pure policy a
// custom sheet host consumes -- scrim ignores the
// safe area (full-window cover, no gap), content
// takes the top clearance as inside padding, and
// the height bound below caps the sheet. Host
// wiring is queued; applying it on top of a system
// sheet's own inset would double-count, so no host
// adopts it blind. Non-finite/negative inputs
// sanitise to zero rather than propagating NaN
// into layout (Android inputs are platform dp and
// cannot be NaN; iOS geometry can).
enum BottomSheetTopInsetPolicy {
    /// Scrim covers the full window: the host zeroes
    /// sheet content insets (Android
    /// contentWindowInsets = 0) so no scrim gap
    /// opens at the top safe area.
    static let scrimIgnoresSafeArea = true
    /// Top clearance is padding inside the sheet
    /// content, never an offset of the whole sheet.
    static let topClearanceInsideSheet = true

    static func sanitised(_ value: Double) -> Double {
        value.isFinite ? max(0, value) : 0
    }

    /// Top padding owed inside the sheet content.
    static func topClearance(topSafeInset: Double) -> Double {
        sanitised(topSafeInset)
    }

    /// Max sheet height for a full window, or nil
    /// when the window height is unknown/non-positive
    /// (Android: no height bound modifier).
    static func maxHeight(
        windowHeight: Double,
        topSafeInset: Double
    ) -> Double? {
        guard windowHeight.isFinite, windowHeight > 0 else {
            return nil
        }
        return max(windowHeight - topClearance(
            topSafeInset: topSafeInset), 0)
    }

    /// Clearance still owed inside a pane whose top
    /// already sits `paneTopOffset` below the window
    /// top (Android foldable pane): the inset minus
    /// what the pane offset already clears.
    static func remainingTopClearance(
        topSafeInset: Double,
        paneTopOffset: Double
    ) -> Double {
        max(sanitised(topSafeInset) - sanitised(paneTopOffset), 0)
    }

    /// Max sheet height inside a pane, or nil when
    /// the pane height is unknown/non-positive.
    static func maxHeight(
        paneHeight: Double,
        topSafeInset: Double,
        paneTopOffset: Double
    ) -> Double? {
        guard paneHeight.isFinite, paneHeight > 0 else {
            return nil
        }
        return max(paneHeight - remainingTopClearance(
            topSafeInset: topSafeInset,
            paneTopOffset: paneTopOffset), 0)
    }
}

// MARK: - Compact-height adaptive sheet scrolling
// (session 1941, Android 60f251cc + cb32bfda)

// Android 60f251cc enabled compact-height adaptive
// scrolling BY DEFAULT in the shared sheet chrome:
// ThemedBottomSheet (both overloads) and
// ThemedToolPanel default compactHeightScrollAdaptive
// to true instead of mirroring scrollableBody, the
// title-less branch gained unified scroll when the
// bounded height is under COMPACT_HEIGHT_MIN_DP
// (480dp), and clampHeightBoundsToViewport keeps
// hardcoded min/max height floors from clipping
// controls on compact-height landscape or IME-open
// screens. cb32bfda then reconciled: bodies that
// already scroll independently (bounded lazy lists
// with pinned controls) opt OUT explicitly rather
// than nesting a second parent scroll.
//
// iOS audit at 2be61deb: no compact-height seam at
// all (code search 0); SheetChromeModifier has no
// scroll/height policy. This is that seam, pure and
// host-applied: the sheet host measures its bounded
// height (GeometryReader), asks useUnifiedScroll,
// and wraps the body in one ScrollView only then --
// never a nested scroll around a body that already
// scrolls (that body passes adaptive: false, the
// cb32bfda opt-out). Height bounds go through
// clampHeightBounds before any .frame(minHeight:
// maxHeight:) so a floor taller than the visible
// sheet can never clip its own controls.
// UNVERIFIED-ON-APPLE.
enum CompactHeightSheetScrollPolicy {
    /// Bounded height under this is compact-height
    /// (Android COMPACT_HEIGHT_MIN_DP, dp == pt here).
    static let compactHeightThreshold: Double = 480
    /// Minimum body height the chrome tries to keep
    /// (Android COMPACT_CHROME_MIN_BODY_HEIGHT_DP);
    /// still clamped to the viewport, never forced.
    static let compactMinBodyHeight: Double = 72

    /// Adaptive unless the host explicitly opts out.
    /// The default no longer mirrors scrollableBody:
    /// a non-scrolling body on a short sheet is
    /// exactly the clipping case. Independently
    /// scrolling bodies pass false explicitly.
    static func resolveAdaptive(explicit: Bool?) -> Bool {
        explicit ?? true
    }

    /// One unified parent scroll only when adaptive
    /// and the measured height is bounded (finite,
    /// non-negative) and under the threshold.
    /// Unbounded/unknown height never unifies: the
    /// body keeps its own layout, as Android's
    /// hasBoundedHeight guard requires.
    static func useUnifiedScroll(
        adaptive: Bool, boundedHeight: Double?
    ) -> Bool {
        guard adaptive, let boundedHeight,
            boundedHeight.isFinite, boundedHeight >= 0
        else { return false }
        return boundedHeight < compactHeightThreshold
    }

    /// Vertical scrolling is on when the body asked
    /// for it OR compact-height unification kicked
    /// in (Android enableVerticalScroll).
    static func enableVerticalScroll(
        scrollableBody: Bool, unifiedScroll: Bool
    ) -> Bool {
        scrollableBody || unifiedScroll
    }

    /// Clamp min/max height bounds to the available
    /// viewport height. Unknown/unbounded available
    /// height returns the bounds unchanged (Android
    /// Unspecified/Infinity). Otherwise the max
    /// never exceeds the viewport and the min never
    /// exceeds the max. iOS adaptation: negative
    /// bounds sanitise to 0 -- SwiftUI frame heights
    /// cannot be negative, where Compose coerced
    /// only against the viewport.
    static func clampHeightBounds(
        availableHeight: Double?,
        minHeight: Double?,
        maxHeight: Double?
    ) -> (minHeight: Double?, maxHeight: Double?) {
        guard let availableHeight, availableHeight.isFinite
        else { return (minHeight, maxHeight) }
        let bounded = max(0, availableHeight)
        let effectiveMax = maxHeight.map {
            min(max(0, $0), bounded)
        } ?? bounded
        let effectiveMin = minHeight.map {
            min(max(0, $0), effectiveMax)
        }
        return (effectiveMin, effectiveMax)
    }

    /// The min body height actually enforceable in
    /// this viewport: the requested floor (default
    /// compactMinBodyHeight) clamped down, never
    /// forced past the visible sheet.
    static func effectiveMinBodyHeight(
        availableHeight: Double?,
        requested: Double = compactMinBodyHeight
    ) -> Double {
        clampHeightBounds(
            availableHeight: availableHeight,
            minHeight: requested, maxHeight: nil
        ).minHeight ?? requested
    }
}

// MARK: - Adaptive sheet archetypes (mirror c1056)
//
// Android ba299c6d (7ad0d53d) refined creative-studio
// breakpoints and reclassified overlays (Persona Studio
// and backup/pose dialogs to creative-studio, thumbnail
// sheet to content-reader). iOS had no adaptive-sheet
// seam at all. Contract, in iOS points (touch,
// single-window phone/tablet; host maps presentation
// to .sheet detents / trailing overlay / centered
// modal honouring safe areas, never macOS windows):
// compact height (<480) always bottom sheet; default
// always bottom; world-HUD drawer trailing 340/360;
// content reader trailing 480 / centered 560;
// creative studio bottom <600, centered
// min(640, 85% width) single-column 600..<840,
// trailing min(680, 75% width) two-column 840..<1024,
// centered 860 two-column >=1024. A positive safe-pane
// width clamps max width and drops two-column below
// 600. Garbage dimensions sanitise to bottom sheet.
// Owed at host wiring: content-reader look-measure
// clamp, archetype assignment per sheet, scrim choice
// (world-HUD transparent), presentation rendering.
enum AdaptiveSheetArchetypePolicy {
    enum Archetype {
        case standard
        case worldHudDrawer
        case contentReader
        case creativeStudio
    }

    enum Presentation {
        case bottomSheet
        case trailingSideSheet
        case centeredModal
    }

    struct Spec: Equatable {
        let presentation: Presentation
        let maxWidthPt: CGFloat?
        let twoColumn: Bool
    }

    static let compactHeightMinPt: CGFloat = 480
    static let tabletMinWidthPt: CGFloat = 600
    static let studioTwoColumnMinWidthPt: CGFloat = 840
    static let desktopMinWidthPt: CGFloat = 1024

    static func resolve(
        archetype: Archetype,
        windowWidthPt: CGFloat,
        windowHeightPt: CGFloat = compactHeightMinPt,
        safePaneWidthPt: CGFloat? = nil,
        lookMeasurePt: CGFloat? = nil
    ) -> Spec {
        let bottom = Spec(
            presentation: .bottomSheet,
            maxWidthPt: nil, twoColumn: false)
        guard windowWidthPt.isFinite,
              windowHeightPt.isFinite,
              windowWidthPt > 0, windowHeightPt > 0,
              windowHeightPt >= compactHeightMinPt
        else { return bottom }
        let base: Spec
        switch archetype {
        case .standard:
            base = bottom
        case .worldHudDrawer:
            if windowWidthPt < tabletMinWidthPt {
                base = bottom
            } else if windowWidthPt < desktopMinWidthPt {
                base = Spec(
                    presentation: .trailingSideSheet,
                    maxWidthPt: 340, twoColumn: false)
            } else {
                base = Spec(
                    presentation: .trailingSideSheet,
                    maxWidthPt: 360, twoColumn: false)
            }
        case .contentReader:
            if windowWidthPt < tabletMinWidthPt {
                base = bottom
            } else if windowWidthPt < desktopMinWidthPt {
                base = Spec(
                    presentation: .trailingSideSheet,
                    maxWidthPt: effectiveReaderWidthPt(
                        capPt: 480,
                        lookMeasurePt: lookMeasurePt),
                    twoColumn: false)
            } else {
                base = Spec(
                    presentation: .centeredModal,
                    maxWidthPt: effectiveReaderWidthPt(
                        capPt: 560,
                        lookMeasurePt: lookMeasurePt),
                    twoColumn: false)
            }
        case .creativeStudio:
            if windowWidthPt < tabletMinWidthPt {
                base = bottom
            } else if windowWidthPt
                        < studioTwoColumnMinWidthPt {
                base = Spec(
                    presentation: .centeredModal,
                    maxWidthPt: min(
                        640, windowWidthPt * 0.85),
                    twoColumn: false)
            } else if windowWidthPt < desktopMinWidthPt {
                base = Spec(
                    presentation: .trailingSideSheet,
                    maxWidthPt: min(
                        680, windowWidthPt * 0.75),
                    twoColumn: true)
            } else {
                base = Spec(
                    presentation: .centeredModal,
                    maxWidthPt: 860, twoColumn: true)
            }
        }
        guard let safePaneWidthPt,
              safePaneWidthPt.isFinite,
              safePaneWidthPt > 0
        else { return base }
        return Spec(
            presentation: base.presentation,
            maxWidthPt: base.maxWidthPt.map {
                min($0, safePaneWidthPt)
            },
            twoColumn: base.twoColumn
                && safePaneWidthPt >= tabletMinWidthPt)
    }
}

// MARK: - Reader look-measure + archetype assignment
// (session 1943)
//
// Android ba299c6d clamps CONTENT_READER tablet/desktop
// widths to the look reading measure (Press 520) via
// effectiveResponsiveMaxWidth, and reclassified four
// overlays: Persona Studio sheet, object-backup export
// dialog and pose-capture dialog to creative-studio;
// change-thumbnail sheet to content-reader (persona and
// thumbnail sheets also opt out of compact-height
// adaptive scroll). c1056 landed breakpoints without
// either piece. iOS contract: lookMeasurePt clamps only
// content-reader caps (480/560), never creative-studio,
// world-HUD or standard; nil/non-finite/non-positive
// measures are ignored, a measure above the cap never
// widens it. Assignment below is the single mapping
// host sheets/dialogs consult; unknown kinds stay
// standard. World-HUD keeps a transparent scrim so the
// world stays visible behind the drawer; every other
// archetype uses the standard dimming scrim. Host still
// owes presentation rendering and passing its look
// measure (resolvedLook.measure analogue) at call sites.
extension AdaptiveSheetArchetypePolicy {
    static func effectiveReaderWidthPt(
        capPt: CGFloat,
        lookMeasurePt: CGFloat?
    ) -> CGFloat {
        guard let lookMeasurePt,
              lookMeasurePt.isFinite,
              lookMeasurePt > 0
        else { return capPt }
        return min(capPt, lookMeasurePt)
    }
}

enum SheetArchetypeAssignmentPolicy {
    enum Kind {
        case personaStudio
        case objectBackupExport
        case poseCapture
        case changeThumbnail
        case worldHud
        case standard
    }

    enum Scrim {
        case standard
        case transparent
    }

    static func archetype(
        for kind: Kind
    ) -> AdaptiveSheetArchetypePolicy.Archetype {
        switch kind {
        case .personaStudio, .objectBackupExport,
             .poseCapture:
            return .creativeStudio
        case .changeThumbnail:
            return .contentReader
        case .worldHud:
            return .worldHudDrawer
        case .standard:
            return .standard
        }
    }

    /// Explicit compact-height adaptive-scroll opt-out
    /// (Android compactHeightScrollAdaptive = false);
    /// nil means the host default applies.
    static func compactHeightScrollAdaptive(
        for kind: Kind
    ) -> Bool? {
        switch kind {
        case .personaStudio, .changeThumbnail:
            return false
        case .objectBackupExport, .poseCapture,
             .worldHud, .standard:
            return nil
        }
    }

    static func scrim(for kind: Kind) -> Scrim {
        archetype(for: kind) == .worldHudDrawer
            ? .transparent : .standard
    }
}

// MARK: - Archetype host decision (mirror c1057)
//
// c1056 landed archetype breakpoints and s1943 the
// per-sheet assignment, look-measure clamp and scrim
// choice, but a host still had to consult three
// policies in the right order and could drift (wrong
// archetype for a kind, scrim from a stale mapping,
// compact-height opt-out dropped). This is the single
// host consult: kind + window geometry in, one
// decision out. iOS parameters only: touch,
// single-window phone/tablet, host maps presentation
// to .sheet detents / trailing overlay / centered
// modal inside the safe area (safePaneWidthPt is the
// safe-area pane, never a macOS window frame).
// compactHeightAdaptive resolves the assignment
// opt-out through CompactHeightSheetScrollPolicy
// (persona/thumbnail false, others default true);
// useUnifiedScroll additionally requires a bounded
// height under the 480pt threshold, so an unknown or
// garbage height never unifies. Presentation
// rendering and passing the resolved look measure at
// reader call sites remain host wiring.
// UNVERIFIED-ON-APPLE.
enum SheetArchetypeHostPolicy {
    struct Decision: Equatable {
        let archetype:
            AdaptiveSheetArchetypePolicy.Archetype
        let spec: AdaptiveSheetArchetypePolicy.Spec
        let scrim: SheetArchetypeAssignmentPolicy.Scrim
        let compactHeightAdaptive: Bool
        let useUnifiedScroll: Bool
    }

    static func decision(
        for kind: SheetArchetypeAssignmentPolicy.Kind,
        windowWidthPt: CGFloat,
        windowHeightPt: CGFloat,
        safePaneWidthPt: CGFloat? = nil,
        lookMeasurePt: CGFloat? = nil
    ) -> Decision {
        let archetype =
            SheetArchetypeAssignmentPolicy.archetype(
                for: kind)
        let adaptive = CompactHeightSheetScrollPolicy
            .resolveAdaptive(
                explicit: SheetArchetypeAssignmentPolicy
                    .compactHeightScrollAdaptive(
                        for: kind))
        let boundedHeight: Double? =
            windowHeightPt.isFinite
                && windowHeightPt >= 0
                ? Double(windowHeightPt) : nil
        return Decision(
            archetype: archetype,
            spec: AdaptiveSheetArchetypePolicy.resolve(
                archetype: archetype,
                windowWidthPt: windowWidthPt,
                windowHeightPt: windowHeightPt,
                safePaneWidthPt: safePaneWidthPt,
                lookMeasurePt: lookMeasurePt),
            scrim: SheetArchetypeAssignmentPolicy
                .scrim(for: kind),
            compactHeightAdaptive: adaptive,
            useUnifiedScroll:
                CompactHeightSheetScrollPolicy
                    .useUnifiedScroll(
                        adaptive: adaptive,
                        boundedHeight: boundedHeight))
    }
}

// Session s1945 (Android e3c45d5d): sheet lists and
// entity rows must not crush. The teleport-rally
// member list measured 66dp against the 72dp floor
// and uncapped trailing metadata starved the
// world-target title to 0dp at 600dp. iOS has no
// teleport-rally/world-target surface yet, so this
// is the shared policy those hosts consult: the
// primary list keeps a 72pt floor (the compact-
// height min body) and a 360pt cap, and trailing
// metadata is capped at 180pt, trailing-aligned,
// two lines, so the title column keeps the row
// remainder. Unknown/garbage inputs plan for the
// floor/cap, never for a crush.
// UNVERIFIED-ON-APPLE.
enum SheetListUncrushPolicy {
    static let primaryListMinHeightPt: CGFloat =
        CGFloat(
            CompactHeightSheetScrollPolicy
                .compactMinBodyHeight)
    static let primaryListMaxHeightPt: CGFloat = 360
    static let trailingMetadataMaxWidthPt: CGFloat =
        180
    static let trailingMetadataMaxLines = 2

    struct Decision: Equatable {
        let listHeightPt: CGFloat
        let metadataWidthPt: CGFloat
        let titleWidthPt: CGFloat
        let titleStarved: Bool
    }

    static func sanitised(
        _ value: CGFloat?
    ) -> CGFloat? {
        guard let value, value.isFinite, value >= 0
        else { return nil }
        return value
    }

    static func clampedListHeight(
        proposedPt: CGFloat?
    ) -> CGFloat {
        guard let proposed = sanitised(proposedPt)
        else { return primaryListMinHeightPt }
        return min(
            max(proposed, primaryListMinHeightPt),
            primaryListMaxHeightPt)
    }

    static func metadataWidth(
        intrinsicPt: CGFloat?
    ) -> CGFloat {
        guard let intrinsic = sanitised(intrinsicPt)
        else { return trailingMetadataMaxWidthPt }
        return min(
            intrinsic, trailingMetadataMaxWidthPt)
    }

    static func decision(
        rowWidthPt: CGFloat?,
        metadataIntrinsicPt: CGFloat?,
        spacingPt: CGFloat = 0,
        listProposedHeightPt: CGFloat? = nil
    ) -> Decision {
        let metadata = metadataWidth(
            intrinsicPt: metadataIntrinsicPt)
        let row = sanitised(rowWidthPt) ?? 0
        let spacing = sanitised(spacingPt) ?? 0
        let title = max(0, row - spacing - metadata)
        return Decision(
            listHeightPt: clampedListHeight(
                proposedPt: listProposedHeightPt),
            metadataWidthPt: metadata,
            titleWidthPt: title,
            titleStarved: title <= 0)
    }
}

// Mirror cycle 1058 (Android ProfileExtrasDialog
// in 5687c64f..a74f31fe): when the IME is visible
// the profile quick-actions bar moves INSIDE the
// scrollable body; when it is hidden the bar is
// pinned below the body. Exactly one instance is
// ever shown -- the Android change renders the
// same bar under mutually exclusive imeVisible /
// !imeVisible branches, never both, never none.
// iOS has no ProfileExtras surface yet, so this
// is the placement policy that host consults in
// iOS parameters: the pinned placement reserves
// the bottom safe-area inset, the scrollable
// placement does not (the keyboard owns that
// space and the bar scrolls with the body).
// Unknown keyboard state plans for no keyboard.
// UNVERIFIED-ON-APPLE.
enum SheetQuickActionsPlacementPolicy {
    enum Placement: Equatable {
        case pinnedFooter
        case scrollableBody
    }

    struct Decision: Equatable {
        let placement: Placement
        let showsInScrollableBody: Bool
        let showsPinnedFooter: Bool
        let footerReservesSafeAreaInset: Bool
    }

    static func decision(
        keyboardVisible: Bool?,
        keyboardHeightPt: CGFloat? = nil
    ) -> Decision {
        var shown = keyboardVisible ?? false
        if let keyboardHeightPt {
            shown = shown && keyboardHeightPt.isFinite
                && keyboardHeightPt > 0
        }
        return Decision(
            placement: shown
                ? .scrollableBody : .pinnedFooter,
            showsInScrollableBody: shown,
            showsPinnedFooter: !shown,
            footerReservesSafeAreaInset: !shown)
    }
}

// Session 1946 (Android bcb36ecf layout-invariant
// hardening, queued at c1058): three sheet/tab
// crush contracts iOS had no seam for.
// 1. Sheet header: at fontScale >= 1.5 the
//    AltMonitor header stacks -- title+close row
//    first, the action button below it -- instead
//    of crushing title, action and close into one
//    row. Below 1.5 the single row stands, title
//    taking the remainder. iOS textScale is the
//    LinkpointTextScale environment value (1.0
//    default); unknown/garbage plans inline.
// 2. Sheet action rows flow-wrap (PostUnpack
//    triage, SpatialPin detail): horizontal and
//    vertical spacing are the same token, buttons
//    keep intrinsic width (no equal-weight crush)
//    and wrap to the next line instead. iOS
//    minimum button height is the 44 pt floor,
//    not Android's 48 dp.
// 3. Winamp transport tab labels always soft-wrap
//    and ellipsize (tail truncation), scrollable
//    or not; rail labels get two lines, others
//    one. The pre-fix Android clip-without-wrap
//    in scrollable strips is not copied.
// UNVERIFIED-ON-APPLE.
enum SheetCrushHardeningPolicy {
    static let largeFontThreshold: CGFloat = 1.5
    static let defaultFlowSpacingPt: CGFloat = 8
    static let minActionButtonHeightPt: CGFloat = 44

    enum HeaderLayout: Equatable {
        case inline
        case stacked
    }

    struct HeaderDecision: Equatable {
        let layout: HeaderLayout
        let actionBelowTitleRow: Bool
        let closeStaysWithTitle: Bool
        let titleTakesRemainder: Bool
    }

    static func headerDecision(
        textScale: CGFloat?
    ) -> HeaderDecision {
        let stacked = textScale.map {
            $0.isFinite && $0 >= largeFontThreshold
        } ?? false
        return HeaderDecision(
            layout: stacked ? .stacked : .inline,
            actionBelowTitleRow: stacked,
            closeStaysWithTitle: true,
            titleTakesRemainder: true)
    }

    struct FlowActionDecision: Equatable {
        let horizontalSpacingPt: CGFloat
        let verticalSpacingPt: CGFloat
        let buttonsShareWidthEqually: Bool
        let minButtonHeightPt: CGFloat
    }

    static func flowActionDecision(
        spacingPt: CGFloat?
    ) -> FlowActionDecision {
        let spacing = spacingPt.flatMap {
            $0.isFinite && $0 >= 0 ? $0 : nil
        } ?? defaultFlowSpacingPt
        return FlowActionDecision(
            horizontalSpacingPt: spacing,
            verticalSpacingPt: spacing,
            buttonsShareWidthEqually: false,
            minButtonHeightPt: minActionButtonHeightPt)
    }

    struct TabLabelDecision: Equatable {
        let maxLines: Int
        let softWrap: Bool
        let truncation: Text.TruncationMode
    }

    static func winampTabLabelDecision(
        useRailLabel: Bool,
        isScrollable: Bool
    ) -> TabLabelDecision {
        _ = isScrollable
        return TabLabelDecision(
            maxLines: useRailLabel ? 2 : 1,
            softWrap: true,
            truncation: .tail)
    }
}

// Session 1947 (Android ba59d461): entity-header
// trailing content stacks by measured PANE width,
// not window width alone. In a narrow split /
// dual-pane sheet inside a wide window, an uncapped
// trailing slot starved the weighted title column
// to zero. iOS hosts measure the local pane
// (GeometryReader / layout width), never the scene
// window, and consult this decision: effective
// ultra-compact is window < 360 pt OR pane < 360 pt
// OR textScale >= 1.5 (the s1946 threshold).
// Garbage widths (nil, <= 0, NaN, infinite -- an
// unbounded pane) never stack on width alone; with
// no trailing content the inline row always stands.
// UNVERIFIED-ON-APPLE.
enum EntityHeaderTrailingStackPolicy {
    static let ultraCompactWidthBreakpointPt: CGFloat = 360
    static let largeFontThreshold: CGFloat = 1.5

    enum Layout: Equatable {
        case inline
        case stackedTrailing
    }

    struct Decision: Equatable {
        let layout: Layout
        let effectiveUltraCompact: Bool
        let titleTakesRemainder: Bool
        let leadingStaysWithTitle: Bool
        let trailingFullWidthRow: Bool
    }

    private static func isNarrow(_ widthPt: CGFloat?) -> Bool {
        widthPt.map {
            $0.isFinite && $0 > 0
                && $0 < ultraCompactWidthBreakpointPt
        } ?? false
    }

    static func decision(
        windowWidthPt: CGFloat?,
        paneWidthPt: CGFloat?,
        textScale: CGFloat?,
        hasTrailing: Bool
    ) -> Decision {
        let largeFont = textScale.map {
            $0.isFinite && $0 >= largeFontThreshold
        } ?? false
        let ultra = isNarrow(windowWidthPt)
            || isNarrow(paneWidthPt) || largeFont
        let stacked = ultra && hasTrailing
        return Decision(
            layout: stacked ? .stackedTrailing : .inline,
            effectiveUltraCompact: ultra,
            titleTakesRemainder: true,
            leadingStaysWithTitle: true,
            trailingFullWidthRow: stacked)
    }
}

// Session 1949 (Android f4a66a98): phototools
// chrome must unpin before its tab body crushes.
// The default 72pt compact min body measures the
// whole body slot, but phototools spends that
// slot on the segmented tab bar plus spacing and
// body padding, so a ~77pt slot cleared 72 while
// the tab-body scroll viewport was 0pt in a
// 360pt-tall landscape viewport (53 clipped
// nodes). Phototools therefore requests a 160pt
// compact min body: 48pt tab bar + spacing/body
// padding + a usable 72pt tab viewport (the
// shared compactMinBodyHeight). Segmented tab
// items also meet a 48pt touch-height floor in
// every style, not only Pip-Boy: a density token
// can be 45pt, below the layout-invariant floor.
// Origin defect not copied: Android's explicit-
// minimum branch can still land under 48 when
// both density and explicit values do; here 48
// is a floor under every input. Garbage body /
// height inputs never unpin chrome on their own
// (unknown body keeps the existing compact-
// height decision, it does not invent a crush).
// UNVERIFIED-ON-APPLE.
enum PhototoolsCompactBodyPolicy {
    /// Segmented tab bar height inside the body.
    static let tabBarHeightPt: Double = 48
    /// Spacing + body padding inside the slot
    /// (160 - 48 tab bar - 72 usable viewport).
    static let bodyOverheadPt: Double = 40
    /// Usable tab viewport: the shared floor.
    static let usableTabViewportPt: Double =
        CompactHeightSheetScrollPolicy
            .compactMinBodyHeight
    /// Compact min body phototools requests.
    /// Android wave42 b8c6698d lowered 160 to 112:
    /// at a 380pt panel the 160 floor unpinned the
    /// capture footer. 112 keeps the footer pinned
    /// and still leaves a 24pt tab viewport at the
    /// floor (112 - 48 tab bar - 40 overhead); the
    /// 72pt usable viewport remains the ideal a
    /// 160pt slot provides, not the request floor.
    static let compactMinBodyHeightPt: Double = 112
    /// Segmented tab touch-height floor, all styles.
    static let segmentedTabMinTouchHeightPt:
        Double = 48

    private static func sanitised(
        _ value: Double?
    ) -> Double? {
        guard let value, value.isFinite, value >= 0
        else { return nil }
        return value
    }

    /// Tab-body scroll viewport left inside a
    /// measured body slot; garbage plans for 0.
    static func tabViewportHeightPt(
        bodySlotHeightPt: Double?
    ) -> Double {
        guard let body = sanitised(bodySlotHeightPt)
        else { return 0 }
        return max(
            0,
            body - tabBarHeightPt - bodyOverheadPt)
    }

    /// Unpin header/footer into the unified scroll
    /// when a compact-height sheet's phototools
    /// body slot falls under the 112pt request
    /// floor. Non-compact, opted-out, or
    /// unmeasured hosts keep pinned chrome here;
    /// the general compact-height policy still
    /// governs bodies without a tab bar.
    static func shouldUnpinChrome(
        adaptive: Bool,
        boundedHeightPt: Double?,
        bodySlotHeightPt: Double?
    ) -> Bool {
        guard adaptive,
              let bounded = sanitised(boundedHeightPt),
              bounded < CompactHeightSheetScrollPolicy
                  .compactHeightThreshold,
              let body = sanitised(bodySlotHeightPt)
        else { return false }
        return body < compactMinBodyHeightPt
    }

    /// Segmented tab item touch height: density
    /// token and any explicit minimum may raise
    /// it, never drop it under 48pt.
    static func segmentedTabTouchHeightPt(
        densityMinTouchPt: Double?,
        explicitMinTouchPt: Double? = nil
    ) -> Double {
        max(
            segmentedTabMinTouchHeightPt,
            sanitised(densityMinTouchPt) ?? 0,
            sanitised(explicitMinTouchPt) ?? 0)
    }
}

// Mirror cycle 1064 (iOS): phototools host slot
// measure + segmented
// bar apply, on top of s1949 PhototoolsCompactBodyPolicy
// (a05c4509, Android f4a66a98). s1949 decided WHEN a
// measured body slot crushes; this is the host seam that
// measures the slot from real sheet geometry and applies
// the segmented bar height/width. iOS parameters: touch,
// single-window phone/tablet sheet, safe areas (notch /
// home indicator, landscape side insets), strict
// lifecycle (pure value decision, no state retained by
// the policy; the host owns previousUnpinned across
// rotation/resize). Translation, not an Android copy:
// no density tokens assumed, 44pt is the iOS minimum
// touch width, safe-area insets are subtracted before
// any threshold is compared. UNVERIFIED-ON-APPLE.
enum PhototoolsHostSlotPolicy {
    /// Exit band above the 112pt entry threshold
    /// (s1953 lowered the floor from 160): once
    /// unpinned, chrome re-pins only at >=120pt body
    /// slot, so rotation / sheet-detent jitter around
    /// 112 does not flip ownership every frame.
    static let repinHysteresisPt: Double = 8
    /// iOS minimum touch width per segment.
    static let segmentMinTouchWidthPt: Double = 44

    struct Plan: Equatable {
        /// Measured body slot; nil = unmeasured/garbage.
        var bodySlotHeightPt: Double?
        var unpinChrome: Bool
        var tabViewportHeightPt: Double
        var segmentedBarHeightPt: Double
        /// True when segments cannot each get 44pt of
        /// safe-area width: bar scrolls horizontally
        /// instead of crushing segment touch targets.
        var segmentedBarScrollable: Bool
    }

    private static func sanitised(
        _ value: Double?
    ) -> Double? {
        guard let value, value.isFinite, value >= 0
        else { return nil }
        return value
    }

    /// Body slot = sheet height minus safe areas and
    /// pinned header/footer. Garbage sheet height is
    /// unmeasured (nil); garbage insets/chrome count
    /// as 0 rather than inventing a crush. A slot
    /// squeezed below zero clamps to 0 (real crush).
    static func bodySlotHeightPt(
        sheetHeightPt: Double?,
        safeAreaTopPt: Double?,
        safeAreaBottomPt: Double?,
        pinnedHeaderPt: Double?,
        pinnedFooterPt: Double?
    ) -> Double? {
        guard let sheet = sanitised(sheetHeightPt)
        else { return nil }
        let spent = (sanitised(safeAreaTopPt) ?? 0)
            + (sanitised(safeAreaBottomPt) ?? 0)
            + (sanitised(pinnedHeaderPt) ?? 0)
            + (sanitised(pinnedFooterPt) ?? 0)
        return max(0, sheet - spent)
    }

    static func plan(
        adaptive: Bool,
        sheetHeightPt: Double?,
        sheetWidthPt: Double?,
        safeAreaTopPt: Double?,
        safeAreaBottomPt: Double?,
        safeAreaLeadingPt: Double?,
        safeAreaTrailingPt: Double?,
        pinnedHeaderPt: Double?,
        pinnedFooterPt: Double?,
        segmentCount: Int,
        densityMinTouchPt: Double?,
        explicitMinTouchPt: Double? = nil,
        previousUnpinned: Bool = false
    ) -> Plan {
        let body = bodySlotHeightPt(
            sheetHeightPt: sheetHeightPt,
            safeAreaTopPt: safeAreaTopPt,
            safeAreaBottomPt: safeAreaBottomPt,
            pinnedHeaderPt: pinnedHeaderPt,
            pinnedFooterPt: pinnedFooterPt)
        // Entry is exactly s1949's decision; hysteresis
        // only delays RE-pinning, never delays unpinning
        // a crushed body, and never unpins on garbage.
        var unpin = PhototoolsCompactBodyPolicy
            .shouldUnpinChrome(
                adaptive: adaptive,
                boundedHeightPt: sheetHeightPt,
                bodySlotHeightPt: body)
        if !unpin, previousUnpinned, adaptive,
           let body,
           let sheet = sanitised(sheetHeightPt),
           sheet < CompactHeightSheetScrollPolicy
               .compactHeightThreshold,
           body < PhototoolsCompactBodyPolicy
               .compactMinBodyHeightPt
               + repinHysteresisPt {
            unpin = true
        }
        let barHeight = PhototoolsCompactBodyPolicy
            .segmentedTabTouchHeightPt(
                densityMinTouchPt: densityMinTouchPt,
                explicitMinTouchPt: explicitMinTouchPt)
        // Segment width inside safe-area width. Unknown
        // width or no segments: scrollable is the safe
        // apply (targets never crush below 44pt).
        var scrollable = true
        if segmentCount > 0,
           let width = sanitised(sheetWidthPt) {
            let usable = max(
                0,
                width
                    - (sanitised(safeAreaLeadingPt) ?? 0)
                    - (sanitised(safeAreaTrailingPt) ?? 0))
            scrollable = usable
                / Double(segmentCount)
                < segmentMinTouchWidthPt
        }
        return Plan(
            bodySlotHeightPt: body,
            unpinChrome: unpin,
            tabViewportHeightPt:
                PhototoolsCompactBodyPolicy
                    .tabViewportHeightPt(
                        bodySlotHeightPt: body),
            segmentedBarHeightPt: barHeight,
            segmentedBarScrollable: scrollable)
    }
}

// MARK: - Panel content width policy (session 1952)

// Android 3ea46a8c (in 5ed1153d..4b275535) introduced a
// shared PanelContentWidthPolicy so wide workspaces stop
// inheriting the single-column reading measure by
// accident: READING keeps the look measure (Press 520)
// and the 760 cap, WIDE_GRID bypasses the measure for
// multi-column grids/tile views (an explicit cap still
// applies), FULL_WORKSPACE bypasses both. Call sites:
// area-search/controller/grid-search/parcel-admin full,
// Places wide-tile at >=600, offline hub per tab.
//
// iOS had the pieces apart -- contentColumn measure in
// SemanticLookPrimitivesPolicy and the content-reader
// archetype clamp above -- but no shared policy, so a
// wide iPad panel host had nothing to consult except
// the reading clamp. This is that consult. Hosts apply
// the resolved cap as frame(maxWidth:) and centre;
// nil means no cap. Garbage (non-finite/non-positive)
// widths sanitise to nil rather than collapsing a
// panel to zero, matching contentColumn.
enum PanelContentWidthPolicy: Equatable {
    case reading
    case wideGrid
    case fullWorkspace

    /// Default screen cap; nil = unspecified.
    var defaultMaxWidthPt: Double? {
        switch self {
        case .reading: return 760
        case .wideGrid, .fullWorkspace: return nil
        }
    }

    var respectLookMeasure: Bool {
        self == .reading
    }

    private static func sanitised(
        _ value: Double?
    ) -> Double? {
        guard let value, value.isFinite, value > 0
        else { return nil }
        return value
    }

    /// Effective reading-measure cap for a tool panel:
    /// the look measure only when the host applies it
    /// AND the policy respects it.
    static func resolvePanelReadingMeasurePt(
        lookMeasurePt: Double?,
        applyReadingMeasure: Bool = true,
        policy: PanelContentWidthPolicy = .reading
    ) -> Double? {
        guard applyReadingMeasure,
              policy.respectLookMeasure
        else { return nil }
        return sanitised(lookMeasurePt)
    }

    /// Effective maximum content width: FULL_WORKSPACE
    /// drops even an explicit cap; WIDE_GRID (or
    /// respectLookMeasure false) keeps the explicit
    /// cap unclamped; READING takes the smaller of
    /// cap and look measure when both are present.
    static func effectiveResponsiveMaxWidthPt(
        maxWidthPt: Double? = 760,
        lookMeasurePt: Double?,
        respectLookMeasure: Bool = true,
        policy: PanelContentWidthPolicy = .reading
    ) -> Double? {
        if policy == .fullWorkspace { return nil }
        let cap = sanitised(maxWidthPt)
        let measure = sanitised(lookMeasurePt)
        let respect = respectLookMeasure
            && policy.respectLookMeasure
        guard respect else { return cap }
        switch (cap, measure) {
        case let (cap?, measure?):
            return min(cap, measure)
        case (nil, let measure?):
            return measure
        case (let cap?, nil):
            return cap
        case (nil, nil):
            return nil
        }
    }

    /// Places drawer: full-width wins, then wide tile
    /// view at >=600pt window, else reading. A garbage
    /// window width never promotes to wide grid.
    static func placesPanelWidthPolicy(
        windowWidthPt: Double?,
        isFullWidth: Bool,
        isTileViewActive: Bool
    ) -> PanelContentWidthPolicy {
        if isFullWidth { return .fullWorkspace }
        if isTileViewActive,
           let width = sanitised(windowWidthPt),
           width >= 600 {
            return .wideGrid
        }
        return .reading
    }

    /// Places drawer cap paired with the policy above:
    /// 720pt wide tile, 420pt otherwise.
    static func placesDrawerMaxWidthPt(
        windowWidthPt: Double?,
        isTileViewActive: Bool
    ) -> Double {
        if isTileViewActive,
           let width = sanitised(windowWidthPt),
           width >= 600 {
            return 720
        }
        return 420
    }
}

// MARK: - Persona Studio two-column layout (s1963)

// Android 0b933686: PersonaStudioSheet is classified
// creative-studio, so at studio widths the resolved
// adaptive-sheet spec is two-column, but the body
// stayed a single-column list (the stretch shape
// invariant 18 exists to catch). The sheet now reads
// the spec: persona cards render two-across in
// chunked rows (an odd tail keeps its half-width
// slot via a trailing spacer) and the editor form
// caps at 75% of the sheet max width instead of
// stretching; single-column presentations are
// unchanged. iOS resolved the spec (c1056/s1943)
// but had no Persona Studio consumer policy -- no
// roleplay-persona host exists yet -- so this lands
// the pure layout contract for that host: touch,
// single-window; the host renders rows keyed by
// each row's first persona id, cards at equal
// weight, spacer only on a short final row, and
// never a macOS window copy.
enum PersonaStudioLayoutPolicy {
    /// Editor form cap as a fraction of the sheet
    /// max width in two-column presentations.
    static let editorMaxWidthFraction: CGFloat = 0.75

    /// Persona card columns for the resolved sheet
    /// spec: two at studio widths, else one.
    static func columnCount(twoColumn: Bool) -> Int {
        twoColumn ? 2 : 1
    }

    /// Editor max width in points, or nil when the
    /// form keeps the sheet's own width: single
    /// column, or a two-column spec with no usable
    /// max width (Android's spec max width is always
    /// present; the iOS optional must not invent a
    /// cap from garbage).
    static func editorMaxWidthPt(
        spec: AdaptiveSheetArchetypePolicy.Spec
    ) -> CGFloat? {
        guard spec.twoColumn,
              let maxWidthPt = spec.maxWidthPt,
              maxWidthPt.isFinite, maxWidthPt > 0
        else { return nil }
        return maxWidthPt * editorMaxWidthFraction
    }

    struct CardRow: Equatable {
        /// Item indices in this row, in order.
        let indices: [Int]
        /// True when the row is short of the column
        /// count and the host must render a trailing
        /// half-width spacer slot.
        let hasTrailingSpacer: Bool
    }

    /// Chunked card rows for `itemCount` personas.
    /// Single column keeps one card per row with no
    /// spacer; two columns pair cards and flag only
    /// a short final row. Non-positive counts yield
    /// no rows (the host shows its empty state).
    static func cardRows(
        itemCount: Int, twoColumn: Bool
    ) -> [CardRow] {
        guard itemCount > 0 else { return [] }
        let columns = columnCount(twoColumn: twoColumn)
        var rows: [CardRow] = []
        var start = 0
        while start < itemCount {
            let end = min(start + columns, itemCount)
            rows.append(CardRow(
                indices: Array(start..<end),
                hasTrailingSpacer: end - start < columns))
            start = end
        }
        return rows
    }
}

// MARK: - Link Manager layout (s1964)
//
// Android 1ae8a68c: InventoryLinkManagerSheet is
// CREATIVE_STUDIO, so at studio widths it reads the
// resolved adaptive sheet spec once and threads the
// column count into all three tabs (Find, Replace,
// Broken): link rows render two-across in chunked
// rows, an odd tail keeps its half-width slot via a
// trailing spacer, broken links chunk within their
// folder group, and single-column presentations are
// unchanged. The iOS sheet host
// (InventoryLinkManagerSheetView) has no spec seam
// yet -- a grouped List with no AdaptiveSheet /
// twoColumn / window-width read -- so this policy
// pins the layout math in iOS parameters and host
// wiring (spec read + two-across List rows in all
// three tabs) stays owed, never faked here. Find
// and Broken are both folder-grouped on iOS, so
// grouped chunking preserves every group boundary;
// Replace is flat. Row identity is the row's first
// item index within its group, matching Android's
// chunk key (first item id), cards/rows at equal
// weight, spacer only on a short final row of a
// group, and never a macOS window copy.
enum LinkManagerLayoutPolicy {
    /// Link row columns for the resolved sheet
    /// spec: two at studio widths, else one.
    static func columnCount(twoColumn: Bool) -> Int {
        twoColumn ? 2 : 1
    }

    /// Column count straight from a resolved spec.
    static func columnCount(
        spec: AdaptiveSheetArchetypePolicy.Spec
    ) -> Int {
        columnCount(twoColumn: spec.twoColumn)
    }

    struct LinkRow: Equatable {
        /// Folder-group index, or 0 for a flat tab.
        let groupIndex: Int
        /// Item indices within the group, in order.
        let indices: [Int]
        /// True when the row is short of the column
        /// count and the host must render a trailing
        /// half-width spacer slot.
        let hasTrailingSpacer: Bool
        /// Stable row identity: first item index.
        var firstIndex: Int { indices.first ?? -1 }
    }

    /// Chunked rows for one flat list (Replace tab).
    /// Single column keeps one link per row with no
    /// spacer; two columns pair links and flag only
    /// a short final row. Non-positive counts yield
    /// no rows (the host shows its empty state).
    static func rows(
        itemCount: Int, twoColumn: Bool
    ) -> [LinkRow] {
        groupedRows(
            groupCounts: [itemCount],
            twoColumn: twoColumn)
    }

    /// Chunked rows per folder group (Find and
    /// Broken tabs): chunking never crosses a group
    /// boundary, empty/non-positive groups yield no
    /// rows, and each group gets its own odd-tail
    /// spacer decision.
    static func groupedRows(
        groupCounts: [Int], twoColumn: Bool
    ) -> [LinkRow] {
        let columns = columnCount(twoColumn: twoColumn)
        var rows: [LinkRow] = []
        for (group, count) in groupCounts.enumerated() {
            guard count > 0 else { continue }
            var start = 0
            while start < count {
                let end = min(start + columns, count)
                rows.append(LinkRow(
                    groupIndex: group,
                    indices: Array(start..<end),
                    hasTrailingSpacer:
                        end - start < columns))
                start = end
            }
        }
        return rows
    }
}

// MARK: - Routine/rule studio form width (s1965)
//
// Android 6062776a: RoutineBuilderSheet and
// AutomationRuleEditorSheet are CREATIVE_STUDIO, so
// at studio widths (>=840dp) the resolved adaptive
// sheet spec is two-column, but their form columns
// stretched full width (the stretch shape invariant
// 18 exists to catch; the file sat on its
// single-column allowlist). Both sheets now read
// the spec and cap the form column at 75% of the
// resolved sheet max width when two-column -- the
// Persona Studio editor pattern (s1963) -- while
// single-column presentations are unchanged, and
// the allowlist entry is retired. The iOS hosts
// (RoutineBuilderSheet / RuleEditorSheet in
// RoutinesAndRulesView) are plain Forms with
// linkpointSheetChrome and no spec seam yet, so
// this lands the pure width contract for both
// sheets: touch, single-window; host wiring (spec
// read + frame(maxWidth:) on each Form, never a
// macOS window copy) stays owed, never faked here.
enum RoutinesStudioLayoutPolicy {
    /// Form width as a fraction of the resolved
    /// sheet max width: capped at studio widths,
    /// full width single-column (Android
    /// routinesStudioFormWidthFraction, exact).
    static func formWidthFraction(
        twoColumn: Bool
    ) -> CGFloat {
        twoColumn ? 0.75 : 1.0
    }

    /// Form max width in points, or nil when the
    /// form keeps the sheet's own width:
    /// single-column (fraction 1.0, no cap beyond
    /// the sheet itself), or a two-column spec
    /// with no usable max width (Android's spec
    /// max width is always present; the iOS
    /// optional must not invent a cap from
    /// garbage). Both the routine builder and
    /// the rule editor consult this same cap.
    static func formMaxWidthPt(
        spec: AdaptiveSheetArchetypePolicy.Spec
    ) -> CGFloat? {
        guard spec.twoColumn,
              let maxWidthPt = spec.maxWidthPt,
              maxWidthPt.isFinite, maxWidthPt > 0
        else { return nil }
        return maxWidthPt
            * formWidthFraction(twoColumn: true)
    }
}

// MARK: - Shared-media canvas width (s1966)
//
// Android 4555a03e: SharedMediaSheet is
// CREATIVE_STUDIO, so at studio widths (>=840dp)
// the resolved adaptive sheet spec is two-column,
// but its 16:9 media canvas stretched full width
// and ballooned in height with it (the stretch
// shape invariant 18 exists to catch; the file sat
// on its single-column allowlist). The sheet now
// reads the spec and caps the canvas at 75% of
// the sheet content width, centered, when
// two-column; single-column presentations are
// unchanged, and the allowlist entry is retired.
// The iOS host (SharedMediaSheetView) has no
// canvas seam yet -- the web view fills the sheet
// (frame maxWidth/maxHeight infinity) with no
// 16:9 canvas or spec read -- so this lands the
// pure width contract: touch, single-window; host
// wiring (spec read + centered capped canvas
// frame, never a macOS window copy) stays owed,
// never faked here. Android 538294b4's routine
// form ordering (cap before fill) is likewise a
// host-modifier-order obligation on the s1965
// cap, recorded in docs/SESSION-1966.md.
enum SharedMediaCanvasLayoutPolicy {
    /// Canvas width as a fraction of the sheet
    /// content width: capped at studio widths,
    /// full width single-column (Android
    /// sharedMediaCanvasWidthFraction, exact).
    static func canvasWidthFraction(
        twoColumn: Bool
    ) -> CGFloat {
        twoColumn ? 0.75 : 1.0
    }

    /// The canvas is centered horizontally in
    /// both presentations (Android
    /// align(CenterHorizontally) is unconditional;
    /// single-column full width makes it a no-op,
    /// two-column it splits the leftover 25%
    /// evenly instead of hugging the leading edge).
    static func isCenteredHorizontally(
        twoColumn: Bool
    ) -> Bool {
        _ = twoColumn
        return true
    }

    /// Canvas width in points for a measured
    /// sheet content width, or nil when the
    /// content width is unusable (non-finite or
    /// non-positive): the host keeps its current
    /// fill rather than inventing a canvas size
    /// from garbage.
    static func canvasWidthPt(
        contentWidthPt: CGFloat, twoColumn: Bool
    ) -> CGFloat? {
        guard contentWidthPt.isFinite,
              contentWidthPt > 0
        else { return nil }
        return contentWidthPt
            * canvasWidthFraction(twoColumn: twoColumn)
    }

    /// Spec-reading overload for the host: the
    /// two-column decision comes from the
    /// resolved adaptive sheet spec, the width
    /// from the measured content (Android
    /// fillMaxWidth(fraction) is a fraction of
    /// the actual content width, not of the
    /// spec max width).
    static func canvasWidthPt(
        contentWidthPt: CGFloat,
        spec: AdaptiveSheetArchetypePolicy.Spec
    ) -> CGFloat? {
        canvasWidthPt(
            contentWidthPt: contentWidthPt,
            twoColumn: spec.twoColumn)
    }

    /// 16:9 canvas height for a canvas width
    /// (Android aspectRatio(16f / 9f)), or nil
    /// for a garbage width.
    static func canvasHeightPt(
        canvasWidthPt: CGFloat
    ) -> CGFloat? {
        guard canvasWidthPt.isFinite,
              canvasWidthPt > 0
        else { return nil }
        return canvasWidthPt * 9 / 16
    }

    /// Full canvas size for a measured content
    /// width, or nil when unusable.
    static func canvasSizePt(
        contentWidthPt: CGFloat, twoColumn: Bool
    ) -> CGSize? {
        guard let width = canvasWidthPt(
            contentWidthPt: contentWidthPt,
            twoColumn: twoColumn),
              let height = canvasHeightPt(
                canvasWidthPt: width)
        else { return nil }
        return CGSize(width: width, height: height)
    }
}

// MARK: - Area-search build studio width (s1967)
//
// Android 8aac7af5: AreaSearchPanel hosts
// BuildStudioSheet in a CREATIVE_STUDIO sheet, so
// at studio widths (>=840dp) the resolved adaptive
// sheet spec is two-column, but the embedded
// build studio form stretched full width (the
// file was the last entry on the invariant-18
// CREATIVE_STUDIO_SINGLE_COLUMN_SHEET_ALLOWLIST,
// now empty). The sheet now reads the spec and
// caps the build studio at 75% of the sheet
// width, centered, when two-column;
// single-column presentations are unchanged.
// The iOS area-search host
// (DockedAreaSearchPanelHost) does not embed a
// build studio yet -- BuildStudioSheetView is
// presented only from the material-editor host,
// with no adaptive-spec read -- so this lands the
// pure width contract: touch, single-window;
// host wiring (spec read + centered capped frame
// when area search embeds the studio, never a
// macOS window copy) stays owed, never faked
// here.
enum AreaSearchBuildStudioLayoutPolicy {
    /// Build studio width as a fraction of the
    /// sheet width: capped at studio widths,
    /// full width single-column (Android
    /// areaSearchBuildStudioWidthFraction, exact).
    static func widthFraction(
        twoColumn: Bool
    ) -> CGFloat {
        twoColumn ? 0.75 : 1.0
    }

    /// The build studio is centered horizontally
    /// in both presentations (Android
    /// align(CenterHorizontally) is unconditional;
    /// single-column full width makes it a no-op,
    /// two-column it splits the leftover 25%
    /// evenly instead of hugging the leading edge).
    static func isCenteredHorizontally(
        twoColumn: Bool
    ) -> Bool {
        _ = twoColumn
        return true
    }

    /// Build studio width in points for a
    /// measured sheet width, or nil when the
    /// sheet width is unusable (non-finite or
    /// non-positive): the host keeps its current
    /// fill rather than inventing a studio size
    /// from garbage.
    static func widthPt(
        sheetWidthPt: CGFloat, twoColumn: Bool
    ) -> CGFloat? {
        guard sheetWidthPt.isFinite,
              sheetWidthPt > 0
        else { return nil }
        return sheetWidthPt
            * widthFraction(twoColumn: twoColumn)
    }

    /// Spec-reading overload for the host: the
    /// two-column decision comes from the
    /// resolved adaptive sheet spec, the width
    /// from the measured sheet (Android
    /// fillMaxWidth(fraction) is a fraction of
    /// the actual sheet width, not of the spec
    /// max width).
    static func widthPt(
        sheetWidthPt: CGFloat,
        spec: AdaptiveSheetArchetypePolicy.Spec
    ) -> CGFloat? {
        widthPt(
            sheetWidthPt: sheetWidthPt,
            twoColumn: spec.twoColumn)
    }
}


// MARK: - Compressed rail item layout (c1074)
//
// Android 60f20b47 (in 575aa526..9472e7e8, the
// 93-commit viewer-host/compressed-rail merge
// train): ShellVerticalRailItemColumn/Content
// unify every narrow-rail shell so a compressed
// rail item stays a centered vertical column --
// optional leading chrome, badged icon, centered
// label, optional trailing chrome -- instead of
// flipping to a horizontal icon-beside-label row
// that starves the label of the inner rail
// width. The iOS audit found no compressed-rail
// seam (no isCompressed/compressionPass rail
// state; DesignPackShells railItem hosts carry
// no compression contract), and the Android
// RecentPeople nil-UUID arm c481a28f is already
// covered on iOS (s1962 routed the three recent
// row identifiers; the detail panel identifiers
// are static, and GridSearchView has no person
// row identifiers), so this lands the pure
// layout contract: touch, single-window,
// safe-area rail in iOS parameters. Host wiring
// (a compression state feeding the railItem
// hosts, never a macOS window copy) stays owed,
// never faked here.
enum CompressedRailItemLayoutPolicy {
    /// Vertical slot order, both states (Android
    /// leadingChrome, icon, label, trailingChrome;
    /// the chrome slots are optional, the order
    /// never changes and never goes horizontal).
    enum Slot: String, Equatable, CaseIterable {
        case leadingChrome, icon, label
        case trailingChrome
    }

    static var slotOrder: [Slot] { Slot.allCases }

    /// The item is a vertical column in both
    /// states; compression never selects a
    /// horizontal row (the defect 60f20b47
    /// removed from Swiss/Winamp/Stargate/
    /// Polished/M3 rail items).
    static func isVerticalColumn(
        isCompressed: Bool
    ) -> Bool {
        _ = isCompressed
        return true
    }

    /// Label width as a fraction of the inner
    /// rail width: full width in both states,
    /// centered, so narrow-rail labels keep the
    /// whole column instead of the remainder
    /// beside an icon.
    static func labelWidthFraction(
        isCompressed: Bool
    ) -> CGFloat {
        _ = isCompressed
        return 1.0
    }

    /// Default icon size in points (Android
    /// ShellVerticalRailItemContent default
    /// 18dp compressed / 20dp otherwise; shells
    /// with their own chrome, e.g. Stargate
    /// 15dp / Winamp 16dp, keep overriding).
    static func iconSizePt(
        isCompressed: Bool
    ) -> CGFloat {
        isCompressed ? 18 : 20
    }

    /// Label line cap, both states (Android
    /// labelMaxLines 2, softWrap, ellipsis,
    /// centered labelSmall).
    static func labelMaxLines(
        isCompressed: Bool
    ) -> Int {
        _ = isCompressed
        return 2
    }

    /// Resolved vertical spacing in points:
    /// compressed defaults to 0, uncompressed to
    /// the density micro spacing; a non-positive
    /// or non-finite spacing resolves to 0, which
    /// is Android's Arrangement.Center arm (a
    /// spacedBy(0) and Center lay out the same
    /// centered column here).
    static func verticalSpacingPt(
        isCompressed: Bool,
        microSpacingPt: CGFloat,
        compressedSpacingPt: CGFloat = 0
    ) -> CGFloat {
        let raw = isCompressed
            ? compressedSpacingPt : microSpacingPt
        guard raw.isFinite, raw > 0 else { return 0 }
        return raw
    }

    /// Shared-helper horizontal padding in
    /// points: 2 compressed (Android M3 rail
    /// item and Polished compressed arm),
    /// otherwise the density micro spacing;
    /// garbage micro spacing resolves to 0 rather
    /// than inventing padding.
    static func horizontalPaddingPt(
        isCompressed: Bool,
        microSpacingPt: CGFloat
    ) -> CGFloat {
        if isCompressed { return 2 }
        guard microSpacingPt.isFinite,
              microSpacingPt > 0
        else { return 0 }
        return microSpacingPt
    }
}


// MARK: - Compressed rail host trigger (c1075)
//
// Host wiring owed by c1074: Android derives
// compression from computeFitRailMetrics --
// compressionPass 0 while total rail content
// height fits the available height (and for an
// unspecified / non-finite available height),
// pass >= 1 once total exceeds available. This
// is that trigger in iOS parameters: the rail
// host measures its own height (GeometryReader
// in the single window, safe-area bounded) and
// feeds isCompressed to its rail items. It is
// deliberately only the trigger, not the full
// four-pass height solver: item heights are
// not yet solved or scrolled on iOS, so a rail
// shorter than the compressed items still
// overflows -- flagged, never faked.
extension CompressedRailItemLayoutPolicy {
    /// True when the uncompressed rail content
    /// (top spacing + items + inter-item gaps)
    /// exceeds the available height. Garbage
    /// inputs resolve to uncompressed, matching
    /// Android's pass-0 arm for unspecified /
    /// non-finite available height.
    static func isCompressed(
        availableHeight: CGFloat,
        itemCount: Int,
        itemMinHeight: CGFloat,
        topSpacing: CGFloat,
        itemSpacing: CGFloat
    ) -> Bool {
        guard availableHeight.isFinite,
              availableHeight > 0,
              itemCount > 0,
              itemMinHeight.isFinite,
              itemMinHeight > 0
        else { return false }
        let top = topSpacing.isFinite
            ? max(topSpacing, 0) : 0
        let gap = itemSpacing.isFinite
            ? max(itemSpacing, 0) : 0
        let total = top
            + CGFloat(itemCount) * itemMinHeight
            + gap * CGFloat(itemCount - 1)
        return total > availableHeight
    }
}


// MARK: - Adaptive sheet body height + list sizing
// (session 1989, Android e0f244df)

// Android e0f244df made ViewportBoundedSheetBody
// presentation-aware: resolveAdaptiveSheetBodyHeight
// Policy + resolveAdaptiveSheetListSizingMode in
// CompactLayoutPrimitives.kt. Unified scroll always
// falls back to the bounded bottom-sheet clamp
// (windowHeight * fraction, at most maxHeight, at
// least 240; maxHeight alone when window height is
// non-positive) so a list inside an ancestor scroll
// never gets unbounded weight. Without unified
// scroll a trailing side sheet fills the drawer
// height, a centered modal is unbounded here (the
// sheet host's modal ceiling is the single source
// of truth), and a bottom sheet takes the clamp.
// Lists mirror it: fill weight (trailing), wrap
// weight (modal), bounded height cap (bottom or
// unified; optional wrap weight on bottom sheets
// only when unified scroll is inactive, so pinned
// footers stay visible).
//
// iOS audit at 1024540e: archetype presentations
// (c1056) and compact-height unified scroll (s1941)
// exist, no body-height/list-sizing resolver (code
// search 0). This is that seam, pure and host-
// applied: the sheet host feeds its resolved
// presentation + useUnifiedScroll verdict and maps
// mode to frame/detent behaviour (fill = maxHeight
// infinity, unbounded = host modal ceiling only,
// bounded = frame maxHeight effectiveMaxHeightPt;
// nil effective height is Android Dp.Unspecified).
// Points stand in for dp. Non-finite window height
// takes the non-positive arm; non-finite maxHeight
// or fraction fall back to the Android defaults
// (620 / 0.85) rather than propagating NaN into a
// SwiftUI frame. UNVERIFIED-ON-APPLE.
enum AdaptiveSheetBodyHeightPolicy {
    enum Mode: Equatable {
        case fillMaxHeight
        case unboundedModal
        case boundedBottomSheet
    }

    enum ListSizingMode: Equatable {
        case fillWeight
        case wrapWeight
        case boundedHeightCap
    }

    struct Resolution: Equatable {
        let mode: Mode
        /// Nil when unbounded (Dp.Unspecified).
        let effectiveMaxHeightPt: CGFloat?
    }

    struct ListResolution: Equatable {
        let mode: ListSizingMode
        /// Height cap for boundedHeightCap, else nil.
        let maxHeightPt: CGFloat?
        /// Wrap weight alongside the cap (bottom
        /// sheet, unified scroll inactive, host
        /// opted in); fill/wrap modes imply weight.
        let useWrapWeightWithCap: Bool
    }

    static let defaultMaxHeightPt: CGFloat = 620
    static let defaultMaxViewportFraction: CGFloat = 0.85
    static let boundedFloorPt: CGFloat = 240
    static let defaultListMaxHeightPt: CGFloat = 360

    static func resolve(
        presentation: AdaptiveSheetArchetypePolicy
            .Presentation,
        unifiedScroll: Bool,
        windowHeightPt: CGFloat,
        maxHeightPt: CGFloat = defaultMaxHeightPt,
        maxViewportHeightFraction: CGFloat =
            defaultMaxViewportFraction
    ) -> Resolution {
        let maxHeight = maxHeightPt.isFinite
            && maxHeightPt > 0
            ? maxHeightPt : defaultMaxHeightPt
        let fraction = maxViewportHeightFraction
            .isFinite
            ? maxViewportHeightFraction
            : defaultMaxViewportFraction
        let bounded: CGFloat
        if windowHeightPt.isFinite,
           windowHeightPt > 0 {
            bounded = max(
                min(windowHeightPt * fraction,
                    maxHeight),
                boundedFloorPt)
        } else {
            bounded = maxHeight
        }
        if unifiedScroll {
            return Resolution(
                mode: .boundedBottomSheet,
                effectiveMaxHeightPt: bounded)
        }
        switch presentation {
        case .trailingSideSheet:
            return Resolution(
                mode: .fillMaxHeight,
                effectiveMaxHeightPt: nil)
        case .centeredModal:
            return Resolution(
                mode: .unboundedModal,
                effectiveMaxHeightPt: nil)
        case .bottomSheet:
            return Resolution(
                mode: .boundedBottomSheet,
                effectiveMaxHeightPt: bounded)
        }
    }

    static func listSizingMode(
        presentation: AdaptiveSheetArchetypePolicy
            .Presentation,
        unifiedScroll: Bool
    ) -> ListSizingMode {
        if unifiedScroll { return .boundedHeightCap }
        switch presentation {
        case .trailingSideSheet: return .fillWeight
        case .centeredModal: return .wrapWeight
        case .bottomSheet: return .boundedHeightCap
        }
    }

    /// Android adaptiveSheetListHeight decision:
    /// bounded lists cap at phoneMaxHeightPt
    /// (default 360), adding wrap weight only on
    /// a bottom sheet with unified scroll inactive
    /// when the host opts in.
    static func resolveList(
        presentation: AdaptiveSheetArchetypePolicy
            .Presentation,
        unifiedScroll: Bool,
        phoneMaxHeightPt: CGFloat =
            defaultListMaxHeightPt,
        useWeightOnBottomSheet: Bool = false
    ) -> ListResolution {
        let mode = listSizingMode(
            presentation: presentation,
            unifiedScroll: unifiedScroll)
        guard mode == .boundedHeightCap else {
            return ListResolution(
                mode: mode, maxHeightPt: nil,
                useWrapWeightWithCap: false)
        }
        let cap = phoneMaxHeightPt.isFinite
            && phoneMaxHeightPt > 0
            ? phoneMaxHeightPt
            : defaultListMaxHeightPt
        return ListResolution(
            mode: mode, maxHeightPt: cap,
            useWrapWeightWithCap:
                useWeightOnBottomSheet
                && !unifiedScroll)
    }
}

// MARK: - Fit-rail font scaling (c1093)
//
// Android 888cdd06 overhauled computeFitRailMetrics
// for font scaling: the effective font scale is
// floored at 1 (non-finite resolves to 1), base
// item/sub-item heights scale by ceil(base * scale),
// compression floors grow by
// ceil(16 * (scale - 1)) -- one single-line text
// height of growth -- while a zero floor stays
// zero, the scroll-overflow chevron threshold
// tightens from 12 to 2 once the solver requires
// scroll, the adaptive rail top spacer is applied
// only at compression pass 0 and reclaimed
// completely otherwise, and the classic Win95/PSP
// rail labels drop from two lines to one when
// compressed. This is that contract in iOS
// parameters (touch rail, safe-area bounded,
// single window; the host feeds the explicit
// shell text scale / Dynamic Type effective scale
// and its measured height): the c1075 trigger
// gains a font-scale arm so a larger text scale
// compresses the rail instead of silently
// clipping labels. The full four-pass height
// solver and chevron host remain owed, flagged
// in docs/MIRROR-CYCLE-1093.md, never faked.
extension CompressedRailItemLayoutPolicy {
    /// Single-line text height in points whose
    /// font-scale growth widens compression
    /// floors (Android
    /// SHELL_FIT_RAIL_SINGLE_LINE_TEXT_HEIGHT).
    static let singleLineTextHeightPt: CGFloat = 16

    /// Effective font scale: floored at 1, and a
    /// non-finite scale resolves to 1 (Android
    /// safeFontScale). Text never shrinks the
    /// rail budget below its base metrics.
    static func safeFontScale(
        _ fontScale: CGFloat
    ) -> CGFloat {
        fontScale.isFinite ? max(fontScale, 1) : 1
    }

    /// Font-scaled base height in points:
    /// ceil(base * scale) once the scale exceeds
    /// 1, the base verbatim at scale 1, and 0 for
    /// a non-positive or non-finite base.
    static func fontScaledHeightPt(
        baseHeightPt: CGFloat,
        fontScale: CGFloat
    ) -> CGFloat {
        guard baseHeightPt.isFinite,
              baseHeightPt > 0
        else { return 0 }
        let scale = safeFontScale(fontScale)
        guard scale > 1 else { return baseHeightPt }
        return ceil(baseHeightPt * scale)
    }

    /// Font-scaled compression floor in points:
    /// the floor plus ceil(16 * (scale - 1)) once
    /// the scale exceeds 1; a zero or garbage
    /// floor stays 0 at every scale.
    static func scaledFloorPt(
        minHeightPt: CGFloat,
        fontScale: CGFloat
    ) -> CGFloat {
        guard minHeightPt.isFinite,
              minHeightPt > 0
        else { return 0 }
        let scale = safeFontScale(fontScale)
        guard scale > 1 else { return minHeightPt }
        return minHeightPt
            + ceil(singleLineTextHeightPt
                * (scale - 1))
    }

    /// Classic-shell (Win95/PSP) rail label line
    /// cap: one line compressed, two otherwise,
    /// soft-wrap with ellipsis either way. The
    /// generic rail label cap above stays two
    /// lines in both states.
    static func classicLabelMaxLines(
        isCompressed: Bool
    ) -> Int {
        isCompressed ? 1 : 2
    }

    /// Scroll-overflow chevron threshold in
    /// points: tightens from 12 to 2 once the
    /// rail requires scroll, so a barely
    /// overflowing rail still advertises its
    /// overflow instead of silently clipping.
    static func overflowThresholdPt(
        requiresScroll: Bool
    ) -> CGFloat {
        requiresScroll ? 2 : 12
    }

    /// Applied top-spacer height in points: the
    /// spacer stands only while the rail fits
    /// uncompressed (compression pass 0) and is
    /// reclaimed completely once compression is
    /// needed; garbage spacers resolve to 0.
    static func appliedTopSpacerPt(
        topSpacerPt: CGFloat,
        compressionPass: Int
    ) -> CGFloat {
        guard topSpacerPt.isFinite,
              topSpacerPt > 0,
              compressionPass == 0
        else { return 0 }
        return topSpacerPt
    }

    /// Font-scale arm of the c1075 trigger: the
    /// item height is font-scaled before the
    /// fit check, so raising the text scale can
    /// compress a rail that fit at scale 1.
    static func isCompressed(
        availableHeight: CGFloat,
        itemCount: Int,
        itemMinHeight: CGFloat,
        topSpacing: CGFloat,
        itemSpacing: CGFloat,
        fontScale: CGFloat
    ) -> Bool {
        isCompressed(
            availableHeight: availableHeight,
            itemCount: itemCount,
            itemMinHeight: fontScaledHeightPt(
                baseHeightPt: itemMinHeight,
                fontScale: fontScale),
            topSpacing: topSpacing,
            itemSpacing: itemSpacing)
    }
}

// MARK: - Fit-rail four-pass height solver
// (session 1992, Android ShellRailFitSolver.kt
// computeFitRailMetrics, queued from 888cdd06)
//
// c1075 landed only the compression trigger and
// c1093 the font-scale metrics; this is the full
// solver those owed. Four passes, verbatim:
// pass 1 scales item/sub-item heights
// proportionally to the primary floors, pass 2
// shrinks the gap to its floor, pass 3 shrinks
// the header to its floor, pass 4 scales the
// non-pinned items to the secondary floors and
// flags requiresScroll when content still
// overflows. Font scaling (c1093) applies to
// base heights (ceil) and raises every positive
// floor by ceil(16 * (scale - 1)); a zero floor
// stays zero. Pinned items compress with the
// rest through pass 3 and hold that height
// through pass 4 while compressible items
// shrink further. iOS parameters: points in the
// single window, safe-area bounded; the host
// feeds measured available height and the
// effective text scale. Garbage heights resolve
// to 0 and a non-finite available height is
// pass 0, matching Android's unspecified arm.
extension CompressedRailItemLayoutPolicy {
    struct FitRailMetrics: Equatable {
        let itemHeightPt: CGFloat
        let subItemHeightPt: CGFloat
        let headerHeightPt: CGFloat
        let itemSpacingPt: CGFloat
        let totalHeightPt: CGFloat
        let requiresScroll: Bool
        let compressionPass: Int
    }

    static func fitRailMetrics(
        availableHeightPt: CGFloat,
        itemCount: Int,
        subItemCount: Int = 0,
        baseItemHeightPt: CGFloat = 52,
        baseSubItemHeightPt: CGFloat = 48,
        baseHeaderHeightPt: CGFloat = 0,
        baseGapPt: CGFloat = 4,
        primaryItemMinHeightPt: CGFloat = 48,
        primarySubItemMinHeightPt: CGFloat = 44,
        minGapPt: CGFloat = 2,
        minHeaderHeightPt: CGFloat = 28,
        secondaryItemMinHeightPt: CGFloat? = nil,
        secondarySubItemMinHeightPt: CGFloat? = nil,
        extraFixedHeightPt: CGFloat = 0,
        pinnedPrimaryItemCount: Int = 0,
        fontScale: CGFloat = 1
    ) -> FitRailMetrics {
        func safe(_ v: CGFloat) -> CGFloat {
            v.isFinite ? max(v, 0) : 0
        }
        let items = max(itemCount, 0)
        let subs = max(subItemCount, 0)
        let pinned = min(
            max(pinnedPrimaryItemCount, 0), items)
        let compressible = items - pinned
        let scale = safeFontScale(fontScale)
        let floorIncrement: CGFloat = scale > 1
            ? ceil(singleLineTextHeightPt
                * (scale - 1)) : 0
        func scaledFloor(_ v: CGFloat) -> CGFloat {
            let raw = safe(v)
            return raw > 0 ? raw + floorIncrement : 0
        }
        let baseItem = fontScaledHeightPt(
            baseHeightPt: safe(baseItemHeightPt),
            fontScale: scale)
        let baseSub = subs > 0
            ? fontScaledHeightPt(
                baseHeightPt: safe(baseSubItemHeightPt),
                fontScale: scale) : 0
        var itemH = baseItem
        var subH = baseSub
        var headerH = safe(baseHeaderHeightPt)
        var gap = safe(baseGapPt)
        let extraFixed = safe(extraFixedHeightPt)
        let slots = items + subs
            + (headerH > 0 ? 1 : 0)
        let gapCount = max(slots - 1, 0)
        func total(
            pinnedH: CGFloat? = nil
        ) -> CGFloat {
            (pinnedH ?? itemH) * CGFloat(pinned)
                + itemH * CGFloat(compressible)
                + subH * CGFloat(subs)
                + headerH
                + gap * CGFloat(gapCount)
                + extraFixed
        }
        func metrics(
            _ pass: Int, scroll: Bool = false,
            pinnedH: CGFloat? = nil
        ) -> FitRailMetrics {
            FitRailMetrics(
                itemHeightPt: itemH,
                subItemHeightPt: subH,
                headerHeightPt: headerH,
                itemSpacingPt: gap,
                totalHeightPt: total(pinnedH: pinnedH),
                requiresScroll: scroll,
                compressionPass: pass)
        }
        guard availableHeightPt.isFinite,
              total() > availableHeightPt
        else { return metrics(0) }
        let target = max(availableHeightPt, 0)
        // Pass 1: proportional to primary floors.
        let primaryItemFloor = min(
            baseItem, scaledFloor(primaryItemMinHeightPt))
        let primarySubFloor = subs > 0 ? min(
            baseSub,
            scaledFloor(primarySubItemMinHeightPt)) : 0
        let pass1Budget = max(
            target - headerH
                - gap * CGFloat(gapCount)
                - extraFixed, 0)
        let baseItemsTotal = baseItem * CGFloat(items)
            + baseSub * CGFloat(subs)
        if baseItemsTotal > 0 {
            let ratio = min(
                max(pass1Budget / baseItemsTotal, 0), 1)
            itemH = min(max(
                floor(baseItem * ratio),
                primaryItemFloor), baseItem)
            if subs > 0 {
                subH = min(max(
                    floor(baseSub * ratio),
                    primarySubFloor), baseSub)
            }
        }
        if total() <= target { return metrics(1) }
        // Pass 2: gap to its floor.
        let gapFloor = min(gap, safe(minGapPt))
        if gapCount > 0, gap > gapFloor {
            let excess = total() - target
            gap = min(max(
                floor(gap - excess / CGFloat(gapCount)),
                gapFloor), gap)
        }
        if total() <= target { return metrics(2) }
        // Pass 3: header to its floor.
        let headerFloor = min(
            headerH, safe(minHeaderHeightPt))
        if headerH > headerFloor {
            headerH = min(max(
                floor(headerH - (total() - target)),
                headerFloor), headerH)
        }
        if total() <= target { return metrics(3) }
        // Pass 4: non-pinned to secondary floors;
        // pinned hold their pass-3 height.
        let pinnedH = itemH
        let secondaryItemFloor = min(itemH, scaledFloor(
            secondaryItemMinHeightPt
                ?? primaryItemMinHeightPt))
        let secondarySubFloor = subs > 0
            ? min(subH, scaledFloor(
                secondarySubItemMinHeightPt
                    ?? primarySubItemMinHeightPt)) : 0
        let pass4Budget = max(
            target - headerH
                - gap * CGFloat(gapCount)
                - extraFixed
                - pinnedH * CGFloat(pinned), 0)
        let currentTotal = itemH * CGFloat(compressible)
            + subH * CGFloat(subs)
        if currentTotal > 0 {
            let ratio = min(
                max(pass4Budget / currentTotal, 0), 1)
            if compressible > 0 {
                itemH = min(max(
                    floor(itemH * ratio),
                    secondaryItemFloor), itemH)
            }
            if subs > 0 {
                subH = min(max(
                    floor(subH * ratio),
                    secondarySubFloor), subH)
            }
        }
        if total(pinnedH: pinnedH) > target,
           compressible > 0,
           itemH > secondaryItemFloor {
            let excess = total(pinnedH: pinnedH) - target
            itemH = min(max(
                floor(itemH
                    - excess / CGFloat(compressible)),
                secondaryItemFloor), itemH)
        }
        if total(pinnedH: pinnedH) > target,
           subs > 0, subH > secondarySubFloor {
            let excess = total(pinnedH: pinnedH) - target
            subH = min(max(
                floor(subH - excess / CGFloat(subs)),
                secondarySubFloor), subH)
        }
        return metrics(
            4,
            scroll: total(pinnedH: pinnedH) > target,
            pinnedH: pinnedH)
    }
    // MARK: - Solved rail item height enforcement
    // (mirror cycle 1117, Android 5f39e892
    // ShellChromePrimitives.kt railItemModifier,
    // both AdaptiveShellRailScope impls)
    //
    // When the fit solver compressed the rail
    // (compressionPass > 0) and still says it fits
    // without scrolling, the solved height is a
    // budget, not a floor: intrinsic tab content
    // taller than the allocation pushes the last
    // destinations off-rail. Android therefore
    // enforces heightIn(min: solved, max: solved)
    // in exactly that arm. Pass 0 (uncompressed)
    // and the requiresScroll arm keep
    // defaultMinSize semantics: minimum only, the
    // item may grow and the rail scrolls.
    // applyMinHeight == false opts out entirely.
    // iOS parameters: points in the single window,
    // safe-area bounded; the host maps .exact to
    // a fixed frame height, .minimumOnly to
    // minHeight, .none to no height constraint.
    // A garbage solved height resolves to 0,
    // matching the solver's safe() arm; Android
    // Dp arithmetic would propagate it -- flagged,
    // not copied.
    enum RailItemHeightEnforcement: Equatable {
        case none
        case minimumOnly
        case exact
    }

    struct RailItemHeightBounds: Equatable {
        let enforcement: RailItemHeightEnforcement
        let minHeightPt: CGFloat
        let maxHeightPt: CGFloat?
    }

    static func railItemHeightBounds(
        applyMinHeight: Bool = true,
        solvedHeightPt: CGFloat,
        compressionPass: Int,
        requiresScroll: Bool
    ) -> RailItemHeightBounds {
        let solved = solvedHeightPt.isFinite
            ? max(solvedHeightPt, 0) : 0
        guard applyMinHeight else {
            return RailItemHeightBounds(
                enforcement: .none,
                minHeightPt: 0, maxHeightPt: nil)
        }
        if compressionPass > 0, !requiresScroll {
            return RailItemHeightBounds(
                enforcement: .exact,
                minHeightPt: solved,
                maxHeightPt: solved)
        }
        return RailItemHeightBounds(
            enforcement: .minimumOnly,
            minHeightPt: solved, maxHeightPt: nil)
    }

    static func railItemHeightBounds(
        applyMinHeight: Bool = true,
        solvedHeightPt: CGFloat,
        metrics: FitRailMetrics
    ) -> RailItemHeightBounds {
        railItemHeightBounds(
            applyMinHeight: applyMinHeight,
            solvedHeightPt: solvedHeightPt,
            compressionPass: metrics.compressionPass,
            requiresScroll: metrics.requiresScroll)
    }
}

// MARK: - PipBoy telemetry dock + chrome budget
// (mirror cycle 1094, Android 888cdd06
// resolvePipBoyRailChromeBudget +
// shouldDockPipBoyTelemetryInRail in
// ShellRailFitSolver.kt, read live at 43fa147f;
// caller arm in DesignPackShells.kt)
//
// The s1992 solver owed its first caller: whether
// the PipBoy telemetry block docks inside the
// start rail or stays in the bottom bar. Android
// docks only when the docked rail still fits
// without scroll (requiresScroll == false) at
// 48 pt items; a merged header or a collapsed
// single-line header forces docking regardless.
// iOS parameters: points, single window, the
// host feeds its safe-area-bounded measured rail
// height and effective text scale; no macOS
// window/menu-bar copy. Item count is explicit
// (Android defaults to NavDestination.ALL_ITEMS;
// iOS has no such canonical list here, so none
// is invented). Garbage gap/divider resolve to
// 0, matching the solver's safe() arm; Android
// only floors them at 0, so a NaN gap would
// poison its budget -- flagged, not copied.
// Header/telemetry heights scale without ceil
// (28/168 * scale), verbatim; Terminal's budget
// ceils its nav header, PipBoy's does not.
extension CompressedRailItemLayoutPolicy {
    struct PipBoyRailChromeBudget: Equatable {
        let baseHeaderHeightPt: CGFloat
        let minHeaderHeightPt: CGFloat
        let extraFixedHeightPt: CGFloat
    }

    /// Android resolvePipBoyRailChromeBudget,
    /// verbatim: PIP-OS label 28 pt font-scaled,
    /// telemetry block 168 pt font-scaled plus a
    /// divider and two gaps when docked; merged
    /// header adds the 48 pt compact header and
    /// a second divider + two more gaps. Base
    /// and min header are always equal, so pass 3
    /// can never shrink this header.
    static func pipBoyRailChromeBudget(
        baseGapPt: CGFloat,
        mergeHeaderIntoRail: Bool,
        dockTelemetryInRail: Bool,
        dividerThicknessPt: CGFloat,
        fontScale: CGFloat = 1
    ) -> PipBoyRailChromeBudget {
        func safe(_ v: CGFloat) -> CGFloat {
            v.isFinite ? max(v, 0) : 0
        }
        let gap = safe(baseGapPt)
        let divider = safe(dividerThicknessPt)
        let scale = safeFontScale(fontScale)
        let headerLabel = 28 * scale
        let telemetry = dockTelemetryInRail
            ? 168 * scale + divider + gap * 2 : 0
        if mergeHeaderIntoRail {
            let merged = 48 + headerLabel
            return PipBoyRailChromeBudget(
                baseHeaderHeightPt: merged,
                minHeaderHeightPt: merged,
                extraFixedHeightPt:
                    divider * 2 + gap * 3 + telemetry)
        }
        return PipBoyRailChromeBudget(
            baseHeaderHeightPt: headerLabel,
            minHeaderHeightPt: headerLabel,
            extraFixedHeightPt:
                divider + gap + telemetry)
    }

    /// Android shouldDockPipBoyTelemetryInRail:
    /// no start rail never docks; an unmeasured
    /// (non-finite) rail height docks, matching
    /// Android's unspecified arm; otherwise dock
    /// only when the docked budget solves
    /// without requiring scroll at 48 pt items.
    static func shouldDockPipBoyTelemetryInRail(
        useStartRail: Bool,
        availableRailHeightPt: CGFloat,
        baseGapPt: CGFloat,
        mergeHeaderIntoRail: Bool,
        dividerThicknessPt: CGFloat,
        fontScale: CGFloat = 1,
        itemCount: Int
    ) -> Bool {
        guard useStartRail else { return false }
        guard availableRailHeightPt.isFinite
        else { return true }
        let budget = pipBoyRailChromeBudget(
            baseGapPt: baseGapPt,
            mergeHeaderIntoRail: mergeHeaderIntoRail,
            dockTelemetryInRail: true,
            dividerThicknessPt: dividerThicknessPt,
            fontScale: fontScale)
        let metrics = fitRailMetrics(
            availableHeightPt: availableRailHeightPt,
            itemCount: itemCount,
            baseItemHeightPt: 48,
            baseHeaderHeightPt:
                budget.baseHeaderHeightPt,
            baseGapPt: baseGapPt,
            minHeaderHeightPt:
                budget.minHeaderHeightPt,
            extraFixedHeightPt:
                budget.extraFixedHeightPt,
            fontScale: fontScale)
        return !metrics.requiresScroll
    }

    /// Android PipBoyConsoleShell caller arm: with
    /// a start rail, a merged header or a header
    /// collapsed to a single line forces the
    /// telemetry dock even when the solver would
    /// require scroll; otherwise the solver
    /// decides. Without a start rail the
    /// telemetry stays in the bottom bar.
    static func pipBoyTelemetryDockedInRail(
        useStartRail: Bool,
        mergeHeaderIntoRail: Bool,
        collapseHeaderToSingleLine: Bool,
        availableRailHeightPt: CGFloat,
        baseGapPt: CGFloat,
        dividerThicknessPt: CGFloat,
        fontScale: CGFloat = 1,
        itemCount: Int
    ) -> Bool {
        guard useStartRail else { return false }
        if mergeHeaderIntoRail
            || collapseHeaderToSingleLine {
            return true
        }
        return shouldDockPipBoyTelemetryInRail(
            useStartRail: useStartRail,
            availableRailHeightPt:
                availableRailHeightPt,
            baseGapPt: baseGapPt,
            mergeHeaderIntoRail: mergeHeaderIntoRail,
            dividerThicknessPt: dividerThicknessPt,
            fontScale: fontScale,
            itemCount: itemCount)
    }

    /// Where the PipBoy telemetry cells render
    /// (mirror cycle 1097 host wiring). Exactly
    /// one placement is live at a time, so the
    /// cells are never duplicated between the
    /// rail and the bottom bar.
    enum PipBoyTelemetryPlacement: Equatable {
        case rail
        case bottomBar
        case hidden
    }

    /// Host placement verdict: the software
    /// keyboard hides telemetry entirely (the
    /// existing pipBoyTelemetryVisible rule);
    /// otherwise the c1094 dock solver decides
    /// rail vs bottom bar. iOS has no merged-
    /// header or single-line-header arm yet, so
    /// both forced-dock inputs are false here --
    /// when those hosts land they feed this
    /// verdict, not a second copy of it.
    static func pipBoyTelemetryPlacement(
        isWide: Bool,
        keyboardVisible: Bool,
        availableRailHeightPt: CGFloat,
        baseGapPt: CGFloat,
        dividerThicknessPt: CGFloat,
        fontScale: CGFloat = 1,
        itemCount: Int
    ) -> PipBoyTelemetryPlacement {
        if keyboardVisible { return .hidden }
        return pipBoyTelemetryDockedInRail(
            useStartRail: isWide,
            mergeHeaderIntoRail: false,
            collapseHeaderToSingleLine: false,
            availableRailHeightPt:
                availableRailHeightPt,
            baseGapPt: baseGapPt,
            dividerThicknessPt: dividerThicknessPt,
            fontScale: fontScale,
            itemCount: itemCount) ? .rail : .bottomBar
    }
}

// Session 2001 (Android 8da3b522, in
// 54da1823..15db9287): panel headers split to
// two rows below 380 dp so title/close are not
// crushed -- the compact breakpoint moved
// 340 -> 380. Android verdict verbatim
// (ThemedToolChrome.kt
// shouldUseCompactTwoRowPanelHeader): two rows
// only when the header has actions, and either
// width < 380, or fontScale >= 1.5 with
// width < 600. iOS audit at 07c3a158: no panel
// header verdict existed -- EntityHeader
// trailing stack (s1947, 360 pt pane/window)
// and sheet header stack (s1946, font only)
// are different hosts and stay separate.
// iOS parameters: dp -> pt 1:1, width is the
// measured panel width (never scene window),
// fontScale is linkpointTextScale (Dynamic
// Type rides on top, not counted, flagged).
// Verbatim comparisons: NaN/infinite width
// never compacts, unmeasured hosts feed their
// measured width once known. Host wiring (two
// row title/actions layout, VoiceOver order
// title -> actions -> close) is owed; this is
// the verdict seam. UNVERIFIED-ON-APPLE.
enum PanelHeaderCompactPolicy {
    /// Android PANEL_HEADER_COMPACT_BREAKPOINT
    /// (380 since 8da3b522; was 340).
    static let compactBreakpointPt: CGFloat = 380
    /// Android
    /// PANEL_HEADER_LARGE_FONT_COMPACT_BREAKPOINT.
    static let largeFontCompactBreakpointPt:
        CGFloat = 600
    /// Android
    /// PANEL_HEADER_COMPACT_FONT_SCALE_BREAKPOINT.
    static let compactFontScaleBreakpoint:
        CGFloat = 1.5

    /// Android shouldUseCompactTwoRowPanelHeader,
    /// verbatim.
    static func shouldUseCompactTwoRow(
        maxWidthPt: CGFloat,
        hasHeaderActions: Bool,
        fontScale: CGFloat = 1
    ) -> Bool {
        hasHeaderActions
            && (maxWidthPt < compactBreakpointPt
                || (fontScale
                    >= compactFontScaleBreakpoint
                    && maxWidthPt
                        < largeFontCompactBreakpointPt))
    }
}

// Mirror cycle 1100 (Android d9231275, merged
// 6f7c1114 in 6c272961..6f7c1114): shared
// compact-height sheet / docked-panel scroll
// contract extracted to
// CompactChromeScrollContract.kt. The genuinely
// new verdicts: (1) sheets with a fixed body
// header (search bar, category tab strip)
// declare its height as a reserve so chrome
// unpins before the primary list/grid starves
// -- effective threshold is the 72dp compact
// min body PLUS the reserve (emoji picker
// 124dp, region debug console 124dp since
// e306e79c, was 56dp at c1100); (2) under
// unified scroll, adaptive lists/grids render
// non-lazy (plain column / chunked equal rows)
// instead of LazyColumn/LazyVerticalGrid, which
// throw on unbounded height inside an ancestor
// scroll. iOS audit at 613f447e: s1941 already
// has the 72pt floor, unified verdict and
// clampHeightBounds; no reserve, no adaptive
// container verdict existed.
// iOS parameters: dp -> pt 1:1, touch sheet in
// a single window, safe-area-bounded measured
// heights; the host feeds measured fixed-header
// height (search/tab strip inside the sheet
// body, never the navigation bar) and switches
// List/LazyVGrid to VStack/chunked rows when
// unified. Garbage adaptation: Android
// unspecified base -> 72, unspecified reserve
// -> 0, specified values coerce at 0; iOS nil
// or non-finite takes the same defaults (a
// NaN reserve must never poison the threshold
// and pin chrome over a crushed body). Host
// wiring (emoji/region-debug sheets declaring
// reserves, adaptive containers, terrain
// docked scrollable body) is owed; this is the
// verdict seam. UNVERIFIED-ON-APPLE.
enum CompactChromeScrollContractPolicy {
    /// Android EMOJI_PICKER_HEADER_RESERVE.
    static let emojiPickerHeaderReservePt:
        Double = 124
    /// Android region-debug console reserve
    /// (e306e79c, mirror c1105): raised 56 -> 124,
    /// matching the emoji picker reserve. At 56 the
    /// fixed body content above the transcript
    /// (48pt quick chips, list spacing, panel body
    /// padding, optional unavailable banner) already
    /// exceeded the reserve, so chrome stayed pinned
    /// while the transcript crushed to 63/67/46pt --
    /// below the 72pt primary-scroll minimum -- on
    /// small / keyboard-open viewports. At 124 the
    /// effective threshold is 196pt and those
    /// configs unpin into unified scroll, where the
    /// transcript takes its floored unified height
    /// (s2005) instead of crushing pinned. iOS
    /// parameters: dp -> pt 1:1, touch sheet,
    /// safe-area-bounded measured body height fed
    /// by the host; no region-debug host exists yet,
    /// so this updates the verdict seam only.
    static let regionDebugHeaderReservePt:
        Double = 124

    /// Android
    /// resolveEffectiveCompactMinBodyHeight,
    /// verbatim modulo garbage defaults above.
    static func effectiveCompactMinBodyHeight(
        compactMinBodyHeight: Double? =
            CompactHeightSheetScrollPolicy
                .compactMinBodyHeight,
        compactBodyHeaderReserve: Double? = 0
    ) -> Double {
        let base: Double
        if let compactMinBodyHeight,
            compactMinBodyHeight.isFinite {
            base = max(0, compactMinBodyHeight)
        } else {
            base = CompactHeightSheetScrollPolicy
                .compactMinBodyHeight
        }
        let reserve: Double
        if let compactBodyHeaderReserve,
            compactBodyHeaderReserve.isFinite {
            reserve = max(0, compactBodyHeaderReserve)
        } else {
            reserve = 0
        }
        return base + reserve
    }

    /// How an adaptive list/grid renders: lazy
    /// while chrome is pinned, non-lazy inside
    /// the unified parent scroll.
    enum AdaptiveContainerMode {
        case lazy
        case nonLazyColumn
        case chunkedRows
    }

    static func adaptiveListMode(
        unifiedScroll: Bool
    ) -> AdaptiveContainerMode {
        unifiedScroll ? .nonLazyColumn : .lazy
    }

    static func adaptiveGridMode(
        unifiedScroll: Bool
    ) -> AdaptiveContainerMode {
        unifiedScroll ? .chunkedRows : .lazy
    }

    /// Android unified-grid column count:
    /// step = max(minCell + spacing, 1); columns
    /// = max(1, int((width + spacing) / step));
    /// unmeasured/non-finite width -> 1 column.
    static func unifiedGridColumns(
        widthPt: Double?,
        minCellSizePt: Double,
        horizontalSpacingPt: Double
    ) -> Int {
        guard let widthPt, widthPt.isFinite
        else { return 1 }
        let step = max(
            minCellSizePt + horizontalSpacingPt, 1)
        guard step.isFinite else { return 1 }
        let quotient =
            (widthPt + horizontalSpacingPt) / step
        guard quotient.isFinite else { return 1 }
        return max(1, Int(min(quotient, 100000)))
    }
}

// MARK: - Rail badge offset + initial-selection
// scroll guard (session 2002)
//
// Android cdf361c4 (ShellChromePrimitives.kt):
// ShellVerticalRailItemContent shifts a badged
// icon 17dp start-ward so the badge at the
// icon's top-end clears the centered label
// below at enlarged font scales, and
// ScrollableShellRail no longer brings the
// initially selected tab into view on first
// composition (that scrolled merged rail
// headers/wordmarks above the viewport) --
// only a later false -> true selection change
// on a scrollable rail scrolls. The iOS audit
// found neither seam in the rail policy (no
// badge offset, no previous-selection state;
// host railItem views carry no such contract),
// so this lands the pure contract in iOS
// parameters: touch rail, Dynamic Type label
// below the icon, ScrollViewReader host owed
// the wiring, never faked here.
extension CompressedRailItemLayoutPolicy {
    /// Leading-ward icon shift in points for a
    /// badged vertical rail item (Android
    /// offset(x = -17.dp) when badgeCount > 0,
    /// no shift otherwise). The value is signed
    /// in leading coordinates: the host applies
    /// it toward the leading edge, flipping the
    /// physical sign under RTL. Android's
    /// absolute -17dp does not flip, so in RTL
    /// (badge at top-start) it shifts the icon
    /// into the badge side; that defect is not
    /// copied. A non-positive count is unbadged.
    static func badgedIconLeadingOffsetPt(
        badgeCount: Int
    ) -> CGFloat {
        badgeCount > 0 ? -17 : 0
    }

    /// Whether a scrollable rail item should be
    /// scrolled into view (Android
    /// ScrollableShellRail: previousSelected
    /// starts null, so first composition never
    /// scrolls even when the item starts
    /// selected and the rail scrolls; only a
    /// recorded false -> true transition on a
    /// scrollable rail brings it into view).
    /// A nil previous value is first
    /// composition; a non-scrollable rail never
    /// scrolls, matching Android's maxValue
    /// guard.
    static func shouldScrollRailItemIntoView(
        previousSelected: Bool?,
        selected: Bool,
        isScrollable: Bool
    ) -> Bool {
        previousSelected == false
            && selected && isScrollable
    }
}

// MARK: - Region-debug transcript heights (session 2005)

// Android 127758d5 (c03081c0..c10f2f32): in unified
// scroll the region-debug transcript's fixed height
// is max(clampHeightBoundsToViewport(windowHeight,
// minHeight = 120.dp).first, 72.dp). The clamp alone
// measured 63/67/46dp on crushed viewports -- below
// the 72dp compact min body floor -- so the floor is
// applied after clamping, even when it exceeds the
// visible window: the unified parent scroll absorbs
// the excess, which is the point of unifying. The
// pinned (non-unified) branch keeps
// viewportBoundedHeightIn(minHeight = 220.dp).
// iOS audit at 6400b344: no region-debug console host
// exists yet (code search 0); c1100 landed the
// header reserve (56pt then, 124pt since c1105),
// header reserve, s1941 the clamp. This is the
// transcript-height verdict the host will consume:
// dp -> pt 1:1, touch sheet, safe-area-bounded
// measured heights fed by the host. Garbage: unknown
// or non-finite window height keeps the unclamped
// 120pt request (Android unspecified/infinity), a
// negative window clamps to 0 then floors to 72.
// UNVERIFIED-ON-APPLE.
extension CompactChromeScrollContractPolicy {
    /// Android unified-branch requested min height.
    static let regionDebugTranscriptUnifiedMinPt:
        Double = 120
    /// Android pinned-branch min height.
    static let regionDebugTranscriptPinnedMinPt:
        Double = 220

    /// Fixed transcript height under unified scroll:
    /// the 120pt request clamped to the window, then
    /// floored at the 72pt compact min body height.
    static func regionDebugTranscriptUnifiedHeightPt(
        windowHeightPt: Double?
    ) -> Double {
        let clamped = CompactHeightSheetScrollPolicy
            .clampHeightBounds(
                availableHeight: windowHeightPt,
                minHeight:
                    regionDebugTranscriptUnifiedMinPt,
                maxHeight: nil
            ).minHeight
            ?? regionDebugTranscriptUnifiedMinPt
        return max(
            clamped,
            CompactHeightSheetScrollPolicy
                .compactMinBodyHeight)
    }

    /// Pinned-branch transcript bounds: the 220pt
    /// request clamped to the available height, so
    /// the floor never exceeds the visible sheet.
    static func regionDebugTranscriptPinnedBoundsPt(
        availableHeightPt: Double?
    ) -> (minHeight: Double?, maxHeight: Double?) {
        CompactHeightSheetScrollPolicy
            .clampHeightBounds(
                availableHeight: availableHeightPt,
                minHeight:
                    regionDebugTranscriptPinnedMinPt,
                maxHeight: nil)
    }
}

// MARK: - Frutiger Aero header collapse (session 2006)

// Android cdf361c4 (ClassicAppShells.kt
// FrutigerAeroShell): the Frutiger Aero header
// collapses to a single line on non-wide phones,
// not only under the compact-height policy. The
// verdict is compactPolicy.collapseHeaderToSingleLine
// || !state.isWide, applied in three places: the
// top bar's vertical padding (0 collapsed, 2
// otherwise), the header's collapseToSingleLine
// flag (new in cdf361c4), and the header row's
// top/bottom padding (0 collapsed, 1 otherwise).
// collapseHeaderToSingleLine itself is
// isCompactHeight && !mergeHeaderIntoRail
// (ShellChromePrimitives.kt ShellCompactHeightPolicy).
// iOS audit at 6c2a7f46: no FrutigerAeroShell host
// and no shell_frutiger_aero_topbar identifier yet;
// frutigerAero exists as a look/palette only, and
// the collapseHeaderToSingleLine name on iOS is the
// PipBoy forced-dock input (c1094), a different
// verdict. This is the header verdict the host
// will consume: dp -> pt 1:1, isWide is the shell's
// wide-layout verdict (regular width class /
// start-rail posture), never a raw scene width.
// UNVERIFIED-ON-APPLE.
enum FrutigerAeroHeaderPolicy {
    /// Android testTag on the Frutiger top bar.
    static let topBarIdentifier =
        "shell_frutiger_aero_topbar"

    /// Android cdf361c4 verdict, verbatim:
    /// compact-height collapse OR non-wide.
    static func collapseToSingleLine(
        compactHeightCollapse: Bool,
        isWide: Bool
    ) -> Bool {
        compactHeightCollapse || !isWide
    }

    /// Top-bar vertical padding: 0 collapsed,
    /// 2 pt otherwise.
    static func topBarVerticalPaddingPt(
        compactHeightCollapse: Bool,
        isWide: Bool
    ) -> Double {
        collapseToSingleLine(
            compactHeightCollapse:
                compactHeightCollapse,
            isWide: isWide) ? 0 : 2
    }

    /// Header-row top (and bottom) padding:
    /// 0 collapsed, 1 pt otherwise.
    static func headerRowVerticalPaddingPt(
        compactHeightCollapse: Bool,
        isWide: Bool
    ) -> Double {
        collapseToSingleLine(
            compactHeightCollapse:
                compactHeightCollapse,
            isWide: isWide) ? 0 : 1
    }
}

// MARK: - Minimap collapsed pill (mirror cycle 1103)

// Android 8da3b522 (WorldMinimapOverlay.kt collapsed
// pill, ~:930-945): the collapsed minimap pill sets
// showTopStrip = false -- the decorative top strip
// squeezed the 48 dp close button below touch target
// inside the pill height budget -- and the stacked
// collapsed header's vertical padding drops 4 -> 2 dp
// (horizontal stays the density text-button padding).
// iOS audit at 3ec46679: no showTopStrip / collapsed-
// pill seam and no world_minimap_overlay identifier;
// HudSlotCoordinatorPolicy.minTouchTarget is already
// 48 pt. This is the pill verdict the iOS minimap
// host will consume, in iOS parameters: touch-first
// 48 pt close target (above the 44 pt HIG floor),
// single-window overlay, safe-area insets stay the
// host's. dp -> pt 1:1. UNVERIFIED-ON-APPLE.
enum MinimapCollapsedPillPolicy {
    /// Android testTag on the minimap overlay.
    static let overlayIdentifier =
        "world_minimap_overlay"

    /// 8da3b522: no decorative top strip inside the
    /// collapsed pill -- it squeezes the close
    /// button below its touch target.
    static let showTopStripInCollapsedPill = false

    /// Close-button touch target the pill budget
    /// protects, pt.
    static let closeButtonTouchTargetPt: Double = 48

    /// Stacked collapsed-header vertical padding,
    /// pt per side (8da3b522: 4 -> 2).
    static let stackedHeaderVerticalPaddingPt:
        Double = 2

    /// Total vertical insets around stacked header
    /// content: both sides at 2 pt.
    static var stackedHeaderVerticalInsetsPt:
        Double {
        stackedHeaderVerticalPaddingPt * 2
    }

    /// Stacked header height for measured content:
    /// content + 4 pt insets. Unmeasured or
    /// non-positive content yields nil -- the host
    /// keeps its intrinsic pill height rather than
    /// collapsing around the close target.
    static func stackedHeaderHeightPt(
        contentHeightPt: Double?
    ) -> Double? {
        guard let contentHeightPt,
              contentHeightPt.isFinite,
              contentHeightPt > 0 else {
            return nil
        }
        return contentHeightPt
            + stackedHeaderVerticalInsetsPt
    }

    /// Whether a measured pill height still fits
    /// the 48 pt close target. Unknown height
    /// never claims a fit.
    static func fitsCloseTouchTarget(
        pillHeightPt: Double?
    ) -> Bool {
        guard let pillHeightPt,
              pillHeightPt.isFinite else {
            return false
        }
        return pillHeightPt
            >= closeButtonTouchTargetPt
    }
}

// MARK: - LiquidGlass book-compact rail
// (session 2008, Android cdf361c4)
//
// LiquidGlass locally uses its start rail in
// compact-height book posture (shared compact
// policy unchanged) so the leading-pane dock
// flag clears and the canopy fits between rail
// and hinge; the ultra-compact dock drops its
// vertical padding to meet the 85% unobstructed
// floor. iOS audit @9a212370: LiquidGlassShellView
// switches rail/dock on context.isWide alone --
// no book leading-pane, compact-height, or
// ultra-compact seam, and the shell context
// carries no book/hinge producer yet. This is
// the verdict in iOS parameters (single-window
// touch shell, safe-area insets host-owned);
// host wiring owed. Unknown book width (nil,
// non-finite, non-positive) never promotes the
// rail; unknown rail width yields no canopy cap
// rather than a guessed one. UNVERIFIED-ON-APPLE.
enum LiquidGlassBookRailPolicy {
    struct Verdict: Equatable {
        /// Book posture promoted the rail locally.
        let useBookCompactRail: Bool
        /// Effective rail: shared or book-promoted.
        let useStartRail: Bool
        /// Bottom dock: hidden by the shared
        /// policy, the book rail, or the keyboard.
        let showBottomDock: Bool
        /// Leading-pane dock width; nil once any
        /// rail stands (Android bookDockWidthDp).
        let bookDockWidthPt: Double?
        /// Canopy cap between rail and hinge:
        /// book - rail - 2 * panelGap, floored 0.
        let bookRailCanopyMaxWidthPt: Double?
        /// Status-bar padding on the top chrome:
        /// only with no rail and no book pane.
        let applyStatusBarsPadding: Bool
        /// Dock outer vertical padding: 0 ultra-
        /// compact, else max(panelGap / 2, 4).
        let dockOuterVerticalPaddingPt: Double
        /// Dock content vertical padding.
        let dockContentVerticalPaddingPt: Double
        /// Dock tab vertical padding: 0 ultra-
        /// compact, else the density micro spacing.
        let dockTabVerticalPaddingPt: Double
    }

    private static func sanitised(
        _ value: Double?
    ) -> Double? {
        guard let value, value.isFinite,
              value > 0 else { return nil }
        return value
    }

    private static func sanitisedNonNegative(
        _ value: Double
    ) -> Double {
        value.isFinite && value > 0 ? value : 0
    }

    static func verdict(
        sharedUseStartRail: Bool,
        hideBottomBar: Bool,
        keyboardVisible: Bool,
        isCompactHeight: Bool,
        isUltraCompactWidth: Bool,
        bookLeadingPaneWidthPt: Double?,
        startRailWidthPt: Double?,
        panelGapPt: Double,
        microSpacingPt: Double
    ) -> Verdict {
        let bookWidth = sanitised(
            bookLeadingPaneWidthPt)
        let useBookCompactRail = bookWidth != nil
            && isCompactHeight
            && !sharedUseStartRail
        let useStartRail = sharedUseStartRail
            || useBookCompactRail
        let gap = sanitisedNonNegative(panelGapPt)
        let canopy: Double?
        if let bookWidth, useStartRail,
           let railWidth = sanitised(
               startRailWidthPt) {
            canopy = max(
                bookWidth - railWidth - gap * 2, 0)
        } else {
            canopy = nil
        }
        return Verdict(
            useBookCompactRail: useBookCompactRail,
            useStartRail: useStartRail,
            showBottomDock: !hideBottomBar
                && !useBookCompactRail
                && !keyboardVisible,
            bookDockWidthPt: useStartRail
                ? nil : bookWidth,
            bookRailCanopyMaxWidthPt: canopy,
            applyStatusBarsPadding: !useStartRail
                && bookWidth == nil,
            dockOuterVerticalPaddingPt:
                isUltraCompactWidth
                ? 0 : max(gap * 0.5, 4),
            dockContentVerticalPaddingPt:
                isUltraCompactWidth ? 0 : 4,
            dockTabVerticalPaddingPt:
                isUltraCompactWidth
                ? 0
                : sanitisedNonNegative(
                    microSpacingPt))
    }
}

// Session 2009: Android 8da3b522 dialog-footer
// end-cutout clearance + world-tools camera chip
// order. iOS has no ThemedDialog host and no
// terrain-sculpt chip yet (code search 0/0), so
// these are pure verdicts for the future hosts;
// no fake chip is rendered. UNVERIFIED-ON-APPLE.

/// Android ThemedDialog footer padding:
/// dialogPad = spacingUnit coerced 12...20, footer
/// start/end = dialogPad + 2 (8da3b522, was
/// dialogPad), top = max(dialogPad / 2,
/// compactSpacing), bottom = dialogPad. Garbage
/// spacing sanitises to the 12 floor, garbage
/// compact spacing to 0 (Android NaN-poisons;
/// iOS never propagates NaN into layout).
enum ThemedDialogFooterPolicy {
    struct Verdict: Equatable {
        let dialogPadPt: Double
        let footerLeadingPt: Double
        let footerTrailingPt: Double
        let footerTopPt: Double
        let footerBottomPt: Double
    }

    static func verdict(
        spacingUnitPt: Double,
        compactSpacingPt: Double
    ) -> Verdict {
        let unit = spacingUnitPt.isFinite
            ? spacingUnitPt : 12
        let pad = min(max(unit, 12), 20)
        let compact = compactSpacingPt.isFinite
            && compactSpacingPt > 0
            ? compactSpacingPt : 0
        return Verdict(
            dialogPadPt: pad,
            footerLeadingPt: pad + 2,
            footerTrailingPt: pad + 2,
            footerTopPt: max(pad * 0.5, compact),
            footerBottomPt: pad)
    }
}

/// Android WorldToolsMenuSheet cameraPhotoChips
/// order after 8da3b522: photo, snapshot, camera
/// presets and PiP lead their grid; terrain sculpt
/// moved from first to last so camera chips lead.
/// Identifiers are the Android testTags verbatim.
enum WorldToolsCameraChipOrderPolicy {
    static let orderedChipIdentifiers: [String] = [
        "world_phototools_chip",
        "world_snapshot_chip",
        "world_camera_presets_chip",
        "world_pip_chip",
        "world_terrain_sculpt_chip",
    ]

    /// Terrain sculpt never leads the camera grid.
    static var terrainSculptLeadsGrid: Bool {
        orderedChipIdentifiers.first
            == "world_terrain_sculpt_chip"
    }
}

/// Android PhototoolsDrawer pinned capture footer
/// after 15db9287 (session 2010): the footer column
/// spacing is densityTokens.compactSpacing, never
/// listSpacing. At the comfortable profile that is
/// 8pt instead of 14pt per gap, which is what keeps
/// the capture bar pinned at a 380pt panel height;
/// the tab body above it keeps listSpacing. iOS has
/// no phototools drawer host or density-token seam
/// yet (code search: phototools_pinned_capture_bar
/// 0, densityTokens 0), so this is the pure verdict
/// the host will consume; no fake drawer is
/// rendered. dp -> pt 1:1, touch sheet, safe-area
/// bounds owned by the host.
enum PhototoolsPinnedFooterPolicy {
    static let identifier =
        "phototools_pinned_capture_bar"
    static let stageAvatarsIdentifier =
        "phototools_stage_avatars"
    /// Android compactMinBodyHeight for the drawer:
    /// the 72pt default crushes the tab body to 0 at
    /// compact heights, 160 unpins the footer at
    /// 380; 112 holds both.
    static let compactMinBodyHeightPt: Double = 112
    static let bodySpacingOverridePt: Double = 8

    enum DensityProfile {
        case compact, standard, comfortable
    }

    /// Android densityTokensFor(layout) nav-chrome
    /// overrides that move compactSpacing.
    enum NavOverride {
        case none, swissGrid, frutigerAero
        case bottomTerminal
    }

    enum CaptureMode {
        case photo, lens, video
    }

    struct Verdict: Equatable {
        /// Footer row spacing: compactSpacing.
        var rowSpacingPt: Double
        /// Tab-body spacing, kept for the saving
        /// comparison: listSpacing.
        var listSpacingPt: Double
        var rowCount: Int
        var gapCount: Int
        /// Height the compact footer saves against
        /// the old listSpacing footer.
        var spacingSavingVsListPt: Double
        /// Freeze-frame/hide-HUD row shows in every
        /// mode except video (Android verbatim).
        var showsFreezeRow: Bool
        var compactMinBodyHeightPt: Double
        var bodySpacingOverridePt: Double
    }

    static func verdict(
        profile: DensityProfile,
        navOverride: NavOverride = .none,
        compactDensityEnabled: Bool = false,
        captureMode: CaptureMode,
        gapPt: Double? = nil
    ) -> Verdict {
        // Session 2011: spacing comes from the shared
        // DensityTokenPolicy producer (Android
        // densityTokensFor), not a private copy.
        let tokens = DensityTokenPolicy.tokens(
            profile: profile, navOverride: navOverride,
            compactDensityEnabled: compactDensityEnabled,
            gapPt: gapPt)
        let compact = tokens.compactSpacingPt
        let list = tokens.listSpacingPt
        let showsFreeze = captureMode != .video
        // Footer rows: freeze (non-video), stage
        // avatars, capture row for the mode.
        let rows = showsFreeze ? 3 : 2
        let gaps = rows - 1
        return Verdict(
            rowSpacingPt: compact,
            listSpacingPt: list,
            rowCount: rows,
            gapCount: gaps,
            spacingSavingVsListPt:
                Double(gaps) * max(list - compact, 0),
            showsFreezeRow: showsFreeze,
            compactMinBodyHeightPt:
                compactMinBodyHeightPt,
            bodySpacingOverridePt:
                bodySpacingOverridePt)
    }
}

/// Android LookResolver.densityTokensFor producer
/// (session 2011): the full ResolvedDensityTokens
/// table the s2010 phototools footer and the c1106
/// chat-banner padding were waiting on. Profile
/// tiers compact < standard < comfortable, nav
/// overrides Swiss Grid / Frutiger Aero / Bottom
/// Terminal, compact-density forces the compact
/// tier, and a compact pack's positive gap clamps
/// listSpacing to 4...6 (both Android branches).
/// minTouchTarget stays 48pt in every tier
/// (Android WCAG floor verbatim; iOS hosts may
/// still apply their own 44pt minimum on top).
/// Garbage gap/spacingUnit never poisons a token:
/// the profile value stands (iOS garbage rule).
/// dp -> pt 1:1. UNVERIFIED-ON-APPLE.
enum DensityTokenPolicy {
    typealias Profile =
        PhototoolsPinnedFooterPolicy.DensityProfile
    typealias NavOverride =
        PhototoolsPinnedFooterPolicy.NavOverride

    struct Tokens: Equatable {
        var profile: Profile
        var controlHorizontalPaddingPt: Double
        var controlVerticalPaddingPt: Double
        var textButtonHorizontalPaddingPt: Double
        var menuItemHorizontalPaddingPt: Double
        var menuItemVerticalPaddingPt: Double
        var rowVerticalPaddingPt: Double
        var microSpacingPt: Double
        var compactSpacingPt: Double
        var listSpacingPt: Double
        var screenPaddingPt: Double
        var cardPaddingPt: Double
        var sectionSpacingPt: Double
        var minTouchTargetPt: Double
        var hudChipHorizontalPaddingPt: Double
        var hudChipIconGapPt: Double
        /// Android itemSpacing = compactSpacing.
        var itemSpacingPt: Double { compactSpacingPt }
    }

    static func tokens(
        profile: Profile,
        navOverride: NavOverride = .none,
        compactDensityEnabled: Bool = false,
        gapPt: Double? = nil,
        spacingUnitPt: Double? = nil
    ) -> Tokens {
        let gap = gapPt.flatMap {
            $0.isFinite && $0 >= 0 ? $0 : nil
        }
        if compactDensityEnabled {
            var t = baseTokens(profile: .compact)
            if profile == .compact, let gap, gap > 0 {
                t.listSpacingPt = min(max(gap, 4), 6)
            }
            return t
        }
        var t = baseTokens(profile: profile)
        switch navOverride {
        case .swissGrid:
            t.rowVerticalPaddingPt = 16
            t.microSpacingPt = 4
            t.compactSpacingPt = 8
            t.listSpacingPt = 16
            t.screenPaddingPt = 16
            t.cardPaddingPt = 16
            t.sectionSpacingPt = 24
        case .frutigerAero:
            t.microSpacingPt = 4
            t.compactSpacingPt = 8
            if let gap { t.listSpacingPt = gap }
            if let unit = spacingUnitPt.flatMap({
                $0.isFinite && $0 >= 0 ? $0 : nil
            }) {
                t.screenPaddingPt = unit
                t.cardPaddingPt = unit
            }
        case .bottomTerminal:
            t.microSpacingPt = 3
            t.compactSpacingPt = 6
            if let gap { t.listSpacingPt = gap }
        case .none:
            if profile == .compact, let gap, gap > 0 {
                t.listSpacingPt = min(max(gap, 4), 6)
            }
        }
        return t
    }

    /// Android cardStackSpacingFor: zero-gap quiet /
    /// ruled stacks keep 0, everything else inherits
    /// listSpacing. Garbage gap is never zero-gap.
    static func cardStackSpacingPt(
        tokens: Tokens,
        gapPt: Double?,
        isQuietOrRuleCard: Bool
    ) -> Double {
        if isQuietOrRuleCard, let gapPt,
           gapPt.isFinite, gapPt == 0 {
            return 0
        }
        return tokens.listSpacingPt
    }

    private static func baseTokens(
        profile: Profile
    ) -> Tokens {
        switch profile {
        case .compact:
            return Tokens(
                profile: .compact,
                controlHorizontalPaddingPt: 12,
                controlVerticalPaddingPt: 6,
                textButtonHorizontalPaddingPt: 6,
                menuItemHorizontalPaddingPt: 10,
                menuItemVerticalPaddingPt: 6,
                rowVerticalPaddingPt: 6,
                microSpacingPt: 2,
                compactSpacingPt: 4,
                listSpacingPt: 6,
                screenPaddingPt: 8,
                cardPaddingPt: 8,
                sectionSpacingPt: 12,
                minTouchTargetPt: 48,
                hudChipHorizontalPaddingPt: 5,
                hudChipIconGapPt: 3)
        case .standard:
            return Tokens(
                profile: .standard,
                controlHorizontalPaddingPt: 18,
                controlVerticalPaddingPt: 10,
                textButtonHorizontalPaddingPt: 8,
                menuItemHorizontalPaddingPt: 14,
                menuItemVerticalPaddingPt: 8,
                rowVerticalPaddingPt: 10,
                microSpacingPt: 4,
                compactSpacingPt: 6,
                listSpacingPt: 10,
                screenPaddingPt: 12,
                cardPaddingPt: 12,
                sectionSpacingPt: 16,
                minTouchTargetPt: 48,
                hudChipHorizontalPaddingPt: 6,
                hudChipIconGapPt: 4)
        case .comfortable:
            return Tokens(
                profile: .comfortable,
                controlHorizontalPaddingPt: 24,
                controlVerticalPaddingPt: 12,
                textButtonHorizontalPaddingPt: 10,
                menuItemHorizontalPaddingPt: 18,
                menuItemVerticalPaddingPt: 12,
                rowVerticalPaddingPt: 14,
                microSpacingPt: 6,
                compactSpacingPt: 8,
                listSpacingPt: 14,
                screenPaddingPt: 16,
                cardPaddingPt: 16,
                sectionSpacingPt: 20,
                minTouchTargetPt: 48,
                hudChipHorizontalPaddingPt: 7,
                hudChipIconGapPt: 5)
        }
    }
}

// Session 2012: resolved-layout host feeding the
// s2011 DensityTokenPolicy producer. Android
// densityTokensFor(layout, compactDensityEnabled)
// reads layout.densityProfile, layout.navChrome,
// layout.look.gap and layout.spacingUnit
// (LookResolver.kt:1990, read live at 9a22c0f3);
// the per-pack values below are
// GeneratedCanonicalLayoutPacks verbatim at the
// same head, all 21 packs. iOS LayoutPack carries
// no densityProfile and its spacingUnit drifts
// from canonical on most packs (e.g. terminal
// 8 vs 12, frutiger_aero 10 vs 14), and the
// skeuomorph canonicalLook gap is 12 vs Android
// 8, so the host resolves from this canonical
// table by key instead of trusting those fields;
// aligning LayoutPack itself is owed separately
// (it would move many existing hosts). Aliases
// resolve through the canonical alias table;
// unknown/nil/blank keys return nil, never a
// guessed profile. UNVERIFIED-ON-APPLE.

extension DensityTokenPolicy {
    /// Canonical per-pack density inputs (Android
    /// GeneratedCanonicalLayoutPacks @ 9a22c0f3).
    struct LayoutInputs: Equatable {
        var profile: Profile
        var navOverride: NavOverride
        var gapPt: Double
        var spacingUnitPt: Double
    }

    static func layoutInputs(
        forLayoutKey key: String?
    ) -> LayoutInputs? {
        guard let key else { return nil }
        let trimmed = key.trimmingCharacters(
            in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let resolved = SemanticLookPrimitivesPolicy
            .canonicalAliases[trimmed] ?? trimmed
        func inputs(
            _ profile: Profile,
            _ nav: NavOverride = .none,
            _ gap: Double, _ unit: Double
        ) -> LayoutInputs {
            LayoutInputs(
                profile: profile, navOverride: nav,
                gapPt: gap, spacingUnitPt: unit)
        }
        switch resolved {
        case "terminal":
            return inputs(.standard, .bottomTerminal, 9, 12)
        case "pipboy":
            return inputs(.standard, .none, 10, 12)
        case "win95":
            return inputs(.standard, .none, 8, 12)
        case "swiss":
            return inputs(.comfortable, .swissGrid, 16, 16)
        case "brutalist":
            return inputs(.compact, .none, 4, 8)
        case "skeuomorph":
            return inputs(.standard, .none, 8, 12)
        case "lcars":
            return inputs(.compact, .none, 6, 10)
        case "metro":
            return inputs(.compact, .none, 2, 14)
        case "frutiger_aero":
            return inputs(.comfortable, .frutigerAero, 11, 14)
        case "rule_rail":
            return inputs(.compact, .none, 0, 11)
        case "press":
            return inputs(.compact, .none, 0, 14)
        case "liquid_glass":
            return inputs(.comfortable, .none, 12, 14)
        case "m3_expressive":
            return inputs(.comfortable, .none, 10, 14)
        case "cyberpunk":
            return inputs(.compact, .none, 4, 10)
        case "polished":
            return inputs(.comfortable, .none, 12, 14)
        case "orbital":
            return inputs(.standard, .none, 10, 12)
        case "compact":
            return inputs(.compact, .none, 8, 10)
        case "stargate":
            return inputs(.compact, .none, 8, 10)
        case "winamp":
            return inputs(.compact, .none, 8, 8)
        case "psp_xmb":
            return inputs(.standard, .none, 10, 12)
        case "mac_aqua":
            return inputs(.standard, .none, 10, 12)
        default:
            return nil
        }
    }

    /// Android densityTokensFor(layout,
    /// compactDensityEnabled) by pack key.
    static func tokens(
        forLayoutKey key: String?,
        compactDensityEnabled: Bool = false
    ) -> Tokens? {
        guard let inputs = layoutInputs(
            forLayoutKey: key) else { return nil }
        return tokens(
            profile: inputs.profile,
            navOverride: inputs.navOverride,
            compactDensityEnabled: compactDensityEnabled,
            gapPt: inputs.gapPt,
            spacingUnitPt: inputs.spacingUnitPt)
    }

    // Mirror cycle 1115: Android dcf175cf
    // ResolvedLook.compactCardStackSpacing /
    // sectionCardStackSpacing. Press cards are flush
    // (quiet card, zero gap) even in stacks whose
    // non-Press rhythm is the compact or section
    // density token; every other pack -- including
    // zero-gap rule_rail -- preserves its caller
    // token. Unknown/nil/blank keys return nil,
    // never a guessed spacing. Hosts (gestures list,
    // link-manager picker, marketplace listings on
    // Android) consume these instead of the generic
    // card-stack spacing. UNVERIFIED-ON-APPLE.
    private static func resolvedLayoutKey(
        _ key: String?
    ) -> String? {
        guard let key else { return nil }
        let trimmed = key.trimmingCharacters(
            in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return SemanticLookPrimitivesPolicy
            .canonicalAliases[trimmed] ?? trimmed
    }

    static func compactCardStackSpacingPt(
        forLayoutKey key: String?,
        compactDensityEnabled: Bool = false
    ) -> Double? {
        guard let inputs = layoutInputs(
                forLayoutKey: key),
              let tokens = tokens(
                forLayoutKey: key,
                compactDensityEnabled:
                    compactDensityEnabled)
        else { return nil }
        if resolvedLayoutKey(key) == "press" {
            return cardStackSpacingPt(
                tokens: tokens, gapPt: inputs.gapPt,
                isQuietOrRuleCard: true)
        }
        return tokens.compactSpacingPt
    }

    static func sectionCardStackSpacingPt(
        forLayoutKey key: String?,
        compactDensityEnabled: Bool = false
    ) -> Double? {
        guard let inputs = layoutInputs(
                forLayoutKey: key),
              let tokens = tokens(
                forLayoutKey: key,
                compactDensityEnabled:
                    compactDensityEnabled)
        else { return nil }
        if resolvedLayoutKey(key) == "press" {
            return cardStackSpacingPt(
                tokens: tokens, gapPt: inputs.gapPt,
                isQuietOrRuleCard: true)
        }
        return tokens.sectionSpacingPt
    }

    // Session 2024: Android 94e72894 floors the
    // rule-rail compact bottom tab bar's top content
    // padding at 4 dp. It was the pack microSpacing
    // (2 for rule_rail), leaving the active tab only
    // 2 dp below the DOUBLE_EDITORIAL double rule
    // against a >=3.5 dp separation contract; packs
    // with larger microSpacing are unchanged. iOS
    // rule_rail currently falls through to
    // DefaultTabShellView (dock items already pad
    // 4 pt vertically, no double-rule host yet), so
    // this is the seam that host consumes. The floor
    // is rule-rail-shell-specific on Android, not a
    // generic compact-nav rule: the keyed form
    // returns nil for every other pack rather than
    // guessing their shell padding.
    // UNVERIFIED-ON-APPLE.
    static func ruleRailCompactTabTopPaddingPt(
        microSpacingPt: Double
    ) -> Double {
        let micro = microSpacingPt.isFinite
            ? max(microSpacingPt, 0) : 0
        return max(micro, 4)
    }

    static func ruleRailCompactTabTopPaddingPt(
        forLayoutKey key: String?,
        compactDensityEnabled: Bool = false
    ) -> Double? {
        guard resolvedLayoutKey(key) == "rule_rail",
              let tokens = tokens(
                forLayoutKey: key,
                compactDensityEnabled:
                    compactDensityEnabled)
        else { return nil }
        return ruleRailCompactTabTopPaddingPt(
            microSpacingPt: tokens.microSpacingPt)
    }
}

extension PhototoolsPinnedFooterPolicy {
    /// Drawer-host convenience: footer verdict for a
    /// resolved layout pack, nil for unknown keys.
    static func verdict(
        forLayoutKey key: String?,
        compactDensityEnabled: Bool = false,
        captureMode: CaptureMode
    ) -> Verdict? {
        guard let inputs = DensityTokenPolicy
            .layoutInputs(forLayoutKey: key)
        else { return nil }
        return verdict(
            profile: inputs.profile,
            navOverride: inputs.navOverride,
            compactDensityEnabled: compactDensityEnabled,
            captureMode: captureMode,
            gapPt: inputs.gapPt)
    }
}

// MARK: - Session 2014: material editor compact rows
//
// Android ef414c6e (in 8ac415b3..93baec5f ahead 38):
// MaterialEditorDialog gains safe-area + IME insets
// and adaptive compact rows. iOS has no
// material_editor_dialog host (code search 0; the
// docked material panel is a selector that opens
// Build Studio), so this lands the layout verdict
// the editor host will consume, in iOS parameters
// (touch, single-window, safe areas, Dynamic Type
// effective scale, software keyboard). Header
// stacking reuses the s1947 entity-header rule
// (window/pane < 360 pt or effective scale >= 1.5);
// the Save As / Save action row stacks vertically
// only under ultra-compact or container < 312 pt,
// so at 320 pt the header stacks while the actions
// stay side-by-side equal width. Colour swatches
// use the two-column grid rule (container < 340 pt
// or scale >= 1.5 collapses to one column; unknown
// container width collapses too, verbatim Android
// shouldUseSingleColumnLayout). Alpha-mode and
// UV-slot chip rows wrap (flow, 8/8) instead of a
// fixed row. Content insets never double-count:
// bottom is max(safe-area bottom, keyboard height).
// UNVERIFIED-ON-APPLE.
enum MaterialEditorCompactLayoutPolicy {
    static let ultraCompactWidthBreakpointPt: CGFloat = 360
    static let actionRowStackWidthPt: CGFloat = 312
    static let swatchMinTwoColumnWidthPt: CGFloat = 340
    static let largeFontThreshold: CGFloat = 1.5
    static let headerHorizontalPaddingPt: CGFloat = 12
    static let headerVerticalPaddingPt: CGFloat = 10
    static let headerSpacingPt: CGFloat = 8
    static let closeTargetPt: CGFloat = 48
    static let actionMinHeightPt: CGFloat = 48
    static let swatchSpacingPt: CGFloat = 12
    static let flowRowSpacingPt: CGFloat = 8
    static let textureRowMinHeightPt: CGFloat = 56
    static let textureRowVerticalPaddingPt: CGFloat = 4
    static let textureThumbPt: CGFloat = 44
    static let textureRowHorizontalSpacingPt: CGFloat = 12
    static let textureRowVerticalSpacingPt: CGFloat = 8
    static let textureRowTrailingSpacingPt: CGFloat = 8
    static let contentIdentifier = "material_editor_content"
    static let dialogIdentifier = "material_editor_dialog"

    struct Verdict: Equatable {
        let isUltraCompact: Bool
        let stackHeaderActions: Bool
        let stackActionRowVertically: Bool
        let swatchColumns: Int
        let alphaModeRowWraps: Bool
        let uvSlotRowWraps: Bool
    }

    private static func isNarrow(
        _ widthPt: CGFloat?, below limit: CGFloat
    ) -> Bool {
        widthPt.map {
            $0.isFinite && $0 > 0 && $0 < limit
        } ?? false
    }

    static func verdict(
        windowWidthPt: CGFloat?,
        containerWidthPt: CGFloat?,
        effectiveFontScale: CGFloat?
    ) -> Verdict {
        let largeFont = effectiveFontScale.map {
            $0.isFinite && $0 >= largeFontThreshold
        } ?? false
        let ultra = isNarrow(
            windowWidthPt,
            below: ultraCompactWidthBreakpointPt)
            || largeFont
        // Android grid rule: an unmeasured container
        // sanitises to 0 and collapses to one column,
        // unlike the header garbage rule above.
        let safeContainer = containerWidthPt.flatMap {
            $0.isFinite && $0 > 0 ? $0 : nil
        } ?? 0
        let singleColumn = safeContainer
            < swatchMinTwoColumnWidthPt || largeFont
        return Verdict(
            isUltraCompact: ultra,
            stackHeaderActions: ultra || isNarrow(
                containerWidthPt,
                below: ultraCompactWidthBreakpointPt),
            stackActionRowVertically: ultra || isNarrow(
                containerWidthPt,
                below: actionRowStackWidthPt),
            swatchColumns: singleColumn ? 1 : 2,
            alphaModeRowWraps: true,
            uvSlotRowWraps: true)
    }

    /// Safe-area + keyboard insets, no double count:
    /// the keyboard already covers the home-indicator
    /// area, so bottom is the max, never the sum.
    /// Garbage insets sanitise to 0.
    static func contentInsetsPt(
        safeTopPt: CGFloat?,
        safeBottomPt: CGFloat?,
        keyboardHeightPt: CGFloat?
    ) -> (top: CGFloat, bottom: CGFloat) {
        func clean(_ value: CGFloat?) -> CGFloat {
            value.flatMap {
                $0.isFinite && $0 > 0 ? $0 : nil
            } ?? 0
        }
        return (
            top: clean(safeTopPt),
            bottom: max(
                clean(safeBottomPt),
                clean(keyboardHeightPt)))
    }

    /// Texture-row clear button: only with an asset
    /// assigned and the editor enabled (Android
    /// `assetId != null && enabled`); browse always.
    static func textureClearVisible(
        hasAsset: Bool, enabled: Bool
    ) -> Bool {
        hasAsset && enabled
    }
}

// MARK: - Winamp LED header layout (session 2041)

/// Android 384a2ad3: the Winamp LED readout strip
/// reserves the spectrum-EQ width ahead of the header
/// row (so the title never slides under the visualizer)
/// except at ultra-compact width, where the EQ is not
/// shown and nothing is reserved. The readout's end
/// padding trims to the density micro spacing instead
/// of the symmetric inner padding, and the title /
/// subtitle uppercase in the active UI locale, not the
/// process default. UNVERIFIED-ON-APPLE.
enum WinampLedHeaderLayoutPolicy {
    static func eqWidthPt(compactStrip: Bool) -> Double {
        compactStrip ? 24 : 52
    }

    static func eqEndPaddingPt(
        compactStrip: Bool
    ) -> Double {
        compactStrip ? 4 : 8
    }

    static func innerStartPaddingPt(
        compactStrip: Bool
    ) -> Double {
        compactStrip ? 6 : 8
    }

    /// Width the header row must keep clear at its
    /// leading edge for the EQ visualizer: EQ width
    /// plus its end padding, or zero ultra-compact.
    static func leadingEqReservedWidthPt(
        compactStrip: Bool,
        isUltraCompactWidth: Bool
    ) -> Double {
        isUltraCompactWidth
            ? 0
            : eqWidthPt(compactStrip: compactStrip)
                + eqEndPaddingPt(
                    compactStrip: compactStrip)
    }

    /// Readout end padding: the density micro spacing,
    /// garbage sanitised to zero.
    static func readoutEndPaddingPt(
        microSpacingPt: Double
    ) -> Double {
        microSpacingPt.isFinite
            ? max(microSpacingPt, 0) : 0
    }

    static func titleText(
        _ title: String, locale: Locale
    ) -> String {
        title.uppercased(with: locale)
    }

    /// Trimmed subtitle, or the fallback status when
    /// blank, uppercased in the active locale.
    static func subtitleText(
        _ subtitle: String,
        fallbackStatus: String,
        locale: Locale
    ) -> String {
        let trimmed = subtitle.trimmingCharacters(
            in: .whitespacesAndNewlines)
        return (trimmed.isEmpty ? fallbackStatus : trimmed)
            .uppercased(with: locale)
    }
}

/// Session 2055: Android a51712c8 (queued phone
/// sheets; Android head 5b892cde is a robolectric
/// qualifier fix with no iOS contract) -- five
/// phone sheets unified onto the shared compact
/// chrome with wrapping controls. Android facts:
/// bulk-content permissions, proxy settings and
/// quick-prefs edit opt into
/// compactHeightScrollAdaptive; quick-prefs
/// reserves a 124 pt compact body header and the
/// texture console 320 pt at font scale >= 1.5,
/// else 160 pt. Bulk content forwards subtitle
/// identifier bulk_content_header_subtitle and
/// close identifier bulk_content_close; proxy
/// forwards proxy_settings_close_button. The
/// shared sheet forwards the subtitle identifier
/// to BOTH header arms (inline and below-title)
/// and enables its close button when the sheet
/// can dismiss OR a dismiss-blocked handler is
/// present, so a blocked close stays tappable
/// and can explain itself. The close button now
/// carries ONE identifier (explicit, else
/// tool_panel_close), replacing the old double
/// tag. Wrapping control rows (bulk content,
/// texture console, world-gestures mode bar) use
/// the flow row with compact spacing on both
/// axes and no weight spacer pushing the last
/// control to the trailing edge. iOS translation:
/// pure policy; identifiers are accessibility
/// identifiers, the 44 pt close target and
/// VoiceOver order are untouched, and a disabled
/// close is never conveyed by dimming alone.
enum PhoneSheetCompactChromePolicy {
    /// Android a51712c8 surfaces, in commit order.
    enum Surface: Equatable, CaseIterable {
        case bulkContentPermissions
        case proxySettings
        case quickPrefsEdit
        case textureConsole
        case worldGestures
    }

    /// Per-surface compact-chrome inputs. A nil
    /// adaptive flag means a51712c8 did not set it
    /// on that surface (its prior value stands);
    /// nil reserve/identifiers mean none forwarded.
    struct Spec: Equatable {
        let compactHeightScrollAdaptive: Bool?
        let compactBodyHeaderReservePt: Double?
        let subtitleIdentifier: String?
        let closeIdentifier: String?
    }

    static func spec(
        for surface: Surface,
        fontScale: Double
    ) -> Spec {
        switch surface {
        case .bulkContentPermissions:
            return Spec(
                compactHeightScrollAdaptive: true,
                compactBodyHeaderReservePt: nil,
                subtitleIdentifier:
                    "bulk_content_header_subtitle",
                closeIdentifier: "bulk_content_close"
            )
        case .proxySettings:
            return Spec(
                compactHeightScrollAdaptive: true,
                compactBodyHeaderReservePt: nil,
                subtitleIdentifier: nil,
                closeIdentifier:
                    "proxy_settings_close_button"
            )
        case .quickPrefsEdit:
            return Spec(
                compactHeightScrollAdaptive: true,
                compactBodyHeaderReservePt: 124,
                subtitleIdentifier: nil,
                closeIdentifier: nil
            )
        case .textureConsole:
            return Spec(
                compactHeightScrollAdaptive: nil,
                compactBodyHeaderReservePt:
                    textureConsoleHeaderReservePt(
                        fontScale: fontScale
                    ),
                subtitleIdentifier: nil,
                closeIdentifier: nil
            )
        case .worldGestures:
            return Spec(
                compactHeightScrollAdaptive: nil,
                compactBodyHeaderReservePt: nil,
                subtitleIdentifier: nil,
                closeIdentifier: nil
            )
        }
    }

    /// Android texture console: 320 pt reserve at
    /// font scale >= 1.5, else 160 pt. A
    /// non-finite scale compares false, so it
    /// takes the 160 pt arm, as on Android.
    static func textureConsoleHeaderReservePt(
        fontScale: Double
    ) -> Double {
        fontScale >= 1.5 ? 320 : 160
    }

    /// Android ThemedBottomSheet: the header close
    /// is enabled when dismissal is allowed or a
    /// dismiss-blocked handler exists to explain
    /// the refusal; only a sheet that can neither
    /// dismiss nor explain disables it.
    static func closeEnabled(
        canDismiss: Bool,
        hasDismissBlockedHandler: Bool
    ) -> Bool {
        canDismiss || hasDismissBlockedHandler
    }

    /// Android ToolPanelCloseButton after
    /// a51712c8: exactly one identifier, the
    /// explicit one when given, else the shared
    /// default. The pre-change double tag (default
    /// plus explicit) is gone.
    static func resolvedCloseIdentifier(
        _ explicit: String?
    ) -> String {
        explicit ?? "tool_panel_close"
    }

    /// The subtitle identifier reaches both header
    /// arms unchanged, so whichever arm renders,
    /// the subtitle keeps its identity.
    struct SubtitleIdentifiers: Equatable {
        let inline: String?
        let belowTitle: String?
    }

    static func subtitleIdentifiers(
        explicit: String?
    ) -> SubtitleIdentifiers {
        SubtitleIdentifiers(
            inline: explicit,
            belowTitle: explicit
        )
    }

    /// Wrapping control row replacing the fixed
    /// row: compact spacing on both axes, items
    /// centred vertically, and no weight spacer
    /// (the world-gestures mode bar drops its
    /// Spacer(weight) so the quick-strip toggle
    /// wraps with the mode chips instead of being
    /// pinned trailing).
    struct FlowActionRow: Equatable {
        let horizontalSpacingPt: Double
        let verticalSpacingPt: Double
        let wraps: Bool
        let hasWeightSpacer: Bool
        let centresItemsVertically: Bool
    }

    static func flowActionRow(
        compactSpacingPt: Double
    ) -> FlowActionRow {
        let spacing = compactSpacingPt.isFinite
            ? max(compactSpacingPt, 0) : 0
        return FlowActionRow(
            horizontalSpacingPt: spacing,
            verticalSpacingPt: spacing,
            wraps: true,
            hasWeightSpacer: false,
            centresItemsVertically: true
        )
    }
}
