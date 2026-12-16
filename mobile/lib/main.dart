import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/michael_ai_client.dart';
import 'services/michael_memory_service.dart';
import 'services/michael_continuous_voice_service.dart';
import 'services/michael_voice_service.dart';
import 'services/robot_command_parser.dart';
import 'services/michael_persian_speech.dart';
import 'services/michael_ble_transport.dart';
import 'robot_lab_page.dart';
import 'michael_ble_control_panel.dart';
import 'michael_vision_page.dart';
import 'michael_robot_skills_page.dart';
import 'plugins/michael_plugin_platform.dart';
import 'plugins/michael_plugin_hardware_host.dart';
import 'michael_plugin_manager_page.dart';
import 'michael_aura_eyes.dart';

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
            seedColor: const Color(0xFF62D7C4),
            brightness: Brightness.dark,
          ).copyWith(
            primary: const Color(0xFF62D7C4),
            secondary: const Color(0xFF8EA8FF),
            surface: const Color(0xFF111C2B),
          ),
          scaffoldBackgroundColor: const Color(0xFF080E19),
          cardColor: const Color(0xFF111C2B),
          appBarTheme: const AppBarTheme(
            backgroundColor: Colors.transparent,
            elevation: 0,
            surfaceTintColor: Colors.transparent,
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0xFF0C1625),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(16)),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(16)),
              borderSide: BorderSide(color: Color(0xFF26364B)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(16)),
              borderSide: BorderSide(color: Color(0xFF62D7C4), width: 1.4),
            ),
          ),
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
  final MichaelContinuousVoiceService _continuousVoice = MichaelContinuousVoiceService();
  final MichaelAiClient _ai = MichaelAiClient();
  final MichaelMemoryService _memory = MichaelMemoryService();
  final MichaelWakePhraseProfile _wakeProfile = MichaelWakePhraseProfile();
  final MichaelBleTransport _bleTransport = MichaelBleTransport();
  late final MichaelPluginPlatform _pluginPlatform = MichaelPluginPlatform(
    hardwareHost: MichaelPluginHardwareHost(
      adapters: <MichaelPluginHardwareAdapter>[
        MichaelAndroidCameraPluginAdapter(),
        MichaelAndroidMicrophonePluginAdapter(),
        MichaelAndroidMotionSensorPluginAdapter(),
        MichaelAndroidBlePluginAdapter(_bleTransport),
      ],
      requestConsent: _requestPluginHardwareConsent,
    ),
  );
  bool _pluginsReady = false;
  int _footballMatchStage = 0;
  final Map<String, String> _footballMatchSetup = <String, String>{};
  String _pluginStatus = 'مدیر افزونه در حال آماده‌سازی است';
  final TextEditingController _message = TextEditingController();
  final TextEditingController _memoryKey = TextEditingController();
  bool _memoryConnected = false;
  String _memoryStatus = 'حافظه هنوز متصل نشده است';

  bool _recording = false;
  bool _busy = false;
  bool _voiceRepliesEnabled = true;
  bool _listeningEnabled = true;
  bool _testingVoice = false;
  bool _speaking = false;
  bool _auraEyesEnabled = true;
  bool _continuousEnabled = false;
  bool _wakeArmed = false;
  bool _ignoreWakeEcho = false;
  Timer? _continuousRestartTimer;
  bool _handlingContinuousResult = false;
  final List<Map<String, String>> _conversationHistory = [];
  String _status = 'مایکل آماده است';
  String _transcript = '';
  String _answer = '';
  String _voiceDiagnostic = 'برای بررسی موتور گفتار، دکمه آزمایش صدا را بزن.';
  String _selectedLocalVoice = 'ganji';
  final Set<String> _installedLocalVoices = <String>{};
  bool _downloadingLocalVoice = false;
  double _voiceDownloadProgress = 0;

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
    if (mounted) setState(() => _speaking = true);
    try {
      final played = await _voice.speakWithFallback(text);
      if (!mounted) return;
      setState(() {
        _voiceDiagnostic = _voice.ttsStatus;
        if (!played) _status = 'صدا پخش نشد؛ پاسخ متنی حفظ شد و مکالمه ادامه می‌یابد';
      });
    } finally {
      if (mounted) setState(() => _speaking = false);
    }
  }

  Future<void> _loadAuraEyeSetting() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() => _auraEyesEnabled =
            preferences.getBool('michael_aura_eyes_enabled') ?? true);
      }
    } catch (_) {
      // Visual animation is optional; a settings-storage failure must not
      // affect voice, wake-word, or conversation behavior.
    }
  }

  Future<void> _setAuraEyesEnabled(bool enabled) async {
    setState(() => _auraEyesEnabled = enabled);
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool('michael_aura_eyes_enabled', enabled);
    } catch (_) {
      if (!mounted) return;
      setState(() => _status = 'چشم‌ها برای این نشست تغییر کردند؛ ذخیره تنظیمات ناموفق بود.');
    }
  }

  MichaelAuraEyeMood get _auraEyeMood {
    if (_speaking) return MichaelAuraEyeMood.speaking;
    if (_busy) return MichaelAuraEyeMood.thinking;
    if (_recording || _continuousEnabled) return MichaelAuraEyeMood.listening;
    return MichaelAuraEyeMood.idle;
  }

  String _normalizeWakeText(String value) => MichaelPersianSpeech.normalize(value);

  Future<void> _loadWakeProfile() async {
    try { await _wakeProfile.load(); await MichaelPersianSpeech.loadCustomPhrases(); } catch (_) { /* built-in aliases remain available */ }
  }

  String? _afterWakeWord(String value) => _wakeProfile.remainderAfterWakeWord(value);

  Future<void> _setContinuousEnabled(bool enabled) async {
    _continuousRestartTimer?.cancel();
    if (!enabled) {
      setState(() {
        _continuousEnabled = false;
        _wakeArmed = false;
        _ignoreWakeEcho = false;
        _status = 'مکالمهٔ دائمی خاموش شد';
      });
      await _continuousVoice.stop();
      return;
    }
    try {
      if (Platform.isAndroid) {
        final microphone = await Permission.microphone.request();
        if (!microphone.isGranted) {
          throw Exception('برای آماده‌باش صفحه‌خاموش، اجازه میکروفون لازم است.');
        }
        final notifications = await Permission.notification.request();
        if (!notifications.isGranted) {
          throw Exception('برای نمایش اعلان دائمی و شفافیت شنود، اجازه اعلان مایکل را فعال کن.');
        }
      }
      final available = await _continuousVoice.initialize(
        onStatus: _onContinuousStatus,
        onError: _onContinuousError,
      );
      if (!available) throw Exception('سرویس تشخیص گفتار فارسی روی این گوشی در دسترس نیست');
      if (!mounted) return;
      setState(() {
        _continuousEnabled = true;
        _wakeArmed = false;
        _ignoreWakeEcho = false;
        _status = 'آماده‌باش فعال شد؛ نام مایکل را صدا بزن';
      });
      await _listenContinuously();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _continuousEnabled = false;
        _status = 'فعال‌سازی مکالمهٔ دائمی ناموفق بود: $error';
      });
    }
  }

  void _onContinuousStatus(String status) {
    if (!mounted) return;
    if (Platform.isAndroid && status == 'userStopped') {
      setState(() {
        _continuousEnabled = false;
        _wakeArmed = false;
        _status = 'شنود از اعلان اندروید متوقف شد';
      });
      return;
    }
    if (!_continuousEnabled || _busy) return;
    if (status == 'notListening' || status == 'done') {
      _scheduleContinuousRestart();
    }
  }

  void _onContinuousError(String error) {
    if (!mounted || !_continuousEnabled) return;
    setState(() => _status = 'اختلال شنیدن؛ تلاش برای اتصال مجدد: $error');
    // The native Android foreground service owns its recognition retry loop.
    // Dart restarts only the legacy speech_to_text path on other platforms.
    if (!Platform.isAndroid) {
      _scheduleContinuousRestart(delay: const Duration(seconds: 1));
    }
  }

  void _scheduleContinuousRestart({Duration delay = const Duration(milliseconds: 650)}) {
    if (!_continuousEnabled || _busy || _recording) return;
    _continuousRestartTimer?.cancel();
    _continuousRestartTimer = Timer(delay, () {
      if (mounted && _continuousEnabled && !_busy) _listenContinuously();
    });
  }

  Future<void> _listenContinuously() async {
    if (!_continuousEnabled || _busy || _recording || _continuousVoice.isListening) return;
    try {
      await _continuousVoice.listen(onResult: _onContinuousResult);
      if (mounted && _continuousEnabled && !_busy) {
        setState(() => _status = _wakeArmed
            ? 'مایکل بیدار است؛ فرمانت را بگو'
            : 'در حالت آماده‌باش؛ بگو «مایکل»');
      }
    } catch (error) {
      if (!mounted || !_continuousEnabled) return;
      setState(() => _status = 'شنیدن قطع شد؛ اتصال مجدد انجام می‌شود: $error');
      _scheduleContinuousRestart(delay: const Duration(seconds: 2));
    }
  }

  void _onContinuousResult(String words, bool isFinal) {
    if (!mounted || !_continuousEnabled || _busy || _handlingContinuousResult) return;
    final text = _normalizeWakeText(words);
    if (text.isEmpty) return;

    // Wake names are often delivered first as an interim result by Android.
    // Arm immediately on that partial result instead of waiting for the
    // recognizer's final result (which may arrive several seconds later).
    if (!_wakeArmed) {
      final remainder = _afterWakeWord(text);
      if (remainder == null) return;
      if (remainder.isEmpty) {
        if (!_wakeArmed) {
          setState(() {
            _wakeArmed = true;
            _ignoreWakeEcho = !isFinal;
            _status = 'جانم؛ فرمانت را بگو';
          });
        }
        return;
      }
      // Never send an incomplete interim command to the AI.
      if (!isFinal) return;
      _processContinuousMessage(remainder);
      return;
    }

    if (!isFinal) return;
    if (_ignoreWakeEcho) {
      _ignoreWakeEcho = false;
      final wakeRemainder = _afterWakeWord(text);
      if (wakeRemainder != null && wakeRemainder.isEmpty) return;
    }
    _processContinuousMessage(text);
  }

  Future<void> _processContinuousMessage(String text) async {
    if (_handlingContinuousResult || text.trim().isEmpty) return;
    _handlingContinuousResult = true;
    _continuousRestartTimer?.cancel();
    await _continuousVoice.stop();
    if (!mounted) return;
    setState(() {
      _busy = true;
      _wakeArmed = false;
      _transcript = text;
      _status = 'فرمان دریافت شد؛ مایکل در حال فکرکردن است...';
    });
    try {
      final footballResponse = await _handleFootballMatchMessage(text);
      final command = footballResponse == null
          ? MichaelCommandParser.parse(text, pluginRegistry: _pluginsReady ? _pluginPlatform.registry : null)
          : null;
      String response;
      if (footballResponse != null) {
        response = footballResponse;
      } else if (command != null) {
        response = await _handleParsedCommand(command);
      } else {
        response = await _askMichael(text);
      }
      if (!mounted) return;
      _conversationHistory.addAll([
        {'role': 'user', 'content': text},
        {'role': 'assistant', 'content': response},
      ]);
      if (_conversationHistory.length > 12) {
        _conversationHistory.removeRange(0, _conversationHistory.length - 12);
      }
      setState(() {
        _answer = response;
        final source = command == null ? _providerStatus() : 'فرمان محلی';
        _status = '$source؛ در حال پخش گفتار...';
      });
      await _speakAnswer(response);
    } catch (error) {
      if (mounted) setState(() => _status = 'خطای مکالمه: $error؛ آمادهٔ تلاش دوباره هستم');
    } finally {
      _handlingContinuousResult = false;
      if (mounted) {
        setState(() => _busy = false);
        if (_continuousEnabled) {
          _scheduleContinuousRestart(delay: const Duration(milliseconds: 800));
        }
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _initializeVoice();
    _initializeMemory();
    _loadWakeProfile();
    _loadAuraEyeSetting();
    _initializePlugins();
  }

  Future<bool> _requestPluginHardwareConsent({
    required String pluginId,
    required String capabilityId,
    required String useCase,
  }) async {
    if (!mounted) return false;
    final approved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('درخواست دسترسی سخت‌افزاری افزونه'),
        content: Text(
          'افزونه $pluginId درخواست دسترسی به $capabilityId را دارد.\n\n'
          'کاربرد اعلام‌شده: $useCase\n\n'
          'دسترسی فقط از طریق میزبان مایکل انجام می‌شود و هر زمان می‌توانی افزونه را غیرفعال کنی.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('رد کردن'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('اجازه می‌دهم'),
          ),
        ],
      ),
    );
    return approved == true;
  }

  Future<void> _initializePlugins() async {
    try {
      await _pluginPlatform.initialize();
      if (!mounted) return;
      setState(() {
        _pluginsReady = true;
        _pluginStatus = 'مدیر افزونه آماده است؛ ${_pluginPlatform.plugins.length} افزونه بارگذاری شد';
      });
    } catch (error) {
      if (mounted) setState(() => _pluginStatus = 'مدیر افزونه آماده نشد: $error');
    }
  }

  Future<void> _initializeMemory() async {
    try {
      await _memory.initialize();
      if (!mounted) return;
      setState(() {
        _memoryConnected = _memory.isConnected;
        _memoryStatus = _memory.isConnected
            ? 'حافظه متصل است؛ ${_memory.memories.length} مورد بارگذاری شد'
            : 'برای همگام‌سازی حافظه، کد دسترسی را وارد کن';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _memoryStatus = 'حافظه در دسترس نیست؛ اتصال دوباره را امتحان کن: $error');
    }
  }

  Future<void> _connectMemory() async {
    try {
      if (_memoryKey.text.trim().isNotEmpty) {
        await _memory.connect(_memoryKey.text);
        _memoryKey.clear();
      } else if (_memory.hasSavedKey) {
        // Retry with the securely stored key even when the previous sync failed.
        await _memory.load();
      } else {
        throw Exception('کد دسترسی حافظه را وارد کن.');
      }
      if (!mounted) return;
      setState(() {
        _memoryConnected = true;
        _memoryStatus = 'حافظه متصل است؛ ${_memory.memories.length} مورد ذخیره‌شده';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _memoryConnected = _memory.isConnected;
        _memoryStatus = 'اتصال حافظه ناموفق بود: $error';
      });
    }
  }

  Future<String> _askMichael(String text) async {
    _ai.lastProvider = null;
    _ai.lastFallback = false;
    _ai.lastFallbackReason = null;
    final memoryItem = MichaelMemoryService.extractInstruction(text);
    if (memoryItem != null && memoryItem.isNotEmpty) {
      if (!_memory.isConnected) {
        return 'برای اینکه این مورد بین دفعات و دستگاه‌ها به یادم بماند، ابتدا حافظهٔ بلندمدت را از بخش مربوط متصل کن.';
      }
      try {
        await _memory.remember(memoryItem);
      } catch (error) {
        if (mounted) {
          setState(() {
            _memoryConnected = _memory.isConnected;
            _memoryStatus = 'ذخیره‌سازی/همگام‌سازی ناموفق بود؛ وضعیت اتصال تأیید نشده است: $error';
          });
        }
        rethrow;
      }
      if (mounted) {
        setState(() {
          _memoryConnected = _memory.isConnected;
          _memoryStatus = 'ذخیره شد؛ ${_memory.memories.length} مورد در حافظه';
        });
      }
      return 'حتماً. این مورد را در حافظهٔ بلندمدتم ذخیره کردم و در گفت‌وگوهای بعدی هم به یاد خواهم داشت.';
    }
    return _ai.ask(text, history: _conversationHistory, memories: _memory.memories);
  }

  String _providerStatus() {
    final provider = _ai.lastProvider;
    if (provider == null || provider.isEmpty) return 'پاسخ آماده شد';
    return _ai.lastFallback ? 'پاسخ از $provider (مسیر پشتیبان)' : 'پاسخ از $provider';
  }

  bool get _footballerPluginEnabled => _pluginsReady &&
      _pluginPlatform.plugins.any((plugin) =>
          plugin.manifest.id == 'org.michael.plugins.footballer' &&
          plugin.enabled);

  String _normalizeFootballReply(String value) =>
      MichaelPersianSpeech.normalize(value)
          .replaceAll(RegExp(r'[،.!؟?]+'), ' ')
          .replaceAll(RegExp(r'\\s+'), ' ')
          .trim();

  Future<String?> _handleFootballMatchMessage(String input) async {
    final text = _normalizeFootballReply(input);
    if (!_footballerPluginEnabled) return null;

    if (_footballMatchStage == 0) {
      if (!RegExp(r'^(شروع مسابقه|مسابقه را شروع کن|بازی را شروع کن)    if (command.type == MichaelCommandType.pluginSkill) {
      final pluginId = command.pluginId;
      final commandId = command.pluginCommandId;
      if (!_pluginsReady || pluginId == null || commandId == null) {
        return 'مدیر افزونه آماده نیست یا شناسه فرمان افزونه ناقص است.';
      }
      try {
        return await _pluginPlatform.executeCommand(
          pluginId: pluginId,
          commandId: commandId,
        );
      } catch (error) {
        return 'اجرای افزونه با خطا روبه‌رو شد: $error';
      }
    }
    if (command.type == MichaelCommandType.followLine ||
        command.type == MichaelCommandType.footballMode) {
      final mode = command.type == MichaelCommandType.followLine
          ? MichaelTrackingMode.line
          : MichaelTrackingMode.football;
      if (mounted) {
        unawaited(Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => MichaelRobotSkillsPage(initialMode: mode)),
        ));
      }
      return mode == MichaelTrackingMode.line
          ? 'ردیابی زنده خط فعال شد؛ رنگ خط را از مرکز تصویر نمونه‌برداری کن. در صورت گم‌شدن خط، فرمان توقف صادر می‌شود.'
          : 'حالت فوتبالیست فعال شد؛ رنگ توپ را از مرکز تصویر نمونه‌برداری کن. ابتدا توپ را پیدا و دنبال می‌کنم؛ حرکت خودکار تا تأیید سخت‌افزار و ایمنی غیرفعال است.';
    }
    if (command.type == MichaelCommandType.searchPerson ||
        command.type == MichaelCommandType.identifyScene) {
      if (mounted) {
        unawaited(Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const MichaelVisionPage()),
        ));
      }
      return command.type == MichaelCommandType.searchPerson
          ? 'صفحه بینایی باز شد؛ دوربین را به محیط بگیر و عکس بگیر تا چهره‌های قابل مشاهده را جست‌وجو کنم.'
          : 'صفحه بینایی باز شد؛ عکس بگیر تا چهره‌ها و دسته‌بندی‌های عمومی اشیا را روی گوشی بررسی کنم.';
    }
    if (command.type == MichaelCommandType.stop) {
      if (!_bleTransport.isConnected) {
        return 'فرمان توقف شناسایی شد؛ ربات از طریق BLE متصل نیست. اگر لینک قبلاً قطع شده باشد، watchdog روی ESP32 باید موتورها را متوقف کند.';
      }
      try {
        await _bleTransport.sendStop();
        return 'فرمان STOP از طریق BLE به کنترلر مایکل ارسال شد.';
      } catch (error) {
        return 'ارسال STOP از طریق BLE ناموفق بود: $error';
      }
    }

    if (!_bleTransport.isConnected) {
      return 'فرمان حرکتی شناسایی شد؛ اتصال BLE برقرار نیست و هیچ حرکتی انجام نمی‌شود.';
    }
    return 'فرمان حرکتی شناسایی شد؛ اتصال BLE برقرار است، اما خروجی موتورها تا تأیید سخت‌افزار قفل است.';
  }

  Future<void> _initializeVoice() async {
    try {
      await _voice.initializeLocalVoices();
      final selected = _voice.selectedLocalVoiceId;
      final installed = <String>{};
      for (final option in _voice.localVoices) {
        if (await _voice.isLocalVoiceInstalled(option.id)) installed.add(option.id);
      }
      await _voice.initialize();
      if (mounted) {
        setState(() {
          _selectedLocalVoice = selected;
          _installedLocalVoices
            ..clear()
            ..addAll(installed);
          _voiceDiagnostic = _voice.ttsStatus;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _voiceDiagnostic = 'خطای آماده‌سازی صدا: $error');
    }
  }

  Future<void> _selectLocalVoice(String id) async {
    await _voice.selectLocalVoice(id);
    if (!mounted) return;
    setState(() {
      _selectedLocalVoice = id;
      _status = _installedLocalVoices.contains(id)
          ? 'صدای انتخاب‌شده آماده است؛ از این پس گفتار آفلاین با همین صدا پخش می‌شود.'
          : 'صدای انتخاب‌شده هنوز نصب نیست؛ آن را از همین بخش دانلود کن.';
    });
  }

  Future<void> _downloadSelectedLocalVoice() async {
    if (_downloadingLocalVoice || _installedLocalVoices.contains(_selectedLocalVoice)) return;
    setState(() {
      _downloadingLocalVoice = true;
      _voiceDownloadProgress = 0;
      _status = 'در حال دانلود مدل صدای فارسی؛ برنامه را نبند.';
    });
    try {
      await _voice.downloadLocalVoice(
        _selectedLocalVoice,
        onProgress: (progress) {
          if (mounted) setState(() => _voiceDownloadProgress = progress);
        },
      );
      if (!mounted) return;
      setState(() {
        _installedLocalVoices.add(_selectedLocalVoice);
        _voiceDownloadProgress = 1;
        _status = 'مدل دانلود و صحت‌سنجی شد؛ صدای آفلاین آمادهٔ استفاده است.';
        _voiceDiagnostic = 'صدای آفلاین ${_voice.selectedLocalVoiceId} نصب شد؛ گفتار بعدی به‌صورت محلی تولید می‌شود.';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = 'دانلود صدا ناموفق بود: $error';
          _voiceDiagnostic = 'خطای دانلود مدل صدا: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _downloadingLocalVoice = false);
    }
  }

  @override
  void dispose() {
    _continuousRestartTimer?.cancel();
    _continuousVoice.dispose();
    _message.dispose();
    _memoryKey.dispose();
    _voice.dispose();
    unawaited(_pluginPlatform.dispose());
    unawaited(_bleTransport.dispose());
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
    if (!enabled && _continuousEnabled) await _setContinuousEnabled(false);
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
    if (_continuousEnabled) {
      setState(() => _status = 'مکالمهٔ دائمی فعال است؛ برای صحبت، نام «مایکل» را صدا بزن.');
      return;
    }
    _continuousRestartTimer?.cancel();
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
      final footballResponse = await _handleFootballMatchMessage(text);
      final command = footballResponse == null
          ? MichaelCommandParser.parse(text, pluginRegistry: _pluginsReady ? _pluginPlatform.registry : null)
          : null;
      if (footballResponse != null) {
        if (!mounted) return;
        setState(() {
          _answer = footballResponse;
          _status = 'گفت‌وگوی مسابقه فوتبال';
        });
        await _speakAnswer(footballResponse);
      } else if (command != null) {
        final response = await _handleParsedCommand(command);
        setState(() {
          _answer = response;
          _status = command.type == MichaelCommandType.pluginSkill ? 'فرمان افزونه اجرا شد' : 'فرمان محلی شناسایی شد';
        });
        await _speakAnswer(response);
      } else {
        setState(() => _status = 'در حال پرسیدن از هوش مصنوعی...');
        final response = await _askMichael(text);
        if (!mounted) return;
        setState(() {
          _answer = response;
          _status = _providerStatus();
        });
        await _speakAnswer(response);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_continuousEnabled) _scheduleContinuousRestart();
      }
    }
  }

  Future<void> _sendText() async {
    final text = _message.text.trim();
    if (text.isEmpty || _busy) return;
    _continuousRestartTimer?.cancel();
    // A previous TTS playback must never keep the chat locked.
    await _voice.stopSpeaking();
    if (_continuousEnabled) await _continuousVoice.stop();
    if (!mounted) return;
    _message.clear();
    setState(() {
      _busy = true;
      _status = 'در حال ارتباط با هوش مصنوعی...';
      _transcript = text;
    });
    try {
      final footballResponse = await _handleFootballMatchMessage(text);
      final command = footballResponse == null
          ? MichaelCommandParser.parse(text, pluginRegistry: _pluginsReady ? _pluginPlatform.registry : null)
          : null;
      final response = footballResponse ??
          (command == null ? await _askMichael(text) : await _handleParsedCommand(command));
      if (!mounted) return;
      _conversationHistory.addAll([
        {'role': 'user', 'content': text},
        {'role': 'assistant', 'content': response},
      ]);
      if (_conversationHistory.length > 12) {
        _conversationHistory.removeRange(0, _conversationHistory.length - 12);
      }
      setState(() {
        _answer = response;
        _status = command == null ? _providerStatus() : 'فرمان مایکل / افزونه';
      });
      final resumeWakeListening = _continuousEnabled;
      final speechTask = _speakAnswer(response);
      if (resumeWakeListening) {
        // Keep the UI responsive while speaking; resume the microphone only
        // after playback finishes so the recognizer does not hear its own voice.
        unawaited(speechTask.whenComplete(() {
          if (mounted && _continuousEnabled) {
            _scheduleContinuousRestart(delay: const Duration(milliseconds: 700));
          }
        }));
      } else {
        // Text chat remains usable even if a speech engine hangs.
        unawaited(speechTask);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        // In continuous mode, the speech completion callback resumes listening.
      }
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
            IconButton(
              tooltip: 'بینایی واقعی دوربین و تشخیص افراد و اشیا',
              icon: const Icon(Icons.camera_alt_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MichaelVisionPage()),
              ),
            ),
            IconButton(
              tooltip: 'مدیریت افزونه‌ها',
              icon: const Icon(Icons.extension_outlined),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => MichaelPluginManagerPage(platform: _pluginPlatform),
                ));
                if (mounted) setState(() {
                  _pluginStatus = 'مدیر افزونه آماده است؛ ${_pluginPlatform.plugins.length} افزونه نصب‌شده';
                });
              },
            ),
            IconButton(
              tooltip: 'آزمایشگاه شبیه‌سازی ربات',
              icon: const Icon(Icons.precision_manufacturing_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MichaelRobotLabPage()),
              ),
            ),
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
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            _heroPanel(),
            const SizedBox(height: 14),
            _panel(
              'افزونه‌های مایکل',
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.extension, color: Color(0xFF62D7C4)),
                title: Text(_pluginStatus),
                subtitle: Text(_pluginsReady ? '${_pluginPlatform.plugins.where((plugin) => plugin.enabled).length} افزونه فعال · فرمان‌های صوتی افزونه در مکالمه اصلی قابل استفاده‌اند' : 'تا آماده‌شدن مدیر افزونه، فرمان‌های افزونه اجرا نمی‌شوند.'),
                trailing: IconButton(
                  tooltip: 'مدیریت افزونه‌ها',
                  icon: const Icon(Icons.settings),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => MichaelPluginManagerPage(platform: _pluginPlatform),
                  )),
                ),
              ),
            ),
            const SizedBox(height: 12),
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
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _continuousEnabled,
                    onChanged: _busy ? null : _setContinuousEnabled,
                    secondary: Icon(
                      _continuousEnabled ? Icons.hearing : Icons.hearing_disabled,
                      color: _continuousEnabled ? Colors.greenAccent : Colors.orange,
                    ),
                    title: const Text('بیدارباش مایکل حتی با صفحه خاموش'),
                    subtitle: Text(_continuousEnabled
                        ? 'سرویس پس‌زمینه و اعلان دائمی فعال است؛ بگو «مایکل».'
                        : 'با فعال‌سازی، مایکل در پس‌زمینه و هنگام خاموشی صفحه منتظر نام خودش می‌ماند.'),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _auraEyesEnabled,
                    onChanged: _setAuraEyesEnabled,
                    secondary: Icon(
                      _auraEyesEnabled ? Icons.remove_red_eye_outlined : Icons.visibility_off_outlined,
                      color: const Color(0xFF62D7C4),
                    ),
                    title: const Text('انیمیشن چشم‌های Aura مایکل'),
                    subtitle: Text(_auraEyesEnabled
                        ? 'روشن؛ چشم‌ها هنگام شنیدن، فکرکردن و صحبت‌کردن واکنش نشان می‌دهند.'
                        : 'خاموش؛ انیمیشن چشم‌ها نمایش داده نمی‌شود.'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            MichaelBleControlPanel(transport: _bleTransport),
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
                  const SizedBox(height: 12),
                  const Text('انتخاب صدای آفلاین فارسی'),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: _selectedLocalVoice,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _voice.localVoices.map((option) {
                      final installed = _installedLocalVoices.contains(option.id);
                      return DropdownMenuItem<String>(
                        value: option.id,
                        child: Text(
                          '${option.name} · ${installed ? 'نصب شده' : 'حدود ۶۷ مگابایت'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: _downloadingLocalVoice
                        ? null
                        : (id) {
                            if (id != null) _selectLocalVoice(id);
                          },
                  ),
                  const SizedBox(height: 8),
                  if (_downloadingLocalVoice) ...[
                    LinearProgressIndicator(value: _voiceDownloadProgress),
                    const SizedBox(height: 4),
                    Text(
                      'دانلود: ${(_voiceDownloadProgress * 100).toStringAsFixed(0)}٪',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: (_downloadingLocalVoice ||
                              _installedLocalVoices.contains(_selectedLocalVoice))
                          ? null
                          : _downloadSelectedLocalVoice,
                      icon: _downloadingLocalVoice
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download),
                      label: Text(_installedLocalVoices.contains(_selectedLocalVoice)
                          ? 'صدای انتخاب‌شده نصب است'
                          : 'دانلود صدای انتخاب‌شده در مایکل'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'هر صدا جداگانه و فقط با درخواست تو دانلود می‌شود. پس از نصب، گفتار آن صدا بدون اینترنت کار می‌کند.',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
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
              'حافظهٔ بلندمدت مایکل',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _memoryStatus,
                    style: TextStyle(
                      color: _memoryConnected ? Colors.lightGreenAccent : Colors.white70,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _memoryKey,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      hintText: 'کد دسترسی خصوصی حافظه',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _busy ? null : _connectMemory,
                      icon: const Icon(Icons.cloud_sync),
                      label: Text(_memoryConnected ? 'همگام‌سازی دوبارهٔ حافظه' : 'اتصال حافظهٔ موجود'),
                    ),
                  ),
                  const Text(
                    'اطلاعات در Supabase نگهداری می‌شود؛ کلید دسترسی فقط در فضای امن خود گوشی ذخیره می‌شود.',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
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

  Widget _heroPanel() => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [
              Color(0xFF173E4A),
              Color(0xFF172A40),
              Color(0xFF121B2C),
            ],
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
          ),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xFF315365)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 22,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 148,
                  height: 104,
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF020A12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF00DFF5).withOpacity(0.62)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x4400DFF5),
                        blurRadius: 18,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: MichaelAuraEyes(
                    enabled: _auraEyesEnabled,
                    mood: _auraEyeMood,
                  ),
                ),
                const SizedBox(width: 13),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'مایکل',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'دستیار هوشمند صوتی و رباتیک',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (_busy)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF62D7C4),
                    ),
                  )
                else
                  const Icon(Icons.verified_user_outlined, color: Color(0xFF62D7C4)),
              ],
            ),
            const SizedBox(height: 18),
            const Text(
              'وضعیت سامانه',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _statusPill(
                  Icons.hearing_rounded,
                  _continuousEnabled ? 'آماده شنیدن' : 'شنود خاموش',
                  _continuousEnabled ? const Color(0xFF62D7C4) : Colors.white70,
                ),
                _statusPill(
                  Icons.memory_rounded,
                  _memoryConnected ? 'حافظه متصل' : 'حافظه متصل نیست',
                  _memoryConnected ? const Color(0xFF62D7C4) : Colors.white70,
                ),
                _statusPill(
                  Icons.bluetooth_rounded,
                  _bleTransport.isConnected ? 'BLE متصل' : 'BLE قطع',
                  _bleTransport.isConnected ? const Color(0xFF8EA8FF) : Colors.white70,
                ),
              ],
            ),
          ],
        ),
      );

  Widget _statusPill(IconData icon, String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.10),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: color.withOpacity(0.30)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  Widget _panel(String title, Widget child) => Card(
        color: const Color(0xFF111C2B),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Color(0xFF26364B)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 9),
              Container(
                width: 34,
                height: 3,
                decoration: BoxDecoration(
                  color: const Color(0xFF62D7C4),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      );
}
)
          .hasMatch(text)) return null;
      _footballMatchSetup.clear();
      _footballMatchStage = 1;
      return 'منظورت این است که مسابقه فوتبال شروع می‌شود؟';
    }

    final yes = RegExp(r'^(بله|آره|اره|درسته|تایید|تأیید|شروع کن|بزن بریم)    if (command.type == MichaelCommandType.pluginSkill) {
      final pluginId = command.pluginId;
      final commandId = command.pluginCommandId;
      if (!_pluginsReady || pluginId == null || commandId == null) {
        return 'مدیر افزونه آماده نیست یا شناسه فرمان افزونه ناقص است.';
      }
      try {
        return await _pluginPlatform.executeCommand(
          pluginId: pluginId,
          commandId: commandId,
        );
      } catch (error) {
        return 'اجرای افزونه با خطا روبه‌رو شد: $error';
      }
    }
    if (command.type == MichaelCommandType.followLine ||
        command.type == MichaelCommandType.footballMode) {
      final mode = command.type == MichaelCommandType.followLine
          ? MichaelTrackingMode.line
          : MichaelTrackingMode.football;
      if (mounted) {
        unawaited(Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => MichaelRobotSkillsPage(initialMode: mode)),
        ));
      }
      return mode == MichaelTrackingMode.line
          ? 'ردیابی زنده خط فعال شد؛ رنگ خط را از مرکز تصویر نمونه‌برداری کن. در صورت گم‌شدن خط، فرمان توقف صادر می‌شود.'
          : 'حالت فوتبالیست فعال شد؛ رنگ توپ را از مرکز تصویر نمونه‌برداری کن. ابتدا توپ را پیدا و دنبال می‌کنم؛ حرکت خودکار تا تأیید سخت‌افزار و ایمنی غیرفعال است.';
    }
    if (command.type == MichaelCommandType.searchPerson ||
        command.type == MichaelCommandType.identifyScene) {
      if (mounted) {
        unawaited(Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const MichaelVisionPage()),
        ));
      }
      return command.type == MichaelCommandType.searchPerson
          ? 'صفحه بینایی باز شد؛ دوربین را به محیط بگیر و عکس بگیر تا چهره‌های قابل مشاهده را جست‌وجو کنم.'
          : 'صفحه بینایی باز شد؛ عکس بگیر تا چهره‌ها و دسته‌بندی‌های عمومی اشیا را روی گوشی بررسی کنم.';
    }
    if (command.type == MichaelCommandType.stop) {
      if (!_bleTransport.isConnected) {
        return 'فرمان توقف شناسایی شد؛ ربات از طریق BLE متصل نیست. اگر لینک قبلاً قطع شده باشد، watchdog روی ESP32 باید موتورها را متوقف کند.';
      }
      try {
        await _bleTransport.sendStop();
        return 'فرمان STOP از طریق BLE به کنترلر مایکل ارسال شد.';
      } catch (error) {
        return 'ارسال STOP از طریق BLE ناموفق بود: $error';
      }
    }

    if (!_bleTransport.isConnected) {
      return 'فرمان حرکتی شناسایی شد؛ اتصال BLE برقرار نیست و هیچ حرکتی انجام نمی‌شود.';
    }
    return 'فرمان حرکتی شناسایی شد؛ اتصال BLE برقرار است، اما خروجی موتورها تا تأیید سخت‌افزار قفل است.';
  }

  Future<void> _initializeVoice() async {
    try {
      await _voice.initializeLocalVoices();
      final selected = _voice.selectedLocalVoiceId;
      final installed = <String>{};
      for (final option in _voice.localVoices) {
        if (await _voice.isLocalVoiceInstalled(option.id)) installed.add(option.id);
      }
      await _voice.initialize();
      if (mounted) {
        setState(() {
          _selectedLocalVoice = selected;
          _installedLocalVoices
            ..clear()
            ..addAll(installed);
          _voiceDiagnostic = _voice.ttsStatus;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _voiceDiagnostic = 'خطای آماده‌سازی صدا: $error');
    }
  }

  Future<void> _selectLocalVoice(String id) async {
    await _voice.selectLocalVoice(id);
    if (!mounted) return;
    setState(() {
      _selectedLocalVoice = id;
      _status = _installedLocalVoices.contains(id)
          ? 'صدای انتخاب‌شده آماده است؛ از این پس گفتار آفلاین با همین صدا پخش می‌شود.'
          : 'صدای انتخاب‌شده هنوز نصب نیست؛ آن را از همین بخش دانلود کن.';
    });
  }

  Future<void> _downloadSelectedLocalVoice() async {
    if (_downloadingLocalVoice || _installedLocalVoices.contains(_selectedLocalVoice)) return;
    setState(() {
      _downloadingLocalVoice = true;
      _voiceDownloadProgress = 0;
      _status = 'در حال دانلود مدل صدای فارسی؛ برنامه را نبند.';
    });
    try {
      await _voice.downloadLocalVoice(
        _selectedLocalVoice,
        onProgress: (progress) {
          if (mounted) setState(() => _voiceDownloadProgress = progress);
        },
      );
      if (!mounted) return;
      setState(() {
        _installedLocalVoices.add(_selectedLocalVoice);
        _voiceDownloadProgress = 1;
        _status = 'مدل دانلود و صحت‌سنجی شد؛ صدای آفلاین آمادهٔ استفاده است.';
        _voiceDiagnostic = 'صدای آفلاین ${_voice.selectedLocalVoiceId} نصب شد؛ گفتار بعدی به‌صورت محلی تولید می‌شود.';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = 'دانلود صدا ناموفق بود: $error';
          _voiceDiagnostic = 'خطای دانلود مدل صدا: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _downloadingLocalVoice = false);
    }
  }

  @override
  void dispose() {
    _continuousRestartTimer?.cancel();
    _continuousVoice.dispose();
    _message.dispose();
    _memoryKey.dispose();
    _voice.dispose();
    unawaited(_pluginPlatform.dispose());
    unawaited(_bleTransport.dispose());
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
    if (!enabled && _continuousEnabled) await _setContinuousEnabled(false);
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
    if (_continuousEnabled) {
      setState(() => _status = 'مکالمهٔ دائمی فعال است؛ برای صحبت، نام «مایکل» را صدا بزن.');
      return;
    }
    _continuousRestartTimer?.cancel();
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
      final command = MichaelCommandParser.parse(text, pluginRegistry: _pluginsReady ? _pluginPlatform.registry : null);
      if (command != null) {
        final response = await _handleParsedCommand(command);
        setState(() {
          _answer = response;
          _status = command.type == MichaelCommandType.pluginSkill ? 'فرمان افزونه اجرا شد' : 'فرمان محلی شناسایی شد';
        });
        await _speakAnswer(response);
      } else {
        setState(() => _status = 'در حال پرسیدن از هوش مصنوعی...');
        final response = await _askMichael(text);
        if (!mounted) return;
        setState(() {
          _answer = response;
          _status = _providerStatus();
        });
        await _speakAnswer(response);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_continuousEnabled) _scheduleContinuousRestart();
      }
    }
  }

  Future<void> _sendText() async {
    final text = _message.text.trim();
    if (text.isEmpty || _busy) return;
    _continuousRestartTimer?.cancel();
    // A previous TTS playback must never keep the chat locked.
    await _voice.stopSpeaking();
    if (_continuousEnabled) await _continuousVoice.stop();
    if (!mounted) return;
    _message.clear();
    setState(() {
      _busy = true;
      _status = 'در حال ارتباط با هوش مصنوعی...';
      _transcript = text;
    });
    try {
      final command = MichaelCommandParser.parse(text, pluginRegistry: _pluginsReady ? _pluginPlatform.registry : null);
      final response = command == null ? await _askMichael(text) : await _handleParsedCommand(command);
      if (!mounted) return;
      _conversationHistory.addAll([
        {'role': 'user', 'content': text},
        {'role': 'assistant', 'content': response},
      ]);
      if (_conversationHistory.length > 12) {
        _conversationHistory.removeRange(0, _conversationHistory.length - 12);
      }
      setState(() {
        _answer = response;
        _status = command == null ? _providerStatus() : 'فرمان مایکل / افزونه';
      });
      final resumeWakeListening = _continuousEnabled;
      final speechTask = _speakAnswer(response);
      if (resumeWakeListening) {
        // Keep the UI responsive while speaking; resume the microphone only
        // after playback finishes so the recognizer does not hear its own voice.
        unawaited(speechTask.whenComplete(() {
          if (mounted && _continuousEnabled) {
            _scheduleContinuousRestart(delay: const Duration(milliseconds: 700));
          }
        }));
      } else {
        // Text chat remains usable even if a speech engine hangs.
        unawaited(speechTask);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        // In continuous mode, the speech completion callback resumes listening.
      }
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
            IconButton(
              tooltip: 'بینایی واقعی دوربین و تشخیص افراد و اشیا',
              icon: const Icon(Icons.camera_alt_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MichaelVisionPage()),
              ),
            ),
            IconButton(
              tooltip: 'مدیریت افزونه‌ها',
              icon: const Icon(Icons.extension_outlined),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => MichaelPluginManagerPage(platform: _pluginPlatform),
                ));
                if (mounted) setState(() {
                  _pluginStatus = 'مدیر افزونه آماده است؛ ${_pluginPlatform.plugins.length} افزونه نصب‌شده';
                });
              },
            ),
            IconButton(
              tooltip: 'آزمایشگاه شبیه‌سازی ربات',
              icon: const Icon(Icons.precision_manufacturing_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MichaelRobotLabPage()),
              ),
            ),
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
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            _heroPanel(),
            const SizedBox(height: 14),
            _panel(
              'افزونه‌های مایکل',
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.extension, color: Color(0xFF62D7C4)),
                title: Text(_pluginStatus),
                subtitle: Text(_pluginsReady ? '${_pluginPlatform.plugins.where((plugin) => plugin.enabled).length} افزونه فعال · فرمان‌های صوتی افزونه در مکالمه اصلی قابل استفاده‌اند' : 'تا آماده‌شدن مدیر افزونه، فرمان‌های افزونه اجرا نمی‌شوند.'),
                trailing: IconButton(
                  tooltip: 'مدیریت افزونه‌ها',
                  icon: const Icon(Icons.settings),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => MichaelPluginManagerPage(platform: _pluginPlatform),
                  )),
                ),
              ),
            ),
            const SizedBox(height: 12),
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
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _continuousEnabled,
                    onChanged: _busy ? null : _setContinuousEnabled,
                    secondary: Icon(
                      _continuousEnabled ? Icons.hearing : Icons.hearing_disabled,
                      color: _continuousEnabled ? Colors.greenAccent : Colors.orange,
                    ),
                    title: const Text('بیدارباش مایکل حتی با صفحه خاموش'),
                    subtitle: Text(_continuousEnabled
                        ? 'سرویس پس‌زمینه و اعلان دائمی فعال است؛ بگو «مایکل».'
                        : 'با فعال‌سازی، مایکل در پس‌زمینه و هنگام خاموشی صفحه منتظر نام خودش می‌ماند.'),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _auraEyesEnabled,
                    onChanged: _setAuraEyesEnabled,
                    secondary: Icon(
                      _auraEyesEnabled ? Icons.remove_red_eye_outlined : Icons.visibility_off_outlined,
                      color: const Color(0xFF62D7C4),
                    ),
                    title: const Text('انیمیشن چشم‌های Aura مایکل'),
                    subtitle: Text(_auraEyesEnabled
                        ? 'روشن؛ چشم‌ها هنگام شنیدن، فکرکردن و صحبت‌کردن واکنش نشان می‌دهند.'
                        : 'خاموش؛ انیمیشن چشم‌ها نمایش داده نمی‌شود.'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            MichaelBleControlPanel(transport: _bleTransport),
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
                  const SizedBox(height: 12),
                  const Text('انتخاب صدای آفلاین فارسی'),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: _selectedLocalVoice,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _voice.localVoices.map((option) {
                      final installed = _installedLocalVoices.contains(option.id);
                      return DropdownMenuItem<String>(
                        value: option.id,
                        child: Text(
                          '${option.name} · ${installed ? 'نصب شده' : 'حدود ۶۷ مگابایت'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: _downloadingLocalVoice
                        ? null
                        : (id) {
                            if (id != null) _selectLocalVoice(id);
                          },
                  ),
                  const SizedBox(height: 8),
                  if (_downloadingLocalVoice) ...[
                    LinearProgressIndicator(value: _voiceDownloadProgress),
                    const SizedBox(height: 4),
                    Text(
                      'دانلود: ${(_voiceDownloadProgress * 100).toStringAsFixed(0)}٪',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: (_downloadingLocalVoice ||
                              _installedLocalVoices.contains(_selectedLocalVoice))
                          ? null
                          : _downloadSelectedLocalVoice,
                      icon: _downloadingLocalVoice
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download),
                      label: Text(_installedLocalVoices.contains(_selectedLocalVoice)
                          ? 'صدای انتخاب‌شده نصب است'
                          : 'دانلود صدای انتخاب‌شده در مایکل'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'هر صدا جداگانه و فقط با درخواست تو دانلود می‌شود. پس از نصب، گفتار آن صدا بدون اینترنت کار می‌کند.',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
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
              'حافظهٔ بلندمدت مایکل',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _memoryStatus,
                    style: TextStyle(
                      color: _memoryConnected ? Colors.lightGreenAccent : Colors.white70,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _memoryKey,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      hintText: 'کد دسترسی خصوصی حافظه',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _busy ? null : _connectMemory,
                      icon: const Icon(Icons.cloud_sync),
                      label: Text(_memoryConnected ? 'همگام‌سازی دوبارهٔ حافظه' : 'اتصال حافظهٔ موجود'),
                    ),
                  ),
                  const Text(
                    'اطلاعات در Supabase نگهداری می‌شود؛ کلید دسترسی فقط در فضای امن خود گوشی ذخیره می‌شود.',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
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

  Widget _heroPanel() => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [
              Color(0xFF173E4A),
              Color(0xFF172A40),
              Color(0xFF121B2C),
            ],
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
          ),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xFF315365)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 22,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 148,
                  height: 104,
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF020A12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF00DFF5).withOpacity(0.62)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x4400DFF5),
                        blurRadius: 18,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: MichaelAuraEyes(
                    enabled: _auraEyesEnabled,
                    mood: _auraEyeMood,
                  ),
                ),
                const SizedBox(width: 13),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'مایکل',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'دستیار هوشمند صوتی و رباتیک',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (_busy)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF62D7C4),
                    ),
                  )
                else
                  const Icon(Icons.verified_user_outlined, color: Color(0xFF62D7C4)),
              ],
            ),
            const SizedBox(height: 18),
            const Text(
              'وضعیت سامانه',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _statusPill(
                  Icons.hearing_rounded,
                  _continuousEnabled ? 'آماده شنیدن' : 'شنود خاموش',
                  _continuousEnabled ? const Color(0xFF62D7C4) : Colors.white70,
                ),
                _statusPill(
                  Icons.memory_rounded,
                  _memoryConnected ? 'حافظه متصل' : 'حافظه متصل نیست',
                  _memoryConnected ? const Color(0xFF62D7C4) : Colors.white70,
                ),
                _statusPill(
                  Icons.bluetooth_rounded,
                  _bleTransport.isConnected ? 'BLE متصل' : 'BLE قطع',
                  _bleTransport.isConnected ? const Color(0xFF8EA8FF) : Colors.white70,
                ),
              ],
            ),
          ],
        ),
      );

  Widget _statusPill(IconData icon, String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.10),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: color.withOpacity(0.30)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  Widget _panel(String title, Widget child) => Card(
        color: const Color(0xFF111C2B),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Color(0xFF26364B)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 9),
              Container(
                width: 34,
                height: 3,
                decoration: BoxDecoration(
                  color: const Color(0xFF62D7C4),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      );
}
)
        .hasMatch(text);
    final no = RegExp(r'^(نه|خیر|لغو|منظورم این نبود|نه فعلا)    if (command.type == MichaelCommandType.pluginSkill) {
      final pluginId = command.pluginId;
      final commandId = command.pluginCommandId;
      if (!_pluginsReady || pluginId == null || commandId == null) {
        return 'مدیر افزونه آماده نیست یا شناسه فرمان افزونه ناقص است.';
      }
      try {
        return await _pluginPlatform.executeCommand(
          pluginId: pluginId,
          commandId: commandId,
        );
      } catch (error) {
        return 'اجرای افزونه با خطا روبه‌رو شد: $error';
      }
    }
    if (command.type == MichaelCommandType.followLine ||
        command.type == MichaelCommandType.footballMode) {
      final mode = command.type == MichaelCommandType.followLine
          ? MichaelTrackingMode.line
          : MichaelTrackingMode.football;
      if (mounted) {
        unawaited(Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => MichaelRobotSkillsPage(initialMode: mode)),
        ));
      }
      return mode == MichaelTrackingMode.line
          ? 'ردیابی زنده خط فعال شد؛ رنگ خط را از مرکز تصویر نمونه‌برداری کن. در صورت گم‌شدن خط، فرمان توقف صادر می‌شود.'
          : 'حالت فوتبالیست فعال شد؛ رنگ توپ را از مرکز تصویر نمونه‌برداری کن. ابتدا توپ را پیدا و دنبال می‌کنم؛ حرکت خودکار تا تأیید سخت‌افزار و ایمنی غیرفعال است.';
    }
    if (command.type == MichaelCommandType.searchPerson ||
        command.type == MichaelCommandType.identifyScene) {
      if (mounted) {
        unawaited(Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const MichaelVisionPage()),
        ));
      }
      return command.type == MichaelCommandType.searchPerson
          ? 'صفحه بینایی باز شد؛ دوربین را به محیط بگیر و عکس بگیر تا چهره‌های قابل مشاهده را جست‌وجو کنم.'
          : 'صفحه بینایی باز شد؛ عکس بگیر تا چهره‌ها و دسته‌بندی‌های عمومی اشیا را روی گوشی بررسی کنم.';
    }
    if (command.type == MichaelCommandType.stop) {
      if (!_bleTransport.isConnected) {
        return 'فرمان توقف شناسایی شد؛ ربات از طریق BLE متصل نیست. اگر لینک قبلاً قطع شده باشد، watchdog روی ESP32 باید موتورها را متوقف کند.';
      }
      try {
        await _bleTransport.sendStop();
        return 'فرمان STOP از طریق BLE به کنترلر مایکل ارسال شد.';
      } catch (error) {
        return 'ارسال STOP از طریق BLE ناموفق بود: $error';
      }
    }

    if (!_bleTransport.isConnected) {
      return 'فرمان حرکتی شناسایی شد؛ اتصال BLE برقرار نیست و هیچ حرکتی انجام نمی‌شود.';
    }
    return 'فرمان حرکتی شناسایی شد؛ اتصال BLE برقرار است، اما خروجی موتورها تا تأیید سخت‌افزار قفل است.';
  }

  Future<void> _initializeVoice() async {
    try {
      await _voice.initializeLocalVoices();
      final selected = _voice.selectedLocalVoiceId;
      final installed = <String>{};
      for (final option in _voice.localVoices) {
        if (await _voice.isLocalVoiceInstalled(option.id)) installed.add(option.id);
      }
      await _voice.initialize();
      if (mounted) {
        setState(() {
          _selectedLocalVoice = selected;
          _installedLocalVoices
            ..clear()
            ..addAll(installed);
          _voiceDiagnostic = _voice.ttsStatus;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _voiceDiagnostic = 'خطای آماده‌سازی صدا: $error');
    }
  }

  Future<void> _selectLocalVoice(String id) async {
    await _voice.selectLocalVoice(id);
    if (!mounted) return;
    setState(() {
      _selectedLocalVoice = id;
      _status = _installedLocalVoices.contains(id)
          ? 'صدای انتخاب‌شده آماده است؛ از این پس گفتار آفلاین با همین صدا پخش می‌شود.'
          : 'صدای انتخاب‌شده هنوز نصب نیست؛ آن را از همین بخش دانلود کن.';
    });
  }

  Future<void> _downloadSelectedLocalVoice() async {
    if (_downloadingLocalVoice || _installedLocalVoices.contains(_selectedLocalVoice)) return;
    setState(() {
      _downloadingLocalVoice = true;
      _voiceDownloadProgress = 0;
      _status = 'در حال دانلود مدل صدای فارسی؛ برنامه را نبند.';
    });
    try {
      await _voice.downloadLocalVoice(
        _selectedLocalVoice,
        onProgress: (progress) {
          if (mounted) setState(() => _voiceDownloadProgress = progress);
        },
      );
      if (!mounted) return;
      setState(() {
        _installedLocalVoices.add(_selectedLocalVoice);
        _voiceDownloadProgress = 1;
        _status = 'مدل دانلود و صحت‌سنجی شد؛ صدای آفلاین آمادهٔ استفاده است.';
        _voiceDiagnostic = 'صدای آفلاین ${_voice.selectedLocalVoiceId} نصب شد؛ گفتار بعدی به‌صورت محلی تولید می‌شود.';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = 'دانلود صدا ناموفق بود: $error';
          _voiceDiagnostic = 'خطای دانلود مدل صدا: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _downloadingLocalVoice = false);
    }
  }

  @override
  void dispose() {
    _continuousRestartTimer?.cancel();
    _continuousVoice.dispose();
    _message.dispose();
    _memoryKey.dispose();
    _voice.dispose();
    unawaited(_pluginPlatform.dispose());
    unawaited(_bleTransport.dispose());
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
    if (!enabled && _continuousEnabled) await _setContinuousEnabled(false);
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
    if (_continuousEnabled) {
      setState(() => _status = 'مکالمهٔ دائمی فعال است؛ برای صحبت، نام «مایکل» را صدا بزن.');
      return;
    }
    _continuousRestartTimer?.cancel();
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
      final command = MichaelCommandParser.parse(text, pluginRegistry: _pluginsReady ? _pluginPlatform.registry : null);
      if (command != null) {
        final response = await _handleParsedCommand(command);
        setState(() {
          _answer = response;
          _status = command.type == MichaelCommandType.pluginSkill ? 'فرمان افزونه اجرا شد' : 'فرمان محلی شناسایی شد';
        });
        await _speakAnswer(response);
      } else {
        setState(() => _status = 'در حال پرسیدن از هوش مصنوعی...');
        final response = await _askMichael(text);
        if (!mounted) return;
        setState(() {
          _answer = response;
          _status = _providerStatus();
        });
        await _speakAnswer(response);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_continuousEnabled) _scheduleContinuousRestart();
      }
    }
  }

  Future<void> _sendText() async {
    final text = _message.text.trim();
    if (text.isEmpty || _busy) return;
    _continuousRestartTimer?.cancel();
    // A previous TTS playback must never keep the chat locked.
    await _voice.stopSpeaking();
    if (_continuousEnabled) await _continuousVoice.stop();
    if (!mounted) return;
    _message.clear();
    setState(() {
      _busy = true;
      _status = 'در حال ارتباط با هوش مصنوعی...';
      _transcript = text;
    });
    try {
      final command = MichaelCommandParser.parse(text, pluginRegistry: _pluginsReady ? _pluginPlatform.registry : null);
      final response = command == null ? await _askMichael(text) : await _handleParsedCommand(command);
      if (!mounted) return;
      _conversationHistory.addAll([
        {'role': 'user', 'content': text},
        {'role': 'assistant', 'content': response},
      ]);
      if (_conversationHistory.length > 12) {
        _conversationHistory.removeRange(0, _conversationHistory.length - 12);
      }
      setState(() {
        _answer = response;
        _status = command == null ? _providerStatus() : 'فرمان مایکل / افزونه';
      });
      final resumeWakeListening = _continuousEnabled;
      final speechTask = _speakAnswer(response);
      if (resumeWakeListening) {
        // Keep the UI responsive while speaking; resume the microphone only
        // after playback finishes so the recognizer does not hear its own voice.
        unawaited(speechTask.whenComplete(() {
          if (mounted && _continuousEnabled) {
            _scheduleContinuousRestart(delay: const Duration(milliseconds: 700));
          }
        }));
      } else {
        // Text chat remains usable even if a speech engine hangs.
        unawaited(speechTask);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        // In continuous mode, the speech completion callback resumes listening.
      }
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
            IconButton(
              tooltip: 'بینایی واقعی دوربین و تشخیص افراد و اشیا',
              icon: const Icon(Icons.camera_alt_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MichaelVisionPage()),
              ),
            ),
            IconButton(
              tooltip: 'مدیریت افزونه‌ها',
              icon: const Icon(Icons.extension_outlined),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => MichaelPluginManagerPage(platform: _pluginPlatform),
                ));
                if (mounted) setState(() {
                  _pluginStatus = 'مدیر افزونه آماده است؛ ${_pluginPlatform.plugins.length} افزونه نصب‌شده';
                });
              },
            ),
            IconButton(
              tooltip: 'آزمایشگاه شبیه‌سازی ربات',
              icon: const Icon(Icons.precision_manufacturing_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MichaelRobotLabPage()),
              ),
            ),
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
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            _heroPanel(),
            const SizedBox(height: 14),
            _panel(
              'افزونه‌های مایکل',
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.extension, color: Color(0xFF62D7C4)),
                title: Text(_pluginStatus),
                subtitle: Text(_pluginsReady ? '${_pluginPlatform.plugins.where((plugin) => plugin.enabled).length} افزونه فعال · فرمان‌های صوتی افزونه در مکالمه اصلی قابل استفاده‌اند' : 'تا آماده‌شدن مدیر افزونه، فرمان‌های افزونه اجرا نمی‌شوند.'),
                trailing: IconButton(
                  tooltip: 'مدیریت افزونه‌ها',
                  icon: const Icon(Icons.settings),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => MichaelPluginManagerPage(platform: _pluginPlatform),
                  )),
                ),
              ),
            ),
            const SizedBox(height: 12),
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
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _continuousEnabled,
                    onChanged: _busy ? null : _setContinuousEnabled,
                    secondary: Icon(
                      _continuousEnabled ? Icons.hearing : Icons.hearing_disabled,
                      color: _continuousEnabled ? Colors.greenAccent : Colors.orange,
                    ),
                    title: const Text('بیدارباش مایکل حتی با صفحه خاموش'),
                    subtitle: Text(_continuousEnabled
                        ? 'سرویس پس‌زمینه و اعلان دائمی فعال است؛ بگو «مایکل».'
                        : 'با فعال‌سازی، مایکل در پس‌زمینه و هنگام خاموشی صفحه منتظر نام خودش می‌ماند.'),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _auraEyesEnabled,
                    onChanged: _setAuraEyesEnabled,
                    secondary: Icon(
                      _auraEyesEnabled ? Icons.remove_red_eye_outlined : Icons.visibility_off_outlined,
                      color: const Color(0xFF62D7C4),
                    ),
                    title: const Text('انیمیشن چشم‌های Aura مایکل'),
                    subtitle: Text(_auraEyesEnabled
                        ? 'روشن؛ چشم‌ها هنگام شنیدن، فکرکردن و صحبت‌کردن واکنش نشان می‌دهند.'
                        : 'خاموش؛ انیمیشن چشم‌ها نمایش داده نمی‌شود.'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            MichaelBleControlPanel(transport: _bleTransport),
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
                  const SizedBox(height: 12),
                  const Text('انتخاب صدای آفلاین فارسی'),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: _selectedLocalVoice,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _voice.localVoices.map((option) {
                      final installed = _installedLocalVoices.contains(option.id);
                      return DropdownMenuItem<String>(
                        value: option.id,
                        child: Text(
                          '${option.name} · ${installed ? 'نصب شده' : 'حدود ۶۷ مگابایت'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: _downloadingLocalVoice
                        ? null
                        : (id) {
                            if (id != null) _selectLocalVoice(id);
                          },
                  ),
                  const SizedBox(height: 8),
                  if (_downloadingLocalVoice) ...[
                    LinearProgressIndicator(value: _voiceDownloadProgress),
                    const SizedBox(height: 4),
                    Text(
                      'دانلود: ${(_voiceDownloadProgress * 100).toStringAsFixed(0)}٪',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: (_downloadingLocalVoice ||
                              _installedLocalVoices.contains(_selectedLocalVoice))
                          ? null
                          : _downloadSelectedLocalVoice,
                      icon: _downloadingLocalVoice
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download),
                      label: Text(_installedLocalVoices.contains(_selectedLocalVoice)
                          ? 'صدای انتخاب‌شده نصب است'
                          : 'دانلود صدای انتخاب‌شده در مایکل'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'هر صدا جداگانه و فقط با درخواست تو دانلود می‌شود. پس از نصب، گفتار آن صدا بدون اینترنت کار می‌کند.',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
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
              'حافظهٔ بلندمدت مایکل',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _memoryStatus,
                    style: TextStyle(
                      color: _memoryConnected ? Colors.lightGreenAccent : Colors.white70,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _memoryKey,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      hintText: 'کد دسترسی خصوصی حافظه',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _busy ? null : _connectMemory,
                      icon: const Icon(Icons.cloud_sync),
                      label: Text(_memoryConnected ? 'همگام‌سازی دوبارهٔ حافظه' : 'اتصال حافظهٔ موجود'),
                    ),
                  ),
                  const Text(
                    'اطلاعات در Supabase نگهداری می‌شود؛ کلید دسترسی فقط در فضای امن خود گوشی ذخیره می‌شود.',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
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

  Widget _heroPanel() => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [
              Color(0xFF173E4A),
              Color(0xFF172A40),
              Color(0xFF121B2C),
            ],
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
          ),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xFF315365)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 22,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 148,
                  height: 104,
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF020A12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF00DFF5).withOpacity(0.62)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x4400DFF5),
                        blurRadius: 18,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: MichaelAuraEyes(
                    enabled: _auraEyesEnabled,
                    mood: _auraEyeMood,
                  ),
                ),
                const SizedBox(width: 13),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'مایکل',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'دستیار هوشمند صوتی و رباتیک',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (_busy)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF62D7C4),
                    ),
                  )
                else
                  const Icon(Icons.verified_user_outlined, color: Color(0xFF62D7C4)),
              ],
            ),
            const SizedBox(height: 18),
            const Text(
              'وضعیت سامانه',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _statusPill(
                  Icons.hearing_rounded,
                  _continuousEnabled ? 'آماده شنیدن' : 'شنود خاموش',
                  _continuousEnabled ? const Color(0xFF62D7C4) : Colors.white70,
                ),
                _statusPill(
                  Icons.memory_rounded,
                  _memoryConnected ? 'حافظه متصل' : 'حافظه متصل نیست',
                  _memoryConnected ? const Color(0xFF62D7C4) : Colors.white70,
                ),
                _statusPill(
                  Icons.bluetooth_rounded,
                  _bleTransport.isConnected ? 'BLE متصل' : 'BLE قطع',
                  _bleTransport.isConnected ? const Color(0xFF8EA8FF) : Colors.white70,
                ),
              ],
            ),
          ],
        ),
      );

  Widget _statusPill(IconData icon, String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.10),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: color.withOpacity(0.30)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  Widget _panel(String title, Widget child) => Card(
        color: const Color(0xFF111C2B),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Color(0xFF26364B)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 9),
              Container(
                width: 34,
                height: 3,
                decoration: BoxDecoration(
                  color: const Color(0xFF62D7C4),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      );
}
)
        .hasMatch(text);

    if (_footballMatchStage == 1) {
      if (no) {
        _footballMatchStage = 0;
        _footballMatchSetup.clear();
        return 'باشه؛ مسابقه‌ای شروع نمی‌کنم. هر وقت آماده بودی بگو چه کاری انجام بدهم.';
      }
      if (!yes) return 'برای اطمینان، لطفاً بگو بله مسابقه فوتبال شروع می‌شود یا نه.';
      _footballMatchStage = 2;
      return 'بسیار خوب. نام تیم خودت چیست؟';
    }

    if (no && _footballMatchStage > 1) {
      _footballMatchStage = 0;
      _footballMatchSetup.clear();
      return 'تنظیم مسابقه لغو شد. هر زمان خواستی دوباره «شروع مسابقه» را بنویس.';
    }

    switch (_footballMatchStage) {
      case 2:
        _footballMatchSetup['teamName'] = input.trim();
        _footballMatchStage = 3;
        return 'رنگ پیراهن تیم خودت چیست؟';
      case 3:
        _footballMatchSetup['teamJersey'] = input.trim();
        _footballMatchStage = 4;
        return 'رنگ شورت ورزشی تیم خودت چیست؟';
      case 4:
        _footballMatchSetup['teamShorts'] = input.trim();
        _footballMatchStage = 5;
        return 'نام تیم حریف چیست؟';
      case 5:
        _footballMatchSetup['opponentName'] = input.trim();
        _footballMatchStage = 6;
        return 'رنگ پیراهن تیم حریف چیست؟';
      case 6:
        _footballMatchSetup['opponentJersey'] = input.trim();
        _footballMatchStage = 7;
        return 'رنگ شورت تیم حریف چیست؟';
      case 7:
        _footballMatchSetup['opponentShorts'] = input.trim();
        _footballMatchStage = 8;
        return 'مدت مسابقه چند دقیقه است؟';
      case 8:
        final digits = input.replaceAll('۰','0').replaceAll('۱','1')
            .replaceAll('۲','2').replaceAll('۳','3').replaceAll('۴','4')
            .replaceAll('۵','5').replaceAll('۶','6').replaceAll('۷','7')
            .replaceAll('۸','8').replaceAll('۹','9');
        final match = RegExp(r'\\d{1,3}').firstMatch(digits);
        final minutes = match == null ? null : int.tryParse(match.group(0)!);
        if (minutes == null || minutes < 5 || minutes > 180) {
          return 'مدت مسابقه را به عددی بین ۵ تا ۱۸۰ دقیقه بگو.';
        }
        _footballMatchSetup['durationMinutes'] = '$minutes';
        _footballMatchStage = 9;
        return 'تنظیمات مسابقه آماده است:\\n'
            'تیم شما: ${_footballMatchSetup['teamName']}، پیراهن ${_footballMatchSetup['teamJersey']}، شورت ${_footballMatchSetup['teamShorts']}\\n'
            'حریف: ${_footballMatchSetup['opponentName']}، پیراهن ${_footballMatchSetup['opponentJersey']}، شورت ${_footballMatchSetup['opponentShorts']}\\n'
            'مدت: $minutes دقیقه\\n'
            'آیا این تنظیمات را تأیید می‌کنی تا مرحله آماده‌سازی و اتصال دوربین مسابقه را انجام بدهم؟';
      case 9:
        if (!yes) return 'برای ادامه، بگو «تأیید» یا «لغو».';
        _footballMatchStage = 0;
        final summary = Map<String, String>.from(_footballMatchSetup);
        _footballMatchSetup.clear();
        return 'تنظیمات مسابقه تأیید شد. اطلاعات ثبت‌شده: تیم ${summary['teamName']} با لباس ${summary['teamJersey']} و شورت ${summary['teamShorts']}؛ حریف ${summary['opponentName']} با لباس ${summary['opponentJersey']} و شورت ${summary['opponentShorts']}؛ مدت ${summary['durationMinutes']} دقیقه.\\n'
            'مرحله بعد باید سرویس زنده دوربین، تشخیص بازیکنان و توپ و تحلیل جریان مسابقه را فعال کند. در نسخه فعلی این اتصال زنده هنوز تکمیل نشده؛ بنابراین مسابقه را به‌اشتباه فعال‌شده اعلام نمی‌کنم.';
    }
    return null;
  }

  Future<String> _handleParsedCommand(MichaelCommand command) async {
    if (command.type == MichaelCommandType.pluginSkill) {
      final pluginId = command.pluginId;
      final commandId = command.pluginCommandId;
      if (!_pluginsReady || pluginId == null || commandId == null) {
        return 'مدیر افزونه آماده نیست یا شناسه فرمان افزونه ناقص است.';
      }
      try {
        return await _pluginPlatform.executeCommand(
          pluginId: pluginId,
          commandId: commandId,
        );
      } catch (error) {
        return 'اجرای افزونه با خطا روبه‌رو شد: $error';
      }
    }
    if (command.type == MichaelCommandType.followLine ||
        command.type == MichaelCommandType.footballMode) {
      final mode = command.type == MichaelCommandType.followLine
          ? MichaelTrackingMode.line
          : MichaelTrackingMode.football;
      if (mounted) {
        unawaited(Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => MichaelRobotSkillsPage(initialMode: mode)),
        ));
      }
      return mode == MichaelTrackingMode.line
          ? 'ردیابی زنده خط فعال شد؛ رنگ خط را از مرکز تصویر نمونه‌برداری کن. در صورت گم‌شدن خط، فرمان توقف صادر می‌شود.'
          : 'حالت فوتبالیست فعال شد؛ رنگ توپ را از مرکز تصویر نمونه‌برداری کن. ابتدا توپ را پیدا و دنبال می‌کنم؛ حرکت خودکار تا تأیید سخت‌افزار و ایمنی غیرفعال است.';
    }
    if (command.type == MichaelCommandType.searchPerson ||
        command.type == MichaelCommandType.identifyScene) {
      if (mounted) {
        unawaited(Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const MichaelVisionPage()),
        ));
      }
      return command.type == MichaelCommandType.searchPerson
          ? 'صفحه بینایی باز شد؛ دوربین را به محیط بگیر و عکس بگیر تا چهره‌های قابل مشاهده را جست‌وجو کنم.'
          : 'صفحه بینایی باز شد؛ عکس بگیر تا چهره‌ها و دسته‌بندی‌های عمومی اشیا را روی گوشی بررسی کنم.';
    }
    if (command.type == MichaelCommandType.stop) {
      if (!_bleTransport.isConnected) {
        return 'فرمان توقف شناسایی شد؛ ربات از طریق BLE متصل نیست. اگر لینک قبلاً قطع شده باشد، watchdog روی ESP32 باید موتورها را متوقف کند.';
      }
      try {
        await _bleTransport.sendStop();
        return 'فرمان STOP از طریق BLE به کنترلر مایکل ارسال شد.';
      } catch (error) {
        return 'ارسال STOP از طریق BLE ناموفق بود: $error';
      }
    }

    if (!_bleTransport.isConnected) {
      return 'فرمان حرکتی شناسایی شد؛ اتصال BLE برقرار نیست و هیچ حرکتی انجام نمی‌شود.';
    }
    return 'فرمان حرکتی شناسایی شد؛ اتصال BLE برقرار است، اما خروجی موتورها تا تأیید سخت‌افزار قفل است.';
  }

  Future<void> _initializeVoice() async {
    try {
      await _voice.initializeLocalVoices();
      final selected = _voice.selectedLocalVoiceId;
      final installed = <String>{};
      for (final option in _voice.localVoices) {
        if (await _voice.isLocalVoiceInstalled(option.id)) installed.add(option.id);
      }
      await _voice.initialize();
      if (mounted) {
        setState(() {
          _selectedLocalVoice = selected;
          _installedLocalVoices
            ..clear()
            ..addAll(installed);
          _voiceDiagnostic = _voice.ttsStatus;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _voiceDiagnostic = 'خطای آماده‌سازی صدا: $error');
    }
  }

  Future<void> _selectLocalVoice(String id) async {
    await _voice.selectLocalVoice(id);
    if (!mounted) return;
    setState(() {
      _selectedLocalVoice = id;
      _status = _installedLocalVoices.contains(id)
          ? 'صدای انتخاب‌شده آماده است؛ از این پس گفتار آفلاین با همین صدا پخش می‌شود.'
          : 'صدای انتخاب‌شده هنوز نصب نیست؛ آن را از همین بخش دانلود کن.';
    });
  }

  Future<void> _downloadSelectedLocalVoice() async {
    if (_downloadingLocalVoice || _installedLocalVoices.contains(_selectedLocalVoice)) return;
    setState(() {
      _downloadingLocalVoice = true;
      _voiceDownloadProgress = 0;
      _status = 'در حال دانلود مدل صدای فارسی؛ برنامه را نبند.';
    });
    try {
      await _voice.downloadLocalVoice(
        _selectedLocalVoice,
        onProgress: (progress) {
          if (mounted) setState(() => _voiceDownloadProgress = progress);
        },
      );
      if (!mounted) return;
      setState(() {
        _installedLocalVoices.add(_selectedLocalVoice);
        _voiceDownloadProgress = 1;
        _status = 'مدل دانلود و صحت‌سنجی شد؛ صدای آفلاین آمادهٔ استفاده است.';
        _voiceDiagnostic = 'صدای آفلاین ${_voice.selectedLocalVoiceId} نصب شد؛ گفتار بعدی به‌صورت محلی تولید می‌شود.';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = 'دانلود صدا ناموفق بود: $error';
          _voiceDiagnostic = 'خطای دانلود مدل صدا: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _downloadingLocalVoice = false);
    }
  }

  @override
  void dispose() {
    _continuousRestartTimer?.cancel();
    _continuousVoice.dispose();
    _message.dispose();
    _memoryKey.dispose();
    _voice.dispose();
    unawaited(_pluginPlatform.dispose());
    unawaited(_bleTransport.dispose());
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
    if (!enabled && _continuousEnabled) await _setContinuousEnabled(false);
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
    if (_continuousEnabled) {
      setState(() => _status = 'مکالمهٔ دائمی فعال است؛ برای صحبت، نام «مایکل» را صدا بزن.');
      return;
    }
    _continuousRestartTimer?.cancel();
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
      final command = MichaelCommandParser.parse(text, pluginRegistry: _pluginsReady ? _pluginPlatform.registry : null);
      if (command != null) {
        final response = await _handleParsedCommand(command);
        setState(() {
          _answer = response;
          _status = command.type == MichaelCommandType.pluginSkill ? 'فرمان افزونه اجرا شد' : 'فرمان محلی شناسایی شد';
        });
        await _speakAnswer(response);
      } else {
        setState(() => _status = 'در حال پرسیدن از هوش مصنوعی...');
        final response = await _askMichael(text);
        if (!mounted) return;
        setState(() {
          _answer = response;
          _status = _providerStatus();
        });
        await _speakAnswer(response);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_continuousEnabled) _scheduleContinuousRestart();
      }
    }
  }

  Future<void> _sendText() async {
    final text = _message.text.trim();
    if (text.isEmpty || _busy) return;
    _continuousRestartTimer?.cancel();
    // A previous TTS playback must never keep the chat locked.
    await _voice.stopSpeaking();
    if (_continuousEnabled) await _continuousVoice.stop();
    if (!mounted) return;
    _message.clear();
    setState(() {
      _busy = true;
      _status = 'در حال ارتباط با هوش مصنوعی...';
      _transcript = text;
    });
    try {
      final command = MichaelCommandParser.parse(text, pluginRegistry: _pluginsReady ? _pluginPlatform.registry : null);
      final response = command == null ? await _askMichael(text) : await _handleParsedCommand(command);
      if (!mounted) return;
      _conversationHistory.addAll([
        {'role': 'user', 'content': text},
        {'role': 'assistant', 'content': response},
      ]);
      if (_conversationHistory.length > 12) {
        _conversationHistory.removeRange(0, _conversationHistory.length - 12);
      }
      setState(() {
        _answer = response;
        _status = command == null ? _providerStatus() : 'فرمان مایکل / افزونه';
      });
      final resumeWakeListening = _continuousEnabled;
      final speechTask = _speakAnswer(response);
      if (resumeWakeListening) {
        // Keep the UI responsive while speaking; resume the microphone only
        // after playback finishes so the recognizer does not hear its own voice.
        unawaited(speechTask.whenComplete(() {
          if (mounted && _continuousEnabled) {
            _scheduleContinuousRestart(delay: const Duration(milliseconds: 700));
          }
        }));
      } else {
        // Text chat remains usable even if a speech engine hangs.
        unawaited(speechTask);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        // In continuous mode, the speech completion callback resumes listening.
      }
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
            IconButton(
              tooltip: 'بینایی واقعی دوربین و تشخیص افراد و اشیا',
              icon: const Icon(Icons.camera_alt_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MichaelVisionPage()),
              ),
            ),
            IconButton(
              tooltip: 'مدیریت افزونه‌ها',
              icon: const Icon(Icons.extension_outlined),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => MichaelPluginManagerPage(platform: _pluginPlatform),
                ));
                if (mounted) setState(() {
                  _pluginStatus = 'مدیر افزونه آماده است؛ ${_pluginPlatform.plugins.length} افزونه نصب‌شده';
                });
              },
            ),
            IconButton(
              tooltip: 'آزمایشگاه شبیه‌سازی ربات',
              icon: const Icon(Icons.precision_manufacturing_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MichaelRobotLabPage()),
              ),
            ),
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
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            _heroPanel(),
            const SizedBox(height: 14),
            _panel(
              'افزونه‌های مایکل',
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.extension, color: Color(0xFF62D7C4)),
                title: Text(_pluginStatus),
                subtitle: Text(_pluginsReady ? '${_pluginPlatform.plugins.where((plugin) => plugin.enabled).length} افزونه فعال · فرمان‌های صوتی افزونه در مکالمه اصلی قابل استفاده‌اند' : 'تا آماده‌شدن مدیر افزونه، فرمان‌های افزونه اجرا نمی‌شوند.'),
                trailing: IconButton(
                  tooltip: 'مدیریت افزونه‌ها',
                  icon: const Icon(Icons.settings),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => MichaelPluginManagerPage(platform: _pluginPlatform),
                  )),
                ),
              ),
            ),
            const SizedBox(height: 12),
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
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _continuousEnabled,
                    onChanged: _busy ? null : _setContinuousEnabled,
                    secondary: Icon(
                      _continuousEnabled ? Icons.hearing : Icons.hearing_disabled,
                      color: _continuousEnabled ? Colors.greenAccent : Colors.orange,
                    ),
                    title: const Text('بیدارباش مایکل حتی با صفحه خاموش'),
                    subtitle: Text(_continuousEnabled
                        ? 'سرویس پس‌زمینه و اعلان دائمی فعال است؛ بگو «مایکل».'
                        : 'با فعال‌سازی، مایکل در پس‌زمینه و هنگام خاموشی صفحه منتظر نام خودش می‌ماند.'),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _auraEyesEnabled,
                    onChanged: _setAuraEyesEnabled,
                    secondary: Icon(
                      _auraEyesEnabled ? Icons.remove_red_eye_outlined : Icons.visibility_off_outlined,
                      color: const Color(0xFF62D7C4),
                    ),
                    title: const Text('انیمیشن چشم‌های Aura مایکل'),
                    subtitle: Text(_auraEyesEnabled
                        ? 'روشن؛ چشم‌ها هنگام شنیدن، فکرکردن و صحبت‌کردن واکنش نشان می‌دهند.'
                        : 'خاموش؛ انیمیشن چشم‌ها نمایش داده نمی‌شود.'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            MichaelBleControlPanel(transport: _bleTransport),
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
                  const SizedBox(height: 12),
                  const Text('انتخاب صدای آفلاین فارسی'),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: _selectedLocalVoice,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _voice.localVoices.map((option) {
                      final installed = _installedLocalVoices.contains(option.id);
                      return DropdownMenuItem<String>(
                        value: option.id,
                        child: Text(
                          '${option.name} · ${installed ? 'نصب شده' : 'حدود ۶۷ مگابایت'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: _downloadingLocalVoice
                        ? null
                        : (id) {
                            if (id != null) _selectLocalVoice(id);
                          },
                  ),
                  const SizedBox(height: 8),
                  if (_downloadingLocalVoice) ...[
                    LinearProgressIndicator(value: _voiceDownloadProgress),
                    const SizedBox(height: 4),
                    Text(
                      'دانلود: ${(_voiceDownloadProgress * 100).toStringAsFixed(0)}٪',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: (_downloadingLocalVoice ||
                              _installedLocalVoices.contains(_selectedLocalVoice))
                          ? null
                          : _downloadSelectedLocalVoice,
                      icon: _downloadingLocalVoice
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download),
                      label: Text(_installedLocalVoices.contains(_selectedLocalVoice)
                          ? 'صدای انتخاب‌شده نصب است'
                          : 'دانلود صدای انتخاب‌شده در مایکل'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'هر صدا جداگانه و فقط با درخواست تو دانلود می‌شود. پس از نصب، گفتار آن صدا بدون اینترنت کار می‌کند.',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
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
              'حافظهٔ بلندمدت مایکل',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _memoryStatus,
                    style: TextStyle(
                      color: _memoryConnected ? Colors.lightGreenAccent : Colors.white70,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _memoryKey,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      hintText: 'کد دسترسی خصوصی حافظه',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _busy ? null : _connectMemory,
                      icon: const Icon(Icons.cloud_sync),
                      label: Text(_memoryConnected ? 'همگام‌سازی دوبارهٔ حافظه' : 'اتصال حافظهٔ موجود'),
                    ),
                  ),
                  const Text(
                    'اطلاعات در Supabase نگهداری می‌شود؛ کلید دسترسی فقط در فضای امن خود گوشی ذخیره می‌شود.',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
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

  Widget _heroPanel() => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [
              Color(0xFF173E4A),
              Color(0xFF172A40),
              Color(0xFF121B2C),
            ],
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
          ),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xFF315365)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 22,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 148,
                  height: 104,
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF020A12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF00DFF5).withOpacity(0.62)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x4400DFF5),
                        blurRadius: 18,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: MichaelAuraEyes(
                    enabled: _auraEyesEnabled,
                    mood: _auraEyeMood,
                  ),
                ),
                const SizedBox(width: 13),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'مایکل',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'دستیار هوشمند صوتی و رباتیک',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (_busy)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF62D7C4),
                    ),
                  )
                else
                  const Icon(Icons.verified_user_outlined, color: Color(0xFF62D7C4)),
              ],
            ),
            const SizedBox(height: 18),
            const Text(
              'وضعیت سامانه',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _statusPill(
                  Icons.hearing_rounded,
                  _continuousEnabled ? 'آماده شنیدن' : 'شنود خاموش',
                  _continuousEnabled ? const Color(0xFF62D7C4) : Colors.white70,
                ),
                _statusPill(
                  Icons.memory_rounded,
                  _memoryConnected ? 'حافظه متصل' : 'حافظه متصل نیست',
                  _memoryConnected ? const Color(0xFF62D7C4) : Colors.white70,
                ),
                _statusPill(
                  Icons.bluetooth_rounded,
                  _bleTransport.isConnected ? 'BLE متصل' : 'BLE قطع',
                  _bleTransport.isConnected ? const Color(0xFF8EA8FF) : Colors.white70,
                ),
              ],
            ),
          ],
        ),
      );

  Widget _statusPill(IconData icon, String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.10),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: color.withOpacity(0.30)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  Widget _panel(String title, Widget child) => Card(
        color: const Color(0xFF111C2B),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Color(0xFF26364B)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 9),
              Container(
                width: 34,
                height: 3,
                decoration: BoxDecoration(
                  color: const Color(0xFF62D7C4),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      );
}
