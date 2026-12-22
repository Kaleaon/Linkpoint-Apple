# Session 1771 (iOS): studio-plan envelope codec

CI f754df72 (c922) + 764d724c (s1770): Lint / Swift Lint /
Appetize all completed/failure, the standing class.
Android 04e4f759..0c5697a4 ahead 1: InventoryActionSheet
row extraction only, no iOS contract.

Advanced the c922 catch-up (wizard sheet / .pfs picker /
codec / rez coordinator): iOS had the c916 failure labels,
s1763 plural selection, and c922 preflight, but no plan
parser at all (code search StudioPlanCodec: 0). Landed the
envelope half of Android StudioPlanCodec.parse
(StudioPlanRezzer.kt:141-183 + parseLocalTexture
kt:351-358 @0c5697a4) beside the preflight policy in
LocalizedStrings.swift: typed StudioPlanParseFailure case
for case, StudioPlanLocalTexture, and
StudioPlanEnvelopeCodec.parse returning name (trimmed,
"Studio Plan" default), prim count, root index (forced 0
for an empty plan), and embedded local textures (id
validated, "Studio Texture" default, base64 payload),
in Android's validation order (empty, invalid JSON,
version, root range, textures) so combined failures
report as Android reports them.

Flagged, not silently copied: a non-integer version
(string/bool/fraction) defaults to the current schema
(Android intOrNull) — revisit at a schema bump; non-array
prims/localTextures and malformed base64 throw uncaught
on Android and fail closed as invalidJson here. The
envelope is not a full decode: prim bodies
(params/textures/light/flexible) are not parsed, and a
plan with malformed prim entries passes the envelope —
prim decode must still gate any rez. 3 XCTest (defaults,
failure order, local textures).

UNVERIFIED-ON-APPLE (no Xcode here; balance + replica).
