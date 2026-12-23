import 'package:shared_preferences/shared_preferences.dart';

/// Core personality preferences, independent of model and plugin selection.
class MichaelPersonalityProfile {
  final String name;
  final String tone;
  final String detail;
  final double warmth;
  final double creativity;

  const MichaelPersonalityProfile({
    this.name = 'مایکل',
    this.tone = 'طبیعی',
    this.detail = 'متوسط',
    this.warmth = 0.7,
    this.creativity = 0.5,
  });

  static const tones = ['طبیعی', 'رسمی', 'دوستانه', 'فنی'];
  static const details = ['کوتاه', 'متوسط', 'مفصل'];
  static const _prefix = 'michael.personality.v1.';

  static Future<MichaelPersonalityProfile> load() async {
    final p = await SharedPreferences.getInstance();
    final tone = p.getString('${_prefix}tone');
    final detail = p.getString('${_prefix}detail');
    return MichaelPersonalityProfile(
      name: p.getString('${_prefix}name') ?? 'مایکل',
      tone: tones.contains(tone) ? tone! : 'طبیعی',
      detail: details.contains(detail) ? detail! : 'متوسط',
      warmth: (p.getDouble('${_prefix}warmth') ?? 0.7).clamp(0.0, 1.0).toDouble(),
      creativity: (p.getDouble('${_prefix}creativity') ?? 0.5).clamp(0.0, 1.0).toDouble(),
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    final results = await Future.wait([
      p.setString('${_prefix}name', name),
      p.setString('${_prefix}tone', tone),
      p.setString('${_prefix}detail', detail),
      p.setDouble('${_prefix}warmth', warmth),
      p.setDouble('${_prefix}creativity', creativity),
    ]);
    if (results.any((ok) => !ok)) throw StateError('ذخیره تنظیمات ناموفق بود');
  }

  String get prompt => '''
تنظیمات شخصیت انتخاب‌شده توسط کاربر:
نام: $name
لحن: $tone
جزئیات پاسخ: $detail
گرمی لحن: ${(warmth * 100).round()} از 100
خلاقیت: ${(creativity * 100).round()} از 100
این ترجیحات سبک پاسخ را تعیین می‌کنند و جایگزین قواعد صداقت و ایمنی نیستند.
''';
}
