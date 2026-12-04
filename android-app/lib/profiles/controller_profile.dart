import 'dart:convert';
import '../input/input_engine.dart';
import '../protocol/xbox_buttons.dart';

enum ControlKind {
  throttleBar,
  brakeBar,
  steeringSlider,
  steeringWheel,
  leftJoystick,
  rightJoystick,
  cameraSliderH,
  cameraSliderV,
  reverseButton,
  shiftUpButton,
  shiftDownButton,
  handbrakeButton,
  hornButton,
  cameraResetButton,
  dpad,
  faceA,
  faceB,
  faceX,
  faceY,
  bumperLb,
  bumperRb,
  triggerLt,
  triggerRt,
  buttonStart,
  buttonView,
  stickClickLs,
  stickClickRs,
  customButton,
}

/// Normalized [0..1] screen rectangle + control tuning parameters.
/// Persisted independently per profile so app updates never wipe user layouts.
class ControlLayoutItem {
  ControlLayoutItem({
    required this.id,
    required this.kind,
    required this.label,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.opacity = 0.88,
    this.enabled = true,
    this.vertical = true,
    this.sensitivity = 1.0,
    this.deadzone = 0.05,
    this.responseExponent = 1.0,
    this.springToCenter = true,
    this.invert = false,
    this.buttonMask = XboxButtons.none,
    this.toggleMode = false,
    this.repeatOnHold = false,
    this.accidentalTapGuard = false,
    this.horizontalDominant = false,
  });

  final String id;
  final ControlKind kind;
  String label;
  double x; // center X in [0..1]
  double y; // center Y in [0..1]
  double width; // fraction of screen width [0.05..0.6]
  double height; // fraction of screen height [0.07..0.85]
  double opacity;
  bool enabled;
  bool vertical;
  double sensitivity;
  double deadzone;
  double responseExponent;
  bool springToCenter;
  bool invert;
  int buttonMask;
  bool toggleMode;
  bool repeatOnHold;
  bool accidentalTapGuard;
  bool horizontalDominant;

  ControlLayoutItem copy() => ControlLayoutItem(
        id: id,
        kind: kind,
        label: label,
        x: x,
        y: y,
        width: width,
        height: height,
        opacity: opacity,
        enabled: enabled,
        vertical: vertical,
        sensitivity: sensitivity,
        deadzone: deadzone,
        responseExponent: responseExponent,
        springToCenter: springToCenter,
        invert: invert,
        buttonMask: buttonMask,
        toggleMode: toggleMode,
        repeatOnHold: repeatOnHold,
        accidentalTapGuard: accidentalTapGuard,
        horizontalDominant: horizontalDominant,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'label': label,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'opacity': opacity,
        'enabled': enabled,
        'vertical': vertical,
        'sensitivity': sensitivity,
        'deadzone': deadzone,
        'responseExponent': responseExponent,
        'springToCenter': springToCenter,
        'invert': invert,
        'buttonMask': buttonMask,
        'toggleMode': toggleMode,
        'repeatOnHold': repeatOnHold,
        'accidentalTapGuard': accidentalTapGuard,
        'horizontalDominant': horizontalDominant,
      };

  factory ControlLayoutItem.fromJson(Map<String, dynamic> json) {
    final kindName = json['kind'] as String? ?? 'customButton';
    final kind = ControlKind.values.firstWhere(
      (k) => k.name == kindName,
      orElse: () => ControlKind.customButton,
    );
    return ControlLayoutItem(
      id: json['id'] as String? ?? kindName,
      kind: kind,
      label: json['label'] as String? ?? kindName,
      x: (json['x'] as num?)?.toDouble() ?? 0.5,
      y: (json['y'] as num?)?.toDouble() ?? 0.5,
      width: (json['width'] as num?)?.toDouble() ?? 0.12,
      height: (json['height'] as num?)?.toDouble() ?? 0.16,
      opacity: (json['opacity'] as num?)?.toDouble() ?? 0.88,
      enabled: json['enabled'] as bool? ?? true,
      vertical: json['vertical'] as bool? ?? true,
      sensitivity: (json['sensitivity'] as num?)?.toDouble() ?? 1.0,
      deadzone: (json['deadzone'] as num?)?.toDouble() ?? 0.05,
      responseExponent: (json['responseExponent'] as num?)?.toDouble() ?? 1.0,
      springToCenter: json['springToCenter'] as bool? ?? true,
      invert: json['invert'] as bool? ?? false,
      buttonMask: (json['buttonMask'] as num?)?.toInt() ?? XboxButtons.none,
      toggleMode: json['toggleMode'] as bool? ?? false,
      repeatOnHold: json['repeatOnHold'] as bool? ?? false,
      accidentalTapGuard: json['accidentalTapGuard'] as bool? ?? false,
      horizontalDominant: json['horizontalDominant'] as bool? ?? false,
    );
  }
}

