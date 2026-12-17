# Session 1461 - EventReminderStore saturating time math

CI at session start: c718 6486d58c Lint success, Swift Lint &
Format queued, Appetize pending; s1460 9296a0a8 Lint success,
Swift queued, Appetize cancelled. SellLand still has no sell
verb/host seam in the shell (policy comment only); nothing
invented.

Chunk: `ScheduledEventReminder` is loaded from UserDefaults
via synthesized `Codable` decoding, which bypasses the
clamping initializer, and `EventReminderStore.init` calls
`pruneExpired()` -> `isExpired` -> `endTimeUtcMs`. A persisted
extreme `durationMinutes`/`startTimeUtcMs` overflowed
`start + Int64(duration) * 60_000` and trapped at launch.
Same class: initializer fire-time subtraction, snooze
fire-time and `snoozeCount += 1`, countdown delta,
`computeFireTimeUtcMs` lead multiplication/subtraction and
now-plus-delay, directory-event coordinate `Int(...)`
conversions (server-supplied, NaN/out-of-range trap before
the initializer's clamp), and group-notice ICS duration
conversion.

Fix: file-private saturating helpers
(`saturatingAddMs`/`saturatingSubtractMs`/
`saturatingMinutesToMs`/`clampedRoundedCoordinate`) wired
through all seven sites. In-range values are byte-identical;
extremes saturate at Int64 bounds, NaN coordinates clamp to
the region minimum (s1459 convention), non-finite ICS spans
fall back to the 15-minute floor. One XCTest covers the
extreme and ordinary cases.

Verified: swift_balance via vectors.py import, replica
truth tables, exact anchors, no trailing whitespace.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox). iOS shell
hardening, nothing to mirror.
