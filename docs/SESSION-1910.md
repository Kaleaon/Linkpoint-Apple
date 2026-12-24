# Session 1910 -- luminance-bump disallowed diffuse set pin

CI 83876818 Lint + Swift Lint completed/failure
(standing), Appetize queued; 324ddab0 all failure
standing. Android 74799b29..850a96bb ahead 2:
23aeefa6 pins the luminance-bump disallowed diffuse
set on both Android renderers (test-only), 850a96bb
is gates/lint churn with no iOS contract.

Android 23aeefa6: isDisallowedLuminanceBumpDiffuseId
refuses null / BoM / IMG_INVISIBLE / IMG_TRANSPARENT;
blank and default-avatar are real fetchable textures
whose luminance bump stays allowed, pinned on both
the GLES and Filament caches so the sets cannot drift.

iOS audit at 83876818: the predicate already matches
(nullId / isBomSentinel / isInvisibleTexture, cycle
997 + session 1868) and transparent was pinned at
predicate level in the 1868 split-specular test, but
the luminance cache loop omitted transparent and
nothing pinned the blank/default-avatar allowance --
exactly the drift Android just closed.

Landed: testLuminanceBumpRefusesNullBomInvisible997
gains transparent predicate + cache-refusal (no
lookup, no entry, both brightness/darkness), blank
(FaceAppearance.blankId) and default-avatar
predicate-false plus cache resolve/cache/lookup
order; LegacySurfaceMaterial comment names the
allowance. No behaviour change -- pin only.

Mac luminance-bump seam owed at the staged gate
(staged-only). UNVERIFIED-ON-APPLE (no Xcode here).
