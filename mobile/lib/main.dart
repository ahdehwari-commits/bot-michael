import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'services/michael_ai_client.dart';
import 'services/michael_update_page.dart';
import 'michael_personality_engine.dart';
import 'michael_personality_profile.dart';
import 'michael_personality_page.dart';
import 'michael_aura_eyes.dart';
import 'services/michael_memory_service.dart';
import 'services/michael_network_policy.dart';
import 'services/michael_continuous_voice_service.dart';
import 'services/michael_voice_service.dart';
import 'services/michael_android_compatibility.dart';
import 'services/robot_command_parser.dart';
import 'services/michael_persian_speech.dart';
import 'services/michael_ble_transport.dart';
import 'robot_lab_page.dart';
import 'michael_ble_control_panel.dart';
import 'michael_vision_page.dart';
import 'michael_robot_skills_page.dart';
import 'plugins/michael_plugin_platform.dart';
import 'plugins/michael_task_router.dart';
import 'plugins/michael_model_selector_panel.dart';
import 'plugins/michael_plugin_home_card.dart';
import 'plugins/michael_plugin_hardware_host.dart';
import 'plugins/michael_plugin_presentation_host.dart';
import 'plugins/michael_plugin_voice_output_host.dart';
import 'michael_plugin_manager_page.dart';
import 'michael_plugin_settings_page.dart';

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

class _MichaelHomePageState extends State<MichaelHomePage> with WidgetsBindingObserver {
  final MichaelVoiceService _voice = MichaelVoiceService();
  final MichaelContinuousVoiceService _continuousVoice = MichaelContinuousVoiceService();
  final MichaelAiClient _ai = MichaelAiClient();
  MichaelPersonalityProfile _personalityProfile = const MichaelPersonalityProfile();
  MichaelPersonalityEngine get _personality => MichaelPersonalityEngine(profile: _personalityProfile);
  final MichaelMemoryService _memory = MichaelMemoryService();
  final MichaelWakePhraseProfile _wakeProfile = MichaelWakePhraseProfile();
  final MichaelBleTransport _bleTransport = MichaelBleTransport();
  final MichaelAndroidDeviceProfileService _deviceProfileService = MichaelAndroidDeviceProfileService();
  MichaelAndroidDeviceProfile? _deviceProfile;
  late final MichaelPluginPlatform _pluginPlatform = MichaelPluginPlatform(
    hardwareHost: MichaelPluginHardwareHost(
      adapters: <MichaelPluginHardwareAdapter>[
        MichaelAndroidCameraPluginAdapter(
          resolvePluginAsset: (pluginId, relativePath) =>
              _pluginPlatform.resolvePluginAsset(
            pluginId: pluginId,
            relativePath: relativePath,
          ),
        ),
        MichaelAuraPresentationAdapter(() => context),
        MichaelAndroidVoiceOutputPluginAdapter(_voice),
        MichaelAndroidMicrophonePluginAdapter(),
        MichaelAndroidMotionSensorPluginAdapter(),
        MichaelAndroidBlePluginAdapter(_bleTransport),
      ],
      requestConsent: _requestPluginHardwareConsent,
    ),
  );
  // Serialize voice initialization before plugin settings are applied. Otherwise
  // the local voice preference load can race and overwrite the plugin value.
  Future<void> _voiceInitialization = Future<void>.value();
  bool _pluginsReady = false;
  bool _pluginsInitializing = false;
  String _pluginStatus = 'مدیر افزونه در حال آماده‌سازی است';
  final Map<String, Object?> _pluginSettingValues = <String, Object?>{};
  final Set<String> _savingPluginSettings = <String>{};
  static const String _voiceTonePluginId = 'org.michael.plugins.voice-tone';
  final TextEditingController _message = TextEditingController();
  final TextEditingController _memoryKey = TextEditingController();
  bool _memoryConnected = false;
  String _memoryStatus = 'حافظه هنوز متصل نشده است';
  bool _remoteAccessEnabled = false;
  bool _networkPolicyLoading = true;

