import 'dart:math' as math;

/// Pure math functions for analog bars, sliders, joysticks, deadzones,
/// response curves, and low-lag motion tilt steering.
class InputMath {
  const InputMath._();

  /// Maps finger position along a vertical (bottom=0, top=1) or horizontal
  /// (left=0, right=1) analog trigger bar to [0.0, 1.0].
  /// Does not depend on hold duration.
  static double mapTriggerBar({
    required double localOffset,
    required double extent,
    required bool vertical,
  }) {
    if (extent <= 0.0) return 0.0;
    final ratio = vertical
        ? 1.0 - (localOffset / extent)
        : (localOffset / extent);
    return ratio.clamp(0.0, 1.0);
  }

  /// Maps finger position along a centered horizontal or vertical slider
  /// to [-1.0, +1.0], applying deadzone, sensitivity, and optional inversion.
  static double mapCenteredSlider({
    required double localOffset,
    required double extent,
    double deadzone = 0.04,
    double sensitivity = 1.0,
    double responseExponent = 1.0,
    bool invert = false,
    bool vertical = false,
  }) {
    if (extent <= 0.0) return 0.0;
    final half = extent * 0.5;
    double raw = vertical
        ? (half - localOffset) / half
        : (localOffset - half) / half;
    raw = raw.clamp(-1.0, 1.0);
    if (invert) raw = -raw;
    return shapeSignedAxis(
      raw,
      deadzone: deadzone,
      sensitivity: sensitivity,
      exponent: responseExponent,
    );
  }

  /// Applies deadzone, sensitivity scaling, and power response curve to a signed [-1..1] axis.
  static double shapeSignedAxis(
    double raw, {
    double deadzone = 0.05,
    double sensitivity = 1.0,
    double exponent = 1.0,
  }) {
    if (raw.isNaN || raw.isInfinite) return 0.0;
    final clampedRaw = raw.clamp(-1.0, 1.0);
    final dz = deadzone.clamp(0.0, 0.45);
    final absVal = clampedRaw.abs();
    if (absVal <= dz) return 0.0;

    final rescaled = ((absVal - dz) / (1.0 - dz)).clamp(0.0, 1.0);
    final curved = exponent == 1.0
        ? rescaled
        : math.pow(rescaled, exponent.clamp(0.3, 3.0)).toDouble();
    final scaled = (curved * sensitivity.clamp(0.2, 2.5)).clamp(0.0, 1.0);
    return clampedRaw.isNegative ? -scaled : scaled;
  }

  /// Maps 2D joystick drag offset relative to center into circularly clamped [-1..+1] X/Y.
  /// Supports horizontal-dominant scaling for racing profiles.
  static ({double x, double y}) mapJoystick({
    required double dx,
    required double dy,
    required double maxRadius,
    double deadzone = 0.06,
    double sensitivity = 1.0,
    double exponent = 1.15,
    bool horizontalDominant = false,
  }) {
    if (maxRadius <= 0.0) return (x: 0.0, y: 0.0);
    var nx = dx / maxRadius;
    var ny = -dy / maxRadius; // screen Y down -> stick Y up

    final mag = math.sqrt(nx * nx + ny * ny);
    if (mag > 1.0) {
      nx /= mag;
      ny /= mag;
    }

    final dz = deadzone.clamp(0.0, 0.45);
    final clampedMag = mag.clamp(0.0, 1.0);
    if (clampedMag <= dz) {
      return (x: 0.0, y: 0.0);
    }

    final outX = shapeSignedAxis(
      nx,
      deadzone: dz * 0.7,
      sensitivity: sensitivity,
      exponent: exponent,
    );
    final ySens = horizontalDominant ? sensitivity * 0.45 : sensitivity;
    final outY = shapeSignedAxis(
      ny,
      deadzone: dz * (horizontalDominant ? 1.5 : 0.7),
      sensitivity: ySens,
      exponent: exponent,
    );
    return (x: outX, y: outY);
  }

  /// Converts a raw device tilt angle (radians) relative to calibrated neutral angle
  /// into continuous [-1.0..+1.0] steering output.
  static double mapTiltSteering({
    required double currentAngleRad,
    required double neutralAngleRad,
    required double maxTiltDegrees,
    double deadzone = 0.05,
    double sensitivity = 1.0,
    bool invert = false,
  }) {
    final maxRad = (maxTiltDegrees.clamp(10.0, 75.0)) * (math.pi / 180.0);
    final delta = _wrapAngleRad(currentAngleRad - neutralAngleRad);
    var normalized = (delta / maxRad).clamp(-1.0, 1.0);
    if (invert) normalized = -normalized;
    return shapeSignedAxis(
      normalized,
      deadzone: deadzone,
      sensitivity: sensitivity,
      exponent: 1.0,
    );
  }

  /// Exponential moving average smoothing with clamp; smoothing=0.0 disables lag completely.
  static double lowLagSmooth(double previous, double target, double smoothingFactor) {
    final alpha = (1.0 - smoothingFactor.clamp(0.0, 0.85));
    return previous + alpha * (target - previous);
  }

  static double _wrapAngleRad(double angle) {
    var a = angle;
    while (a > math.pi) {
      a -= 2.0 * math.pi;
    }
    while (a < -math.pi) {
      a += 2.0 * math.pi;
    }
    return a;
  }
}
