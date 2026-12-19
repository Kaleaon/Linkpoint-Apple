# Session 1583 — Swift app compile layer past the base XCFramework

CI on ed772168: Lint workflows SUCCESS, guardrails SUCCESS.
The s1582 rename worked: linkReleaseFrameworkIosArm64,
IosSimulatorArm64 and MacosArm64 all built — no
classifiedsWaits errors anywhere. The device, macOS and
visionOS jobs now fail one layer later, compiling the Swift
app itself: 12 distinct errors in 3 files (visionOS also
reports unknown platform: visionossimulator, infra).

Fixes, each checked against the defining source:

- SessionBridge: attempt653/attempt655 parameters were typed
  ConnectResultRetention653.Token / ReconnectAttemptToken655.Token,
  but neither policy declares a Token type — begin() returns
  Int and complete(token:) takes Int. Parameters are Int (x4).
- SessionBridge init: the localRegionRuntime default argument
  constructed the @MainActor LocalRegionRuntime in a
  nonisolated context. Default is now nil, constructed inside
  the @MainActor init body.
- SessionBridge: dynamicInt64Property was declared twice with
  identical bodies; the second copy is removed.
- SessionBridge raw-UDP fallback: packet.reliable /
  packet.zerocoded do not exist on RadarOutgoingMessage
  (id + body only). CopyInventoryFromNotecard (Low 265) is
  documented reliable + zerocoded in InventoryStreamingPolicy,
  so both flags pass true.
- OutfitsView: SavedOutfitItemPrimaryAction /
  SavedOutfitItemActionState are nested in OutfitActionPolicy;
  the two helper signatures now qualify them.
- IosWebRtcVoiceEngine: ComponentInstanceRecord is not in
  scope; renderContext is the AudioUnit pointer passed raw,
  so it is unsafeBitCast to AudioUnit for AudioUnitRender.

Verified locally: swift_balance ([], 0) on all three files,
no trailing whitespace, stale references gone.
UNVERIFIED-ON-APPLE (no Xcode in sandbox); CI is the proof.
