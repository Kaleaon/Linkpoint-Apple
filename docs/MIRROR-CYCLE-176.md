# Mirror cycle 176 (iOS): context-gate for automatic bug-report flushes

## Status: LANDED — code gate + regression test on Apple main (remote sha below)

Session 661 COMPLETED ~11:42 CST while this leg ran (Appetize run-137
verdict: failure, one error site; fix landed locally as `13ac711`,
pushed to remote `8a271bd3aaf5589bdc1f73d4ebd5bdc148218e50`, tree
`eeb4578475086a5365ca9f0d3cd9f67f7f36d536`). The lock therefore cleared
mid-cycle: local HEAD tree == remote head tree at the time this leg
landed its own commit (see §6). The shared Apple STATE.md was NOT
edited by this leg (per the brief, the docs record + report carry it,
avoiding any append race with the next loop session).

Code commit: local `6e997b4e3845a87c654d3903e8fa934fc21dcab3` → remote
`41992a8a4092b271f52e437347d7eb4cfad50208` (tree `7226bc21…`, parent
`8a271bd3`, verified §6). Record-fill commit: this record updated to
name the code commit's remote shas; the fill commit's own shas are in
the repo log and in the coordinator's cycle record.

## 1. Target (verified, not taken on trust)

Android commit `98b61e9e133a240715a8881b61c0d8a8f6f0af47`
"fix(diagnostics): never auto-upload bug reports without an Android
context", parent exactly `76a562ab0df46ced4bb3e2e26dba1c6e054aac75`,
authored 2026-12-05T17:10:39Z. Verified by re-reading the commit through
`gh.py` (`GET /repos/Kaleaon/Linkpoint-Android/commits/98b61e9e…`,
`GH_LIMIT=1000000`): 2 files, `AutoBugReporter.kt` +14/−4,
`CrashCaptureAndLoginPopupTest.kt` +52/−0.

The leak: JVM unit tests construct `AutoBugReporter` with
`context = null` while default prefs leave auto-upload on against the
production endpoint (`https://bug-report-endpoint.kalaeon.workers.dev/report`,
GitHub secret `BUG_REPORT_KEY`), so every test/publish run POSTed
synthetic reports to production. The fix adds:

```kotlin
private fun shouldAutoUpload(): Boolean =
    context != null && autoUploadEnabled.value
        && isValidEndpoint(uploadEndpoint.value) && appKey.isNotBlank()
```

gated at all 4 automatic sites (init launch flush, historical-exit tail
flush, both `persistAndPublish` capture flushes). Explicit flushes
untouched: `uploadPendingReportsNow`, `onLoginCompleted`,
`onConnectivityRestored`. The 3 leaking tests set
`bugAutoUploadEnabled = false`. Regression test
`noAndroidContextNeverAutoUploads`: a context-less reporter with
auto-upload left at its default never POSTs (counted on a local
`HttpServer` on `127.0.0.1`, ephemeral port — Android-side only);
explicit flush still sends 1 report.

MIRROR RULE: automatic bug-report flushes require a real app/runtime
context — never auto-upload from a test harness or context-less
construction; explicit/user-triggered flushes stay untouched; tests
constructing the reporter without context must disable auto-upload and
pin the regression. Real crashes stay genuine bugs — the gate is about
context, not silencing real reports.

Remote heads at cycle start (coordinator): base `f251ca87`, Android
`98b61e9e`, pc `21e6984a`, Apple `5a813bea`, mac `78f18a34`, linux
`4bdd12c1`. At leg start the local Apple tree equalled remote head
`5a813bea` (`git rev-parse HEAD^{tree}` =
`c000143624bbc45e90a8efc313bccf17e5e0621c`; local HEAD `19aaf9f7bd0c…`
is the local original of that remote commit). Session 661 then pushed
`8a271bd3` (tree `eeb45784…`; local HEAD `13ac711` is its local
original) — this leg's code commit chains onto that head (see §6).

## 2. iOS automatic-flush inventory (grep evidence)

The iOS shell **HAS** automatic flush sites — this is a gating job, not
a no-op-path record.

