import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 667 — UI interaction audio-cue policy
/// (Android PR #1083, f7185b45). Semantics are Android's
/// verbatim; the iOS seam is `SoundAudioSettings`.
final class UiInteractionCuePolicyTests: XCTestCase {
    private func settings(
        mainMuted: Bool = false,
        uiSoundsOn: Bool = true,
        uiInteractionSoundsOn: Bool = true
    ) -> SoundAudioSettings {
        SoundAudioSettings(
            mainMuted: mainMuted,
            mainVolume: 1.0,
            voiceVolume: 1.0,
            parcelStreamVolume: 0.7,
            earsAtCamera: true,
            parcelStreamEnabled: true,
            uiSoundsOn: uiSoundsOn,
            uiInteractionSoundsOn: uiInteractionSoundsOn
        )
    }

    func testDefaultsEnableInteractionCues() {
        let defaults = SoundAudioSettings.default
        XCTAssertTrue(defaults.uiSoundsOn)
        XCTAssertTrue(defaults.uiInteractionSoundsOn)
        XCTAssertTrue(defaults.effectiveUiOn)
        XCTAssertTrue(defaults.effectiveUiInteractionOn)
    }

    func testMasterMuteDoesNotSilenceUiCues() {
        let muted = settings(mainMuted: true)
        XCTAssertTrue(muted.effectiveUiOn)
        XCTAssertTrue(
            UiInteractionCuePolicy.isEnabled(
                settings: muted
            )
        )
    }

    func testUiSoundsOffDisablesGateAndRow() {
        let off = settings(uiSoundsOn: false)
        XCTAssertFalse(off.effectiveUiOn)
        XCTAssertFalse(off.effectiveUiInteractionOn)
        XCTAssertFalse(
            UiInteractionCuePolicy.interactionRowEnabled(
                settings: off
            )
        )
        XCTAssertNil(
            UiInteractionCuePolicy.gated(
                .buttonTap,
                settings: off
            )
        )
    }

    func testInteractionOffKeepsRowEnabledButSilencesCues() {
        let off = settings(uiInteractionSoundsOn: false)
        XCTAssertTrue(
            UiInteractionCuePolicy.interactionRowEnabled(
                settings: off
            )
        )
        XCTAssertNil(
            UiInteractionCuePolicy.gated(
                .buttonTap,
                settings: off
            )
        )
    }

    func testMasterMuteCueFallsOnMuteAndRisesOnUnmute() {
        XCTAssertEqual(
            UiInteractionCuePolicy.masterMuteCue(
                nextMuted: true
            ),
            .toggleOff
        )
        XCTAssertEqual(
            UiInteractionCuePolicy.masterMuteCue(
                nextMuted: false
            ),
            .toggleOn
        )
    }

    func testToggleCueInversion() {
        XCTAssertEqual(
            UiInteractionCuePolicy.toggleCue(next: true),
            .toggleOn
        )
        XCTAssertEqual(
            UiInteractionCuePolicy.toggleCue(next: false),
            .toggleOff
        )
        XCTAssertEqual(
            UiInteractionCuePolicy.toggleCue(
                next: true,
                invert: true
            ),
            .toggleOff
        )
        XCTAssertEqual(
            UiInteractionCuePolicy.toggleCue(
                next: false,
                invert: true
            ),
            .toggleOn
        )
    }

    func testSelectionAndTabCuesOnlyOnChange() {
        XCTAssertEqual(
            UiInteractionCuePolicy.selectionCue(changed: true),
            .selectionTick
        )
        XCTAssertNil(
            UiInteractionCuePolicy.selectionCue(changed: false)
        )
        XCTAssertEqual(
            UiInteractionCuePolicy.tabCue(wasSelected: false),
            .tabSwitch
        )
        XCTAssertNil(
            UiInteractionCuePolicy.tabCue(wasSelected: true)
        )
    }

    func testDrawerCloseIsExactlyOneCloseAndZeroTap() {
        for owner in [DrawerCloseCueOwner.container, .drawer] {
            let cues = UiInteractionCuePolicy.drawerCloseCues(
                owner: owner
            )
            XCTAssertEqual(cues, [.drawerClose])
            XCTAssertEqual(
                cues.filter { $0 == .buttonTap }.count,
                0
            )
        }
    }

