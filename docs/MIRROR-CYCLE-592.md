# Mirror cycle 592 (iOS): SurfaceInfo wire order, UV/ST, touch frame

Android PR #815 (merge `8390a447`, head `e5033484`, 17 files)
fixes Second Life touch (`ObjectGrab` Low 117,
`ObjectGrabUpdate` Low 118, `ObjectDeGrab` Low 119):

- One shared `SurfaceInfo` serializer in simulator template
  order: count u8 = 1, `UVCoord`, `STCoord`, `FaceIndex` s32,
  `Position`, `Normal`, `Binormal` — a 64-byte block, 65 bytes
  with the count byte. Normal/binormal are real parameters,
  no longer hardcoded zeros.
- ST is raw surface coordinates (`llDetectedTouchST`); UV is
  ST after the face TextureEntry transform
  (`llDetectedTouchUV`: rotate about (0.5, 0.5), scale by
  repeats, add 0.5 + offsets). Avatar/no-TE faces keep
  UV == ST; synthetic/default touches are the face centre
  (0.5, 0.5) with a zero frame.
- Pick normal/binormal: barycentric vertex normals divided
  by prim scale (inverse-scale), geometric fallback;
  binormal from the UV gradient dP/dv orthogonalized against
  the normal, tangent-plane fallback for missing/degenerate
  UVs, zero on degenerate triangles; OBB slab table
  (z face -> +y binormal, x/y face -> +z binormal).

## iOS audit (at 1e3b895e)

No SurfaceInfo contract in the shell. `SessionBridge` passes
a nil surface to the base `touchObject` (building
`GrabSurfaceInfo` is owed there); code search
`llDetectedTouchUV` = 0, `objectGrab` only in docs.
Credited, not duplicated: `HudMeasuredSlotPolicy`,
`HudOverlayLayoutPolicy`, `VirtualTouchJoystick`.

## Landed

- `Linkpoint/SurfaceInfoTouchPolicy.swift`
- `LinkpointTests/SurfaceInfoTouchPolicyTests.swift` —
  12 XCTest vectors (dual-import header per s1273).
- pbxproj C592 registration + reachability allowlist.

## Defects not copied

- Zero/non-finite prim scale or non-finite input fails
  closed to a zero frame (Android divides unguarded).
- Frame reports normal/binormal source, so a tangent-plane
  fallback is never presented as a measured UV gradient.
- Encode/decode reject non-finite fields, wrong count, and
  truncated/extra bytes instead of emitting NaN on the wire.

## iOS parameters

Touch pick on the single scene; HUD targets >= 44pt inside
safe areas; frame computed in region/HUD space. While the
scene is not active nothing sends: grab/update drop, an
in-flight degrab defers to activation before any new touch.
No entitlement claimed. Same vectors for iosArm64 /
iosSimulatorArm64. Translation only — no macOS shell code.

## Verification / catch-up

swift_balance + python replica; no Xcode here —
**UNVERIFIED-ON-APPLE**.
Catch-up G-592-1: live wiring — SessionBridge builds
GrabSurfaceInfo from this policy (face/uv/st/normal/
binormal), picker/HUD feed triangle/slab frames, scenePhase
gates sends per `sendDecision`; G-592-2: Xcode/Appetize
verdict.