| # | Site | File:line | Fires |
|---|------|-----------|-------|
| A1 | `AutoBugReporter.init` — `if DiagnosticsSettings.autoSend && Self.isValidEndpoint(...) { uploadPendingReports() }` | `Linkpoint/AutoBugReporter.swift:218–226` | App launch (every `AutoBugReporter` construction, incl. `.shared` first touch) |
| A2 | `SessionBridge.init` — `flushBugReportsIfAutoSend()` | `Linkpoint/SessionBridge.swift:1182` (init ~1176–1183; `_ = AutoBugReporter.shared` at 1180) | App launch |
| A3 | Login completion — `self.flushBugReportsIfAutoSend()` | `Linkpoint/SessionBridge.swift:1598` | After a real login completes |

Supporting definitions: `DiagnosticsSettings.autoSendDefault = true`
(`Linkpoint/Diagnostics.swift:215`), `defaultEndpoint =
"https://linkpoint-reports.vercel.app/report"` (`:217`).
`flushBugReportsIfAutoSend()` (`SessionBridge.swift:8274–8277`) guards
on `autoSend` only; `flushBugReports()` (`:8264–8269`, the explicit
sheet "Send now" + manual-capture path) is ungated and stays that way.
`AutoBugReporter.uploadPendingReports()` (`AutoBugReporter.swift:641`)
is the flush entry the init site calls; `uploadReportNow(reportId:)`
(`:656`) delegates to it.

**iOS has NO capture-time auto-flush.** `AutoBugReporter.capture(...)`
persists only (plus the synchronous unacknowledged-crash id write for
`.crash`); there is no iOS equivalent of Android's two
`persistAndPublish` flush sites. So iOS has **2 automatic sites to
gate (A1, A2)**, not Android's 4 — the other two do not exist here.

**The harness leak is live in shape.** The XCTest suite hits both
launch sites:
- `LinkpointTests/DiagnosticsAndShellTests.swift:188` constructs
  `AutoBugReporter(reporter: .shared)` — runs `init`, which flushes
  when auto-send is at its default ON.
- `LinkpointTests/DiagnosticsAndShellTests.swift:612` constructs
  `SessionBridge()` — runs `init`, which flushes via A2.

