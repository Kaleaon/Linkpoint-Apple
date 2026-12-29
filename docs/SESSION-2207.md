# Session 2207 (iOS) - bevel per-field adoption at Linden payment note well

One hundred seventh per-field adoption
of the s2066 text-field bevel host,
eighty-fourth call site of the s2157
AccessibleLabeledTextField bevel opt-in.

Mirror c1240 63351fc0 verified live
head; CI Swift Lint + Lint workflows
queued, Appetize pending at probe.
Android f9a74938..838ae0b6 ahead1
(mirror c1240 ThemedInlineStatusBanner),
no new iOS contract folded.

The payment note well (resident targets
only) takes bevelEnabled true (no
disabled gate on the field itself),
rectangular from pack cornerSmall == 0,
and the pack cornerSmall floored at 8pt
or 0 rectangular; linkpointTheme
environment already present on
LindenPaymentView from c1240. Host on
the field control, caption outside;
s2063 gate keeps non-skeuomorph packs
unchanged (host nil on shipped packs,
G-544-1). Label, binding, identifier,
rounded-border style, focus and
sanitising onChange untouched.
AccessibleStatusBanner sites in file: 0.
iOS parameters: touch, single-window
sheet, safe areas and
lifecycle/entitlements unchanged;
translated, never copied from macOS.

XCTest x2 pins the fractional
above-floor (184.75 passthrough) and
below-floor (1.5 -> 8) corner arms and
the enabled state resolving a rimless
sunken dark plan at corner 184.

Census: opt-in call sites in file 1 -> 2
(83 -> 84 overall); unadopted in file:
history search.
UNVERIFIED-ON-APPLE (no Xcode here;
replica + balance checks only).
Next: CI of this head, bevel history
search sibling (108th/85th), tonal,
on-device.
Mac seam owed at gate: bevel fields x107 +
prior queued seams, staged-only.
