# Session 1457 (iOS): normalize resample overflow traps

CI at session start: s1456 80334993 Lint
50111570947 FAILURE at the reachability step
(ratchet ceiling 63 above active/unreachable
61), Swift Lint & Format queued, Appetize
cancelled; c715 5bf65462 and s1455 28aa26da
Lint likewise FAILURE. By landing time the
merge sweep had already locked the ratchet
(60/60 at 5ff0e6a9), so no ratchet edit was
needed or made — the landing guard aborted
cleanly. SellLand probe: code search finds
only CommerceConfirmationPolicy.swift plus
docs — still no sell verb/host seam.

Chunk: the s1456 trap class in the second
resampler. InWorldSoundDecoder.
normalizeToTargetMono computed
`min(max(1, Int((sourceFrames / ratio)
.rounded(.down))), maxFrames)` — the
Int(Double) conversion traps on an extreme
source rate (the external-decoder path admits
any finite positive Double rate; a tiny rate
makes the scaled count astronomically large)
before the 35 s cap applies. Its source
position likewise converted Int(srcPos)
before clamping to the last frame, trapping
on a huge ratio and extrapolating the
fraction past the final sample.

Landed: the scaled count saturates at
maxFrames in Double before conversion
(in-range floor counts unchanged), and the
source position clamps to the last frame
before conversion. 1 XCTest (tiny rate
saturates at maxFrames, huge rate yields one
frame, in-range halving unchanged).

Verification: python replica of the saturated
count, swift_balance via vectors.py import,
exact-anchor subs, tree/commit/compare/
readback. No Xcode in this sandbox —
UNVERIFIED-ON-APPLE. iOS shell codec
hardening, nothing to mirror.

Next: CI/Appetize verdicts on this head and
the sweep heads (Lint reachability green
proof); SellLand verb seam; G-702-1
texture/landmark; G-693-1 renderer host;
G-715-1 water fog variant; burst #1546;
on-device fog/Buy Land/VoiceOver.
