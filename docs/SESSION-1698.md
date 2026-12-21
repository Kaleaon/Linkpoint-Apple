# Session 1698 - render-override + ARC labels x11

CI 77f3c35e (c864): Lint + Swift Lint failure, Appetize
cancelled; 6dd26cc4 (s1697): Lint success, Swift Lint
failure, Appetize cancelled. Apple head 5dc17bee is a
Swift Lint CI fix (libxml2 + SwiftFormat sweep).
Android 724393a2..eca4af8b is ten i18n commits
(parcel flags/ban, object-buy delivery, phototools sky
chips + pick name, palette taglines, render-override
chips/ARC, parcel-media feedback, teleport-history
age, dialog pane title, Undo default, parcel stream
status). Audited: Undo already localized on iOS
(shell.auto_replace.undo), no iOS teleport-age or
dialog-pane surface exists (native alert a11y), and
SessionCleanupGenerationPolicy still has no host
consumer, so c864 host wiring stays owed rather than
blind-wired into SessionBridge.

Took ef5f69be: world_action_render_override_* (3) +
world_action_arc_label[_jellydoll] (2) verbatim from
Android strings_world.xml@ef5f69be, all 11 locales
(pt-BR/zh-Hans mapped, %1$d -> %1$lld), catalog
5959 -> 5964 keys, typed L10n.World keys + allKeys.
AvatarRenderOverrideLabels wires the one exact-match
surface: Always Render in the ResidentProfileSheet
setting picker and the QuickPrefs exceptions manager
(entry row + filter picker) now resolves localized;
iOS Render Normally / Do Not Render have no Android
string and keep English, disclosed -- they are not
Auto/JellyDoll by analogy. ARC label formatter is the
seam for the world action sheet (no iOS ARC surface
yet). Search matching still uses the English label.

UNVERIFIED-ON-APPLE (no Xcode here).
