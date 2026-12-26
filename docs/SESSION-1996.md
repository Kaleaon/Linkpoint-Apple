# Session 1996 - fileExporter failure arms

CI 167a4de7 Lint completed/failure (standing),
Appetize in_progress, Swift Lint queued; 77e7bc9d
all completed/failure. Android delta since
f70d9cb0: ahead 0. Queued chunk taken: the
fileExporter failure arms left over from c1095,
which routed the six fileImporter hosts through
DocumentPickerFailurePolicy but not the exporters.

Audit at 167a4de7: every SwiftUI fileExporter host
surfaced its export-failed status on ANY failure,
including CocoaError.userCancelled - cancelling a
save panel read as a failed export in chat-log
save, settings backup, autoreplace XML, custom
theme JSON, poser .anim, and shape XML. The GLB
saver was already policy-gated (cancel silent) but
surfaced the import copy "Could not read selected
files" for an export write failure.

Landed: all six exporter failure arms guard on
DocumentPickerFailurePolicy.shouldSurfaceError
(cancel leaves prior status/banner/error untouched;
pending export state still clears on both arms
where the host owned it), GlbSaver reports "Could
not save exported file", policy doc extended, and
an XCTest pins export cancel vs write-failure
codes. No new strings; existing localized
export-failed copy unchanged.

Catch-up: Brutalist/compact-overlay/keypad-terrain/
slider trains (840889c5/5b931c89/88a79ba2/28376d3b),
LocalMesh/fileExporter hosts on macOS at gate,
PipBoy/segmented/SeeAVs/badge hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode here; balance +
replica checks only).
