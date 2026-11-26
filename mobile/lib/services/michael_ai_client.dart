import 'dart:convert';

import 'package:http/http.dart' as http;

class MichaelAiClient {
  MichaelAiClient({
    this.baseUrl = const String.fromEnvironment(
      'MICHAEL_API_BASE_URL',
      defaultValue: 'https://bot-michael-ahdehwari.vercel.app',
    ),
  });

  final String baseUrl;

  Future<String> ask(String message, {List<Map<String, String>> history = const []}) async {
    final response = await http
        .post(
          Uri.parse('$baseUrl/api/chat'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'message': message, 'history': history}),
        )
        .timeout(const Duration(seconds: 35));

    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw Exception(payload['error'] ?? 'ارتباط با هوش مصنوعی برقرار نشد');
    }
    return (payload['answer'] as String?) ?? '';
  }
}
