import 'dart:convert';
import 'package:flutter/services.dart';
import '../profiles/controller_profile.dart';
import '../protocol/xbox_buttons.dart';

abstract class KeyValueStore {
  Future<String?> readString(String key);
  Future<void> writeString(String key, String value);
  Future<void> remove(String key);
}

/// Platform channel storage backed by Android SharedPreferences (zero external plugins).
class AndroidNativeStore implements KeyValueStore {
  static const MethodChannel _channel = MethodChannel('com.customcontroller/storage');

  @override
  Future<String?> readString(String key) async {
    try {
      return await _channel.invokeMethod<String>('read', {'key': key});
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> writeString(String key, String value) async {
    try {
      await _channel.invokeMethod<void>('write', {'key': key, 'value': value});
    } on MissingPluginException {
      // No-op in headless unit tests
    }
  }

  @override
  Future<void> remove(String key) async {
    try {
      await _channel.invokeMethod<void>('remove', {'key': key});
    } on MissingPluginException {
      // No-op
    }
  }
}

class MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _data = <String, String>{};

  @override
  Future<String?> readString(String key) async => _data[key];

  @override
  Future<void> writeString(String key, String value) async => _data[key] = value;

  @override
  Future<void> remove(String key) async => _data.remove(key);
}

class PairedHostRecord {
  PairedHostRecord({
    required this.deviceId,
    required this.hostIp,
    required this.hostName,
    required this.controlPort,
    required this.inputPort,
    required this.sessionKeyBase64,
  });

  final String deviceId;
  final String hostIp;
  final String hostName;
  final int controlPort;
  final int inputPort;
  final String sessionKeyBase64;

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'hostIp': hostIp,
        'hostName': hostName,
        'controlPort': controlPort,
        'inputPort': inputPort,
        'sessionKeyBase64': sessionKeyBase64,
      };

  factory PairedHostRecord.fromJson(Map<String, dynamic> json) => PairedHostRecord(
        deviceId: json['deviceId'] as String? ?? '',
        hostIp: json['hostIp'] as String? ?? '',
        hostName: json['hostName'] as String? ?? 'Windows PC',
        controlPort: (json['controlPort'] as num?)?.toInt() ?? 45121,
        inputPort: (json['inputPort'] as num?)?.toInt() ?? 45122,
        sessionKeyBase64: json['sessionKeyBase64'] as String? ?? '',
      );
}

class AppSettings {
  AppSettings({
    this.targetUpdateHz = 100,
    this.discoveryPort = 45120,
    this.lastManualIp = '',
    this.lastControlPort = 45121,
    this.lastInputPort = 45122,
    this.deviceName = 'Android Controller',
  });

  int targetUpdateHz;
  int discoveryPort;
  String lastManualIp;
  int lastControlPort;
  int lastInputPort;
  String deviceName;

  Map<String, dynamic> toJson() => {
        'targetUpdateHz': targetUpdateHz,
        'discoveryPort': discoveryPort,
        'lastManualIp': lastManualIp,
        'lastControlPort': lastControlPort,
        'lastInputPort': lastInputPort,
        'deviceName': deviceName,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        targetUpdateHz: (json['targetUpdateHz'] as num?)?.toInt() ?? 100,
        discoveryPort: (json['discoveryPort'] as num?)?.toInt() ?? 45120,
        lastManualIp: json['lastManualIp'] as String? ?? '',
        lastControlPort: (json['lastControlPort'] as num?)?.toInt() ?? 45121,
        lastInputPort: (json['lastInputPort'] as num?)?.toInt() ?? 45122,
        deviceName: json['deviceName'] as String? ?? 'Android Controller',
      );
}

/// Manages local persistence of independent profile layouts, pairing credentials, and settings.
class ControllerStorage {
  ControllerStorage(this._store);

  final KeyValueStore _store;

  static String _profileKey(ControllerProfileId id) => 'profile_v1_${id.wireSlug}';
  static const String _pairedHostKey = 'paired_host_v1';
  static const String _settingsKey = 'app_settings_v1';
  static const String _deviceIdKey = 'local_device_id_v1';

  Future<ControllerProfileConfig> loadProfile(ControllerProfileId id) async {
    final raw = await _store.readString(_profileKey(id));
    if (raw == null || raw.isEmpty) {
      return ControllerProfileConfig.defaultFor(id);
    }
    try {
      return ControllerProfileConfig.fromJsonString(raw, id);
    } catch (_) {
      return ControllerProfileConfig.defaultFor(id);
    }
  }

  Future<void> saveProfile(ControllerProfileConfig profile) async {
    await _store.writeString(_profileKey(profile.profileId), profile.toJsonString());
  }

  Future<ControllerProfileConfig> resetProfile(ControllerProfileId id) async {
    await _store.remove(_profileKey(id));
    return ControllerProfileConfig.defaultFor(id);
  }

  Future<PairedHostRecord?> loadPairedHost() async {
    final raw = await _store.readString(_pairedHostKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return PairedHostRecord.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> savePairedHost(PairedHostRecord record) async {
    await _store.writeString(_pairedHostKey, jsonEncode(record.toJson()));
  }

  Future<void> clearPairedHost() async {
    await _store.remove(_pairedHostKey);
  }

  Future<AppSettings> loadSettings() async {
    final raw = await _store.readString(_settingsKey);
    if (raw == null || raw.isEmpty) return AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return AppSettings();
    }
  }

  Future<void> saveSettings(AppSettings settings) async {
    await _store.writeString(_settingsKey, jsonEncode(settings.toJson()));
  }

  Future<String> getOrCreateDeviceId() async {
    final existing = await _store.readString(_deviceIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final created = 'and-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    await _store.writeString(_deviceIdKey, created);
    return created;
  }
}
