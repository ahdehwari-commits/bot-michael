import 'dart:convert';

import 'package:http/http.dart' as http;

class MichaelAiClient {
  MichaelAiClient({
    this.baseUrl = const String.fromEnvironment(
      'MICHAEL_API_BASE_URL',
      defaultValue: 'https://bot-michael-ilh8g5koj-ahdehwari.vercel.app',
    ),
  });

  final String baseUrl;

  Future<String> ask(String message, {List<Map<String, String>> history = const [], List<String> memories = const []}) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api/chat'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'message': message, 'history': history, 'memories': memories}),
    ).timeout(const Duration(seconds: 35));

    Map<String, dynamic> payload = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) payload = decoded;
    } catch (_) {}

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw Exception('دسترسی سرور مایکل رد شد؛ نشانی سرویس یا تنظیمات دسترسی Vercel را بررسی کنید.');
    }
    if (response.statusCode != 200) {
      throw Exception(payload['error'] ?? 'ارتباط با هوش مصنوعی برقرار نشد (کد ${response.statusCode})');
    }
    return (payload['answer'] as String?) ?? '';
  }
}
