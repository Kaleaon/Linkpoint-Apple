# Session 1954 - group row accessibility (iOS)

Android unchanged since b8c6698d; CI 3c5b1420 Lint +
Swift failure standing, Appetize queued (f17bdbf9 all
failure). Landed the c1063 staged
GroupRowAccessibilityPolicy (Android 57b77063:
group_name_<id> tag moved from child Text to the
clickable merged-semantics Row), corrected at landing
against the actual host: GroupConversationRowView
already carries group_chat_item_<id> on its Button
container at a 48pt floor, so the policy keeps that
identifier spelling (one identifier per SwiftUI
element; existing tests reference it), records
group_name_<id> as the Android alias, and uses 48pt
not the stage's 44pt. Host now consults the plan for
display name (whitespace-only names now fall back to
the em dash, matching Android ifBlank), name weight
(bold when the tag is active, semibold otherwise --
was semibold always), row floor, and row identifier.
Name Text carries no identifier. Blank id yields no
identifier (Android's bare group_name_ not copied).

Owed: chat wireframe/Pip-Boy exact-token border,
stargate strip exact 10, HUD preview merged
semantics, panel-width host, M3-rail/liquid-glass
start-inset, compact-dock, wave36 remainder,
phototools/pie/radar/entity-header/crush/quick-actions
host, on-device. Mac group-row identifier seam owed
at the staged-only gate.

Verification (Linux, no Xcode): swift_balance,
Python replica, readback. UNVERIFIED-ON-APPLE.
