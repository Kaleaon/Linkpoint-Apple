# Mirror cycle 865 (iOS): biometric launch-failure label

Apple 77f3c35e..9274f63f is own-loop work (3 Swift Lint CI/format
fixes + s1698 render-override/ARC labels, contract out to other
shells). Android 724393a2..bd67a228 is 18 i18n commits; ef5f69be
already landed as s1698. This leg mirrors db35c43c (localized
biometric prompt launch failure).

Contract: when launching the biometric prompt throws and the
system supplies no message, the user sees the localized
shell_biometric_launch_failed string, never hardcoded English
or an empty banner; a real system message wins verbatim.

iOS translation: BiometricPaymentGate.authenticate gains a
locale parameter (default .current, existing callers unchanged)
and both .failed paths route through
BiometricPaymentGatePolicy.failureMessage, which also treats a
blank/whitespace system message as missing (Android would pass
it through; that defect is not copied). Catalog key
shell_biometric_launch_failed verbatim Android @bd67a228, 11
locales (5964->5965), typed L10n.Shell.Payment.biometricLaunchFailed
+ allKeys. Face ID/Touch ID sheet parameters unchanged; no
macOS shell code. UNVERIFIED-ON-APPLE (no Xcode; balance +
replica only).

Catch-up: parcel flags/ban ced67ac7, object-buy dd710e67, sky
bebdcae5, palette 007b91f0, parcel-media 75c0d54c, stream
eca4af8b, SAF/biometric/bug-report/wear/vsync/controller/XR
remainder, voice-plan host wiring (c864), declutter/slash/ES2/
MCP full-control, on-device.
