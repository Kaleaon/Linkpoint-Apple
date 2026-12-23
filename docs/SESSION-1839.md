# Session 1839 — local-texture promotion refusal honesty

CI: 1d410443 Appetize/Lint cancelled, Swift Lint pending;
58f91234 Lint failure standing, Appetize/Swift Lint
cancelled. Apple head moved 1d410443..77c899d1
(linkpoint-base.rev bump + PR #522 merge) before landing.
Android fb0f98ae..e30ab171 ahead130 Stitch train, no iOS
contract taken.

Deselect audit: Android `Messages.objectDeselect`
(Low 111) exists, but the base exposes no ViewerSession
select/deselect verb (only the Wire id), and iOS sends
neither ObjectSelect nor ObjectDeselect — selection is
local-only. An iOS seam without a base verb would be
dead code; the verb belongs in linkpoint-base first.

Gap fixed: `CommerceInventoryStore.promoteLocalTexture`
bumped the revision and evicted the GPU texture even
when the registry refused the promotion (server id in
the synthetic local namespace — entry and bindings stay
live, so the eviction broke a still-bound preview) or
the local id was unknown/already trimmed. It is now a
no-op in both cases. Build Studio only claims the
promoted status when a bound face actually promoted;
an entry trimmed while the upload sheet was open leaves
the texture-apply status as the result.

Still owed: multi-face promotion wire dispatch (only
the sheet's selected face gets ObjectImage today; other
bound faces rebind locally), base select/deselect verb.

UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror out:
macOS promotion-refusal honesty owed at the mac gate.
