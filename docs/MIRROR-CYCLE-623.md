# Mirror cycle 623 (iOS leg)

Origin 58538e2a..9984e75e = 1 commit (s1313, no PR): Appetize runtime-layer fixes (ChatLog plainText DataRepresentation, coreKeys pin 352, HudOverlayPaddingPreset.none). Verified correct; Appetize 49560443023 on 9984e75e shows those layers past.

Next layer fixed here: MotionAndShadowSharedControlsPolicyTests needles still expected pre-#209 literal headers (MOTION SMOOTHING / RENDER LOOP / Lighting & Shadows) while the views now use LocalizedStringKey headers with .accessibilityAddTraits(.isHeader) intact. Needles updated to the localized forms; assertions unchanged in strength.

Remaining Appetize failures (catch-up): InventoryVerbs unpack unconfirmed, HttpResponseCap timeout x2, GridWebDataStore reconcile, localization Text ratchet 45>35, bulk-latency flake, SwiftFormat, XCFramework iphoneos/visionOS. UNVERIFIED-ON-APPLE (no Xcode).
