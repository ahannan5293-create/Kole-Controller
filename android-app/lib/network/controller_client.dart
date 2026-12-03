import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../protocol/hmac_sha256.dart';
import '../protocol/protocol_packet.dart';
import '../protocol/xbox_buttons.dart';
import '../storage/local_storage.dart';

class DiscoveredPcHost {
  DiscoveredPcHost({
    required this.ip,
    required this.hostName,
    required this.controlPort,
    required this.inputPort,
    required this.activeProfile,
    required this.lastSeen,
  });

  final String ip;
  final String hostName;
  final int controlPort;
  final int inputPort;
  final String activeProfile;
  final DateTime lastSeen;
}

enum ConnectionStatus {
  disconnected,
  pairing,
  connected,
  reconnecting,
  error,
}

/// Manages local UDP discovery, authenticated TCP pairing/reconnect,
/// 60-120 Hz UDP full-state snapshot transmission, RTT ping/pong, and clean disconnect.
class ControllerNetworkClient {
  ControllerNetworkClient({
    required this.stateProvider,
    required this.activeProfileProvider,
  });

  final NormalizedGamepadState Function() stateProvider;
  final ControllerProfileId Function() activeProfileProvider;

  ConnectionStatus status = ConnectionStatus.disconnected;
  String statusDetail = 'Not connected';
  double? latencyMs;
  int sentPackets = 0;

  void Function()? onStatusChanged;
  void Function(ControllerProfileId remoteProfile)? onRemoteProfileChanged;

  Socket? _controlSocket;
  RawDatagramSocket? _udpSocket;
  Timer? _streamTimer;
  Timer? _pingTimer;
  Timer? _reconnectTimer;

  PairedHostRecord? _pairedRecord;
  int _sessionId = 0;
  Uint8List? _sessionKey;
  int _sequence = 0;
  final Stopwatch _monoWatch = Stopwatch()..start();
  bool _manualDisconnect = false;

