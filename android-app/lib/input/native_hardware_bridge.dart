import 'dart:async';
import 'package:flutter/services.dart';

/// Streams landscape steering angle in radians from Android SensorManager
/// (TYPE_GAME_ROTATION_VECTOR with accel+gyro fallback) and triggers crisp haptics.
class NativeHardwareBridge {
  static const EventChannel _tiltChannel = EventChannel('com.customcontroller/tilt_sensor');
  static const MethodChannel _hapticsChannel = MethodChannel('com.customcontroller/haptics');

  StreamSubscription<dynamic>? _tiltSub;

  void startTiltListening(void Function(double angleRad) onAngle) {
    _tiltSub?.cancel();
    _tiltSub = _tiltChannel.receiveBroadcastStream().listen(
      (event) {
        if (event is num) {
          onAngle(event.toDouble());
        }
      },
      onError: (_) {
        // Sensor unavailable on emulator/headless device
      },
    );
  }

  void stopTiltListening() {
    _tiltSub?.cancel();
    _tiltSub = null;
  }

  Future<void> triggerShiftHaptic() async {
    try {
      await _hapticsChannel.invokeMethod<void>('tick');
    } on MissingPluginException {
      // Ignore in unit tests
    }
  }
}
