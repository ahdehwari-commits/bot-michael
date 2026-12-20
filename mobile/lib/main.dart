import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'services/michael_ai_client.dart';
import 'michael_personality_engine.dart';
import 'plugins/michael_model_engine_registry.dart';
import 'michael_aura_eyes.dart';
import 'services/michael_memory_service.dart';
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
import 'plugins/michael_plugin_home_card.dart';
import 'plugins/michael_plugin_hardware_host.dart';
import 'michael_plugin_manager_page.dart';
import 'michael_plugin_settings_page.dart';
import 'michael_voice_tone_settings_page.dart';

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
  final MichaelPersonalityEngine _personality = const MichaelPersonalityEngine();
  final MichaelModelEngineRegistry _modelEngines = MichaelModelEngineRegistry();
  static const bool _allowLegacyCloudAi = bool.fromEnvironment(
    'MICHAEL_ALLOW_LEGACY_CLOUD_AI',
    defaultValue: false,
  );
  final MichaelMemoryService _memory = MichaelMemoryService();
  final MichaelWakePhraseProfile _wakeProfile = MichaelWakePhraseProfile();
  final MichaelBleTransport _bleTransport = MichaelBleTransport();
  final MichaelAndroidDeviceProfileService _deviceProfileService = MichaelAndroidDeviceProfileService();
  MichaelAndroidDeviceProfile? _deviceProfile;
  late final MichaelPluginPlatform _pluginPlatform = MichaelPluginPlatform(
    hardwareHost: MichaelPluginHardwareHost(
      adapters: <MichaelPluginHardwareAdapter>[
        MichaelAndroidCameraPluginAdapter(),
