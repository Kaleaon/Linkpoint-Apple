// Linkpoint for iOS — safe list row (mirror cycle 428, STAGED,
// sub-chunk C).
//
// Swift translation of Android e2584fd5bd8072965afb53e2838e0ac2734b96fa
// sub-chunk C only (#55), read exactly from the pinned commit JSON
// staged in cycle 426 (PAT gh.py GET, GH_LIMIT=1000000, STATUS 200,
// 18 files; C = InfoScreens.kt 22/22, OutfitsAppearanceScreen.kt
// 2 call sites + import, Root.kt 1 call site + import (the raw
// row's explicit transparent-colors argument dropped — SafeListItem
// defaults to transparent), WorldAoDrawer.kt 1 call site + import,
// SafeListItemLayoutTest.kt scan ban broadened). 26 raw Material3
// rows migrated in total. Sub-chunks A/B were cycles 426/427.
// The SafeListItem definition itself (pre-existing, #46) was read
// at the same commit via gh.py contents GET (STATUS 200) and is
// pinned beside this file as android-SafeListItem.kt.txt.
// Landing BLOCKED on s896 flag — staged only, not landed to
// Kaleaon/Linkpoint-Apple. No Xcode here — Apple proof pending,
// UNVERIFIED-ON-APPLE.
//
// iOS parameters (translation, never Android/macOS copy):
// Swift/SwiftUI, Filament on Metal, base iosArm64 /
// iosSimulatorArm64 XCFramework; touch, single-window, safe areas
// owned by shell. Honest delta: SwiftUI has no Material3
// ListItemMeasurePolicy and no negative-width Constraints crash
// class — a SwiftUI row truncates/compresses instead of throwing.
// What travels is the layout contract: every slot's remaining
// width budget is clamped to >= 0 in leading -> trailing ->
// content order, so headline/supporting text always receives a
// non-negative, deterministic budget at narrow widths (split view,
// large Dynamic Type, wide trailing controls) instead of whatever
// SwiftUI's compression order happens to leave it. Defaults are
// Android's dp values read as points (16/10/12/56); 56 pt min
// height also clears the 44 pt touch-target floor. Pure value
// types only; no SwiftUI/UIKit imports — the SafeListRow view
// wiring is a landing-time piece (see SAFE-LIST-ROW-IOS.md).

import Foundation

/// Mirror of Android `SafeListItemMeasurePolicy` slot budgeting.
enum SafeListRowPolicy {
    static let defaultHorizontalPadding: Double = 16
    static let defaultVerticalPadding: Double = 10
    static let defaultItemSpacing: Double = 12
    static let defaultMinHeight: Double = 56

    struct Budget: Equatable {
        /// Width inside horizontal padding; nil = unbounded.
        var availableWidth: Double?
        /// Measured leading width (capped at available); nil = no slot.
        var leadingWidth: Double?
        /// Measured trailing width (capped at its budget); nil = no slot.
        var trailingWidth: Double?
        /// Budget handed to headline/supporting content; nil = unbounded.
        var contentMaxWidth: Double?
        /// Final row width.
        var layoutWidth: Double
    }

    /// Sequential clamped budgeting, exactly Android's order:
    /// available = max(0, maxWidth - 2*hPad); leading measured
    /// against available; trailing against
    /// max(0, available - leadingOccupied); content against
    /// max(0, available - leadingOccupied - trailingOccupied),
    /// where occupied = measured width + spacing (0 if slot
    /// absent). Unbounded maxWidth (nil) leaves every budget
    /// unbounded and the row takes its intrinsic width, floored
    /// at minWidth. Bounded rows take maxWidth (Android coerces
    /// into [minWidth, maxWidth]; a minWidth above maxWidth is
    /// impossible under Compose Constraints, so Swift floors the
    /// result at minWidth instead of trapping).
    /// Negative paddings/spacing/intrinsics clamp to 0, mirroring
    /// Android's coerceAtLeast(0) on the padding values; slot
    /// widths are non-negative by construction there.
    static func budget(
        maxWidth: Double?,
        minWidth: Double = 0,
        leadingIntrinsic: Double? = nil,
        trailingIntrinsic: Double? = nil,
        contentIntrinsic: Double = 0,
        horizontalPadding: Double = defaultHorizontalPadding,
        itemSpacing: Double = defaultItemSpacing
    ) -> Budget {
        let hPad = max(0, horizontalPadding)
        let spacing = max(0, itemSpacing)
        let floorWidth = max(0, minWidth)
        let content = max(0, contentIntrinsic)

        guard let maxWidth else {
            let leading = leadingIntrinsic.map { max(0, $0) }
            let trailing = trailingIntrinsic.map { max(0, $0) }
            let leadingOccupied = leading.map { $0 + spacing } ?? 0
            let trailingOccupied = trailing.map { $0 + spacing } ?? 0
            let intrinsic = hPad * 2 + leadingOccupied + content + trailingOccupied
            return Budget(
                availableWidth: nil,
                leadingWidth: leading,
                trailingWidth: trailing,
                contentMaxWidth: nil,
                layoutWidth: max(intrinsic, floorWidth)
            )
        }

        let available = max(0, maxWidth - hPad * 2)
        let leading = leadingIntrinsic.map { min(max(0, $0), available) }
        let leadingOccupied = leading.map { $0 + spacing } ?? 0
        let trailingBudget = max(0, available - leadingOccupied)
        let trailing = trailingIntrinsic.map { min(max(0, $0), trailingBudget) }
        let trailingOccupied = trailing.map { $0 + spacing } ?? 0
        let contentMax = max(0, available - leadingOccupied - trailingOccupied)
        return Budget(
            availableWidth: available,
            leadingWidth: leading,
            trailingWidth: trailing,
            contentMaxWidth: contentMax,
            layoutWidth: max(maxWidth, floorWidth)
        )
    }

