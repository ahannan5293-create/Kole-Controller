import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme/controller_theme.dart';

class TiltCalibrationSheet extends StatelessWidget {
  const TiltCalibrationSheet({super.key, required this.appState});

  final ControllerAppState appState;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final cfg = appState.activeProfile.tiltConfig;
        final eng = appState.inputEngine;
        final rawDeg = eng.tiltRawAngleRad * (180.0 / math.pi);
        final neutralDeg = eng.tiltNeutralAngleRad * (180.0 / math.pi);
        final steerPct = (eng.tiltSteeringValue * 100.0).round();

        return Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            color: ControllerTheme.bgSurface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            border: Border(top: BorderSide(color: ControllerTheme.borderSubtle)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'TILT STEERING CALIBRATION',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 1.1),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Live telemetry banner
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: ControllerTheme.bgDeep,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ControllerTheme.borderSubtle),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _metric('CURRENT TILT', '${rawDeg.toStringAsFixed(1)}°'),
                          _metric('NEUTRAL', '${neutralDeg.toStringAsFixed(1)}°'),
                          _metric('STEERING OUT', '${steerPct >= 0 ? '+' : ''}$steerPct%'),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Visual steering bar
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final w = constraints.maxWidth;
                          final norm = eng.tiltSteeringValue.clamp(-1.0, 1.0);
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                height: 10,
                                width: w,
                                decoration: BoxDecoration(
                                  color: ControllerTheme.bgElevated,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                              Container(width: 2, height: 16, color: Colors.white38),
                              Transform.translate(
                                offset: Offset(norm * (w * 0.46), 0),
                                child: Container(
                                  width: 18,
                                  height: 18,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: ControllerTheme.accentBright,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          appState.calibrateTiltNeutral();
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: ControllerTheme.accentBright,
                          foregroundColor: ControllerTheme.bgDeep,
                        ),
                        icon: const Icon(Icons.center_focus_strong, size: 18),
                        label: const Text('Set Neutral Position'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () {
                        eng.resetTiltCalibration();
                        appState.updateTiltConfig(cfg..maxTiltDegrees = 35..sensitivity = 1.0..deadzone = 0.05..smoothing = 0.16..invert = false..enabled = true);
                      },
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Reset Calibration'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enable Tilt Steering'),
                  value: cfg.enabled,
                  onChanged: (v) => appState.updateTiltConfig(cfg.copy()..enabled = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Reverse Tilt Direction'),
                  value: cfg.invert,
                  onChanged: (v) => appState.updateTiltConfig(cfg.copy()..invert = v),
                ),
                _slider(
                  'Max Tilt Angle (${cfg.maxTiltDegrees.round()}°)',
                  cfg.maxTiltDegrees,
                  15,
                  65,
                  (v) => appState.updateTiltConfig(cfg.copy()..maxTiltDegrees = v),
                ),
                _slider(
                  'Sensitivity (${cfg.sensitivity.toStringAsFixed(2)}x)',
                  cfg.sensitivity,
                  0.5,
                  2.0,
                  (v) => appState.updateTiltConfig(cfg.copy()..sensitivity = v),
                ),
                _slider(
                  'Deadzone (${(cfg.deadzone * 100).round()}%)',
                  cfg.deadzone,
                  0.0,
                  0.20,
                  (v) => appState.updateTiltConfig(cfg.copy()..deadzone = v),
                ),
                _slider(
                  'Low-Lag Smoothing (${(cfg.smoothing * 100).round()}%)',
                  cfg.smoothing,
                  0.0,
                  0.55,
                  (v) => appState.updateTiltConfig(cfg.copy()..smoothing = v),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _metric(String label, String value) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: ControllerTheme.textSecondary)),
        const SizedBox(height: 3),
        Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      ],
    );
  }

  Widget _slider(String label, double value, double min, double max, ValueChanged<double> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: ControllerTheme.textSecondary)),
        Slider(value: value.clamp(min, max), min: min, max: max, onChanged: onChanged),
      ],
    );
  }
}
