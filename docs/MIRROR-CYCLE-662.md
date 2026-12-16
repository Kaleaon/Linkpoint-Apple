# Mirror cycle 662 (iOS, origin) — df17c43f contract + G-661-1 finals + G-528-1 chat slot

## Origin contract: a017cc5b..df17c43f (1 commit, s1376)

Apple-internal CI conformance only, nothing cross-platform to
mirror: `AssetUploadViews` decodes via `PlatformImage`
(NSImage on macOS) instead of `UIImage`, and
`SnapshotPreviewSheetView` gains an AppKit branch with an
NSImage `SnapshotImageRenderer` (bitmap-rep pixel dimensions,
`encodeJ2kCodestream` with the same `SnapshotCaptureLogic`
dimensions/validation and ImageIO `public.jpeg-2000`
destination, CGContext flipped-CTM framing so top-left
placement rects stay upright; snapshot sheet / Photos saver
stay iOS-only). Other shells already own their image decode /
J2K encode in their own parameters; no behaviour, protocol,
or UI contract changes for them.

## CI verdicts (G-661-1 finals)

- `7bb1d996` Appetize `49775802568` FAILURE, both layers now
  fixed by successors: simulator `153353170680` sole failures
  UiFontScaleTests (fixed `0d5f8e93`), macOS `153353170654`
  AssetUploadViews UIImage/SnapshotImageRenderer (fixed
  `df17c43f`); iphoneos `153353170494` SUCCESS; visionOS
  known non-blocking xros layer.
- `0d5f8e93` Appetize `49779767728` and `a017cc5b` Appetize
  `49780957742`: cancelled/superseded; both lints SUCCESS.
- `df17c43f`: Lint `49783647965` + Swift Lint & Format
  `49783648128` SUCCESS; Appetize `49783648043` in progress
  (simulator/iphoneos/macOS building, visionOS failure known
  non-blocking) — finals are G-662-1, not guessed here.

## Landed: G-528-1 chat-bar bottom-slot consumer

The world host now solves `HudMeasuredSlotLayout.solveBottomSlots`
from the live viewport geometry, safe areas (landscape notch /
home indicator), and seated/flying state, and caps the
bottom-center `WorldChatBar` at the solved `chatBarBounds`
width (680 pt cap, safe-area leading/trailing clamp; e.g.
700 pt landscape with 47 pt side insets solves 606 pt instead
of stretching under the notch). Degenerate geometry falls
back to the chat bar's own 680 pt cap. iOS parameters only:
touch, single-window, safe areas; no macOS code/settings.

## Not done here

- Minimap-bounds consumer (no minimap overlay in the world
  host yet) and movement-pad/action-cluster/stand bounds
  consumers remain G-528-1 remainder.
- Appetize finals on `df17c43f` / this commit (G-662-1).
- UNVERIFIED-ON-APPLE: no Xcode on this VM; balance/replica
  only. CI is the Apple proof.
