# Session 2052 (iOS): Experience store raw-error arms

Android head unchanged d040b0e0; CI ba470ff3 (mirror
cycle 1135) pending x3, 07a1dc6a cancelled/queued.
Took the cycle-1135-queued remainder: the other
ExperienceCacheStore arms still assigned raw gateway
failure text to errorMessage (profile fetch, agent /
admin / creator refresh tabs, name search -- five
sites), leaking server/exception text to the UI while
the permission arm already presented only the
localized core_error_generic key.

All five now route through presentRawFailure, which
clears errorMessage and sets errorMessageKey from
ExperienceFailureErrorPolicy (typealias of the
cycle-1135 ExperiencePermissionErrorPolicy, same
generic-key verdict); the permission arm uses the
helper too. Fixed capability-gone / not-authorized /
unavailable strings now pair-clear errorMessageKey
(13 sites) so a stale generic key cannot resurface
behind a fixed message. Views already resolve
errorMessageKey through the Environment locale
(cycle 1135), so no view change was needed.

UNVERIFIED-ON-APPLE (no Xcode on this host). Mac
experience-store error seam owed at the gate,
staged-only.