    func testToneGlidesMatchCueDirection() {
        let on = UiInteractionCuePolicy.tone(for: .toggleOn)
        let off = UiInteractionCuePolicy.tone(for: .toggleOff)
        XCTAssertLessThan(on.startHz, on.endHz)
        XCTAssertGreaterThan(off.startHz, off.endHz)
        let open = UiInteractionCuePolicy.tone(for: .drawerOpen)
        let close = UiInteractionCuePolicy.tone(for: .drawerClose)
        XCTAssertLessThan(open.startHz, open.endHz)
        XCTAssertGreaterThan(close.startHz, close.endHz)
        let tap = UiInteractionCuePolicy.tone(for: .buttonTap)
        XCTAssertEqual(tap.startHz, tap.endHz)
    }

    func testToneBoundsAreShortAndAudible() {
        let cues: [UiInteractionCue] = [
            .buttonTap, .selectionTick, .tabSwitch,
            .toggleOn, .toggleOff, .drawerOpen, .drawerClose,
        ]
        for cue in cues {
            let tone = UiInteractionCuePolicy.tone(for: cue)
            XCTAssertTrue((30 ... 150).contains(tone.durationMs))
            XCTAssertTrue((400.0 ... 2000.0).contains(tone.startHz))
            XCTAssertTrue((400.0 ... 2000.0).contains(tone.endHz))
        }
    }

    func testLifecycleStopOnlyOnBackgroundAndDisconnect() {
        // Backgrounding silences pooled effects before iOS
        // suspension; transient inactive (Control Centre,
        // shade, switcher peek) and active never do.
        XCTAssertTrue(UiSoundLifecyclePolicy.shouldStopEffects(
            on: .background
        ))
        XCTAssertFalse(UiSoundLifecyclePolicy.shouldStopEffects(
            on: .inactive
        ))
        XCTAssertFalse(UiSoundLifecyclePolicy.shouldStopEffects(
            on: .active
        ))
        XCTAssertTrue(
            UiSoundLifecyclePolicy.shouldStopEffectsOnDisconnect()
        )
    }

    // Session 1847 (c980): modal close-audio policy.
    func testModalUserDismissalEmitsCloseExactlyOnce() {
        var policy = ModalTransitionCloseAudioPolicy()
        XCTAssertEqual(
            policy.closeCues(source: .userDismissal),
            [.drawerClose]
        )
        XCTAssertEqual(policy.closeCues(source: .userDismissal), [])
        XCTAssertEqual(
            policy.closeCues(source: .nestedCloseButton), []
        )
    }

    func testModalNestedCloseThenHostDismissalEmitsOnce() {
        var policy = ModalTransitionCloseAudioPolicy()
        XCTAssertEqual(
            policy.closeCues(source: .nestedCloseButton),
            [.drawerClose]
        )
        XCTAssertEqual(policy.closeCues(source: .userDismissal), [])
    }

    func testModalGuardedDismissalSilentHeaderCloseSounds() {
        var policy = ModalTransitionCloseAudioPolicy(
            canDismiss: false
        )
        XCTAssertEqual(policy.closeCues(source: .userDismissal), [])
        XCTAssertEqual(
            policy.closeCues(source: .nestedCloseButton), []
        )
        XCTAssertFalse(policy.closeCueEmitted)
        XCTAssertEqual(
            policy.closeCues(source: .explicitHeaderClose),
            [.drawerClose]
        )
        XCTAssertEqual(
            policy.closeCues(source: .explicitHeaderClose), []
        )
    }

    func testModalDisabledNeverEmitsAndDoesNotConsume() {
        var policy = ModalTransitionCloseAudioPolicy(
            enabled: false
        )
        XCTAssertFalse(policy.suppressesNestedTapCue)
        XCTAssertEqual(policy.openCues(autoEmitOpen: true), [])
        XCTAssertEqual(policy.closeCues(source: .userDismissal), [])
        XCTAssertEqual(
            policy.closeCues(source: .explicitHeaderClose), []
        )
        policy.enabled = true
        XCTAssertTrue(policy.suppressesNestedTapCue)
        XCTAssertEqual(
            policy.closeCues(source: .userDismissal),
            [.drawerClose]
        )
    }

