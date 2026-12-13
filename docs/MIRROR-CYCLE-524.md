# Mirror cycle 524 — iOS — Android PR #359 ThemedTextField errorMessage

Landed in the cycle-524 iOS leg (2026-12-13) after the Apple
session lock cleared (s1176 complete ~03:20 CST, which landed
the staged c521/c522 queue at aa4b0b7a). This slice was the
PR #359 catch-up queued since cycle 523; it was never staged
before this leg. Policy only, UNVERIFIED-ON-APPLE, Appetize
owed.

PR #359: merge 0f22728e2e18968f51ffc98b3bbe05e2b630a98f
(parents 1adc38c3ebf3a47c5223740012cf4d35113b436c +
ed5033764d0f984c0a0815eb844c86f1c0acadc3, 13 files +272/-32),
read exactly via PAT gh.py (GH_LIMIT=1000000); shipped
Android v2.0.0.433. ThemedControls.kt +22/-3 adds
errorMessage (default nil): effectiveIsError =
isError || non-blank message, accessibility error semantics
via the pre-existing linkpointFieldError, and a polite
live-region supporting text rendered only when the caller
gave no supportingText (caller supporting wins). 11 call
sites in 7 files wired (bug-report endpoint, Build Studio
legacy-texture/PBR base-material/PBR texture-slot UUIDs,
cache limit, MCP URL x2, contact editor, RLVa trusted-owner
UUID, display-name with server error preferred, custom
stream URL). Cache-limit errors localized as
settings_cache_limit_error_gb/_mb (0.25-100 GB /
256-102400 MB). Guardrail test: validated isError sites
must carry errorMessage or linkpointFieldError; literal
isError=false exempt. The stray NativeBufferPool nanoClock
slice in the same merge is mirrored by the other cycle-524
legs, not here.

iOS slice: `ThemedTextFieldErrorPolicy` pure decision
surface + 12 XCTest. Touch parameters: 44pt floor, icon +
text (never colour-only), supporting text under the field
inside the safe area, Dynamic Type friendly, no
announcement into a dismissed sheet. No prior iOS
ThemedTextField errorMessage policy existed (grep).

Defects in the origin not copied: (1) colour-only isError
still possible at runtime (guardrail is test-time only) —
here an explicit missingErrorMessage flag plus error icon;
(2) regex source scanner — here typed call-site descriptors;
(3) double-announce (polite supporting text + error
semantics + sites' own polite text) — here exactly one
polite announcement per distinct message, deduped, with
the accessibility error value kept for focus revisit;
(4) English cache range hint left hardcoded — here a
localized settings_cache_limit_range_hint key.

Catch-up: G-524-1 live wiring (SwiftUI themed field binds
Decision, error icon, VoiceOver post on politeOnce,
Localizable entries for the three cache keys, 11 site
bindings); G-524-2 Appetize verdict on the landing head.
Policy-only, no live wiring claimed. Disk 64 GB.
