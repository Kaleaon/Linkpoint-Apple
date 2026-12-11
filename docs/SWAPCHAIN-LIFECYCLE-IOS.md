# SwapChain lifecycle — iOS translation (mirror cycle 437, STAGED)

Android origin: PR81 merge `9737634631e44c7aa0b0292ea4123ee982c18e0c`
(parents `ea44e024` + `f60f3415`), 3 files +638/-179, read via PAT
`gh.py GET` GH_LIMIT=1000000 STATUS 200. Shell-only, zero core/base.
Apple remote `22510a82` unchanged; staged behind s896, queue
…436 → 437. No push/git. Apple proof pending (no Xcode).

## Exact Android contract

- New `SwapChainLifecycleCoordinator<T>` (+161): generic, engine/
  main-thread only. Constants: surface-destroy flush budget
  1,200,000,000 ns (1.2 s, < half the 5 s input-ANR threshold),
  probe 2,000,000 ns (2 ms), retry delay 50 ms.
- `onSurfaceCreated`: retire headless (probe budget), retire any
  stale window chain (destroy budget, cleared first), drain
  pending if any (probe), create + store new window chain.
- `onSurfaceDestroyed`: none active → true; else clear window
  chain immediately, retire with destroy budget; true = destroyed
  synchronously, false = deferred.
- Retire: destroys synchronously only if the pending queue is
  empty AND `flushAndWait(timeout)` succeeds — never jumps the
  FIFO queue (no probe at all while anything is pending); else
  appends to FIFO pending queue and schedules one 50 ms retry
  (deduplicated by a scheduled flag).
- `ensureHeadlessSwapChain`: null while window chain active,
  existing headless returned as-is, else lazy-create (nullable).
  `retireHeadlessSwapChain`: none → true, else clear + retire at
  probe budget.
- `drainPending(timeout=probe)`: clears scheduled flag; empty →
  0; failed probe → reschedule, 0; success → destroy all FIFO,
  cancel scheduled retry, return count.
- `destroyAll`: cancel retry, destroy headless, window, then
  pending FIFO, all synchronously (called after engine flush).
- WorldRenderer wiring (+209/-179, mostly re-indent): coordinator
  fed `engine.flushAndWait(timeoutNanos)` / `engine.destroySwapChain`,
  retry via main Handler (removeCallbacks + postDelayed 50 ms,
  guarded by `!destroyed`); `attach` removes callback from a
  different previous surface; `surfaceCreated` requires
  `holder.surface.isValid`; `surfaceDestroyed` no longer creates
  the headless chain eagerly (lazy in doFrame only) and resets
  warmup clock; `destroy()` removes surface callback + nulls it,
  ends with `coordinator.destroyAll()` in place of direct destroys.
- beginFrame gating: `doFrame` returns if `!started || destroyed`;
  drains pending first; headless warmup and window render run
  `update()` only inside successful `beginFrame`, `endFrame` in
  `finally`; warmup dt first 0.05 s then clamp 0–0.25 s, window dt
  first 0.016 s then clamp 0–0.1 s; skipped window frame does not
  count in `frames`, enqueues no uploads, and notifies adaptive
  vsync (`recordFrameHealth(true)`) only when ADAPTIVE mode,
  battery saver off, no cubemap override.
- Tests (+268, 8): sync destroy, stalled defer + retry + drain,
  rapid destroy/create FIFO, duplicate created retires previous,
  headless lazy/retire, destroyAll all three, timeout bound,
  source-scan that WorldRenderer routes teardown through the
  coordinator and gates update on beginFrame.

## iOS translation (parameters, not a copy)

iOS shell today has **no live CAMetalLayer SwapChain wiring**
(only contract comments in FilamentVersion/RefractionPass), so
this stages the pure policy landing will wire, honestly unwired:

- `SwapChainLifecyclePolicy<Chain>` mirrors the coordinator
  semantics verbatim (budgets, FIFO no-jump, dedup retry, clear-
  immediately, headless rules, destroyAll order).
- Surface analogues: scene connect / view appear + CAMetalLayer
  attach = created; scene disconnect, view dismantle, layer
  detach, willResignActive/didEnterBackground = destroyed.
  Strict lifecycle: no Metal submission from background —
  CADisplayLink stops, chain retires bounded; headless warmup is
  foreground-only (no background GPU claim, none faked).
- Retained deferred chain keeps its CAMetalLayer/drawable alive
  until destruction (Android ANativeWindow-retain analogue).
- Touch/safe-area/rotation: layer recreation on bounds change
  goes through onSurfaceCreated (stale chain retired first);
  immediate clear means no frame ever targets a dead drawable.
- `SwapChainFrameGate`: started/destroyed entry gate, skipped-
  frame adaptive-vsync condition, warmup/window dt constants.
  Landing must keep update inside beginFrame with endFrame in
  `defer`, and not count skipped frames.

## Catch-ups

- G-437-1: s896 flag — landing queued behind …436, needs Joe's
  go-ahead, not re-asked, not routed around.
- G-437-2: live wiring: Filament Metal engine/renderer + CAMetalLayer
  host view + CADisplayLink + scene-lifecycle hooks do not exist
  in the iOS shell yet; policy + gate land with them.
- G-437-3: XCTest target wiring + Xcode compile + on-device
  background/foreground + rotation proof pending (no Xcode here).
- G-437-4: base untouched (U-67 in flight); nothing here is a
  base candidate — Android piece is shell-only by design.
