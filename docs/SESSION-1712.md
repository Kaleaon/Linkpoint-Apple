# Session 1712 - WorldViewport sale/buy labels i18n

Apple head 1d482220 (mirror c876 parcel-media); CI
1d482220 Lint + Swift Lint completed/failure, Appetize
queued; e5b9e5d2 all three completed/failure (standing
failure class). Android unchanged bafe9bad, no new
contract.

Audited first: regionFlags gateway population is not
wireable from Swift alone - no MapBlockReply dispatch
or map-block snapshot reaches the shell (mergeMapBlock/
mergeMapBlocks have no production caller, G-563-1), so
it stays owed on a base export, not blind-wired. The
c864 DisconnectVoiceClearPlan host wiring likewise
needs the auto-reconnect verdict, which is only known
after backgroundController evaluates relogin; parcel
audio reset + CallKit clear already run in
transitionToRecoverableDisconnected, so no partial
plan application was faked.

Landed the model-layer sale-label remainder instead:
the WorldViewport buy sheet passed the model's English
saleTypeLabel while the docked sheets already passed
ObjectSaleTypeLabels in the in-app locale, and both
pick Buy affordances rendered the model's English
formattedBuyLabel. WorldPickResolvedActions now offers
localizedSaleTypeLabel(labels:) and
localizedBuyLabel(buyWord:) (blank/raw-key/placeholder
buy word degrades to English Buy, English output
byte-identical to formattedBuyLabel, nil when not
showBuy); the buy sheet, pick Buy button, and desktop
context-menu Buy item bind them with
inventory_properties_sale_* (x11, s1687/c870) and
shell.docked.area_buy_action (x11, typed, previously
unused). Model English fields stay as debug/fallback,
as on Android. 3 XCTest.

UNVERIFIED-ON-APPLE (no Xcode here).
