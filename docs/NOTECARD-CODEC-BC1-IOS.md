# BC-1 canonical notecard codec — iOS consumption (mirror cycle 425)

**2026-12-10 ~18:25 CST. STAGED behind the s896 execution-risk
flag (queue …422→423→424→425), NOT re-asked, NOT routed around.
No writes to Kaleaon/Linkpoint-Apple. Apple proof pending — no
Xcode in this sandbox, UNVERIFIED-ON-APPLE.**

## Target, read exactly

linkpoint-base remote `ecf69357d190d94d24cbc16c231bab4e18df9759`
(parent `f251ca87`), "BC-1: canonical notecard codec in
commonMain (base consolidation)", read via PAT route
(`gh.py GET`, GH_LIMIT=1000000, STATUS 200; commit + both files).
Files: `src/commonMain/kotlin/app/linkpoint/core/inventory/NotecardParser.kt`,
`src/commonTest/kotlin/app/linkpoint/core/inventory/NotecardParserTest.kt`
(5 tests), `docs/WORK-QUEUE.md` (BC-1..BC-9 queue). Pinned copies:
`pinned-base-NotecardParser.kt.txt`, `pinned-base-NotecardParserTest.kt.txt`.

## Canonical contract

- Wire format: `Linden text version 2` / `{` /
  `LLEmbeddedItems version 1` / `{` / `count 0` / `}` /
  `Text length <UTF-8 byte count>` / body bytes / `\n}\n`.
  `Text length` is a **byte** count, never a character count.
- **CR pin (the BC-1 decision):** `encodeLindenNotecard` does
  NOT normalize CR/CRLF — body bytes and byte length are as
  given (live Android upload path). `extractBodyText`
  normalizes CRLF → LF on decode; a lone CR survives. The dead
  CR-normalizing Android twin encoder is superseded; shells
  must not re-implement either direction.
- Decode: empty → `""`; UTF-8 BOM skipped; no
  `Linden text version ` header (after optional spaces/tabs) →
  whole asset as clean UTF-8; otherwise line-by-line raw-byte
  scan for the outer `Text length <N>` at braceDepth ≤ 1
  (embedded items at depth ≥ 2 cannot decoy it), body sliced
  by bytes, length clamped to `[0, remaining]`; trailing NULs
  stripped; CRLF → LF. No/invalid `Text length` → whole-asset
  fallback.

## iOS audit: local copy already byte-identical

`Linkpoint/Inventory.swift` §"Notecard parser" (from line 558)
already carries a shell-local `NotecardParser` ported verbatim
from the same Android trunk original BC-1 moved to base.
Line-by-line audit against ecf69357: BOM skip, horizontal-
whitespace skip, header prefix, raw-byte line scan, CR-before-
LF content end, braceDepth ≤ 1 gate, trimmed `Text length`
parse, clamp, NUL strip, CRLF → LF, encode header/trailer and
byte-count — all equivalent. No behavioural delta to mirror;
in particular the local encoder already does not normalize CR,
so iOS never had the dead-twin divergence. Two stale comments
say "The base has NO NotecardParser (BF-83-4)" (Inventory.swift
:579, cf. :26/:63) — false since ecf69357, fix at landing.

Call sites: `SessionBridge.swift:4588`
`NotecardParser.extractBodyText([UInt8](data))` (notecard
fetch completion); `LinkpointTests/DiagnosticsAndShellTests.swift:623`
encode/extract round-trip; `InventoryView.swift:940`
`extractSlurls` — **not** part of BC-1 (trunk tools SLurl
extraction), stays shell-side and must survive retirement.

## Staged piece

- `NotecardCodecBC1Tests.swift` — 7 XCTest cases: the 5 base
  commonTest vectors ported 1:1 (incl. the CR pin) + byte-exact
  encode goldens + clamp/decoy pins. Binds the current local
  type name; at retirement only the receiver changes to the
  base binding, assertions unchanged.
- `NotecardCodecVectors.py` — Python transcription of the
  canonical algorithm, base vectors + CR/clamp/BOM/decoy pins.
- This doc + `LANDING-NOTE.md` + pinned base sources.
- No new production Swift: adding a second codec copy would
  violate BC-1's "shells must not re-implement".

## Landing steps (when s896 clears, in queue order)

1. Land staged queue …422→423→424 first, then this piece.
2. Confirm the base XCFramework (iosArm64/iosSimulatorArm64,
   `scripts/build-linkpoint-base-xcframework.sh`) built from
   ≥ ecf69357 exposes `NotecardParser`; bind
   `SessionBridge.swift:4588` + tests to it.
3. Delete local `extractBodyText`/`encodeLindenNotecard` and
   their private helpers from Inventory.swift; keep
   `extractSlurls`/`trimSlurlTail` (rename holder if needed);
   fix the stale BF-83-4 comments.
4. Add `NotecardCodecBC1Tests.swift` to the test target; run
   on Xcode/Appetize — that run is the Apple proof, still owed.
5. iOS parameters unchanged: touch notecard reader, single
   window, safe areas, strict lifecycle — codec swap is below
   the UI; no macOS code or settings copied.

## Gaps

- G-425-1: base XCFramework exposure of `NotecardParser` not
  verified (no Xcode/Kotlin-Native build here) — retirement
  step 2 is gated on it; until then the identical local copy
  is the honest implementation, not fake parity.
- G-425-2: invalid-UTF-8 replacement-char details may differ
  Kotlin `decodeToString` vs Swift `String(decoding:as:)` at
  the margins; base binding removes the question.
- G-425-3: `extractSlurls` has no base home yet (future BC
  item candidate); shell-local until then.
