// Killer Frost water prims — render-target pass scaffold (mirror cycle 117;
// Linkpoint-Android remote main
// 9ec76b8764c92d125aded992f11fd2628753b171, tree
// a36a4d0c2065b53e39a35979d047789099987372, parent
// 738b1860b69ba1c8903ce0e9b801bb9ae8277caf, committed
// 2026-12-03T22:59:31Z = 16:59:31 CST; trunk
// WaterRenderLayers.kt, blob
// e2912daaafea9fe03c5c5bd0703e7198f0208895, 2,947 bytes;
// WaterRenderLayersTest.kt, blob
// 6e9c7e9c17961f497098e1369a1f3ba41686219e, 2,122 bytes,
// exactly 10 @Test methods.)
//
// The Filament layer assignment for the water render-target
// pass (studio-plan water prims, Phase 5 track, step (c)+(d)),
// in pure Swift — no Filament, no UIKit — so the assignment
// is pinned by the transliterated test vectors (vectors.py,
// R34) and the Filament-on-Metal view has pinned constants
// to pass to its builders. This cycle wires it in
// (WaterPrimRenderer.swift carries the water-only mask on
// the prim surface + wall draw commands; the RefractionPass
// in RefractionPass.swift is the second View).
//
// The trunk's layer rule (WaterRenderLayers.kt, pinned
// verbatim — Filament layers are an 8-bit mask; a
// renderable defaults to layer 0 only (mask 0x01 —
// RenderableManager.h: "By default, this is 0x1") and a
// View shows only layer 0 by default (View.h: "By default,
// only layer 0 (bitmask 0x01) is visible")):
// - water lives on bit 1; no other layer is assigned yet,
//   so bit 1 is free for the whole water set (region water,
//   prim-water surfaces and finite-box walls);
// - the main View shows layer 0 + the water layer
//   (MAIN_VIEW_LAYERS = 0x03);
// - the refraction View shows layer 0 only
//   (REFRACTION_VIEW_LAYERS = 0x01), so the offscreen
//   target holds the scene behind the water;
// - moving an entity onto the water layer replaces bits
//   0–1 with WATER_LAYER_VALUES (0x02) and keeps every
//   higher bit (waterOnlyLayerMask);
// - the underwater variant swaps material instances on
//   the same surface entity, so it needs no separate
//   layer.
//
// Scope: the layer assignment changes no pixel by itself —
// the screen-sample readback wiring is NOT in the trunk
// commit (next chunk), and no shader samples the pass
// texture yet. The mask is the contract the pass
// implements. No Filament entity exists on iOS yet — pure
// model + command seam, labelled so.

import Foundation

/// The Filament layer assignment for the water
/// render-target pass (spec §6 water; Phase 5 track,
/// step (c)+(d)) — the Swift mirror of the trunk
/// `WaterRenderLayers`.
enum WaterRenderLayers {

    /// Bit index of the water layer.
    static let waterLayer = 1

    /// Mask with only the water bit set.
    static let waterLayerMask = 0x02

    /// Mask with only the default layer (layer 0) set.
    static let defaultLayerMask = 0x01

    /// Layers the main View shows: default + water.
    static let mainViewLayers = defaultLayerMask | waterLayerMask // 0x03

    /// Layers the refraction View shows: default only —
    /// water excluded.
    static let refractionViewLayers = defaultLayerMask // 0x01

    /// The `select` argument for the renderable builder's
    /// layer mask when moving an entity onto the water
    /// layer: bits 0 and 1 are the ones this pass owns,
    /// everything above bit 1 is left alone.
    static let waterLayerSelect = defaultLayerMask | waterLayerMask // 0x03

    /// The `values` argument paired with
    /// `waterLayerSelect`: bit 1 set, bit 0 clear — the
    /// entity ends up on the water layer only.
    static let waterLayerValues = waterLayerMask // 0x02

    /// The renderable mask that results from moving `mask`
    /// onto the water layer only: bits 0–1 are replaced by
    /// `waterLayerValues`, all higher bits are kept. A
    /// default renderable (0x01) becomes 0x02.
    static func waterOnlyLayerMask(_ mask: Int) -> Int {
        (mask & ~waterLayerSelect) | waterLayerValues
    }

    /// True when `mask` has the water bit set.
    static func isOnWaterLayer(_ mask: Int) -> Bool {
        mask & waterLayerMask != 0
    }

    /// True when a View showing `visibleLayers` renders
    /// the water layer.
    static func waterVisible(_ visibleLayers: Int) -> Bool {
        visibleLayers & waterLayerMask != 0
    }
}
