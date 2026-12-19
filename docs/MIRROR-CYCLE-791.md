# Mirror cycle 791 (iOS) - D-pad movement-action labels

Android 037a55b8..2a53c48f (1 commit): 2a53c48f localizes
the D-pad Forward/Back labels by reusing the touch-joystick
action strings (Move forward / Move backward) and adds a
world_minimap_waypoint_label (Mini-Map x11) for the
minimap tap walk-to target name. Apple 7fac71a8..a0a34d9c
was s1600/s1601 origin work (Torso cognate allowlist,
PoseRigged test API), nothing to mirror back.

iOS gap: the touch D-pad column already localized, but
forward/back used the navigation-flavoured Common keys
(fr Suivant/Retour, ja next/back) while turn/strafe used
the typed movement-action keys. Landed in iOS parameters
(touch pad, environment locale, accessibility identifiers
world_move_forward/world_move_back unchanged): forward and
back now use L10n.Shell.Typed.WorldAction.moveForward /
moveBackward (typed.world_action.move_forward/backward,
already in the catalog x11 locales), so all six pad
buttons share one movement-action namespace, matching the
Android reuse of its joystick-action strings. Tests:
exact-value asserts en/fr/ja replace the old Common
asserts.

Minimap waypoint label: no iOS counterpart surface - the
minimap tap sets a waypoint (flag shows region name or
distance/bearing, both localized); there is no walk-to
target-name string to localize, and an unwired catalog key
would trip the guardrails lint, so none was added. The
hardcoded Mini-Map chip label in
WorldHudSlotArchitecturePolicy is a separate chip-label
policy (Poser/AO siblings) queued as its own slice.
UNVERIFIED-ON-APPLE (no Xcode).
