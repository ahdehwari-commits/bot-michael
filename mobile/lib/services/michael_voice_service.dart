import 'dart:convert';
import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class MichaelVoiceService {
  MichaelVoiceService({
    this.baseUrl = const String.fromEnvironment(
      'MICHAEL_API_BASE_URL',
      defaultValue: 'https://bot-michael-ecru.vercel.app',
    ),
  });

  final String baseUrl;
  final AudioRecorder _recorder = AudioRecorder();
  final FlutterTts _tts = FlutterTts();
  String? _recordingPath;
  Future<void>? _initialization;
  String _engine = 'نامشخص';
  String _ttsStatus = 'آماده‌سازی نشده';
  String _languageResult = 'بررسی نشده';
  String _lastEngineEvent = 'هنوز رویدادی از موتور دریافت نشده';

  String get engine => _engine;
  String get ttsStatus => _ttsStatus;

  Future<void> initialize() => _initialization ??= _configureSpeech();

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
        _ttsStatus = 'در حال پخش صدا';
      });
      _tts.setCompletionHandler(() {
        _lastEngineEvent = 'رویداد پایان پخش دریافت شد';
        _ttsStatus = 'پخش صدا تمام شد';
      });
      _tts.setCancelHandler(() {
        _lastEngineEvent = 'رویداد لغو پخش دریافت شد';
        _ttsStatus = 'پخش صدا متوقف شد';
      });
      _tts.setErrorHandler((message) {
        _lastEngineEvent = 'رویداد خطای موتور دریافت شد: $message';
        _ttsStatus = 'خطای موتور گفتار: $message';
      });
      _engine = 'موتور گفتار پیش‌فرض اندروید';
      if (Platform.isAndroid) {
        try {
          final engines = await _tts.getEngines;
          final installed = engines is List
              ? engines.map((value) => value.toString()).toList()
              : <String>[];
          const avaCorePackage = 'com.github.opscalehub.avacore';
          if (installed.contains(avaCorePackage)) {
            await _tts.setEngine(avaCorePackage);
            final activeEngine = await _tts.getDefaultEngine;
            if (activeEngine is String && activeEngine.isNotEmpty) {
              _engine = activeEngine;
            }
            if (_engine != avaCorePackage) {
              _ttsStatus =
                  'درخواست انتخاب AvaCore ثبت شد، اما موتور فعال گزارش‌شده $_engine است؛ از موتور فعال سیستم استفاده می‌شود.';
            } else {
              _ttsStatus = 'موتور بومی AvaCore با موفقیت انتخاب و تأیید شد.';
            }
          } else {
            final selected = await _tts.getDefaultEngine;
            if (selected is String && selected.isNotEmpty) _engine = selected;
            _ttsStatus =
                'AvaCore نصب نیست؛ از موتور پیش‌فرض اندروید ($_engine) استفاده می‌شود.';
          }
        } catch (_) {
          // Keep Android's current default if engine enumeration/selection fails.
          try {
            final selected = await _tts.getDefaultEngine;
            if (selected is String && selected.isNotEmpty) _engine = selected;
          } catch (_) {}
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
    await speak('سلام، من مایکل هستم. صدای فارسی من آماده است.');
    await Future<void>.delayed(const Duration(seconds: 5));
    if (_lastEngineEvent == 'در انتظار رویداد تازه از موتور') {
      _ttsStatus = 'درخواست به موتور فرستاده شد، اما طی ۵ ثانیه رویداد شروع پخش دریافت نشد';
    }
    return 'موتور: $_engine\nنتیجه بررسی زبان: $_languageResult\nوضعیت: $_ttsStatus\nرویداد تازه موتور: $_lastEngineEvent';
  }

  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    await initialize();
    try {
      await _tts.stop();
      // On Android, do not await the entire utterance here. Some engine/plugin
      // combinations leave the plugin's speaking flag set while waiting for
      // completion; the next request is then reported as result 0 (busy).
      // Without awaitSpeakCompletion, flutter_tts returns 1 when the request
      // is accepted, and its completion/error callbacks report playback state.
      _ttsStatus = 'در حال ارسال متن فارسی به موتور $_engine';
      // Request Android audio focus so the TTS engine can play through the
      // normal media output path instead of competing with another audio owner.
      final result = await _tts.speak(text, focus: true);
      // flutter_tts returns 1 when the request is accepted. A 0 can mean
      // the plugin already has an active utterance; other values are failures.
      if (result != 1) {
        throw Exception('موتور $_engine درخواست پخش را نپذیرفت (کد: $result).');
      }
      _ttsStatus = 'درخواست پخش با تمرکز صوتی و بلندی ۱۰۰٪ ارسال شد؛ منتظر تأیید شروع صدا';
    } catch (error) {
      _ttsStatus = 'پخش فارسی ناموفق بود: $error';
      rethrow;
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

  Future<void> stopSpeaking() => _tts.stop();

  Future<void> dispose() async {
    await _recorder.dispose();
    await _tts.stop();
  }
}