Both fire with `autoSend` at its default ON against the valid default
endpoint, exactly the Android leak shape. Mitigating fact (not a fix):
the Vercel default endpoint currently answers 403 (team-scope, awaiting
Joe's reconnect decision — see the header of `Diagnostics.swift:35–36`),
so POST attempts fail and reports stay queued. The gate must exist
regardless of the endpoint's current state, exactly as Android's fix
reasons.

## 3. iOS translation of the gate

Android's `context != null` has no direct iOS form — `AutoBugReporter`
is a singleton with no injected context. The iOS form of "a real
app/runtime context" is **the process is the real app, not a test
harness**: under `xcodebuild test` / SwiftPM test the XCTest framework
is injected into the process; in a real Appetize / device run it is
not. Detector (standard Swift, no new dependency):

```swift
/// Whether this process is a test harness (XCTest linked).
/// The iOS form of Android's `context != null`: a test harness
/// has no real app context — no real user, no real session — so
/// reports captured there are synthetic.
static var isTestHarness: Bool { NSClassFromString("XCTestCase") != nil }
```

Gate (mirror of Android `shouldAutoUpload()`):

```swift
/// Mirror of Android 98b61e9e `shouldAutoUpload()`: automatic
/// (unsolicited) uploads only ever run in a real app run, with
/// auto-send on, against a valid endpoint. iOS has no app key
/// (D176.2), so there is no key term.
static func shouldAutoUpload() -> Bool {
    !isTestHarness && autoUploadEnabled && isValidEndpoint(uploadEndpoint)
}
```

## 4. Exact patch landed (Apple loop / cycle-177 iOS leg: already applied)

### 4a. `Linkpoint/AutoBugReporter.swift`

1. Add `isTestHarness` + `shouldAutoUpload()` next to
   `isValidEndpoint` (Settings section, after `uploadEndpoint`).
2. In `init`, replace the launch-flush condition:
```swift
// before (line ~224):
if DiagnosticsSettings.autoSend && Self.isValidEndpoint(DiagnosticsSettings.effectiveEndpoint) {
    uploadPendingReports()
}
// after:
if Self.shouldAutoUpload() {
    uploadPendingReports()
}
```

### 4b. `Linkpoint/SessionBridge.swift`

In `init` only, gate the launch flush (A2) — replace the bare call at
line 1182 with the gated form, e.g.:
```swift
if AutoBugReporter.shouldAutoUpload() {
    flushBugReports()
}
```
Do NOT change `flushBugReportsIfAutoSend()` itself and do NOT touch the
login site (A3, line 1598): Android left `onLoginCompleted` untouched
because a completed login implies a real session, and the same holds
here — a test harness never completes a login. (D176.1)

### 4c. `LinkpointTests/DiagnosticsAndShellTests.swift`

1. Regression test (mirror of Android `noAndroidContextNeverAutoUploads`;
   **no live socket** — iOS mirror tests never open sockets, and no
   ephemeral port is ever used; the predicate IS the assertion):
```swift
func testNoAppContextNeverAutoUploads() {
    // Mirror of Android noAndroidContextNeverAutoUploads (98b61e9e):
    // this test runs under XCTest, so the harness detector must fire
    // and the automatic gate must be closed — with auto-send at its
    // default ON. Explicit flush (flushBugReports / uploadPendingReports)
    // is not gated; that is structural, see vectors R59i.
    XCTAssertTrue(AutoBugReporter.isTestHarness)
    XCTAssertFalse(AutoBugReporter.shouldAutoUpload())
}
```
2. Belt-and-braces, mirroring Android's 3 leaking tests setting
   `bugAutoUploadEnabled = false`: in
   `testAutoBugReporterEndpointValidationFingerprintsAndBreadcrumbs`
   (line 171), save `DiagnosticsSettings.autoSend`, set it `false`
   around the `AutoBugReporter(reporter: .shared)` construction at
   line 188, restore with `defer`. With the gate landed the init
   flush cannot fire under the harness; with auto-send off it cannot
   fire even if the detector regresses.

### 4d. Docs

Append a D176 note to `docs/BUG-REPORTING-IOS.md` (gate, detector,
A1/A2/A3 table) and update the header comment of
`Linkpoint/Diagnostics.swift` only if it names the endpoint state —
no endpoint change in this cycle.

## 5. Divergences / drift found (not this cycle's scope)

- **D176.1 — login flush stays automatic (deliberate).** A3 is left
  ungated, exactly as Android left `onLoginCompleted` untouched. A
  completed login implies a real session; a harness never logs in.
- **D176.2 — iOS has no app key and still points at Vercel.**
  Android's gate has an `appKey.isNotBlank()` term and its endpoint
  is the Cloudflare worker with `BUG_REPORT_KEY`. iOS sends no
  `Authorization` header at all and its default endpoint is still
  `https://linkpoint-reports.vercel.app/report` (currently 403).
  The iOS endpoint migration to the worker + key handling is a
  follow-up for the Apple loop, not this cycle.
- **D176.3 — no capture-time auto-flush on iOS.** See §2: two
  automatic sites, not four. Nothing to gate at capture.
- **D176.4 — Android's regression test binds a local HttpServer.**
  The iOS regression test must NOT (no live sockets in iOS mirror
  tests; no ephemeral ports per the Dec 2 port rule). The predicate
  assertion in §4c is the iOS form.

## 6. Verification performed (this leg)

- Android target re-read from remote commit `98b61e9e` via `gh.py`
  (`GH_LIMIT=1000000`): sha, parent `76a562ab`, 2 files, full patch
  text — all 4 `shouldAutoUpload()` sites, the gate definition, the
  3 test `bugAutoUploadEnabled = false` lines, and the
  `noAndroidContextNeverAutoUploads` test verified verbatim (§1).
- iOS inventory by `grep` + file reads: A1 (`AutoBugReporter.swift`
  :218–226), A2 (`SessionBridge.swift:1182`), A3 (`:1598`),
  `flushBugReportsIfAutoSend` (`:8274`), explicit `flushBugReports`
  (`:8264`), capture path has no flush (read of `capture(...)` in
  `AutoBugReporter.swift`), harness constructions
  (`DiagnosticsAndShellTests.swift:188, :612`).
- Local Apple tree == remote head tree at landing time: session
  661's push (remote `8a271bd3`, tree `eeb45784…`, local original
  `13ac711`) is the parent of this leg's code commit; `git status`
  before the push showed exactly this leg's files (3 modified Swift files +
  `docs/BUG-REPORTING-IOS.md` + this record doc) plus the 6
  pre-existing untracked Dec-2 files (`Poser.swift`,
  `PoserView.swift`, `PhotoTools.swift`, `PhotoToolsView.swift`,
  `docs/MIRROR-CYCLE-53.md`, `docs/PHOTO-STUDIO-IOS.md`).