class TiltSteeringConfig {
  TiltSteeringConfig({
    this.enabled = true,
    this.maxTiltDegrees = 35.0,
    this.sensitivity = 1.0,
    this.deadzone = 0.05,
    this.smoothing = 0.16,
    this.invert = false,
  });

  bool enabled;
  double maxTiltDegrees;
  double sensitivity;
  double deadzone;
  double smoothing;
  bool invert;

  TiltSteeringConfig copy() => TiltSteeringConfig(
        enabled: enabled,
        maxTiltDegrees: maxTiltDegrees,
        sensitivity: sensitivity,
        deadzone: deadzone,
        smoothing: smoothing,
        invert: invert,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'maxTiltDegrees': maxTiltDegrees,
        'sensitivity': sensitivity,
        'deadzone': deadzone,
        'smoothing': smoothing,
        'invert': invert,
      };

  factory TiltSteeringConfig.fromJson(Map<String, dynamic> json) => TiltSteeringConfig(
        enabled: json['enabled'] as bool? ?? true,
        maxTiltDegrees: (json['maxTiltDegrees'] as num?)?.toDouble() ?? 35.0,
        sensitivity: (json['sensitivity'] as num?)?.toDouble() ?? 1.0,
        deadzone: (json['deadzone'] as num?)?.toDouble() ?? 0.05,
        smoothing: (json['smoothing'] as num?)?.toDouble() ?? 0.16,
        invert: json['invert'] as bool? ?? false,
      );
}

class ControllerProfileConfig {
  ControllerProfileConfig({
    required this.profileId,
    required this.isDrivingProfile,
    required this.steeringMode,
    required this.tiltConfig,
    required this.controls,
    this.hapticFeedback = true,
    this.schemaVersion = 1,
  });

  final ControllerProfileId profileId;
  final bool isDrivingProfile;
  SteeringMode steeringMode;
  TiltSteeringConfig tiltConfig;
  List<ControlLayoutItem> controls;
  bool hapticFeedback;
  int schemaVersion;

  ControllerProfileConfig copy() => ControllerProfileConfig(
        profileId: profileId,
        isDrivingProfile: isDrivingProfile,
        steeringMode: steeringMode,
        tiltConfig: tiltConfig.copy(),
        controls: controls.map((c) => c.copy()).toList(),
        hapticFeedback: hapticFeedback,
        schemaVersion: schemaVersion,
      );

  String toJsonString() => jsonEncode({
        'schemaVersion': schemaVersion,
        'profileId': profileId.wireSlug,
        'isDrivingProfile': isDrivingProfile,
        'steeringMode': steeringMode.id,
        'hapticFeedback': hapticFeedback,
        'tiltConfig': tiltConfig.toJson(),
        'controls': controls.map((c) => c.toJson()).toList(),
      });

  factory ControllerProfileConfig.fromJsonString(String raw, ControllerProfileId fallbackId) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final id = ControllerProfileId.fromSlug(map['profileId'] as String? ?? fallbackId.wireSlug);
    final isDriving = map['isDrivingProfile'] as bool? ?? (id != ControllerProfileId.rocketLeague);
    final controlsRaw = (map['controls'] as List<dynamic>? ?? const [])
        .map((e) => ControlLayoutItem.fromJson(e as Map<String, dynamic>))
        .toList();

