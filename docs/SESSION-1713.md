# Session 1713 - capability-asset retry backoff policy

Android bafe9bad..ea78f864 (32 commits) is mostly CI,
benchmark, ruleset, typography-token, foldable-split,
network-guard, token-schema, and MCP dialog/popup work.
The bounded iOS-mirrorable contract in it is fc9b5cef:
CapabilityAssetCache failure cooldown with exponential
backoff. Apple 0f1a0e56..40d0c5ad is mirror cycle 877
(parcel-media host wiring), verified already landed,
not duplicated. CI 0f1a0e56 and 1d482220: Lint, Swift
Lint, and Appetize all completed/failure (known class);
40d0c5ad queued/in-progress at session start.

Landed: CapabilityAssetRetryPolicy in StreamingCache.swift
mirroring fc9b5cef semantics exactly (30 s base doubling
per transient attempt, 300 s cap rising to a larger
configured base, zero base disables cooldown, HTTP
404/410 permanent even under forceRetry, forceRetry
bypasses only the cooldown, missing record retries,
attempt counting with permanent clearing), plus 4 XCTest.

iOS has no CapabilityAssetCache production caller yet;
this is the pure policy seam that caller consumes when
the capability asset fetcher lands on this shell. No
live fetch behaviour is claimed. The caller owns the
bounded failure table and clearing on success/clear/
reset, as on Android.

UNVERIFIED-ON-APPLE (Linux VM, no Xcode).
