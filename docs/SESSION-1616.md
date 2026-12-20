# Session 1616 — deterministic lint sweep (20 errors, 10 files)

CI audit: 750e4b5a / 1da8d1a7 Appetize + Swift Lint pending or
queued, Lint workflows FAILURE (the c796 LibraryOutfitCopyPolicy
guardrails blocker recorded in SESSION-1615: unwired symbols
1877 > 1874 ceiling, wiring means building the AIS copy
execution — still queued, ceiling not raised). f8148eea Swift
Lint finished FAILURE with 719 errors: wrapArguments 527,
indent 120, consecutiveBlankLines 18, blankLinesBetweenScopes
17, spaceAroundOperators 12, sortImports 8, extensionAttributes
7, braces 5, redundantNilInit 2, redundantPattern 1,
blankLinesAroundMark 1, blankLinesAtEndOfScope 1. Sessions
1613-1615 already cleared 24 indent + 17 deterministic + 12
spaceAroundOperators of those, so ~666 remain expected.

This session clears four more deterministic rules:

- sortImports x8 (4 files): unconditional imports move ahead of
  the conditional-import blocks, matching the passing pattern
  elsewhere in the repo (Foundation, XCTest, then the
  `#if canImport(LinkpointCore)` block; ParcelAudioPlayerController
  likewise Foundation/Observation before AVFoundation/MediaPlayer).
  Same lines, reordered only.
- extensionAttributes x7 (2 files): every member of the
  ChatTranscriptView, MentionCompletion and
  ChatAnnouncementCoalescer extensions already carried
  `@MainActor`, so the attribute hoists to the extension
  declaration and the member copies go. Isolation unchanged.
- braces x4 (3 files): opening braces on their own line join
  the declaration/condition line. The fifth braces error
  (NotificationPresentationCoordinator ternary closure) is
  left queued — its SwiftFormat form interacts with wrapping
  and is not guessed here.
- blankLinesAroundMark x1: the MARK subtitle comment merges
  into the MARK line so the existing blank line after it
  satisfies the rule without orphaning the note.

Anchors verified unchanged at head; swift_balance ([], 0)
asserted per file via vectors.py. wrapArguments (527) and the
remaining indent (120) stay queued behind a SwiftFormat-capable
host or uniform-shift anchors.

UNVERIFIED-ON-APPLE: no Xcode/SwiftFormat on this Linux VM; the
Swift Lint workflow on the next completed run is the proof.
