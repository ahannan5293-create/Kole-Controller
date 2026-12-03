import 'package:flutter/material.dart';

import '../app_state.dart';
import '../network/controller_client.dart';
import '../protocol/xbox_buttons.dart';
import '../theme/controller_theme.dart';
import 'controller_play_screen.dart';
import 'settings_pairing_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.appState});

  final ControllerAppState appState;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final net = appState.network;
        final isConnected = net.status == ConnectionStatus.connected;

        return Scaffold(
          backgroundColor: ControllerTheme.bgDeep,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header Bar
                  Row(
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'WIRELESS XBOX CONTROLLER',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.5,
                              color: ControllerTheme.textPrimary,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Private Local-Network Analog XInput Host',
                            style: TextStyle(fontSize: 12, color: ControllerTheme.textSecondary),
                          ),
                        ],
                      ),
                      const Spacer(),
                      // Connection Status Pill
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: ControllerTheme.bgSurface,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: ControllerTheme.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isConnected
                                    ? ControllerTheme.statusOk
                                    : ControllerTheme.textMuted,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              isConnected
                                  ? 'PC CONNECTED • ${net.latencyMs?.toStringAsFixed(1) ?? "--"} ms'
                                  : (appState.pairedHost != null
                                      ? 'PAIRED: ${appState.pairedHost!.hostIp} (OFFLINE)'
                                      : 'NOT PAIRED'),
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      if (!isConnected && appState.pairedHost != null)
                        FilledButton(
                          onPressed: () => appState.reconnectSaved(),
                          style: FilledButton.styleFrom(
                            backgroundColor: ControllerTheme.accentBright,
                            foregroundColor: ControllerTheme.bgDeep,
                          ),
                          child: const Text('Reconnect'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  // 5-Tile Landscape Grid: Forza, GTA V, Rocket League, Custom Layout, Settings
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: _ProfileTile(
                            title: 'FORZA HORIZON',
                            subtitle: 'Analog Driving Dashboard\nThrottle • Brake • 3 Steer Modes • Shift',
                            icon: Icons.speed,
                            badge: 'DRIVING',
                            onTap: () => _openProfile(context, ControllerProfileId.forzaHorizon),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _ProfileTile(
                            title: 'GTA V',
                            subtitle: 'Analog Vehicle Dashboard\nThrottle • Brake • Camera • Handbrake',
                            icon: Icons.directions_car,
                            badge: 'DRIVING',
                            onTap: () => _openProfile(context, ControllerProfileId.gtaV),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _ProfileTile(
                            title: 'ROCKET LEAGUE',
                            subtitle: 'Full Virtual Xbox 360\nDual Sticks • LT/RT • LB/RB • ABXY',
                            icon: Icons.sports_esports,
                            badge: 'FULL XBOX',
                            onTap: () => _openProfile(context, ControllerProfileId.rocketLeague),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _ProfileTile(
                            title: 'CUSTOM LAYOUT',
                            subtitle: 'Personalized Driving Rig\nIndependent Saved Configuration',
                            icon: Icons.dashboard_customize,
                            badge: 'CUSTOM',
                            onTap: () => _openProfile(context, ControllerProfileId.custom),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _ProfileTile(
                            title: 'SETTINGS',
                            subtitle: 'PC Pairing • QR / PIN\nUpdate Hz • Network Diagnostics',
                            icon: Icons.settings,
                            badge: 'SETUP',
                            isSecondary: true,
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => SettingsPairingScreen(appState: appState),
                                ),
                              );
                            },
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
    );
  }

  Future<void> _openProfile(BuildContext context, ControllerProfileId id) async {
    await appState.selectProfile(id);
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ControllerPlayScreen(appState: appState),
      ),
    );
  }
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.badge,
    required this.onTap,
    this.isSecondary = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final String badge;
  final VoidCallback onTap;
  final bool isSecondary;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSecondary ? ControllerTheme.bgDeep : ControllerTheme.bgSurface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSecondary
                  ? ControllerTheme.borderSubtle
                  : const Color(0xFF323845),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(icon, size: 28, color: ControllerTheme.accentBright),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: ControllerTheme.bgElevated,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                        color: ControllerTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                  color: ControllerTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 11,
                  color: ControllerTheme.textSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
