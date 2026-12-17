# Session 1456 (iOS): resample overflow traps

CI at session start: c715 5bf65462 Appetize
50108391213 pending, Swift Lint & Format
50108391104 + Lint 50108391417 queued; s1455
28aa26da Swift/Lint queued, Appetize cancelled.
SellLand probe: only CommerceConfirmationPolicy
mentions it — still no sell verb/host seam in the
shell, nothing invented.

Chunk: OggVorbisCodec resampling hardened against
the s1455 trap class. resampleMono computed
`min(cap, max(1, Int((count / ratio).rounded())))`
— the Int(Double) conversion traps on extreme rate
ratios before the cap applies, and a non-positive
maxOutputSamples trapped in reserveCapacity / the
output range. resampleInterleaved had no cap at
all: unbounded outputFrames, trapping conversion,
and an overflowable reserveCapacity multiply.

Landed: resampledFrameCount(inputFrames:fromRate:
toRate:cap:) saturates at cap in Double before any
conversion (non-positive inputs/cap yield 0);
resampleMono uses it and rejects non-positive caps;
resampleInterleaved gains maxOutputFrames (default
maxDecodeMonoSamples = 35 s of frames — the WAV
encode caller is duration-capped at 30.05 s, so
validated uploads are unchanged) with an
overflow-checked reserve; both clamp the source
position to the last frame instead of extrapolating
past it on rounding edges. In-range counts and
samples unchanged. 1 XCTest (extreme up/down
ratios, zero cap, in-range halving).

Verification: python replica of the frame-count
saturation, swift_balance via vectors.py import,
exact-anchor subs, tree/commit/compare/readback.
No Xcode in this sandbox — UNVERIFIED-ON-APPLE.
iOS shell codec hardening, nothing to mirror.

Next: CI/Appetize verdicts 5bf65462/28aa26da;
SellLand verb seam; G-702-1 texture/landmark;
G-693-1 renderer host; G-715-1 water fog variant;
burst #1546; on-device fog/Buy Land/VoiceOver.
