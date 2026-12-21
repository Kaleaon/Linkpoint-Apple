# Session 1680 (iOS): mic recorder catalog + labels, 30s cap

Android unchanged at `382c0ad3`; Apple CI on `7ed559c6`
and `543ba699` is the known Swift Lint + ShellCheck
failure class (Appetize pending/cancelled). This session
lands the queued `upload_mic_*` catalog half of the mic
recorder (Android `6049d9a1`): all 23 keys x11 locales
verbatim from Android `strings_commerce.xml` at
`382c0ad3` (`%1$d` -> `%1$lld`, `%1$.1f` kept, Android
apostrophe escapes undone), typed `L10n.Shell.Upload`
mic keys + `allKeys`, and `MicRecorderLabels` beside the
cycle-847/849 policies (English defaults, per-field
822/830 degradation; countdown/elapsed/read-failed
templates validated for exactly their one placeholder).

Parity correction: the cycle-849 shell cap was 120 s,
but Android's hint/elapsed strings state a 30 s maximum
for Second Life / OpenSim. `maximumCaptureSeconds` is
now 30 and its test follows. No recorder sheet exists
on iOS yet, so labels are policy-ready, not wired;
sheet wiring remains queued. UNVERIFIED-ON-APPLE.
