import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// User-editable engine policy. This stores preferences only; an engine is
/// selected only when its runtime is registered and reports itself available.
class MichaelRuntimePolicy {
  MichaelRuntimePolicy({
    required List<String> llmPriority,
    required List<String> ttsPriority,
    required List<String> asrPriority,
    required this.allowCloud,
    required this.strictOffline,
    required this.maxConcurrentHeavyEngines,
    this.schemaVersion = currentSchemaVersion,
  })  : llmPriority = _normalize(llmPriority, supportedLlm),
        ttsPriority = _normalize(ttsPriority, supportedTts),
        asrPriority = _normalize(asrPriority, supportedAsr) {
    if (schemaVersion != currentSchemaVersion) {
      throw const FormatException('نسخه تنظیمات موتورهای مایکل پشتیبانی نمی‌شود.');
    }
    if (strictOffline && allowCloud) {
      throw const FormatException('در حالت آفلاین سخت‌گیرانه، موتور ابری نمی‌تواند فعال باشد.');
    }
    if (maxConcurrentHeavyEngines < 1 || maxConcurrentHeavyEngines > 2) {
      throw const FormatException('حداکثر تعداد موتورهای سنگین باید ۱ یا ۲ باشد.');
    }
  }

  static const int currentSchemaVersion = 1;
  static const String storageKey = 'michael.runtime.policy.v1';

  static const supportedLlm = <String>['local', 'cloud', 'text'];
  static const supportedTts = <String>[
    'android_google',
    'ganji',
    'amir',
    'gyro',
    'balochi_sherpa',
    'cloud',
    'text',
  ];
  static const supportedAsr = <String>[
    'android',
    'sherpa_onnx',
    'cloud',
    'text',
  ];

  final List<String> llmPriority;
  final List<String> ttsPriority;
  final List<String> asrPriority;
  final bool allowCloud;
  final bool strictOffline;
  final int maxConcurrentHeavyEngines;
  final int schemaVersion;

  factory MichaelRuntimePolicy.defaults() => MichaelRuntimePolicy(
        llmPriority: const ['local', 'cloud', 'text'],
        ttsPriority: const [
          'android_google',
          'ganji',
          'amir',
          'gyro',
          'balochi_sherpa',
          'text',
        ],
        asrPriority: const ['android', 'sherpa_onnx', 'text'],
        allowCloud: false,
        strictOffline: true,
        maxConcurrentHeavyEngines: 1,
      );

  factory MichaelRuntimePolicy.fromJson(Map<String, dynamic> json) {
    List<String> readList(String key, List<String> fallback) {
      final value = json[key];
      if (value == null) return fallback;
      if (value is! List || value.any((item) => item is! String)) {
        throw FormatException('فهرست اولویت $key معتبر نیست.');
      }
      return value.cast<String>();
    }

    final cloud = json['allowCloud'];
    final offline = json['strictOffline'];
    final concurrent = json['maxConcurrentHeavyEngines'];
    final version = json['schemaVersion'];
    if ((cloud != null && cloud is! bool) ||
        (offline != null && offline is! bool) ||
        (concurrent != null && concurrent is! int) ||
        (version != null && version is! int)) {
      throw const FormatException('ساختار سیاست موتورهای مایکل معتبر نیست.');
    }
    return MichaelRuntimePolicy(
      llmPriority: readList('llmPriority', MichaelRuntimePolicy.defaults().llmPriority),
      ttsPriority: readList('ttsPriority', MichaelRuntimePolicy.defaults().ttsPriority),
      asrPriority: readList('asrPriority', MichaelRuntimePolicy.defaults().asrPriority),
      allowCloud: cloud as bool? ?? false,
      strictOffline: offline as bool? ?? true,
      maxConcurrentHeavyEngines: concurrent as int? ?? 1,
      schemaVersion: version as int? ?? currentSchemaVersion,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'schemaVersion': schemaVersion,
        'llmPriority': llmPriority,
        'ttsPriority': ttsPriority,
        'asrPriority': asrPriority,
        'allowCloud': allowCloud,
        'strictOffline': strictOffline,
        'maxConcurrentHeavyEngines': maxConcurrentHeavyEngines,
      };

  MichaelRuntimePolicy copyWith({
    List<String>? llmPriority,
    List<String>? ttsPriority,
    List<String>? asrPriority,
    bool? allowCloud,
    bool? strictOffline,
    int? maxConcurrentHeavyEngines,
  }) =>
      MichaelRuntimePolicy(
        llmPriority: llmPriority ?? this.llmPriority,
        ttsPriority: ttsPriority ?? this.ttsPriority,
        asrPriority: asrPriority ?? this.asrPriority,
        allowCloud: allowCloud ?? this.allowCloud,
        strictOffline: strictOffline ?? this.strictOffline,
        maxConcurrentHeavyEngines:
            maxConcurrentHeavyEngines ?? this.maxConcurrentHeavyEngines,
      );

  static List<String> _normalize(List<String> values, List<String> allowed) {
    if (values.isEmpty || values.length > allowed.length ||
        values.toSet().length != values.length ||
        values.any((value) => !allowed.contains(value))) {
      throw const FormatException('فهرست موتورهای انتخاب‌شده نامعتبر است.');
    }
    // Keep every supported choice represented so future installed engines can
    // be enabled by configuration without changing the host UI.
    return List.unmodifiable(<String>[
      ...values,
      ...allowed.where((item) => !values.contains(item)),
    ]);
  }
}

class MichaelRuntimePolicyStore {
  MichaelRuntimePolicyStore({SharedPreferences? preferences})
      : _providedPreferences = preferences;

  final SharedPreferences? _providedPreferences;
  MichaelRuntimePolicy? _cached;

  Future<SharedPreferences> get _preferences async {
    final provided = _providedPreferences;
    if (provided != null) return provided;
    return await SharedPreferences.getInstance();
  }

  Future<MichaelRuntimePolicy> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    final prefs = await _preferences;
    final encoded = prefs.getString(MichaelRuntimePolicy.storageKey);
    if (encoded == null) {
      _cached = MichaelRuntimePolicy.defaults();
      return _cached!;
    }
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('تنظیمات موتورهای مایکل ساختار معتبری ندارند.');
      }
      _cached = MichaelRuntimePolicy.fromJson(decoded);
    } catch (_) {
      // Fail closed: corrupt policy never silently enables cloud.
      _cached = MichaelRuntimePolicy.defaults();
    }
    return _cached!;
  }

  Future<void> save(MichaelRuntimePolicy policy) async {
    final prefs = await _preferences;
    final ok = await prefs.setString(
      MichaelRuntimePolicy.storageKey,
      jsonEncode(policy.toJson()),
    );
    if (!ok) throw StateError('ذخیره تنظیمات موتورهای مایکل ناموفق بود.');
    _cached = policy;
  }

  Future<void> reset() async {
    final prefs = await _preferences;
    await prefs.remove(MichaelRuntimePolicy.storageKey);
    _cached = MichaelRuntimePolicy.defaults();
  }
}
