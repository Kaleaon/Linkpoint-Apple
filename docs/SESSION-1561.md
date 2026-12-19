# Session 1561 — SwiftPM test stale-API clusters (top four)

CI on 9bae9c65: Lint workflows SUCCESS, Swift Lint FAILURE (pre-existing
SwiftFormat), Appetize FAILURE — simulator SwiftPM test compile down to
49 unique Swift errors (from 69; RadarPolarScope and
BuildStudioPrimAndGizmo cleared). This session fixes the four largest
remaining clusters. Test files only; nothing to mirror.
UNVERIFIED-ON-APPLE (Linux sandbox; CI is the compile proof).

- BuildStudioTextureLogicTests (7): TextureEntryFace/defaultTexture/
  faceTextures/rgba/material/media do not exist. Rewritten on production
  FaceAppearance (RGBA float colour, bump/shiny/fullbright, hasMedia/
  texGen) + TextureEntry(defaultFace:faces:) + face(2)/explicitFaces;
  material 0x05 = bump 5, media 0x01 = hasMedia, face-2 material 0x20 =
  fullbright. PBR state rewritten on production BuildStudioPbrEditorState
  (factors + texture ids + hasOverrides, without which the JSON is
  empty); alpha 0.9 emits alphaMode BLEND (not MASK), no doubleSided;
  metallic/roughness/baseColorFactor alpha asserted from
  pbrMetallicRoughness.
- WorldToolsAndMuteListTests (6): ParcelAdminGatewayOutcome has no
  .dispatched (cases sent/notAuthorized/unsupported/failed) — handlers
  return .sent. applyTaskInventory takes [ShoppingTaskItem], not
  TaskInventoryEntry — fixture rebuilt as ShoppingTaskItem with
  typeLabel "Script" and nextOwnerMask 0x8000.
- NotificationCenterPolicyTests (5): no permTriggerAnimation /
  permTakeControls constants (only permDebit/permPrivilegedDebit).
  Questions use the wire bits from the production permissionLabels
  table: 0x0010 Animate Avatar, 0x0004 Take Controls.
- WorldSoundEngineTests (5): SoundPcmCache.clear() (not removeAll);
  controller.lastHrtfHqDirectives (not activeHrtfDirectives) plus
  lastStereoOverflowChannels == 2 for the 10-voice overflow;
  BinauralHrtfMixerPolicy.Route.builtInSpeaker (not .speakers);
  RouteTransition.crossfadeMilliseconds (not durationMilliseconds).

Next: CI verdicts on this commit (49 -> ~26 expected; next
ContactSetsStore 3, then the 2-error files); @shownames audit; base
XCFramework; on-device.
