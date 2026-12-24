# Mirror cycle 1023 - sentinel ids in streamer tracks/GPU queue

Android `26a3c533..45efb21d` ahead 1, genuine
`45efb21d`: streamer request/prefetch/enqueue-if-pooled
already refused null/BoM sentinel ids, but the direct
surface did not - streamState/isVisibleTrack served a
poisoned track, requeue put a sentinel back into the
ready-for-GPU queue, poll handed it to callers, and
pump dispatched the fetcher for a queued sentinel.
Android head has since churned to `fe2df872` (companion
alt badge, XMB preview contract, merges - owed next
audit, not folded in).

iOS audit at `d4437a9f` (s1897 geometry-key refusal,
not duplicated): streamState, isVisibleTrack (c1020),
bounded enqueue/requeue (c1020) and peekReadyEntry (via
pool peek) already fail closed. Remaining unguarded
seams were pumpAsyncStreams dispatch, pollNextReadyForGpu,
onDecodedReady and onStreamFailed.

Landed, iOS parameters only: pump drops a legacy
sentinel pending request (track/active removed, no
dispatch, no budget spend); poll loops dropping sentinel
requests while untracking ready bytes; decoded-ready
and stream-failed completions return early for sentinel
ids (no pool/release/count/queue/onTexturePooled).
Removal/cleanup paths stay unguarded. Blank/invisible/
ordinary ids unchanged. One XCTest pins direct reads,
requeue, poll and ready-byte accounting.

UNVERIFIED-ON-APPLE (no Xcode here; CI pending).
