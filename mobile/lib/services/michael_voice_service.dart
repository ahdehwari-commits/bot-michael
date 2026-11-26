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
      defaultValue: 'https://bot-michael-ahdehwari.vercel.app',
    ),
  });

  final String baseUrl;
  final AudioRecorder _recorder = AudioRecorder();
  final FlutterTts _tts = FlutterTts();
  String? _recordingPath;
  Future<void>? _initialization;

  // On Android, flutter_tts uses the system TextToSpeech service. When
  // AvaCore is selected as the phone's preferred TTS engine, Persian speech
  // from Michael is routed through AvaCore automatically. No cloud TTS is used.
  Future<void> initialize() {
    return _initialization ??= _configureSpeech();
  }

  Future<void> _configureSpeech() async {
    await _tts.setLanguage('fa-IR');
    await _tts.setSpeechRate(0.48);
    await _tts.setPitch(1.0);
    await _tts.awaitSpeakCompletion(true);
  }

  Future<void> startListening() async {
    if (!await _recorder.hasPermission()) {
      throw Exception('اجازه دسترسی به میکروفون داده نشده است');
    }
    final directory = await getTemporaryDirectory();
    _recordingPath =
        '${directory.path}/michael-${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        sampleRate: 16000,
        numChannels: 1,
        bitRate: 64000,
      ),
      path: _recordingPath!,
    );
  }

  Future<String> stopAndTranscribe() async {
    final path = await _recorder.stop();
    final filePath = path ?? _recordingPath;
    _recordingPath = null;
    if (filePath == null) throw Exception('فایل صوتی ساخته نشد');

    final file = File(filePath);
    try {
      final bytes = await file.readAsBytes();
      final response = await http
          .post(
            Uri.parse('$baseUrl/api/transcribe'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'mimeType': 'audio/mp4',
              'audioBase64': base64Encode(bytes),
            }),
          )
          .timeout(const Duration(seconds: 45));

      final payload = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200) {
        throw Exception(payload['error'] ?? 'تشخیص گفتار ناموفق بود');
      }
      return (payload['text'] as String?)?.trim() ?? '';
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    await initialize();
    await _tts.speak(text);
  }

  Future<void> stopSpeaking() => _tts.stop();

  Future<void> dispose() async {
    await _recorder.dispose();
    await _tts.stop();
  }
}
