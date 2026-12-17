import 'package:flutter/material.dart';
import 'services/michael_runtime_policy.dart';

class MichaelControlCenterPage extends StatefulWidget {
  const MichaelControlCenterPage({super.key});
  @override
  State<MichaelControlCenterPage> createState() => _MichaelControlCenterPageState();
}

class _MichaelControlCenterPageState extends State<MichaelControlCenterPage> {
  final MichaelRuntimePolicyStore _store = MichaelRuntimePolicyStore();
  MichaelRuntimePolicy? _policy;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  static const _llmNames = <String, String>{
    'local': 'مدل زبانی آفلاین',
    'cloud': 'مدل زبانی ابری',
    'text': 'پاسخ متنی / بدون موتور',
  };
  static const _ttsNames = <String, String>{
    'android_google': 'Google Android TTS',
    'ganji': 'Ganji فارسی',
    'amir': 'Amir فارسی',
    'gyro': 'Gyro فارسی',
    'balochi_sherpa': 'Sherpa ONNX بلوچی مکرانی',
    'cloud': 'گفتار ابری',
    'text': 'فقط متن',
  };
  static const _asrNames = <String, String>{
    'android': 'تشخیص گفتار اندروید',
    'sherpa_onnx': 'تشخیص گفتار محلی Sherpa',
    'cloud': 'تشخیص گفتار ابری',
    'text': 'ورودی متنی',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final value = await _store.load();
      if (!mounted) return;
      setState(() {
        _policy = value;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'بارگذاری تنظیمات ناموفق بود: $error';
      });
    }
  }

  Future<void> _save(MichaelRuntimePolicy next) async {
    final previous = _policy;
    setState(() {
      _saving = true;
      _policy = next;
      _error = null;
    });
    try {
      await _store.save(next);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _policy = previous;
        _error = 'ذخیره تنظیمات ناموفق بود: $error';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reset() async {
    setState(() => _saving = true);
    try {
      await _store.reset();
      final value = await _store.load();
      if (mounted) setState(() => _policy = value);
    } catch (error) {
      if (mounted) setState(() => _error = 'بازنشانی ناموفق بود: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _prioritySection({
    required String title,
    required String description,
    required List<String> values,
    required Map<String, String> names,
    required ValueChanged<List<String>> onChanged,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(description, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            SizedBox(
              height: values.length * 56,
              child: ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorder: (oldIndex, newIndex) {
                  final next = List<String>.of(values);
                  if (newIndex > oldIndex) newIndex--;
                  final item = next.removeAt(oldIndex);
                  next.insert(newIndex, item);
                  onChanged(next);
                },
                children: [
                  for (var i = 0; i < values.length; i++)
                    ListTile(
                      key: ValueKey('drag:$title:\${values[i]}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        radius: 14,
                        child: Text('\${i + 1}', style: const TextStyle(fontSize: 12)),
                      ),
                      title: Text(names[values[i]] ?? values[i]),
                      trailing: ReorderableDragStartListener(
                        index: i,
                        child: const Icon(Icons.drag_handle),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final policy = _policy;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مرکز کنترل مایکل'),
          actions: [
            IconButton(
              tooltip: 'بازنشانی تنظیمات',
              onPressed: _saving || _loading ? null : _reset,
              icon: const Icon(Icons.restart_alt),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : policy == null
                ? Center(child: Text(_error ?? 'تنظیمات در دسترس نیست.'))
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.tune, color: Color(0xFF62D7C4)),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text('تنظیمات پایدار و مستقل از APK',
                                        style: Theme.of(context).textTheme.titleMedium),
                                  ),
                                  if (_saving)
                                    const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'اولویت‌ها روی همین دستگاه ذخیره می‌شوند. با کشیدن هر موتور، ترتیب دلخواهت را تعیین کن. موتور فقط وقتی اجرا می‌شود که runtime و مدل لازم واقعاً نصب و ثبت شده باشند.',
                              ),
                            ],
                          ),
                        ),
                      ),
                      SwitchListTile(
                        title: const Text('حالت آفلاین سخت‌گیرانه'),
                        subtitle: const Text('در مسیرهای متصل‌شده، درخواست چت و ارسال صدای ضبط‌شده به سرور مسدود می‌شود؛ تشخیص بیدارباش فقط با حالت on-device اجرا می‌شود. اگر موتور محلی آماده نباشد، پاسخ متنی حفظ می‌شود.'),
                        value: policy.strictOffline,
                        onChanged: _saving
                            ? null
                            : (value) => _save(policy.copyWith(
                                  strictOffline: value,
                                  allowCloud: value ? false : policy.allowCloud,
                                )),
                      ),
                      SwitchListTile(
                        title: const Text('اجازه استفاده از گفتار ابری'),
                        subtitle: const Text('برای چت، تشخیص گفتار ضبط‌شده و TTS؛ فعال‌سازی ممکن است اینترنت یا سهمیه مصرف کند. هیچ مسیر ابری بدون اجازه صریح اجرا نمی‌شود.'),
                        value: policy.allowCloud,
                        onChanged: _saving
                            ? null
                            : (value) => _save(policy.copyWith(
                                  allowCloud: value,
                                  strictOffline: value ? false : policy.strictOffline,
                                )),
                      ),
                      const SizedBox(height: 8),
                      _prioritySection(
                        title: 'اولویت موتورهای زبانی',
                        description: 'اولویت اول در بالا قرار می‌گیرد.',
                        values: policy.llmPriority,
                        names: _llmNames,
                        onChanged: (value) => _save(policy.copyWith(llmPriority: value)),
                      ),
                      _prioritySection(
                        title: 'اولویت موتورهای گفتار (TTS)',
                        description: 'صدای فارسی و بلوچی مستقل قابل اولویت‌بندی هستند.',
                        values: policy.ttsPriority,
                        names: _ttsNames,
                        onChanged: (value) => _save(policy.copyWith(ttsPriority: value)),
                      ),
                      _prioritySection(
                        title: 'اولویت تشخیص گفتار (ASR)',
                        description: 'ورودی متنی آخرین مسیر جایگزین است.',
                        values: policy.asrPriority,
                        names: _asrNames,
                        onChanged: (value) => _save(policy.copyWith(asrPriority: value)),
                      ),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('مدیریت حافظه', style: Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 8),
                              const Text('برای گوشی‌های محدود، هم‌زمان فقط یک موتور سنگین بارگذاری شود.'),
                              SegmentedButton<int>(
                                segments: const [
                                  ButtonSegment(value: 1, label: Text('۱ موتور')),
                                  ButtonSegment(value: 2, label: Text('۲ موتور')),
                                ],
                                selected: {policy.maxConcurrentHeavyEngines},
                                onSelectionChanged: _saving
                                    ? null
                                    : (values) => _save(policy.copyWith(
                                          maxConcurrentHeavyEngines: values.first,
                                        )),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent)),
                        ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'اولویت TTS در مکالمه اصلی به این سیاست متصل شده است. اولویت LLM بین مسیر ابری مجاز و متن اعمال می‌شود؛ موتور محلی هنوز ثبت نشده است. اولویت ASR برای انتخاب تشخیص on-device در شنونده بیدارباش و اجازه/عدم اجازه ارسال ضبط به cloud اعمال می‌شود؛ موتور Sherpa ASR و تبدیل آفلاین فایل ضبط‌شده هنوز متصل نیستند. سقف موتورهای هم‌زمان فعلاً ذخیره می‌شود و تا تکمیل Engine Resource Manager محدودیت اجرایی ایجاد نمی‌کند.',
                          style: TextStyle(color: Colors.orangeAccent),
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}
