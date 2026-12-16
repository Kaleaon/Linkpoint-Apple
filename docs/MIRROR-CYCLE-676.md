# Mirror cycle 676 (iOS): Find Original sheet wiring

Origin: Apple b836bf0a..269d3045 is a 55-commit Stitch burst
already landed on iOS itself (PRs #218-#257: accessibility
remap, directory/inspector verbs, shape preview/poser, spatial
audio, macOS Filament PBR, Buy L$ recovery, SLurl onboarding,
automation engine, locale catalog, cancellable login, radar /
Area Search, Build Studio PBR client, plus the s1397
SwiftFormat fix f5ca8646) -- Apple-internal, nothing to mirror
into iOS. Android 797e8664..59167024 is settings/chat l10n
(PRs #1183/#1187), not a chat-parser contract. So this leg
advances the queued G-675-1 parity item: Find Original sheet
wiring (Android PR #1086, pure policy landed cycle 675).

Landed:

- `InventoryView` action sheet gains a "Find Original" row
  (`inventory_sheet_find_original`, 44pt, link icon) shown
  only when `InventoryFindOriginalPolicy.canFindOriginal`
  (AT_LINK / AT_LINK_FOLDER, Current Outfit/Trash/Library
  included).
- Tapping it resolves against the live snapshot and consumes
  the new pure `presentation(for:linkName:)` mapping:
  navigate adopts the resolved navigation path with view mode,
  filter tab, search query and asset-type chips cleared so the
  target row is visible, then highlights (accent row tint)
  and scrolls to it via ScrollViewReader; still-loading,
  broken-link and Library-original outcomes surface as the
  readable error banner instead of a silent no-op or a jump
  into the personal tree for a Library target.
- Manual folder navigation clears the highlight.
- Reachability allowlist entry for the policy removed (now
  reachable from InventoryView), max_deferred_files decremented.
- 1 new XCTest covering all four presentation outcomes.

Still queued: Outfits/worn reveal button
(`resolveRevealTargetById` consumer), bridge Library
root/owner fields + Library tab, Places unified travel
(#1047) behind a Places drawer, Xcode/on-device proof.

Verification: swift_balance via vectors.py import on all
touched Swift files, exact-anchor replacement asserts,
allowlist JSON/diff check, no trailing whitespace.
UNVERIFIED-ON-APPLE -- CI/Appetize on this commit owed
(269d3045 runs were queued/pending at leg start).
