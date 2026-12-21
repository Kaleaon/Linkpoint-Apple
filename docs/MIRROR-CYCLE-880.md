# Mirror cycle 880 (iOS) - mouselook self-pick filter

Apple 05abd577..6333a2b1 is s1716 alone (contents
picker type labels, iOS-origin): contract out, nothing
to mirror in. Session 1717 landed Android 1eea9094
world-map accessibility i18n (4f373442) while this leg
ran; not duplicated.

Mirrored instead Android 0c33d354 (in
2355fcb4..1eea9094): SharedViewportPickCoordinator
.effectiveIgnoreLocalId filters self picking by camera
mode. Outside mouselook the self avatar and worn body
attachments stay pickable; in mouselook they are ignored
under HIDE_ALL / HIDE_HEAD_ONLY and pickable under
SHOW_ALL. iOS world picking (BaseWorldRenderEngine
.pickObject -> WorldSceneRayPicker.pickPrim) had no self
filter at all, so the touch-mouselook centre ray could
hit the user's own avatar / worn linkset instead of the
world behind it.

SelfPickFilterPolicy mirrors effectiveIgnoreLocalId
exactly and computes the excluded set as the self
avatar plus descendant prims (Android WorldPicker skips
attachment roots parented to the ignored avatar).
pickObject applies it to world prims only; HUD picks
and terrain / double-tap landing picks are separate
paths, unchanged. iOS has no mouselook self-visibility
setting surface yet, so the host passes Android's
provider default (.hideAll); MouselookSelfVisibility is
the seam that setting will bind, and SHOW_ALL /
HIDE_HEAD_ONLY are policy-covered but not user-selectable
yet, disclosed not faked. HIDE_HEAD_ONLY label filtering
landed in c879 (05abd577) is a separate surface.

UNVERIFIED-ON-APPLE (no Xcode here).
