import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_audio_fx/flutter_audio_fx.dart';
import 'package:path_provider/path_provider.dart';
import 'michael_startup_diagnostics.dart';
import 'michael_voice_tone_preferences.dart';

/// Core offline WAV pitch processor. The settings UI is only a controller;
/// this service remains part of Michael's core and can be reused by any TTS
/// provider that can supply PCM WAV bytes.
class MichaelVoiceToneService {
  final MichaelVoiceTonePreferences _preferences =
      MichaelVoiceTonePreferences();
  MichaelVoiceToneSettings _settings = const MichaelVoiceToneSettings();
  Future<void>? _initialization;
  Future<AudioFxEngine>? _engineInitialization;
  AudioFxEngine? _engine;
  bool _disposed = false;
  String? _lastError;

  bool get enabled => _settings.enabled;
  double get semitones => _settings.semitones;
  bool get preserveFormants => _settings.preserveFormants;
  String? get lastError => _lastError;
  bool get hasEffect => enabled && semitones.abs() >= 0.01;

  Future<void> initialize() => _initialization ??= _load();

  Future<void> _load() async {
    _settings = await _preferences.load();
  }

  Future<void> update({
    required bool enabled,
    required double semitones,
    required bool preserveFormants,
  }) async {
    await initialize();
    if (_disposed) throw StateError('Voice tone processor is disposed.');
    _settings = await _preferences.save(
      enabled: enabled,
      semitones: semitones,
      preserveFormants: preserveFormants,
    );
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
      await MichaelStartupDiagnostics.mark('VOICE-TONE-PATH-311', 'Before getTemporaryDirectory for voice-tone processing');
      final directory = await getTemporaryDirectory();
      await MichaelStartupDiagnostics.mark('VOICE-TONE-PATH-312', 'Temporary directory ready for voice-tone processing');
      final stamp = DateTime.now().microsecondsSinceEpoch;
      input = File('${directory.path}/michael-tone-in-$stamp.wav');
      output = File('${directory.path}/michael-tone-out-$stamp.wav');
      await input.writeAsBytes(originalWav, flush: true);

      final engine = await _getEngine();
      engine.setChain([
        PitchShift(
          semitones: semitones,
          formantPreserve: preserveFormants,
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
