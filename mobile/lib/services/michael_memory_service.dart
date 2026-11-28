import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class MichaelMemoryService {
  static const String _endpoint =
      'https://nlzjtxsnjaslxqgtvsib.supabase.co/functions/v1/michael-memory';
  static const String _keyName = 'michael_owner_memory_key_v1';
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  String _ownerKey = '';
  List<String> _memories = [];

  List<String> get memories => List.unmodifiable(_memories);
  bool get isConnected => _ownerKey.isNotEmpty;

  Future<void> initialize() async {
    _ownerKey = await _secureStorage.read(key: _keyName) ?? '';
    if (_ownerKey.isNotEmpty) {
      try { await load(); } catch (_) {}
    }
  }

  Future<void> connect(String key) async {
    final cleaned = key.trim();
    if (cleaned.isEmpty) throw Exception('کد دسترسی حافظه را وارد کن.');
    // Validate against the existing Supabase function before storing the key.
    final loaded = await _loadWithKey(cleaned);
    _ownerKey = cleaned;
    _memories = loaded;
    await _secureStorage.write(key: _keyName, value: cleaned);
  }

  Future<void> load() async {
    if (_ownerKey.isEmpty) throw Exception('کد دسترسی حافظه تنظیم نشده است.');
    _memories = await _loadWithKey(_ownerKey);
  }

  Future<List<String>> _loadWithKey(String key) async {
    final response = await http.get(Uri.parse(_endpoint),
      headers: {'x-michael-owner-key': key})
      .timeout(const Duration(seconds: 20));
    final data = _decode(response);
    return (data['memories'] is List)
      ? (data['memories'] as List).whereType<String>()
          .map((e) => e.trim()).where((e) => e.isNotEmpty).take(40).toList()
      : [];
  }

  Future<bool> remember(String text) async {
    final value = text.trim();
    if (!isConnected || value.isEmpty) return false;
    if (_memories.any((e) => e.toLowerCase() == value.toLowerCase())) return true;
    final boundedValue = value.length > 500 ? value.substring(0, 500) : value;
    final next = [..._memories, boundedValue];
    final bounded = next.length > 40 ? next.sublist(next.length - 40) : next;
    final response = await http.post(Uri.parse(_endpoint),
      headers: {'Content-Type': 'application/json', 'x-michael-owner-key': _ownerKey},
      body: jsonEncode({'memories': bounded}))
      .timeout(const Duration(seconds: 20));
    _decode(response);
    _memories = bounded;
    return true;
  }

  Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {}
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(data['error'] ?? 'خطای حافظه (${response.statusCode})');
    }
    return data;
  }

  static String? extractInstruction(String message) {
    final text = message.replaceAll('\u200c', ' ').trim();
    final suffix = RegExp(r'^(.+?)\s+(?:را|رو)\s+(?:به\s*خاطر|بخاطر)\s*بسپار[.!؟،]*$', caseSensitive: false).firstMatch(text);
    if (suffix != null) return suffix.group(1)?.trim();
    final prefix = RegExp(
      r'(?:به\s*خاطر|بخاطر)\s*بسپار\s*[:：،-]?\s*(.+)|(?:یادت\s*(?:بماند|باشه)|فراموش\s*نکن|ذخیره\s*کن)\s*[:：،-]?\s*(.+)',
      caseSensitive: false,
    ).firstMatch(text);
    return (prefix?.group(1) ?? prefix?.group(2))?.trim();
  }
}
