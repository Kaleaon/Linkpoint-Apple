# Session 1719 - calc expression error details i18n

CI d42460af + 6bec252e: Lint, Swift Lint, and
Appetize all completed/failure. Android
766da95b..164fd185 (71 commits: merges, CI/guardrails,
telemetry, strict-HTTPS, HUD shared-media, MCP,
texture-anim, thermal, reticle, and 164fd185 calc
i18n). Mirrored the bounded calc delta.

Android 164fd185: the calc slash command wrapped its
validation error in the localized invalid-expression
string, but the detail (division by zero, expected a
number, missing closing parenthesis, ...) was raw
English from SafeMathExpressionEvaluator. Errors now
carry a typed MathEvalErrorKind plus the offending
character, resolved through world_chat_error_calc_*
x11; English byte-identical.

iOS audit: calc runtime authority is the base core
(CmdLinePreferences); SlashCommandUsageLabels (s1685)
is the shell seam and its calc detail was pass-through
English. Landed: catalog world_chat_error_calc_* 8x11
verbatim Android @164fd185 (%1$s -> %1$@, 6156 ->
6164 keys, pre-existing unchanged asserted), typed
L10n.World.chatErrorCalc* + allKeys,
CalcExpressionErrorKind (8 cases) +
SlashCommandUsageLabels.calcDetail/calcErrorMessage
with per-field English degradation, 3 XCTest. No
evaluator re-implemented and no production call site
claimed; the seam binds when validateSlashCommandError
lands on iOS. Other Android deltas (telemetry,
strict-HTTPS, HUD shared-media producer, MCP block)
remain queued, not duplicated here.

UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
