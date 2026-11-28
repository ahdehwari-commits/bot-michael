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
      onError: (error) => onError(error.errorMsg),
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
  }) async {
    if (_disposed || !_initialized || _speech.isListening) return;
    await _speech.listen(
      localeId: _localeId,
      listenFor: const Duration(seconds: 50),
      pauseFor: const Duration(seconds: 5),
      partialResults: true,
      cancelOnError: false,
      listenMode: stt.ListenMode.dictation,
      onResult: (result) => onResult(result.recognizedWords, result.finalResult),
    );
  }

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
