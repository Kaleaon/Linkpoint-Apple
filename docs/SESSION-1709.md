# Session 1709 - ARC attachment plurals

CI 47d362f7 + 6c87684c Lint + Swift Lint + Appetize
all completed/failure. Android df59ae79..7036f94b:
224e6c7d GridSplashPanel KDoc move (no iOS contract)
and 7036f94b ARC attachment plurals + ru stereo
side-by-side translation. The stereo string has no
iOS catalog entry (XR surface absent), not invented.

Mirrored 7036f94b: world_action_arc_label and
world_action_arc_label_jellydoll (s1698 single-form)
are now plural variations in all 11 locales, forms
extracted programmatically from Android @7036f94b
(29 forms per key). Positional specifiers are swapped
versus Android (%1$lld = attachment count, the plural
selector AppLocalization.plural formats first;
%2$lld = ARC score via additionalArguments) so the
rendered text is identical, score still printed
first. AvatarRenderOverrideLabels.arcLabel resolves
through AppLocalization.plural in the caller's locale
with English degradation if resolution misses. No
production caller yet (s1698 seam), disclosed.

UNVERIFIED-ON-APPLE (no Xcode here).
