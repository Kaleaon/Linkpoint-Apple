# Safe list row — iOS mirror of Android e2584fd5 sub-chunk C (#55)

Mirror cycle 428, iOS leg, STAGED behind the s896 execution-risk
flag. Target read exactly from the pinned commit JSON staged in
cycle 426 (`staged-cycle426/android-e2584fd5-commit.json`, PAT
gh.py GET, GH_LIMIT=1000000, STATUS 200); the SafeListItem
definition was read at the same commit via gh.py contents GET
(STATUS 200) and pinned as `android-SafeListItem.kt.txt`.
Sub-chunks A (background session) and B (renderer crash-safety)
were cycles 426/427. Apple proof pending — no Xcode,
UNVERIFIED-ON-APPLE.

## What Android C did

26 remaining raw Material3 `ListItem` rows migrated to the
pre-existing `SafeListItem` (#46): InfoScreens.kt 22 (inventory
destinations, folder/item rows, inventory action bottom sheet),
OutfitsAppearanceScreen.kt 2 (wear/rez folder rows, attachment
point picker), Root.kt 1 (Switch Alt Account — its explicit
transparent `ListItemDefaults.colors` argument dropped, since
SafeListItem defaults to transparent), WorldAoDrawer.kt 1 (AO
item rows). Imports swapped to
`app.linkpoint.viewer.ui.components.SafeListItem` where the raw
import existed. Commit message: SafeListItem's clamped slot
budgets avoid the negative-width Constraints crash.

The test ban broadened: `SafeListItemLayoutTest`'s
`noMaterial3ListItemInAppUsesRowInsideTrailingContent` (only
flagged raw rows whose trailing content contained a `Row`)
became `noRawMaterial3ListItemAnywhereInUi` — every UI `.kt`
file is scanned, any `(?<![A-Za-z0-9_])ListItem\s*\(` match or
`import androidx.compose.material3.ListItem` is a violation,
reported `name:line` / `name:import`.

## SafeListItem contract (pinned source)

Defaults: horizontal padding 16dp, vertical 10dp, item spacing
12dp, min height 56dp; container transparent, content onSurface,
headline bodyLarge, supporting bodyMedium onSurfaceVariant,
2dp headline/supporting gap, optional bottomContent below the
row (full width, for scrollable action rows).

Measure policy, sequential clamped budgeting:
available = max(0, maxWidth − 2·hPad); leading measured against
available; trailing against max(0, available − leadingOccupied);
content against max(0, available − leadingOccupied −
trailingOccupied); occupied = measured + spacing, 0 if absent.
Unbounded width: budgets unbounded, row width = intrinsic
(2·hPad + occupied + content), floored at minWidth. Bounded:
row width = maxWidth. Height = max(minHeight, tallest + 2·vPad)
coerced into [minRowHeight, max(minRowHeight, maxRowHeight)].
Placement: leading at hPad, content after leadingOccupied,
trailing right-aligned at max(0, layoutWidth − hPad −
trailingWidth); slots vertically centred, y clamped ≥ 0.

## iOS translation

SwiftUI has no Material3 measure policy and no negative-width
crash class — rows compress/truncate instead of throwing. What
travels is the deterministic budget contract, as the pure
`SafeListRowPolicy` (defaults read as points: 16/10/12/56;
56pt also clears the 44pt touch floor): the same sequential
clamping, height coercion, placement, and centred-y, so at
narrow widths (split view, large Dynamic Type, wide trailing
controls) headline/supporting text gets a non-negative budget
by construction rather than by SwiftUI compression order.
Deltas, labelled: minWidth above maxWidth floors the row width
instead of trapping (impossible under Compose Constraints);
negative slot intrinsics clamp to 0 (non-negative by
construction on Android).

Source-scan ban analogue: `rawListItemViolations` keeps
Android's exact regex and `name:line` / `name:import`
reporting over app-target Swift sources. Audit at staging:
zero `ListItem` tokens in `linkpoint-apple/Linkpoint` today —
the ban passes now and guards against a ported Compose-shaped
row being introduced instead of SafeListRow. Landing scope
excludes the policy file and tests, whose literals/fixtures
name the banned token.

## Gaps

- G-428-1: no SafeListRow SwiftUI view yet — policy only, per
  staged pattern. Landing wires a view (leading/headline/
  supporting/trailing/bottom slots, Dynamic Type text styles)
  on top of the policy and migrates the iOS analogues of the
  Android surfaces (InventoryView, AppearanceViews) where rows
  carry both leading and trailing slots; the shell has 175
  HStack sites in 34 files, most are not list rows — migration
  is per-surface judgement at landing, not a sweep.
- G-428-2: scan-ban landing wiring (test target reading app
  sources from disk, à la Android's resolveAppFile) needs the
  Xcode project layout confirmed at landing.
- G-428-3: bottomContent (scrollable action row) has no policy
  surface — it sits below the measured row on Android too;
  view-level only.

Verification: `SafeListRowVectors.py` 70/70 PASS (python
reimplementation); `swift_balance` via fixed vectors.py import
([], 0) on both Swift files. No Xcode compile, no on-device
proof.
