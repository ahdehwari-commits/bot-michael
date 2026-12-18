import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'michael_piper_voice_service.dart';
import 'michael_engine_resource_manager.dart';
import 'michael_voice_tone_service.dart';

class MichaelVoiceService {
  MichaelVoiceService({
    this.baseUrl = const String.fromEnvironment(
      'MICHAEL_API_BASE_URL',
      defaultValue: 'https://bot-michael-ecru.vercel.app',
    ),
    MichaelEngineResourceManager? engineResources,
  }) : _voiceTone = MichaelVoiceToneService() {
    _localVoices = MichaelPiperVoiceService(
      resourceManager: engineResources,
      voiceTone: _voiceTone,
      onSpeakingChanged: _setSpeaking,
    );
  }

  final String baseUrl;
  final AudioRecorder _recorder = AudioRecorder();
  final FlutterTts _tts = FlutterTts();
  late final MichaelPiperVoiceService _localVoices;
  final MichaelVoiceToneService _voiceTone;
  MichaelVoiceToneService get voiceTone => _voiceTone;
  final AudioPlayer _tonePlayer = AudioPlayer();
  /// True only while an audio engine is actually playing; drives Aura's mouth.
  final ValueNotifier<bool> speakingNotifier = ValueNotifier<bool>(false);

  void _setSpeaking(bool value) {
    if (speakingNotifier.value != value) speakingNotifier.value = value;
  }

  Future<void> _speakLocalTracked(String text) async {
    _setSpeaking(true);
    try {
      await _localVoices.speak(text);
    } finally {
      _setSpeaking(false);
    }
  }
  Completer<void>? _nativeStarted;
  Completer<void>? _nativeFinished;
  String? _recordingPath;
  Future<void>? _initialization;
  String _engine = 'نامشخص';
  String _ttsStatus = 'آماده‌سازی نشده';
  String _languageResult = 'بررسی نشده';
  String _lastEngineEvent = 'هنوز رویدادی از موتور دریافت نشده';

  String get engine => _engine;
  String get ttsStatus => _ttsStatus;
  List<MichaelVoiceOption> get localVoices => MichaelPiperVoiceService.voices;
  String get selectedLocalVoiceId => _localVoices.selectedVoiceId;

  Future<void> initializeLocalVoices() => _localVoices.initialize();
  Future<bool> isLocalVoiceInstalled(String id) => _localVoices.isInstalled(id);
  Future<void> selectLocalVoice(String id) => _localVoices.selectVoice(id);
  Future<void> downloadLocalVoice(
    String id, {
    required void Function(double progress) onProgress,
  }) => _localVoices.downloadVoice(id, onProgress: onProgress);

  Future<void> initialize() => _initialization ??= _initializeAll();

