import 'dart:async';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../input/input_engine.dart';
import '../network/controller_client.dart';
import '../profiles/controller_profile.dart';
import '../protocol/xbox_buttons.dart';
import '../theme/controller_theme.dart';
import '../widgets/controller_widgets.dart';
import '../widgets/layout_editor_panel.dart';
import 'tilt_calibration_sheet.dart';

class ControllerPlayScreen extends StatefulWidget {
  const ControllerPlayScreen({super.key, required this.appState});

  final ControllerAppState appState;

  @override
  State<ControllerPlayScreen> createState() => _ControllerPlayScreenState();
}

class _ControllerPlayScreenState extends State<ControllerPlayScreen> {
  final GlobalKey _canvasKey = GlobalKey();
  Timer? _hudRefreshTimer;

  @override
  void initState() {
    super.initState();
    _hudRefreshTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    widget.appState.inputEngine.neutralizeAll();
    _hudRefreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.appState;
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        final profile = app.activeProfile;
        final isDriving = profile.isDrivingProfile;
        final selectedItem = profile.controls
            .where((c) => c.id == app.selectedControlId)
            .firstOrNull;

        return Scaffold(
          backgroundColor: ControllerTheme.bgDeep,
          body: Container(
            decoration: ControllerTheme.atmosphericBackground(),
            child: SafeArea(
              child: Column(
                children: [
                  _buildTopHud(context, app, profile),
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: DragTarget<ControlKind>(
                            onAcceptWithDetails: (details) {
                              final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
                              if (box != null && box.hasSize) {
                                final local = box.globalToLocal(details.offset);
                                final nx = ((local.dx + 28) / box.size.width).clamp(0.06, 0.94);
                                final ny = ((local.dy + 16) / box.size.height).clamp(0.08, 0.92);
                                app.addControlToActiveProfile(details.data, x: nx, y: ny);
                              } else {
                                app.addControlToActiveProfile(details.data);
                              }
                            },
                            builder: (context, candidateData, _) {
                              final isHovering = candidateData.isNotEmpty;
                              return LayoutBuilder(
                                key: _canvasKey,
                                builder: (context, constraints) {
                                  final canvasSize = constraints.biggest;
                                  return Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      // Subtle grid in edit mode
                                      if (app.editMode)
                                        Positioned.fill(
                                          child: Container(
                                            decoration: isHovering
                                                ? BoxDecoration(
                                                    border: Border.all(
                                                      color: ControllerTheme.accentGlow,
                                                      width: 2,
                                                    ),
                                                  )
                                                : null,
                                            child: CustomPaint(painter: _EditorGridPainter()),
                                          ),
                                        ),
                                      if (app.editMode && profile.controls.isEmpty)
                                        const Center(
                                          child: Text(
                                            'Blank Canvas\nDrag buttons from the palette to build your controller',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: ControllerTheme.textSecondary,
                                            ),
                                          ),
                                        ),
                                      // Tilt steering status badge when Mode C is active
                                      if (isDriving && profile.steeringMode == SteeringMode.tilt)
                                        _buildTiltHudBanner(context, app),
                                      // Render enabled controls (or all in edit mode)
                                      for (final item in profile.controls)
                                        if (_shouldRenderControl(item, profile, app.editMode))
                                          _buildPositionedControl(item, canvasSize, app),
                                    ],
                                  );
                                },
                              );
                            },
                          ),
                        ),
                        if (app.editMode)
                          LayoutEditorPanel(
                            profile: profile,
                            selectedControl: selectedItem,
                            onSelectControl: (id) => app.selectControlForEdit(id),
                            onChanged: () => setState(() {}),
                            onRestoreDefaults: () => app.restoreActiveProfileDefaults(),
                            onSaveAndExit: () => app.setEditMode(false),
                            onAddControl: (kind) => app.addControlToActiveProfile(kind),
                            onDeleteControl: (id) => app.removeControlFromActiveProfile(id),
                            onClearCanvas: () => app.clearActiveProfileControls(),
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
    );
  }

  bool _shouldRenderControl(ControlLayoutItem item, ControllerProfileConfig profile, bool editMode) {
    if (!editMode && !item.enabled) return false;
    if (profile.isDrivingProfile && !editMode) {
      if (item.kind == ControlKind.steeringSlider && profile.steeringMode != SteeringMode.slider) {
        return false;
      }
      if (item.kind == ControlKind.leftJoystick && profile.steeringMode != SteeringMode.joystick) {
        return false;
      }
      if (item.kind == ControlKind.steeringWheel && profile.steeringMode != SteeringMode.wheel) {
        return false;
      }
    }
    return true;
  }

  Widget _buildTopHud(BuildContext context, ControllerAppState app, ControllerProfileConfig profile) {
    final net = app.network;
    final statusColor = switch (net.status) {
      ConnectionStatus.connected => ControllerTheme.statusOk,
      ConnectionStatus.pairing || ConnectionStatus.reconnecting => ControllerTheme.statusWarn,
      ConnectionStatus.error => ControllerTheme.statusErr,
      ConnectionStatus.disconnected => ControllerTheme.textMuted,
    };

    return Container(
      height: 46,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF232931), Color(0xFF13171D)],
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(14)),
        border: Border.all(color: ControllerTheme.borderMetallic),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Home',
            icon: const Icon(Icons.arrow_back, size: 20),
            onPressed: () {
              app.setEditMode(false);
              Navigator.of(context).pop();
            },
          ),
          // Live profile selector (no restart needed)
          DropdownButtonHideUnderline(
            child: DropdownButton<ControllerProfileId>(
              value: app.activeProfileId,
              dropdownColor: ControllerTheme.bgElevated,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: ControllerTheme.textPrimary),
              items: ControllerProfileId.values
                  .map((id) => DropdownMenuItem(value: id, child: Text(id.displayName)))
                  .toList(),
              onChanged: (next) {
                if (next != null) app.selectProfile(next);
              },
            ),
          ),
          const SizedBox(width: 12),
          // Steering mode switcher for driving profiles
          if (profile.isDrivingProfile)
            SegmentedButton<SteeringMode>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              segments: SteeringMode.values
                  .map((m) => ButtonSegment(
                        value: m,
                        label: Text(m.label, style: const TextStyle(fontSize: 11)),
                      ))
                  .toList(),
              selected: {profile.steeringMode},
              onSelectionChanged: (set) {
                if (set.isNotEmpty) {
                  final next = set.first;
                  if (next == SteeringMode.wheel &&
                      !profile.controls.any((c) => c.kind == ControlKind.steeringWheel)) {
                    profile.controls.add(ControllerProfileConfig.createTemplate(
                      ControlKind.steeringWheel,
                      id: 'steer_wheel',
                      x: 0.20,
                      y: 0.65,
                    ));
                  }
                  app.setSteeringMode(next);
                }
              },
            ),
          if (profile.isDrivingProfile && profile.steeringMode == SteeringMode.tilt) ...[
            const SizedBox(width: 6),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
              onPressed: () {
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => TiltCalibrationSheet(appState: app),
                );
              },
              icon: const Icon(Icons.screen_rotation, size: 14),
              label: const Text('Calibrate', style: TextStyle(fontSize: 11)),
            ),
          ],
          const Spacer(),
          // Connection & RTT status pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: ControllerTheme.bgDeep,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: ControllerTheme.borderSubtle),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: statusColor),
                ),
                const SizedBox(width: 6),
                Text(
                  net.status == ConnectionStatus.connected
                      ? '${net.latencyMs?.toStringAsFixed(1) ?? "--"} ms'
                      : net.status.name.toUpperCase(),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: app.editMode ? 'Exit Edit Mode' : 'Edit Layout',
            icon: Icon(
              app.editMode ? Icons.check_circle : Icons.tune,
              size: 20,
              color: app.editMode ? ControllerTheme.statusOk : ControllerTheme.textPrimary,
            ),
            onPressed: () => app.setEditMode(!app.editMode),
          ),
        ],
      ),
    );
  }

  Widget _buildTiltHudBanner(BuildContext context, ControllerAppState app) {
    final pct = (app.inputEngine.tiltSteeringValue * 100).round();
    return Positioned(
      left: 16,
      bottom: 18,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: ControllerTheme.bgSurface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: ControllerTheme.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.screen_rotation, size: 18, color: ControllerTheme.textSecondary),
            const SizedBox(width: 8),
            Text(
              'TILT STEER ${pct >= 0 ? '+' : ''}$pct%',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(width: 10),
            TextButton(
              onPressed: () => app.inputEngine.calibrateTiltNeutral(),
              child: const Text('Zero Neutral', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPositionedControl(
    ControlLayoutItem item,
    Size canvasSize,
    ControllerAppState app,
  ) {
    final w = (item.width * canvasSize.width).clamp(44.0, canvasSize.width * 0.8);
    final h = (item.height * canvasSize.height).clamp(42.0, canvasSize.height * 0.9);
    final left = (item.x * canvasSize.width - w * 0.5).clamp(0.0, canvasSize.width - w);
    final top = (item.y * canvasSize.height - h * 0.5).clamp(0.0, canvasSize.height - h);

    Widget child = _buildControlWidget(item, app);

    if (app.editMode) {
      final isSelected = app.selectedControlId == item.id;
      child = GestureDetector(
        onTap: () => app.selectControlForEdit(item.id),
        onPanUpdate: (details) {
          item.x = ((item.x * canvasSize.width + details.delta.dx) / canvasSize.width)
              .clamp(0.04, 0.96);
          item.y = ((item.y * canvasSize.height + details.delta.dy) / canvasSize.height)
              .clamp(0.05, 0.95);
          app.selectControlForEdit(item.id);
        },
        child: Stack(
          children: [
            IgnorePointer(
              child: Opacity(
                opacity: item.enabled ? 1.0 : 0.32,
                child: child,
              ),
            ),
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isSelected ? ControllerTheme.statusOk : Colors.white38,
                    width: isSelected ? 2.2 : 1.0,
                  ),
                ),
              ),
            ),
            // Bottom-right drag resize handle
            Positioned(
              right: 0,
              bottom: 0,
              child: GestureDetector(
                onPanUpdate: (d) {
                  item.width = (item.width + d.delta.dx / canvasSize.width).clamp(0.06, 0.55);
                  item.height = (item.height + d.delta.dy / canvasSize.height).clamp(0.08, 0.85);
                  app.selectControlForEdit(item.id);
                },
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: const BoxDecoration(
                    color: ControllerTheme.accentBright,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(6),
                      bottomRight: Radius.circular(12),
                    ),
                  ),
                  child: const Icon(Icons.open_in_full, size: 13, color: ControllerTheme.bgDeep),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Positioned(
      left: left,
      top: top,
      width: w,
      height: h,
      child: child,
    );
  }

  Widget _buildControlWidget(ControlLayoutItem item, ControllerAppState app) {
    final eng = app.inputEngine;
    final haptic = app.activeProfile.hapticFeedback ? () => app.hardware.triggerShiftHaptic() : null;

    switch (item.kind) {
      case ControlKind.throttleBar:
      case ControlKind.triggerRt:
        return AnalogTriggerBar(
          item: item,
          isThrottle: true,
          onChanged: eng.setThrottle,
        );
      case ControlKind.brakeBar:
      case ControlKind.triggerLt:
        return AnalogTriggerBar(
          item: item,
          isThrottle: false,
          onChanged: eng.setBrake,
        );
      case ControlKind.steeringSlider:
        return CenteredAnalogSlider(
          item: item,
          onChanged: eng.setSteeringSlider,
        );
      case ControlKind.steeringWheel:
        return VirtualSteeringWheel(
          item: item,
          onChanged: eng.setSteeringWheel,
        );
      case ControlKind.cameraSliderH:
        return CenteredAnalogSlider(
          item: item,
          onChanged: eng.setCameraX,
        );
      case ControlKind.cameraSliderV:
        return CenteredAnalogSlider(
          item: item,
          onChanged: eng.setCameraY,
        );
      case ControlKind.leftJoystick:
        return VirtualAnalogJoystick(
          item: item,
          onChanged: eng.setLeftJoystick,
        );
      case ControlKind.rightJoystick:
        return VirtualAnalogJoystick(
          item: item,
          onChanged: eng.setCamera,
        );
      case ControlKind.dpad:
        return VirtualDpadWidget(
          item: item,
          onMaskChanged: eng.setDpadMask,
        );
      case ControlKind.shiftUpButton:
      case ControlKind.shiftDownButton:
        final mask = item.buttonMask != XboxButtons.none
            ? item.buttonMask
            : (item.kind == ControlKind.shiftUpButton ? XboxButtons.b : XboxButtons.x);
        return ControllerActionButton(
          item: item,
          oneShotMode: true,
          onOneShotFire: () => eng.triggerOneShotButton(mask),
          onDown: (_) {},
          onUp: (_) {},
          onHaptic: haptic,
        );
      case ControlKind.reverseButton:
        eng.reverseToggleMode = item.toggleMode;
        eng.reverseButtonMask = item.buttonMask == XboxButtons.none ? XboxButtons.x : item.buttonMask;
        return ControllerActionButton(
          item: item,
          isActiveOverride: eng.isReverseActive,
          onDown: (_) => eng.triggerReverseDown(),
          onUp: (_) => eng.triggerReverseUp(),
          onHaptic: haptic,
        );
      default:
        final mask = item.buttonMask;
        Color? xboxFaceColor;
        if (!app.activeProfile.isDrivingProfile) {
          xboxFaceColor = switch (mask) {
            XboxButtons.a => const Color(0xFF22C55E),
            XboxButtons.b => const Color(0xFFEF4444),
            XboxButtons.x => const Color(0xFF3B82F6),
            XboxButtons.y => const Color(0xFFF59E0B),
            _ => null,
          };
        }
        return ControllerActionButton(
          item: item,
          onDown: (pid) => eng.setPointerButtonDown(pid, mask),
          onUp: (pid) => eng.setPointerButtonUp(pid),
          onHaptic: haptic,
          accentColor: xboxFaceColor,
        );
    }
  }
}

class _EditorGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..strokeWidth = 1;
    const step = 36.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
