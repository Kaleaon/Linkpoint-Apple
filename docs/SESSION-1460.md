# Session 1460 - AccessibleControlsDefaults formatter traps

CI: bfa5a846 Lint 50123699803 SUCCESS, Appetize 50123699625
cancelled, Swift Lint & Format 50123699655 queued; 17220726 and
27d66cef Lint SUCCESS, Appetize cancelled, Swift queued. Sweep
moved main to 142c2098 during the session. SellLand still has no
sell paths or verb seam in the shell; nothing invented.

formatPercent, formatDegrees, formatMegabytes, formatInteger,
and formatWholeMeters converted through Int(rounded()), which
traps on NaN, infinity, or a finite value outside Int range -
reachable when a persisted or server-supplied slider value is
read back for VoiceOver. They now share saturatingRoundedInt
(NaN reads as 0, extremes saturate, in-range rounding
unchanged). formatDecimal also clamps places to at most 9 so
a bogus places value cannot request an unbounded format
width; existing callers use 2-3 places.

Verified: swift_balance via vectors.py import, replica
assertions, exact anchors, no trailing whitespace.
UNVERIFIED-ON-APPLE. iOS shell hardening, nothing to mirror.
