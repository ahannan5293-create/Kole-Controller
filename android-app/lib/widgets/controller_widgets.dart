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
              decoration: ControllerTheme.gunmetalGlassDecoration(
                radius: 16,
                active: active,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: Stack(
                  children: [
                    // Continuous position fill with ice-teal glow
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
                                fillColor.withValues(alpha: 0.16),
                                fillColor.withValues(alpha: 0.62),
                              ],
                            ),
                            border: Border(
                              top: widget.item.vertical && _value > 0.01
                                  ? BorderSide(
                                      color: fillColor.withValues(alpha: 0.95),
                                      width: 2.0,
                                    )
                                  : BorderSide.none,
                              right: !widget.item.vertical && _value > 0.01
                                  ? BorderSide(
                                      color: fillColor.withValues(alpha: 0.95),
                                      width: 2.0,
                                    )
                                  : BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Subtle diagonal glass highlight
                    const Positioned.fill(
                      child: IgnorePointer(
                        child: _DiagonalGlassSheen(),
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
                              color: _value > 0.65
                                  ? Colors.white
                                  : ControllerTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.item.label,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.4,
                              color: _value > 0.65
                                  ? Colors.white.withValues(alpha: 0.88)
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
              decoration: ControllerTheme.gunmetalGlassDecoration(
                radius: 14,
                active: active,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: Stack(
                  children: [
                    const Positioned.fill(
                      child: IgnorePointer(child: _DiagonalGlassSheen()),
                    ),
                    // Recessed track groove
                    if (!vertical)
                      Center(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 14),
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFF0A0D10),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.06),
                              width: 0.6,
                            ),
                          ),
                        ),
                      )
                    else
                      Center(
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 14),
                          width: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFF0A0D10),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.06),
                              width: 0.6,
                            ),
                          ),
                        ),
                      ),
                    // Glowing cyan active bar from center to thumb
                    if (!vertical)
                      Center(
                        child: LayoutBuilder(
                          builder: (context, trackBox) {
                            final half = (trackBox.maxWidth - 28) * 0.5;
                            final len = (_value.abs() * half).clamp(0.0, half);
                            return SizedBox(
                              width: trackBox.maxWidth - 28,
                              height: 4,
                              child: Stack(
                                children: [
                                  Positioned(
                                    left: _value >= 0 ? half : half - len,
                                    width: math.max(2.0, len),
                                    top: 0,
                                    bottom: 0,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(4),
                                        color: ControllerTheme.accentGlow,
                                        boxShadow: [
                                          BoxShadow(
                                            color: ControllerTheme.accentGlow.withValues(alpha: 0.65),
                                            blurRadius: 8,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    // Center tick line
                    Center(
                      child: Container(
                        width: vertical ? double.infinity : 1.5,
                        height: vertical ? 1.5 : double.infinity,
                        color: ControllerTheme.accentGlow.withValues(alpha: 0.22),
                      ),
                    ),
                    // Brushed metallic thumb bar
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
                        top: 8,
                        bottom: 8,
                        left: (thumbPos - 14).clamp(6.0, math.max(6.0, size.width - 34)),
                        width: 28,
                        child: _ThumbCap(active: active),
                      ),
                    // Label & live signed percentage
                    Positioned(
                      top: 6,
                      left: 10,
                      right: 10,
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
                                      letterSpacing: 1.2,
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
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: active
              ? const [Color(0xFF9DEEF3), Color(0xFF538E96), Color(0xFF7FD5DC)]
              : const [Color(0xFF6B7785), Color(0xFF39414C), Color(0xFF56616E)],
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: active ? const Color(0xFFBDF7FA) : const Color(0xFF8C99A8),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: ControllerTheme.accentGlow.withValues(alpha: active ? 0.55 : 0.25),
            blurRadius: active ? 14 : 9,
            spreadRadius: active ? 1 : 0,
          ),
        ],
      ),
    );
  }
}

class _DiagonalGlassSheen extends StatelessWidget {
  const _DiagonalGlassSheen();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.06),
            Colors.white.withValues(alpha: 0.015),
            Colors.transparent,
          ],
          stops: const [0.0, 0.45, 0.55],
        ),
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
                  gradient: const RadialGradient(
                    colors: [Color(0xFF1D232A), Color(0xFF0E1115)],
                  ),
                  border: Border.all(
                    color: active
                        ? ControllerTheme.borderActive
                        : ControllerTheme.borderSubtle,
                    width: active ? 1.6 : 1.1,
                  ),
                  boxShadow: active
                      ? [
                          BoxShadow(
                            color: ControllerTheme.accentGlow.withValues(alpha: 0.22),
                            blurRadius: 14,
                          ),
                        ]
                      : null,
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
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: active
                                ? const [Color(0xFF9BECEF), Color(0xFF477880)]
                                : const [Color(0xFF5D6876), Color(0xFF282F38)],
                          ),
                          border: Border.all(
                            color: active
                                ? const Color(0xFFB8F5F8)
                                : const Color(0xFF7D8A99),
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: ControllerTheme.accentGlow
                                  .withValues(alpha: active ? 0.45 : 0.16),
                              blurRadius: active ? 14 : 8,
                            ),
                          ],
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
    this.accentColor,
  });

  final ControlLayoutItem item;
  final void Function(int pointerId) onDown;
  final void Function(int pointerId) onUp;
  final bool oneShotMode;
  final bool isActiveOverride;
  final VoidCallback? onOneShotFire;
  final VoidCallback? onHaptic;
  final Color? accentColor;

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
    final customAccent = widget.accentColor;

    final gradientColors = customAccent != null
        ? (pressed
            ? [customAccent.withValues(alpha: 0.92), customAccent.withValues(alpha: 0.50)]
            : [
                Color.lerp(const Color(0xFF283039), customAccent, 0.16)!,
                const Color(0xFF14181E),
              ])
        : (pressed
            ? const [Color(0xFF538990), Color(0xFF2A494F)]
            : const [Color(0xFF2A313A), Color(0xFF15191F)]);

    final borderColor = customAccent != null
        ? (pressed ? customAccent : customAccent.withValues(alpha: 0.70))
        : (pressed ? ControllerTheme.borderActive : ControllerTheme.borderMetallic);

    final glowColor = customAccent ?? ControllerTheme.accentGlow;
    final labelColor = customAccent != null
        ? (pressed ? Colors.white : customAccent)
        : (pressed ? Colors.white : ControllerTheme.textPrimary);

    return Opacity(
      opacity: widget.item.opacity.clamp(0.15, 1.0),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _handleDown,
        onPointerUp: (e) => _handleUp(e.pointer),
        onPointerCancel: (e) => _handleUp(e.pointer),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: gradientColors,
            ),
            border: Border.all(
              color: borderColor,
              width: pressed ? 1.5 : 1.1,
            ),
            boxShadow: [
              if (pressed)
                BoxShadow(
                  color: glowColor.withValues(alpha: 0.50),
                  blurRadius: 14,
                  spreadRadius: 1,
                )
              else
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Stack(
              children: [
                const Positioned.fill(
                  child: IgnorePointer(child: _DiagonalGlassSheen()),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.item.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.9,
                          color: labelColor,
                        ),
                      ),
                      if (mappedText.isNotEmpty && mappedText != widget.item.label)
                        Text(
                          mappedText,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: pressed
                                ? const Color(0xFFBDF7FA)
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
              decoration: ControllerTheme.gunmetalGlassDecoration(
                radius: 18,
                active: _mask != 0,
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
          color: active ? ControllerTheme.accentGlow : ControllerTheme.textMuted,
        ),
      ),
    );
  }
}

