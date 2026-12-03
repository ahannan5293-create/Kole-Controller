import 'dart:typed_data';
import 'hmac_sha256.dart';
import 'xbox_buttons.dart';

enum PacketType {
  inputSnapshot(1),
  heartbeat(2),
  ping(3),
  pong(4),
  disconnect(5);

  const PacketType(this.code);
  final int code;
}

class NormalizedGamepadState {
  const NormalizedGamepadState({
    this.leftStickX = 0.0,
    this.leftStickY = 0.0,
    this.rightStickX = 0.0,
    this.rightStickY = 0.0,
    this.leftTrigger = 0.0,
    this.rightTrigger = 0.0,
    this.buttons = XboxButtons.none,
  });

  static const NormalizedGamepadState neutral = NormalizedGamepadState();

  final double leftStickX;
  final double leftStickY;
  final double rightStickX;
  final double rightStickY;
  final double leftTrigger;
  final double rightTrigger;
  final int buttons;

  static int scaleAxis(double value) {
    if (value.isNaN || value.isInfinite) return 0;
    final clamped = value.clamp(-1.0, 1.0);
    if (clamped >= 0.0) {
      return (clamped * 32767.0).round().clamp(0, 32767);
    }
    return (clamped * 32768.0).round().clamp(-32768, 0);
  }

  static int scaleTrigger(double value) {
    if (value.isNaN || value.isInfinite) return 0;
    final clamped = value.clamp(0.0, 1.0);
    return (clamped * 255.0).round().clamp(0, 255);
  }

  int get wireLeftStickX => scaleAxis(leftStickX);
  int get wireLeftStickY => scaleAxis(leftStickY);
  int get wireRightStickX => scaleAxis(rightStickX);
  int get wireRightStickY => scaleAxis(rightStickY);
  int get wireLeftTrigger => scaleTrigger(leftTrigger);
  int get wireRightTrigger => scaleTrigger(rightTrigger);
}

class ProtocolPacketCodec {
  static const int magic = 0x4357;
  static const int protocolVersion = 1;
  static const int packetSize = 48;
  static const int signedPayloadLength = 36;
  static const int hmacTagLength = 12;

  static Uint8List encodePacket({
    required PacketType type,
    required int sessionId,
    required int sequence,
    required int timestampUs,
    required NormalizedGamepadState state,
    required ControllerProfileId profileId,
    required Uint8List sessionKey,
  }) {
    if (sessionKey.length < 16) {
      throw ArgumentError('Session key must be at least 16 bytes.');
    }

    final buffer = Uint8List(packetSize);
    final bd = ByteData.sublistView(buffer);

    bd.setUint16(0, magic, Endian.little);
    buffer[2] = protocolVersion;
    buffer[3] = type.code;
    bd.setUint32(4, sessionId & 0xFFFFFFFF, Endian.little);
    bd.setUint32(8, sequence & 0xFFFFFFFF, Endian.little);
    bd.setUint64(12, timestampUs, Endian.little);
    bd.setInt16(20, state.wireLeftStickX, Endian.little);
    bd.setInt16(22, state.wireLeftStickY, Endian.little);
    bd.setInt16(24, state.wireRightStickX, Endian.little);
    bd.setInt16(26, state.wireRightStickY, Endian.little);
    buffer[28] = state.wireLeftTrigger;
    buffer[29] = state.wireRightTrigger;
    bd.setUint16(30, state.buttons & 0xFFFF, Endian.little);
    buffer[32] = profileId.wireCode;
    // bytes 33..35 remain 0

    final mac = HmacSha256.compute(sessionKey, Uint8List.sublistView(buffer, 0, signedPayloadLength));
    buffer.setRange(signedPayloadLength, packetSize, mac.sublist(0, hmacTagLength));
    return buffer;
  }

  static ({
    PacketType type,
    int sessionId,
    int sequence,
    int timestampUs,
    int leftStickX,
    int leftStickY,
    int rightStickX,
    int rightStickY,
    int leftTrigger,
    int rightTrigger,
    int buttons,
    int profileCode,
  })? tryDecodeAndVerify(Uint8List packet, Uint8List sessionKey) {
    if (packet.length != packetSize || sessionKey.length < 16) return null;
    final bd = ByteData.sublistView(packet);
    if (bd.getUint16(0, Endian.little) != magic) return null;
    if (packet[2] != protocolVersion) return null;

    final typeCode = packet[3];
    PacketType? type;
    for (final candidate in PacketType.values) {
      if (candidate.code == typeCode) {
        type = candidate;
        break;
      }
    }
    if (type == null) return null;

    final expectedMac = HmacSha256.compute(
      sessionKey,
      Uint8List.sublistView(packet, 0, signedPayloadLength),
    );
    var diff = 0;
    for (var i = 0; i < hmacTagLength; i++) {
      diff |= expectedMac[i] ^ packet[signedPayloadLength + i];
    }
    if (diff != 0) return null;

    return (
      type: type,
      sessionId: bd.getUint32(4, Endian.little),
      sequence: bd.getUint32(8, Endian.little),
      timestampUs: bd.getUint64(12, Endian.little),
      leftStickX: bd.getInt16(20, Endian.little),
      leftStickY: bd.getInt16(22, Endian.little),
      rightStickX: bd.getInt16(24, Endian.little),
      rightStickY: bd.getInt16(26, Endian.little),
      leftTrigger: packet[28],
      rightTrigger: packet[29],
      buttons: bd.getUint16(30, Endian.little),
      profileCode: packet[32],
    );
  }
}
