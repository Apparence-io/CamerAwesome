# Local patches to camerawesome 2.5.0 (AJB-15936)

This folder is a copy of `camerawesome` 2.5.0 from pub.dev, wired in through `dependency_overrides` in the app's
`pubspec.yaml`. `docs/` and `example/` were removed. Everything else is unchanged except:

## What this fork changes (AJB-15936)

camerawesome assumes the display is in the device's natural orientation. Android 16+ tablets ignore the app's
portrait lock, so the camera screen can get a landscape window (or portrait upside down). Changes against the
published 2.5.0:

* `android/.../cameraX/CameraXState.kt`: the Preview's target rotation is pinned to `ROTATION_0`, so
  `previewSize` is always the picture's natural shape and no longer depends on the display rotation at bind time.
* `lib/src/widgets/preview/awesome_camera_preview.dart`: reads the display rotation (0..3) from the app over
  `MethodChannel('ajour/display')`, method `rotation` (implemented in the app's `MainActivity.kt`), and again on every
  metrics change. The texture is turned by `(-rotation) % 4` quarter turns and the box it is drawn in follows the shape
  of the *turned* picture (swapped for an odd number of turns), never the window shape, so it is never stretched.
* `lib/src/widgets/preview/awesome_preview_fit.dart`: the preview box gets an explicit width so `alignment` centres
  it; the app's horizontal `previewPadding` is no longer applied (it assumed a picture shape that is wrong for landscape).

Android only. iOS and a normal portrait window (rotation 0) behave like stock 2.5.0.

## Verification status
* Pixel Tablet emulator, Android 17: 16:9, 4:3 and 1:1 previews are undistorted, centred and match the saved photo.
* NOT verified on a real portrait-natural tablet (Galaxy Tab S10 FE / SM-X730, Tab A7). There the picture is turned by
  the display rotation, so a landscape window should show a full-width landscape preview and a landscape photo.

## Upgrading
When camerawesome is upgraded, re-apply the three changes above, or drop the fork if the plugin handles landscape
windows itself.
