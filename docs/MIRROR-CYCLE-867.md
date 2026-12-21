# Mirror cycle 867 (iOS) - gamepad button labels

Apple 049cb5d8..82c4110e is own-loop origin (s1699
object-buy delivery i18n, s1700 sky preset i18n);
Android 01e768d2..45ac1b21 is one controller-hotspot
i18n commit, queued. Landed the c866 stage (held
under the s1699 lock): Android fa368a1b
settings_controller_button_* 32 keys (16 buttons x
name/SL hint) verbatim x11 into Localizable.xcstrings
(5975 -> 6007), typed L10n.Shell.Gamepad button*
keys + allKeys, GamepadButtonLabelKeys seam appended
to GamepadMappingView.swift (no new files/pbxproj),
diagram accessibility label/hint and rebind sheet
name/hint call sites bind the in-app locale with
catalog English as per-field fallback; glyphs stay
unlocalized, 48pt touch floor unchanged.

Flagged: Android l1 hint "SL Sit / Stand" vs iOS
catalog "SL Voice Mic" - Android verbatim adopted,
SL Standard preset l1 binding re-check queued.
Queued: 01e768d2 short-action/stick 33 keys (iOS
enum audit first), controller-hotspot 45ac1b21,
voice-plan host wiring, declutter/slash/ES2/MCP.

UNVERIFIED-ON-APPLE (no Xcode here).
