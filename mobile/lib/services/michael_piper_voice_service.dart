import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:piper_phonemize/piper_phonemize.dart' as piper;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'michael_engine_resource_manager.dart';
import 'michael_voice_tone_service.dart';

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
  MichaelPiperVoiceService({
    MichaelEngineResourceManager? resourceManager,
    MichaelVoiceToneService? voiceTone,
    this.onSpeakingChanged,
  })  : _voiceTone = voiceTone ?? MichaelVoiceToneService(),
        _resources = resourceManager ?? MichaelEngineResourceManager(
          maxEstimatedMemoryMb: 256,
          maxConcurrentHeavyEngines: 1,
        );

  final MichaelEngineResourceManager _resources;
  final MichaelVoiceToneService _voiceTone;
  final void Function(bool isSpeaking)? onSpeakingChanged;
  static const String _engineId = 'michael.local.piper_tts';
  bool _engineRegistered = false;
  bool _speaking = false;
  Future<void> _speechTail = Future<void>.value();
  bool _disposed = false;
  Completer<void>? _stopSignal;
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
  final AudioPlayer _player = AudioPlayer();
  String _selectedVoiceId = 'ganji';
  sherpa.OfflineTts? _tts;
  String? _loadedVoiceId;
  bool _phonemizerReady = false;

  String get selectedVoiceId => _selectedVoiceId;
  String get selectedVoiceName =>
      voices.firstWhere((v) => v.id == _selectedVoiceId).name;

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_preferenceKey);
    if (voices.any((v) => v.id == saved)) _selectedVoiceId = saved!;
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
    if (_speaking) {
      throw StateError('هنگام پخش صدا نمی‌توان موتور گفتار را عوض کرد.');
    }
    _selectedVoiceId = id;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_preferenceKey, id);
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

  Future<void> _registerManagedEngine() async {
    if (_engineRegistered) return;
    _resources.register(MichaelEngineSpec(
      id: _engineId,
      estimatedMemoryMb: 256,
      heavy: true,
      priority: MichaelEnginePriority.interactive,
      onLoad: _ensureRuntime,
      onUnload: _unloadRuntime,
    ));
    _engineRegistered = true;
  }

  Future<void> _unloadRuntime() async {
    _tts?.free();
    _tts = null;
    _loadedVoiceId = null;
  }

  Future<void> _ensureRuntime() async {
    if (_loadedVoiceId == _selectedVoiceId && _tts != null) return;
    if (!await isInstalled(_selectedVoiceId)) {
      throw Exception('مدل صدای $selectedVoiceName هنوز دانلود نشده است.');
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
    final dir = await _voiceDirectory(_selectedVoiceId);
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
    _loadedVoiceId = _selectedVoiceId;
  }

  Future<void> speak(String text) {
    if (text.trim().isEmpty) return Future<void>.value();
    final completer = Completer<void>();
    _speechTail = _speechTail.then((_) async {
      try {
        await _speakManaged(text);
        completer.complete();
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<void> _speakManaged(String text) async {
    if (_disposed) throw StateError('سرویس گفتار محلی بسته شده است.');
    await _registerManagedEngine();
    final lease = await _resources.acquire(_engineId);
    if (_disposed) {
      await lease.release();
      return;
    }
    _speaking = true;
    try {
      await _ensureRuntime();
      await _speakWithLoadedRuntime(text);
    } finally {
      _speaking = false;
      await lease.release();
    }
  }

  Future<void> _speakWithLoadedRuntime(String text) async {
    final phonemes = piper.PiperPhonemize.phonemize(text.trim(), voice: 'fa')
        .where((sentence) => sentence.isNotEmpty)
        .toList();
    if (phonemes.isEmpty) throw Exception('متن فارسی به واج تبدیل نشد.');

    final audio = _tts!.generateWithConfig(
      text: '',
      config: sherpa.OfflineTtsGenerationConfig(
        sid: 0,
        speed: 0.95,
        phonemeCodepoints: phonemes,
      ),
    );
    if (audio.samples.isEmpty || audio.sampleRate <= 0) {
      throw Exception('موتور صدای خالی تولید کرد.');
    }

    final wav = _encodeWav(audio.samples, audio.sampleRate);
    final playbackWav = await _voiceTone.processWavBytes(wav);
    if (_disposed) return;
    final stopSignal = Completer<void>();
    _stopSignal = stopSignal;
    try {
      await _player.stop();
      if (stopSignal.isCompleted) return;
      final completed = _player.onPlayerComplete.first.timeout(
        Duration(seconds: (text.length ~/ 8 + 20).clamp(25, 90).toInt()),
      );
      onSpeakingChanged?.call(true);
      try {
        await _player.play(BytesSource(playbackWav));
        await Future.any<void>([completed, stopSignal.future]);
      } finally {
        onSpeakingChanged?.call(false);
      }
    } finally {
      if (identical(_stopSignal, stopSignal)) _stopSignal = null;
    }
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
    final signal = _stopSignal;
    if (signal != null && !signal.isCompleted) signal.complete();
    await _player.stop();
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop();
    await _speechTail;
    if (_engineRegistered) {
      await _resources.unregister(_engineId);
      _engineRegistered = false;
    } else {
      await _unloadRuntime();
    }
    await _player.dispose();
  }
}
