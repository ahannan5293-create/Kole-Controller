import 'dart:convert';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../network/controller_client.dart';
import '../theme/controller_theme.dart';

class SettingsPairingScreen extends StatefulWidget {
  const SettingsPairingScreen({super.key, required this.appState});

  final ControllerAppState appState;

  @override
  State<SettingsPairingScreen> createState() => _SettingsPairingScreenState();
}

class _SettingsPairingScreenState extends State<SettingsPairingScreen> {
  final _ipController = TextEditingController();
  final _pinController = TextEditingController();
  final _controlPortController = TextEditingController(text: '45121');
  final _inputPortController = TextEditingController(text: '45122');
  final _qrJsonController = TextEditingController();
  final _deviceNameController = TextEditingController();

  bool _discovering = false;
  List<DiscoveredPcHost> _hosts = const [];
  String? _feedback;

  @override
  void initState() {
    super.initState();
    final s = widget.appState.settings;
    _ipController.text = s.lastManualIp;
    _controlPortController.text = s.lastControlPort.toString();
    _inputPortController.text = s.lastInputPort.toString();
    _deviceNameController.text = s.deviceName;
  }

  @override
  void dispose() {
    _ipController.dispose();
    _pinController.dispose();
    _controlPortController.dispose();
    _inputPortController.dispose();
    _qrJsonController.dispose();
    _deviceNameController.dispose();
    super.dispose();
  }

  Future<void> _scanLan() async {
    setState(() {
      _discovering = true;
      _feedback = 'Scanning local Wi-Fi / USB tethering subnet...';
    });
    final found = await widget.appState.network.discoverHosts(
      discoveryPort: widget.appState.settings.discoveryPort,
    );
    if (!mounted) return;
    setState(() {
      _discovering = false;
      _hosts = found;
      _feedback = found.isEmpty
          ? 'No PC beacons heard. Ensure Windows companion has Discovery enabled or enter IP manually.'
          : 'Found ${found.length} Windows host(s). Tap to select.';
    });
  }

  void _applyQrPayload() {
    try {
      final map = jsonDecode(_qrJsonController.text.trim()) as Map<String, dynamic>;
      final ips = (map['ips'] as List<dynamic>? ?? const []).cast<String>();
      if (ips.isNotEmpty) _ipController.text = ips.first;
      if (map['controlPort'] != null) _controlPortController.text = map['controlPort'].toString();
      if (map['inputPort'] != null) _inputPortController.text = map['inputPort'].toString();
      if (map['pin'] != null) _pinController.text = map['pin'].toString();
      setState(() => _feedback = 'QR pairing payload loaded. Tap Pair & Connect.');
    } catch (e) {
      setState(() => _feedback = 'Invalid QR JSON payload: $e');
    }
  }

