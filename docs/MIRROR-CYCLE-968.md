# Mirror cycle 968 (iOS): flush-gated texture eviction

Apple e9abb11b..7eaab05f is s1831's default bounded
notecard download (iOS-origin, verified, not duplicated;
s1832 landmark default 79d22995 on top). Android
30008855..1eb1ca12 is a 140-commit Stitch train whose
head merge, PR #3702, carries a genuine contract:
Build Studio texture eviction (`evictUnreferenced` /
`enforceTierCap`) now checks the Filament
`flushAndWait` result -- on timeout it defers the whole
eviction, returning 0 with resident textures and
accounting preserved, and a later retry succeeds;
an empty eviction set returns before flushing.

iOS translation (`GpuTextureStore`, TextureEviction.swift):
flush-gated overloads of both triggers --
`evictAllUnusedThisFrame(flushAndWait:)` (unreferenced)
and `evictFor(incomingBytes:flushAndWait:)` (budget).
No victims / within budget never flushes; `false`
defers with accounting untouched; `true` evicts in the
existing LRU order and returns ids for the caller to
destroy. The ungated memory-warning path is unchanged:
OS memory pressure outranks deferral there. The bounded
flush itself is the caller's (SwapChainLifecycle's
1.2 s surface-destroy budget is the existing iOS value);
wiring the renderer destroy loop to the gated form is
the owed caller slice.

One XCTest pins deferral, preserved accounting, retry
order, no-flush-when-empty, and the budget trigger.
UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror out:
mac equivalent at gate; script-source handler default,
deselect verb/signal, local-texture promotion owed.
