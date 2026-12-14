import 'package:flutter/services.dart';

import 'michael_plugin_capability_broker.dart';

/// Dart side of the native iOS capability bridge.
/// The iOS Runner must register the matching MethodChannel before use.
class MichaelIosCapabilityAdapter implements MichaelHardwareCapabilityAdapter {
  MichaelIosCapabilityAdapter({
    MethodChannel channel = const MethodChannel(
      'com.michael.robot/plugin_capabilities',
    ),
  }) : _channel = channel;

  final MethodChannel _channel;

  @override
  String get platform => 'ios';

  @override
  Future<MichaelCapabilityState> inspectCapability(String capabilityId) =>
      _invoke('inspectCapability', capabilityId);

  @override
  Future<MichaelCapabilityState> requestCapability(String capabilityId) =>
      _invoke('requestCapability', capabilityId);

  Future<MichaelCapabilityState> _invoke(
    String method,
    String capabilityId,
  ) async {
    try {
      final result = await _channel.invokeMethod<String>(
        method,
        <String, Object?>{'capabilityId': capabilityId},
      );
      return switch (result) {
        'available' => MichaelCapabilityState.available,
        'permission_required' => MichaelCapabilityState.permissionRequired,
        'denied' => MichaelCapabilityState.denied,
        'restricted' => MichaelCapabilityState.restricted,
        'unsupported' => MichaelCapabilityState.unsupported,
        'unavailable' => MichaelCapabilityState.unavailable,
        _ => MichaelCapabilityState.unavailable,
      };
    } on PlatformException {
      return MichaelCapabilityState.unavailable;
    } on MissingPluginException {
      return MichaelCapabilityState.unavailable;
    }
  }

  @override
  Future<void> releasePluginResources(String pluginId) async {
    try {
      await _channel.invokeMethod<void>(
        'releasePluginResources',
        <String, Object?>{'pluginId': pluginId},
      );
    } on PlatformException {
      rethrow;
    } on MissingPluginException {
      // The native bridge is not registered in the current iOS Runner.
    }
  }
}
