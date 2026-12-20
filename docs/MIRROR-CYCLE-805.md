# Mirror cycle 805 (iOS) — Land/Estate Experiences tab

Android 35fa92dd + 3c05d62f (shared Experiences tabs, queued c804)
mirrored as a bounded first iOS slice. Apple 9555a89a..6b98e27e
(f231ba7f chat-history wiring, 6b98e27e c804 chat-log labels) is
iOS-origin; newest Android 69c54c16 grid-splash endpoint labels
have no iOS grid-info endpoint surface and stay queued (no unwired
keys).

Landed: `LandExperiencesPolicy` (parcel Allowed/Blocked with
ParcelAccessList flags 8/16, estate Key/Allowed/Blocked, dedupe,
unsupported/loading/lists presentation, UUID add validation,
add/remove), a wired Experiences section in the parcel sheet
presenting the unsupported state (iOS has no RegionExperiences /
FindExperienceByName capability wiring yet — never fake lists),
18 label keys x11 verbatim Android, 7 XCTest.

Queued: RegionExperiences/FindExperienceByName caps + LLSD parse,
GetExperienceInfo enrichment, search/add/remove mutation UI,
estate-admin surface, grid-splash endpoint labels, on-device.
UNVERIFIED-ON-APPLE (no Xcode).
