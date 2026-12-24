# Session 1899 - load queue sentinel refusal

CI 9c580b6b Lint failure standing, Appetize/Swift Lint
queued; 5f95fad1 Lint failure, Appetize/Swift Lint
cancelled. Android 8e1f7c52..e485827a ahead 2: genuine
c0700d21 fail closed for sentinel ids in
PriorityTextureLoadQueue itself; e485827a is a test-only
guardrail scraping fix with no iOS contract.

Android contract: every caller already guards before
enqueueing, but the queue class accepted null and BoM
sentinel ids - a direct enqueue counted them in
pendingCount, merged/upgraded them like real textures,
and pollNext/drainBudgeted handed them to consumers.
The queue now refuses null/BoM at enqueue and drops any
legacy sentinel entry in pollNext before the tier gate
(so it cannot head-of-line block); removal paths
(remove/clear/pollLowestPriority) stay unguarded so a
poisoned entry can still be cleaned up.

iOS audit at 9c580b6b: PriorityTextureLoadQueue.swift
enqueue/pollNext had no sentinel guard at all; callers
in the streamer/pool guard upstream (s1894/c1020/c1023),
exactly the Android pre-fix shape. Landed the same
refusal via TextureFetcherNullIdPolicy
.isNonFetchableTextureId (null UUID or BoM sentinel;
blank/invisible stay queued): enqueue early-returns,
pollNext drops a legacy sentinel head before the tier
gate. drainBudgeted inherits via pollNext. 1 XCTest
pins Android's vectors: bomUpper + null enqueue ->
pendingCount 0, pollNext nil; real id
11111111-2222-3333-4444-555555555555 queues and polls;
sentinel remove stays a harmless no-op.

Owed: companion manager/host + catalog localization,
async resolver background-task host, bake host, TLS
identity, editor-sheet wiring, macro engine, hop
deep-link/QR, deselect base-first, scene hooks,
on-device. UNVERIFIED-ON-APPLE.
