import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart' as stt;

/// Foreground, always-ready wake-word listener for the Android app.
/// Android's speech recognizer may stop after silence or a system interruption;
/// status/error callbacks let the owner restart listening while the session is on.
class MichaelContinuousVoiceService {
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _initialized = false;
  bool _disposed = false;
  String _localeId = 'fa_IR';
  String? _offlineBalochiLocaleId;
  String _lastOfflineBalochiText = '';
  Completer<String>? _offlineBalochiResult;
  void Function(String)? _offlineBalochiErrorHandler;

  String get localeId => _localeId;

  bool get isListening => _speech.isListening;

  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String error) onError,
  }) async {
    if (_disposed) return false;
    if (_initialized) return true;
    _initialized = await _speech.initialize(
      onStatus: onStatus,
      onError: (error) {
        _offlineBalochiErrorHandler?.call(error.errorMsg);
        onError(error.errorMsg);
      },
      debugLogging: false,
    );
    if (!_initialized) return false;

    // Use the exact locale identifier reported by Android. Different
    // recognizer versions expose Persian as fa_IR or fa-IR.
    try {
      final availableLocales = await _speech.locales();
      final persian = availableLocales.where((locale) {
        final id = locale.localeId.toLowerCase().replaceAll('_', '-');
        return id == 'fa-ir' || id.startsWith('fa-');
      }).toList();
      if (persian.isNotEmpty) _localeId = persian.first.localeId;
    } catch (_) {
      // Keep the Android-compatible fallback identifier.
    }
    return _initialized;
  }

  Future<void> listen({
    required void Function(String words, bool isFinal) onResult,
    bool onDevice = false,
  }) async {
    if (_disposed || !_initialized || _speech.isListening) return;
    await _speech.listen(
      localeId: _localeId,
      onDevice: onDevice,
      listenFor: const Duration(seconds: 50),
      pauseFor: const Duration(seconds: 3),
      partialResults: true,
      cancelOnError: false,
      listenMode: stt.ListenMode.dictation,
      onResult: (result) => onResult(result.recognizedWords, result.finalResult),
    );
  }


  /// Finds an installed Southern Balochi (Makrani) or generic Balochi locale.
  /// A locale is considered usable only when Android reports it as available;
  /// recognition is still forced to on-device mode in startOfflineBalochiListening.
  static String? findOfflineBalochiLocale(Iterable<String> localeIds) {
    final normalized = localeIds.map((id) => id.trim()).where((id) => id.isNotEmpty).toList();
    String? find(String language) {
      for (final id in normalized) {
        final parts = id.toLowerCase().replaceAll('_', '-').split('-');
        if (parts.isNotEmpty && parts.first == language) return id;
      }
      return null;
    }
    return find('bcc') ?? find('bal');
  }

  /// Starts a strictly on-device Balochi recognition session.
  /// It never falls back to a cloud endpoint. If the phone has no installed
  /// Balochi offline pack, the caller receives an explicit error.
  Future<String> startOfflineBalochiListening({
    required void Function(String words, bool isFinal) onResult,
  }) async {
    if (_disposed) throw StateError('سرویس گفتار بسته شده است.');
    if (!_initialized) {
      final available = await initialize(
        onStatus: (_) {},
        onError: (_) {},
      );
      if (!available) throw StateError('موتور تشخیص گفتار دستگاه در دسترس نیست.');
    }
    if (_speech.isListening) await _speech.stop();
    final availableLocales = await _speech.locales();
    final localeId = findOfflineBalochiLocale(
      availableLocales.map((locale) => locale.localeId),
    );
    if (localeId == null) {
      throw StateError(
        'روی این گوشی بسته تشخیص گفتار آفلاین بلوچی جنوبی (bcc) یا بلوچی (bal) نصب/ارائه نشده است. '
        'هیچ سرویس ابری فراخوانی نشد؛ فعلاً پاسخ را تایپ کن.',
      );
    }
    _offlineBalochiLocaleId = localeId;
    _lastOfflineBalochiText = '';
    _offlineBalochiResult = Completer<String>();
    _offlineBalochiErrorHandler = (message) {
      final completer = _offlineBalochiResult;
      if (completer != null && !completer.isCompleted) {
        completer.completeError(StateError('تشخیص گفتار آفلاین ناموفق بود: $message'));
      }
    };
    try {
      await _speech.listen(
        localeId: localeId,
        onDevice: true,
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(seconds: 5),
        partialResults: true,
        cancelOnError: true,
        listenMode: stt.ListenMode.dictation,
        onResult: (result) {
          _lastOfflineBalochiText = result.recognizedWords.trim();
          onResult(_lastOfflineBalochiText, result.finalResult);
          if (result.finalResult) {
            final completer = _offlineBalochiResult;
            if (completer != null && !completer.isCompleted) {
              completer.complete(_lastOfflineBalochiText);
            }
          }
        },
      );
      if (!_speech.isListening) {
        throw StateError('موتور دستگاه نشست آفلاین را آغاز نکرد؛ احتمالاً بسته زبان روی گوشی نصب نیست.');
      }
      return localeId;
    } catch (_) {
      _offlineBalochiResult = null;
      _offlineBalochiErrorHandler = null;
      rethrow;
    }
  }

  Future<String> stopOfflineBalochiListening() async {
    final completer = _offlineBalochiResult;
    try {
      if (_speech.isListening) await _speech.stop();
      if (completer == null) return _lastOfflineBalochiText;
      try {
        return await completer.future.timeout(const Duration(seconds: 4));
      } on TimeoutException {
        return _lastOfflineBalochiText;
      }
    } finally {
      _offlineBalochiResult = null;
      _offlineBalochiErrorHandler = null;
    }
  }

  Future<void> cancelOfflineBalochiListening() async {
    if (_speech.isListening) await _speech.cancel();
    final completer = _offlineBalochiResult;
    if (completer != null && !completer.isCompleted) {
      completer.complete('');
    }
    _offlineBalochiResult = null;
    _offlineBalochiErrorHandler = null;
    _lastOfflineBalochiText = '';
  }

  String? get offlineBalochiLocaleId => _offlineBalochiLocaleId;

  Future<void> stop() async {
    if (_speech.isListening) await _speech.stop();
  }

  Future<void> cancel() async {
    if (_speech.isListening) await _speech.cancel();
  }

  Future<void> dispose() async {
    _disposed = true;
    await cancel();
  }
}
