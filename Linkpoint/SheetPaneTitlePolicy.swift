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
