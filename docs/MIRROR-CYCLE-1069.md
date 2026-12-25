# Mirror cycle 1069 (iOS) - exact-token border stroke

Apple 48b65f3b..ba1812c4 is s1960 metadata floor +
s1961 effective font scale, verified already on this
leg (origin work, not duplicated). Android
ae1678ac..a9cd40c9 ahead 1: Aero glass fills routed
through drawGlassRoundRect + guardrail cap ratchets,
explicitly no rendering change -- no iOS contract.
CI ba1812c4: Lint + Swift Lint completed/failure
(standing), Appetize in progress; 11104032 all
failure.

Taken: the ae1678ac remainder, its last arm. The
Pip-Boy chat row calls
`look.borderStroke(..., enforceContrast = false)`;
`resolveInteractiveBorderColor` short-circuits on
enforceContrast=false (and on transparent /
unspecified colours) and returns the exact pinned
token. iOS audit at ba1812c4: the s1957
ChatTranscriptRowBorderPolicy names the exactToken
route, but no generic border-stroke seam existed
(enforceContrast / borderStroke search: no policy;
code-search rate-limited, fetched-file grep used).

Landed: InteractiveBorderStrokePolicy in Theme.swift
(preserve-exact short-circuit, AA-chrome 3.0 clamp
plan, background order extras -> card-contrast ->
panel, clampOpaque default container/extras,
extras-only retry gate) +
ChatTranscriptRowBorderPolicy.enforceContrast(for:)
mapping exactToken -> false, contrastClamped -> true.

Flagged: LinkpointRGB is opaque, so transparent /
unspecified kinds and extra-background normalisation
(drop transparent/zero-alpha/surface-equal extras,
composite translucent extras) stay host-declared;
the actual alpha/lightness clamp math is host work
over ColorContrast helpers. Host call sites (chat
row stroke apply, strip/metadata/effective-scale
hosts) still owed, as are other-files id-derived
identifiers and on-device proof.

UNVERIFIED-ON-APPLE (no Xcode here).
