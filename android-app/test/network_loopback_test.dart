import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';

import 'package:wireless_controller/network/controller_client.dart';
import 'package:wireless_controller/protocol/protocol_packet.dart';
import 'package:wireless_controller/protocol/xbox_buttons.dart';

void main() {
  test('ControllerNetworkClient pairs over TCP, streams authenticated UDP snapshots, measures RTT, and sends Disconnect',
      () async {
    final sessionKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
    final keyB64 = base64Encode(sessionKey);
    const sessionId = 4242;

    final tcpServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final udpServer = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);

    final receivedPackets = <({PacketType type, int rightTrigger, int buttons, int seq})>[];
    final gotDisconnect = Completer<void>();

    udpServer.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = udpServer.receive();
      if (dg == null) return;
      final decoded = ProtocolPacketCodec.tryDecodeAndVerify(dg.data, sessionKey);
      if (decoded == null) return;
      receivedPackets.add((
        type: decoded.type,
        rightTrigger: decoded.rightTrigger,
        buttons: decoded.buttons,
        seq: decoded.sequence,
      ));
      if (decoded.type == PacketType.ping) {
        final pong = ProtocolPacketCodec.encodePacket(
          type: PacketType.pong,
          sessionId: decoded.sessionId,
          sequence: decoded.sequence,
          timestampUs: decoded.timestampUs,
          state: NormalizedGamepadState.neutral,
          profileId: ControllerProfileId.forzaHorizon,
          sessionKey: sessionKey,
        );
        udpServer.send(pong, dg.address, dg.port);
      } else if (decoded.type == PacketType.disconnect && !gotDisconnect.isCompleted) {
        gotDisconnect.complete();
      }
    });

    tcpServer.listen((socket) {
      final builder = BytesBuilder(copy: false);
      socket.listen((chunk) {
        builder.add(chunk);
        final bytes = builder.toBytes();
        if (bytes.length >= 4) {
          final len = ByteData.sublistView(bytes, 0, 4).getUint32(0, Endian.big);
          if (bytes.length >= 4 + len) {
            final req = jsonDecode(utf8.decode(bytes.sublist(4, 4 + len))) as Map<String, dynamic>;
            if (req['type'] == 'PAIR_REQUEST' && req['pin'] == '654321') {
              final respBytes = utf8.encode(jsonEncode({
                'type': 'PAIR_RESPONSE',
                'accepted': true,
                'sessionId': sessionId,
                'sessionKeyBase64': keyB64,
                'activeProfile': 'forza_horizon',
                'targetHz': 60,
              }));
              final hdr = Uint8List(4);
              ByteData.sublistView(hdr).setUint32(0, respBytes.length, Endian.big);
              socket.add(hdr);
              socket.add(respBytes);
            }
          }
        }
      });
    });

    const currentState = NormalizedGamepadState(
      leftStickX: -0.5,
      rightTrigger: 1.0,
      buttons: XboxButtons.a,
    );

    final client = ControllerNetworkClient(
      stateProvider: () => currentState,
      activeProfileProvider: () => ControllerProfileId.forzaHorizon,
    );

    final res = await client.pairWithPin(
      hostIp: '127.0.0.1',
      controlPort: tcpServer.port,
      inputPort: udpServer.port,
      pin: '654321',
      deviceId: 'test-android',
      deviceName: 'Test Phone',
      targetHz: 60,
    );

    expect(res.ok, isTrue);
    expect(client.status, ConnectionStatus.connected);

    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(receivedPackets.any((p) => p.type == PacketType.inputSnapshot && p.rightTrigger == 255), isTrue);

    await client.disconnect();
    await gotDisconnect.future.timeout(const Duration(seconds: 2));
    expect(client.status, ConnectionStatus.disconnected);

    udpServer.close();
    await tcpServer.close();
  });
}