    return ControllerProfileConfig(
      profileId: id,
      isDrivingProfile: isDriving,
      steeringMode: SteeringMode.fromId(map['steeringMode'] as String?),
      tiltConfig: map['tiltConfig'] is Map<String, dynamic>
          ? TiltSteeringConfig.fromJson(map['tiltConfig'] as Map<String, dynamic>)
          : TiltSteeringConfig(),
      controls: controlsRaw,
      hapticFeedback: map['hapticFeedback'] as bool? ?? true,
      schemaVersion: (map['schemaVersion'] as num?)?.toInt() ?? 1,
    );
  }

  static ControllerProfileConfig defaultFor(ControllerProfileId id) {
    switch (id) {
      case ControllerProfileId.forzaHorizon:
        return _defaultDrivingProfile(
          id: ControllerProfileId.forzaHorizon,
          reverseButton: XboxButtons.b, // Forza default / remappable
          shiftUpButton: XboxButtons.b,
          shiftDownButton: XboxButtons.x,
          handbrakeButton: XboxButtons.a,
          hornButton: XboxButtons.leftThumb,
          handbrakeEnabled: false,
          hornEnabled: false,
        );
      case ControllerProfileId.gtaV:
        return _defaultDrivingProfile(
          id: ControllerProfileId.gtaV,
          reverseButton: XboxButtons.x,
          shiftUpButton: XboxButtons.rightShoulder,
          shiftDownButton: XboxButtons.leftShoulder,
          handbrakeButton: XboxButtons.rightShoulder,
          hornButton: XboxButtons.leftThumb,
          handbrakeEnabled: true,
          hornEnabled: true,
        );
      case ControllerProfileId.custom:
        return _defaultDrivingProfile(
          id: ControllerProfileId.custom,
          reverseButton: XboxButtons.x,
          shiftUpButton: XboxButtons.b,
          shiftDownButton: XboxButtons.a,
          handbrakeButton: XboxButtons.rightShoulder,
          hornButton: XboxButtons.leftThumb,
          handbrakeEnabled: false,
          hornEnabled: false,
        );
      case ControllerProfileId.rocketLeague:
        return _defaultRocketLeagueProfile();
    }
  }

  static ControllerProfileConfig _defaultDrivingProfile({
    required ControllerProfileId id,
    required int reverseButton,
    required int shiftUpButton,
    required int shiftDownButton,
    required int handbrakeButton,
    required int hornButton,
    required bool handbrakeEnabled,
    required bool hornEnabled,
  }) {
    return ControllerProfileConfig(
      profileId: id,
      isDrivingProfile: true,
      steeringMode: SteeringMode.slider,
      tiltConfig: TiltSteeringConfig(),
      controls: [
        // Right side: Large vertical Acceleration Bar (RT)
        ControlLayoutItem(
          id: 'throttle',
          kind: ControlKind.throttleBar,
          label: 'THROTTLE',
          x: 0.90,
          y: 0.54,
          width: 0.12,
          height: 0.68,
          opacity: 0.92,
          vertical: true,
        ),
        // Right-inner: Vertical Brake Bar (LT)
        ControlLayoutItem(
          id: 'brake',
          kind: ControlKind.brakeBar,
          label: 'BRAKE',
          x: 0.75,
          y: 0.58,
          width: 0.10,
          height: 0.56,
          opacity: 0.90,
          vertical: true,
        ),
        // Left side: Steering Slider (Mode A)
        ControlLayoutItem(
          id: 'steer_slider',
          kind: ControlKind.steeringSlider,
          label: 'STEERING',
          x: 0.24,
          y: 0.66,
          width: 0.36,
          height: 0.22,
          opacity: 0.92,
          vertical: false,
          deadzone: 0.04,
          sensitivity: 1.0,
          springToCenter: true,
        ),
        // Left side alternative: Analog Joystick (Mode B)
        ControlLayoutItem(
          id: 'steer_joystick',
          kind: ControlKind.leftJoystick,
          label: 'STEER STICK',
          x: 0.22,
          y: 0.64,
          width: 0.22,
          height: 0.42,
          opacity: 0.90,
          deadzone: 0.06,
          sensitivity: 1.0,
          responseExponent: 1.15,
          horizontalDominant: true,
        ),
        // Left side alternative: Touchscreen Steering Wheel (Mode C)
        ControlLayoutItem(
          id: 'steer_wheel',
          kind: ControlKind.steeringWheel,
          label: 'WHEEL',
          x: 0.20,
          y: 0.65,
          width: 0.25,
          height: 0.46,
          opacity: 0.94,
          deadzone: 0.03,
          sensitivity: 1.0,
          springToCenter: true,
        ),
        // Top-Center: Camera Horizontal Slider (RS X)
        ControlLayoutItem(
          id: 'camera_h',
          kind: ControlKind.cameraSliderH,
          label: 'CAMERA',
          x: 0.50,
          y: 0.20,
          width: 0.30,
          height: 0.13,
          opacity: 0.85,
          vertical: false,
          deadzone: 0.06,
          sensitivity: 1.0,
        ),
        // Optional Vertical Camera Slider (RS Y, hidden by default)
        ControlLayoutItem(
          id: 'camera_v',
          kind: ControlKind.cameraSliderV,
          label: 'CAM Y',
          x: 0.64,
          y: 0.32,
          width: 0.08,
          height: 0.28,
          opacity: 0.80,
          enabled: false,
          vertical: true,
          deadzone: 0.06,
          sensitivity: 1.0,
        ),
        // Gear Shifting: Shift Up & Shift Down
        ControlLayoutItem(
          id: 'shift_up',
          kind: ControlKind.shiftUpButton,
          label: 'SHIFT +',
          x: 0.56,
          y: 0.48,
          width: 0.11,
          height: 0.16,
          buttonMask: shiftUpButton,
        ),
        ControlLayoutItem(
          id: 'shift_down',
          kind: ControlKind.shiftDownButton,
          label: 'SHIFT -',
          x: 0.56,
          y: 0.68,
          width: 0.11,
          height: 0.16,
          buttonMask: shiftDownButton,
        ),
        // Dedicated Reverse Control
        ControlLayoutItem(
          id: 'reverse',
          kind: ControlKind.reverseButton,
          label: 'REV',
          x: 0.42,
          y: 0.42,
          width: 0.10,
          height: 0.15,
          buttonMask: reverseButton,
          toggleMode: false,
          accidentalTapGuard: false,
        ),
        // Optional Controls (Handbrake, Horn, Cam Reset)
        ControlLayoutItem(
          id: 'handbrake',
          kind: ControlKind.handbrakeButton,
          label: 'H-BRAKE',
          x: 0.62,
          y: 0.86,
          width: 0.12,
          height: 0.14,
          enabled: handbrakeEnabled,
          buttonMask: handbrakeButton,
        ),
        ControlLayoutItem(
          id: 'horn',
          kind: ControlKind.hornButton,
          label: 'HORN',
          x: 0.30,
          y: 0.24,
          width: 0.10,
          height: 0.13,
          enabled: hornEnabled,
          buttonMask: hornButton,
        ),
        ControlLayoutItem(
          id: 'cam_reset',
          kind: ControlKind.cameraResetButton,
          label: 'CAM RST',
          x: 0.72,
          y: 0.20,
          width: 0.10,
          height: 0.12,
          enabled: false,
          buttonMask: XboxButtons.rightThumb,
        ),
        ControlLayoutItem(
          id: 'start_btn',
          kind: ControlKind.buttonStart,
          label: 'MENU',
          x: 0.12,
          y: 0.18,
          width: 0.09,
          height: 0.10,
          enabled: true,
          buttonMask: XboxButtons.start,
        ),
      ],
    );
  }

  static ControllerProfileConfig _defaultRocketLeagueProfile() {
    return ControllerProfileConfig(
      profileId: ControllerProfileId.rocketLeague,
      isDrivingProfile: false,
      steeringMode: SteeringMode.joystick,
      tiltConfig: TiltSteeringConfig(enabled: false),
      controls: [
        // Top Shoulder / Triggers
        ControlLayoutItem(
          id: 'rl_lt',
          kind: ControlKind.triggerLt,
          label: 'LT (BRAKE/REV)',
          x: 0.14,
          y: 0.18,
          width: 0.14,
          height: 0.14,
          vertical: false,
        ),
        ControlLayoutItem(
          id: 'rl_lb',
          kind: ControlKind.bumperLb,
          label: 'LB',
          x: 0.29,
          y: 0.18,
          width: 0.11,
          height: 0.12,
          buttonMask: XboxButtons.leftShoulder,
        ),
        ControlLayoutItem(
          id: 'rl_rb',
          kind: ControlKind.bumperRb,
          label: 'RB',
          x: 0.71,
          y: 0.18,
          width: 0.11,
          height: 0.12,
          buttonMask: XboxButtons.rightShoulder,
        ),
        ControlLayoutItem(
          id: 'rl_rt',
          kind: ControlKind.triggerRt,
          label: 'RT (GAS)',
          x: 0.86,
          y: 0.18,
          width: 0.14,
          height: 0.14,
          vertical: false,
        ),
        // Center: View & Start
        ControlLayoutItem(
          id: 'rl_view',
          kind: ControlKind.buttonView,
          label: 'VIEW',
          x: 0.43,
          y: 0.19,
          width: 0.09,
          height: 0.10,
          buttonMask: XboxButtons.back,
        ),
        ControlLayoutItem(
          id: 'rl_start',
          kind: ControlKind.buttonStart,
          label: 'START',
          x: 0.57,
          y: 0.19,
          width: 0.09,
          height: 0.10,
          buttonMask: XboxButtons.start,
        ),
        // Left side: Left Stick + D-pad + LS Click
        ControlLayoutItem(
          id: 'rl_ls',
          kind: ControlKind.leftJoystick,
          label: 'L STICK',
          x: 0.16,
          y: 0.48,
          width: 0.21,
          height: 0.40,
          deadzone: 0.07,
          sensitivity: 1.0,
          responseExponent: 1.1,
        ),
        ControlLayoutItem(
          id: 'rl_dpad',
          kind: ControlKind.dpad,
          label: 'D-PAD',
          x: 0.34,
          y: 0.76,
          width: 0.16,
          height: 0.30,
        ),
        ControlLayoutItem(
          id: 'rl_l3',
          kind: ControlKind.stickClickLs,
          label: 'L3',
          x: 0.14,
          y: 0.82,
          width: 0.08,
          height: 0.12,
          buttonMask: XboxButtons.leftThumb,
        ),
        // Right side: A, B, X, Y + Right Stick + RS Click
        ControlLayoutItem(
          id: 'rl_y',
          kind: ControlKind.faceY,
          label: 'Y',
          x: 0.84,
          y: 0.38,
          width: 0.08,
          height: 0.14,
          buttonMask: XboxButtons.y,
        ),
        ControlLayoutItem(
          id: 'rl_x',
          kind: ControlKind.faceX,
          label: 'X',
          x: 0.76,
          y: 0.51,
          width: 0.08,
          height: 0.14,
          buttonMask: XboxButtons.x,
        ),
        ControlLayoutItem(
          id: 'rl_b',
          kind: ControlKind.faceB,
          label: 'B',
          x: 0.92,
          y: 0.51,
          width: 0.08,
          height: 0.14,
          buttonMask: XboxButtons.b,
        ),
        ControlLayoutItem(
          id: 'rl_a',
          kind: ControlKind.faceA,
          label: 'A',
          x: 0.84,
          y: 0.64,
          width: 0.08,
          height: 0.14,
          buttonMask: XboxButtons.a,
        ),
        ControlLayoutItem(
          id: 'rl_rs',
          kind: ControlKind.rightJoystick,
          label: 'R STICK',
          x: 0.63,
          y: 0.74,
          width: 0.18,
          height: 0.34,
          deadzone: 0.08,
          sensitivity: 1.0,
        ),
        ControlLayoutItem(
          id: 'rl_r3',
          kind: ControlKind.stickClickRs,
          label: 'R3',
          x: 0.86,
          y: 0.84,
          width: 0.08,
          height: 0.12,
          buttonMask: XboxButtons.rightThumb,
        ),
      ],
    );
  }

  static const List<({ControlKind kind, String label})> paletteControls = [
    (kind: ControlKind.faceA, label: 'A'),
    (kind: ControlKind.faceB, label: 'B'),
    (kind: ControlKind.faceX, label: 'X'),
    (kind: ControlKind.faceY, label: 'Y'),
    (kind: ControlKind.bumperLb, label: 'LB'),
    (kind: ControlKind.bumperRb, label: 'RB'),
    (kind: ControlKind.triggerLt, label: 'LT'),
    (kind: ControlKind.triggerRt, label: 'RT'),
    (kind: ControlKind.leftJoystick, label: 'L STICK'),
    (kind: ControlKind.rightJoystick, label: 'R STICK'),
    (kind: ControlKind.dpad, label: 'D-PAD'),
    (kind: ControlKind.throttleBar, label: 'THROTTLE'),
    (kind: ControlKind.brakeBar, label: 'BRAKE'),
    (kind: ControlKind.steeringSlider, label: 'STEERING'),
    (kind: ControlKind.steeringWheel, label: 'WHEEL'),
    (kind: ControlKind.cameraSliderH, label: 'CAMERA'),
    (kind: ControlKind.shiftUpButton, label: 'SHIFT +'),
    (kind: ControlKind.shiftDownButton, label: 'SHIFT -'),
    (kind: ControlKind.reverseButton, label: 'REV'),
    (kind: ControlKind.handbrakeButton, label: 'HB'),
    (kind: ControlKind.hornButton, label: 'HORN'),
    (kind: ControlKind.buttonStart, label: 'MENU'),
    (kind: ControlKind.buttonView, label: 'VIEW'),
    (kind: ControlKind.stickClickLs, label: 'L3'),
    (kind: ControlKind.stickClickRs, label: 'R3'),
    (kind: ControlKind.customButton, label: 'BTN'),
  ];

  static ControlLayoutItem createTemplate(
    ControlKind kind, {
    double x = 0.5,
    double y = 0.5,
    String? id,
  }) {
    final uid = id ?? '${kind.name}_${DateTime.now().microsecondsSinceEpoch}';
    return switch (kind) {
      ControlKind.throttleBar => ControlLayoutItem(
          id: uid, kind: kind, label: 'THROTTLE', x: x, y: y, width: 0.11, height: 0.56),
      ControlKind.brakeBar => ControlLayoutItem(
          id: uid, kind: kind, label: 'BRAKE', x: x, y: y, width: 0.10, height: 0.48),
      ControlKind.triggerLt => ControlLayoutItem(
          id: uid, kind: kind, label: 'LT', x: x, y: y, width: 0.10, height: 0.34),
      ControlKind.triggerRt => ControlLayoutItem(
          id: uid, kind: kind, label: 'RT', x: x, y: y, width: 0.10, height: 0.34),
      ControlKind.steeringSlider => ControlLayoutItem(
          id: uid, kind: kind, label: 'STEERING', x: x, y: y, width: 0.34, height: 0.20, vertical: false),
      ControlKind.steeringWheel => ControlLayoutItem(
          id: uid, kind: kind, label: 'WHEEL', x: x, y: y, width: 0.25, height: 0.46),
      ControlKind.cameraSliderH => ControlLayoutItem(
          id: uid, kind: kind, label: 'CAMERA', x: x, y: y, width: 0.28, height: 0.15, vertical: false),
      ControlKind.cameraSliderV => ControlLayoutItem(
          id: uid, kind: kind, label: 'CAM Y', x: x, y: y, width: 0.10, height: 0.34, vertical: true),
      ControlKind.leftJoystick => ControlLayoutItem(
          id: uid, kind: kind, label: 'L STICK', x: x, y: y, width: 0.18, height: 0.34, deadzone: 0.08),
      ControlKind.rightJoystick => ControlLayoutItem(
          id: uid, kind: kind, label: 'R STICK', x: x, y: y, width: 0.18, height: 0.34, deadzone: 0.08),
      ControlKind.dpad => ControlLayoutItem(
          id: uid, kind: kind, label: 'D-PAD', x: x, y: y, width: 0.16, height: 0.28),
      ControlKind.faceA => ControlLayoutItem(
          id: uid, kind: kind, label: 'A', x: x, y: y, width: 0.08, height: 0.14, buttonMask: XboxButtons.a),
      ControlKind.faceB => ControlLayoutItem(
          id: uid, kind: kind, label: 'B', x: x, y: y, width: 0.08, height: 0.14, buttonMask: XboxButtons.b),
      ControlKind.faceX => ControlLayoutItem(
          id: uid, kind: kind, label: 'X', x: x, y: y, width: 0.08, height: 0.14, buttonMask: XboxButtons.x),
      ControlKind.faceY => ControlLayoutItem(
          id: uid, kind: kind, label: 'Y', x: x, y: y, width: 0.08, height: 0.14, buttonMask: XboxButtons.y),
      ControlKind.bumperLb => ControlLayoutItem(
          id: uid, kind: kind, label: 'LB', x: x, y: y, width: 0.10, height: 0.12, buttonMask: XboxButtons.leftShoulder),
      ControlKind.bumperRb => ControlLayoutItem(
          id: uid, kind: kind, label: 'RB', x: x, y: y, width: 0.10, height: 0.12, buttonMask: XboxButtons.rightShoulder),
      ControlKind.shiftUpButton => ControlLayoutItem(
          id: uid, kind: kind, label: 'SHIFT +', x: x, y: y, width: 0.10, height: 0.14, buttonMask: XboxButtons.b),
      ControlKind.shiftDownButton => ControlLayoutItem(
          id: uid, kind: kind, label: 'SHIFT -', x: x, y: y, width: 0.10, height: 0.14, buttonMask: XboxButtons.x),
      ControlKind.reverseButton => ControlLayoutItem(
          id: uid, kind: kind, label: 'REV', x: x, y: y, width: 0.09, height: 0.14, buttonMask: XboxButtons.x),
      ControlKind.handbrakeButton => ControlLayoutItem(
          id: uid, kind: kind, label: 'HB', x: x, y: y, width: 0.09, height: 0.14, buttonMask: XboxButtons.a),
      ControlKind.hornButton => ControlLayoutItem(
          id: uid, kind: kind, label: 'HORN', x: x, y: y, width: 0.08, height: 0.12, buttonMask: XboxButtons.leftThumb),
      ControlKind.cameraResetButton => ControlLayoutItem(
          id: uid, kind: kind, label: 'CAM RST', x: x, y: y, width: 0.09, height: 0.12, buttonMask: XboxButtons.y),
      ControlKind.buttonStart => ControlLayoutItem(
          id: uid, kind: kind, label: 'MENU', x: x, y: y, width: 0.08, height: 0.11, buttonMask: XboxButtons.start),
      ControlKind.buttonView => ControlLayoutItem(
          id: uid, kind: kind, label: 'VIEW', x: x, y: y, width: 0.08, height: 0.11, buttonMask: XboxButtons.back),
      ControlKind.stickClickLs => ControlLayoutItem(
          id: uid, kind: kind, label: 'L3', x: x, y: y, width: 0.08, height: 0.12, buttonMask: XboxButtons.leftThumb),
      ControlKind.stickClickRs => ControlLayoutItem(
          id: uid, kind: kind, label: 'R3', x: x, y: y, width: 0.08, height: 0.12, buttonMask: XboxButtons.rightThumb),
      ControlKind.customButton => ControlLayoutItem(
          id: uid, kind: kind, label: 'BTN', x: x, y: y, width: 0.09, height: 0.14, buttonMask: XboxButtons.a),
    };
  }
}