/// Interactive touchscreen racing steering wheel with continuous rotational tracking,
/// gunmetal brushed spokes, glowing 12-o'clock marker, and spring-to-center return.
class VirtualSteeringWheel extends StatefulWidget {
  const VirtualSteeringWheel({
    super.key,
    required this.item,
    required this.onChanged,
  });

  final ControlLayoutItem item;
  final ValueChanged<double> onChanged;

  @override
  State<VirtualSteeringWheel> createState() => _VirtualSteeringWheelState();
}

class _VirtualSteeringWheelState extends State<VirtualSteeringWheel> {
  static const double _maxAngleRad = math.pi * 0.75; // +-135 deg lock-to-lock

  int? _activePointer;
  double _lastPointerAngle = 0.0;
  double _rawAngleRad = 0.0;
  double _value = 0.0;

  double _pointerAngle(Offset localPos, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    return math.atan2(localPos.dy - center.dy, localPos.dx - center.dx);
  }

  void _emitFromAngle() {
    final rawNorm = (_rawAngleRad / _maxAngleRad).clamp(-1.0, 1.0);
    var mapped = InputMath.shapeSignedAxis(
      rawNorm,
      deadzone: widget.item.deadzone,
      sensitivity: widget.item.sensitivity,
      exponent: widget.item.responseExponent,
    );
    if (widget.item.invert) mapped = -mapped;
    if ((mapped - _value).abs() > 0.002) {
      _value = mapped;
      widget.onChanged(mapped);
    }
    setState(() {});
  }

