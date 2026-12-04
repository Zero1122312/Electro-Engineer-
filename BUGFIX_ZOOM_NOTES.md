# Bugfix — CAD canvas workspace disappears on zoom (app 1.1.1+3)

Mohamed's phone report (2026-12-04): «في مشكلة في التطبيق في الرسم
لما بتكبر الرسم أو تصغره الورك سبيس بتختفي» — in the Drawing
Studio, zooming in or out made the workspace disappear.

## Root causes (three compounding transform bugs)

1. **`Matrix4.getMaxScaleOnAxis()` is not the 2D zoom.**
   It returns the largest scale across X, Y **and Z**. Every 2D
   canvas transform has Z scale 1.0, so the getter reported 1.0
   for any zoom below 1. The zoom clamp therefore never engaged
   while zooming out: each pinch event multiplied the scale by
   the gesture delta with no floor, and the workspace shrank
   geometrically toward nothing. (Verified: a 0.5735-scale matrix
   reports `getMaxScaleOnAxis() == 1.0`.) The same wrong getter
   also fed the rulers, scale bar and status-bar zoom %.

2. **InteractiveViewer's default center alignment was not
   accounted for.** The manual zoom math assumed the controller
   matrix maps scene → viewport directly, but `Alignment.center`
   makes the effective transform `T(center)·M·T(-center)`, offset
   by `center·(1-scale)`. Every zoom was applied around a point
   displaced from the fingers by that offset, so the workspace
   drifted further from the focal point as the scale grew
   (reproduced: 32 scene-px focal drift after three zoom-in
   pinches at phone size; worse at larger scales).

3. **Gesture state lived in `build()` locals.** `lastScale`,
   `lastViewportFocal` and `dragging` were local variables of the
   stateless `CadCanvas.build`. Any mid-gesture rebuild (the
   editor `setState`s on drag start, live-calc timer, …) recreated
   the gesture callbacks with reset state: the next update treated
   the cumulative gesture scale as a fresh delta and the focal
   delta as the full focal position, making the workspace jump.

Secondary issues fixed along the way: the old focal math added
the focal delta twice (`T(fNew+delta)·S·T(-fNew)` instead of
`T(fNew)·S·T(-fOld)`); pan used plan-space deltas recomputed
after each translation, which tracked the finger at half speed;
there were no pan bounds, so the workspace could be dragged
completely off-screen; the fixed 0.3 minimum zoom prevented
fitting large plans; and gestures starting outside the shrunken
content rect (zoomed out) never reached the canvas.

## Fix (`cad_canvas.dart`, `drawing_editor_screen.dart`)

- New `cadScaleOf(Matrix4)` reads the true 2D scale
  (`sqrt(s0²+s1²)`); used by zoom, clamping, rulers, scale bar
  and the status bar. `getMaxScaleOnAxis` is gone from the app.
- `InteractiveViewer` now uses `alignment: Alignment.topLeft`,
  `constrained: false`, `boundaryMargin: infinite`, so the
  controller matrix is exactly the scene→viewport map the math
  assumes (rulers/status bar now agree with the canvas exactly).
- `CadCanvas` is a `StatefulWidget`; gesture tracking lives in
  State and survives rebuilds. Gestures are handled through
  InteractiveViewer's `onInteractionStart/Update/End` (the
  documented route when its own pan/scale are disabled), so
  pinch/pan work anywhere in the viewport — including empty
  area around a zoomed-out workspace — and mouse-wheel zoom /
  trackpad pan come through the same path. Tap and hover keep
  their previous behavior (hover now works over the whole
  viewport).
- Zoom applies the standard focal-anchored update
  `T(fNew)·S(kd)·T(-fOld)` with the scale clamped to
  `cadMinScaleFor(scene, viewport)` (75% of fit scale, floored
  0.05, capped 0.3) … `cadMaxZoom` (8).
- New `cadClampMatrix` clamps translation after every zoom, pan
  and zoom-fit so the workspace always overlaps the viewport by
  ≥ 72 px per axis (centered when smaller than the window) —
  it can be panned partly off-screen but never disappears.
- Editor pan now translates by the exact viewport-pixel focal
  delta (1:1 finger tracking) and is clamped the same way.
- `cadZoomFit` fits large plans (min scale 0.05 instead of 0.3).

## Tests

New `mobile/test/cad_zoom_regression_test.dart` (18 tests):

- Pinch zoom in/out at desktop and phone (390×844) sizes keeps
  the workspace visible; repeated zoom-in/zoom-out cycles.
- Repeated zoom-out stops at `cadMinScaleFor` (the
  `getMaxScaleOnAxis` regression) with a usable workspace size.
- Focal scene point stays under the fingers across zoom-ins.
- Pinch starting outside the content still zooms; mouse wheel
  zooms around the pointer.
- Extreme pan drag cannot push the workspace off-screen; pan
  and device drags track the finger 1:1 after touch slop.
- Objects remain hit-testable after zooming (tap selects L1).
- Unit tests: `cadClampMatrix` overlap/centering,
  `cadMinScaleFor` large plans, `cadZoomFit` centering.

Results: **321 Dart tests passed** (303 + 18 new),
`flutter analyze` **0 errors, 0 warnings** (132 pre-existing
info notices). Python engine untouched (no Python changes).

## Version

App bumped **1.1.0+2 → 1.1.1+3** (`mobile/pubspec.yaml`,
`RELEASE_CHECKLIST.md`). Engine unchanged (1.13.0).

## Not done here

GitHub push and APK build are handled by the parent agent.
Runtime verification still rests on Mohamed's phone test:
pinch zoom in/out repeatedly, pan to the edges, and confirm
the workspace always stays on screen.
