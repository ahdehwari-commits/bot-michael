import 'dart:io';

import 'michael_native_module_host.dart';
import 'michael_plugin_capability_broker.dart';
import 'michael_plugin_hardware_host.dart';

/// Exposes only explicitly allowlisted native-module methods through the
/// existing bounded JSON hardware request path.
class MichaelNativeModuleHardwareAdapter implements MichaelPluginHardwareAdapter {
  const MichaelNativeModuleHardwareAdapter(this.host);

  final MichaelNativeModuleHost host;

  @override
  String get platform => 'android';

  @override
  Set<String> get capabilityIds => const <String>{'native.module.invoke'};

  @override
  bool supportsOperation(String capabilityId, String operation) =>
      capabilityId == 'native.module.invoke' && operation == 'invoke';

  @override
  Future<MichaelCapabilityState> inspectCapability(String capabilityId) async {
    if (!Platform.isAndroid || capabilityId != 'native.module.invoke') {
      return MichaelCapabilityState.unsupported;
    }
    try {
      final modules = await host.loadedModules();
      return modules.isEmpty
          ? MichaelCapabilityState.unavailable
          : MichaelCapabilityState.available;
    } catch (_) {
      return MichaelCapabilityState.unavailable;
    }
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
    if (!supportsOperation(capabilityId, operation)) {
      throw UnsupportedError('Unsupported native module operation.');
    }
    final moduleId = arguments['moduleId'];
    final method = arguments['method'];
    if (moduleId is! String || method is! String) {
      throw const FormatException('moduleId and method are required.');
    }
    final result = await host.invokeFromPlugin(
      moduleId: moduleId,
      pluginId: pluginId,
      method: method,
      arguments: arguments['arguments'],
    );
    if (result is Map) return Map<String, dynamic>.from(result);
    return <String, dynamic>{'value': result};
  }

  @override
  Future<void> releasePluginResources(String pluginId) async {}
}
