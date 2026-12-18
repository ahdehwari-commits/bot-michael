import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Runtime identity is presentation/persona data only. It never grants
/// permissions, changes offline policy, or overrides host safety rules.
class MichaelIdentityProfile {
  const MichaelIdentityProfile({
    required this.id,
    required this.name,
    required this.role,
    required this.wakePhrase,
    required this.greeting,
    required this.language,
    required this.tone,
    required this.humor,
    required this.answerStyle,
    required this.behavior,
    this.preferredVoiceEngine = 'user_selected',
    this.schemaVersion = currentSchemaVersion,
  });

  static const int currentSchemaVersion = 1;
  static const String defaultId = 'michael.default';

  final int schemaVersion;
  final String id;
  final String name;
  final String role;
  final String wakePhrase;
  final String greeting;
  final String language;
  final String tone;
  final String humor;
  final String answerStyle;
  final String behavior;
  final String preferredVoiceEngine;

  static MichaelIdentityProfile defaults() => const MichaelIdentityProfile(
        id: defaultId,
        name: 'مایکل',
        role: 'دستیار هوشمند و همراه',
        wakePhrase: 'مایکل',
        greeting: 'جانم؛ آماده‌ام!',
        language: 'fa',
        tone: 'friendly',
        humor: 'moderate',
        answerStyle: 'concise',
        behavior: 'helpful_and_respectful',
      );

  factory MichaelIdentityProfile.fromJson(Map<String, dynamic> json) {
    String field(String key, {String? fallback, int max = 120}) {
      final raw = json[key] ?? fallback;
      if (raw is! String || raw.trim().isEmpty || raw.length > max) {
        throw FormatException('فیلد هویت نامعتبر است: $key');
      }
      return raw.trim();
    }

    final version = json['schemaVersion'] ?? currentSchemaVersion;
    if (version is! int || version != currentSchemaVersion) {
      throw const FormatException('نسخهٔ پروفایل هویت پشتیبانی نمی‌شود.');
    }
    final id = field('id', max: 96);
    if (!RegExp(r'^[a-zA-Z0-9._-]{3,96}$').hasMatch(id)) {
      throw const FormatException('شناسهٔ پروفایل هویت معتبر نیست.');
    }
    final language = field('language', fallback: 'fa', max: 16);
    if (!RegExp(r'^[a-zA-Z0-9-]{2,16}$').hasMatch(language)) {
      throw const FormatException('کد زبان پروفایل معتبر نیست.');
    }
    final voice = field('preferredVoiceEngine',
        fallback: 'user_selected', max: 40);
    if (!RegExp(r'^[a-zA-Z0-9._-]{2,40}$').hasMatch(voice)) {
      throw const FormatException('شناسهٔ موتور صدا معتبر نیست.');
    }
    return MichaelIdentityProfile(
      schemaVersion: version,
      id: id,
      name: field('name', max: 48),
      role: field('role', max: 120),
      wakePhrase: field('wakePhrase', max: 40),
      greeting: field('greeting', max: 180),
      language: language,
      tone: field('tone', fallback: 'friendly', max: 40),
      humor: field('humor', fallback: 'moderate', max: 40),
      answerStyle: field('answerStyle', fallback: 'concise', max: 40),
      behavior: field('behavior', fallback: 'helpful_and_respectful', max: 80),
      preferredVoiceEngine: voice,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'schemaVersion': schemaVersion,
        'id': id,
        'name': name,
        'role': role,
        'wakePhrase': wakePhrase,
        'greeting': greeting,
        'language': language,
        'tone': tone,
        'humor': humor,
        'answerStyle': answerStyle,
        'behavior': behavior,
        'preferredVoiceEngine': preferredVoiceEngine,
      };
}

/// Persists the active persona independently from plugin-owned data. A plugin
/// can supply a validated profile, but only the host calls apply().
class MichaelIdentityStore {
  MichaelIdentityStore({SharedPreferences? preferences})
      : _providedPreferences = preferences;

  static const storageKey = 'michael.identity.active.v1';
  final SharedPreferences? _providedPreferences;
  MichaelIdentityProfile? _cached;

  Future<SharedPreferences> get _preferences async {
    final provided = _providedPreferences;
    if (provided != null) return provided;
    return SharedPreferences.getInstance();
  }

  Future<MichaelIdentityProfile> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    final prefs = await _preferences;
    final encoded = prefs.getString(storageKey);
    if (encoded == null) {
      final fallback = MichaelIdentityProfile.defaults();
      _cached = fallback;
      return fallback;
    }
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('پروفایل هویت باید یک شیء JSON باشد.');
      }
      final profile = MichaelIdentityProfile.fromJson(decoded);
      _cached = profile;
      return profile;
    } catch (_) {
      // Invalid persisted persona fails back to the safe built-in identity.
      final fallback = MichaelIdentityProfile.defaults();
      _cached = fallback;
      return fallback;
    }
  }

  Future<void> apply(MichaelIdentityProfile profile) async {
    // Re-validate serialized data at the trust boundary.
    final validated = MichaelIdentityProfile.fromJson(profile.toJson());
    final prefs = await _preferences;
    final saved = await prefs.setString(
      storageKey,
      jsonEncode(validated.toJson()),
    );
    if (!saved) throw StateError('ذخیرهٔ هویت فعال ناموفق بود.');
    _cached = validated;
  }

  Future<void> reset() async {
    final prefs = await _preferences;
    await prefs.remove(storageKey);
    _cached = MichaelIdentityProfile.defaults();
  }

  void invalidateCache() => _cached = null;
}