  Future<void> _pairNow() async {
    final ip = _ipController.text.trim();
    final pin = _pinController.text.trim();
    final cPort = int.tryParse(_controlPortController.text.trim()) ?? 45121;
    final iPort = int.tryParse(_inputPortController.text.trim()) ?? 45122;

    if (ip.isEmpty || pin.length < 4) {
      setState(() => _feedback = 'Enter a valid PC IP address and pairing PIN.');
      return;
    }

    final res = await widget.appState.pairAndSave(
      hostIp: ip,
      controlPort: cPort,
      inputPort: iPort,
      pin: pin,
    );
    if (!mounted) return;
    setState(() => _feedback = res.message);
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.appState;
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: ControllerTheme.bgDeep,
          appBar: AppBar(
            backgroundColor: ControllerTheme.bgSurface,
            title: const Text('SETTINGS & WINDOWS PAIRING', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
          body: SafeArea(
            child: Row(
              children: [
                // Left column: Discovery & Pairing
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text('LOCAL PC DISCOVERY & PAIRING',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ControllerTheme.textSecondary)),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          FilledButton.icon(
                            onPressed: _discovering ? null : _scanLan,
                            style: FilledButton.styleFrom(
                              backgroundColor: ControllerTheme.accentBright,
                              foregroundColor: ControllerTheme.bgDeep,
                            ),
                            icon: const Icon(Icons.radar, size: 18),
                            label: Text(_discovering ? 'Scanning...' : 'Auto-Discover PC'),
                          ),
                          const SizedBox(width: 10),
                          if (app.pairedHost != null)
                            OutlinedButton.icon(
                              onPressed: () async {
                                final res = await app.reconnectSaved();
                                if (mounted) setState(() => _feedback = res.message);
                              },
                              icon: const Icon(Icons.link, size: 18),
                              label: Text('Reconnect ${app.pairedHost!.hostIp}'),
                            ),
                        ],
                      ),
                      if (_hosts.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        for (final h in _hosts)
                          Card(
                            color: ControllerTheme.bgSurface,
                            child: ListTile(
                              title: Text('${h.hostName} (${h.ip})'),
                              subtitle: Text('Control :${h.controlPort} • Input :${h.inputPort}'),
                              trailing: const Text('SELECT'),
                              onTap: () {
                                _ipController.text = h.ip;
                                _controlPortController.text = h.controlPort.toString();
                                _inputPortController.text = h.inputPort.toString();
                              },
                            ),
                          ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _ipController,
                              decoration: const InputDecoration(
                                labelText: 'Windows PC IP (Wi-Fi or USB RNDIS)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _pinController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'One-Time PIN',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _controlPortController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Control Port',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _inputPortController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'UDP Input Port',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          FilledButton(
                            onPressed: _pairNow,
                            style: FilledButton.styleFrom(
                              backgroundColor: ControllerTheme.accentBright,
                              foregroundColor: ControllerTheme.bgDeep,
                            ),
                            child: const Text('Pair & Connect'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _qrJsonController,
                        decoration: InputDecoration(
                          labelText: 'Paste QR Pairing Payload JSON (optional)',
                          border: const OutlineInputBorder(),
                          isDense: true,
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.qr_code_2),
                            onPressed: _applyQrPayload,
                          ),
                        ),
                      ),
                      if (_feedback != null) ...[
                        const SizedBox(height: 10),
                        Text(_feedback!, style: const TextStyle(fontSize: 12, color: ControllerTheme.statusWarn)),
                      ],
                    ],
                  ),
                ),
                const VerticalDivider(width: 1),
                // Right column: Input rate, device identity, privacy/permissions
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text('STREAMING & DEVICE SETTINGS',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ControllerTheme.textSecondary)),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _deviceNameController,
                        decoration: const InputDecoration(
                          labelText: 'Phone Name Shown on Windows',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (v) {
                          app.settings.deviceName = v.trim().isEmpty ? 'Android Controller' : v.trim();
                          app.updateSettings(app.settings);
                        },
                      ),
                      const SizedBox(height: 14),
                      Text('Input Update Frequency: ${app.settings.targetUpdateHz} Hz',
                          style: const TextStyle(fontSize: 13)),
                      Slider(
                        value: app.settings.targetUpdateHz.toDouble().clamp(60, 120),
                        min: 60,
                        max: 120,
                        divisions: 6,
                        label: '${app.settings.targetUpdateHz} Hz',
                        onChanged: (v) {
                          app.settings.targetUpdateHz = v.round();
                          app.updateSettings(app.settings);
                        },
                      ),
                      const Divider(),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Connection Status'),
                        subtitle: Text(app.network.statusDetail),
                        trailing: app.network.status == ConnectionStatus.connected
                            ? OutlinedButton(
                                onPressed: () => app.disconnect(),
                                child: const Text('Disconnect'),
                              )
                            : null,
                      ),
                      if (app.pairedHost != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => app.forgetPairedHost(),
                            icon: const Icon(Icons.delete_outline, color: ControllerTheme.statusErr),
                            label: const Text('Forget Paired PC', style: TextStyle(color: ControllerTheme.statusErr)),
                          ),
                        ),
                      const Divider(),
                      const Text(
                        'LOCAL PRIVACY & PERMISSIONS\n'
                        '• INTERNET / ACCESS_NETWORK_STATE / ACCESS_WIFI_STATE: Local LAN & USB RNDIS sockets only.\n'
                        '• VIBRATE: Optional tactile gear-shift pulse.\n'
                        '• Motion Sensors: Read locally for Mode C tilt steering.\n'
                        '• Zero telemetry, zero analytics, zero cloud servers.',
                        style: TextStyle(fontSize: 11, color: ControllerTheme.textSecondary, height: 1.45),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
