import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'services/michael_ai_client.dart';
import 'services/michael_memory_service.dart';
import 'services/michael_voice_service.dart';
import 'services/robot_command_parser.dart';

void main() => runApp(const MichaelApp());

class MichaelApp extends StatelessWidget {
  const MichaelApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'مایکل',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF76B7FF),
            brightness: Brightness.dark,
          ),
          scaffoldBackgroundColor: const Color(0xFF0A1020),
          cardColor: const Color(0xFF171F30),
          useMaterial3: true,
        ),
        home: const MichaelHomePage(),
      );
}

class MichaelHomePage extends StatefulWidget {
  const MichaelHomePage({super.key});

  @override
  State<MichaelHomePage> createState() => _MichaelHomePageState();
}

class _MichaelHomePageState extends State<MichaelHomePage> {
  final MichaelVoiceService _voice = MichaelVoiceService();
  final MichaelAiClient _ai = MichaelAiClient();
  final MichaelMemoryService _memory = MichaelMemoryService();
  final TextEditingController _message = TextEditingController();
  final TextEditingController _memoryKey = TextEditingController();
  bool _memoryConnected = false;
  String _memoryStatus = 'حافظه هنوز متصل نشده است';

  bool _recording = false;
  bool _busy = false;
  bool _voiceRepliesEnabled = true;
  bool _listeningEnabled = true;
  bool _testingVoice = false;
  String _status = 'مایکل آماده است';
  String _transcript = '';
  String _answer = '';
  String _voiceDiagnostic = 'برای بررسی موتور گفتار، دکمه آزمایش صدا را بزن.';