    func testModalProgrammaticRemovalSilentNoConsume() {
        var policy = ModalTransitionCloseAudioPolicy()
        XCTAssertEqual(
            policy.closeCues(source: .programmaticRemoval), []
        )
        XCTAssertFalse(policy.closeCueEmitted)
        XCTAssertEqual(
            policy.closeCues(source: .userDismissal),
            [.drawerClose]
        )
    }

    func testModalOpenOnceDropdownSuppressionAndReset() {
        var sheet = ModalTransitionCloseAudioPolicy()
        XCTAssertEqual(
            sheet.openCues(autoEmitOpen: true), [.drawerOpen]
        )
        XCTAssertEqual(sheet.openCues(autoEmitOpen: true), [])
        var menu = ModalTransitionCloseAudioPolicy()
        XCTAssertEqual(menu.openCues(autoEmitOpen: false), [])
        XCTAssertFalse(menu.openCueEmitted)
        _ = sheet.closeCues(source: .userDismissal)
        sheet.reset()
        XCTAssertEqual(
            sheet.openCues(autoEmitOpen: true), [.drawerOpen]
        )
        XCTAssertEqual(
            sheet.closeCues(source: .userDismissal),
            [.drawerClose]
        )
    }

    // Mirror c981: open cue by presentation host.
    func testModalOpenCueOnlyForModalSheetHost() {
        var policy = ModalTransitionCloseAudioPolicy()
        XCTAssertEqual(
            policy.openCues(host: .dockedPanel), []
        )
        XCTAssertEqual(
            policy.openCues(
                host: .embeddedNavigationStack
            ), []
        )
        XCTAssertEqual(
            policy.openCues(host: .menuPopover), []
        )
        XCTAssertFalse(policy.openCueEmitted)
        XCTAssertEqual(
            policy.openCues(host: .modalSheet),
            [.drawerOpen]
        )
        XCTAssertEqual(
            policy.openCues(host: .modalSheet), []
        )
    }

    func testModalOpenCueDisabledModalSheetSilent() {
        var policy = ModalTransitionCloseAudioPolicy(
            enabled: false
        )
        XCTAssertEqual(
            policy.openCues(host: .modalSheet), []
        )
        XCTAssertFalse(policy.openCueEmitted)
        policy.enabled = true
        XCTAssertEqual(
            policy.openCues(host: .modalSheet),
            [.drawerOpen]
        )
    }

    // Session 1848: popover close-cue transition.
    func testPopoverCloseCueOnlyOnDismissTransition() {
        var policy = ModalTransitionCloseAudioPolicy()
        XCTAssertEqual(
            policy.popoverPresentationCues(
                wasPresented: false, isPresented: false
            ), []
        )
        XCTAssertEqual(
            policy.popoverPresentationCues(
                wasPresented: false, isPresented: true
            ), []
        )
        XCTAssertEqual(
            policy.popoverPresentationCues(
                wasPresented: true, isPresented: true
            ), []
        )
        XCTAssertEqual(
            policy.popoverPresentationCues(
                wasPresented: true, isPresented: false
            ), [.drawerClose]
        )
        XCTAssertEqual(
            policy.popoverPresentationCues(
                wasPresented: true, isPresented: false
            ), []
        )
        // Reopening re-arms the close slot.
        XCTAssertEqual(
            policy.popoverPresentationCues(
                wasPresented: false, isPresented: true
            ), []
        )
        XCTAssertEqual(
            policy.popoverPresentationCues(
                wasPresented: true, isPresented: false
            ), [.drawerClose]
        )
    }

    func testPopoverCloseCueDisabledSilent() {
        var policy = ModalTransitionCloseAudioPolicy(
            enabled: false
        )
        _ = policy.popoverPresentationCues(
            wasPresented: false, isPresented: true
        )
        XCTAssertEqual(
            policy.popoverPresentationCues(
                wasPresented: true, isPresented: false
            ), []
        )
        XCTAssertFalse(policy.closeCueEmitted)
    }
}

