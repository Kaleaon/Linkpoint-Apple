# Session 2047 (iOS): inventory picker fetch state

Android `dbf052c3` extracted a shared fetch-state holder for
inventory pickers performing single-folder or multi-folder
fetches, with an error banner and retry. iOS had no
counterpart (`InventoryPickerFetchState` search 0); the
user-facing error classifier already existed
(`LocalizedMessage.swift`, s2016/c1109).

Landed in `InventorySharePickerPolicy.swift`:

- `InventoryPickerFetchState`, a main-actor reference type
  the sheet owns for its scope (switching personal/Library
  root or asset type makes a fresh holder, as Android
  `remember(keys)` does): `isLoading`, `errorMessageKey`,
  monotonic `retryNonce`, `consumeManualRefresh()`,
  `retry()`, `clearError()`, and `clearAll()` (loading and
  error reset, nonce survives -- the RLVa-lock path).
- `runFetch(fallbackKey:block:)`: true on completion, false
  when a non-cancellation error is mapped through the
  classifier to its catalog key (default fallback
  `inventory_share_picker_folder_load_failed`, Android's
  default), cancellation always propagates
  (`CancellationError`, plus `URLError.cancelled` in iOS
  parameters) and surfaces no error, loading resets on
  every path. Typed `URLError`s classify by code; other
  errors by raw message. Only the key is stored -- capability
  URLs, status codes, and host names never reach the state.
- `errorBanner(visible:hasRetryHandler:)`: Android's banner
  verdict -- active error only, never while loading, retry
  control only with a handler.

XCTest x4 with the Android vectors: loading tracked and
error cleared on success, generic/HTTP-503/unresolvable-host
failures map to fallback/server/offline keys (plus the typed
URLError arm), cancellation rethrown with loading reset, and
retry/consume/clear helpers with banner verdicts.

Still owed: host wiring (asset picker, profile texture
picker, estate terrain picker adopt the holder; banner view
with 44pt retry; catalog entry for
`inventory_share_picker_folder_load_failed`), on-device
proof. Mesh/terrain occluder `cb6fda10`/`6b415d96` and RLVa
showinv `8c03489f` remain queued genuine.

UNVERIFIED-ON-APPLE: no Xcode here; swift balance +
replica checks only.
