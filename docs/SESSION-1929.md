# Session 1929 - bulk-upload bounded parallelism policy

CI 9fd9ce65 pending/queued x3; b135ee27 Lint + Swift
Lint failure standing, Appetize queued. Android
fa83565c..5bc92ead ahead 32 (Stitch merge train:
interactive-state tokens, foldable tests, PipBoy
goldens, bottom-sheet posture, overlay alpha, compact
primitives). Taken from the queued list: 9550d392
parallelize bulk upload quotes/uploads with coalesced
folder sync. GLES retained f2247af9, AO 53f3391c and
audio c1b33db6 remain owed.

Android semantics (read live at 9550d392): semaphore
window 4 standard / 2 constrained, permit acquired
before payload load, results reassembled in input
order, per-item folder sync + balance refresh
suppressed in favour of one post-batch sync of touched
folders (null UUID excluded, failure keeps optimistic
entries), requote-once on expired uploader URL kept.

iOS audit @9fd9ce65: AssetUploadQueueState transitions
exist, DeviceTier exists, but no concurrency window,
admission, ordered-outcome or coalesced-sync decision.
Landed BulkUploadConcurrencyPolicy in AssetUpload.swift
(concurrency(forTier:), permits clamp, sliding-window
admission, orderedOutcomes, foldersToSync) + XCTest x2
in BulkUploadQueueAndBvhEncoderTests.

Host wiring queued: quote/upload runner consulting the
policy (permit-before-payload, suppressed per-item
sync, one coalesced sync). UNVERIFIED-ON-APPLE.
