# Mirror cycle 1135 (iOS): experience-permission error leak fix

Origin Android ad8ddeab..d040b0e0 (ahead 1): d040b0e0
stopped the notification-card experience-permission
actions from presenting raw exception text
(`err.message` / disconnected fallback) and presents
only the localized `core_error_generic` fallback
(UiErrorMappingScanner ceiling 2 -> 1). Apple s2051
07a1dc6a (Brutalist radial HUD) verified intact, not
duplicated.

iOS gap: `ExperienceCacheStore.setAgentPermission`
(the allow/forget/block decision surface) set
`errorMessage = message` on `.unavailable`/`.failed`,
where the gateway message can carry the server
rejection string or `error.localizedDescription`;
the hub and profile sheet rendered it verbatim.

Landed, in iOS parameters: an
`ExperiencePermissionErrorPolicy` whose failure key is
always `core_error_generic` (already in
Localizable.xcstrings, all 11 locales); the store
carries `errorMessageKey` instead of the raw string on
that arm, every `errorMessage = nil` clear also clears
the key so no stale key resurfaces, and the hub /
profile feedback / performAction resolve the key
through the Environment locale (live language
switching; VoiceOver polite status reads the resolved
string). Touch sheet/hub presentation, 44pt controls,
safe areas, lifecycle, and entitlements unchanged.
Success, capability-gone, and not-authorized arms are
unchanged. Other store error arms still present their
existing literals -- catch-up, not folded here.

UNVERIFIED-ON-APPLE (no Xcode on this host); replica +
swift_balance verification, CI pending. Mac
experience-permission seam owed at the staged gate
(c1135 mac stage).
