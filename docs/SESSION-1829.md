# Session 1829 (iOS) — decode eviction / cache poisoning

Android 13c99ecc slice, following s1826 redirect, s1827
404/410 tombstone, s1828 grid toggles, c965 TLS transport.

- `DiskByteCache.removeKeys` (new; iOS had no per-key
  eviction at all): detaches index entries under the lock,
  deletes files outside it, tolerates duplicate/unknown
  keys, deletes orphan files, and evicts even while the
  bucket is disabled so poison cannot resurface on
  re-enable. A cycle-120 background write already queued
  can still land after eviction — callers evict after the
  failed decode, when no write is pending (disclosed).
- `CapabilityAssetDecodePolicy`: raw bytes persist only
  after successful decode; disk-sourced decode failure
  evicts and refetches once when a capability is
  available, else evicts and surfaces the error;
  download-sourced failure evicts without persisting;
  cancellation never evicts.
- One XCTest covering the policy table plus a real
  temp-directory DiskByteCache eviction.

iOS still has no CapabilityAssetCache production caller
(asset fetch lives behind the base bridge), so no live
fetch path is claimed. UNVERIFIED-ON-APPLE (Linux VM, no
Xcode); CI pending. Still owed: ATS cleartext scoped
route, deselect verb/signal, local-texture promotion,
on-device. Mirror out: mac equivalent at gate.
