import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_audio_fx/flutter_audio_fx.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Core offline WAV pitch processor. The settings UI is only a controller;
/// this service remains part of Michael's core and can be reused by any TTS
/// provider that can supply PCM WAV bytes.
class MichaelVoiceToneService {
  static const String _enabledKey = 'michael.voice_tone.enabled.v1';
  static const String _semitonesKey = 'michael.voice_tone.semitones.v1';
  static const String _formantsKey = 'michael.voice_tone.formants.v1';

  bool _enabled = false;
  double _semitones = 0;
  bool _preserveFormants = true;
  bool _initialized = false;
  Future<void>? _initialization;
  Future<AudioFxEngine>? _engineInitialization;
  AudioFxEngine? _engine;
  bool _disposed = false;
  String? _lastError;

  bool get enabled => _enabled;
  double get semitones => _semitones;
  bool get preserveFormants => _preserveFormants;
  String? get lastError => _lastError;
  bool get hasEffect => _enabled && _semitones.abs() >= 0.01;

  Future<void> initialize() => _initialization ??= _load();

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_enabledKey) ?? false;
    _semitones = normalizeSemitones(prefs.getDouble(_semitonesKey) ?? 0);
    _preserveFormants = prefs.getBool(_formantsKey) ?? true;
    _initialized = true;
  }

  static double normalizeSemitones(double value) {
    if (!value.isFinite) return 0;
    return value.clamp(-12.0, 12.0).toDouble();
  }

  Future<void> update({
    required bool enabled,
    required double semitones,
    required bool preserveFormants,
  }) async {
    await initialize();
    if (_disposed) throw StateError('Voice tone processor is disposed.');
    final normalized = normalizeSemitones(semitones);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, enabled);
    await prefs.setDouble(_semitonesKey, normalized);
    await prefs.setBool(_formantsKey, preserveFormants);
    _enabled = enabled;
    _semitones = normalized;
    _preserveFormants = preserveFormants;
    _lastError = null;
  }

  Future<AudioFxEngine> _getEngine() => _engineInitialization ??= () async {
        final engine = AudioFxEngine();
        await engine.init();
        _engine = engine;
        return engine;
      }();

  /// Applies a formant-aware, tempo-preserving pitch shift to PCM WAV bytes.
  /// If the native processor is unavailable, the original speech is returned
  /// so a voice effect can never silence Michael's normal TTS response.
  Future<Uint8List> processWavBytes(Uint8List originalWav) async {
    await initialize();
    if (!hasEffect || _disposed) return originalWav;
    if (originalWav.length < 44 ||
        String.fromCharCodes(originalWav.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(originalWav.sublist(8, 12)) != 'WAVE') {
      _lastError = 'ورودی تغییر تن صدا باید WAV معتبر باشد.';
      return originalWav;
    }

    File? input;
    File? output;
    try {
      final directory = await getTemporaryDirectory();
      final stamp = DateTime.now().microsecondsSinceEpoch;
      input = File('${directory.path}/michael-tone-in-$stamp.wav');
      output = File('${directory.path}/michael-tone-out-$stamp.wav');
      await input.writeAsBytes(originalWav, flush: true);

      final engine = await _getEngine();
      engine.setChain([
        PitchShift(
          semitones: _semitones,
          formantPreserve: _preserveFormants,
        ),
      ]);
      await engine.processFile(
        inputPath: input.path,
        outputPath: output.path,
      );
      final processed = await output.readAsBytes();
      if (processed.length < 44 ||
          String.fromCharCodes(processed.sublist(0, 4)) != 'RIFF' ||
          String.fromCharCodes(processed.sublist(8, 12)) != 'WAVE') {
        throw StateError('پردازشگر خروجی WAV معتبر تولید نکرد.');
      }
      _lastError = null;
      return processed;
    } catch (error) {
      _lastError = error.toString();
      return originalWav;
    } finally {
      try {
        if (input != null && await input.exists()) await input.delete();
        if (output != null && await output.exists()) await output.delete();
      } catch (_) {
        // Temporary-file cleanup must not interrupt speech playback.
      }
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _engine?.dispose();
    _engine = null;
    _engineInitialization = null;
  }
}
