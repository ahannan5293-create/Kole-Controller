import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';

import 'package:wireless_controller/input/input_engine.dart';
import 'package:wireless_controller/input/input_math.dart';
import 'package:wireless_controller/protocol/hmac_sha256.dart';
import 'package:wireless_controller/protocol/protocol_packet.dart';
import 'package:wireless_controller/protocol/xbox_buttons.dart';
import 'package:wireless_controller/storage/local_storage.dart';

void main() {
  group('Analog trigger bars (Throttle & Brake)', () {
    test('Maps vertical finger position accurately from 0% bottom to 100% top', () {
      const height = 200.0;
      expect(InputMath.mapTriggerBar(localOffset: 200, extent: height, vertical: true), closeTo(0.0, 1e-6));
      expect(InputMath.mapTriggerBar(localOffset: 150, extent: height, vertical: true), closeTo(0.25, 1e-6));
      expect(InputMath.mapTriggerBar(localOffset: 100, extent: height, vertical: true), closeTo(0.50, 1e-6));
      expect(InputMath.mapTriggerBar(localOffset: 50, extent: height, vertical: true), closeTo(0.75, 1e-6));
      expect(InputMath.mapTriggerBar(localOffset: 0, extent: height, vertical: true), closeTo(1.0, 1e-6));
    });

    test('Clamps pointer offsets outside bar bounds', () {
      expect(InputMath.mapTriggerBar(localOffset: -40, extent: 200, vertical: true), 1.0);
      expect(InputMath.mapTriggerBar(localOffset: 250, extent: 200, vertical: true), 0.0);
    });

    test('Scales normalized triggers to exact XInput 0..255', () {
      const s = NormalizedGamepadState(leftTrigger: 0.5, rightTrigger: 1.0);
      expect(s.wireLeftTrigger, 128);
      expect(s.wireRightTrigger, 255);
      expect(NormalizedGamepadState.scaleTrigger(0.25), 64);
      expect(NormalizedGamepadState.scaleTrigger(0.75), 191);
    });
  });

  group('Steering modes (Slider, Joystick, Tilt)', () {
    test('Mode A centered steering slider maps left=-1, center=0, right=+1', () {
      expect(InputMath.mapCenteredSlider(localOffset: 0, extent: 200, deadzone: 0.0), closeTo(-1.0, 1e-6));
      expect(InputMath.mapCenteredSlider(localOffset: 100, extent: 200, deadzone: 0.04), 0.0);
      expect(InputMath.mapCenteredSlider(localOffset: 200, extent: 200, deadzone: 0.0), closeTo(1.0, 1e-6));
    });

    test('Mode B joystick supports 360-degree clamping and horizontal-dominant racing', () {
      final standard = InputMath.mapJoystick(dx: 50, dy: -50, maxRadius: 50, deadzone: 0.0, exponent: 1.0, horizontalDominant: false);
      expect(standard.x, closeTo(math.sqrt1_2, 0.01));
      expect(standard.y, closeTo(math.sqrt1_2, 0.01));

      final curved = InputMath.mapJoystick(dx: 50, dy: -50, maxRadius: 50, deadzone: 0.0, exponent: 1.15, horizontalDominant: false);
      expect(curved.x, closeTo(math.pow(math.sqrt1_2, 1.15).toDouble(), 0.01));

      final racing = InputMath.mapJoystick(dx: 50, dy: -50, maxRadius: 50, deadzone: 0.0, horizontalDominant: true);
      expect(racing.x.abs(), greaterThan(racing.y.abs()));
    });

    test('Mode C tilt steering supports neutral calibration, continuous angle, and invert', () {
      final eng = InputStateManager()
        ..steeringMode = SteeringMode.tilt
        ..tiltEnabled = true
        ..tiltMaxDegrees = 35.0
        ..tiltDeadzone = 0.05
        ..tiltSmoothing = 0.0;

      // Neutral at 10 degrees
      eng.updateTiltAngleRad(10.0 * math.pi / 180.0);
      eng.calibrateTiltNeutral();
      expect(eng.buildSnapshot().leftStickX, closeTo(0.0, 1e-6));

      // Tilt +35 degrees relative to neutral (+45 deg absolute) -> +1.0
      eng.updateTiltAngleRad(45.0 * math.pi / 180.0);
      expect(eng.buildSnapshot().leftStickX, closeTo(1.0, 1e-5));

      // Invert flips sign
      eng.tiltInvert = true;
      eng.updateTiltAngleRad(45.0 * math.pi / 180.0);
      expect(eng.buildSnapshot().leftStickX, closeTo(-1.0, 1e-5));

      eng.dispose();
    });
  });

  group('InputStateManager simultaneous controls, shifts, reverse & neutralization', () {
    test('Supports simultaneous throttle, brake, steering, camera, and gear shift', () async {
      final eng = InputStateManager();
      eng.steeringMode = SteeringMode.slider;
      eng.setThrottle(0.8);
      eng.setBrake(0.3);
      eng.setSteeringSlider(-0.5);
      eng.setCameraX(0.4);
      eng.triggerOneShotButton(XboxButtons.b, pulseDuration: const Duration(milliseconds: 40));

      final snap = eng.buildSnapshot();
      expect(snap.rightTrigger, closeTo(0.8, 1e-6));
      expect(snap.leftTrigger, closeTo(0.3, 1e-6));
      expect(snap.leftStickX, closeTo(-0.5, 1e-6));
      expect(snap.rightStickX, closeTo(0.4, 1e-6));
      expect(snap.buttons & XboxButtons.b, XboxButtons.b);

      // One-shot pulse automatically clears after pulseDuration
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(eng.buildSnapshot().buttons & XboxButtons.b, 0);
      eng.dispose();
    });

    test('Dedicated reverse supports hold and toggle separately from brake', () {
      final eng = InputStateManager();
      eng.reverseButtonMask = XboxButtons.x;
      eng.reverseToggleMode = false;

      eng.triggerReverseDown();
      expect(eng.buildSnapshot().buttons & XboxButtons.x, XboxButtons.x);
      expect(eng.buildSnapshot().leftTrigger, 0.0);
      eng.triggerReverseUp();
      expect(eng.buildSnapshot().buttons & XboxButtons.x, 0);

      eng.reverseToggleMode = true;
      eng.triggerReverseDown();
      expect(eng.buildSnapshot().buttons & XboxButtons.x, XboxButtons.x);
      eng.triggerReverseDown();
      expect(eng.buildSnapshot().buttons & XboxButtons.x, 0);
      eng.dispose();
    });

    test('neutralizeAll resets every axis, trigger, and button', () {
      final eng = InputStateManager();
      eng.setThrottle(1.0);
      eng.setBrake(1.0);
      eng.setSteeringSlider(0.9);
      eng.setCamera(0.5, -0.5);
      eng.setPointerButtonDown(1, XboxButtons.a);
      eng.neutralizeAll();

      final s = eng.buildSnapshot();
      expect(s.rightTrigger, 0.0);
      expect(s.leftTrigger, 0.0);
      expect(s.leftStickX, 0.0);
      expect(s.rightStickX, 0.0);
      expect(s.rightStickY, 0.0);
      expect(s.buttons, 0);
      eng.dispose();
    });
  });

  group('Protocol codec & HMAC-SHA256', () {
    test('Encodes 48-byte packet, verifies HMAC, rejects tampering', () {
      final key = Uint8List.fromList(base64Decode('AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA='));
      const state = NormalizedGamepadState(
        leftStickX: -0.5,
        rightStickX: 0.25,
        rightTrigger: 1.0,
        buttons: XboxButtons.a,
      );

      final packet = ProtocolPacketCodec.encodePacket(
        type: PacketType.inputSnapshot,
        sessionId: 1001,
        sequence: 42,
        timestampUs: 12345678,
        state: state,
        profileId: ControllerProfileId.forzaHorizon,
        sessionKey: key,
      );

      expect(packet.length, 48);
      final decoded = ProtocolPacketCodec.tryDecodeAndVerify(packet, key);
      expect(decoded, isNotNull);
      expect(decoded!.rightTrigger, 255);
      expect(decoded.leftStickX, -16384);
      expect(decoded.buttons, XboxButtons.a);

      // Tamper with payload
      packet[29] = 0;
      expect(ProtocolPacketCodec.tryDecodeAndVerify(packet, key), isNull);
    });

    test('HMAC-SHA256 matches RFC 4231 test vector #1', () {
      final key = Uint8List.fromList(List<int>.filled(20, 0x0b));
      final data = Uint8List.fromList(utf8.encode('Hi There'));
      final digest = HmacSha256.compute(key, data);
      final hex = digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      expect(hex, 'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7');
    });
  });

  group('Layout persistence', () {
    test('Saves and restores independent layouts per profile', () async {
      final storage = ControllerStorage(MemoryKeyValueStore());

      final forza = await storage.loadProfile(ControllerProfileId.forzaHorizon);
      forza.steeringMode = SteeringMode.tilt;
      forza.controls.first.opacity = 0.55;
      await storage.saveProfile(forza);

      final gta = await storage.loadProfile(ControllerProfileId.gtaV);
      expect(gta.steeringMode, SteeringMode.slider);

      final reloadedForza = await storage.loadProfile(ControllerProfileId.forzaHorizon);
      expect(reloadedForza.steeringMode, SteeringMode.tilt);
      expect(reloadedForza.controls.first.opacity, closeTo(0.55, 1e-6));
    });
  });

  group('Shared protocol test vectors', () {
    test('Encodes every vector in ../shared-protocol/test_vectors.json cleanly', () {
      final file = File('../shared-protocol/test_vectors.json');
      expect(file.existsSync(), isTrue);
      final root = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final vectors = root['vectors'] as List<dynamic>;
      expect(vectors.length, greaterThanOrEqualTo(3));

      for (final raw in vectors) {
        final v = raw as Map<String, dynamic>;
        final key = Uint8List.fromList(base64Decode(v['sessionKeyBase64'] as String));
        final type = PacketType.values.firstWhere((e) => e.code == (v['packetType'] as int));
        final lx = (v['leftStickX'] as int) >= 0 ? (v['leftStickX'] as int) / 32767.0 : (v['leftStickX'] as int) / 32768.0;
        final ly = (v['leftStickY'] as int) >= 0 ? (v['leftStickY'] as int) / 32767.0 : (v['leftStickY'] as int) / 32768.0;
        final rx = (v['rightStickX'] as int) >= 0 ? (v['rightStickX'] as int) / 32767.0 : (v['rightStickX'] as int) / 32768.0;
        final ry = (v['rightStickY'] as int) >= 0 ? (v['rightStickY'] as int) / 32767.0 : (v['rightStickY'] as int) / 32768.0;
        final state = NormalizedGamepadState(
          leftStickX: lx,
          leftStickY: ly,
          rightStickX: rx,
          rightStickY: ry,
          leftTrigger: (v['leftTrigger'] as int) / 255.0,
          rightTrigger: (v['rightTrigger'] as int) / 255.0,
          buttons: v['buttons'] as int,
        );
        final pkt = ProtocolPacketCodec.encodePacket(
          type: type,
          sessionId: v['sessionId'] as int,
          sequence: v['sequence'] as int,
          timestampUs: v['timestampUs'] as int,
          state: state,
          profileId: ControllerProfileId.values.firstWhere((p) => p.wireCode == (v['profileIdCode'] as int)),
          sessionKey: key,
        );
        final decoded = ProtocolPacketCodec.tryDecodeAndVerify(pkt, key);
        expect(decoded, isNotNull);
        expect(decoded!.leftStickX, v['leftStickX']);
        expect(decoded.rightTrigger, v['rightTrigger']);
        expect(decoded.buttons, v['buttons']);
      }
    });
  });
}
