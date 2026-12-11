# Pose / rigged-skinning unify — iOS mirror of Android PR #112 (ea17f1bc)

Mirror cycle 454, iOS leg, STAGED behind s896. Target read
exactly via PAT gh_file.py at merge ea17f1bc7adc0f76b8274e2ca9ba13510a8869eb
and first parent 67ab41c5, diffed locally (5 files +412/-630).
Apple proof pending — no Xcode, UNVERIFIED-ON-APPLE, unwired.
Base untouched (U-67); mac repo untouched (translation, not copy).

## What Android PR112 did

- AvatarRenderer.kt +89/-506: deletes its duplicate pose state
  machine (AvatarState/AnimeshState/processAvatar/processAnimesh/
  stepAnimations/joint-override maps) and delegates to the one
  shared/SharedAvatarPoseCoordinator GLES already used.
  Unified buildRiggedFaces(owner,isAnimesh,...) and
  reskinRiggedIfNeeded(owner,isAnimesh,...) replace the
  attachment/Animesh pairs; resolveRiggedPose clamps Animesh
  fallback scaleZ to 0.5..3 (avatar unclamped); JellyDoll guard
  on avatar reskin.
- SharedAvatarPoseCoordinator.kt +19/-2: selfPoserOverrides
  moves in — setter dirties all avatar states only on change;
  applied self-only (`if (isSelf)`) in frame-0 creation and
  steady-state computePose(poserOverrides:). Animesh tracking
  filtered to sculpt.kind == MESH (non-mesh neither tracked
  nor seen).
- GlesWorldRenderer.kt +29/-13: avatarPoseState setter forwards
  changes to avatarTracker.selfPoserOverrides =
  AvatarPoser.toQuaternionMap(value) (Poser previously did
  nothing on GLES); stepDynamicGeometry rigged reskin unified
  into reskinRiggedIfNeeded with JellyDoll guard (new on GLES).
- WorldRenderer.kt +118/-109: buildRiggedOrStaticMeshDrawn
  unifies attachment/Animesh mesh setup (isAnimesh =
  ownerAvatar==null; poseOwner/fallbackScale; Animesh suppresses
  isSelfAttachment/attachmentPointName; boneCount = joints only
  if GPU else 0; prioritize = progressive && (owner==self ||
  dist < 48); static fallback same suppression);
  reskinRiggedIfWithinDistance unifies distance gate
  (d2 <= gpu/cpu limit, inclusive).
- FilamentSharedCoreTest.kt +157: 3 tests — poser self-only +
  dirty + same-map no-op + frame-0; mesh-Animesh filter +
  JellyDoll tracking; source-shape unify assertions.

## Credited overlap (not re-mirrored)

- Cycle-429 GpuSkinningPolicy: variant eligibility, 1...255
  gate, compaction, cache keys. PR112 changes none of it.
- iOS RenderBackendSelector AvatarPoseCoordinator: already one
  coordinator for full/reduced Metal — Android's duplication
  never existed here. Poser.swift PoserQuat/rotationDelta.

## iOS translation / gaps staged

PoseRiggedUnifyPolicy.swift: SelfPoserOverrides store
(dirty-on-change, self-only), poser forwarding change gate,
mesh-only Animesh filter, unified rigged-build + static
suppression + prioritize(48), fallback-scale clamp, unified
reskin decision (skin/state/jellydoll/revision/GPU-palette/
CPU face-count), inclusive distance gate. Both Metal tiers
consume the one policy (Filament+GLES analogue); touch/
single-window/safe areas bind at Poser view layer.

## Catch-ups

- G-454-1: landing behind s896 (queue ...453 -> 454).
- G-454-2: wire into AvatarPoseCoordinator (selfPoserOverrides
  + Animesh states) and renderer leg when avatar surface lands;
  PoserView -> coordinator forwarding.
- G-454-3: Xcode/on-device proof.
