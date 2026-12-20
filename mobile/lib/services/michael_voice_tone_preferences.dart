import 'package:shared_preferences/shared_preferences.dart';

class MichaelVoiceToneSettings {
  const MichaelVoiceToneSettings({
    this.enabled = false,
    this.semitones = 0,
    this.preserveFormants = true,
  });

  final bool enabled;
  final double semitones;
  final bool preserveFormants;
}

class MichaelVoiceTonePreferences {
  static const String _enabledKey = 'michael.voice_tone.enabled.v1';
  static const String _semitonesKey = 'michael.voice_tone.semitones.v1';
  static const String _formantsKey = 'michael.voice_tone.formants.v1';

  static double normalizeSemitones(double value) {
    if (!value.isFinite) return 0;
    return value.clamp(-12.0, 12.0).toDouble();
  }

  Future<MichaelVoiceToneSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return MichaelVoiceToneSettings(
      enabled: prefs.getBool(_enabledKey) ?? false,
      semitones: normalizeSemitones(prefs.getDouble(_semitonesKey) ?? 0),
      preserveFormants: prefs.getBool(_formantsKey) ?? true,
    );
  }

  Future<MichaelVoiceToneSettings> save({
    required bool enabled,
    required double semitones,
    required bool preserveFormants,
  }) async {
    final normalized = normalizeSemitones(semitones);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, enabled);
    await prefs.setDouble(_semitonesKey, normalized);
    await prefs.setBool(_formantsKey, preserveFormants);
    return MichaelVoiceToneSettings(
      enabled: enabled,
      semitones: normalized,
      preserveFormants: preserveFormants,
    );
  }
}
