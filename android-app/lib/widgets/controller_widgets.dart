import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../input/input_math.dart';
import '../profiles/controller_profile.dart';
import '../protocol/xbox_buttons.dart';
import '../theme/controller_theme.dart';

/// Continuous position-mapped analog trigger bar (Throttle = RT, Brake = LT).
/// Bottom = 0%, Top = 100% (or Left = 0%, Right = 100% when horizontal).
/// Tracks pointer even outside bounds until released, then resets immediately to 0%.
class AnalogTriggerBar extends StatefulWidget {
  const AnalogTriggerBar({
    super.key,
    required this.item,
    required this.onChanged,
    this.isThrottle = true,
  });

  final ControlLayoutItem item;
  final ValueChanged<double> onChanged;
  final bool isThrottle;

  @override
  State<AnalogTriggerBar> createState() => _AnalogTriggerBarState();
}

class _AnalogTriggerBarState extends State<AnalogTriggerBar> {
  int? _activePointer;
  double _value = 0.0;

  void _updateFromLocal(Offset localPos, Size size) {
    final extent = widget.item.vertical ? size.height : size.width;
    final offset = widget.item.vertical ? localPos.dy : localPos.dx;
    final next = InputMath.mapTriggerBar(
      localOffset: offset,
      extent: extent,
      vertical: widget.item.vertical,
    );
    if ((next - _value).abs() > 0.002) {
      setState(() => _value = next);
      widget.onChanged(next);
    }
  }

  void _release() {
    _activePointer = null;
    if (_value != 0.0) {
      setState(() => _value = 0.0);
    }
    widget.onChanged(0.0);
  }

