import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:camerawesome/pigeon.dart';
import 'package:camerawesome/src/orchestrator/camera_context.dart';
import 'package:flutter_test/flutter_test.dart';

CameraContext _createContext({
  OnPermissionsResult? onPermissionsResult,
}) {
  return CameraContext.create(
    SensorConfig.single(sensor: Sensor.position(SensorPosition.back)),
    initialCaptureMode: CaptureMode.photo,
    saveConfig: SaveConfig.photo(),
    exifPreferences: ExifPreferences(saveGPSLocation: false),
    filter: AwesomeFilter.None,
    enablePhysicalButton: false,
    onPermissionsResult: onPermissionsResult,
  );
}

void main() {
  test('onPermissionsResult is forwarded to the preparing camera state', () {
    void onPermissionsResult(bool granted) {}

    final context = _createContext(onPermissionsResult: onPermissionsResult);

    final preparingState = context.state as PreparingCameraState;
    expect(preparingState.onPermissionsResult, same(onPermissionsResult));
  });

  test('preparing camera state has no permission callback by default', () {
    final context = _createContext();

    final preparingState = context.state as PreparingCameraState;
    expect(preparingState.onPermissionsResult, isNull);
  });
}
