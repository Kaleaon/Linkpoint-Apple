# Mirror cycle 559 — iOS leg

Target: Android PR #542 "Add software binaural HRTF audio mixer for
3D world sounds" (merge 302396f0, head b704b4e6, base 03e2eb6b,
8 files +2410/-60). First substantive unmirrored item in the queue
#542/#541/#520/#519/#517; none previously mirrored. The Apple head
move 411e9ce9 -> 3fc96152 since cycle 558 was not substantive new
work: 9a29a317 reachability-allowlist repair (defer 6 cycle
549-558 policies, drop 8 now-reachable) + 3fc96152 one-line
HeadTrackedSpatialAudioPolicy Summary compile fix
(.motionNotAuthorized -> .systemOff), both from Appetize run
49216307189. Verified read-only; no duplication.

## What landed (Linkpoint-Apple only)

- `Linkpoint/BinauralHrtfMixerPolicy.swift` — pure Swift/Foundation
  translation in iOS parameters:
  - `computeSourcePose`: SL Z-up listener basis (right = forward x
    up), azimuth 0 front / +pi/2 right, elevation, inverse-distance
    rolloff (1 m reference), llSetSoundRadius cube fade (outer
    10%), 96 m max-distance fade (last quarter), near-field
    azimuth pull inside 1 m, silent-below 0.002.
  - DSP coefficients per block: Woodworth-Schlosberg ITD
    (r = 8.75 cm, c = 343 m/s, ~28.92 samples at 90 deg / 44.1 kHz,
    near-field scale inside 0.5 m), Brown-Duda KEMAR head-shadow
    1st-order shelf (alpha 2.0 ipsilateral -> 0.1 contralateral,
    unity DC), broadband ILD (0.72 pan depth), pinna elevation
    notch biquad (7200 + 2600*sinEl Hz clamped 5500-10500, Q 3.5,
    -4.5 dB, -2.5 dB more behind), rear gain 1 - 0.16*rearFactor.
  - `SourceRenderer`: value-type per-source state, 64-sample
    fractional-delay ring, per-block gain/delay ramping, head-
    shadow + pinna filters per ear, interleaved stereo accumulate.
  - Head-tracking delta quaternion validation + inverse rotation
    in ear space (probe/route contract credited to cycle 553/556
    HeadTrackedSpatialAudioPolicy + CMHeadphoneMotionManager).
  - Voice admission (16 slots, quietest-steal), decode bound
    (35 s mono 44.1 kHz), PCM LRU cache bound (48 entries /
    24 MB), backend dispatch order (listener pose, stop, volume,
    play, source pose; outside the scene lock).
  - iOS routing: AVAudioSourceNode/AVAudioEngine 256-frame blocks,
    1024-frame (~23.2 ms) IO buffer; background/interruption
    suspends; built-in speaker or missing Ogg decoder -> stereo
    fallback (iOS has no system Vorbis decoder; bundled/base
    decoder is the allowlisted dependency).
- `LinkpointTests/BinauralHrtfMixerPolicyTests.swift` — 14 XCTest.
- pbxproj C559 entries; reachability allowlist entry (the cycle
  549-558 lesson: unreachable policies must be allowlisted or CI
  step 12 fails).

## Defects not copied

- NaN/non-finite gain, pose and PCM poisoning IIR state: all
  inputs sanitized, non-finite pose -> nil, sample -> 0, clamp.
- Silent voice stealing (stolen channel never notified; steals
  even for a silent newcomer): admission reports the stolen
  channel and rejects silent newcomers when full.
- One-shot ITD tail truncation: `tailFlushFrames` drains the
  delay ring before finishing.
- SoundScene front-collapse fallback (azimuth 0): fallback
  azimuth derives from the L/R pan.
- Unbounded sampleRate/maxSources (ring clips ITD >~48 kHz; 0
  sources crashes stealing): clamped, delay cap follows ring.
- Soft limiter reaching exactly 1.0 when tanh saturates in
  Float: clamped to 0.999999.

## Verification

swift_balance ([], 0) for both Swift files via vectors.py import;
Python replica PASS (pose azimuths/gains, ITD 28.92, alpha 2.0/0.1,
ILD, notch clamp, limiter, impulse left-peak at sample 29 for a
right source). No Xcode here: UNVERIFIED-ON-APPLE.

Catch-up: G-559-1 live wiring (AVAudioSourceNode render callback,
bundled/base Ogg decoder + PCM cache, SoundScene-equivalent pose
dispatch, head-tracking feed, settings surface); G-559-2 Appetize
+ on-device headphone check. Base untouched (U-67; shared
candidate: pose/DSP core belongs in linkpoint-base commonMain).
