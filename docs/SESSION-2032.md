# Session 2032 (iOS) - IM search never claims an unsearched query

Android c38e4d25 fixed resolveImComposeSearchLoadState folding
Idle to Empty and ignoring whether the stored search describes
the typed query: during the 250 ms debounce (or offline, where
no search fires) the sheet flashed a false no-results claim,
and a stale PEOPLE timeout/rows could render for edited text
with retry searching the edited query. Apple head at session
start was 896032d9 (mirror cycle 1121 Groups navigation over
s2031 floater drag elevation); the c1120 guard layer showed a
skeleton for stale state but had no offline-unavailable arm
and the snapshot stored no query to compare against.

Landed in Linkpoint/AsyncStateFeedbackPolicy.swift:
GridSearchSnapshot571 gains a stored trimmed query (default
empty, set by startingSearch(queryID:query:), existing call
sites unchanged); ImComposeSearchAsyncPolicy.resolveCurrentQuery
implements the Android rule exactly -- only a PEOPLE search
whose stored query equals the trimmed typed query may claim
loaded/empty/timed-out, otherwise connected is loading while
the debounced search is pending and offline is empty carrying
the unavailable message key (default
shell_reconnecting_action_unavailable), with Idle on the
current query resolving the same way. Presentation gains an
unavailable case so an offline empty never renders as
emptyNoResults. XCTest mirrors the Android
ImComposeResidentPickerTest cases (edited query, other tab,
matching timeout/empty/loaded, idle, stored-query trim).

Owed: IM compose sheet host consuming resolveCurrentQuery +
catalog keys, wearable tint ec6e03d8, self-update cancellable
8041a326, floater/liquid-glass/HUD/frosted/compact hosts,
on-device. UNVERIFIED-ON-APPLE (no Xcode on the Linux VM).
