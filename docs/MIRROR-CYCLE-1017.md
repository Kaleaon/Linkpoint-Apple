# Mirror cycle 1017 (iOS leg)

Apple 410c6c72..641417c6 is session 1891 (gesture
step-execution host), iOS-origin, not duplicated.
CI 641417c6 pending x3 at leg start.

Android 4a689822..347099e9 (347099e9, ChangeThumbnail
non-outfit BoM sentinel skip) is already covered on
iOS: InventoryThumbnailPreviewView and
ChangeThumbnailSheetView.currentThumbnailId both run
LlsdXmlCodec.normalizeThumbnailId (BoM masked since
s1880), and hasAnyThumbnail derives from
currentThumbnailId, so all three Android sites
(preview, current, clear/has) already refuse BoM.
No duplicate landed. Android head moved to ae5f909a
during the leg (Settings section extraction refactor,
owed next audit, not folded in).

Chunk taken from the queued gesture lane: the s1891
host had no play entry point - playGesture /
playGestureAsset delegated to unwired bridge handlers
and returned false. Now the bridge handler keeps
precedence when wired; otherwise, when connected with
a fetchable (non-sentinel) asset id, the store fetches
the gesture asset (ViewerAsset, s1872 sentinel refusal
in front), caches metadata under the item+asset guard,
and executes its steps through GestureStepExecutionHost
(Android playGestureItem load-then-execute). The async
playGestureAsset(assetId:itemId:) reports false on
sentinel, disconnected, fetch/parse failure, or
cancellation. Owed: lift the gestures-enabled toggle
from the sheet into the store so the fallback honours
it (today the gate lives with the sheet/bridge), and
session sink wiring (AgentAnimation / SoundTrigger /
ChatFromViewer senders, preview UI). UNVERIFIED-ON-APPLE.
