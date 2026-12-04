import 'package:flutter/material.dart';

import '../profiles/controller_profile.dart';
import '../protocol/xbox_buttons.dart';
import '../theme/controller_theme.dart';

/// Compact side/bottom inspector shown only in Edit Mode so users can tune
/// size, opacity, orientation, visibility, sensitivity, deadzone, and button mappings.
class LayoutEditorPanel extends StatelessWidget {
  const LayoutEditorPanel({
    super.key,
    required this.profile,
    required this.selectedControl,
    required this.onSelectControl,
    required this.onChanged,
    required this.onRestoreDefaults,
    required this.onSaveAndExit,
    this.onAddControl,
    this.onDeleteControl,
    this.onClearCanvas,
  });

  final ControllerProfileConfig profile;
  final ControlLayoutItem? selectedControl;
  final ValueChanged<String> onSelectControl;
  final VoidCallback onChanged;
  final VoidCallback onRestoreDefaults;
  final VoidCallback onSaveAndExit;
  final ValueChanged<ControlKind>? onAddControl;
  final ValueChanged<String>? onDeleteControl;
  final VoidCallback? onClearCanvas;

  @override
  Widget build(BuildContext context) {
    final item = selectedControl;
    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: ControllerTheme.bgSurface.withValues(alpha: 0.96),
        border: const Border(
          left: BorderSide(color: ControllerTheme.borderSubtle),
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'LAYOUT EDITOR',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onRestoreDefaults,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Reset', style: TextStyle(fontSize: 11)),
                ),
                const SizedBox(width: 4),
                FilledButton(
                  onPressed: onSaveAndExit,
                  style: FilledButton.styleFrom(
                    backgroundColor: ControllerTheme.accentBright,
                    foregroundColor: ControllerTheme.bgDeep,
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Preview / Play', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          // Drag-and-drop button palette
          if (onAddControl != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'DRAG TO CANVAS',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: ControllerTheme.accentGlow,
                      ),
                    ),
                  ),
                  if (onClearCanvas != null)
                    GestureDetector(
                      onTap: onClearCanvas,
                      child: const Text(
                        'Blank Canvas',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: ControllerTheme.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: 40,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                scrollDirection: Axis.horizontal,
                itemCount: ControllerProfileConfig.paletteControls.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (context, idx) {
                  final entry = ControllerProfileConfig.paletteControls[idx];
                  final chip = Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1F262F),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: ControllerTheme.borderMetallic),
                    ),
                    child: Text(
                      '+ ${entry.label}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: ControllerTheme.textPrimary,
                      ),
                    ),
                  );
                  return Draggable<ControlKind>(
                    data: entry.kind,
                    feedback: Material(
                      color: Colors.transparent,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: ControllerTheme.accentGlow.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          entry.label,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: ControllerTheme.bgDeep,
                          ),
                        ),
                      ),
                    ),
                    childWhenDragging: Opacity(opacity: 0.4, child: chip),
                    child: GestureDetector(
                      onTap: () => onAddControl!(entry.kind),
                      child: chip,
                    ),
                  );
                },
              ),
            ),
            const Divider(height: 1),
          ],
          // Control selector strip (so disabled controls can be re-enabled)
          SizedBox(
            height: 44,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              scrollDirection: Axis.horizontal,
              itemCount: profile.controls.length,
              separatorBuilder: (context, index) => const SizedBox(width: 6),
              itemBuilder: (context, idx) {
                final c = profile.controls[idx];
                final isSelected = c.id == item?.id;
                return ChoiceChip(
                  label: Text(
                    c.label,
                    style: TextStyle(
                      fontSize: 11,
                      color: c.enabled ? null : ControllerTheme.textMuted,
                    ),
                  ),
                  selected: isSelected,
                  onSelected: (_) => onSelectControl(c.id),
                );
              },
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: item == null
                ? const Center(
                    child: Text(
                      'Drag any control to move.\nTap a control to tune size, opacity & mapping.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: ControllerTheme.textSecondary),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Enabled', style: TextStyle(fontSize: 13)),
                        value: item.enabled,
                        onChanged: (v) {
                          item.enabled = v;
                          onChanged();
                        },
                      ),
                      _sliderRow('Opacity', item.opacity, 0.2, 1.0, (v) {
                        item.opacity = v;
                        onChanged();
                      }),
                      _sliderRow('Width', item.width, 0.06, 0.55, (v) {
                        item.width = v;
                        onChanged();
                      }),
                      _sliderRow('Height', item.height, 0.08, 0.85, (v) {
                        item.height = v;
                        onChanged();
                      }),
                      if (item.kind == ControlKind.throttleBar ||
                          item.kind == ControlKind.brakeBar ||
                          item.kind == ControlKind.cameraSliderH ||
                          item.kind == ControlKind.cameraSliderV ||
                          item.kind == ControlKind.steeringSlider)
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Vertical Orientation', style: TextStyle(fontSize: 13)),
                          value: item.vertical,
                          onChanged: (v) {
                            item.vertical = v;
                            onChanged();
                          },
                        ),
                      if (item.kind == ControlKind.steeringSlider ||
                          item.kind == ControlKind.steeringWheel ||
                          item.kind == ControlKind.leftJoystick ||
                          item.kind == ControlKind.rightJoystick ||
                          item.kind == ControlKind.cameraSliderH ||
                          item.kind == ControlKind.cameraSliderV) ...[
                        _sliderRow('Sensitivity', item.sensitivity, 0.4, 2.0, (v) {
                          item.sensitivity = v;
                          onChanged();
                        }),
                        _sliderRow('Deadzone', item.deadzone, 0.0, 0.25, (v) {
                          item.deadzone = v;
                          onChanged();
                        }),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Spring to Center', style: TextStyle(fontSize: 13)),
                          value: item.springToCenter,
                          onChanged: (v) {
                            item.springToCenter = v;
                            onChanged();
                          },
                        ),
                      ],
                      if (item.kind == ControlKind.cameraSliderH ||
                          item.kind == ControlKind.cameraSliderV)
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Invert Axis', style: TextStyle(fontSize: 13)),
                          value: item.invert,
                          onChanged: (v) {
                            item.invert = v;
                            onChanged();
                          },
                        ),
                      if (item.kind == ControlKind.leftJoystick)
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Horizontal-Dominant Racing', style: TextStyle(fontSize: 13)),
                          value: item.horizontalDominant,
                          onChanged: (v) {
                            item.horizontalDominant = v;
                            onChanged();
                          },
                        ),
                      if (item.kind == ControlKind.reverseButton) ...[
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Toggle Mode (vs Hold)', style: TextStyle(fontSize: 13)),
                          value: item.toggleMode,
                          onChanged: (v) {
                            item.toggleMode = v;
                            onChanged();
                          },
                        ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Accidental Tap Guard', style: TextStyle(fontSize: 13)),
                          value: item.accidentalTapGuard,
                          onChanged: (v) {
                            item.accidentalTapGuard = v;
                            onChanged();
                          },
                        ),
                      ],
                      if (item.kind == ControlKind.shiftUpButton ||
                          item.kind == ControlKind.shiftDownButton)
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Repeat While Held', style: TextStyle(fontSize: 13)),
                          value: item.repeatOnHold,
                          onChanged: (v) {
                            item.repeatOnHold = v;
                            onChanged();
                          },
                        ),
                      if (item.buttonMask != XboxButtons.none ||
                          item.kind == ControlKind.reverseButton ||
                          item.kind == ControlKind.shiftUpButton ||
                          item.kind == ControlKind.shiftDownButton ||
                          item.kind == ControlKind.handbrakeButton ||
                          item.kind == ControlKind.hornButton ||
                          item.kind == ControlKind.cameraResetButton) ...[
                        const SizedBox(height: 8),
                        const Text(
                          'Xbox Button Mapping',
                          style: TextStyle(fontSize: 11, color: ControllerTheme.textSecondary),
                        ),
                        const SizedBox(height: 4),
                        DropdownButtonFormField<int>(
                          initialValue: XboxButtons.allBindable.any((e) => e.mask == item.buttonMask)
                              ? item.buttonMask
                              : XboxButtons.a,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: XboxButtons.allBindable
                              .map((e) => DropdownMenuItem<int>(
                                    value: e.mask,
                                    child: Text(e.label, style: const TextStyle(fontSize: 13)),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              item.buttonMask = v;
                              onChanged();
                            }
                          },
                        ),
                      ],
                      if (onDeleteControl != null) ...[
                        const SizedBox(height: 14),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: ControllerTheme.statusErr,
                            side: const BorderSide(color: ControllerTheme.statusErr),
                          ),
                          onPressed: () => onDeleteControl!(item.id),
                          icon: const Icon(Icons.delete_outline, size: 16),
                          label: const Text('Remove Control', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _sliderRow(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 12, color: ControllerTheme.textSecondary)),
            Text(value.toStringAsFixed(2), style: const TextStyle(fontSize: 12)),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