  void _release() {
    _activePointer = null;
    if (widget.item.springToCenter) {
      _rawAngleRad = 0.0;
      if (_value != 0.0) {
        _value = 0.0;
        widget.onChanged(0.0);
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final active = _activePointer != null;
    final pct = (_value * 100).round();

    return Opacity(
      opacity: widget.item.opacity.clamp(0.15, 1.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final diameter = math.min(size.width, size.height);
          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (_activePointer != null) return;
              _activePointer = e.pointer;
              _lastPointerAngle = _pointerAngle(e.localPosition, size);
              setState(() {});
            },
            onPointerMove: (e) {
              if (e.pointer != _activePointer) return;
              final nextAngle = _pointerAngle(e.localPosition, size);
              var delta = nextAngle - _lastPointerAngle;
              while (delta > math.pi) {
                delta -= 2 * math.pi;
              }
              while (delta < -math.pi) {
                delta += 2 * math.pi;
              }
              _lastPointerAngle = nextAngle;
              _rawAngleRad = (_rawAngleRad + delta).clamp(-_maxAngleRad, _maxAngleRad);
              _emitFromAngle();
            },
            onPointerUp: (e) {
              if (e.pointer == _activePointer) _release();
            },
            onPointerCancel: (e) {
              if (e.pointer == _activePointer) _release();
            },
            child: Center(
              child: SizedBox(
                width: diameter,
                height: diameter,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Transform.rotate(
                      angle: _rawAngleRad,
                      child: CustomPaint(
                        size: Size(diameter, diameter),
                        painter: _SteeringWheelPainter(active: active),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${pct >= 0 ? '+' : ''}$pct%',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: active
                                ? ControllerTheme.accentGlow
                                : ControllerTheme.textPrimary,
                          ),
                        ),
                        Text(
                          widget.item.label,
                          style: const TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.0,
                            color: ControllerTheme.textSecondary,
                          ),
                        ),
                      ],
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

class _SteeringWheelPainter extends CustomPainter {
  const _SteeringWheelPainter({required this.active});
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final radius = (math.min(size.width, size.height) * 0.5) - 6;
    final rimWidth = math.max(12.0, radius * 0.22);

    if (active) {
      final glowPaint = Paint()
        ..color = ControllerTheme.accentGlow.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = rimWidth + 8
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
      canvas.drawCircle(center, radius - rimWidth * 0.5, glowPaint);
    }

    final spokePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF4C5764), Color(0xFF20262E)],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..strokeWidth = rimWidth * 0.72
      ..strokeCap = StrokeCap.round;

    final innerR = radius * 0.34;
    final outerR = radius - rimWidth * 0.5;
    for (final angle in [0.0, math.pi, math.pi * 0.5]) {
      final p1 = Offset(center.dx + math.cos(angle) * innerR, center.dy + math.sin(angle) * innerR);
      final p2 = Offset(center.dx + math.cos(angle) * outerR, center.dy + math.sin(angle) * outerR);
      canvas.drawLine(p1, p2, spokePaint);
    }

    final rimRect = Rect.fromCircle(center: center, radius: outerR);
    final rimPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF39424D), Color(0xFF15191F), Color(0xFF2C343E)],
      ).createShader(rimRect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = rimWidth;
    canvas.drawCircle(center, outerR, rimPaint);

    final edgePaint = Paint()
      ..color = active ? ControllerTheme.borderActive : ControllerTheme.borderMetallic
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(center, outerR + rimWidth * 0.5, edgePaint);
    canvas.drawCircle(center, outerR - rimWidth * 0.5, edgePaint);

    final markerPaint = Paint()
      ..color = ControllerTheme.accentGlow
      ..style = PaintingStyle.stroke
      ..strokeWidth = rimWidth * 0.85
      ..strokeCap = StrokeCap.butt;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: outerR),
      -math.pi * 0.5 - 0.10,
      0.20,
      false,
      markerPaint,
    );

    final hubR = radius * 0.36;
    final hubPaint = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xFF2F3742), Color(0xFF12161B)],
      ).createShader(Rect.fromCircle(center: center, radius: hubR));
    canvas.drawCircle(center, hubR, hubPaint);
    canvas.drawCircle(
      center,
      hubR,
      Paint()
        ..color = active ? ControllerTheme.borderActive : ControllerTheme.borderMetallic
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant _SteeringWheelPainter oldDelegate) =>
      oldDelegate.active != active;
}
