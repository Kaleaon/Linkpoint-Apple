# Session 1421 — SwiftLint for_where fix

CI verdicts read this session: fa6c7153 Lint success,
Swift Lint & Format failure (SwiftLint strict step),
Appetize cancelled; 8f845523 (mirror cycle 692) Lint
failure at the Swift file reachability step (the new
TeleportRecoveryPolicy has no call site yet — G-692-1
host wiring is the fix, not done here), Swift Lint &
Format failure at SwiftLint strict, Appetize queued;
bba72220 (cycle 693) all queued/pending.

The SwiftLint strict failure layer (first reached in
session 1420) is exactly one serious violation in 825
files: for_where at InWorldAudioEngine.swift:1010, the
software-slot allocation scan wrapping its whole body in
a single if. Fixed by moving the condition into the
for-where clause; semantics unchanged (first inactive
slot wins, break on first match, nil when all active).
The other for+if in the file (line 173, continue-guard
form) is not flagged and is untouched.

Apple-internal CI conformance; nothing to mirror.
UNVERIFIED-ON-APPLE (no Xcode; balance check only).
Next: SwiftLint strict green proof on this commit;
G-692-1 teleport sheet/host wiring also clears the Lint
reachability failure; G-693-1 renderer host wiring;
G-689-1 inline transcript.