    /// Row height: max(minHeight, tallest slot + 2*vPad), coerced
    /// into [minRowHeight, max(minRowHeight, maxRowHeight)] —
    /// Android's desiredHeight.coerceIn(minHeight,
    /// maxHeight.coerceAtLeast(minHeight)). Pass
    /// maxRowHeight = .infinity for an unbounded height.
    static func layoutHeight(
        tallestSlotHeight: Double,
        minRowHeight: Double = 0,
        maxRowHeight: Double = .infinity,
        verticalPadding: Double = defaultVerticalPadding,
        minHeight: Double = defaultMinHeight
    ) -> Double {
        let vPad = max(0, verticalPadding)
        let desired = max(max(0, minHeight), max(0, tallestSlotHeight) + vPad * 2)
        let lo = max(0, minRowHeight)
        let hi = max(maxRowHeight, lo)
        return min(max(desired, lo), hi)
    }

    struct Placement: Equatable {
        var leadingX: Double?
        var contentX: Double
        var trailingX: Double?
    }

    /// Slot x-origins: leading at hPad, content after
    /// leadingOccupied, trailing right-aligned at
    /// max(0, layoutWidth - hPad - trailingWidth) — Android
    /// places trailing from the right edge even when the budget
    /// clamped it, so it never overlaps past the row's end.
    static func placement(
        budget: Budget,
        horizontalPadding: Double = defaultHorizontalPadding,
        itemSpacing: Double = defaultItemSpacing
    ) -> Placement {
        let hPad = max(0, horizontalPadding)
        let spacing = max(0, itemSpacing)
        let leadingOccupied = budget.leadingWidth.map { $0 + spacing } ?? 0
        return Placement(
            leadingX: budget.leadingWidth == nil ? nil : hPad,
            contentX: hPad + leadingOccupied,
            trailingX: budget.trailingWidth.map {
                max(0, budget.layoutWidth - hPad - $0)
            }
        )
    }

    /// Vertically centred slot y, clamped at 0 — Android's
    /// ((layoutHeight - height) / 2).coerceAtLeast(0).
    static func centredY(layoutHeight: Double, slotHeight: Double) -> Double {
        max(0, (layoutHeight - max(0, slotHeight)) / 2)
    }

    // MARK: - Source-scan ban (analogue of Android

    // SafeListItemLayoutTest.noRawMaterial3ListItemAnywhereInUi)

    /// Android #46/#55: the scan walks every UI source file and
    /// fails on any raw row construction matching
    /// `(?<![A-Za-z0-9_])ListItem\s*\(` (so SafeListItem itself
    /// never matches) or the banned Material3 import, reporting
    /// "name:line" / "name:import". The iOS analogue keeps the
    /// same token ban over the app target's Swift sources: there
    /// is no raw ListItem in the iOS shell today (verified by
    /// grep at staging time — zero hits), and this keeps a
    /// ported/Compose-shaped row from being introduced instead
    /// of SafeListRow. Scan scope at landing: app-target sources
    /// only, excluding this policy file and the tests (their
    /// pattern literals and fixtures name the banned token).
    static func rawListItemViolations(
        sources: [(name: String, content: String)]
    ) -> [String] {
        let regex: NSRegularExpression
        do {
            regex = try NSRegularExpression(pattern: "(?<![A-Za-z0-9_])ListItem\\s*\\(")
        } catch {
            preconditionFailure("Invalid regex pattern: \(error)")
        }
        var violations: [String] = []
        for source in sources {
            let ns = source.content as NSString
            let matches = regex.matches(
                in: source.content,
                range: NSRange(location: 0, length: ns.length)
            )
            for match in matches {
                let prefix = ns.substring(to: match.range.location)
                let line = prefix.filter { $0 == "\n" }.count + 1
                violations.append("\(source.name):\(line)")
            }
            if source.content.contains("import androidx.compose.material3.ListItem") {
                violations.append("\(source.name):import")
            }
        }
        return violations
    }
}
