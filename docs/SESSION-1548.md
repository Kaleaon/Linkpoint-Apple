# Session 1548 — SwiftPM test-target import guards

CI on 94444976: Lint workflows SUCCESS, Swift Lint FAILURE
(pre-existing SwiftFormat), Appetize FAILURE. The simulator job
moved past the LinkpointCore compile layer fixed in sessions
1545-1547 and now fails in `Run SwiftPM unit tests
(LinkpointCore)`: `FilamatCacheStoreTests.swift:5:18: error: no
such module 'Linkpoint'`. The other Appetize jobs still fail
building the linkpoint_base XCFramework (Kotlin/Native patch
stack, unchanged).

Root cause: SwiftPM has no `Linkpoint` app module; tests must
import `LinkpointCore` there and `Linkpoint` only under Xcode.
Almost every test file already uses the conditional guard
(`#if canImport(LinkpointCore)`). A code search for test files
importing `Linkpoint` without mentioning `LinkpointCore` found
exactly two: `FilamatCacheStoreTests.swift` (session 1496) and
`ParcelAudioStreamReopenPolicyTests.swift` (session 1536). Both
types under test live in SwiftPM-included sources
(`FilamatCacheStore.swift`, `ParcelAudioStreamReopenPolicy.swift`
are not in Package.swift's exclude list), so both files get the
standard guard verbatim; no test logic changes.

UNVERIFIED-ON-APPLE: verified by CI log diagnosis, code-search
audit, and swift_balance; the next Appetize run is the proof.
