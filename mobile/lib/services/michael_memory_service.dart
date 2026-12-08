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
  bool _verified = false;

  List<String> get memories => List.unmodifiable(_memories);
  // A saved key is not proof that the server accepted it or that sync worked.
  bool get hasSavedKey => _ownerKey.isNotEmpty;
  bool get isConnected => _verified && _ownerKey.isNotEmpty;

  Future<void> initialize() async {
    _ownerKey = await _secureStorage.read(key: _keyName) ?? '';
    _verified = false;
    if (_ownerKey.isNotEmpty) {
      // Do not swallow this error: the UI must not report a false connection.
      await load();
    }
  }

  Future<void> connect(String key) async {
    final cleaned = key.trim();
    if (cleaned.isEmpty) throw Exception('کد دسترسی حافظه را وارد کن.');
    // Validate against the existing Supabase function before storing the key.
    final loaded = await _loadWithKey(cleaned);
    await _secureStorage.write(key: _keyName, value: cleaned);
    _ownerKey = cleaned;
    _memories = loaded;
    _verified = true;
  }

  Future<void> load() async {
    if (_ownerKey.isEmpty) throw Exception('کد دسترسی حافظه تنظیم نشده است.');
    // A previous successful sync must not make a failed retry look connected.
    _verified = false;
    try {
      final loaded = await _loadWithKey(_ownerKey);
      _memories = loaded;
      _verified = true;
    } catch (_) {
      _verified = false;
      rethrow;
    }
  }

  Future<List<String>> _loadWithKey(String key) async {
    final response = await http.get(Uri.parse(_endpoint),
      headers: {'x-michael-owner-key': key})
      .timeout(const Duration(seconds: 20));
    final data = _decode(response);
    // The Edge Function returns updatedAt: null when the owner row is absent.
    // Do not interpret a missing database row as a valid, empty memory store.
    if (data['updatedAt'] == null) {
      throw Exception('رکورد اصلی حافظه در پایگاه داده پیدا نشد؛ برای جلوگیری از نمایش حافظه خالی، اتصال تأیید نشد.');
    }
    if (data['memories'] is! List) {
      throw Exception('پاسخ سرور حافظه ساختار معتبری ندارد؛ همگام‌سازی تأیید نشد.');
    }
    return (data['memories'] as List).whereType<String>()
      .map((e) => e.trim()).where((e) => e.isNotEmpty).take(40).toList();
  }

  Future<bool> remember(String text) async {
    final value = text.trim();
    if (!isConnected || value.isEmpty) return false;
    if (_memories.any((e) => e.toLowerCase() == value.toLowerCase())) return true;
    final boundedValue = value.length > 500 ? value.substring(0, 500) : value;
    final next = [..._memories, boundedValue];
    final bounded = next.length > 40 ? next.sublist(next.length - 40) : next;
    try {
      final response = await http.post(Uri.parse(_endpoint),
        headers: {'Content-Type': 'application/json', 'x-michael-owner-key': _ownerKey},
        body: jsonEncode({'memories': bounded}))
        .timeout(const Duration(seconds: 20));
      final data = _decode(response);
      if (data['saved'] != true) {
        throw Exception('سرور ذخیره حافظه را تأیید نکرد؛ اطلاعات محلی به‌روزرسانی نشد.');
      }
      _memories = bounded;
      return true;
    } catch (_) {
      // Keep the last known memories in memory, but stop presenting the
      // connection as healthy until a fresh GET verifies it again.
      _verified = false;
      rethrow;
    }
  }

  Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {}
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = data['error']?.toString();
      final detail = data['detail']?.toString();
      final status = data['status']?.toString();
      final parts = <String>[
        if (message != null && message.isNotEmpty) message,
        if (status != null && status.isNotEmpty) 'کد داخلی: $status',
        if (detail != null && detail.isNotEmpty) 'جزئیات: $detail',
      ];
      throw Exception(parts.isNotEmpty
        ? '${response.statusCode}: ${parts.join(' | ')}'
        : 'خطای سرور حافظه: HTTP ${response.statusCode}');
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