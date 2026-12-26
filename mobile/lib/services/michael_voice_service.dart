import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'michael_piper_voice_service.dart';
import 'michael_network_policy.dart';

class MichaelVoiceService {
  MichaelVoiceService({
    this.baseUrl = const String.fromEnvironment(
      'MICHAEL_API_BASE_URL',
      defaultValue: 'https://bot-michael-ecru.vercel.app',
    ),
  }) {
    _localVoices.onVisemeChanged = (shape) => mouthViseme.value = shape;
  }

  final String baseUrl;
  AudioRecorder? _recorder;
  AudioRecorder get _audioRecorder => _recorder ??= AudioRecorder();
  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _cloudPlayer = AudioPlayer();
  final MichaelPiperVoiceService _localVoices = MichaelPiperVoiceService();
  final ValueNotifier<String> mouthViseme = ValueNotifier<String>('rest');
  Completer<void>? _nativeStarted;
  Completer<void>? _nativeFinished;
  String? _recordingPath;
  Future<void>? _initialization;
  String _engine = 'نامشخص';
  String _ttsStatus = 'آماده‌سازی نشده';
  String _languageResult = 'بررسی نشده';
  String _lastEngineEvent = 'هنوز رویدادی از موتور دریافت نشده';
  int _pitchSemitones = 0;
  static const String _pitchPreferenceKey = 'michael.voice.pitch_semitones.v1';

  int get pitchSemitones => _pitchSemitones;

  @visibleForTesting
  static double pitchMultiplierForSemitones(int semitones) =>
      math.pow(2, semitones.clamp(-12, 12) / 12).toDouble();

