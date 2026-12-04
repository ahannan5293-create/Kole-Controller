import 'package:flutter/foundation.dart';

import '../input/input_engine.dart';
import '../input/native_hardware_bridge.dart';
import '../network/controller_client.dart';
import '../profiles/controller_profile.dart';
import '../protocol/protocol_packet.dart';
import '../protocol/xbox_buttons.dart';
import '../storage/local_storage.dart';

class ControllerAppState extends ChangeNotifier {
  ControllerAppState({KeyValueStore? store})
      : storage = ControllerStorage(store ?? AndroidNativeStore()) {
    _network = ControllerNetworkClient(
      stateProvider: () => inputEngine.buildSnapshot(),
      activeProfileProvider: () => activeProfileId,
    );
    _network.onStatusChanged = notifyListeners;
    _network.onRemoteProfileChanged = (remoteId) {
      if (remoteId != activeProfileId) {
        selectProfile(remoteId, notifyHost: false);
      }
    };
  }

  final ControllerStorage storage;
  final InputStateManager inputEngine = InputStateManager();
  final NativeHardwareBridge hardware = NativeHardwareBridge();
  late final ControllerNetworkClient _network;

  ControllerNetworkClient get network => _network;

  ControllerProfileId activeProfileId = ControllerProfileId.forzaHorizon;
  final Map<ControllerProfileId, ControllerProfileConfig> _profiles = {};

  AppSettings settings = AppSettings();
  PairedHostRecord? pairedHost;
  String deviceId = '';
  bool initialized = false;
  bool editMode = false;
  String? selectedControlId;

  ControllerProfileConfig get activeProfile =>
      _profiles[activeProfileId] ?? ControllerProfileConfig.defaultFor(activeProfileId);

  Future<void> initialize() async {
    if (initialized) return;
    deviceId = await storage.getOrCreateDeviceId();
    settings = await storage.loadSettings();
    pairedHost = await storage.loadPairedHost();

    for (final id in ControllerProfileId.values) {
      _profiles[id] = await storage.loadProfile(id);
    }

    _syncInputEngineToActiveProfile();
    initialized = true;
    notifyListeners();
  }

  Future<void> selectProfile(ControllerProfileId id, {bool notifyHost = true}) async {
    inputEngine.neutralizeAll();
    activeProfileId = id;
    editMode = false;
    selectedControlId = null;
    _syncInputEngineToActiveProfile();
    if (notifyHost) {
      await _network.sendProfileChanged(id);
    }
    notifyListeners();
  }

  void setSteeringMode(SteeringMode mode) {
    final profile = activeProfile;
    profile.steeringMode = mode;
    _syncInputEngineToActiveProfile();
    storage.saveProfile(profile);
    notifyListeners();
  }

  void updateTiltConfig(TiltSteeringConfig next) {
    final profile = activeProfile;
    profile.tiltConfig = next;
    _syncInputEngineToActiveProfile();
    storage.saveProfile(profile);
    notifyListeners();
  }

  void calibrateTiltNeutral() {
    inputEngine.calibrateTiltNeutral();
    notifyListeners();
  }

  void setEditMode(bool enabled) {
    editMode = enabled;
    if (!enabled) {
      selectedControlId = null;
      storage.saveProfile(activeProfile);
    } else {
      inputEngine.neutralizeAll();
    }
    notifyListeners();
  }

  void selectControlForEdit(String? id) {
    selectedControlId = id;
    notifyListeners();
  }

  Future<void> saveActiveProfile() async {
    await storage.saveProfile(activeProfile);
    notifyListeners();
  }

  Future<void> restoreActiveProfileDefaults() async {
    final reset = await storage.resetProfile(activeProfileId);
    _profiles[activeProfileId] = reset;
    selectedControlId = null;
    _syncInputEngineToActiveProfile();
    notifyListeners();
  }

  void addControlToActiveProfile(ControlKind kind, {double x = 0.5, double y = 0.5}) {
    final created = ControllerProfileConfig.createTemplate(
      kind,
      x: x.clamp(0.06, 0.94),
      y: y.clamp(0.08, 0.92),
    );
    activeProfile.controls.add(created);
    selectedControlId = created.id;
    storage.saveProfile(activeProfile);
    notifyListeners();
  }

  void removeControlFromActiveProfile(String id) {
    activeProfile.controls.removeWhere((c) => c.id == id);
    if (selectedControlId == id) {
      selectedControlId = null;
    }
    storage.saveProfile(activeProfile);
    notifyListeners();
  }

  Future<void> clearActiveProfileControls() async {
    activeProfile.controls.clear();
    selectedControlId = null;
    await storage.saveProfile(activeProfile);
    notifyListeners();
  }

  void _syncInputEngineToActiveProfile() {
    final profile = activeProfile;
    inputEngine.steeringMode = profile.steeringMode;
    inputEngine.tiltEnabled = profile.tiltConfig.enabled;
    inputEngine.tiltMaxDegrees = profile.tiltConfig.maxTiltDegrees;
    inputEngine.tiltSensitivity = profile.tiltConfig.sensitivity;
    inputEngine.tiltDeadzone = profile.tiltConfig.deadzone;
    inputEngine.tiltSmoothing = profile.tiltConfig.smoothing;
    inputEngine.tiltInvert = profile.tiltConfig.invert;

    final revCtrl = profile.controls.where((c) => c.kind == ControlKind.reverseButton).firstOrNull;
    if (revCtrl != null) {
      inputEngine.reverseToggleMode = revCtrl.toggleMode;
      inputEngine.reverseButtonMask = revCtrl.buttonMask == XboxButtons.none ? XboxButtons.x : revCtrl.buttonMask;
    }

    if (profile.isDrivingProfile &&
        profile.steeringMode == SteeringMode.tilt &&
        profile.tiltConfig.enabled) {
      hardware.startTiltListening((angleRad) {
        inputEngine.updateTiltAngleRad(angleRad);
      });
    } else {
      hardware.stopTiltListening();
    }
  }

  Future<({bool ok, String message})> pairAndSave({
    required String hostIp,
    required int controlPort,
    required int inputPort,
    required String pin,
  }) async {
    final res = await _network.pairWithPin(
      hostIp: hostIp,
      controlPort: controlPort,
      inputPort: inputPort,
      pin: pin,
      deviceId: deviceId,
      deviceName: settings.deviceName,
      targetHz: settings.targetUpdateHz,
    );
    if (res.ok && res.record != null) {
      pairedHost = res.record;
      settings.lastManualIp = hostIp;
      settings.lastControlPort = controlPort;
      settings.lastInputPort = inputPort;
      await storage.savePairedHost(res.record!);
      await storage.saveSettings(settings);
      notifyListeners();
    }
    return (ok: res.ok, message: res.message);
  }

  Future<({bool ok, String message})> reconnectSaved() async {
    final record = pairedHost;
    if (record == null) {
      return (ok: false, message: 'No paired Windows host saved yet.');
    }
    return _network.connectPaired(record, targetHz: settings.targetUpdateHz);
  }

  Future<void> disconnect() async {
    inputEngine.neutralizeAll();
    await _network.disconnect();
    notifyListeners();
  }

  Future<void> forgetPairedHost() async {
    await disconnect();
    pairedHost = null;
    await storage.clearPairedHost();
    notifyListeners();
  }

  Future<void> updateSettings(AppSettings next) async {
    settings = next;
    await storage.saveSettings(next);
    notifyListeners();
  }

  NormalizedGamepadState get currentSnapshot => inputEngine.buildSnapshot();

  @override
  void dispose() {
    hardware.stopTiltListening();
    inputEngine.dispose();
    super.dispose();
  }
}