  @override
  Widget build(BuildContext context) {
    final pct = (_value * 100).round();
    final active = _activePointer != null || _value > 0.0;
    final fillColor = widget.isThrottle
        ? ControllerTheme.accentThrottle
        : ControllerTheme.accentBrake;

    return Opacity(
      opacity: widget.item.opacity.clamp(0.15, 1.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (_activePointer != null) return;
              _activePointer = e.pointer;
              _updateFromLocal(e.localPosition, size);
            },
            onPointerMove: (e) {
              if (e.pointer == _activePointer) {
                _updateFromLocal(e.localPosition, size);
              }
            },
            onPointerUp: (e) {
              if (e.pointer == _activePointer) _release();
            },
            onPointerCancel: (e) {
              if (e.pointer == _activePointer) _release();
            },
            child: Container(
              decoration: BoxDecoration(
                color: ControllerTheme.bgSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: active
                      ? ControllerTheme.borderActive
                      : ControllerTheme.borderSubtle,
                  width: active ? 1.8 : 1.0,
                ),
                boxShadow: active
                    ? [
                        BoxShadow(
                          color: Colors.white.withValues(alpha: 0.10),
                          blurRadius: 12,
                          spreadRadius: 1,
                        )
                      ]
                    : null,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: Stack(
                  children: [
                    // Continuous position fill
                    Align(
                      alignment: widget.item.vertical
                          ? Alignment.bottomCenter
                          : Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: widget.item.vertical ? 1.0 : _value,
                        heightFactor: widget.item.vertical ? _value : 1.0,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: widget.item.vertical
                                  ? Alignment.bottomCenter
                                  : Alignment.centerLeft,
                              end: widget.item.vertical
                                  ? Alignment.topCenter
                                  : Alignment.centerRight,
                              colors: [
                                fillColor.withValues(alpha: 0.25),
                                fillColor.withValues(alpha: 0.85),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Subtle 25 / 50 / 75% reference ticks
                    ..._buildTicks(widget.item.vertical),
                    // Label + Percentage overlay
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$pct%',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                              color: _value > 0.55
                                  ? ControllerTheme.bgDeep
                                  : ControllerTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.item.label,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.2,
                              color: _value > 0.55
                                  ? ControllerTheme.bgDeep.withValues(alpha: 0.8)
                                  : ControllerTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _buildTicks(bool vertical) {
    return [0.25, 0.5, 0.75].map((frac) {
      return Positioned.fill(
        child: Align(
          alignment: vertical
              ? Alignment(0, 1.0 - frac * 2.0)
              : Alignment(frac * 2.0 - 1.0, 0),
          child: Container(
            width: vertical ? double.infinity : 1,
            height: vertical ? 1 : double.infinity,
            color: Colors.white.withValues(alpha: 0.12),
          ),
        ),
      );
    }).toList();
  }
}

/// Centered horizontal or vertical analog slider (-100% .. 0% .. +100%).
/// Used for Touch Steering (LX) and Camera Sliders (RS X / RS Y).
class CenteredAnalogSlider extends StatefulWidget {
  const CenteredAnalogSlider({
    super.key,
    required this.item,
    required this.onChanged,
  });

  final ControlLayoutItem item;
  final ValueChanged<double> onChanged;

  @override
  State<CenteredAnalogSlider> createState() => _CenteredAnalogSliderState();
}

class _CenteredAnalogSliderState extends State<CenteredAnalogSlider> {
  int? _activePointer;
  double _value = 0.0;

  void _updateFromLocal(Offset localPos, Size size) {
    final vertical = widget.item.vertical;
    final extent = vertical ? size.height : size.width;
    final offset = vertical ? localPos.dy : localPos.dx;
    final next = InputMath.mapCenteredSlider(
      localOffset: offset,
      extent: extent,
      deadzone: widget.item.deadzone,
      sensitivity: widget.item.sensitivity,
      responseExponent: widget.item.responseExponent,
      invert: widget.item.invert,
      vertical: vertical,
    );
    if ((next - _value).abs() > 0.002) {
      setState(() => _value = next);
      widget.onChanged(next);
    }
  }

  void _release() {
    _activePointer = null;
    if (widget.item.springToCenter) {
      if (_value != 0.0) {
        setState(() => _value = 0.0);
      }
      widget.onChanged(0.0);
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _activePointer != null;
    final pct = (_value * 100).round();
    final vertical = widget.item.vertical;

    return Opacity(
      opacity: widget.item.opacity.clamp(0.15, 1.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final thumbPos = vertical
              ? (0.5 - _value * 0.42) * size.height
              : (0.5 + _value * 0.42) * size.width;

          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (_activePointer != null) return;
              _activePointer = e.pointer;
              _updateFromLocal(e.localPosition, size);
            },
            onPointerMove: (e) {
              if (e.pointer == _activePointer) {
                _updateFromLocal(e.localPosition, size);
              }
            },
            onPointerUp: (e) {
              if (e.pointer == _activePointer) _release();
            },
            onPointerCancel: (e) {
              if (e.pointer == _activePointer) _release();
            },
            child: Container(
              decoration: BoxDecoration(
                color: ControllerTheme.bgSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: active
                      ? ControllerTheme.borderActive
                      : ControllerTheme.borderSubtle,
                  width: active ? 1.8 : 1.0,
                ),
              ),
              child: Stack(
                children: [
                  // Center line
                  Center(
                    child: Container(
                      width: vertical ? double.infinity : 1.5,
                      height: vertical ? 1.5 : double.infinity,
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                  // Thumb bar
                  if (vertical)
                    Positioned(
                      left: 6,
                      right: 6,
                      top: (thumbPos - 14).clamp(4.0, math.max(4.0, size.height - 32)),
                      height: 28,
                      child: _ThumbCap(active: active),
                    )
                  else
                    Positioned(
                      top: 6,
                      bottom: 6,
                      left: (thumbPos - 16).clamp(4.0, math.max(4.0, size.width - 36)),
                      width: 32,
                      child: _ThumbCap(active: active),
                    ),
                  // Label & live signed percentage
                  Positioned(
                    top: 6,
                    left: 8,
                    right: 8,
                    child: vertical
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                widget.item.label,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                  color: ControllerTheme.textSecondary,
                                ),
                              ),
                              Text(
                                '${pct >= 0 ? '+' : ''}$pct%',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: ControllerTheme.textPrimary,
                                ),
                              ),
                            ],
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  widget.item.label,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 1.1,
                                    color: ControllerTheme.textSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '${pct >= 0 ? '+' : ''}$pct%',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: ControllerTheme.textPrimary,
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ThumbCap extends StatelessWidget {
  const _ThumbCap({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: active ? ControllerTheme.accentBright : const Color(0xFF3A414E),
        borderRadius: BorderRadius.circular(8),
        boxShadow: active
            ? [
                BoxShadow(
                  color: Colors.white.withValues(alpha: 0.25),
                  blurRadius: 10,
                )
              ]
            : null,
      ),
    );
  }
}

/// 360-degree virtual analog thumbstick with deadzone, response curve, and spring-to-center.
class VirtualAnalogJoystick extends StatefulWidget {
  const VirtualAnalogJoystick({
    super.key,
    required this.item,
    required this.onChanged,
  });

  final ControlLayoutItem item;
  final void Function(double x, double y) onChanged;

  @override
  State<VirtualAnalogJoystick> createState() => _VirtualAnalogJoystickState();
}

class _VirtualAnalogJoystickState extends State<VirtualAnalogJoystick> {
  int? _activePointer;
  double _x = 0.0;
  double _y = 0.0;

  void _updateFromLocal(Offset localPos, Size size) {
    final radius = math.min(size.width, size.height) * 0.42;
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final delta = localPos - center;
    final mapped = InputMath.mapJoystick(
      dx: delta.dx,
      dy: delta.dy,
      maxRadius: radius,
      deadzone: widget.item.deadzone,
      sensitivity: widget.item.sensitivity,
      exponent: widget.item.responseExponent,
      horizontalDominant: widget.item.horizontalDominant,
    );
    if ((mapped.x - _x).abs() > 0.002 || (mapped.y - _y).abs() > 0.002) {
      setState(() {
        _x = mapped.x;
        _y = mapped.y;
      });
      widget.onChanged(mapped.x, mapped.y);
    }
  }

  void _release() {
    _activePointer = null;
    if (widget.item.springToCenter) {
      setState(() {
        _x = 0.0;
        _y = 0.0;
      });
      widget.onChanged(0.0, 0.0);
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _activePointer != null;
    return Opacity(
      opacity: widget.item.opacity.clamp(0.15, 1.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final baseDiameter = math.min(size.width, size.height);
          final maxTravel = baseDiameter * 0.30;
          final knobDiameter = baseDiameter * 0.40;

          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (_activePointer != null) return;
              _activePointer = e.pointer;
              _updateFromLocal(e.localPosition, size);
            },
            onPointerMove: (e) {
              if (e.pointer == _activePointer) {
                _updateFromLocal(e.localPosition, size);
              }
            },
            onPointerUp: (e) {
              if (e.pointer == _activePointer) _release();
            },
            onPointerCancel: (e) {
              if (e.pointer == _activePointer) _release();
            },
            child: Center(
              child: Container(
                width: baseDiameter,
                height: baseDiameter,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: ControllerTheme.bgSurface,
                  border: Border.all(
                    color: active
                        ? ControllerTheme.borderActive
                        : ControllerTheme.borderSubtle,
                    width: active ? 1.8 : 1.2,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Subtle crosshair
                    Container(width: 1, height: baseDiameter * 0.72, color: Colors.white10),
                    Container(width: baseDiameter * 0.72, height: 1, color: Colors.white10),
                    Positioned(
                      bottom: 8,
                      child: Text(
                        widget.item.label,
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.0,
                          color: ControllerTheme.textMuted,
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: Offset(_x * maxTravel, -_y * maxTravel),
                      child: Container(
                        width: knobDiameter,
                        height: knobDiameter,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: active
                              ? ControllerTheme.accentBright
                              : const Color(0xFF2D333E),
                          border: Border.all(color: Colors.white24, width: 1.2),
                          boxShadow: active
                              ? [
                                  BoxShadow(
                                    color: Colors.white.withValues(alpha: 0.22),
                                    blurRadius: 12,
                                  )
                                ]
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Multitouch action button supporting standard hold, one-shot tap (gear shifts),
/// toggle mode (reverse), and optional accidental-tap guard.
class ControllerActionButton extends StatefulWidget {
  const ControllerActionButton({
    super.key,
    required this.item,
    required this.onDown,
    required this.onUp,
    this.oneShotMode = false,
    this.isActiveOverride = false,
    this.onOneShotFire,
    this.onHaptic,
  });

  final ControlLayoutItem item;
  final void Function(int pointerId) onDown;
  final void Function(int pointerId) onUp;
  final bool oneShotMode;
  final bool isActiveOverride;
  final VoidCallback? onOneShotFire;
  final VoidCallback? onHaptic;

  @override
  State<ControllerActionButton> createState() => _ControllerActionButtonState();
}

class _ControllerActionButtonState extends State<ControllerActionButton> {
  int? _activePointer;
  Timer? _guardTimer;
  Timer? _repeatTimer;
  bool _guardConfirmed = false;

  void _handleDown(PointerDownEvent e) {
    if (_activePointer != null) return;
    _activePointer = e.pointer;

    if (widget.item.accidentalTapGuard) {
      _guardConfirmed = false;
      setState(() {});
      _guardTimer?.cancel();
      _guardTimer = Timer(const Duration(milliseconds: 140), () {
        if (_activePointer == e.pointer) {
          _guardConfirmed = true;
          _firePressed(e.pointer);
        }
      });
      return;
    }

    _guardConfirmed = true;
    _firePressed(e.pointer);
  }

  void _firePressed(int pointerId) {
    widget.onHaptic?.call();
    if (widget.oneShotMode) {
      widget.onOneShotFire?.call();
      if (widget.item.repeatOnHold) {
        _repeatTimer?.cancel();
        _repeatTimer = Timer.periodic(const Duration(milliseconds: 220), (_) {
          if (_activePointer == pointerId) {
            widget.onHaptic?.call();
            widget.onOneShotFire?.call();
          }
        });
      }
    } else {
      widget.onDown(pointerId);
    }
    setState(() {});
  }

  void _handleUp(int pointerId) {
    if (_activePointer != pointerId) return;
    _guardTimer?.cancel();
    _repeatTimer?.cancel();
    if (_guardConfirmed && !widget.oneShotMode) {
      widget.onUp(pointerId);
    }
    _activePointer = null;
    _guardConfirmed = false;
    setState(() {});
  }

  @override
  void dispose() {
    _guardTimer?.cancel();
    _repeatTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pressed = _activePointer != null || widget.isActiveOverride;
    final mappedText = widget.item.buttonMask != XboxButtons.none
        ? XboxButtons.labelForMask(widget.item.buttonMask)
        : '';

    return Opacity(
      opacity: widget.item.opacity.clamp(0.15, 1.0),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _handleDown,
        onPointerUp: (e) => _handleUp(e.pointer),
        onPointerCancel: (e) => _handleUp(e.pointer),
        child: Container(
          decoration: BoxDecoration(
            color: pressed
                ? ControllerTheme.accentBright
                : ControllerTheme.bgElevated,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: pressed
                  ? Colors.white
                  : ControllerTheme.borderSubtle,
              width: pressed ? 1.8 : 1.0,
            ),
            boxShadow: pressed
                ? [
                    BoxShadow(
                      color: Colors.white.withValues(alpha: 0.22),
                      blurRadius: 12,
                    )
                  ]
                : null,
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.item.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: pressed
                        ? ControllerTheme.bgDeep
                        : ControllerTheme.textPrimary,
                  ),
                ),
                if (mappedText.isNotEmpty && mappedText != widget.item.label)
                  Text(
                    mappedText,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      color: pressed
                          ? ControllerTheme.bgDeep.withValues(alpha: 0.7)
                          : ControllerTheme.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 8-way multitouch D-pad widget.
class VirtualDpadWidget extends StatefulWidget {
  const VirtualDpadWidget({
    super.key,
    required this.item,
    required this.onMaskChanged,
  });

  final ControlLayoutItem item;
  final ValueChanged<int> onMaskChanged;

  @override
  State<VirtualDpadWidget> createState() => _VirtualDpadWidgetState();
}

class _VirtualDpadWidgetState extends State<VirtualDpadWidget> {
  int? _activePointer;
  int _mask = 0;

  void _update(Offset pos, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final dx = pos.dx - cx;
    final dy = pos.dy - cy;
    final dead = math.min(size.width, size.height) * 0.14;

    int next = 0;
    if (dx.abs() > dead || dy.abs() > dead) {
      if (dy < -dead * 0.6) next |= XboxButtons.dpadUp;
      if (dy > dead * 0.6) next |= XboxButtons.dpadDown;
      if (dx < -dead * 0.6) next |= XboxButtons.dpadLeft;
      if (dx > dead * 0.6) next |= XboxButtons.dpadRight;
    }

    if (next != _mask) {
      setState(() => _mask = next);
      widget.onMaskChanged(next);
    }
  }

  void _release() {
    _activePointer = null;
    if (_mask != 0) {
      setState(() => _mask = 0);
      widget.onMaskChanged(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: widget.item.opacity.clamp(0.15, 1.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (_activePointer != null) return;
              _activePointer = e.pointer;
              _update(e.localPosition, size);
            },
            onPointerMove: (e) {
              if (e.pointer == _activePointer) _update(e.localPosition, size);
            },
            onPointerUp: (e) {
              if (e.pointer == _activePointer) _release();
            },
            onPointerCancel: (e) {
              if (e.pointer == _activePointer) _release();
            },
            child: Container(
              decoration: BoxDecoration(
                color: ControllerTheme.bgSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: ControllerTheme.borderSubtle),
              ),
              child: Stack(
                children: [
                  _dirIndicator(Alignment.topCenter, Icons.keyboard_arrow_up,
                      (_mask & XboxButtons.dpadUp) != 0),
                  _dirIndicator(Alignment.bottomCenter, Icons.keyboard_arrow_down,
                      (_mask & XboxButtons.dpadDown) != 0),
                  _dirIndicator(Alignment.centerLeft, Icons.keyboard_arrow_left,
                      (_mask & XboxButtons.dpadLeft) != 0),
                  _dirIndicator(Alignment.centerRight, Icons.keyboard_arrow_right,
                      (_mask & XboxButtons.dpadRight) != 0),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _dirIndicator(Alignment alignment, IconData icon, bool active) {
    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(
          icon,
          size: 24,
          color: active ? ControllerTheme.accentBright : ControllerTheme.textMuted,
        ),
      ),
    );
  }
}
