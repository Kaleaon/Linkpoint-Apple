# Mirror cycle 1038 (iOS) - AgentControl wire bits

Android e173e2ab..b1a669e6; since s1918's 48f3f17f
exactly one commit: b1a669e6, test(core) pinning all
32 AgentControl wire bits (consumers reference the
constants symbolically, so a shifted bit would pass
silently; ML_LBUTTON_UP sits above signed-32).

iOS audit at ee88bcb2 (s1918 parent-local resolver,
verified not duplicated; s1917 event-day step below
it): no AgentControl flag type exists - MovementDispatch
notes iOS computes no AgentControl flags itself
(B346-1, base verb owns sending).

Landed AgentControlWirePolicy appended to
MovementDispatch.swift: an OptionSet over UInt32
with all 32 flags at Android's exact bit positions
(atPos 0 ... mouselook 18 ... away 27 ...
mlLButtonUp 31), allInBitOrder, and no Always-Run
bit (SetAlwaysRun toggles it). Pure wire table only:
touch input still reaches the grid through the base
movement verb; nothing here computes or sends flags.
XCTest pins count, distinctness, each bit, full U32
coverage, and the signed-boundary high bit.

CI ee88bcb2 Lint failure standing, Swift Lint and
Appetize queued; a24a0395 all failure standing.
UNVERIFIED-ON-APPLE (no Xcode here). Host wiring
(base verb consuming this table) owed, not claimed.
