# Local patches to camerawesome 2.5.0 (AJB-15936)

This folder is a copy of `camerawesome` 2.5.0 from pub.dev, wired in through `dependency_overrides` in the app's
`pubspec.yaml`. `docs/` and `example/` were removed. Everything else is unchanged except:

## `lib/src/widgets/preview/awesome_camera_preview.dart`
camerawesome assumes a portrait window. Android 16+ tablets ignore the app's portrait lock, so the camera screen can
get a landscape window (or portrait upside down). The camera picture is upright for the device's *natural*
orientation, so the patch:

* asks the app for the current display rotation (`MethodChannel('ajour/display')`, method `rotation`, implemented in
  `MainActivity.kt`; 0..3 = `Surface.ROTATION_*`) and again on every metrics change,
* turns the texture by `(-rotation) % 4` quarter turns (`RotatedBox`),
* gives `AnimatedPreviewFit` a preview size that follows the *window* shape (portrait size swapped for a landscape
  window), so the picture is not squashed.

Android only. On iOS and for a normal portrait window (rotation 0) nothing changes.

## Verification status
* Pixel Tablet emulator (API 36, landscape-natural), all four display rotations, aspect ratios 1:1 and 4:3: preview
  upright and matching the captured photo. 16:9 looks stretched on the emulator in portrait *and* landscape, which points
  at the emulator's virtual camera, not the patch.
* NOT verified on a real portrait-natural tablet (Galaxy Tab S10 FE / SM-X730, Tab A7). For those the rule above is the
  standard camera convention, but check preview vs. captured photo orientation in both landscape directions.

## Upgrading
When camerawesome is upgraded, re-apply the two changes above (or drop this folder and the override if the plugin
handles landscape windows itself).