final class SheetSwipeBackdropCloseAttributionTests:
    XCTestCase
{
    func testUnmarkedDisappearanceSoundsOnce() {
        var a = SheetSwipeBackdropCloseAttribution()
        let g = a.beginPresentation()
        XCTAssertEqual(
            a.disappearanceCues(
                generation: g, enabled: true, canDismiss: true),
            [.drawerClose])
        XCTAssertEqual(
            a.disappearanceCues(
                generation: g, enabled: true, canDismiss: true),
            [])
    }

    func testMarkedEndingsNeverDoubleSound() {
        for marker in [
            SheetDismissalMarker.explicitHeaderClose,
            .nestedCloseButton, .programmaticRemoval,
        ] {
            var a = SheetSwipeBackdropCloseAttribution()
            let g = a.beginPresentation()
            XCTAssertTrue(a.mark(marker, generation: g))
            XCTAssertEqual(
                a.disappearanceCues(
                    generation: g, enabled: true,
                    canDismiss: true),
                [])
        }
    }

    func testFirstMarkerWinsAndStaleGenerationInert() {
        var a = SheetSwipeBackdropCloseAttribution()
        let g1 = a.beginPresentation()
        XCTAssertTrue(
            a.mark(.programmaticRemoval, generation: g1))
        XCTAssertFalse(
            a.mark(.explicitHeaderClose, generation: g1))
        let g2 = a.beginPresentation()
        // Stale marker/disappearance from g1 cannot mute
        // or sound for the live g2 presentation.
        XCTAssertFalse(
            a.mark(.programmaticRemoval, generation: g1))
        XCTAssertEqual(
            a.disappearanceCues(
                generation: g1, enabled: true,
                canDismiss: true),
            [])
        XCTAssertEqual(
            a.disappearanceCues(
                generation: g2, enabled: true,
                canDismiss: true),
            [.drawerClose])
    }

    func testGatesAndNeverPresentedStaySilent() {
        var a = SheetSwipeBackdropCloseAttribution()
        // Docked/embedded/preview: no generation begun.
        XCTAssertEqual(
            a.disappearanceCues(
                generation: 0, enabled: true,
                canDismiss: true),
            [])
        let g = a.beginPresentation()
        XCTAssertEqual(
            a.disappearanceCues(
                generation: g, enabled: false,
                canDismiss: true),
            [])
        XCTAssertEqual(
            a.disappearanceCues(
                generation: g, enabled: true,
                canDismiss: false),
            [])
        // Refusals do not consume the slot.
        XCTAssertEqual(
            a.disappearanceCues(
                generation: g, enabled: true,
                canDismiss: true),
            [.drawerClose])
    }
}

/// Mirror c983: guarded-host canDismiss feed.
final class SheetCanDismissFeedTests: XCTestCase {
    func testDefaultAllowsDismissal() {
        // Unguarded sheets keep s1850 attribution.
        XCTAssertTrue(LinkpointSheetCanDismissKey.defaultValue)
    }

    func testGuardedDisappearanceStaysSilent() {
        var a = SheetSwipeBackdropCloseAttribution()
        let g = a.beginPresentation()
        // Guard raised: disappearance is not a swipe.
        XCTAssertEqual(
            a.disappearanceCues(
                generation: g, enabled: true,
                canDismiss: false),
            [])
        // Guard lifted before a real swipe: sounds.
        XCTAssertEqual(
            a.disappearanceCues(
                generation: g, enabled: true,
                canDismiss: true),
            [.drawerClose])
        XCTAssertEqual(
            a.disappearanceCues(
                generation: g, enabled: true,
                canDismiss: true),
            [])
    }
}

// Session 1936: cold-start cue deferral (Android
// c1b33db6).
final class ColdStartCue1936Tests: XCTestCase {
    func testCanDeferGate() {
        typealias P = UiAudioColdStartCuePolicy
        XCTAssertTrue(P.canDeferWhilePolicyCold(
            cacheWarm: false, volume: 0.5,
            isForeground: true, voiceActive: false,
            higherThanMediaFocus: false))
        // Each blocker alone refuses.
        XCTAssertFalse(P.canDeferWhilePolicyCold(
            cacheWarm: true, volume: 0.5,
            isForeground: true, voiceActive: false,
            higherThanMediaFocus: false))
        XCTAssertFalse(P.canDeferWhilePolicyCold(
            cacheWarm: false, volume: 0.001,
            isForeground: true, voiceActive: false,
            higherThanMediaFocus: false))
        XCTAssertFalse(P.canDeferWhilePolicyCold(
            cacheWarm: false, volume: .nan,
            isForeground: true, voiceActive: false,
            higherThanMediaFocus: false))
        XCTAssertFalse(P.canDeferWhilePolicyCold(
            cacheWarm: false, volume: 0.5,
            isForeground: false, voiceActive: false,
            higherThanMediaFocus: false))
        XCTAssertFalse(P.canDeferWhilePolicyCold(
            cacheWarm: false, volume: 0.5,
            isForeground: true, voiceActive: true,
            higherThanMediaFocus: false))
        XCTAssertFalse(P.canDeferWhilePolicyCold(
            cacheWarm: false, volume: 0.5,
            isForeground: true, voiceActive: false,
            higherThanMediaFocus: true))
        XCTAssertEqual(P.replayWindowMs, 350)
        XCTAssertFalse(P.shouldInvalidatePolicyCache(
            observerStopping: false))
        XCTAssertTrue(P.shouldInvalidatePolicyCache(
            observerStopping: true))
    }

