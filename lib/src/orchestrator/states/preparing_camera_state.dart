import 'dart:async';
import 'dart:io';

import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:camerawesome/pigeon.dart';
import 'package:camerawesome/src/orchestrator/exceptions/camera_states_exceptions.dart';
import 'package:camerawesome/src/orchestrator/models/camera_physical_button.dart';

/// When is not ready
class PreparingCameraState extends CameraState {
  /// this is the next state we are preparing to
  final CaptureMode nextCaptureMode;

  /// plugin user can execute some code once the permission has been granted
  final OnPermissionsResult? onPermissionsResult;

  PreparingCameraState(
    super.cameraContext,
    this.nextCaptureMode, {
    this.onPermissionsResult,
  });

  @override
  CaptureMode? get captureMode => null;

  Future<void> start() async {
    final filter = cameraContext.filterController.valueOrNull;
    if (filter != null) {
      await setFilter(filter);
    }
    switch (nextCaptureMode) {
      case CaptureMode.photo:
        await _startPhotoMode();
        break;
      case CaptureMode.video:
        await _startVideoMode();
        break;
      case CaptureMode.preview:
        await _startPreviewMode();
        break;
      case CaptureMode.analysis_only:
        await _startAnalysisMode();
        break;
    }
    // Closed before the camera was set up.
    if (!_isReady) return;
    await cameraContext.analysisController?.setup();
    if (nextCaptureMode == CaptureMode.analysis_only) {
      // Analysis controller needs to be setup before going to AnalysisCameraState
      cameraContext.changeState(AnalysisCameraState.from(cameraContext));
    }

    if (cameraContext.enablePhysicalButton) {
      initPhysicalButton();
    }
  }

  /// subscription for permissions
  StreamSubscription? _permissionStreamSub;

  /// subscription for physical button
  StreamSubscription? _physicalButtonStreamSub;

  // FIXME: Remove enableImageStream & enablePhysicalButton options here
  Future<void> initPermissions(
    SensorConfig sensorConfig, {
    required bool enableImageStream,
    required bool enablePhysicalButton,
  }) async {
    // wait user accept permissions to init widget completely on android
    if (Platform.isAndroid) {
      _permissionStreamSub = CamerawesomePlugin.listenPermissionResult()!.listen((res) {
        // While a setup is running, it carries on with the permission granted.
        if (res && !_isReady && !_settingUp) {
          _init(
            enableImageStream: enableImageStream,
            enablePhysicalButton: enablePhysicalButton,
          );
        }
        if (onPermissionsResult != null) {
          onPermissionsResult!(res);
        }
      });
    }
    final grantedPermissions = await CamerawesomePlugin.checkAndRequestPermissions(
      cameraContext.exifPreferences.saveGPSLocation,
      checkCameraPermissions: true,
      checkMicrophonePermissions: cameraContext.initialCaptureMode == CaptureMode.video,
    );
    if (cameraContext.exifPreferences.saveGPSLocation &&
        !(grantedPermissions?.contains(CamerAwesomePermission.location) == true)) {
      cameraContext.exifPreferences = ExifPreferences(saveGPSLocation: false);
      cameraContext.state.when(
        onPhotoMode: (pm) => pm.shouldSaveGpsLocation(false),
      );
    }
    if (onPermissionsResult != null) {
      onPermissionsResult!(
        grantedPermissions?.hasRequiredPermissions() == true,
      );
    }
  }

  void initPhysicalButton() {
    _physicalButtonStreamSub?.cancel();
    _physicalButtonStreamSub = CamerawesomePlugin.listenPhysicalButton()!.listen((res) async {
      if (res == CameraPhysicalButton.volume_down || res == CameraPhysicalButton.volume_up) {
        cameraContext.state.when(
          onPhotoMode: (pm) => pm.takePhoto(),
          onVideoMode: (vm) => vm.startRecording(),
          onVideoRecordingMode: (vrm) => vrm.stopRecording(),
        );
      }
    });
  }

  @override
  void setState(CaptureMode captureMode) {
    throw CameraNotReadyException(
      message: '''You can't change current state while camera is in PreparingCameraState''',
    );
  }

  /////////////////////////////////////
  // PRIVATES
  /////////////////////////////////////

