import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:piper_phonemize/piper_phonemize.dart' as piper;
import 'package:shared_preferences/shared_preferences.dart';

import 'michael_pitch_shifter.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

class MichaelVoiceOption {
  const MichaelVoiceOption({
    required this.id,
    required this.name,
    required this.modelDirectory,
    required this.url,
    required this.sha256,
    required this.sizeBytes,
  });

  final String id;
  final String name;
  final String modelDirectory;
  final String url;
  final String sha256;
  final int sizeBytes;
}

class MichaelPiperVoiceService {
  static const voices = <MichaelVoiceOption>[
    MichaelVoiceOption(
      id: 'ganji',
      name: 'Ganji (پیش‌فرض)',
      modelDirectory: 'vits-piper-fa_IR-ganji-medium',
      url: 'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-fa_IR-ganji-medium.tar.bz2',
      sha256: '6eae2acccd1b4460159fa5acdad4bb5d2df6d64d8da3e4029dbdff4db14e7a7a',
      sizeBytes: 67186157,
    ),
    MichaelVoiceOption(
      id: 'amir',
      name: 'Amir',
      modelDirectory: 'vits-piper-fa_IR-amir-medium',
      url: 'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-fa_IR-amir-medium.tar.bz2',
      sha256: '46af65c1cdd86ec300db3998f2bf31a68d9e38da930c0655c1ff6f610e84f864',
      sizeBytes: 67180373,
    ),
    MichaelVoiceOption(
      id: 'gyro',
      name: 'Gyro',
      modelDirectory: 'vits-piper-fa_IR-gyro-medium',
      url: 'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-fa_IR-gyro-medium.tar.bz2',
      sha256: '75dc485f0c0528b1b07800464e5c72f4229339919525b3f634aa89690988d30e',
      sizeBytes: 67183308,
    ),
  ];

  static const _preferenceKey = 'michael_local_persian_voice';
  static const _speechRatePreferenceKey = 'michael_local_voice_speech_rate.v1';
  static const _pitchDiagnosticPreferenceKey = 'michael.local.pitch_diagnostic.v1';
  String _lastPitchDiagnostic = 'هنوز نمونه‌ای از پردازش Pitch ثبت نشده است';

  String get lastPitchDiagnostic => _lastPitchDiagnostic;

  Future<String> loadLastPitchDiagnostic() async {
    final prefs = await SharedPreferences.getInstance();
    _lastPitchDiagnostic = prefs.getString(_pitchDiagnosticPreferenceKey) ??
        'هنوز نمونه‌ای از پردازش Pitch ثبت نشده است';
    return _lastPitchDiagnostic;
  }
  final AudioPlayer _player = AudioPlayer();
  String _selectedVoiceId = 'ganji';
  sherpa.OfflineTts? _tts;
  String? _loadedVoiceId;
  bool _phonemizerReady = false;
  int _pitchSemitones = 0;
  double _speechRate = 0.95;
  void Function(String shape)? onVisemeChanged;

  String _visemeForCodepoint(int codepoint) {
    final c = String.fromCharCode(codepoint).toLowerCase();
    if ('bmp'.contains(c)) return 'closed';
    if ('uʊoɔw'.contains(c)) return 'round';
    if ('iɪeɛj'.contains(c)) return 'wide';
    if ('aɑæɐ'.contains(c)) return 'open';
    if ('fvθð'.contains(c)) return 'teeth';
    if ('ŋkgxɣ'.contains(c)) return 'back';
    return 'soft';
  }

  double get speechRate => _speechRate;

  int get pitchSemitones => _pitchSemitones;

  void setPitchSemitones(int semitones) {
    _pitchSemitones = semitones.clamp(-12, 12).toInt();
  }

