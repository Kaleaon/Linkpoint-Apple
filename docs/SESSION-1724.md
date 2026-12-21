# Session 1724 (iOS) - upload pipeline step-state i18n

CI: 7a5c2199 Lint in_progress, Swift Lint/Appetize
pending; f74af075 Lint completed/failure, Swift Lint/
Appetize queued. Android 8c738082..9fa5864b (166,
mostly Stitch merges) - head 9fa5864b localizes the
upload PipelineStepPill TalkBack state
(upload_pipeline_state_completed / _in_progress /
_pending x11; English Completed / In progress /
Pending unchanged).

iOS gap: the mesh step pill in AssetUploadViews
announced a hardcoded English accessibilityValue
(active ? "Ready" : "Pending") beside an already
localized step label - the same defect class.

Mirrored it: catalog shell.upload.pipeline_state_*
3 keys x11 verbatim Android @9fa5864b (6188->6191,
pre-existing entries unchanged), typed
L10n.Shell.Upload.pipelineState* + allKeys,
UploadPipelineStateLabels seam in
SharedStateSimStatsPolicy.swift (per-field English
degradation; state(done:active:) keeps Android's
done-wins when-order). The pill now resolves its
VoiceOver value in the in-app locale: reached step
-> completed, unreached -> pending. English changes
"Ready" -> "Completed" to match Android's milestone
wording, disclosed; iOS has no in-progress pill
state yet, so inProgress is seam-ready. 3 XCTest.
UNVERIFIED-ON-APPLE.
