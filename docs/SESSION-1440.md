# Session 1440 — c705 SwiftFormat conformance

CI on cycle-705 head `24e656b0`: Lint
50035417351 SUCCESS; Swift Lint & Format
50035417361 FAILURE at the SwiftFormat step —
sole rule `indent`, WorldViewportHostView.swift
552-680, every line after the `#if os(iOS)` block
inside the `hostLifecycle` modifier chain.
Appetize 50035417079 pending; 2ffeeeb0 lints
SUCCESS, Appetize in progress; 4768984d lints
SUCCESS, Appetize cancelled; d6b242c1/c7091990/
d8f227d6 Appetize FAILURE (known layers).

Fix, semantics unchanged: no `#if` inside a
modifier chain. The iOS drop destination plus
targeted overlay move behind one unconditional
`cockpitWorldDropHost(isTargeted:onDrop:)`
modifier in CockpitDragDropHost.swift — inert
(`self`) off iOS, platform branch inside the
function body. `worldDropTargeted` state and
`handleWorldDrop` become unconditional (the
handler is referenced by the closure on every
platform; only the destination is iOS-only).
World drop behaviour is exactly cycle 705's:
policy routing against live RLVa restrictions,
rez/wear verbs, texture rejected.

Apple-internal CI conformance, nothing to
mirror. UNVERIFIED-ON-APPLE.
