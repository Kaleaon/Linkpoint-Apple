# Session 1692 - bare slash-trigger usage errors

Apple head unchanged e7845c64 (s1691 declutter
slice 12); CI e7845c64/6bcb3bcb Swift Lint +
ShellCheck failure class, Appetize pending/cancelled.
Android unchanged e7a77a03, no new contract.

Landed the mirror c858 staged seam: the s1685
SlashCommandUsageLabels (world_chat_error_* 18x11)
had no production call site, and a bare /shout,
/whisper, /say, or /<channel> silently returned
.empty, so the submitted line vanished with no
feedback. SlashBareTriggerUsagePolicy (appended to
WorldChatBarGeometry.swift beside the labels) is
the single decision; LocalChatTriggerParser now
returns .usageError(message:) for exactly those
four bare triggers, threaded through
LocalChatPipelineRoute and ChatComposerRoute to
SessionBridge, which surfaces it via the existing
ChatComposerOutcome.navigationNotice (field clears,
notice shown, never sent on the wire). Labels
resolve localized at the bridge call site
(Locale.current; in-app locale not threaded to the
bridge, disclosed). Bare /me stays silent (no usage
label exists, none invented), triggers with a body
stay triggered chat, unknown /words still pass to
CmdLine matching. Existing bare-trigger .empty test
expectations updated to .usageError.

UNVERIFIED-ON-APPLE (no Xcode here).