  Future _startVideoMode() async {
    await Future.delayed(const Duration(milliseconds: 500));
    final ready = await _init(
      enableImageStream: cameraContext.imageAnalysisEnabled,
      enablePhysicalButton: cameraContext.enablePhysicalButton,
    );
    if (!ready) return;
    await sensorConfig.setZoomToOneX(onlyIfUnset: true);
    // Start camera BEFORE changing state to ensure frames are flowing
    // when the UI shows the record button. The native start() method
    // blocks until the first frame is received.
    await CamerawesomePlugin.start();
    cameraContext.changeState(VideoCameraState.from(cameraContext));

    return CamerawesomePlugin.start();
  }

  Future _startPhotoMode() async {
    await Future.delayed(const Duration(milliseconds: 500));
    final ready = await _init(
      enableImageStream: cameraContext.imageAnalysisEnabled,
      enablePhysicalButton: cameraContext.enablePhysicalButton,
    );
    if (!ready) return;
    await sensorConfig.setZoomToOneX(onlyIfUnset: true);
    // Start camera BEFORE changing state to ensure frames are flowing.
    // The native start() method blocks until the first frame is received.
    await CamerawesomePlugin.start();
    cameraContext.changeState(PhotoCameraState.from(cameraContext));

    return CamerawesomePlugin.start();
  }

  Future _startPreviewMode() async {
    await Future.delayed(const Duration(milliseconds: 500));
    final ready = await _init(
      enableImageStream: cameraContext.imageAnalysisEnabled,
      enablePhysicalButton: cameraContext.enablePhysicalButton,
    );
    if (!ready) return;
    await sensorConfig.setZoomToOneX(onlyIfUnset: true);
    // Start camera BEFORE changing state to ensure frames are flowing.
    // The native start() method blocks until the first frame is received.
    await CamerawesomePlugin.start();
    cameraContext.changeState(PreviewCameraState.from(cameraContext));

    return CamerawesomePlugin.start();
  }

  Future _startAnalysisMode() async {
    await Future.delayed(const Duration(milliseconds: 500));
    final ready = await _init(
      enableImageStream: cameraContext.imageAnalysisEnabled,
      enablePhysicalButton: cameraContext.enablePhysicalButton,
    );
    if (!ready) return;

    // On iOS, we need to start the camera to get the first frame because there
    // is no "AnalysisMode" at all.
    if (Platform.isIOS) {
      return CamerawesomePlugin.start();
    }
  }

  bool _isReady = false;

  /// Set by [dispose], for example when the camera's page closes.
  bool _disposed = false;

  /// True while [CamerawesomePlugin.init] waits for the platform to set the camera up. On
  /// Android that includes waiting for CameraX to start, which can take seconds.
  bool _settingUp = false;

  // TODO Refactor this (make it stream providing state)
  /// Returns false, without setting the camera up, if this state was disposed first.
  Future<bool> _init({
    required bool enableImageStream,
    required bool enablePhysicalButton,
  }) async {
    if (_disposed) return false;
    initPermissions(
      sensorConfig,
      enableImageStream: enableImageStream,
      enablePhysicalButton: enablePhysicalButton,
    );
    _settingUp = true;
    try {
      await CamerawesomePlugin.init(
        sensorConfig,
        enableImageStream,
        enablePhysicalButton,
        captureMode: nextCaptureMode,
        exifPreferences: cameraContext.exifPreferences,
        videoOptions: saveConfig?.videoOptions,
        mirrorFrontCamera: saveConfig?.mirrorFrontCamera ?? false,
      );
    } finally {
      _settingUp = false;
    }
    // Disposed during the setup, so dispose() has already stopped the camera.
    if (_disposed) return false;
    _isReady = true;
    return _isReady;
  }

  @override
  void dispose() {
    _disposed = true;
    if (_settingUp) {
      // CamerawesomePlugin.stop() ignores a camera that hasn't started yet, so stop this one
      // here. On Android, that cancels the setup before it opens the camera.
      unawaited(CameraInterface().stop().catchError((_) => false));
    }
    _permissionStreamSub?.cancel();
    _physicalButtonStreamSub?.cancel();
  }
}
