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
