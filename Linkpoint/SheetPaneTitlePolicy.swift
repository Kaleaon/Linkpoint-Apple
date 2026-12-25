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
