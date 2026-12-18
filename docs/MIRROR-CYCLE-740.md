# Mirror cycle 740 (iOS leg)

Origin audit: Apple d606c2f3..013d2b48 is sessions
1499/1500 (UI-sound cache store, synthesiser + gate) —
iOS origin, nothing to re-mirror. Android
7d639daf..28ecb508 is a Werror fix + Spotless only, no
contract. macOS c692d23c..f98f7296 points the mac
reporter at the collector Worker with a build-injected
Bearer key; iOS already carries that contract (key from
Info.plist, origin-gated, fallback endpoint 192cf043),
so verified-already, no duplicate.

Chunk (queued UI-sound host wiring): `UiSoundPlayerPoolPolicy`
(bounded slots, oldest eviction, generation-checked
release so an evicted player's late finish cannot free
the new occupant, stopAll for iOS backgrounding /
interruption) + `UiSoundPlayer` under
`canImport(AVFoundation)` (gate, cache-store URL,
AVAudioPlayer per slot, UI gain as player volume over
the unit-gain WAV, silent failure). 2 XCTest cases.
Event call sites still owed. UNVERIFIED-ON-APPLE.
