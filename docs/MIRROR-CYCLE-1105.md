# Mirror cycle 1105 (iOS) - Region-debug reserve

Android c1376e30..e306e79c ahead 1: e306e79c
raises the region debug console
compactBodyHeaderReserve 56dp -> 124dp, matching
ChatEmojiPickerSheet's EMOJI_PICKER_HEADER_RESERVE.
At 56dp the fixed body content above the
transcript (48dp quick chips, list spacing, panel
body padding, optional unavailable banner) already
exceeded the reserve, so chrome only unpinned
under a 128dp body and the transcript crushed to
63/67/46dp -- below the 72dp primary-scroll
minimum -- on small / IME-open viewports.

iOS audit at b7f8f7ff (s2009 dialog-footer origin,
not duplicated): CompactChromeScrollContractPolicy
carried the c1100 56pt regionDebugHeaderReservePt;
no region-debug console host exists yet. Landed:
reserve 124pt (effective threshold 128 -> 196pt),
comments updated at both reserve sites, threshold
test updated, new pin test that the region-debug
reserve equals the emoji reserve. The s2005
unified transcript height (120 clamped, floored
72) is what the unpinned branch then takes.

Owed: region-debug console host declaring the
reserve, emoji sheet host, adaptive-container
host wiring, phototools footer compactSpacing
(15db9287), ThemedDialog host + terrain/snapshot/
presets chips, LiquidGlass book/compact producers
+ shell host, segmented/slider/IM/Frutiger/
minimap hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM;
balance + replica only).
