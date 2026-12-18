# Session 1497 — native-crash fingerprint trace head

Mirror of Android `44541f07` ("native crash fingerprint
seeds on tombstone head"), the one new Android commit
since `30f6f459`.

## CI watch (e92e3c01, session 1496 head)

All three workflows completed failure: Lint workflows
and shell scripts 50252714754, Swift Lint & Format
50252714833, Appetize package 50252714794. That is the
standing SwiftFormat / XCFramework / guardrails pattern
recorded for every recent head, not a session-1496
regression.

## Audit

Android `BugReportSanitizer.fingerprint` seeded
frame-less traces on title alone, so every native SIG11
on every device shared one fingerprint — identical to
the synthetic seed report, which made real crashes
comment on the synthetic-seeded issue instead of filing
fresh. The fix folds a normalized trace head into the
seed when there are no JVM `at …` frames: signal +
fault-address class, top native backtrace frames
(library basename + symbol, addresses/offsets stripped,
libc trampoline skipped), abort/cause line, or library
lines from binary-tombstone string extraction. JVM-frame
fingerprints are unchanged.

iOS had the same collision in its own terms:
`AutoBugReporter.fingerprint` filtered for `at ` frames
(which Swift details never carry, D73.4) and fell back
to kind + exception class + title, so every distinct
NSException/signal crash with the same title collapsed
into one in-memory dedup entry and later captures were
swallowed as repeats of the first.

## Change

`Linkpoint/AutoBugReporter.swift`:

- Frame-less seed is now `native:<head>` when
  `nativeTraceHead(detail:)` finds a head, title
  otherwise — the Android seed shape exactly, so the
  existing title-seed vector
  (`b7364ed65e4af485fe1fe28e` for a trace-less detail)
  is unchanged.
- `nativeTraceHead` mirrors Android: first `SIG…`
  signal, fault-address class (`null` / `low` / `ptr` /
  `unknown`, never the pointer), top five native frames
  as basename + symbol with addresses and `+offset`
  stripped, first `Abort message:` / `Cause:` line with
  hex addresses masked, and library-bearing lines
  (`.so`, plus `.dylib` in iOS terms) from
  binary-tombstone string extraction when no structured
  frames exist.
- Apple `callStackSymbols` frames
  (`<index> <image> <address> <symbol> + <offset>`) are
  read beside the Android tombstone form, and the
  `_sigtramp` trampoline is skipped the way Android
  skips symbol-less libc/libdl frames.
- D73.4 header note updated to match.

One XCTest
(`testNativeCrashFingerprintUsesTraceHeadNotTitleAlone`)
mirrors Android's four separations (same crash across
devices groups, different top frame differs, real
tombstone and naked signal report both differ from the
synthetic title-only seed) and adds the Apple-frame
grouping plus the trace-less empty head.

## Verification

Python replica of the seed/head logic: 8/8 checks pass,
including the pre-existing title-seed vector.
`swift_balance` `([], 0)` on both Swift files via
`vectors.py` import; no trailing whitespace.
UNVERIFIED-ON-APPLE: no Xcode/simulator in this
sandbox, so the XCTest has not run on Apple tooling.

Catch-up: RegionHandoff host wiring, UI-sound host
wiring, material-compiler writer for the filamat
cache, l10n audit, G-708-1 / G-702-1, on-device.