- Vectors: `hidden_files/cycle176-ios-context-gate-vectors.py`
  (R59i) — pre-landing tree-mode run at ~11:37 CST exited 1 on
  two vectors-file bugs (not code bugs): `R59i.trunk.explicitUntouched`
  checked the patch text instead of the full file (the explicit
  entry points are unchanged lines, absent from the diff), and
  `R59i.tree.localEqualsRemoteHead` compared against the pinned
  `5a813bea` tree after session 661 pushed `8a271bd3`. Both fixed
  in the vectors file (full-file fetch; live remote-head re-read)
  before landing. Post-landing tree-mode run: **30 passed, 0 failed,
  0 pending**; `--landed` run after the push: **32 passed, 0 failed,
  0 pending** (remote tree holds all leg files; record names the code
  commit's shas).
- Edited Swift files brace/paren/bracket-checked by script (see
  §6a) + reviewed; pbxproj untouched (no new files).
- Disk: 59 GB free at cycle start and at close (above the 55 GB
  floor); no downloads, no installs. No Xcode / Swift toolchain
  on this VM — **Apple proof pending**: no compile, no test run
  possible here.

## 6a. Balance check (edited Swift files)

Cycle-73 balance scanner (`_scan_swift_balance`, strings /
interpolation / nested block comments / raw strings / `#if`
nesting): all three edited files BALANCED, depth 0 —
`Linkpoint/AutoBugReporter.swift`, `Linkpoint/SessionBridge.swift`,
`LinkpointTests/DiagnosticsAndShellTests.swift`.

## 7. Test vectors

`~/workspace/goals/linkpoint-viewer-for-apple-platforms-continual-development/hidden_files/cycle176-ios-context-gate-vectors.py`
(R59i, standalone, tree mode default, `--landed` after the code lands):

- `R59i.trunk.*` — Android `98b61e9e` re-read via `gh.py`: sha,
  parent, 2 files, `shouldAutoUpload` definition, 4 gated sites,
  regression test present, explicit entry points verified in the
  full file at `98b61e9e` (not the patch). PENDs (not fails) if
  the fetch fails.
- `R59i.sites.*` — iOS automatic sites A1/A2/A3 present at the
  recorded lines; capture path has no flush; explicit flush ungated.
- `R59i.gate.*` — `shouldAutoUpload` / `isTestHarness` present
  as specified; init + bridge-init gated; login flush untouched.
- `R59i.tests.*` — regression test present; no socket in it;
  `autoSend = false` belt-and-braces present.
- `R59i.lock.*` — session 661 completion line present (lock
  cleared ~11:42 CST).
- `R59i.tree.*` — only this leg's files changed; base chains
  onto the live remote head tree.

## 8. Pending items

1. **Apple proof pending**: Appetize run covering the gate — the
   regression test runs under XCTest there; a real-app launch must
   still flush (gate open when `isTestHarness` is false).
2. **D176.2 follow-up** (Apple loop): migrate the iOS default
   endpoint to the Cloudflare worker + key handling; do not fold it
   into the §4 landing.
3. No macOS code touched, no base-seed touched (U-67 in flight),
   no MIRROR-STATE.md touched (coordinator owns it), no Apple
   STATE.md touched (avoiding any append race with the next loop
   session).

## Files

- `Linkpoint/AutoBugReporter.swift` — `isTestHarness` +
  `shouldAutoUpload()`; init launch flush gated.
- `Linkpoint/SessionBridge.swift` — init launch flush gated;
  login flush untouched.
- `LinkpointTests/DiagnosticsAndShellTests.swift` —
  `testNoAppContextNeverAutoUploads` + `autoSend = false`
  belt-and-braces in the existing reporter test.
- `docs/BUG-REPORTING-IOS.md` — Cycle 176 section (D176.1–D176.4).
- `docs/MIRROR-CYCLE-176.md` (this file).
- New (Apple goal hidden_files, not in the repo):
  `cycle176-ios-context-gate-vectors.py` (R59i).
