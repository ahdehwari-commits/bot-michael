import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_audio_fx/flutter_audio_fx.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Offline post-TTS pitch processor shared by every Michael speech engine.
///
/// Audio is rendered to WAV, pitch-shifted without changing its duration,
/// then returned to the caller for playback. No microphone or network access
/// is required by this path.
class MichaelVoiceToneService {
  static const String _enabledKey = 'michael.voiceTone.enabled';
  static const String _semitonesKey = 'michael.voiceTone.semitones';
  static const String _formantKey = 'michael.voiceTone.formantPreserve';

  bool _enabled = false;
  double _semitones = 0;
  bool _formantPreserve = true;
  AudioFxEngine? _engine;
  Future<void> _tail = Future<void>.value();
  bool _loaded = false;

  bool get enabled => _enabled;
  double get semitones => _semitones;
  bool get formantPreserve => _formantPreserve;
  bool get shouldProcess => _enabled && _semitones.abs() >= 0.01;

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_enabledKey) ?? false;
    _semitones = (prefs.getDouble(_semitonesKey) ?? 0).clamp(-12.0, 12.0);
    _formantPreserve = prefs.getBool(_formantKey) ?? true;
    _loaded = true;
  }

  Future<void> update({
    bool? enabled,
    double? semitones,
    bool? formantPreserve,
  }) async {
    _loaded = true;
    if (enabled != null) _enabled = enabled;
    if (semitones != null) {
      _semitones = semitones.clamp(-12.0, 12.0);
    }
    if (formantPreserve != null) _formantPreserve = formantPreserve;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, _enabled);
    await prefs.setDouble(_semitonesKey, _semitones);
    await prefs.setBool(_formantKey, _formantPreserve);
  }

  /// Returns the original bytes unchanged when the effect is disabled/neutral.
  Future<Uint8List> processWavBytes(Uint8List source) async {
    if (!_loaded) await initialize();
    if (!shouldProcess) return source;
    if (source.length < 44 ||
        String.fromCharCodes(source.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(source.sublist(8, 12)) != 'WAVE') {
      throw const FormatException('Voice Tone Studio expects a valid WAV file.');
    }

    final completer = Completer<Uint8List>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await _processSerially(source));
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<Uint8List> _processSerially(Uint8List source) async {
    final engine = _engine ??= AudioFxEngine(
      config: const EngineConfig(sampleRate: 48000, bufferSize: 512, channels: 1),
    );
    await engine.init();
    engine.setChain(<AudioEffect>[
      PitchShift(
        semitones: _semitones,
        formantPreserve: _formantPreserve,
      ),
    ]);

    final temp = await getTemporaryDirectory();
    final token = DateTime.now().microsecondsSinceEpoch.toString();
    final input = File('${temp.path}/michael-tone-in-$token.wav');
    final output = File('${temp.path}/michael-tone-out-$token.wav');
    try {
      await input.writeAsBytes(source, flush: true);
      await engine.processFile(inputPath: input.path, outputPath: output.path);
      if (!await output.exists() || await output.length() < 44) {
        throw StateError('Voice Tone Studio did not produce a valid WAV file.');
      }
      return await output.readAsBytes();
    } finally {
      if (await input.exists()) await input.delete();
      if (await output.exists()) await output.delete();
    }
  }
}