    func testSlotReplayOnceInsideWindow() {
        var slot = ColdStartCueSlot<String>()
        let token = slot.schedule(
            "im", focusRevision: 7)
        // Still cold: keeps waiting, slot intact.
        XCTAssertNil(slot.resolve(
            token: token, cacheWarm: false,
            focusRevision: 7, elapsedMs: 100))
        XCTAssertEqual(slot.pending, "im")
        // Warmed inside the window: replay once.
        XCTAssertEqual(slot.resolve(
            token: token, cacheWarm: true,
            focusRevision: 7, elapsedMs: 349), "im")
        XCTAssertNil(slot.resolve(
            token: token, cacheWarm: true,
            focusRevision: 7, elapsedMs: 349))
    }

    func testSlotCancelPaths() {
        var slot = ColdStartCueSlot<String>()
        // Focus activation cancels even if warm.
        var token = slot.schedule(
            "chat", focusRevision: 1)
        XCTAssertNil(slot.resolve(
            token: token, cacheWarm: true,
            focusRevision: 2, elapsedMs: 10))
        XCTAssertNil(slot.pending)
        // Expiry at the window edge consumes.
        token = slot.schedule(
            "offer", focusRevision: 2)
        XCTAssertNil(slot.resolve(
            token: token, cacheWarm: true,
            focusRevision: 2, elapsedMs: 350))
        XCTAssertNil(slot.pending)
        // Replacement stales the old token.
        let old = slot.schedule(
            "a", focusRevision: 2)
        let new = slot.schedule(
            "b", focusRevision: 2)
        XCTAssertNil(slot.resolve(
            token: old, cacheWarm: true,
            focusRevision: 2, elapsedMs: 10))
        XCTAssertEqual(slot.pending, "b")
        // Non-bypass stop keeps bypass payloads only.
        slot.cancelUnlessBypass { $0 == "b" }
        XCTAssertEqual(slot.pending, "b")
        slot.cancelUnlessBypass { _ in false }
        XCTAssertNil(slot.pending)
        // Idle cancel does not advance the token.
        let before = slot.token
        slot.cancel()
        XCTAssertEqual(slot.token, before)
        _ = new
    }
    /// Mirror cycle 1086 (Android 5e3ef552): a settings
    /// change that disables UI audio or drops it to
    /// inaudible stops sounding cues; master mute and
    /// the interaction-only toggle do not.
    func testSettingsChangeStopPolicy1086() {
        func stop(
            mainMuted: Bool = false,
            uiSoundsOn: Bool = true,
            uiInteractionSoundsOn: Bool = true,
            uiVolume: Float = 0.7
        ) -> Bool {
            var s = settings(
                mainMuted: mainMuted,
                uiSoundsOn: uiSoundsOn,
                uiInteractionSoundsOn: uiInteractionSoundsOn
            )
            s.uiVolume = uiVolume
            return UiSoundSettingsChangePolicy
                .shouldStopEffects(settings: s)
        }
        XCTAssertEqual(
            UiSoundSettingsChangePolicy.minAudibleVolume,
            0.001
        )
        XCTAssertFalse(stop())
        XCTAssertTrue(stop(uiSoundsOn: false))
        XCTAssertTrue(stop(uiVolume: 0.0))
        // Boundary included (Android `<=`).
        XCTAssertTrue(stop(uiVolume: 0.001))
        XCTAssertFalse(stop(uiVolume: 0.0011))
        // Master mute never stops UI cues (c667).
        XCTAssertFalse(stop(mainMuted: true))
        // Interaction-only toggle does not stop events.
        XCTAssertFalse(stop(uiInteractionSoundsOn: false))
        // Garbage volume clamps to the 0.7 default.
        XCTAssertFalse(stop(uiVolume: .nan))
        XCTAssertTrue(stop(uiVolume: -0.5))
        XCTAssertFalse(stop(uiVolume: 2.0))
        XCTAssertTrue(stop(uiSoundsOn: false, uiVolume: 0.0))
    }
}

