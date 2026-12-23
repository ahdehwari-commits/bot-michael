import 'dart:io';

import '../services/michael_voice_service.dart';
import 'michael_plugin_capability_broker.dart';
import 'michael_plugin_hardware_host.dart';

/// Narrow plugin control for Michael's shared speech-output pipeline.
/// Pitch is applied by the same PCM/TTS pipeline used by core replies.
class MichaelAndroidVoiceOutputPluginAdapter extends MichaelPluginHardwareAdapter {
  MichaelAndroidVoiceOutputPluginAdapter(this.voice);

  final MichaelVoiceService voice;

  @override
  String get platform => 'android';

  @override
  Set<String> get capabilityIds => const {'voice.output.control'};

  @override
  bool supportsOperation(String capabilityId, String operation) =>
      capabilityId == 'voice.output.control' &&
      const {'setPitch', 'getStatus'}.contains(operation);

  @override
  Future<MichaelCapabilityState> inspectCapability(String capabilityId) async {
    if (capabilityId != 'voice.output.control' || !Platform.isAndroid) {
      return MichaelCapabilityState.unsupported;
    }
    return MichaelCapabilityState.available;
  }

  @override
  Future<MichaelCapabilityState> requestCapability(String capabilityId) =>
      inspectCapability(capabilityId);

  @override
  Future<Map<String, dynamic>> invoke({
    required String pluginId,
    required String capabilityId,
    required String operation,
    required Map<String, dynamic> arguments,
  }) async {
    if (capabilityId != 'voice.output.control') {
      throw UnsupportedError('Unsupported voice output capability.');
    }
    if (operation == 'setPitch') {
      final value = arguments['semitones'];
      if (value is! int || value < -12 || value > 12) {
        throw ArgumentError('Pitch semitones must be an integer from -12 to 12.');
      }
      await voice.setPitchSemitones(value);
    }
    return <String, dynamic>{
      'pitchSemitones': voice.pitchSemitones,
      'engine': voice.engine,
      'status': voice.ttsStatus,
    };
  }

  @override
  Future<void> releasePluginResources(String pluginId) async {}
}
