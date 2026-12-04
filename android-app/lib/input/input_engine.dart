import 'dart:async';
import '../protocol/protocol_packet.dart';
import '../protocol/xbox_buttons.dart';
import 'input_math.dart';

enum SteeringMode {
  slider('slider', 'Touch Slider'),
  joystick('joystick', 'Analog Stick'),
  wheel('wheel', 'Wheel'),
  tilt('tilt', 'Motion Tilt');

  const SteeringMode(this.id, this.label);
  final String id;
  final String label;

  static SteeringMode fromId(String? id) {
    for (final mode in SteeringMode.values) {
      if (mode.id == id) return mode;
    }
    return SteeringMode.slider;
  }
}

/// Separate real-time input processing engine isolated from Flutter UI animations.
/// Tracks active multitouch pointer IDs, enforces immediate neutralization on release,
/// handles one-shot gear shifts, reverse hold/toggle modes, and tilt fusion.
class InputStateManager {
  double _throttle = 0.0;
  double _brake = 0.0;

  // Steering inputs per mode (only active mode drives LX unless joystick Y is active)
  double _steerSliderX = 0.0;
  double _wheelX = 0.0;
  double _joystickX = 0.0;
  double _joystickY = 0.0;
  double _tiltRawAngleRad = 0.0;
  double _tiltNeutralAngleRad = 0.0;
  double _tiltSmoothedX = 0.0;

  // Camera inputs
  double _cameraX = 0.0;
  double _cameraY = 0.0;

  // Active steering configuration
  SteeringMode steeringMode = SteeringMode.slider;
  bool tiltEnabled = true;
  double tiltMaxDegrees = 35.0;
  double tiltSensitivity = 1.0;
  double tiltDeadzone = 0.05;
  double tiltSmoothing = 0.18;
  bool tiltInvert = false;

  // Digital buttons held directly by pointer ID
  final Map<int, int> _heldPointerButtons = <int, int>{};

  // Reverse state (dedicated control, separate from analog brake)
  bool reverseToggleMode = false;
  bool _reverseToggled = false;
  bool _reverseHeld = false;
  int reverseButtonMask = XboxButtons.x;

  // One-shot pulse states (e.g. shift up / shift down)
  int _pulseButtonsMask = 0;
  final Map<int, Timer> _pulseTimers = <int, Timer>{};

  // D-pad directional mask
  int _dpadMask = 0;

  // Listeners notified when input state changes (throttled or direct)
  void Function(NormalizedGamepadState state)? onStateUpdated;

  double get throttle => _throttle;
  double get brake => _brake;
  double get tiltRawAngleRad => _tiltRawAngleRad;
  double get tiltNeutralAngleRad => _tiltNeutralAngleRad;
  double get tiltSteeringValue => _tiltSmoothedX;
  bool get isReverseActive => reverseToggleMode ? _reverseToggled : _reverseHeld;

  void setThrottle(double value) {
    _throttle = value.clamp(0.0, 1.0);
    _emit();
  }

  void setBrake(double value) {
    _brake = value.clamp(0.0, 1.0);
    _emit();
  }

  void setSteeringSlider(double value) {
    _steerSliderX = value.clamp(-1.0, 1.0);
    _emit();
  }

  void setSteeringWheel(double value) {
    _wheelX = value.clamp(-1.0, 1.0);
    _emit();
  }

  void setLeftJoystick(double x, double y) {
    _joystickX = x.clamp(-1.0, 1.0);
    _joystickY = y.clamp(-1.0, 1.0);
    _emit();
  }

  void setCamera(double x, double y) {
    _cameraX = x.clamp(-1.0, 1.0);
    _cameraY = y.clamp(-1.0, 1.0);
    _emit();
  }

  void setCameraX(double x) {
    _cameraX = x.clamp(-1.0, 1.0);
    _emit();
  }

  void setCameraY(double y) {
    _cameraY = y.clamp(-1.0, 1.0);
    _emit();
  }

