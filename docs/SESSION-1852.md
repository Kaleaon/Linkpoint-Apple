# Session 1852 (iOS): inventory session navigation history

CI eda45667: Lint completed/failure (standing),
Swift Lint + Appetize pending. Android
fee93dfd..6576d5b6 ahead 1 (icon migration) -- no
iOS contract. This lands the c984 staged inventory
navigation history (Android 4f898232 nav-history
half; the bounded mutation undo/redo coordinator
from that commit remains a separate intake).

- Policy appended to InventoryTabsSharingPolicy.swift
  (no pbxproj change): pure back/forward state,
  capacity 50, record/step/prune/clear, stale-skip
  and moved-path reconcile against InventorySnapshot.
  One amendment to the stage: .inbox resolves
  path-bearing like .all, because the pane's Received
  mode navigates subfolders; .recent/.worn stay
  path-free. 10 XCTest appended.
- Pane wiring (per InventoryPaneView, so dual panes
  keep separate histories): All->.all, Recent->.recent,
  Received->.inbox; .worn has no pane surface and is
  never recorded. Records on folder tap (incl.
  global-search jump), header Up, mode switch, and
  reveal/find-original jumps. Back/forward are 44pt
  header buttons (inventory_nav_back/forward,
  disabled-not-hidden, existing common.back/forward
  strings); stepping assigns mode/path directly so it
  never records itself. Prunes on snapshot revision
  (never against a rootless pre-load snapshot);
  clears on any non-connected lifecycle state
  (disconnect/logout/account switch). Session
  memory only, nothing persisted.

Known limits: filter-tab/category changes and search
queries are not locations; a global-search jump made
from Recent mode records no transition (Recent is
path-free), so Back does not undo it.

Owed: inventory undo/redo coordinator intake,
nested/programmatic marker, menu close hosts (no
SwiftUI signal), deselect verb+signal (base first),
scene adapter hooks, hop-tour, on-device.

UNVERIFIED-ON-APPLE (no Xcode here).

Mirror out: macOS inventory nav-history owed at the
mac gate, in macOS parameters (per-window history,
menu/keyboard back-forward, no touch/safe-area).
