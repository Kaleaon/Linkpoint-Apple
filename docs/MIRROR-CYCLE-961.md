# Mirror cycle 961 (iOS): wizard closures assembly

Apple 6887a2c3..b0817469 (s1821 applyPrim, s1822 extra-params) is iOS-origin, verified-already, not duplicated. CI b0817469 Lint completed/failure standing, Swift Lint/Appetize queued.

Landed the closures assembly owed since s1819-s1822: `RezStudioPlanWizardClosures(preflight:rez:applier:onQuote:)` wires the preflight supplier, rez session, and prim applier (incl. extra-params) into the s1802 wizard closures in one place. The rez session's preflight gate and applyPrim hook are filled from the same suppliers only when nil; caller-set hooks are never overwritten. Quote stays caller-owned (s1816 placement substitutes the live commerce-store seam). One XCTest: preflight verdict through the closure, caller quote called, rez completes with applier dispatch order, cancel closure cancels.

Still owed: scene-adapter caller building the suppliers from live store/scene (entry stays unwired, nil at call sites), applier textures/deselect, local-texture promotion, Android 13c99ecc https/caps contract. UNVERIFIED-ON-APPLE (no Xcode here). Mirror out: mac closures assembly at gate.
