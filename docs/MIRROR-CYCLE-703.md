# Mirror cycle 703 — iOS leg

Newest Android delta `879a2f03..3139bdc7` is three
guardrail-conformance commits (themed dropdown/shape
tokens, raw M3 controls routed through themed wrappers,
LSL editor field labels + AreaSearch Buy unavailable
state). iOS has no LSL editor or AreaSearch panel host
and already routes controls through its accessible
themed wrappers, so there is no genuine host slice to
mirror from that delta. Apple delta `4bbb7848..bd9ba42a`
is session 1436 iOS-internal work. This cycle advances
queued G-702-1 instead, re-chained onto session 1437's
`d8f227d6`.

Landed in iOS parameters:

- `CockpitDragDropHost`: the cycle-702 payload is now a
  `Transferable` under the app-exported UTType
  `app.linkpoint.inventory-item` (declared in
  Info.plist, conforms to `public.data`), so item
  identity never travels as plain text.
- SwiftUI drag-source modifier with a name preview,
  inert unless the gate and payload validity allow it;
  drop-destination modifier filtering invalid payloads
  before routing, for the world/chat hosts.
- Inventory item rows are drag sources only at wide
  (>= 840 pt) container width, outside multi-select,
  and while no mutation/load is busy
  (`AdaptiveSplitCockpitGeometry.inventoryDragEnabled`);
  compact/phone keeps tap, long-press, and sheets.
- Payload asset-kind mapping from SL asset types
  (texture 0, landmark 3, clothing 5 / body part 13
  wearable, object 6; everything else other).
- 3 XCTest cases; pbxproj entries
  `A1B2C3D4E5F703A1`–`A4`.

Catch-up G-702-1 remainder: world viewport and chat
drop hosts with rez/wear/share verb wiring and RLVa
state, drop-zone overlay, Pencil hover reticle and
squeeze host, Xcode/VoiceOver proof. G-701-1 remainder
and G-699-1 remain queued.

UNVERIFIED-ON-APPLE: no Xcode on this VM.
