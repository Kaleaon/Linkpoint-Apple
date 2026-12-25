# Session 1916: remaining official texture-index pins

Android 72a95b9d..fc6406bf ahead1: fc6406bf "Pin
remaining ETextureIndex and EBakedTextureIndex
values" (test-only). CI ab6cd235 pending x3;
910fcfff Lint failure standing, Swift Lint
cancelled, Appetize queued.

iOS audit at ab6cd235: registry already pinned
socks/jacket/gloves/undershirt/underpants, tattoo
and universal TE ranges, the alpha mask set, baked
wire order, and 0...44 coverage -- but shoes (7),
the per-region alpha/tattoo/universal baked-channel
association (universal skirt/hair/eyes = channels
4/5/3, not TE order), numTextureIndices (45), and
BakedTextureChannel raw values 0...10 were only
symbolic, so a swap could pass unnoticed, exactly
the Android gap.

Landed: XCTest
testRemainingOfficialTextureIndexValues1916 pinning
(teIndex, kind, bakedIndex) triples for all 26
remaining wearable slots, numTextureIndices == 45,
and channel rawValues == 0...10 (head/skirt/hair/
aux3 named); numTextureIndices comment names the
official NUM_INDICES. UNVERIFIED-ON-APPLE (no
Xcode here).
