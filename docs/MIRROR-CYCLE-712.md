# Mirror cycle 712 (iOS): destination health badge contract

Android `0b99ce42` ("Add destination health badge from held
map-block data", itself a mirror of Apple c709) plus LayoutPack
descriptor parity. iOS already had the badge (s1446 destination
+ history rows, 120 s freshness, icon + catalog label, never
colour alone). The genuine residue was in how iOS derived the
verdict from held blocks, now aligned to the Android contract
in iOS parameters (touch single-window shell, VoiceOver label
on the row, badge hidden from accessibility as decorative
duplication of the row label):

- Tri-state verdict: access 254 is proven offline, a named
  online block is proven online, water/nonexistent (access
  255 or blank name) is unknown. Before, `isBlockOnline`
  collapsing to a Bool made a named 255 block badge offline.
- History rows key health by the entry's region handle
  (grid coords from the handle, as Android `gridX`/`gridY`);
  name lookup is only the no-handle fallback, so a same-named
  region elsewhere cannot supply the verdict.
- `worldMapBlocksUpdatedAt` resets with the blocks on
  session bind/clear (Android resets its fetch timestamp on
  session clear), and a merge whose blocks were all rejected
  no longer refreshes freshness of older held data.
- Empty destination name never matches a blank-name block.

LayoutPack spacing/aliases were not copied: iOS `spacingUnit`
values are iOS-scaled points, not Android dp (most packs
differ by design), so the five Android dp corrections do not
translate mechanically; alias resolution lives in the shared
look-primitives policy. Recorded as catch-up, not guessed.

Verification: python replica of the verdict/grid contract,
`swift_balance` via vectors.py import, exact-anchor subs,
tree/commit readback. No Xcode in this sandbox —
UNVERIFIED-ON-APPLE. Catch-up: on-device VoiceOver/Dynamic
Type badge rows; G-702-1 texture/landmark, G-693-1 renderer
host, G-694-1 staged-file deletion host, G-701-1
BuyLand/SellLand, burst #1546.
