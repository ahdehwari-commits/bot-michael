import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// User-editable, persistent defaults for the provider priority lists.
///
/// Each provider owns its timeout values. Plugin registration never overwrites
/// an existing profile, so user edits survive plugin updates and app restarts.
enum MichaelProviderCapability { chat, speechToText, textToSpeech }

class MichaelProviderProfile {
  const MichaelProviderProfile({
    required this.id,
    required this.displayName,
    required this.capability,
    required this.priority,
    required this.enabled,
    required this.responseTimeoutMs,
    this.availabilityTimeoutMs,
    this.listenDurationMs,
    this.pauseDurationMs,
    this.startupTimeoutMs,
    this.ownerPluginId = 'michael.core',
  });

  final String id;
  final String displayName;
  final MichaelProviderCapability capability;
  final int priority;
  final bool enabled;
  final int responseTimeoutMs;
  final int? availabilityTimeoutMs;
  final int? listenDurationMs;
  final int? pauseDurationMs;
  final int? startupTimeoutMs;
  final String ownerPluginId;

  MichaelProviderProfile copyWith({
    String? displayName,
    int? priority,
    bool? enabled,
    int? responseTimeoutMs,
    int? availabilityTimeoutMs,
    int? listenDurationMs,
    int? pauseDurationMs,
    int? startupTimeoutMs,
  }) => MichaelProviderProfile(
        id: id,
        displayName: displayName ?? this.displayName,
        capability: capability,
        priority: priority ?? this.priority,
        enabled: enabled ?? this.enabled,
        responseTimeoutMs: responseTimeoutMs ?? this.responseTimeoutMs,
        availabilityTimeoutMs: availabilityTimeoutMs ?? this.availabilityTimeoutMs,
        listenDurationMs: listenDurationMs ?? this.listenDurationMs,
        pauseDurationMs: pauseDurationMs ?? this.pauseDurationMs,
        startupTimeoutMs: startupTimeoutMs ?? this.startupTimeoutMs,
        ownerPluginId: ownerPluginId,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'displayName': displayName,
        'capability': capability.name,
        'priority': priority,
        'enabled': enabled,
        'responseTimeoutMs': responseTimeoutMs,
        'availabilityTimeoutMs': availabilityTimeoutMs,
        'listenDurationMs': listenDurationMs,
        'pauseDurationMs': pauseDurationMs,
        'startupTimeoutMs': startupTimeoutMs,
        'ownerPluginId': ownerPluginId,
      };

  factory MichaelProviderProfile.fromJson(Map<String, dynamic> json) {
    final capabilityName = json['capability'] as String?;
    final capability = MichaelProviderCapability.values.firstWhere(
      (value) => value.name == capabilityName,
      orElse: () => MichaelProviderCapability.chat,
    );
    return MichaelProviderProfile(
      id: json['id'] as String,
      displayName: json['displayName'] as String,
      capability: capability,
      priority: (json['priority'] as num).toInt(),
      enabled: json['enabled'] as bool? ?? true,
      responseTimeoutMs: (json['responseTimeoutMs'] as num).toInt(),
      availabilityTimeoutMs: (json['availabilityTimeoutMs'] as num?)?.toInt(),
      listenDurationMs: (json['listenDurationMs'] as num?)?.toInt(),
      pauseDurationMs: (json['pauseDurationMs'] as num?)?.toInt(),
      startupTimeoutMs: (json['startupTimeoutMs'] as num?)?.toInt(),
      ownerPluginId: json['ownerPluginId'] as String? ?? 'unknown',
    );
  }
}

class MichaelProviderPreferences {
  MichaelProviderPreferences({SharedPreferences? preferences})
      : _providedPreferences = preferences;

  static const String storageKey = 'michael.provider_preferences.v1';
  final SharedPreferences? _providedPreferences;
  SharedPreferences? _preferences;
  final Map<String, MichaelProviderProfile> _profiles = {};