  Future<int> loadPitchSemitones() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getInt(_pitchPreferenceKey) ?? 0;
      _pitchSemitones = saved.clamp(-12, 12).toInt();
    } catch (_) {
      // A missing SharedPreferences platform channel must not disable voice.
      _pitchSemitones = 0;
    }
    _localVoices.setPitchSemitones(_pitchSemitones);
    if (_initialization != null) {
      try { await _tts.setPitch(pitchMultiplierForSemitones(_pitchSemitones)); } catch (_) {}
    }
    return _pitchSemitones;
  }

  Future<void> setPitchSemitones(int semitones) async {
    _pitchSemitones = semitones.clamp(-12, 12).toInt();
    final multiplier = pitchMultiplierForSemitones(_pitchSemitones);
    _localVoices.setPitchSemitones(_pitchSemitones);
    if (_initialization != null) {
      try { await _tts.setPitch(multiplier); } catch (_) {
        // Keep the selected value; the next successful TTS initialization
        // applies it even if the current platform channel is temporarily down.
      }
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setInt(_pitchPreferenceKey, _pitchSemitones);
    } catch (_) {
      // Keep the live setting active even if the platform preference channel
      // is unavailable; it will default to neutral after a full restart.
    }
  }

  String get engine => _engine;
  String get ttsStatus => _ttsStatus;

  /// Last persisted telemetry from the local Ganji/Amir/Gyro PCM pitch path.
  Future<String> getLastLocalPitchDiagnostic() =>
      _localVoices.loadLastPitchDiagnostic();
  List<MichaelVoiceOption> get localVoices => MichaelPiperVoiceService.voices;
  String get selectedLocalVoiceId => _localVoices.selectedVoiceId;

  Future<void> initializeLocalVoices() => _localVoices.initialize();
  Future<bool> isLocalVoiceInstalled(String id) => _localVoices.isInstalled(id);
  Future<void> selectLocalVoice(String id) => _localVoices.selectVoice(id);
  Future<void> setLocalSpeechRate(double rate) => _localVoices.setSpeechRate(rate);
  double get localSpeechRate => _localVoices.speechRate;
  Future<void> downloadLocalVoice(
    String id, {
    required void Function(double progress) onProgress,
  }) => _localVoices.downloadVoice(id, onProgress: onProgress);

  Future<void> initialize() async {
    final current = _initialization;
    if (current != null) return current;

    final pending = _configureSpeech();
    _initialization = pending;
    try {
      await pending;
    } catch (_) {
      // A transient missing-plugin/channel error must not permanently poison
      // initialization. A later user retry gets a fresh configuration attempt.
      if (identical(_initialization, pending)) _initialization = null;
      rethrow;
    }
  }

  Future<void> _configureSpeech() async {
    try {
      if (Platform.isAndroid) {
        await _tts.awaitSpeakCompletion(false);
      } else if (Platform.isIOS) {
        await _tts.setSharedInstance(true);
        await _tts.awaitSpeakCompletion(true);
      }
      _tts.setStartHandler(() {
        _lastEngineEvent = 'رویداد شروع پخش دریافت شد';
        _ttsStatus = 'در حال پخش صدا با موتور بومی';
        if (!(_nativeStarted?.isCompleted ?? true)) _nativeStarted!.complete();
      });
      _tts.setCompletionHandler(() {
        _lastEngineEvent = 'رویداد پایان پخش دریافت شد';
        _ttsStatus = 'پخش صدا تمام شد';
        if (!(_nativeStarted?.isCompleted ?? true)) _nativeStarted!.complete();
        if (!(_nativeFinished?.isCompleted ?? true)) _nativeFinished!.complete();
      });
      _tts.setCancelHandler(() {
        _lastEngineEvent = 'رویداد لغو پخش دریافت شد';
        _ttsStatus = 'پخش صدا متوقف شد';
      });
      _tts.setErrorHandler((message) {
        _lastEngineEvent = 'رویداد خطای موتور دریافت شد: $message';
        _ttsStatus = 'خطای موتور گفتار: $message';
        final error = Exception('موتور $_engine خطا داد: $message');
        if (!(_nativeStarted?.isCompleted ?? true)) {
          _nativeStarted!.completeError(error);
        } else if (!(_nativeFinished?.isCompleted ?? true)) {
          _nativeFinished!.completeError(error);
        }
      });
      // Do not select AvaCore: the device reports repeated crashes for that
      // separately installed engine. Use Android's currently selected system
      // TTS engine; speakWithFallback() switches to Google's local TTS on failure.
      _engine = 'موتور پیش‌فرض سیستم اندروید';
      if (Platform.isAndroid) {
        try {
          final selected = await _tts.getDefaultEngine;
          if (selected is String && selected.isNotEmpty) _engine = selected;
        } catch (_) {
          // Keep the descriptive system-default label if Android cannot report it.
        }
      }
      final languageAvailability = await _tts.isLanguageAvailable('fa-IR');
      final languageSetResult = await _tts.setLanguage('fa-IR');
      _languageResult =
          'isLanguageAvailable=$languageAvailability ؛ setLanguage=$languageSetResult';
      await _tts.setSpeechRate(0.46);
      await _tts.setPitch(pitchMultiplierForSemitones(_pitchSemitones));
      await _tts.setVolume(1.0);
      _ttsStatus = 'موتور $_engine؛ زبان فارسی تنظیم شد؛ بلندی صدای گفتار روی ۱۰۰٪ قرار گرفت';
    } catch (error) {
      _ttsStatus = 'آماده‌سازی گفتار ناموفق بود: $error';
      rethrow;
    }
  }

  Future<String> testSpeech() async {
    await initialize();
    _lastEngineEvent = 'در انتظار رویداد تازه از موتور';
    _ttsStatus = 'آزمایش تازه آغاز شد؛ هنوز شروع پخش تأیید نشده است';
    await speakWithFallback('سلام، من مایکل هستم. صدای فارسی من آماده است.');
    await Future<void>.delayed(const Duration(seconds: 5));
    if (_lastEngineEvent == 'در انتظار رویداد تازه از موتور') {
      _ttsStatus = 'درخواست به موتور فرستاده شد، اما طی ۵ ثانیه رویداد شروع پخش دریافت نشد';
    }
    final localPitchReport = await _localVoices.loadLastPitchDiagnostic();
    return 'موتور: $_engine\nنتیجه بررسی زبان: $_languageResult\nوضعیت: $_ttsStatus\nرویداد تازه موتور: $_lastEngineEvent\n\nآخرین گزارش پردازش Pitch صدای محلی:\n$localPitchReport';
  }

  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    await initialize();
    await _tts.stop();
    _nativeStarted = Completer<void>();
    _nativeFinished = Completer<void>();
    try {
      _ttsStatus = 'در حال ارسال متن فارسی به موتور بومی $_engine';
      final result = await _tts.speak(text, focus: true);
      if (result != 1) {
        throw Exception('موتور $_engine درخواست پخش را نپذیرفت (کد: $result).');
      }
      // Do not treat an accepted request as successful playback. Wait for the
      // native engine's actual start and completion callbacks.
      await _nativeStarted!.future.timeout(const Duration(seconds: 4));
      final playbackLimit = Duration(
        seconds: (text.length ~/ 10 + 15).clamp(20, 65).toInt(),
      );
      await _nativeFinished!.future.timeout(playbackLimit);
      _ttsStatus = 'پخش کامل با موتور بومی $_engine تأیید شد';
    } catch (error) {
      _ttsStatus = 'پخش بومی ناموفق بود: $error';
      rethrow;
    } finally {
      _nativeStarted = null;
      _nativeFinished = null;
    }
  }

  Future<void> _speakCloud(String text) async {
    await MichaelNetworkPolicy.requireRemoteAccess('تبدیل متن به گفتار ابری');
    final response = await http.post(
      Uri.parse('$baseUrl/api/speech'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'text': text.trim()}),
    ).timeout(const Duration(seconds: 25));
    if (response.statusCode != 200) {
      Map<String, dynamic> payload = {};
      try {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic>) payload = decoded;
      } catch (_) {}
      throw Exception(payload['error'] ?? 'گفتار ابری ناموفق بود (کد ${response.statusCode})');
    }
    final bytes = response.bodyBytes;
    if (bytes.length < 44 ||
        String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
      throw Exception('فایل WAV معتبر از سرویس گفتار ابری دریافت نشد');
    }
    await _cloudPlayer.stop();
    final completed = _cloudPlayer.onPlayerComplete.first.timeout(
      Duration(seconds: (text.length ~/ 10 + 20).clamp(25, 75).toInt()),
    );
    await _cloudPlayer.play(BytesSource(bytes));
    await completed;
  }

  /// flutter_tts/platform implementations may report language status as
  /// either a numeric Android TextToSpeech status or a boolean. Avoid a
  /// runtime bool-vs-int comparison while preserving the original semantics.
  @visibleForTesting
  static bool isUnsupportedLanguageResult(Object? result) {
    if (result is num) return result < 0;
    if (result is bool) return !result;
    final value = result?.toString().trim().toLowerCase();
    return value == '-1' ||
        value == 'false' ||
        value == 'unsupported' ||
        value == 'not supported';
  }

  /// Offline Ganji/Amir is primary. If it fails, explicitly switch to
  /// Google's on-device Android TTS engine; do not silently use cloud speech.
  Future<bool> _speakWithGoogleTts(String text) async {
    const googleEngine = 'com.google.android.tts';
    final engines = await _tts.getEngines;
    final available = engines is List &&
        engines.any((engine) => engine.toString() == googleEngine);
    if (!available) {
      throw Exception('موتور Google Text-to-Speech روی دستگاه نصب یا فعال نیست.');
    }

    _engine = 'Google Text-to-Speech ($googleEngine)';
    final currentEngine = await _tts.getDefaultEngine;
    if (currentEngine?.toString() != googleEngine) {
      // flutter_tts.setEngine completes its platform-channel request without
      // returning an engine status. A subsequent getDefaultEngine reports the
      // system default engine, not a reliable readiness signal for this switch.
      // Let the real language check and speak callbacks validate the engine.
      await _tts.setEngine(googleEngine);
    }

    Future<void> configureGoogleVoice() async {
      final languageAvailability = await _tts.isLanguageAvailable('fa-IR');
      final languageInstalled = await _tts.isLanguageInstalled('fa-IR');
      final language = await _tts.setLanguage('fa-IR');
      _languageResult =
          'Google TTS؛ available=$languageAvailability ؛ installed=$languageInstalled ؛ setLanguage=$language';
      if (isUnsupportedLanguageResult(languageAvailability) ||
          isUnsupportedLanguageResult(languageInstalled) ||
          isUnsupportedLanguageResult(language)) {
        throw Exception('بستهٔ صدای فارسی Google نصب/آماده نیست یا پشتیبانی نمی‌شود: $_languageResult');
      }
      await _tts.setSpeechRate(0.46);
      await _tts.setPitch(pitchMultiplierForSemitones(_pitchSemitones));
      await _tts.setVolume(1.0);
    }

    await configureGoogleVoice();

    // Google is the final fallback. Do not retry -3 several times:
    // each retry can delay the next response and the text path is already ready.
    await speak(text);
    return true;
  }

  /// Probes local model files concurrently with a strict short timeout,
  /// then attempts voices in the agreed order. Model loading/synthesis happens
  /// only after the quick availability probe succeeds.
  @visibleForTesting
  static Future<String> runSpeechFallbackSequence({
    required Future<bool> Function(String voiceId) isLocalVoiceInstalled,
    required Future<void> Function(String voiceId) speakLocalVoice,
    required Future<void> Function() google,
    required void Function(String stage, Object error) onFailure,
  }) async {
    const priority = <String>['ganji', 'amir', 'gyro'];
    final installed = await Future.wait(priority.map((voiceId) async {
      try {
        return await isLocalVoiceInstalled(voiceId)
            .timeout(const Duration(milliseconds: 250));
      } catch (error) {
        onFailure('probe:$voiceId', error);
        return false;
      }
    }));

    for (var i = 0; i < priority.length; i++) {
      if (!installed[i]) continue;
      final voiceId = priority[i];
      try {
        await speakLocalVoice(voiceId);
        return voiceId;
      } catch (error) {
        onFailure(voiceId, error);
      }
    }

    try {
      await google();
      return 'google';
    } catch (error) {
      onFailure('google', error);
    }
    return 'none';
  }

  /// Strict priority: Ganji -> Amir -> Gyro -> on-device Google TTS.
  /// If every engine fails, return false immediately to preserve text chat.
  Future<bool> speakWithFallback(String text) async {
    if (text.trim().isEmpty) return true;
    final failures = <String>[];
    final result = await runSpeechFallbackSequence(
      isLocalVoiceInstalled: _localVoices.isInstalled,
      speakLocalVoice: (voiceId) async {
        _ttsStatus = 'در حال گفتار آفلاین فارسی با صدای $voiceId';
        await _localVoices.speakWithVoice(voiceId, text);
      },
      google: () async {
        _ttsStatus = 'سه مسیر محلی ناموفق یا نصب‌نشده‌اند؛ آخرین گزینه Google TTS';
        await initialize();
        await _speakWithGoogleTts(text);
      },
      onFailure: (stage, error) {
        failures.add('$stage: $error');
      },
    );

    switch (result) {
      case 'ganji':
        _engine = 'Ganji (محلی)';
        _ttsStatus = 'گفتار آفلاین با صدای Ganji کامل شد';
        _lastEngineEvent = 'پخش محلی Ganji تأیید شد';
        return true;
      case 'amir':
        _engine = 'Amir (محلی)';
        _ttsStatus = 'گفتار آفلاین با صدای Amir کامل شد';
        _lastEngineEvent = 'پس از عدم موفقیت Ganji، پخش Amir تأیید شد';
        return true;
      case 'gyro':
        _engine = 'Gyro (محلی)';
        _ttsStatus = 'گفتار آفلاین با صدای Gyro کامل شد';
        _lastEngineEvent = 'پس از عدم موفقیت Ganji و Amir، پخش Gyro تأیید شد';
        return true;
      case 'google':
        _engine = 'Google Text-to-Speech';
        _ttsStatus = 'پخش با موتور Google TTS موفق بود';
        _lastEngineEvent = 'سه مسیر محلی ناموفق بودند؛ پخش Google TTS تأیید شد';
        return true;
      default:
        _ttsStatus = 'همه موتورهای صدا ناموفق‌اند؛ مکالمه متنی ادامه می‌یابد. ${failures.join(' ؛ ')}';
        _lastEngineEvent = 'Ganji، Amir، Gyro و Google همگی ناموفق شدند؛ حالت متنی فعال است';
        return false;
    }
  }

  Future<void> startListening() async {
    final recorder = _audioRecorder;
    if (!await recorder.hasPermission()) {
      throw Exception('اجازه دسترسی به میکروفون داده نشده است');
    }
    final directory = await getTemporaryDirectory();
    _recordingPath = '${directory.path}/michael-${DateTime.now().millisecondsSinceEpoch}.m4a';
    await recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        sampleRate: 16000,
        numChannels: 1,
        bitRate: 48000,
      ),
      path: _recordingPath!,
    );
  }

  Future<void> cancelListening() async {
    try {
      final recorder = _recorder;
      if (recorder != null) await recorder.cancel();
    } finally {
      final path = _recordingPath;
      _recordingPath = null;
      if (path != null) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
    }
  }

  Future<String> stopAndTranscribe() async {
    final recorder = _recorder;
    if (recorder == null) throw StateError('ضبطی برای توقف وجود ندارد.');
    final path = await recorder.stop();
    final filePath = path ?? _recordingPath;
    _recordingPath = null;
    if (filePath == null) throw Exception('فایل صوتی ساخته نشد');
    final file = File(filePath);
    try {
      final bytes = await file.readAsBytes();
      await MichaelNetworkPolicy.requireRemoteAccess('ارسال صدای ضبط‌شده برای تشخیص گفتار');
      final response = await http.post(
        Uri.parse('$baseUrl/api/transcribe'),
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'mimeType': 'audio/mp4',
          'audioBase64': base64Encode(bytes),
        }),
      ).timeout(const Duration(seconds: 45));
      Map<String, dynamic> payload = {};
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) payload = decoded;
      } catch (_) {}
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw Exception('دسترسی سرور تشخیص صدا رد شد؛ تنظیمات دسترسی Vercel را بررسی کنید.');
      }
      if (response.statusCode != 200) {
        throw Exception(payload['error'] ?? 'تشخیص گفتار ناموفق بود (کد ${response.statusCode})');
      }
      return (payload['text'] as String?)?.trim() ?? '';
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> stopSpeaking() async {
    await _tts.stop();
    await _cloudPlayer.stop();
    await _localVoices.stop();
  }

  Future<void> dispose() async {
    final recorder = _recorder;
    _recorder = null;
    if (recorder != null) await recorder.dispose();
    await _tts.stop();
    await _cloudPlayer.dispose();
    await _localVoices.dispose();
    mouthViseme.dispose();
  }
}