  Future<void> _copyVoiceDiagnostic() async {
    final report = 'گزارش عیب‌یابی صدای مایکل\n'
        'موتور انتخاب‌شده: ${_voice.engine}\n'
        'گزارش کامل: $_voiceDiagnostic';
    await Clipboard.setData(ClipboardData(text: report));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('گزارش خطا کپی شد؛ اینجا جای‌گذاری کن.')),
    );
  }

  Future<void> _speakAnswer(String text) async {
    if (!_voiceRepliesEnabled) return;
    try {
      await _voice.speak(text);
      if (mounted) setState(() => _voiceDiagnostic = _voice.ttsStatus);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _voiceDiagnostic = 'پخش پاسخ ناموفق بود: $error';
        _status = 'پاسخ متنی دریافت شد؛ پخش صدا ناموفق بود';
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _initializeVoice();
    _initializeMemory();
  }

  Future<void> _initializeMemory() async {
    await _memory.initialize();
    if (!mounted) return;
    setState(() {
      _memoryConnected = _memory.isConnected && _memory.memories.isNotEmpty;
      _memoryStatus = _memory.isConnected
          ? 'حافظه متصل است؛ ${_memory.memories.length} مورد بارگذاری شد'
          : 'برای همگام‌سازی حافظه، کد دسترسی را وارد کن';
    });
  }

  Future<void> _connectMemory() async {
    try {
      await _memory.connect(_memoryKey.text);
      if (!mounted) return;
      setState(() {
        _memoryConnected = true;
        _memoryStatus = 'حافظه متصل است؛ ${_memory.memories.length} مورد ذخیره‌شده';
        _memoryKey.clear();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _memoryStatus = 'اتصال حافظه ناموفق بود: $error');
    }
  }

  Future<String> _askMichael(String text) async {
    final memoryItem = MichaelMemoryService.extractInstruction(text);
    if (memoryItem != null && memoryItem.isNotEmpty) {
      if (!_memory.isConnected) {
        return 'برای اینکه بتوانم این مورد را بین دفعات به خاطر بسپارم، ابتدا حافظهٔ بلندمدت را از بخش مربوط متصل کن.';
      }
      await _memory.remember(memoryItem);
      if (mounted) setState(() => _memoryStatus = 'ذخیره شد؛ ${_memory.memories.length} مورد در حافظه');
      return 'حتماً. این مورد را در حافظهٔ بلندمدتم ذخیره کردم و در گفت‌وگوهای بعدی هم به یاد خواهم داشت.';
    }
    return _ai.ask(text, memories: _memory.memories);
  }

  Future<void> _initializeVoice() async {
    try {
      await _voice.initialize();
      if (mounted) setState(() => _voiceDiagnostic = _voice.ttsStatus);
    } catch (error) {
      if (mounted) setState(() => _voiceDiagnostic = 'خطای آماده‌سازی صدا: $error');
    }
  }

  @override
  void dispose() {
    _message.dispose();
    _memoryKey.dispose();
    _voice.dispose();
    super.dispose();
  }

  Future<void> _testVoice() async {
    if (_testingVoice || _busy) return;
    setState(() {
      _testingVoice = true;
      _status = 'در حال آزمایش صدای فارسی...';
    });
    try {
      final diagnostic = await _voice.testSpeech();
      if (!mounted) return;
      setState(() {
        _voiceDiagnostic = diagnostic;
        _status = 'درخواست آزمایش صدا ارسال شد';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _voiceDiagnostic = 'آزمایش صدا ناموفق بود: $error';
        _status = 'موتور گفتار خطا داد';
      });
    } finally {
      if (mounted) setState(() => _testingVoice = false);
    }
  }

  Future<void> _setListeningEnabled(bool enabled) async {
    setState(() => _listeningEnabled = enabled);
    if (!enabled && _recording) {
      await _voice.cancelListening();
      if (!mounted) return;
      setState(() {
        _recording = false;
        _status = 'شنیدن کاملاً متوقف شد';
      });
    } else {
      setState(() => _status = enabled
          ? 'میکروفون فقط با دکمه شروع صحبت فعال می‌شود'
          : 'شنیدن غیرفعال است؛ میکروفون ضبط نمی‌کند');
    }
  }

  Future<void> _startRecording() async {
    if (!_listeningEnabled) {
      setState(() => _status = 'ابتدا اجازه شنیدن را روشن کن');
      return;
    }
    try {
      await _voice.initialize();
      await _speakAnswer('بله، گوش می‌کنم');
      await _voice.startListening();
      if (!mounted) return;
      setState(() {
        _recording = true;
        _status = 'در حال گوش دادن؛ صحبت کن';
        _transcript = '';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا در میکروفون: $error');
    }
  }

  Future<void> _stopAndProcess() async {
    setState(() {
      _recording = false;
      _busy = true;
      _status = 'در حال تبدیل صدا به متن...';
    });
    try {
      final text = await _voice.stopAndTranscribe();
      if (!mounted) return;
      setState(() => _transcript = text);
      if (text.isEmpty) {
        setState(() => _status = 'صدایی تشخیص داده نشد');
        return;
      }
      final command = MichaelCommandParser.parse(text);
      if (command != null) {
        final response = command.type == MichaelCommandType.stop
            ? 'فرمان توقف شناسایی شد؛ اما اتصال سخت‌افزار هنوز فعال نیست.'
            : 'فرمان حرکتی شناسایی شد؛ هنوز به کنترلر وصل نیستم و هیچ حرکتی انجام نشده است.';
        setState(() {
          _answer = response;
          _status = 'فرمان محلی شناسایی شد؛ اجرا غیرفعال است';
        });
        await _speakAnswer(response);
      } else {
        setState(() => _status = 'در حال پرسیدن از هوش مصنوعی...');
        final response = await _askMichael(text);
        if (!mounted) return;
        setState(() {
          _answer = response;
          _status = 'پاسخ دریافت شد';
        });
        await _speakAnswer(response);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendText() async {
    final text = _message.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _status = 'در حال ارتباط با هوش مصنوعی...';
      _transcript = text;
    });
    try {
      final response = await _askMichael(text);
      if (!mounted) return;
      setState(() {
        _answer = response;
        _status = 'پاسخ متنی دریافت شد';
      });
      await _speakAnswer(response);
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('مایکل', style: TextStyle(fontWeight: FontWeight.bold)),
              Text('همراه هوشمند ربات', style: TextStyle(fontSize: 12)),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 16),
              child: Icon(
                _busy ? Icons.sync : Icons.smart_toy_outlined,
                color: Colors.lightBlueAccent,
              ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
          children: [
            _panel(
              'کنترل‌های اصلی',
              Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _voiceRepliesEnabled,
                    onChanged: (value) async {
                      setState(() => _voiceRepliesEnabled = value);
                      if (!value) await _voice.stopSpeaking();
                      if (mounted) {
                        setState(() => _status = value
                            ? 'صدای پاسخ روشن شد'
                            : 'صدای پاسخ قطع شد؛ پاسخ‌ها متنی هستند');
                      }
                    },
                    secondary: Icon(_voiceRepliesEnabled
                        ? Icons.volume_up
                        : Icons.volume_off),
                    title: const Text('صدای پاسخ مایکل'),
                    subtitle: Text(_voiceRepliesEnabled
                        ? 'روشن؛ پاسخ‌ها با صدای فارسی خوانده می‌شوند'
                        : 'خاموش؛ فقط پاسخ متنی نمایش داده می‌شود'),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _listeningEnabled,
                    onChanged: _setListeningEnabled,
                    secondary: Icon(_listeningEnabled
                        ? Icons.mic
                        : Icons.mic_off),
                    title: const Text('اجازه شنیدن'),
                    subtitle: Text(_listeningEnabled
                        ? 'میکروفون فقط با فشردن شروع صحبت فعال می‌شود'
                        : 'قطع کامل؛ ضبط میکروفون متوقف است'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.hearing, color: Colors.orange),
                    title: const Text('آماده‌باش با گفتن «مایکل»'),
                    subtitle: const Text(
                      'موتور بیدارباش محلی هنوز به برنامه اضافه و روی گوشی تأیید نشده؛ برای جلوگیری از شنود ناخواسته فعلاً غیرفعال است.',
                    ),
                    trailing: const Icon(Icons.lock_clock, color: Colors.orange),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _panel(
              'صدای فارسی و موتور گفتار',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    _voiceDiagnostic,
                    textDirection: TextDirection.rtl,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'شناسهٔ موتور (شناسهٔ برنامه است، نه آدرس سایت):',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: SelectableText(
                      _voice.engine,
                      textAlign: TextAlign.left,
                      style: const TextStyle(
                        color: Colors.lightBlueAccent,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _copyVoiceDiagnostic,
                      icon: const Icon(Icons.copy),
                      label: const Text('کپی متن کامل خطا و گزارش صدا'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _testingVoice ? null : _testVoice,
                      icon: _testingVoice
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.record_voice_over),
                      label: const Text('آزمایش صدای فارسی مایکل'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _panel(
              'فرمان صوتی فارسی',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_status, style: const TextStyle(color: Colors.lightBlueAccent)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: (_recording || _busy || !_listeningEnabled)
                              ? null
                              : _startRecording,
                          icon: const Icon(Icons.mic),
                          label: const Text('شروع صحبت'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: (!_recording || _busy)
                              ? null
                              : _stopAndProcess,
                          icon: const Icon(Icons.stop_circle_outlined),
                          label: const Text('پایان و پردازش'),
                        ),
                      ),
                    ],
                  ),
                  if (_transcript.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('متن تشخیص‌داده‌شده',
                        style: TextStyle(color: Colors.lightBlueAccent)),
                    const SizedBox(height: 4),
                    Text(_transcript),
                  ],
                  if (_answer.isNotEmpty) ...[
                    const Divider(height: 22),
                    const Text('پاسخ مایکل',
                        style: TextStyle(color: Colors.lightBlueAccent)),
                    const SizedBox(height: 4),
                    Text(_answer),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            _panel(
              'حافظهٔ بلندمدت مایکل',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_memoryStatus, style: const TextStyle(color: Colors.lightBlueAccent)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _memoryKey,
                    obscureText: true,
                    decoration: const InputDecoration(
                      hintText: 'کد دسترسی خصوصی حافظه',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _connectMemory,
                      icon: const Icon(Icons.cloud_sync),
                      label: Text(_memoryConnected ? 'همگام‌سازی دوباره حافظه' : 'اتصال حافظه'),
                    ),
                  ),
                  Text('یادداشت‌ها: ${_memory.memories.length} از ۴۰؛ حداکثر ۵۰۰ نویسه برای هر مورد.',
                    style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 4),
                  const Text('کد دسترسی فقط روی همین گوشی ذخیره می‌شود؛ آن را در اختیار دیگران نگذارید.',
                    style: TextStyle(fontSize: 12, color: Colors.white60)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _panel(
              'گفت‌وگوی متنی با هوش',
              Column(
                children: [
                  TextField(
                    controller: _message,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: 'مثلاً مایکل، خودت را معرفی کن',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _sendText,
                      icon: const Icon(Icons.send),
                      label: const Text('ارسال به هوش'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _panel(
              'ایمنی سخت‌افزار',
              const Text(
                'فرمان‌های حرکتی در این نسخه فقط شناسایی می‌شوند و به موتورها ارسال نمی‌شوند. توقف اضطراری سخت‌افزار باید مستقل از اینترنت و هوش مصنوعی باشد.',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _panel(String title, Widget child) => Card(
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              child,
            ],
          ),
        ),
      );
}