  Future<void> setSpeechRate(double rate) async {
    if (!rate.isFinite) throw ArgumentError.value(rate, 'rate');
    _speechRate = rate.clamp(0.70, 1.30).toDouble();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_speechRatePreferenceKey, _speechRate);
  }

  String get selectedVoiceId => _selectedVoiceId;
  String get selectedVoiceName =>
      voices.firstWhere((v) => v.id == _selectedVoiceId).name;

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_preferenceKey);
    if (voices.any((v) => v.id == saved)) _selectedVoiceId = saved!;
    final savedRate = prefs.getDouble(_speechRatePreferenceKey);
    if (savedRate != null && savedRate.isFinite) {
      _speechRate = savedRate.clamp(0.70, 1.30).toDouble();
    }
  }

  MichaelVoiceOption voice(String id) =>
      voices.firstWhere((v) => v.id == id);

  Future<Directory> _voiceDirectory(String id) async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/michael/voices/$id');
  }

  Future<bool> isInstalled(String id) async {
    final dir = await _voiceDirectory(id);
    final modelExists = await File('${dir.path}/model.onnx').exists();
    final tokensExist = await File('${dir.path}/tokens.txt').exists();
    return modelExists && tokensExist;
  }

  Future<void> selectVoice(String id) async {
    voice(id);
    _selectedVoiceId = id;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_preferenceKey, id);
    if (_loadedVoiceId != id) {
      _tts?.free();
      _tts = null;
      _loadedVoiceId = null;
      }
  }

  Future<void> downloadVoice(
    String id, {
    required void Function(double progress) onProgress,
  }) async {
    final option = voice(id);
    if (await isInstalled(id)) {
      onProgress(1);
      return;
    }

    final dir = await _voiceDirectory(id);
    await dir.parent.create(recursive: true);
    final tempArchive = File('${dir.parent.path}/${id}.tar.bz2.part');

    final client = http.Client();
    try {
      // Resume an interrupted download instead of throwing away the bytes
      // already received. GitHub releases support HTTP Range requests.
      var offset = await tempArchive.exists() ? await tempArchive.length() : 0;
      if (offset >= option.sizeBytes) offset = 0;
      final headers = <String, String>{};
      if (offset > 0) headers['Range'] = 'bytes=$offset-';
      final request = http.Request('GET', Uri.parse(option.url))
        ..headers.addAll(headers);
      final response = await client.send(request).timeout(
        const Duration(seconds: 45),
      );

      final append = offset > 0 && response.statusCode == 206;
      if (response.statusCode != 200 && !append) {
        throw Exception('دریافت مدل صدا ناموفق بود: HTTP ${response.statusCode}');
      }
      if (offset > 0 && !append) {
        // Server ignored Range; restart cleanly with this full response.
        offset = 0;
      }

      final sink = tempArchive.openWrite(
        mode: append ? FileMode.append : FileMode.write,
      );
      var received = 0;
      final total = append
          ? option.sizeBytes
          : (response.contentLength ?? option.sizeBytes);
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          onProgress(((offset + received) / total).clamp(0.0, 1.0).toDouble());
        }
      } finally {
        await sink.flush();
        await sink.close();
      }

      if (await tempArchive.length() != option.sizeBytes) {
        throw Exception('دانلود کامل نشد؛ بخش دریافت‌شده حفظ شد و با تلاش بعدی ادامه پیدا می‌کند.');
      }
      final digest = await sha256.bind(tempArchive.openRead()).first;
      if (digest.toString().toLowerCase() != option.sha256) {
        await tempArchive.delete();
        throw Exception('صحت فایل دانلودشده تأیید نشد؛ فایل ناقص حذف شد.');
      }

      final compressed = await tempArchive.readAsBytes();
      final tarBytes = BZip2Decoder().decodeBytes(compressed);
      final decoded = TarDecoder().decodeBytes(tarBytes);
      final staging = Directory('${dir.path}.installing');
      if (await staging.exists()) await staging.delete(recursive: true);
      await staging.create(recursive: true);

      var modelFound = false;
      var tokensFound = false;
      for (final entry in decoded.files) {
        if (!entry.isFile) continue;
        final name = entry.name.replaceAll('\\', '/').split('/').last;
        if (name.endsWith('.onnx')) {
          final bytes = entry.content as List<int>;
          await File('${staging.path}/model.onnx').writeAsBytes(bytes, flush: true);
          modelFound = true;
        } else if (name == 'tokens.txt') {
          final bytes = entry.content as List<int>;
          await File('${staging.path}/tokens.txt').writeAsBytes(bytes, flush: true);
          tokensFound = true;
        }
      }

      if (!modelFound || !tokensFound) {
        await staging.delete(recursive: true);
        throw Exception('فایل‌های لازم داخل بستهٔ مدل پیدا نشدند.');
      }

      if (await dir.exists()) await dir.delete(recursive: true);
      await staging.rename(dir.path);
      onProgress(1);
      // Delete the archive only after checksum validation and successful install.
      if (await tempArchive.exists()) await tempArchive.delete();
    } catch (_) {
      // Preserve interrupted partial downloads for the next Range request.
      // A checksum mismatch is explicitly removed above.
      rethrow;
    } finally {
      client.close();
    }
  }

  Future<void> _ensureRuntime(String voiceId) async {
    voice(voiceId);
    if (_loadedVoiceId == voiceId && _tts != null) return;
    if (!await isInstalled(voiceId)) {
      throw Exception('مدل صدای ${voice(voiceId).name} هنوز دانلود نشده است.');
    }

    sherpa.initBindings();
    if (!_phonemizerReady) {
      await piper.initBindingsAsync();
      final dataDir = await piper.extractEspeakNgData();
      final result = piper.PiperPhonemize.initialize(dataDir);
      if (result < 0) {
        throw Exception('آماده‌سازی موتور واج‌نگاری فارسی ناموفق بود.');
      }
      _phonemizerReady = true;
    }

    _tts?.free();
    final dir = await _voiceDirectory(voiceId);
    final config = sherpa.OfflineTtsConfig(
      model: sherpa.OfflineTtsModelConfig(
        vits: sherpa.OfflineTtsVitsModelConfig(
          model: '${dir.path}/model.onnx',
          tokens: '${dir.path}/tokens.txt',
          lexicon: '',
        ),
        numThreads: 2,
        debug: false,
      ),
      maxNumSentences: 1,
    );
    _tts = sherpa.OfflineTts(config);
    _loadedVoiceId = voiceId;
  }

  Future<void> speak(String text) => speakWithVoice(_selectedVoiceId, text);

  /// Speaks with a specific installed voice without changing the user's
  /// saved preference. This allows deterministic Ganji -> Amir -> Gyro fallback.
  Future<void> speakWithVoice(String voiceId, String text) async {
    if (text.trim().isEmpty) return;
    await _ensureRuntime(voiceId);
    final phonemes = piper.PiperPhonemize.phonemize(text.trim(), voice: 'fa')
        .where((sentence) => sentence.isNotEmpty)
        .toList();
    if (phonemes.isEmpty) throw Exception('متن فارسی به واج تبدیل نشد.');

    final audio = _tts!.generateWithConfig(
      text: '',
      config: sherpa.OfflineTtsGenerationConfig(
        sid: 0,
        speed: _speechRate,
        phonemeCodepoints: phonemes,
      ),
    );
    if (audio.samples.isEmpty || audio.sampleRate <= 0) {
      throw Exception('موتور صدای خالی تولید کرد.');
    }

    // Capture measurable telemetry around the exact PCM path used for playback.
    // The F0 estimator is diagnostic only; it does not alter audio.
    final pitchRequested = _pitchSemitones;
    final inputSamples = audio.samples;
    final inputRms = _rms(inputSamples);
    final inputF0 = _estimateFundamentalHz(inputSamples, audio.sampleRate);
    final pitchStopwatch = Stopwatch()..start();
    final shiftedSamples = MichaelPitchShifter.process(inputSamples, pitchRequested);
    pitchStopwatch.stop();
    final outputRms = _rms(shiftedSamples);
    final outputF0 = _estimateFundamentalHz(shiftedSamples, audio.sampleRate);
    final wav = _encodeWav(shiftedSamples, audio.sampleRate);
    final direction = pitchRequested == 0
        ? 'خنثی'
        : pitchRequested > 0 ? 'افزایش درخواستی' : 'کاهش درخواستی';
    final f0Result = inputF0 != null && outputF0 != null
        ? 'F0 تقریبی PCM: ورودی=${inputF0.toStringAsFixed(1)}Hz، خروجی=${outputF0.toStringAsFixed(1)}Hz'
        : 'F0 تقریبی قابل استخراج نبود (گفتار ممکن است بی‌واک/کم‌انرژی باشد)';
    _lastPitchDiagnostic =
        'موتور محلی: $voiceId؛ Pitch درخواستی/دریافتی پردازشگر: $pitchRequested نیم‌پرده؛ '
        'جهت: $direction؛ PCM ورودی: ${inputSamples.length} نمونه؛ '
        'PCM خروجی: ${shiftedSamples.length} نمونه؛ نرخ نمونه‌برداری: ${audio.sampleRate}Hz؛ '
        'زمان پردازش: ${pitchStopwatch.elapsedMicroseconds}µs؛ '
        'RMS ورودی/خروجی: ${inputRms.toStringAsFixed(5)}/${outputRms.toStringAsFixed(5)}؛ $f0Result';
    try {
      final diagnosticPrefs = await SharedPreferences.getInstance();
      await diagnosticPrefs.setString(
        _pitchDiagnosticPreferenceKey,
        _lastPitchDiagnostic,
      );
    } catch (_) {
      // Diagnostics must never prevent an otherwise valid local utterance.
    }
    await _player.stop();
    final completed = _player.onPlayerComplete.first.timeout(
      Duration(seconds: (text.length ~/ 8 + 20).clamp(25, 90).toInt()),
    );
    // Piper exposes the exact phoneme sequence used for synthesis, but not
    // per-phoneme timestamps. Drive visemes across the generated PCM duration
    // in sequence order; this is phoneme-informed timing, not random pulsing.
    final sequence = phonemes.expand((sentence) => sentence).toList(growable: false);
    final durationMs = (shiftedSamples.length * 1000 / audio.sampleRate)
        .round().clamp(1, 120000).toInt();
    StreamSubscription<Duration>? visemePositionSubscription;
    try {
      if (sequence.isNotEmpty && onVisemeChanged != null) {
        // Follow the audio player's reported playback position rather than an
        // independent wall-clock timer, so pauses and device audio scheduling
        // do not make Aura drift away from the sound.
        visemePositionSubscription = _player.onPositionChanged.listen((position) {
          final progress =
              (position.inMilliseconds / durationMs).clamp(0.0, 0.999999);
          final index = (progress * sequence.length).floor();
          onVisemeChanged?.call(_visemeForCodepoint(sequence[index]));
        });
      }
      await _player.play(BytesSource(wav));
      await completed;
    } finally {
      await visemePositionSubscription?.cancel();
      onVisemeChanged?.call('rest');
    }
  }

  double _rms(Float32List samples) {
    if (samples.isEmpty) return 0;
    var sum = 0.0;
    for (final sample in samples) {
      sum += sample * sample;
    }
    return math.sqrt(sum / samples.length);
  }

  /// Lightweight autocorrelation estimate over a short, decimated PCM window.
  /// Returns null when the signal is too quiet or no plausible voiced period exists.
  double? _estimateFundamentalHz(Float32List samples, int sampleRate) {
    if (samples.length < 512 || sampleRate <= 0) return null;
    const stride = 2;
    const maxWindow = 4096;
    final available = samples.length ~/ stride;
    final count = math.min(available, maxWindow).toInt();
    final start = math.max(0, (available - count) ~/ 2).toInt();
    final signal = List<double>.generate(
      count,
      (i) => samples[(start + i) * stride].toDouble(),
      growable: false,
    );
    final rms = _rms(Float32List.fromList(signal));
    if (rms < 0.008) return null;
    final effectiveRate = sampleRate / stride;
    final minLag = math.max(2, (effectiveRate / 400).floor()).toInt();
    final maxLag = math.min(count ~/ 2, (effectiveRate / 70).ceil()).toInt();
    var bestLag = 0;
    var bestCorrelation = 0.0;
    for (var lag = minLag; lag <= maxLag; lag++) {
      var cross = 0.0;
      var leftEnergy = 0.0;
      var rightEnergy = 0.0;
      for (var i = 0; i < count - lag; i++) {
        final a = signal[i];
        final b = signal[i + lag];
        cross += a * b;
        leftEnergy += a * a;
        rightEnergy += b * b;
      }
      final denominator = math.sqrt(leftEnergy * rightEnergy);
      if (denominator <= 1e-12) continue;
      final correlation = cross / denominator;
      if (correlation > bestCorrelation) {
        bestCorrelation = correlation;
        bestLag = lag;
      }
    }
    if (bestLag == 0 || bestCorrelation < 0.35) return null;
    return effectiveRate / bestLag;
  }

  Uint8List _encodeWav(Float32List samples, int sampleRate) {
    final dataSize = samples.length * 2;
    final bytes = Uint8List(44 + dataSize);
    final data = ByteData.sublistView(bytes);
    void tag(int offset, String value) {
      for (var i = 0; i < value.length; i++) {
        bytes[offset + i] = value.codeUnitAt(i);
      }
    }

    tag(0, 'RIFF');
    data.setUint32(4, 36 + dataSize, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, sampleRate, Endian.little);
    data.setUint32(28, sampleRate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    tag(36, 'data');
    data.setUint32(40, dataSize, Endian.little);
    for (var i = 0; i < samples.length; i++) {
      final value = (samples[i].clamp(-1.0, 1.0) * 32767).round();
      data.setInt16(44 + i * 2, value, Endian.little);
    }
    return bytes;
  }

  Future<void> stop() async {
    await _player.stop();
  }

  Future<void> dispose() async {
    _tts?.free();
    _tts = null;
    await _player.dispose();
  }
}