/// Session 1994 -- audioCombinedClickable +
/// horizontal strip (Android 955b3528).
final class AudioCombinedClickablePolicyTests:
    XCTestCase {
    func testValidChipPlan() {
        let plan = AudioCombinedClickablePolicy.plan(
            clickLabel: " Select Yes ",
            longClickLabel: "Pin Yes",
            hasLongClickHandler: true)
        XCTAssertTrue(plan.isValid)
        XCTAssertEqual(plan.clickLabel, "Select Yes")
        XCTAssertEqual(plan.longClickLabel, "Pin Yes")
        XCTAssertTrue(plan.longClickHandlerAttached)
        XCTAssertTrue(
            plan.registersLongClickCustomAction)
        XCTAssertEqual(plan.clickCue, .buttonTap)
        XCTAssertNil(plan.doubleClickCue)
        XCTAssertEqual(plan.longClickCue, .buttonTap)
        XCTAssertTrue(plan.systemLongPressHaptic)
    }

    func testBlankLabelsInvalid() {
        XCTAssertEqual(
            AudioCombinedClickablePolicy.plan(
                clickLabel: "  ").invalidReason,
            .blankClickLabel)
        XCTAssertEqual(
            AudioCombinedClickablePolicy.plan(
                clickLabel: "Select Yes",
                longClickLabel: nil,
                hasLongClickHandler: true)
                .invalidReason,
            .blankLongClickLabel)
        XCTAssertEqual(
            AudioCombinedClickablePolicy.plan(
                clickLabel: "Select Yes",
                longClickLabel: " ",
                hasLongClickHandler: true)
                .invalidReason,
            .blankLongClickLabel)
    }

    func testNoLongHandlerDropsLabelAndGesture() {
        let plan = AudioCombinedClickablePolicy.plan(
            clickLabel: "Run macro Wave",
            longClickLabel: "Delete Wave",
            hasLongClickHandler: false)
        XCTAssertTrue(plan.isValid)
        XCTAssertNil(plan.longClickLabel)
        XCTAssertFalse(plan.longClickHandlerAttached)
        XCTAssertFalse(
            plan.registersLongClickCustomAction)
        XCTAssertNil(plan.longClickCue)
        XCTAssertFalse(plan.systemLongPressHaptic)
    }

    func testDisabledDropsCustomActionOnly() {
        let plan = AudioCombinedClickablePolicy.plan(
            clickLabel: "Select Yes",
            enabled: false,
            longClickLabel: "Pin Yes",
            hasLongClickHandler: true)
        XCTAssertTrue(plan.isValid)
        XCTAssertTrue(plan.longClickHandlerAttached)
        XCTAssertFalse(
            plan.registersLongClickCustomAction)
    }

    func testCueAndHapticArms() {
        let plan = AudioCombinedClickablePolicy.plan(
            clickLabel: "Select Yes",
            longClickLabel: "Pin Yes",
            hasLongClickHandler: true,
            hasDoubleClickHandler: true,
            hapticsEnabled: false,
            sound: .selectionTick,
            longClickSoundOverride: .toggleOn,
            hasHapticEffect: true)
        XCTAssertEqual(plan.clickCue, .selectionTick)
        XCTAssertEqual(
            plan.doubleClickCue, .selectionTick)
        XCTAssertEqual(plan.longClickCue, .toggleOn)
        XCTAssertTrue(plan.hapticEffectOnClick)
        XCTAssertTrue(plan.hapticEffectOnDoubleClick)
        XCTAssertFalse(plan.systemLongPressHaptic)
        let quiet = AudioCombinedClickablePolicy.plan(
            clickLabel: "Select Yes",
            longClickLabel: "Pin Yes",
            hasLongClickHandler: true,
            sound: nil)
        XCTAssertNil(quiet.clickCue)
        XCTAssertNil(quiet.longClickCue)
        let silencedLong =
            AudioCombinedClickablePolicy.plan(
                clickLabel: "Select Yes",
                longClickLabel: "Pin Yes",
                hasLongClickHandler: true,
                longClickSoundSilenced: true)
        XCTAssertEqual(silencedLong.clickCue, .buttonTap)
        XCTAssertNil(silencedLong.longClickCue)
    }

    func testStripPlanAndBringIntoView() {
        let strip = HorizontalScrollStripPolicy
            .stripPlan()
        XCTAssertTrue(strip.childrenInsideStrip)
        XCTAssertTrue(
            strip.sharedControlsAutoBringIntoView)
        XCTAssertTrue(strip.customFocusableMustAttach)
        XCTAssertTrue(strip.centersChildrenVertically)
        func bring(
            enabled: Bool = true,
            focus: Bool = true,
            placed: Bool = true,
            width: Double = 80,
            height: Double = 48
        ) -> Bool {
            HorizontalScrollStripPolicy
                .shouldBringIntoView(
                    enabled: enabled,
                    hasFocus: focus,
                    isPlaced: placed,
                    widthPt: width,
                    heightPt: height)
        }
        XCTAssertTrue(bring())
        XCTAssertFalse(bring(enabled: false))
        XCTAssertFalse(bring(focus: false))
        XCTAssertFalse(bring(placed: false))
        XCTAssertFalse(bring(width: 0))
        XCTAssertFalse(bring(height: -1))
        XCTAssertFalse(bring(width: .nan))
        XCTAssertFalse(bring(height: .infinity))
    }

    func testScriptDialogChipLabelsAndIds() {
        XCTAssertEqual(
            ScriptDialogShortcutChipPolicy
                .selectButtonLabel("Yes"),
            "Select Yes")
        XCTAssertEqual(
            ScriptDialogShortcutChipPolicy
                .runMacroLabel("Wave"),
            "Run macro Wave")
        XCTAssertEqual(
            ScriptDialogShortcutChipPolicy
                .buttonIdentifier(wireIndex: 3),
            "script_dialog_button_3")
        XCTAssertEqual(
            ScriptDialogShortcutChipPolicy
                .macroChipIdentifier(index: 0),
            "script_dialog_macro_chip_0")
        XCTAssertEqual(
            ScriptDialogShortcutChipPolicy
                .pinnedChipIdentifier(wireIndex: 2),
            "script_dialog_pinned_chip_2")
        XCTAssertEqual(
            ScriptDialogShortcutChipPolicy
                .macroRowIdentifier,
            "script_dialog_macro_row")
        XCTAssertEqual(
            ScriptDialogShortcutChipPolicy
                .pinnedRowIdentifier,
            "script_dialog_pinned_row")
        XCTAssertEqual(
            ScriptDialogShortcutChipPolicy
                .minChipHeightPt,
            48)
    }

    func testRailSelectionBringIntoView() {
        func bring(
            _ previous: Bool?,
            _ selected: Bool,
            _ scrollable: Bool = true
        ) -> Bool {
            RailSelectionBringIntoViewPolicy
                .shouldBringIntoView(
                    previousSelected: previous,
                    selected: selected,
                    isScrollable: scrollable)
        }
        // Initial composition never scrolls,
        // even starting selected (cdf361c4).
        XCTAssertFalse(bring(nil, true))
        XCTAssertFalse(bring(nil, false))
        // Later selection follows when the
        // rail can scroll.
        XCTAssertTrue(bring(false, true))
        XCTAssertFalse(bring(false, true, false))
        // Staying selected / deselecting
        // never scrolls.
        XCTAssertFalse(bring(true, true))
        XCTAssertFalse(bring(false, false))
        XCTAssertFalse(bring(true, false))
        func scrollable(_ offset: Double) -> Bool {
            RailSelectionBringIntoViewPolicy
                .isScrollable(
                    maxScrollOffsetPt: offset)
        }
        XCTAssertTrue(scrollable(120))
        XCTAssertFalse(scrollable(0))
        XCTAssertFalse(scrollable(-8))
        XCTAssertFalse(scrollable(.infinity))
        XCTAssertFalse(scrollable(.nan))
    }
}