  void updateTiltAngleRad(double angleRad) {
    _tiltRawAngleRad = angleRad;
    final target = (steeringMode == SteeringMode.tilt && tiltEnabled)
        ? InputMath.mapTiltSteering(
            currentAngleRad: angleRad,
            neutralAngleRad: _tiltNeutralAngleRad,
            maxTiltDegrees: tiltMaxDegrees,
            deadzone: tiltDeadzone,
            sensitivity: tiltSensitivity,
            invert: tiltInvert,
          )
        : 0.0;
    _tiltSmoothedX = InputMath.lowLagSmooth(_tiltSmoothedX, target, tiltSmoothing);
    if (steeringMode == SteeringMode.tilt) {
      _emit();
    }
  }

  void calibrateTiltNeutral() {
    _tiltNeutralAngleRad = _tiltRawAngleRad;
    _tiltSmoothedX = 0.0;
    _emit();
  }

  void resetTiltCalibration() {
    _tiltNeutralAngleRad = 0.0;
    _tiltSmoothedX = 0.0;
    _emit();
  }

  void setPointerButtonDown(int pointerId, int buttonMask) {
    _heldPointerButtons[pointerId] = buttonMask;
    _emit();
  }

  void setPointerButtonUp(int pointerId) {
    if (_heldPointerButtons.remove(pointerId) != null) {
      _emit();
    }
  }

  void setDpadMask(int mask) {
    _dpadMask = mask & (XboxButtons.dpadUp | XboxButtons.dpadDown | XboxButtons.dpadLeft | XboxButtons.dpadRight);
    _emit();
  }

  void triggerReverseDown() {
    if (reverseToggleMode) {
      _reverseToggled = !_reverseToggled;
    } else {
      _reverseHeld = true;
    }
    _emit();
  }

  void triggerReverseUp() {
    if (!reverseToggleMode) {
      _reverseHeld = false;
      _emit();
    }
  }

  /// Fires one distinct button tap for gear shifting (non-repeating unless repeatMode enabled).
  void triggerOneShotButton(int buttonMask, {Duration pulseDuration = const Duration(milliseconds: 65)}) {
    _pulseTimers[buttonMask]?.cancel();
    _pulseButtonsMask |= buttonMask;
    _emit();

    _pulseTimers[buttonMask] = Timer(pulseDuration, () {
      _pulseButtonsMask &= ~buttonMask;
      _pulseTimers.remove(buttonMask);
      _emit();
    });
  }

  /// Releases every active control immediately (used on disconnect or profile switch).
  void neutralizeAll() {
    _throttle = 0.0;
    _brake = 0.0;
    _steerSliderX = 0.0;
    _joystickX = 0.0;
    _joystickY = 0.0;
    _tiltSmoothedX = 0.0;
    _cameraX = 0.0;
    _cameraY = 0.0;
    _heldPointerButtons.clear();
    _reverseHeld = false;
    _reverseToggled = false;
    _dpadMask = 0;
    _pulseButtonsMask = 0;
    for (final timer in _pulseTimers.values) {
      timer.cancel();
    }
    _pulseTimers.clear();
    _emit();
  }

  NormalizedGamepadState buildSnapshot() {
    double lx;
    double ly;
    switch (steeringMode) {
      case SteeringMode.slider:
        lx = _steerSliderX;
        ly = 0.0;
      case SteeringMode.joystick:
        lx = _joystickX;
        ly = _joystickY;
      case SteeringMode.wheel:
        lx = _wheelX;
        ly = 0.0;
      case SteeringMode.tilt:
        lx = tiltEnabled ? _tiltSmoothedX : 0.0;
        ly = 0.0;
    }

    var buttons = _dpadMask | _pulseButtonsMask;
    for (final mask in _heldPointerButtons.values) {
      buttons |= mask;
    }
    if (isReverseActive) {
      buttons |= reverseButtonMask;
    }

    return NormalizedGamepadState(
      leftStickX: lx,
      leftStickY: ly,
      rightStickX: _cameraX,
      rightStickY: _cameraY,
      leftTrigger: _brake,
      rightTrigger: _throttle,
      buttons: buttons,
    );
  }

  void _emit() {
    onStateUpdated?.call(buildSnapshot());
  }

  void dispose() {
    for (final timer in _pulseTimers.values) {
      timer.cancel();
    }
    _pulseTimers.clear();
  }
}