  /// Defaults copied from the existing Universal runtime. They are editable;
  /// these are not newly invented timeout recommendations.
  static const List<MichaelProviderProfile> historicalDefaults = [
    MichaelProviderProfile(
      id: 'michael.chat.legacy_api',
      displayName: 'Legacy Chat API',
      capability: MichaelProviderCapability.chat,
      priority: 1,
      enabled: false,
      responseTimeoutMs: 35000,
    ),
    MichaelProviderProfile(
      id: 'michael.stt.android_recognizer',
      displayName: 'Android Speech Recognizer',
      capability: MichaelProviderCapability.speechToText,
      priority: 1,
      enabled: true,
      responseTimeoutMs: 50000,
      listenDurationMs: 50000,
      pauseDurationMs: 3000,
    ),
    MichaelProviderProfile(
      id: 'michael.stt.cloud_transcription',
      displayName: 'Legacy Cloud Transcription API',
      capability: MichaelProviderCapability.speechToText,
      priority: 2,
      enabled: true,
      responseTimeoutMs: 45000,
    ),
    MichaelProviderProfile(
      id: 'michael.tts.ganji',
      displayName: 'Ganji Offline TTS',
      capability: MichaelProviderCapability.textToSpeech,
      priority: 1,
      enabled: true,
      responseTimeoutMs: 90000,
      availabilityTimeoutMs: 250,
    ),
    MichaelProviderProfile(
      id: 'michael.tts.amir',
      displayName: 'Amir Offline TTS',
      capability: MichaelProviderCapability.textToSpeech,
      priority: 2,
      enabled: true,
      responseTimeoutMs: 90000,
      availabilityTimeoutMs: 250,
    ),
    MichaelProviderProfile(
      id: 'michael.tts.gyro',
      displayName: 'Gyro Offline TTS',
      capability: MichaelProviderCapability.textToSpeech,
      priority: 3,
      enabled: true,
      responseTimeoutMs: 90000,
      availabilityTimeoutMs: 250,
    ),
    MichaelProviderProfile(
      id: 'michael.tts.google_device',
      displayName: 'Google On-device TTS',
      capability: MichaelProviderCapability.textToSpeech,
      priority: 4,
      enabled: true,
      responseTimeoutMs: 65000,
      startupTimeoutMs: 4000,
    ),
    MichaelProviderProfile(
      id: 'michael.tts.legacy_cloud',
      displayName: 'Legacy Cloud TTS',
      capability: MichaelProviderCapability.textToSpeech,
      priority: 5,
      enabled: false,
      responseTimeoutMs: 25000,
    ),
  ];

  List<MichaelProviderProfile> get profiles =>
      List<MichaelProviderProfile>.unmodifiable(_profiles.values);

  List<MichaelProviderProfile> forCapability(MichaelProviderCapability capability) =>
      _profiles.values.where((p) => p.capability == capability).toList()
        ..sort((a, b) => a.priority.compareTo(b.priority));

  Future<void> initialize() async {
    _preferences = _providedPreferences ?? await SharedPreferences.getInstance();
    final encoded = _preferences!.getString(storageKey);
    if (encoded != null && encoded.isNotEmpty) {
      try {
        final decoded = jsonDecode(encoded);
        if (decoded is List) {
          for (final item in decoded.whereType<Map>()) {
            final profile = MichaelProviderProfile.fromJson(
              Map<String, dynamic>.from(item),
            );
            _profiles[profile.id] = profile;
          }
        }
      } catch (_) {
        // A malformed preference must not prevent Michael from starting.
        _profiles.clear();
      }
    }

    // Seed only missing entries. Never overwrite an existing user choice.
    for (final profile in historicalDefaults) {
      _profiles.putIfAbsent(profile.id, () => profile);
    }
    await _save();
  }

  /// A plugin may propose a provider. Existing IDs are never overwritten.
  /// A new provider receives the next free priority within its capability.
  Future<bool> registerFromPlugin(MichaelProviderProfile proposed) async {
    if (proposed.ownerPluginId == 'michael.core' ||
        proposed.id.trim().isEmpty ||
        proposed.id.length > 128 ||
        proposed.priority < 1 ||
        proposed.responseTimeoutMs < 1) {
      throw ArgumentError('Invalid plugin provider declaration.');
    }
    if (_profiles.containsKey(proposed.id)) return false;
    final nextPriority = _profiles.values
            .where((p) => p.capability == proposed.capability)
            .fold<int>(0, (max, p) => p.priority > max ? p.priority : max) +
        1;
    _profiles[proposed.id] = proposed.copyWith(priority: nextPriority);
    await _save();
    return true;
  }

  Future<void> update(MichaelProviderProfile profile) async {
    final current = _profiles[profile.id];
    if (current == null) throw StateError('Provider is not registered: ${profile.id}');
    if (current.ownerPluginId != profile.ownerPluginId) {
      throw StateError('A plugin cannot modify another provider profile.');
    }
    if (profile.priority < 1 || profile.responseTimeoutMs < 1) {
      throw ArgumentError('Priority and timeout must be positive.');
    }
    _profiles[profile.id] = profile;
    await _save();
  }

  /// Move a row within its capability list and persist contiguous priorities.
  /// This is a user action, not a plugin registration operation.
  Future<void> moveProvider(String id, int offset) async {
    final current = _profiles[id];
    if (current == null || (offset != -1 && offset != 1)) return;
    final ordered = forCapability(current.capability);
    final from = ordered.indexWhere((p) => p.id == id);
    final to = from + offset;
    if (from < 0 || to < 0 || to >= ordered.length) return;
    final moved = ordered.removeAt(from);
    ordered.insert(to, moved);
    for (var i = 0; i < ordered.length; i++) {
      final profile = ordered[i];
      _profiles[profile.id] = profile.copyWith(priority: i + 1);
    }
    await _save();
  }

  Future<void> unregisterPlugin(String pluginId) async {
    _profiles.removeWhere((_, profile) => profile.ownerPluginId == pluginId);
    await _save();
  }

  Future<void> _save() async {
    final prefs = _preferences;
    if (prefs == null) return;
    final data = _profiles.values.map((profile) => profile.toJson()).toList();
    await prefs.setString(storageKey, jsonEncode(data));
  }
}