  /// Listens briefly on UDP discovery port (45120) for PC beacons.
  Future<List<DiscoveredPcHost>> discoverHosts({
    int discoveryPort = 45120,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final found = <String, DiscoveredPcHost>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort, reuseAddress: true);
      socket.broadcastEnabled = true;

      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket?.receive();
        if (dg == null) return;
        try {
          final text = utf8.decode(dg.data);
          final map = jsonDecode(text) as Map<String, dynamic>;
          if (map['type'] != 'PC_BEACON') return;
          final ip = dg.address.address;
          found[ip] = DiscoveredPcHost(
            ip: ip,
            hostName: map['hostName'] as String? ?? ip,
            controlPort: (map['controlPort'] as num?)?.toInt() ?? 45121,
            inputPort: (map['inputPort'] as num?)?.toInt() ?? 45122,
            activeProfile: map['activeProfile'] as String? ?? 'forza_horizon',
            lastSeen: DateTime.now(),
          );
        } catch (_) {}
      });

      // Also broadcast active probe on 255.255.255.255
      final probe = utf8.encode(jsonEncode({'type': 'DISCOVER_HOST', 'protocolVersion': 1}));
      try {
        socket.send(probe, InternetAddress('255.255.255.255'), discoveryPort);
      } catch (_) {}

      await Future<void>.delayed(timeout);
      await sub.cancel();
    } catch (_) {
      // Port busy or no network permission
    } finally {
      socket?.close();
    }
    return found.values.toList();
  }

  StreamSubscription<Uint8List>? _controlSub;
  Completer<Map<String, dynamic>?>? _pendingHandshake;

  Future<({bool ok, String message, PairedHostRecord? record})> pairWithPin({
    required String hostIp,
    required int controlPort,
    required int inputPort,
    required String pin,
    required String deviceId,
    required String deviceName,
    int targetHz = 100,
  }) async {
    _manualDisconnect = false;
    _setStatus(ConnectionStatus.pairing, 'Pairing with $hostIp...');

    try {
      final socket = await Socket.connect(hostIp, controlPort, timeout: const Duration(seconds: 4));
      final handshakeCompleter = Completer<Map<String, dynamic>?>();
      _pendingHandshake = handshakeCompleter;
      _attachControlStream(socket, targetHz);

      await _writeFramedJson(socket, {
        'type': 'PAIR_REQUEST',
        'protocolVersion': 1,
        'deviceId': deviceId,
        'deviceName': deviceName,
        'pin': pin.trim(),
      });

      final response = await handshakeCompleter.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => null,
      );
      _pendingHandshake = null;

      if (response == null || response['accepted'] != true) {
        await _teardownTransportOnly();
        final err = response?['error'] as String? ?? 'Pairing rejected by host.';
        _setStatus(ConnectionStatus.error, err);
        return (ok: false, message: err, record: null);
      }

      final sessionId = (response['sessionId'] as num).toInt();
      final keyB64 = response['sessionKeyBase64'] as String;
      final keyBytes = base64Decode(keyB64);

      final record = PairedHostRecord(
        deviceId: deviceId,
        hostIp: hostIp,
        hostName: hostIp,
        controlPort: controlPort,
        inputPort: inputPort,
        sessionKeyBase64: keyB64,
      );

      await _activateUdpSession(socket, record, sessionId, keyBytes, targetHz);
      final remoteProfile = response['activeProfile'] as String?;
      if (remoteProfile != null) {
        onRemoteProfileChanged?.call(ControllerProfileId.fromSlug(remoteProfile));
      }
      return (ok: true, message: 'Paired and connected to $hostIp', record: record);
    } catch (e) {
      _pendingHandshake = null;
      _setStatus(ConnectionStatus.error, 'Connection failed: $e');
      return (ok: false, message: 'Connection failed: $e', record: null);
    }
  }

  Future<({bool ok, String message})> connectPaired(
    PairedHostRecord record, {
    int targetHz = 100,
  }) async {
    _manualDisconnect = false;
    _pairedRecord = record;
    _setStatus(ConnectionStatus.reconnecting, 'Connecting to ${record.hostIp}...');

    try {
      final keyBytes = base64Decode(record.sessionKeyBase64);
      final nonceBytes = Uint8List.fromList(
        List<int>.generate(16, (_) => math.Random.secure().nextInt(256)),
      );
      final nonceB64 = base64Encode(nonceBytes);
      final authPayload = utf8.encode('${record.deviceId}:$nonceB64');
      final hmac = HmacSha256.compute(keyBytes, Uint8List.fromList(authPayload));

      final socket = await Socket.connect(
        record.hostIp,
        record.controlPort,
        timeout: const Duration(seconds: 4),
      );
      final handshakeCompleter = Completer<Map<String, dynamic>?>();
      _pendingHandshake = handshakeCompleter;
      _attachControlStream(socket, targetHz);

      await _writeFramedJson(socket, {
        'type': 'AUTH_HELLO',
        'protocolVersion': 1,
        'deviceId': record.deviceId,
        'nonceBase64': nonceB64,
        'hmacBase64': base64Encode(hmac),
      });

      final response = await handshakeCompleter.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => null,
      );
      _pendingHandshake = null;

      if (response == null || response['accepted'] != true) {
        await _teardownTransportOnly();
        final err = response?['error'] as String? ?? 'Authentication rejected; pair again with PIN.';
        _setStatus(ConnectionStatus.error, err);
        return (ok: false, message: err);
      }

      final sessionId = (response['sessionId'] as num).toInt();
      await _activateUdpSession(socket, record, sessionId, keyBytes, targetHz);
      final remoteProfile = response['activeProfile'] as String?;
      if (remoteProfile != null) {
        onRemoteProfileChanged?.call(ControllerProfileId.fromSlug(remoteProfile));
      }
      return (ok: true, message: 'Connected to ${record.hostIp}');
    } catch (e) {
      _pendingHandshake = null;
      _setStatus(ConnectionStatus.error, 'Reconnect failed: $e');
      _scheduleReconnect(targetHz);
      return (ok: false, message: 'Reconnect failed: $e');
    }
  }

  Future<void> _activateUdpSession(
    Socket controlSocket,
    PairedHostRecord record,
    int sessionId,
    Uint8List sessionKey,
    int targetHz,
  ) async {
    _streamTimer?.cancel();
    _pingTimer?.cancel();
    _udpSocket?.close();

    _controlSocket = controlSocket;
    _pairedRecord = record;
    _sessionId = sessionId;
    _sessionKey = sessionKey;
    _sequence = 0;

    _udpSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    _udpSocket!.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = _udpSocket?.receive();
      if (dg == null || _sessionKey == null) return;
      final decoded = ProtocolPacketCodec.tryDecodeAndVerify(dg.data, _sessionKey!);
      if (decoded != null && decoded.type == PacketType.pong) {
        final nowUs = _monoWatch.elapsedMicroseconds;
        final rttUs = (nowUs - decoded.timestampUs).clamp(0, 5000000);
        latencyMs = rttUs / 1000.0;
        onStatusChanged?.call();
      }
    });

    final hz = targetHz.clamp(60, 120);
    final intervalUs = (1000000 / hz).round();
    _streamTimer = Timer.periodic(Duration(microseconds: intervalUs), (_) {
      _sendSnapshot(PacketType.inputSnapshot);
    });

    _pingTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      _sendSnapshot(PacketType.ping);
    });

    _setStatus(ConnectionStatus.connected, 'Connected (${record.hostIp}) • $hz Hz');
  }

  void _sendSnapshot(PacketType type) {
    final udp = _udpSocket;
    final key = _sessionKey;
    final record = _pairedRecord;
    if (udp == null || key == null || record == null) return;

    _sequence = (_sequence + 1) & 0xFFFFFFFF;
    if (_sequence == 0) _sequence = 1;

    final packet = ProtocolPacketCodec.encodePacket(
      type: type,
      sessionId: _sessionId,
      sequence: _sequence,
      timestampUs: _monoWatch.elapsedMicroseconds,
      state: stateProvider(),
      profileId: activeProfileProvider(),
      sessionKey: key,
    );

    try {
      udp.send(packet, InternetAddress(record.hostIp), record.inputPort);
      if (type == PacketType.inputSnapshot) {
        sentPackets++;
      }
    } catch (_) {}
  }

  Future<void> sendProfileChanged(ControllerProfileId profile) async {
    final sock = _controlSocket;
    if (sock == null) return;
    try {
      await _writeFramedJson(sock, {
        'type': 'PROFILE_CHANGE',
        'profileId': profile.wireSlug,
      });
    } catch (_) {}
  }

  void _attachControlStream(Socket socket, int targetHz) {
    unawaited(_controlSub?.cancel());
    final buffer = BytesBuilder(copy: false);
    _controlSub = socket.listen(
      (chunk) {
        buffer.add(chunk);
        while (true) {
          final bytes = buffer.toBytes();
          if (bytes.length < 4) break;
          final len = ByteData.sublistView(bytes, 0, 4).getUint32(0, Endian.big);
          if (len == 0 || len > 65536) {
            socket.destroy();
            break;
          }
          if (bytes.length < 4 + len) break;
          final msgBytes = bytes.sublist(4, 4 + len);
          final remaining = bytes.sublist(4 + len);
          buffer.clear();
          if (remaining.isNotEmpty) buffer.add(remaining);

          try {
            final map = jsonDecode(utf8.decode(msgBytes)) as Map<String, dynamic>;
            if (_pendingHandshake != null && !_pendingHandshake!.isCompleted) {
              _pendingHandshake!.complete(map);
              continue;
            }
            if (map['type'] == 'PROFILE_CHANGE') {
              final slug = map['profileId'] as String?;
              if (slug != null) {
                onRemoteProfileChanged?.call(ControllerProfileId.fromSlug(slug));
              }
            }
          } catch (_) {}
        }
      },
      onDone: () {
        if (_pendingHandshake != null && !_pendingHandshake!.isCompleted) {
          _pendingHandshake!.complete(null);
        }
        if (!_manualDisconnect) {
          _setStatus(ConnectionStatus.reconnecting, 'Host connection closed. Reconnecting...');
          _scheduleReconnect(targetHz);
        }
      },
      onError: (_) {
        if (_pendingHandshake != null && !_pendingHandshake!.isCompleted) {
          _pendingHandshake!.complete(null);
        }
        if (!_manualDisconnect) {
          _setStatus(ConnectionStatus.reconnecting, 'Connection lost. Reconnecting...');
          _scheduleReconnect(targetHz);
        }
      },
      cancelOnError: true,
    );
  }

  void _scheduleReconnect(int targetHz) {
    _reconnectTimer?.cancel();
    if (_manualDisconnect || _pairedRecord == null) return;
    _reconnectTimer = Timer(const Duration(seconds: 2), () {
      if (!_manualDisconnect && _pairedRecord != null && status != ConnectionStatus.connected) {
        unawaited(connectPaired(_pairedRecord!, targetHz: targetHz));
      }
    });
  }

  Future<void> disconnect() async {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    if (_udpSocket != null && _sessionKey != null && _pairedRecord != null) {
      _sendSnapshot(PacketType.disconnect);
    }
    await _teardownTransportOnly();
    _setStatus(ConnectionStatus.disconnected, 'Disconnected');
  }

  Future<void> _teardownTransportOnly() async {
    _streamTimer?.cancel();
    _streamTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
    await _controlSub?.cancel();
    _controlSub = null;
    try {
      await _controlSocket?.close();
    } catch (_) {
      _controlSocket?.destroy();
    }
    _controlSocket = null;
  }

  void _setStatus(ConnectionStatus next, String detail) {
    status = next;
    statusDetail = detail;
    onStatusChanged?.call();
  }

  static Future<void> _writeFramedJson(Socket socket, Map<String, dynamic> map) async {
    final jsonBytes = utf8.encode(jsonEncode(map));
    final header = Uint8List(4);
    ByteData.sublistView(header).setUint32(0, jsonBytes.length, Endian.big);
    socket.add(header);
    socket.add(jsonBytes);
    await socket.flush();
  }
}
