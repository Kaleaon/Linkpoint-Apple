# Mirror cycle 596 — iOS leg: per-grid WebView storage isolation

Target: Android PR #848 (merge `812c75c9`, Android head `e8f0f2a6`) —
`GridWebViewStorageManager` binds each grid's WebViews to an AndroidX
WebKit multi-profile store `grid_<gridCacheKey>`, defers profile
deletion while a WebView is live, clears only the target grid's profile,
and purges the shared default store on grid switches when multi-profile
is unavailable.

## iOS translation (own parameters, not a copy)

New `Linkpoint/GridWebDataStorePolicy.swift` (pure Foundation) +
`LinkpointTests/GridWebDataStorePolicyTests.swift`:

- **Identified persistent stores (iOS 17+):** each grid gets a
  `WKWebsiteDataStore(identifier:)` whose UUID is derived
  deterministically from the sanitized grid key (SHA-256 over
  `linkpoint.ios.grid-web-store.v1:<key>`, version/variant bits set).
  Same grid reopens the same store across launches; cookies, DOM
  storage, IndexedDB, service workers and caches cannot cross grids.
  The store is planned for the `WKWebViewConfiguration` **before** the
  web view is created — iOS cannot rebind a store afterwards.
- **Key sanitization mirrors base `GridCacheKey.sanitize`** exactly
  (blank to `default`, `mock` to `local`, presets, strictly-safe
  segments, unsafe inputs to `<slug>-<16 hex SHA-256("key:<input>")>`),
  so grid namespaces agree across platforms. Profile names keep
  Android's `grid_<key>` spelling for support/log parity.
- **Fallback is ephemeral, never shared:** pre-iOS 17 or identified-store
  failure binds `WKWebsiteDataStore.nonPersistent()`. Android's fallback
  purges the shared default store on each grid switch, leaving a race
  window; an ephemeral store has nothing to leak. The legacy default
  store (pre-isolation builds) is purged exactly once.
- **Sensitive purposes are always ephemeral:** account-creation and
  legal-document sheets never touch a grid store, so join-page
  credentials cannot persist. (Existing `AccountCreationView` still
  uses a default configuration — wiring is G-596-1.)
- **Lifecycle:** live views tracked by opaque id; clear/delete of a
  grid clears all website-data types now and defers store deletion
  (`WKWebsiteDataStore.remove(forIdentifier:)`) until the last live
  view detaches; re-attach cancels a pending delete; moving a view id
  to another grid detaches it from the old grid first. Grid switches
  preserve every grid's store in both modes. Scene backgrounding
  flushes cookies for live grids; memory warnings drop only memory
  caches. Orphan reconciliation deletes only registry-known,
  pending-delete, non-live stores — foreign identifiers reported by
  `fetchAllDataStoreIdentifiers` are never touched.
- **Bounds fail closed:** 32 tracked views / 64 known grids; overflow
  rejects the attach rather than loading in a shared store.

## Android defects not copied

- `setProfile` failure is logged and the page loads in the **shared
  default profile** (fail-open). iOS: bind failure downgrades to an
  ephemeral store and flips the mode.
- `attachWebView` is documented main-thread-only but not enforced;
  other entry points hop threads inconsistently. iOS: the registry
  only plans actions; the wiring layer executes on the main actor.
- One WebView can be tracked under two profiles if re-attached with a
  different key, and `detachWebView` guesses the fallback bucket when
  the key mismatches. iOS: a view id belongs to exactly one grid.
- `isGridProfileName` accepts any `grid_*` string. iOS requires a
  strictly-safe remainder this policy could have minted.
- Fallback purge-on-switch destroys the previous grid's session every
  switch and still races loads. iOS ephemeral stores need no purge.

## Verification

- `swift_balance` via `vectors.py` import: `([], 0)` x2.
- Python replica: sanitize/hash/UUID pins match (agni store
  `29D3C879-559F-58FF-803A-5DCD833DDF82`).
- **UNVERIFIED-ON-APPLE** — no Xcode in the mirror sandbox; policy
  only, no live wiring yet. Appetize/on-device proof owed.

## Catch-up

- G-596-1: live wiring — shared-media/places/splash web views and
  `AccountCreationView` bind stores via this policy; persist known
  grid keys; execute planned actions on the main actor.
- G-596-2: Xcode/Appetize build + on-device two-grid cookie-isolation
  check (sign in on one grid, confirm the other grid's page is clean).
- Base note: `GridCacheKey` already lives in Android core; if it moves
  to linkpoint-base commonMain, iOS should consume it from there
  instead of mirroring `sanitize` (U-67 pattern).
