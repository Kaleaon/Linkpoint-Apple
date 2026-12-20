# Session 1663

CI audit: Android unchanged at 54183e81. Apple
d46d0b95 simulator FAILURE root-caused from the job
log: testEveryPluralVariantCarriesNumericalSpecifier
(and the catalog-parity test sharing the assertion)
required the literal substring %lld, rejecting the
positional %1$lld that s1662's five announce_new_*
plurals carry (145 variants) because string
arguments follow the count (%2$@ sender, %3$@ body).
AppLocalization.plural already documents and formats
%lld / %1$lld. Both assertions now accept either;
a replica over the catalog checks every plural
variant carries one of the two.

Guardrails FAILURE root-caused: localization lint
PASSED, then cross-file parity — PickerFilter
GenerationPolicy.swift is in reachability-allowlist
(s1656, ceiling 18, ui_wiring_pending) but missing
from policy-reachability-baseline (max 17). Baseline
now carries the same deferred entry (max 18),
matching s1656's recorded decision; the picker still
filters synchronously, no fake call site.

Still failing, not this chunk: visionOS vtool
"not enough space to hold load commands" (queued),
strict SwiftFormat/SwiftLint mass wrapArguments,
ShellCheck. macOS/device builds were still in
progress at audit; e04c31d checks barely started.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance
via vectors.py import, catalog plural replica,
baseline/allowlist parity asserted in-script.
