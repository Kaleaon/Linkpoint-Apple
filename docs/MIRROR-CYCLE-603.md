# Mirror cycle 603 — iOS leg: source-scraping ratchet (#776)

Target: Android PR #776 (merge e8f0f2a6), already landed on
macOS c602 (0714be52) and Windows c601; owed on iOS since
G-602-3. Projector-shadow motion already landed on iOS at
c602 (e0aa532b) and is not redone here. Parent: 14d840cc (e0aa532b c602 + PR merge sweep).

## Translation to iOS parameters

macOS has no separate test target (TestVectors in the app
target); iOS has a separate `LinkpointTests` XCTest target
beside the `Linkpoint` app target. The checker therefore
scans **every** `.swift` file repo-wide (`**/*.swift`):
a test-dir-only scan would leave the app hole, an app-only
scan the test hole. A file is a scraper when it both reads
from disk (String/Data/NSString `contentsOf`, `FileHandle`,
FileManager `contents(atPath:)`, `readDataToEndOfFile`) and
references Swift source (`.swift` path / `pathExtension`).
In-memory seam policies taking source strings are not
scrapers. Comments are stripped before analysis, strings
preserved.

## Baseline (honest, at parent)

729 `.swift` files at 14d840cc; 62 disk-read candidates
(contentsOf/FileHandle/atPath/readDataToEndOfFile code
search) fetched and analysed at that exact parent.
19 scrapers, all in `LinkpointTests`, 421 scraping checks,
zero in the app target. They are allowlisted at exact
ceilings in `tools/ci/source_scraping_test_allowlist.txt`.
Caveat: candidate narrowing used code search, whose index
can lag the parent; every candidate was verified at the
parent, but a scraper added in the most recent commits
could in principle be missed by the index. The c601/c602
policy+test files contain no disk reads. Once CI runs the
checker over a real checkout, the scan is exhaustive.

## Contract (defects not copied)

- No `--write-allowlist` regenerate-to-green (rejected,
  exit 2). Entries are hand-edited, downward only.
- No upward re-baseline: `--previous-allowlist` rejects new
  entries and raised ceilings even when actual matches.
- Ceilings auto-lower: slack (`actual < ceiling`) fails
  demanding the ceiling drop in the same change; zero/gone
  is stale and the entry must be removed.
- Duplicate, unsorted, or non-positive entries are errors
  (duplicate/drift honest, never silently merged).
- Fail-closed when checker absent: missing allowlist or
  missing/unreadable previous allowlist is an error (exit
  1), and CI must invoke the checker by repo path so a
  missing checker fails the step. The Swift policy mirrors
  this as `.checkerMissingFailClosed`.

## Landed

- `tools/ci/check_source_scraping_tests.py` — checker.
- `tools/ci/source_scraping_test_allowlist.txt` — 19 exact
  ceilings.
- `Linkpoint/SourceScrapingRatchetPolicy.swift` — contract
  as a pure policy (verdicts, baseline pins).
- `LinkpointTests/SourceScrapingRatchetPolicyTests.swift` —
  14 XCTest contract cases; they assert behaviour and do
  not themselves scrape source.
- pbxproj C603 ids; reachability allowlist entry.

## Verification

Checker fixture replica (python): exact/slack/stale/
unlisted/new-entry/raised/duplicate/unsorted/missing-
allowlist/missing-previous/regenerate-rejected cases.
Swift balance via vectors.py import. UNVERIFIED-ON-APPLE
(no Xcode on this VM).

Catch-up: G-603-1 CI wiring of the checker (with
`--previous-allowlist` at merge base), G-603-2 Xcode/
Appetize build. Shrinking the 19 legacy scrapers toward
behavioural tests is future work the ratchet now forces
to be monotonic.
