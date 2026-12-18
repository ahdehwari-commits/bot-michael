import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_audio_fx/flutter_audio_fx.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WAV metadata needed to configure the offline DSP engine correctly.
class MichaelWavFormat {
  const MichaelWavFormat({
    required this.sampleRate,
    required this.channels,
    required this.bitsPerSample,
    required this.audioFormat,
  });

  final int sampleRate;
  final int channels;
  final int bitsPerSample;
  final int audioFormat;
}

/// Offline post-TTS pitch processor shared by Michael speech engines.
///
/// Sherpa/Piper, Android TTS and cloud-generated WAVs all enter this same
/// processor. The DSP itself is local and does not access the microphone or
/// network. The input sample rate is read from the WAV header rather than
/// assuming 48 kHz, so processing does not accidentally alter playback speed.
class MichaelVoiceToneService {
  static const String _enabledKey = 'michael.voiceTone.enabled';
  static const String _semitonesKey = 'michael.voiceTone.semitones';
  static const String _formantKey = 'michael.voiceTone.formantPreserve';

  bool _enabled = false;
  double _semitones = 0;
  bool _formantPreserve = true;
  AudioFxEngine? _engine;
  int? _engineSampleRate;
  Future<void> _tail = Future<void>.value();
  bool _loaded = false;

  bool get enabled => _enabled;
  double get semitones => _semitones;
  bool get formantPreserve => _formantPreserve;
  bool get shouldProcess => _enabled && _semitones.abs() >= 0.01;

  Future<void> initialize() async {
    if (_loaded) return;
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
    await initialize();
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

  /// Parses a RIFF/WAVE header, including WAV files with extended fmt chunks.
  /// The processor downmixes multichannel input to its mono effect chain.
  static MichaelWavFormat inspectWavFormat(Uint8List bytes) {
    if (bytes.length < 12 ||
        String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
      throw const FormatException('Voice Tone Studio expects a RIFF/WAVE file.');
    }

    final data = ByteData.sublistView(bytes);
    var offset = 12;
    MichaelWavFormat? format;
    var hasAudioData = false;

    while (offset + 8 <= bytes.length) {
      final chunkId = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final chunkSize = data.getUint32(offset + 4, Endian.little);
      final chunkStart = offset + 8;
      final chunkEnd = chunkStart + chunkSize;
      if (chunkEnd > bytes.length || chunkEnd < chunkStart) {
        throw const FormatException('WAV contains a truncated chunk.');
      }

      if (chunkId == 'fmt ') {
        if (chunkSize < 16) {
          throw const FormatException('WAV format chunk is incomplete.');
        }
        format = MichaelWavFormat(
          audioFormat: data.getUint16(chunkStart, Endian.little),
          channels: data.getUint16(chunkStart + 2, Endian.little),
          sampleRate: data.getUint32(chunkStart + 4, Endian.little),
          bitsPerSample: data.getUint16(chunkStart + 14, Endian.little),
        );
      } else if (chunkId == 'data') {
        hasAudioData = chunkSize > 0;
      }

      offset = chunkEnd + (chunkSize.isOdd ? 1 : 0);
    }

    if (format == null || !hasAudioData) {
      throw const FormatException('WAV is missing its format or audio data.');
    }
    if (format.sampleRate < 8000 ||
        format.sampleRate > 192000 ||
        format.channels < 1 ||
        format.channels > 8 ||
        format.bitsPerSample < 8 ||
        (format.audioFormat != 1 && format.audioFormat != 3)) {
      throw const FormatException('WAV audio format is not supported.');
    }
    return format;
  }

  /// Returns the original bytes unchanged when the effect is disabled/neutral.
  Future<Uint8List> processWavBytes(Uint8List source) async {
    await initialize();
    if (!shouldProcess) return source;
    final format = inspectWavFormat(source);

    final completer = Completer<Uint8List>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await _processSerially(source, format.sampleRate));
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<AudioFxEngine> _engineFor(int sampleRate) async {
    if (_engine != null && _engineSampleRate != sampleRate) {
      final previous = _engine!;
      _engine = null;
      _engineSampleRate = null;
      await previous.stop();
    }

    if (_engine == null) {
      final engine = AudioFxEngine(
        config: EngineConfig(
          sampleRate: sampleRate,
          bufferSize: 512,
          channels: 1,
        ),
      );
      await engine.init();
      _engine = engine;
      _engineSampleRate = sampleRate;
    }
    return _engine!;
  }

  Future<Uint8List> _processSerially(
    Uint8List source,
    int sampleRate,
  ) async {
    final engine = await _engineFor(sampleRate);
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

  /// Stops and releases the active native processing runtime.
  Future<void> dispose() async {
    await _tail;
    final engine = _engine;
    _engine = null;
    _engineSampleRate = null;
    if (engine != null) await engine.stop();
  }
}
