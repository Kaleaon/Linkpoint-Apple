# Session 1617 — remaining blank-line lint sweep

CI at audit: f7c4753e (mirror c800) all three workflows
pending; 71cb2cc8 Swift Lint/Appetize cancelled, Lint queued;
750e4b5a/1da8d1a7 Lint failure (guardrails outfit-copy
1877 > 1874, queued wiring), rest cancelled/queued. Last
completed Swift Lint is f8148eea: 719 errors (wrapArguments
527, indent 120, consecutiveBlankLines 18,
blankLinesBetweenScopes 17, spaceAroundOperators 12,
sortImports 8, extensionAttributes 7, braces 5,
redundantNilInit 2, redundantPattern/blankLinesAroundMark/
blankLinesAtEndOfScope 1 each). Sessions 1613-1616 cleared
the indent/space/sort/extension/mark shares and part of the
blank-line rules.

This session clears the rest of the two blank-line rules,
re-verified line-by-line at head f7c4753e (the three
blankLinesBetweenScopes sites s1614 already fixed —
SessionLifecycleStore, MessagesView,
NavigationCoordinatorTests — now carry their blank line;
the remaining sites do not):

- blankLinesBetweenScopes x14: blank line inserted after the
  closing brace in RlvaSharedFolderPolicy, OutfitActionPolicy,
  WorldBottomEndCluster, MapRadarLogoAccessibility x2,
  RlvaRunSitLockPolicy, SessionBridge, and
  PictureInPictureWorldToolsPolicyTests x7 (between test
  functions).
- consecutiveBlankLines x8: duplicate blank line removed in
  OutfitActionPolicy, CinematicLookPolicy,
  OutfitLookbookStoreTests, and at EOF in Outfits,
  ParcelInfoModel, CalendarEventComposerView x2,
  LocalizedStringsTests (the anchor s1614 skipped as
  shifted; verified at this head).

Blank-only diff asserted per file (non-blank lines identical
in order, no multiline strings in any touched file),
swift_balance ([], 0) x13 via vectors.py import, no trailing
whitespace. iOS/macOS shell formatting; nothing to mirror.

Expected Swift Lint after s1613-s1617: 719 - 24 (s1613
indent) - 17 (s1614) - 12 (s1615) - 20 (s1616) - 22 (this)
= ~624, dominated by wrapArguments 527 and remaining
indent ~96; braces NotificationPresentationCoordinator:734
(ternary closure) still queued — not guessed without
SwiftFormat. Guardrails still 1877 > 1874 until the outfit
copy flow is wired (do not raise the ceiling).

UNVERIFIED-ON-APPLE (no Xcode here; disk 54 GB below the
55 GB floor, no downloads, in-memory only).