  Future<void> _initializeAll() async {
    await _voiceTone.initialize();
    await _configureSpeech();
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
        _setSpeaking(true);
        _lastEngineEvent = 'رویداد شروع پخش دریافت شد';
        _ttsStatus = 'در حال پخش صدا با موتور بومی';
        if (!(_nativeStarted?.isCompleted ?? true)) _nativeStarted!.complete();
      });
      _tts.setCompletionHandler(() {
        _setSpeaking(false);
        _lastEngineEvent = 'رویداد پایان پخش دریافت شد';
        _ttsStatus = 'پخش صدا تمام شد';
        if (!(_nativeStarted?.isCompleted ?? true)) _nativeStarted!.complete();
        if (!(_nativeFinished?.isCompleted ?? true)) _nativeFinished!.complete();
      });
      _tts.setCancelHandler(() {
        _setSpeaking(false);
        _lastEngineEvent = 'رویداد لغو پخش دریافت شد';
        _ttsStatus = 'پخش صدا متوقف شد';
      });
      _tts.setErrorHandler((message) {
        _setSpeaking(false);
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
      await _tts.setPitch(1.0);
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
    return 'موتور: $_engine\nنتیجه بررسی زبان: $_languageResult\nوضعیت: $_ttsStatus\nرویداد تازه موتور: $_lastEngineEvent';
  }

  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    await initialize();
    if (Platform.isAndroid && _voiceTone.shouldProcess) {
      await _speakNativeTtsThroughTone(text);
      return;
    }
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

  Future<void> _speakNativeTtsThroughTone(String text) async {
    final directory = await getTemporaryDirectory();
    final token = DateTime.now().microsecondsSinceEpoch;
    final output = File('${directory.path}/michael-tts-$token.wav');
    try {
      await _tts.stop();
      _ttsStatus = 'در حال ساخت صدای موتور $_engine برای پردازش تُن';
      await _tts.awaitSynthCompletion(true);
      await _tts.synthesizeToFile(text, output.path, true);
      if (!await output.exists()) {
        throw StateError('موتور $_engine فایل WAV خروجی نساخت.');
      }
      final source = await output.readAsBytes();
      if (source.length < 44 ||
          String.fromCharCodes(source.sublist(0, 4)) != 'RIFF' ||
          String.fromCharCodes(source.sublist(8, 12)) != 'WAVE') {
        throw const FormatException('خروجی موتور گفتار WAV معتبر نیست.');
      }
      await _playProcessedWav(
        source,
        engineLabel: _engine,
        text: text,
      );
    } finally {
      if (await output.exists()) await output.delete();
    }
  }

  Future<void> _speakCloud(String text) async {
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
    await _playProcessedWav(
      bytes,
      engineLabel: 'سرویس گفتار ابری',
      text: text,
    );
  }

  /// The single post-TTS output gate for Android TTS and permitted cloud WAV.
  /// Sherpa/Piper uses this same MichaelVoiceToneService instance before its
  /// own player, so every generated voice follows the identical saved settings.
  Future<void> _playProcessedWav(
    Uint8List source, {
    required String engineLabel,
    required String text,
  }) async {
    final playbackBytes = await _voiceTone.processWavBytes(source);
    await _tonePlayer.stop();
    final completed = _tonePlayer.onPlayerComplete.first.timeout(
      Duration(seconds: (text.length ~/ 10 + 20).clamp(25, 75).toInt()),
    );
    _setSpeaking(true);
    try {
      await _tonePlayer.play(BytesSource(playbackBytes));
      await completed;
    } finally {
      _setSpeaking(false);
    }
    _ttsStatus = 'پخش $engineLabel پس از عبور از تنظیمات Voice Tone کامل شد';
    _lastEngineEvent = 'خروجی WAV موتور $engineLabel از دروازه مشترک Voice Tone عبور کرد';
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
      // setEngine() can return before Android has rebound the TTS service.
      // Avoid needlessly restarting Google when it is already the active engine.
      final result = await _tts.setEngine(googleEngine);
      if (result == -1) {
        throw Exception('اندروید نتوانست موتور Google TTS را فعال کند.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      final activeEngine = await _tts.getDefaultEngine;
      if (activeEngine?.toString() != googleEngine) {
        throw Exception('پس از تغییر موتور، سرویس Google TTS هنوز فعال نشده است.');
      }
    }

    Future<void> configureGoogleVoice() async {
      final languageAvailability = await _tts.isLanguageAvailable('fa-IR');
      final language = await _tts.setLanguage('fa-IR');
      _languageResult =
          'Google TTS؛ isLanguageAvailable=$languageAvailability ؛ setLanguage=$language';
      if (isUnsupportedLanguageResult(languageAvailability) ||
          isUnsupportedLanguageResult(language)) {
        throw Exception('زبان فارسی در موتور Google TTS آماده یا پشتیبانی نمی‌شود: $_languageResult');
      }
      await _tts.setSpeechRate(0.46);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
    }

    await configureGoogleVoice();

    // A synthesis error (-3) may be transient. Retry this response, and force
    // Android to rebind Google even when it still reports Google as default.
    // No failure is cached: the next response always gets a fresh attempt.
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        await speak(text);
        return true;
      } catch (error) {
        final isSynthesisError = error.toString().contains('-3');
        if (!isSynthesisError || attempt == 2) rethrow;
        _lastEngineEvent =
            'Google TTS در تلاش ${attempt + 1} خطای -3 داد؛ بازیابی و تلاش مجدد';
        await _tts.stop();
        await Future<void>.delayed(
          Duration(milliseconds: 700 * (attempt + 1)),
        );
        // Force a service rebind even if getDefaultEngine still reports Google.
        final rebindResult = await _tts.setEngine(googleEngine);
        if (rebindResult == -1) {
          throw Exception('بازیابی اتصال موتور Google TTS ناموفق بود.');
        }
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        final reboundEngine = await _tts.getDefaultEngine;
        if (reboundEngine?.toString() != googleEngine) {
          throw Exception('پس از بازیابی، موتور Google TTS فعال نشد.');
        }
        await configureGoogleVoice();
      }
    }
    return false;
  }

  Future<void> _speakWithGoogleOfflineVoice(String text) async {
    const engineId = 'com.google.android.tts';
    final engines = await _tts.getEngines;
    if (engines is! List ||
        !engines.any((engine) => engine.toString() == engineId)) {
      throw StateError('موتور Google Android TTS نصب نیست.');
    }
    if ((await _tts.getDefaultEngine)?.toString() != engineId) {
      final result = await _tts.setEngine(engineId);
      if (result == -1) throw StateError('فعال‌سازی Google Android TTS ناموفق بود.');
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }
    final voices = await _tts.getVoices;
    if (voices is! List) {
      throw StateError('فهرست صداهای آفلاین Google قابل بررسی نیست.');
    }
    Map<String, String>? offlinePersian;
    for (final item in voices) {
      if (item is! Map) continue;
      final locale = (item['locale'] ?? '').toString().toLowerCase().replaceAll('_', '-');
      final networkRequired = item['network_required'] ?? item['networkRequired'];
      if ((locale == 'fa-ir' || locale == 'fa') && networkRequired == false) {
        final name = item['name']?.toString();
        final voiceLocale = item['locale']?.toString();
        if (name != null && voiceLocale != null) {
          offlinePersian = <String, String>{'name': name, 'locale': voiceLocale};
          break;
        }
      }
    }
    if (offlinePersian == null) {
      throw StateError('صدای فارسی آفلاین Google روی دستگاه نصب نیست؛ برای حفظ آفلاین بودن از آن عبور کردم.');
    }
    await _tts.setVoice(offlinePersian);
    await _speakWithGoogleTts(text);
  }

  /// Strictly local TTS for offline learning sessions. This deliberately
  /// skips Android Google TTS because its voice data may need network access.
  Future<bool> speakOfflineOnly(String text) async {
    if (text.trim().isEmpty) return true;
    final selected = _localVoices.selectedVoiceId;
    if (await _localVoices.isInstalled(selected)) {
      try {
        _ttsStatus = 'گفتار کاملاً محلی با صدای ${_localVoices.selectedVoiceName}';
        await _localVoices.speak(text);
        _lastEngineEvent = 'پخش آفلاین Sherpa-ONNX/Piper تأیید شد';
        return true;
      } catch (error) {
        _ttsStatus = 'صدای محلی انتخاب‌شده ناموفق بود: $error';
      }
    }
    if (selected != 'amir' && await _localVoices.isInstalled('amir')) {
      try {
        await _localVoices.selectVoice('amir');
        _ttsStatus = 'در حال استفاده از صدای محلی Amir؛ بدون موتور ابری/سیستمی';
        await _localVoices.speak(text);
        _lastEngineEvent = 'پخش آفلاین Amir تأیید شد';
        return true;
      } catch (error) {
        _ttsStatus = 'صدای محلی Amir ناموفق بود: $error';
      } finally {
        await _localVoices.selectVoice(selected);
      }
    }
    _ttsStatus = 'صدای محلی نصب‌شده پیدا نشد؛ پاسخ فقط متنی باقی ماند تا اتصال شبکه لازم نشود.';
    _lastEngineEvent = 'گفتار آفلاین در دسترس نیست؛ هیچ موتور سیستمی/ابری فراخوانی نشد';
    return false;
  }

  /// Runs the documented local -> Google -> Amir fallback order.
  /// Exposed for deterministic tests without an Android TTS engine.
  @visibleForTesting
  static Future<String> runSpeechFallbackSequence({
    required Future<void> Function() preferredLocal,
    required Future<void> Function() google,
    required Future<void> Function() amir,
    required void Function(String stage, Object error) onFailure,
  }) async {
    try {
      await preferredLocal();
      return 'local';
    } catch (error) {
      onFailure('local', error);
    }
    try {
      await google();
      return 'google';
    } catch (error) {
      onFailure('google', error);
    }
    try {
      await amir();
      return 'amir';
    } catch (error) {
      onFailure('amir', error);
    }
    return 'none';
  }

  /// Ganji (the default local voice) first, on-device Google TTS second,
  /// and the separately downloadable Amir voice as the final local fallback.
  /// Text conversation remains available if all three speech paths fail.
  Future<bool> speakWithFallback(String text) async {
    if (text.trim().isEmpty) return true;
    final failures = <String>[];
    final result = await runSpeechFallbackSequence(
      preferredLocal: () async {
        if (!await _localVoices.isInstalled(_localVoices.selectedVoiceId)) {
          throw Exception('مدل صدای محلی ${_localVoices.selectedVoiceName} نصب نیست.');
        }
        _ttsStatus = 'در حال گفتار آفلاین فارسی با صدای ${_localVoices.selectedVoiceName}';
        await _localVoices.speak(text);
      },
      google: () async {
        _ttsStatus = 'صدای محلی ناموفق بود؛ در حال انتقال به Google TTS';
        await initialize();
        await _speakWithGoogleTts(text);
      },
      amir: () async {
        if (!await _localVoices.isInstalled('amir')) {
          throw Exception('مدل صدای محلی Amir نصب نیست؛ برای استفاده باید یک‌بار دانلود شود.');
        }
        final previousVoice = _localVoices.selectedVoiceId;
        try {
          await _localVoices.selectVoice('amir');
          _ttsStatus = 'Google TTS ناموفق بود؛ در حال استفاده از صدای محلی Amir';
          await _localVoices.speak(text);
        } finally {
          if (previousVoice != 'amir') {
            await _localVoices.selectVoice(previousVoice);
          }
        }
      },
      onFailure: (stage, error) {
        failures.add('$stage: $error');
      },
    );

    switch (result) {
      case 'local':
        _ttsStatus = 'گفتار آفلاین با صدای ${_localVoices.selectedVoiceName} کامل شد';
        _lastEngineEvent = 'پخش محلی Sherpa-ONNX تأیید شد';
        return true;
      case 'google':
        _ttsStatus = 'پخش با موتور Google TTS موفق بود';
        _lastEngineEvent = 'سوییچ از صدای محلی به Google TTS تأیید شد';
        return true;
      case 'amir':
        _ttsStatus = 'پخش با صدای محلی Amir موفق بود';
        _lastEngineEvent = 'پس از شکست Ganji و Google، پخش Amir تأیید شد';
        return true;
      default:
        _ttsStatus = 'صدای Ganji، Google TTS و Amir همگی ناموفق بودند؛ مکالمه متنی ادامه می‌یابد. ${failures.join(' ؛ ')}';
        _lastEngineEvent = 'هر سه مسیر صدای محلی و Google TTS ناموفق شدند';
        return false;
    }
  }


  /// Uses the user's live priority policy. Unsupported or missing engines are
  /// skipped; cloud speech is never attempted unless explicitly permitted.
  Future<bool> speakWithPriorityPolicy(
    String text, {
    required List<String> priority,
    required bool allowCloud,
    bool localOnly = false,
  }) async {
    if (text.trim().isEmpty) return true;
    final previousVoice = _localVoices.selectedVoiceId;
    final failures = <String>[];
    try {
      for (final engine in priority) {
        try {
          switch (engine) {
            case 'android_google':
              if (localOnly) {
                await initialize();
                await _speakWithGoogleOfflineVoice(text);
              } else {
                await initialize();
                await _speakWithGoogleTts(text);
              }
              _ttsStatus = 'گفتار با Google Android TTS موفق بود';
              _lastEngineEvent = 'انتخاب موتور براساس اولویت تنظیم‌شده';
              return true;
            case 'ganji':
            case 'amir':
            case 'gyro':
              if (!await _localVoices.isInstalled(engine)) {
                throw StateError('مدل صدای ' + engine + ' نصب نیست.');
              }
              if (_localVoices.selectedVoiceId != engine) {
                await _localVoices.selectVoice(engine);
              }
              _ttsStatus = 'گفتار آفلاین با صدای ' + engine + '؛ مطابق اولویت کاربر';
              await _localVoices.speak(text);
              _lastEngineEvent = 'پخش محلی Sherpa-ONNX با ' + engine + ' تأیید شد';
              return true;
            case 'balochi_sherpa':
              throw StateError('مدل گفتار مکرانی هنوز نصب و اعتبارسنجی نشده است.');
            case 'cloud':
              if (localOnly || !allowCloud) {
                throw StateError('موتور ابری طبق سیاست فعلی غیرفعال است.');
              }
              await _speakCloud(text);
              _ttsStatus = 'گفتار ابری با اجازه تنظیمات فعال شد';
              _lastEngineEvent = 'Cloud TTS صریحاً توسط کاربر مجاز شده بود';
              return true;
            case 'text':
              _ttsStatus = 'موتور صوتی دیگری در دسترس نیست؛ پاسخ متنی حفظ شد.';
              _lastEngineEvent = 'fallback نهایی فقط متن';
              return false;
            default:
              failures.add(engine + ': موتور ناشناخته');
          }
        } catch (error) {
          failures.add(engine + ': ' + error.toString());
        }
      }
      _ttsStatus = 'هیچ موتور گفتار انتخاب‌شده‌ای در دسترس نبود؛ متن ادامه دارد. ' +
          failures.join(' ؛ ');
      _lastEngineEvent = 'تمام موتورهای اولویت‌بندی‌شده ناموفق بودند';
      return false;
    } finally {
      if (_localVoices.selectedVoiceId != previousVoice) {
        await _localVoices.selectVoice(previousVoice);
      }
    }
  }

  Future<void> startListening() async {
    if (!await _recorder.hasPermission()) {
      throw Exception('اجازه دسترسی به میکروفون داده نشده است');
    }
    final directory = await getTemporaryDirectory();
    _recordingPath = '${directory.path}/michael-${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(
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
      await _recorder.cancel();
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
    final path = await _recorder.stop();
    final filePath = path ?? _recordingPath;
    _recordingPath = null;
    if (filePath == null) throw Exception('فایل صوتی ساخته نشد');
    final file = File(filePath);
    try {
      final bytes = await file.readAsBytes();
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
    _setSpeaking(false);
    await _tts.stop();
    await _tonePlayer.stop();
    await _localVoices.stop();
  }

  Future<void> dispose() async {
    _setSpeaking(false);
    await _recorder.dispose();
    await _tts.stop();
    await _tonePlayer.dispose();
    await _localVoices.dispose();
    await _voiceTone.dispose();
    speakingNotifier.dispose();
  }
}
