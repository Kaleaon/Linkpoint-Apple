# Mirror cycle 1240 (iOS) - bevel per-field adoption at Linden payment custom-amount well

One hundred sixth per-field adoption of
the s2066 text-field bevel host,
eighty-third call site of the s2157
AccessibleLabeledTextField bevel opt-in.

s2206 4757acbb verified live head; CI
Lint workflows failure, Appetize pending,
Swift Lint in progress at probe.
Android 2f774bf3..f9a74938 ahead1
(shard-0 source-pin alignment, test-only),
no new iOS contract folded. Census:
139 labeled call sites, 82 opt-in +
host-modifier adoptions before this
cycle, 55 unadopted; next file in census
order with an unadopted field is
LindenPaymentModal (Experiences search
already host-modifier adopted s2149).

The custom-amount well takes bevelEnabled
true (no disabled gate on the field
itself), rectangular from pack
cornerSmall == 0, and the pack
cornerSmall floored at 8pt or 0
rectangular; linkpointTheme environment
added to LindenPaymentView. Host on the
field control, caption outside; s2063
gate keeps non-skeuomorph packs unchanged
(host nil on shipped packs, G-544-1).
Label, binding, hint, identifier,
keyboard, rounded-border style, focus
and sanitising onChange untouched.
AccessibleStatusBanner sites in file: 0.
iOS parameters: touch, single-window
sheet, safe areas and
lifecycle/entitlements unchanged;
translated, never copied from macOS.

XCTest x2 pins the fractional above-floor
(182.75 passthrough) and below-floor
(3.25 -> 8) corner arms and the enabled
state resolving a rimless sunken light
plan at corner 182.

Census: opt-in call sites in file 0 -> 1
(82 -> 83 overall); unadopted in file:
payment note, history search.
UNVERIFIED-ON-APPLE (no Xcode here;
replica + balance checks only).
Next: CI of this head, bevel payment-note
sibling (107th/84th), tonal, on-device.
Mac seam owed at gate: bevel fields x106 +
prior queued seams, staged-only.
