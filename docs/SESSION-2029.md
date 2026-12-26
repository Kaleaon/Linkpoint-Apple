# Session 2029 - IM compose search async policy

Android head 59c54e30 (one CI exec-bit commit since
a31a74ae, no contract); Apple head b5bf1158, CI
pending x3 (d1ba8c5f all cancelled). Taken: queued
Android 9d37cbb7, skeleton loading and timeout retry
for IM resident search, plus its ResidentPicker pure
helpers. iOS had AsyncLoadState and the grid-search
resolver (cycle 571) but no IM-compose arm, skeleton
presentation, or monogram/exclusion helpers.

Landed ImComposeSearchAsyncPolicy in
AsyncStateFeedbackPolicy.swift: async-results gate
(SEARCH tab, no UUID fallback, trimmed query >= 2),
PEOPLE resolution with Idle folded to Empty (no
short-query prompt flash during debounce/offline),
presentation verdict (skeleton / loaded list / empty
no-results / timeout retry), retry verdict (clear
status then searchPeople(trimmed) when connected,
reconnecting message as error when not), message keys
and the im_compose_search identifier prefix,
order-preserving exclusion filter, and 1-2 character
uppercase monogram initials. XCTest covers gate,
idle fold, skeleton/timeout/loaded/empty, cross-tab
snapshot, retry, exclusion and monogram.

Owed: IM compose sheet host wiring (skeleton card
list view, timeout card, retry action), localisation
keys in catalog, hudDisabledContainer producer + HUD
chip host, frosted host + liquid-glass envelope
producer, wearable/icon-registry/banner/settings
queued, compact hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode here).
