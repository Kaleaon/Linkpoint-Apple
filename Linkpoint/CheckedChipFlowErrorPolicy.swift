// Linkpoint for iOS — checked-chip, radar flow header, and
// script-textbox byte-error semantics (mirror cycle 600).
//
// Translation of Android eddd26e63f157a4f02712bd42535b6a83c792b6e
// ("fix(ci): clear Publish #582 verify failures", unshipped:
// v2.0.0.575 predates it, v2.0.0.576/.582/.583 are 404) into iOS
// parameters: SwiftUI single-window touch UI, safe areas, Dynamic
// Type, VoiceOver selected trait, 44pt HIG touch floor. The three
// production fixes in that commit were: (1) the area-search beacon
// chip gained checked=isBeaconActive, (2) the radar census header
// stopped squeezing census + chips into one row with a horizontal
// scroll strip and became a stacked column with a wrapping flow
// row (6/4 spacing), (3) the llTextBox field gained an inline
// errorMessage when the reply exceeds the UTF-8 byte limit. The
// rest was stale-test updates and removal of an unused badge
// string (no such key exists in the iOS catalog).
//
// iOS gaps this closes: no toggle-chip checked/selected contract
// existed, RadarScreenModel carries no header-layout decision, and
// ScriptDialogView disabled Submit only when empty, surfacing an
// overlong reply only as a post-submit refusal with no byte count.
//
// Defects in the Android original NOT copied:
// - The over-limit message is a hardcoded English literal rendered
//   twice (errorMessage + supporting text), so it is unlocalised
//   and announced twice. Here it is a localisation key rendered
//   once, with the byte counter as the only supporting text.
// - Beacon checked conflates visual "active" with checked state
//   while the label also flips Beacon/Clear beacon. Here kind is
//   explicit: only toggle chips carry checked state, action chips
//   never do, and the selected trait is separate from styling.
// - The radar header stacks unconditionally, wasting regular-width
//   (iPad / split view) space. Here stacking is decided from the
//   safe-area-adjusted width and Dynamic Type scale; chips wrap in
//   a flow row in both arrangements and never scroll horizontally.

import Foundation

/// Whether a chip is a momentary action or a stateful toggle.
/// Only toggles may carry checked/selected semantics.
enum ChipKind: Equatable, Sendable {
    case action
    case toggle
}

/// Resolved accessibility semantics for one chip.
struct ChipSemantics: Equatable, Sendable {
    let kind: ChipKind
    /// Meaningful only for toggles; always false for actions.
    let isChecked: Bool
    /// VoiceOver `.isSelected` trait applies (toggle + checked).
    var showsSelectedTrait: Bool { kind == .toggle && isChecked }
    /// Visual active styling is independent of checked state.
    let isVisuallyActive: Bool
}

enum CheckedChipFlowErrorPolicy {
    /// iOS HIG touch-target floor, not Android's 48dp.
    static let minTouchTarget: Double = 44
    /// Radar flow-row spacing, translated from Android 6dp/4dp.
    static let flowHorizontalSpacing: Double = 6
    static let flowVerticalSpacing: Double = 4
    /// Census-to-chips stack spacing, from Android 4dp.
    static let headerStackSpacing: Double = 4
    /// Below this safe-area-adjusted width the census stacks above
    /// the chips; at/above it (regular width) they may share a row.
    static let inlineHeaderMinWidth: Double = 560
    /// Dynamic Type scale above which the header always stacks.
    static let stackTextScaleThreshold: Double = 1.3
    /// Localisation key for the over-limit message; the caller
    /// formats it with `maxBytes`. Never a hardcoded literal.
    static let overLimitMessageKey = "script_dialog_textbox_over_limit"

    /// Resolve chip semantics. A checked value passed for an
    /// action chip is dropped, never surfaced to VoiceOver.
    static func chipSemantics(
        kind: ChipKind,
        checked: Bool,
        visuallyActive: Bool
    ) -> ChipSemantics {
        ChipSemantics(
            kind: kind,
            isChecked: kind == .toggle && checked,
            isVisuallyActive: visuallyActive
        )
    }

    /// Beacon chip: a toggle whose checked state is exactly
    /// "a beacon is active on this item" (Android
    /// `activeBeacon?.localId == item.localId`).
    static func beaconChip(isBeaconActive: Bool) -> ChipSemantics {
        chipSemantics(
            kind: .toggle,
            checked: isBeaconActive,
            visuallyActive: isBeaconActive
        )
    }

    enum RadarHeaderLayout: Equatable, Sendable {
        /// Census above chips (compact width / large text).
        case stacked
        /// Census and chips share a row (regular width).
        case inline
    }

    struct RadarHeaderPlan: Equatable, Sendable {
        let layout: RadarHeaderLayout
        /// Chips render at all (avatar mode only; object mode
        /// shows the census alone, as on Android).
        let showsChips: Bool
        /// Chips always wrap in a flow row; a horizontal scroll
        /// strip is never used (the Android defect removed).
        let chipsWrapInFlowRow: Bool
        let horizontalSpacing: Double
        let verticalSpacing: Double
        let minTouchTarget: Double
    }

    /// Decide the radar census header layout.
    ///
    /// - Parameters:
    ///   - availableWidth: safe-area-adjusted width in points.
    ///     Non-positive/non-finite (unmeasured) stacks, fail-safe.
    ///   - textScale: Dynamic Type scale; non-finite treated as
    ///     1.0, values below 1.0 clamped.
    ///   - isObjectMode: object radar shows no alert/select chips.
    static func radarHeaderPlan(
        availableWidth: Double,
        textScale: Double,
        isObjectMode: Bool
    ) -> RadarHeaderPlan {
        let scale = textScale.isFinite ? max(textScale, 1.0) : 1.0
        let stacked = !availableWidth.isFinite
            || availableWidth < inlineHeaderMinWidth
            || scale > stackTextScaleThreshold
        return RadarHeaderPlan(
            layout: stacked ? .stacked : .inline,
            showsChips: !isObjectMode,
            chipsWrapInFlowRow: true,
            horizontalSpacing: flowHorizontalSpacing,
            verticalSpacing: flowVerticalSpacing,
            minTouchTarget: minTouchTarget
        )
    }

    /// Live llTextBox byte state against the wire budget
    /// (254 UTF-8 bytes; see ScriptDialog.maxReplyBytes).
    struct TextBoxByteState: Equatable, Sendable {
        let byteCount: Int
        let maxBytes: Int
        var isOverLimit: Bool { byteCount > maxBytes }
        /// Empty is not an answer; over-limit cannot be sent.
        var canSubmit: Bool { byteCount >= 1 && !isOverLimit }
        /// Inline error key, present exactly when over limit.
        /// Rendered once by the field; the byte counter is the
        /// supporting text, so nothing is announced twice.
        var errorMessageKey: String? {
            isOverLimit ? CheckedChipFlowErrorPolicy.overLimitMessageKey : nil
        }

        /// Supporting byte counter, e.g. "12 / 254".
        var counterText: String { "\(byteCount) / \(maxBytes)" }
    }

    static func textBoxByteState(
        text: String,
        maxBytes: Int = 254
    ) -> TextBoxByteState {
        TextBoxByteState(
            byteCount: text.utf8.count,
            maxBytes: max(1, maxBytes)
        )
    }
}