  bool _recording = false;
  bool _busy = false;
  bool _speaking = false;
  bool _voiceRepliesEnabled = true;
  bool _listeningEnabled = true;
  bool _testingVoice = false;
  int _voicePitchSemitones = 0;
  bool _continuousEnabled = false;
  bool _wakeArmed = false;
  bool _ignoreWakeEcho = false;
  Timer? _continuousRestartTimer;
  Timer? _pluginTickTimer;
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
    } catch (error) {
      // Speech is optional: never turn a valid chat answer into a chat failure.
      if (!mounted) return;
      setState(() {
        _voiceDiagnostic = 'خطای غیرمنتظره TTS: $error';
        _status = 'پاسخ متنی آماده است؛ موتورهای صدا در دسترس نیستند';
      });
    } finally {
      if (mounted) setState(() => _speaking = false);
    }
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
    if (!mounted || !_continuousEnabled || _busy) return;
    if (status == 'notListening' || status == 'done') {
      _scheduleContinuousRestart();
    }
  }

  void _onContinuousError(String error) {
    if (!mounted || !_continuousEnabled) return;
    setState(() => _status = 'اختلال شنیدن؛ تلاش برای اتصال مجدد: $error');
    _scheduleContinuousRestart(delay: const Duration(seconds: 1));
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
      // Core safety and robot commands always take precedence over plugin conversations.
      final coreCommand = MichaelCommandParser.parse(text);
      final pluginConversationResponse = coreCommand == null && _pluginsReady
          ? await _pluginPlatform.handleConversationMessage(text)
          : null;
      final command = coreCommand ?? (pluginConversationResponse == null
          ? MichaelCommandParser.parse(text, pluginRegistry: _pluginsReady ? _pluginPlatform.registry : null)
          : null);
      String response;
      if (pluginConversationResponse != null) {
        response = pluginConversationResponse;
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
        final source = pluginConversationResponse != null
            ? 'فرمان افزونه'
            : command == null ? _providerStatus() : 'فرمان محلی';
        _status = '$source؛ در حال پخش گفتار...';
      });
      // Keep wake-word listening paused during playback, but release the
      // chat busy state immediately so speech never blocks the UI.
      final speechTask = _speakAnswer(response);
      if (mounted) setState(() => _busy = false);
      await speechTask;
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
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshDeviceProfile());
    _voiceInitialization = _initializeVoice();
    unawaited(_loadPersonality());
    _initializeMemory();
    unawaited(_loadNetworkPolicy());
    _loadWakeProfile();
    _initializePlugins();
  }

  Future<void> _loadNetworkPolicy() async {
    final enabled = await MichaelNetworkPolicy.isRemoteAccessEnabled();
    if (!mounted) return;
    setState(() {
      _remoteAccessEnabled = enabled;
      _networkPolicyLoading = false;
    });
  }

  Future<void> _toggleRemoteAccess() async {
    if (_networkPolicyLoading) return;
    final enable = !_remoteAccessEnabled;
    if (enable) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('اجازه اتصال ابری'),
          content: const Text(
            'با فعال‌کردن این گزینه، متن پیام‌ها و تاریخچهٔ گفت‌وگو برای پاسخ هوش مصنوعی به سرویس بیرونی ارسال می‌شود. '
            'صدای ضبط‌شده نیز هنگام استفاده از تشخیص گفتار ابری ارسال خواهد شد. '
            'در حالت خاموش، این درخواست‌ها مسدود می‌شوند و فقط قابلیت‌های واقعاً محلی کار می‌کنند.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('آفلاین بماند'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('اجازه می‌دهم'),
            ),
          ],
        ),
      );
      if (approved != true) return;
    }
    try {
      await MichaelNetworkPolicy.setRemoteAccessEnabled(enable);
      if (!mounted) return;
      setState(() => _remoteAccessEnabled = enable);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(enable
              ? 'اتصال ابری با اجازهٔ تو فعال شد.'
              : 'اتصال ابری قطع شد؛ مایکل در حالت آفلاین است.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ذخیره سیاست شبکه ناموفق بود: $error')),
      );
    }
  }

  Future<void> _loadPersonality() async {
    try {
      final profile = await MichaelPersonalityProfile.load();
      if (mounted) setState(() => _personalityProfile = profile);
    } catch (e) {
      debugPrint('Personality load failed: $e');
    }
  }

  Future<void> _openPersonality() async {
    final profile = await Navigator.of(context).push<MichaelPersonalityProfile>(
      MaterialPageRoute(builder: (_) => MichaelPersonalityPage(initial: _personalityProfile)),
    );
    if (profile == null || !mounted) return;
    try {
      await profile.save();
      if (mounted) setState(() => _personalityProfile = profile);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ذخیره شخصیت ناموفق بود: $e')),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Android permissions can be changed outside Michael in system Settings.
      // Refresh the profile whenever the app returns to the foreground.
      unawaited(_refreshDeviceProfile());
      _startPluginTickTimer();
    } else {
      // Camera polling is foreground-only until a dedicated Android
      // foreground-service implementation is added.
      _pluginTickTimer?.cancel();
      _pluginTickTimer = null;
    }
  }

  void _startPluginTickTimer() {
    if (!_pluginsReady || !mounted || _pluginTickTimer != null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    _pluginTickTimer = Timer.periodic(
      const Duration(milliseconds: 1200),
      (_) {
        if (_pluginsReady) unawaited(_runPluginTicks());
      },
    );
  }

  Future<void> _runPluginTicks() async {
    try {
      final messages = await _pluginPlatform.tickEnabledPlugins();
      if (!mounted || messages.isEmpty) return;
      setState(() => _status = messages.last);
    } catch (_) {
      // Background plugin work is isolated from the main conversation.
    }
  }

  Future<void> _refreshDeviceProfile() async {
    try {
      final profile = await _deviceProfileService.read();
      if (!mounted) return;
      setState(() => _deviceProfile = profile);
    } catch (error) {
      // Device diagnostics must never prevent chat or plugins from starting.
      if (mounted) setState(() => _deviceProfile = null);
    }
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
    if (_pluginsReady || _pluginsInitializing) return;
    if (mounted) setState(() => _pluginsInitializing = true);
    try {
      // Wait until Ganji/Sherpa has loaded its saved preferences. Applying the
      // plugin settings afterwards makes them the effective runtime values.
      await _voiceInitialization;
      await _pluginPlatform.initialize();
      final settings = await _pluginPlatform.loadPluginSettings();
      await _applyVoiceTonePluginSettings(settings);
      if (!mounted) return;
      setState(() {
        _pluginSettingValues
          ..clear()
          ..addAll(settings);
        _pluginsReady = true;
        _pluginStatus = 'مدیر افزونه آماده است؛ ${_pluginPlatform.plugins.length} افزونه بارگذاری شد';
      });
      _startPluginTickTimer();
    } catch (error) {
      if (mounted) setState(() => _pluginStatus = 'مدیر افزونه آماده نشد: $error');
    } finally {
      if (mounted) setState(() => _pluginsInitializing = false);
    }
  }

  Future<void> _applyVoiceTonePluginSettings(Map<String, Object?> settings) async {
    final pitch = settings['$_voiceTonePluginId::pitch.semitones'];
    final rate = settings['$_voiceTonePluginId::speech.rate'];
    if (pitch is num && pitch.isFinite) {
      await _voice.setPitchSemitones(pitch.round());
      if (mounted) setState(() => _voicePitchSemitones = pitch.round().clamp(-12, 12).toInt());
    }
    if (rate is num && rate.isFinite) {
      await _voice.setLocalSpeechRate(rate.toDouble());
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
    // Balochi translation must stay on-device; never silently send it to a remote AI.
    final route = const MichaelTaskRouter().classify(text);
    if (route.kind == MichaelTaskKind.translation &&
        route.targetLanguage == 'balochi-makrani') {
      if (!_pluginsReady) {
        return 'مدیر افزونه‌ها هنوز آماده نیست؛ ترجمه بلوچی آفلاین اجرا نشد.';
      }
      try {
        final chunks = await _pluginPlatform.streamTrainingTask(
          task: 'translation',
          prompt: 'Translate the requested text into Balochi Makrani. '
              'Do not invent unknown words. Request clarification if needed.\n$text',
          history: _conversationHistory,
        ).toList();
        final answer = chunks.join().trim();
        if (answer.isEmpty) throw StateError('پاسخ موتور محلی خالی است.');
        _ai.lastProvider = 'موتور محلی بلوچی';
        return answer;
      } catch (error) {
        return 'ترجمه بلوچی آفلاین اجرا نشد: $error';
      }
    }
    final pluginContext = _pluginsReady ? await _pluginPlatform.buildContextForMessage(text) : '';
    final effectiveMessage = _personality.composePrompt(text, pluginContext: pluginContext);
    // The explicit online switch controls routing. Never send data off-device
    // when it is off. When on, prefer the cloud; if unavailable, try local.
    final remoteEnabled = await MichaelNetworkPolicy.isRemoteAccessEnabled();
    if (remoteEnabled) {
      try {
        final answer = await _ai.ask(effectiveMessage, history: _conversationHistory, memories: _memory.memories);
        if (answer.trim().isEmpty) throw StateError('پاسخ ابری خالی است.');
        return answer;
      } catch (cloudError) {
        if (!_pluginsReady) {
          throw StateError('ارتباط ابری ناموفق بود و مدیر افزونه آماده نیست: $cloudError');
        }
        final local = await _pluginPlatform.loadModelSelection('general');
        if (local == null) {
          throw StateError('ارتباط ابری ناموفق بود و موتور محلی عمومی انتخاب نشده است: $cloudError');
        }
        return _askSelectedLocal(effectiveMessage);
      }
    }
    if (!_pluginsReady) {
      throw StateError('حالت آفلاین: مدیر افزونه‌ها هنوز آماده نیست.');
    }
    return _askSelectedLocal(effectiveMessage);
  }

  Future<void> _importQwenModel() async {
    if (!_pluginsReady) return;
    final providers = _pluginPlatform.modelHub.providers.where((p) =>
      p.role == 'general' &&
      p.contribution.runtime.engine == 'llama.cpp.android' &&
      p.contribution.modelIds.contains('qwen2.5-0.5b-instruct-q4km')).toList();
    if (providers.length != 1) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ابتدا افزونه معتبر بلوچی با موتور Qwen را نصب کن.')));
      return;
    }
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: ['gguf'], withData: false);
      final path = result?.files.single.path;
      if (path == null) return;
      await _pluginPlatform.installLocalModelFile(
        providerId: providers.single.id,
        modelId: 'qwen2.5-0.5b-instruct-q4km',
        source: File(path),
      );
      await _pluginPlatform.selectModelProvider(role: 'general', providerId: providers.single.id);
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('مدل Qwen نصب و برای هوش عمومی انتخاب شد.')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('نصب مدل محلی ناموفق: $error')));
    }
  }

  Future<String> _askSelectedLocal(String message) async {
    final selected = await _pluginPlatform.loadModelSelection('general');
    if (selected == null) {
      throw StateError('حالت آفلاین: در بخش موتورهای مایکل، Qwen محلی را برای موتور هوش عمومی انتخاب کن.');
    }
    final chunks = await _pluginPlatform.streamSelectedModelCompletion(
      role: 'general',
      prompt: message,
      history: _conversationHistory,
    ).toList();
    final answer = chunks.join().trim();
    if (answer.isEmpty) throw StateError('موتور محلی پاسخ متنی تولید نکرد.');
    _ai.lastProvider = 'مدل محلی مایکل';
    _ai.lastFallback = false;
    return answer;
  }

  String _providerStatus() {
    final provider = _ai.lastProvider;
    if (provider == null || provider.isEmpty) return 'پاسخ آماده شد';
    return _ai.lastFallback ? 'پاسخ از $provider (مسیر پشتیبان)' : 'پاسخ از $provider';
  }

  Future<String> _handleParsedCommand(MichaelCommand command) async {
    if (command.type == MichaelCommandType.pluginSkill) {
      final pluginId = command.pluginId;
      final commandId = command.pluginCommandId;
      if (!_pluginsReady || pluginId == null || commandId == null) {
        return 'مدیر افزونه آماده نیست یا شناسه فرمان افزونه ناقص است.';
      }
      try {
        final voiceDiagnostic = await _voice.getLastLocalPitchDiagnostic();
        return await _pluginPlatform.executeCommand(
          pluginId: pluginId,
          commandId: commandId,
          voiceDiagnostic: voiceDiagnostic,
        );
      } catch (error) {
        return 'اجرای افزونه با خطا روبه‌رو شد: $error';
      }
    }
    if (command.type == MichaelCommandType.followLine) {
      if (mounted) {
        unawaited(Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const MichaelRobotSkillsPage()),
        ));
      }
      return 'ردیابی عمومی خط فعال شد؛ رنگ خط را از مرکز تصویر نمونه‌برداری کن. در صورت گم‌شدن خط، توقف لازم است.';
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
      final installedChecks = await Future.wait(
        _voice.localVoices.map((option) async {
          try {
            return await _voice.isLocalVoiceInstalled(option.id);
          } catch (_) {
            return false;
          }
        }),
      );
      final installed = <String>{
        for (var i = 0; i < installedChecks.length; i++)
          if (installedChecks[i]) _voice.localVoices[i].id,
      };
      await _voice.initialize();
      final pitch = await _voice.loadPitchSemitones();
      if (mounted) {
        setState(() {
          _selectedLocalVoice = selected;
          _voicePitchSemitones = pitch;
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

  Future<void> _setVoicePitch(int semitones) async {
    final value = semitones.clamp(-12, 12).toInt();
    try {
      await _voice.setPitchSemitones(value);
      if (_pluginsReady && _pluginPlatform.plugins.any((plugin) =>
          plugin.enabled && plugin.manifest.id == _voiceTonePluginId)) {
        await _pluginPlatform.updatePluginSetting(
          pluginId: _voiceTonePluginId,
          settingId: 'pitch.semitones',
          value: value,
        );
        final settings = await _pluginPlatform.loadPluginSettings();
        if (mounted) {
          setState(() {
            _pluginSettingValues
              ..clear()
              ..addAll(settings);
          });
        }
      }
      if (!mounted) return;
      setState(() {
        _voicePitchSemitones = value;
        _status = value == 0
            ? 'زیر و بمی صدا روی حالت طبیعی قرار گرفت'
            : 'زیر و بمی صدا روی ${value > 0 ? '+' : ''}$value نیم‌پرده تنظیم شد';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'تغییر زیر و بمی صدا انجام نشد: $error');
    }
  }

  Future<void> _selectLocalVoice(String id) async {
    await _voice.selectLocalVoice(id);
    if (!mounted) return;
    setState(() {
      _selectedLocalVoice = id;
      _status = _installedLocalVoices.contains(id)
          ? 'این مدل نصب است؛ اولویت پخش خودکار همچنان گنجی، امیر، گیرو و سپس گوگل است.'
          : 'این مدل هنوز نصب نیست؛ با دانلود آن به زنجیرهٔ پشتیبان خودکار اضافه می‌شود.';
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
        _status = 'مدل دانلود و صحت‌سنجی شد؛ در اولویت خودکار Ganji → Amir → Gyro قرار می‌گیرد.';
        _voiceDiagnostic = 'مدل آفلاین ${_selectedLocalVoice} نصب شد و در زنجیرهٔ خودکار گفتار قابل استفاده است.';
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
    WidgetsBinding.instance.removeObserver(this);
    _continuousRestartTimer?.cancel();
    _pluginTickTimer?.cancel();
    _pluginTickTimer = null;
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
      // Keep spoken replies in an active plugin workflow on the same route
      // as typed chat; core safety commands still take precedence.
      final coreCommand = MichaelCommandParser.parse(text);
      final pluginConversationResponse = coreCommand == null && _pluginsReady
          ? await _pluginPlatform.handleConversationMessage(text)
          : null;
      final command = coreCommand ?? (pluginConversationResponse == null
          ? MichaelCommandParser.parse(
              text,
              pluginRegistry: _pluginsReady ? _pluginPlatform.registry : null,
            )
          : null);
      late final String response;
      if (pluginConversationResponse != null) {
        response = pluginConversationResponse;
      } else if (command != null) {
        response = await _handleParsedCommand(command);
      } else {
        setState(() => _status = 'در حال پرسیدن از هوش مصنوعی...');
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
        _status = pluginConversationResponse != null
            ? 'ادامه گردش‌کار افزونه'
            : command == null
                ? _providerStatus()
                : command.type == MichaelCommandType.pluginSkill
                    ? 'فرمان افزونه اجرا شد'
                    : 'فرمان محلی شناسایی شد';
      });
      // Fire-and-forget speech: the text answer is already visible.
      unawaited(_speakAnswer(response));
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
      // Core safety and robot commands always take precedence over plugin conversations.
      final coreCommand = MichaelCommandParser.parse(text);
      final pluginConversationResponse = coreCommand == null && _pluginsReady
          ? await _pluginPlatform.handleConversationMessage(text)
          : null;
      final command = coreCommand ?? (pluginConversationResponse == null
          ? MichaelCommandParser.parse(text, pluginRegistry: _pluginsReady ? _pluginPlatform.registry : null)
          : null);
      final response = pluginConversationResponse ??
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
        _status = command == null && pluginConversationResponse == null
            ? _providerStatus()
            : 'فرمان مایکل / افزونه';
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

  Future<void> _openPluginSettings() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MichaelPluginSettingsPage(
        platform: _pluginPlatform,
        onSettingsChanged: (settings) async {
          await _applyVoiceTonePluginSettings(settings);
          if (!mounted) return;
          setState(() {
            _pluginSettingValues
              ..clear()
              ..addAll(settings);
          });
        },
      ),
    ));
    if (!mounted) return;
    final settings = await _pluginPlatform.loadPluginSettings();
    await _applyVoiceTonePluginSettings(settings);
    if (!mounted) return;
    setState(() {
      _pluginSettingValues
        ..clear()
        ..addAll(settings);
    });
  }

  Future<void> _openPluginManager() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MichaelPluginManagerPage(platform: _pluginPlatform),
    ));
    if (!mounted) return;
    final settings = await _pluginPlatform.loadPluginSettings();
    await _applyVoiceTonePluginSettings(settings);
    if (!mounted) return;
    setState(() {
      _pluginSettingValues
        ..clear()
        ..addAll(settings);
      _pluginStatus = 'مدیر افزونه آماده است؛ ${_pluginPlatform.plugins.length} افزونه نصب‌شده';
    });
  }

  Future<void> _runPluginHomeContribution({
    required String pluginId,
    required String contributionId,
    String? actionId,
  }) async {
    if (!_pluginsReady || _busy) return;
    setState(() {
      _busy = true;
      _status = 'ابزار افزونه در محیط اصلی مایکل در حال اجراست...';
    });
    try {
      final response = await _pluginPlatform.activateHomeContribution(
        pluginId: pluginId,
        contributionId: contributionId,
        actionId: actionId,
      );
      if (!mounted) return;
      if (response == null) {
        setState(() => _status = 'ابزار افزونه دیگر فعال نیست یا پیدا نشد.');
        return;
      }
      _conversationHistory.addAll([
        {'role': 'user', 'content': 'اجرای ابزار افزونه: $contributionId'},
        {'role': 'assistant', 'content': response},
      ]);
      if (_conversationHistory.length > 12) {
        _conversationHistory.removeRange(0, _conversationHistory.length - 12);
      }
      setState(() {
        _answer = response;
        _status = 'پاسخ ابزار افزونه در مکالمه اصلی آماده شد';
      });
      final resumeWakeListening = _continuousEnabled;
      final speechTask = _speakAnswer(response);
      if (resumeWakeListening) {
        unawaited(speechTask.whenComplete(() {
          if (mounted && _continuousEnabled) {
            _scheduleContinuousRestart(delay: const Duration(milliseconds: 700));
          }
        }));
      } else {
        unawaited(speechTask);
      }
    } catch (error) {
      if (mounted) setState(() => _status = 'اجرای ابزار افزونه ناموفق بود: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, Object?> _settingsForPlugin(String pluginId) {
    final prefix = '$pluginId::';
    return Map.unmodifiable({
      for (final entry in _pluginSettingValues.entries)
        if (entry.key.startsWith(prefix))
          entry.key.substring(prefix.length): entry.value,
    });
  }

  Future<void> _savePluginSetting({
    required String pluginId,
    required String settingId,
    required Object value,
  }) async {
    final key = '$pluginId::$settingId';
    if (_savingPluginSettings.contains(key)) return;
    setState(() => _savingPluginSettings.add(key));
    try {
      final message = await _pluginPlatform.updatePluginSetting(
        pluginId: pluginId,
        settingId: settingId,
        value: value,
      );
      final values = await _pluginPlatform.loadPluginSettings();
      await _applyVoiceTonePluginSettings(values);
      if (!mounted) return;
      setState(() {
        _pluginSettingValues
          ..clear()
          ..addAll(values);
        _status = message;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تنظیم ذخیره نشد: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingPluginSettings.remove(key));
    }
  }

  Widget _pluginSettingsPanel() {
    final plugins = _pluginPlatform.plugins
        .where((plugin) => plugin.enabled &&
            plugin.manifest.settingsContributions.isNotEmpty)
        .toList(growable: false);
    if (plugins.isEmpty) return const SizedBox.shrink();
    return _panel(
      'تنظیمات زنده افزونه‌ها',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'هر افزونه تنظیمات خودش را به همین محیط اضافه می‌کند؛ تغییرات پس از تأیید افزونه ذخیره می‌شوند.',
            style: TextStyle(color: Colors.white60, fontSize: 12),
          ),
          const SizedBox(height: 12),
          ...plugins.map((plugin) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: const Color(0xFF0B1523),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF26364B)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Icon(Icons.extension_rounded, color: Color(0xFF62D7C4), size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(plugin.manifest.name, style: const TextStyle(fontWeight: FontWeight.w700))),
                    Text('v${plugin.manifest.version}', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                  ]),
                  const SizedBox(height: 8),
                  ...plugin.manifest.settingsContributions.map((setting) {
                    final key = '${plugin.manifest.id}::${setting.id}';
                    final value = _pluginSettingValues.containsKey(key)
                        ? _pluginSettingValues[key]
                        : setting.defaultValue;
                    final saving = _savingPluginSettings.contains(key);
                    final description = setting.description;
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (description != null && description.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(description, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                            ),
                          if (setting.kind == 'toggle')
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              value: value is bool ? value : false,
                              onChanged: saving ? null : (next) => _savePluginSetting(
                                pluginId: plugin.manifest.id,
                                settingId: setting.id,
                                value: next,
                              ),
                              title: Text(setting.label),
                              secondary: saving
                                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Icon(Icons.tune_rounded),
                            )
                          else if (setting.kind == 'select')
                            DropdownButtonFormField<String>(
                              value: value is String && setting.options.contains(value)
                                   ? value
                                   : setting.options.isNotEmpty ? setting.options.first : null,
                              isExpanded: true,
                              decoration: InputDecoration(labelText: setting.label, isDense: true),
                              items: setting.options.map((option) => DropdownMenuItem(
                                value: option,
                                child: Text(option, overflow: TextOverflow.ellipsis),
                              )).toList(growable: false),
                              onChanged: saving ? null : (next) {
                                if (next != null) _savePluginSetting(
                                  pluginId: plugin.manifest.id,
                                  settingId: setting.id,
                                  value: next,
                                );
                              },
                            )
                          else if (setting.id == 'pitch.semitones' && value is num)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(setting.label),
                                    Text(
                                      '${value.round() > 0 ? '+' : ''}${value.round()} نیم‌پرده',
                                      style: const TextStyle(
                                        color: Color(0xFF62D7C4),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                                Slider(
                                  value: value.toDouble().clamp(-12.0, 12.0),
                                  min: -12,
                                  max: 12,
                                  divisions: 24,
                                  label: '${value.round()}',
                                  onChanged: saving ? null : (next) {
                                    setState(() => _pluginSettingValues[key] = next);
                                  },
                                  onChangeEnd: saving ? null : (next) => _savePluginSetting(
                                    pluginId: plugin.manifest.id,
                                    settingId: setting.id,
                                    value: next.round(),
                                  ),
                                ),
                                const Text(
                                  'چپ: صدای بم‌تر | راست: صدای زیرتر',
                                  style: TextStyle(color: Colors.white54, fontSize: 11),
                                ),
                              ],
                            )
                          else
                            TextFormField(
                              key: ValueKey('${plugin.manifest.id}::${setting.id}::${value ?? ''}'),
                              initialValue: value?.toString() ?? '',
                              enabled: !saving,
                              keyboardType: setting.kind == 'number'
                                  ? const TextInputType.numberWithOptions(decimal: true, signed: true)
                                  : TextInputType.text,
                              decoration: InputDecoration(
                                labelText: setting.label,
                                helperText: 'برای ثبت مقدار، کلید تأیید صفحه‌کلید را بزن.',
                              ),
                              onFieldSubmitted: (text) {
                                final parsed = setting.kind == 'number'
                                    ? num.tryParse(text.trim())
                                    : text;
                                if (parsed != null) _savePluginSetting(
                                  pluginId: plugin.manifest.id,
                                  settingId: setting.id,
                                  value: parsed,
                                );
                              },
                            ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          )),
        ],
      ),
    );
  }

  bool _auraExpanded = false;

  MichaelAuraEyeMood get _auraMood => _speaking
      ? MichaelAuraEyeMood.speaking
      : _busy
          ? MichaelAuraEyeMood.thinking
          : (_recording || _continuousEnabled)
              ? MichaelAuraEyeMood.listening
              : MichaelAuraEyeMood.idle;

  @override
  Widget build(BuildContext context) {
    if (_auraExpanded) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) setState(() => _auraExpanded = false);
        },
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: const Color(0xFF08152B),
            body: SafeArea(
              child: Semantics(
                button: true,
                label: 'بستن ایورا و بازگشت به مایکل',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _auraExpanded = false),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
                      final height = constraints.maxHeight;
                      final faceWidth = width < height * 1.65 ? width : height * 1.65;
                      return Center(
                        child: SizedBox(
                          width: faceWidth,
                          height: faceWidth / 1.65,
                          child: ValueListenableBuilder<String>(
                            valueListenable: _voice.mouthViseme,
                            builder: (context, shape, _) => MichaelAuraEyes(
                              enabled: true, mood: _auraMood, mouthShape: shape,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        // Keep the composer in control of keyboard avoidance to prevent it
        // from being laid out beneath the Android IME on edge-to-edge devices.
        resizeToAvoidBottomInset: false,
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
              tooltip: _networkPolicyLoading
                  ? 'در حال خواندن سیاست شبکه'
                  : _remoteAccessEnabled
                      ? 'اتصال ابری مجاز است؛ لمس برای قطع'
                      : 'حالت آفلاین؛ لمس برای اجازه اتصال ابری',
              icon: Icon(_remoteAccessEnabled ? Icons.cloud_done_outlined : Icons.cloud_off_outlined),
              onPressed: _toggleRemoteAccess,
            ),
            IconButton(
              tooltip: 'بروزرسان داخلی',
              icon: const Icon(Icons.system_update_alt),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MichaelUpdatePage()),
              ),
            ),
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
              onPressed: _openPluginManager,
            ),
            IconButton(
              tooltip: 'تنظیمات افزونه‌ها',
              icon: const Icon(Icons.tune),
              onPressed: _openPluginSettings,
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
            const SizedBox(height: 8),
            _panel('شخصیت مایکل', ListTile(
              leading: const Icon(Icons.psychology_outlined),
              title: Text(_personalityProfile.name),
              subtitle: Text('لحن: ${_personalityProfile.tone} • پاسخ: ${_personalityProfile.detail}'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: _openPersonality,
            )),
            ...[
              const SizedBox(height: 12),
              MichaelModelSelectorPanel(
                registry: _pluginPlatform.modelHub,
                loadSelection: _pluginPlatform.loadModelSelection,
                onSelectionChanged: (role, providerId) =>
                    _pluginPlatform.selectModelProvider(
                  role: role,
                  providerId: providerId,
                ),
              ),
            ],
            if (_pluginsReady)
              OutlinedButton.icon(
                onPressed: _importQwenModel,
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('وارد کردن مدل Qwen (GGUF) برای حالت آفلاین'),
              ),
            const SizedBox(height: 14),
            const SizedBox(height: 12),
            _panel(
                          'گفت‌وگوی متنی با هوش',
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _conversationBubbles(),
                              const SizedBox(height: 12),
                              if (_pluginsReady && _pluginPlatform.plugins.any((plugin) =>
                                  plugin.enabled && plugin.manifest.commands.isNotEmpty)) ...[
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Text(
                                    'فرمان‌های آماده افزونه‌ها',
                                    style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Colors.white60),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 7,
                                  runSpacing: 7,
                                  children: [
                                    for (final plugin in _pluginPlatform.plugins.where((item) =>
                                        item.enabled && item.manifest.commands.isNotEmpty))
                                      for (final command in plugin.manifest.commands)
                                        if (command.phrases.isNotEmpty)
                                          ActionChip(
                                            avatar: const Icon(Icons.bolt_rounded, size: 16),
                                            tooltip: plugin.manifest.name,
                                            label: Text(command.phrases.first),
                                            onPressed: _busy ? null : () {
                                              _message.text = command.phrases.first;
                                              _sendText();
                                            },
                                          ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                              ],
                              const Text(
                                'پیام را از نوار پایین بفرست؛ فرمان‌های افزونه در همین گفت‌وگو اجرا می‌شوند.',
                                style: TextStyle(color: Colors.white54, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
            _panel(
              'افزونه‌های مایکل',
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.extension, color: Color(0xFF62D7C4)),
                title: Text(_pluginStatus),
                subtitle: Text(_pluginsReady ? '${_pluginPlatform.plugins.where((plugin) => plugin.enabled).length} افزونه فعال · فرمان‌های صوتی افزونه در مکالمه اصلی قابل استفاده‌اند' : 'تا آماده‌شدن مدیر افزونه، فرمان‌های افزونه اجرا نمی‌شوند.'),
                trailing: IconButton(
                  tooltip: _pluginsReady ? 'مدیریت افزونه‌ها' : 'تلاش دوباره برای راه‌اندازی مدیر افزونه',
                  icon: _pluginsInitializing
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(_pluginsReady ? Icons.settings : Icons.refresh),
                  onPressed: _pluginsInitializing
                      ? null
                      : (_pluginsReady ? _openPluginManager : _initializePlugins),
                ),
              ),
            ),
            if (_pluginsReady && _pluginPlatform.plugins.any((plugin) =>
                plugin.enabled && plugin.manifest.homeContributions.isNotEmpty)) ...[
              const SizedBox(height: 12),
              _panel(
                'فضای کاری افزونه‌ها',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'قابلیت‌های نصب‌شده مستقیماً به محیط مایکل اضافه می‌شوند؛ بدون رفتن به تب جداگانه.',
                      style: TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(builder: (context, constraints) {
                      final width = constraints.maxWidth >= 520
                          ? (constraints.maxWidth - 10) / 2
                          : constraints.maxWidth;
                      final cards = <Widget>[];
                      for (final plugin in _pluginPlatform.plugins.where((item) =>
                          item.enabled && item.manifest.homeContributions.isNotEmpty)) {
                        for (final item in plugin.manifest.homeContributions) {
                          cards.add(SizedBox(
                            width: width,
                            child: MichaelPluginHomeCard(
                              pluginName: plugin.manifest.name,
                              contribution: item,
                              settings: _settingsForPlugin(plugin.manifest.id),
                              enabled: !_busy,
                              onAction: (actionId) => _runPluginHomeContribution(
                                pluginId: plugin.manifest.id,
                                contributionId: item.id,
                                actionId: actionId == item.id ? null : actionId,
                              ),
                            ),
                          ));
                        }
                      }
                      return Wrap(spacing: 10, runSpacing: 10, children: cards);
                    }),
                  ],
                ),
              ),
            ],
            if (_pluginsReady && _pluginPlatform.plugins.any((plugin) =>
                plugin.enabled && plugin.manifest.settingsContributions.isNotEmpty)) ...[
              const SizedBox(height: 12),
              _pluginSettingsPanel(),
            ],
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
                    title: const Text('فعال‌سازی دائمی مکالمه'),
                    subtitle: Text(_continuousEnabled
                        ? 'فعال؛ بگو «مایکل» و سپس فرمانت را بیان کن. پس از پاسخ دوباره گوش می‌دهم.'
                        : 'با روشن‌کردن این گزینه، مایکل در پیش‌زمینهٔ برنامه منتظر نام خودش می‌ماند.'),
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
                  const Text('زیر و بمی صدای مایکل'),
                  const SizedBox(height: 3),
                  Text(
                    _voicePitchSemitones == 0
                        ? 'طبیعی (۰ نیم‌پرده)'
                        : '${_voicePitchSemitones > 0 ? '+' : ''}$_voicePitchSemitones نیم‌پرده',
                    style: const TextStyle(color: Colors.white70),
                  ),
                  Slider(
                    min: -12,
                    max: 12,
                    divisions: 24,
                    value: _voicePitchSemitones.toDouble(),
                    label: '${_voicePitchSemitones > 0 ? '+' : ''}$_voicePitchSemitones',
                    onChanged: (value) => setState(() => _voicePitchSemitones = value.round()),
                    onChangeEnd: (value) => _setVoicePitch(value.round()),
                  ),
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('۱۲ نیم‌پرده پایین', style: TextStyle(color: Colors.white54, fontSize: 11)),
                      Text('طبیعی', style: TextStyle(color: Colors.white54, fontSize: 11)),
                      Text('۱۲ نیم‌پرده بالا', style: TextStyle(color: Colors.white54, fontSize: 11)),
                    ],
                  ),
                  const Text(
                    'در مدل محلی گنجی/شرپا، زیر و بمی روی نمونه‌های صوتی پردازش می‌شود و سرعت گفتار جداگانه تنظیم می‌ماند.',
                    style: TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                  const SizedBox(height: 12),
                  const Text('انتخاب مدل گفتار برای دانلود'),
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
                          ? 'مدل انتخاب‌شده نصب است'
                          : 'دانلود مدل انتخاب‌شده در مایکل'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'هر مدل جداگانه و فقط با درخواست تو دانلود می‌شود. مایکل به‌صورت خودکار گنجی، امیر، گیرو و در آخر Google TTS را امتحان می‌کند؛ مدل‌های محلی پس از نصب بدون اینترنت کار می‌کنند.',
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
              'ایمنی سخت‌افزار',
              const Text(
                'فرمان‌های حرکتی در این نسخه فقط شناسایی می‌شوند و به موتورها ارسال نمی‌شوند. توقف اضطراری سخت‌افزار باید مستقل از اینترنت و هوش مصنوعی باشد.',
              ),
            ),
          ],
        ),
        bottomNavigationBar: AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SafeArea(
            top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: const BoxDecoration(
              color: Color(0xFF0B1422),
              border: Border(top: BorderSide(color: Color(0xFF26364B))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _message,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) {
                      if (!_busy) _sendText();
                    },
                    decoration: const InputDecoration(
                      hintText: 'پیام یا فرمان افزونه...',
                      prefixIcon: Icon(Icons.chat_bubble_outline),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'ارسال پیام',
                  onPressed: _busy ? null : _sendText,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  void _clearConversation() {
    setState(() {
      _conversationHistory.clear();
      _answer = '';
      _transcript = '';
      _status = 'گفت‌وگو پاک شد؛ مایکل آماده است';
    });
  }

  Widget _conversationBubbles() {
    if (_conversationHistory.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF0B1523),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF26364B)),
        ),
        child: const Text(
          'گفت‌وگو را از همین‌جا شروع کن. فرمان‌های افزونه پس از نصب در همین پنل ظاهر می‌شوند.',
          style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.45),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('مکالمه اخیر', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
            ),
            TextButton.icon(
              onPressed: _clearConversation,
              icon: const Icon(Icons.delete_outline, size: 16),
              label: const Text('پاک‌کردن'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ..._conversationHistory.map((message) {
          final isUser = message['role'] == 'user';
          return Align(
            alignment: isUser ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
            child: Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: isUser ? const Color(0xFF173B4A) : const Color(0xFF172235),
                borderRadius: BorderRadiusDirectional.only(
                  topStart: const Radius.circular(15),
                  topEnd: const Radius.circular(15),
                  bottomStart: Radius.circular(isUser ? 4 : 15),
                  bottomEnd: Radius.circular(isUser ? 15 : 4),
                ),
                border: Border.all(
                  color: isUser ? const Color(0xFF2B7180) : const Color(0xFF2B3B52),
                ),
              ),
              child: Text(
                message['content'] ?? '',
                textDirection: TextDirection.rtl,
                style: const TextStyle(color: Colors.white, height: 1.45),
              ),
            ),
          );
        }),
      ],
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
                  width: 92,
                  height: 64,
                  decoration: BoxDecoration(
                    color: const Color(0xFF08152B),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: const Color(0xFF168BFF).withOpacity(0.65)),
                    boxShadow: const [
                      BoxShadow(color: Color(0x4400EFFF), blurRadius: 12, spreadRadius: 1),
                    ],
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _auraExpanded = true),
                    child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ValueListenableBuilder<String>(
                      valueListenable: _voice.mouthViseme,
                      builder: (context, shape, _) => MichaelAuraEyes(
                      enabled: true,
                      mouthShape: shape,
                      mood: _speaking
                          ? MichaelAuraEyeMood.speaking
                          : _busy
                              ? MichaelAuraEyeMood.thinking
                              : (_recording || _continuousEnabled)
                                  ? MichaelAuraEyeMood.listening
                                  : MichaelAuraEyeMood.idle,
                    ),
                    ),
                    ),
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
                  Icons.extension_rounded,
                  '${_pluginPlatform.plugins.where((plugin) => plugin.enabled).length} افزونه فعال',
                  const Color(0xFF62D7C4),
                ),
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
                _statusPill(
                  Icons.dashboard_customize_rounded,
                  '${_pluginPlatform.plugins.where((plugin) => plugin.enabled).fold<int>(0, (count, plugin) => count + plugin.manifest.homeContributions.length)} ابزار صفحه اصلی',
                  const Color(0xFF62D7C4),
                ),
                _statusPill(
                  Icons.bolt_rounded,
                  '${_pluginPlatform.plugins.where((plugin) => plugin.enabled).fold<int>(0, (count, plugin) => count + plugin.manifest.commands.length)} فرمان افزونه',
                  const Color(0xFF8EA8FF),
                ),
                _statusPill(
                  Icons.tune_rounded,
                  '${_pluginPlatform.plugins.where((plugin) => plugin.enabled).fold<int>(0, (count, plugin) => count + plugin.manifest.settingsContributions.length)} تنظیم افزونه',
                  const Color(0xFF8EA8FF),
                ),
                _statusPill(
                  Icons.phone_android_rounded,
                  _deviceProfile?.androidLabel ?? 'شناسایی اندروید...',
                  const Color(0xFF62D7C4),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _startRecording(),
                  icon: const Icon(Icons.mic_none_rounded, size: 17),
                  label: const Text('صحبت با مایکل'),
                ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const MichaelVisionPage()),
                  ),
                  icon: const Icon(Icons.center_focus_strong_rounded, size: 17),
                  label: const Text('بینایی'),
                ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => MichaelPluginManagerPage(platform: _pluginPlatform),
                  )),
                  icon: const Icon(Icons.extension_rounded, size: 17),
                  label: const Text('افزونه‌ها'),
                ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const MichaelRobotLabPage()),
                  ),
                  icon: const Icon(Icons.precision_manufacturing_outlined, size: 17),
                  label: const Text('آزمایشگاه ربات'),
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