# Session 1930 - client AO simulator reconcile policy

CI a15f68b1 Lint failure standing, Swift Lint +
Appetize queued; 9fd9ce65 all failure standing.
Android 5bc92ead..47a48713 ahead 9 (soft-key
dropdown/focus, WorldChatBar compact fallback,
overlay scrim contrast - no iOS soft-key surface).
Taken from the queued list: 53f3391c AO desync
reconcile. GLES retained f2247af9 and audio
c1b33db6 remain owed.

Android semantics (read live at 53f3391c): tracked
AO clip confirmed when present in the simulator
active set; confirmed-then-missing or missing past
the 1.5 s start grace window is an external stop;
restarts back off (immediate, 1 s, 2 s) and pause
after 3 retries; a manually stopped clip is not
restarted for the same slot unless allowed.

iOS audit @a15f68b1: ClientAoController tracks
playingAssetId with evaluate/invalidate/clearPlaying
but has no simulator-active reconcile, confirmation,
grace, backoff or manual-stop suppression seam.
Landed ClientAoReconcilePolicy in ClientAo.swift
(verdict, backoffMs, retryAllowed,
suppressedByManualStop) + XCTest x3.

Host wiring queued: feed simulator active
animations into evaluate(), record external stops,
gate restarts, clear suppression on slot/profile
change and explicit action. UNVERIFIED-ON-APPLE.
