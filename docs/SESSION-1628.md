# Session 1628 — Experiences UI audit fixes

CI on 6df84cef (session 1627): guardrails FAILED on localization lint only — hardcoded "Experience UUID" (ParcelInfoView:743) and "Add" (:751). Simulator FAILED with exactly three audit tests from the same section: AccessibleLoadingAuditTests (raw ProgressView() at :630), AccessibleTextFieldAuditTests (raw TextField), and AppLocalizationTests localization ratchet ("Add"). Strict lint 589 (wrapArguments 542, indent 47). macOS, device, and visionOS builds were still in progress at audit; ba46bc63 lint/strict/ShellCheck failure stands.

Fixes, reusing existing catalogued keys (no new strings): loading state now AccessibleLoadingRow with the parcel.experiences.loading label; add-by-UUID field now AccessibleLabeledTextField labelled shell.ao.add_by_uuid ("Add by UUID", x11) via L10n.Shell.Ao.addByUuid; add button now shell.common.add ("Add", x11) via L10n.Shell.Common.add, both resolved in the view locale. Accessibility identifiers unchanged.

Remaining unwired queue unchanged: outfit copy execution (3), slashTeleportNotStarted (1), isParcelMediaUrlAllowed direct-caller accounting (1; ParcelAudioPolicy already calls it), voiceGain (1, pending voice participant positions). Experiences capability wiring still queued; unsupported remains the honest live default.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode; disk 50 GB below floor, in-memory only).
