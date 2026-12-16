import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

/// Continuous wake-word listener. Android uses a native microphone
/// foreground service so recognition can continue with the display off.
/// Other platforms retain the existing speech_to_text implementation.
class MichaelContinuousVoiceService {
  static const MethodChannel _wakeMethods =
      MethodChannel('com.michael.robot/wake_service');
  static const EventChannel _wakeEvents =
      EventChannel('com.michael.robot/wake_events');

  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _initialized = false;
  bool _disposed = false;
  bool _androidListening = false;
  String _localeId = 'fa_IR';
  StreamSubscription<dynamic>? _androidEvents;
  void Function(String words, bool isFinal)? _androidResult;
  void Function(String status)? _onStatus;
  void Function(String error)? _onError;

  String get localeId => _localeId;
  bool get isListening =>
      Platform.isAndroid ? _androidListening : _speech.isListening;

  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String error) onError,
  }) async {
    if (_disposed) return false;
    _onStatus = onStatus;
    _onError = onError;

    if (Platform.isAndroid) {
      if (_initialized) return true;
      _androidEvents ??= _wakeEvents.receiveBroadcastStream().listen(
        (dynamic event) {
          if (event is! Map) return;
          final type = event['type']?.toString();
          if (type == 'result') {
            final words = event['words']?.toString() ?? '';
            final isFinal = event['isFinal'] == true;
            if (words.isNotEmpty) _androidResult?.call(words, isFinal);
          } else if (type == 'status') {
            final status = event['status']?.toString() ?? '';
            _androidListening = status == 'listening' || status == 'ready';
            _onStatus?.call(status);
          } else if (type == 'error') {
            _androidListening = false;
            _onError?.call(event['message']?.toString() ?? 'خطای تشخیص گفتار اندروید');
          }
        },
        onError: (Object error) {
          _androidListening = false;
          _onError?.call(error.toString());
        },
      );
      try {
        _initialized =
            await _wakeMethods.invokeMethod<bool>('isAvailable') ?? false;
      } on PlatformException catch (error) {
        _onError?.call(error.message ?? error.code);
        _initialized = false;
      }
      return _initialized;
    }

    if (_initialized) return true;
    _initialized = await _speech.initialize(
      onStatus: onStatus,
      onError: (error) => onError(error.errorMsg),
      debugLogging: false,
    );
    if (!_initialized) return false;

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
    if (_disposed || !_initialized || isListening) return;
    if (Platform.isAndroid) {
      _androidResult = onResult;
      await _wakeMethods.invokeMethod<void>('start');
      _androidListening = true;
      _onStatus?.call('listening');
      return;
    }
    await _speech.listen(
      localeId: _localeId,
      listenFor: const Duration(seconds: 50),
      pauseFor: const Duration(seconds: 3),
      partialResults: true,
      cancelOnError: false,
      listenMode: stt.ListenMode.dictation,
      onResult: (result) => onResult(result.recognizedWords, result.finalResult),
    );
  }

  Future<void> stop() async {
    if (Platform.isAndroid) {
      try {
        await _wakeMethods.invokeMethod<void>('stop');
      } finally {
        _androidListening = false;
        _onStatus?.call('done');
      }
      return;
    }
    if (_speech.isListening) await _speech.stop();
  }

  Future<void> cancel() async {
    if (Platform.isAndroid) {
      await stop();
      return;
    }
    if (_speech.isListening) await _speech.cancel();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await cancel();
    await _androidEvents?.cancel();
    _androidEvents = null;
  }
}
