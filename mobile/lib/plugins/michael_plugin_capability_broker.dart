import 'michael_plugin_manifest.dart';

enum MichaelCapabilityState {
  available,
  permissionRequired,
  denied,
  restricted,
  unavailable,
  unsupported,
}

enum MichaelCapabilityResultCode {
  available,
  notDeclared,
  userConsentDenied,
  permissionRequired,
  denied,
  restricted,
  unavailable,
  unsupported,
}

/// Implemented by the platform host (Android, browser, or iOS).
/// Implementations must not expose raw platform handles to plugin code.
abstract interface class MichaelHardwareCapabilityAdapter {
  String get platform;

  /// Reads availability without showing a permission prompt or starting a stream.
  Future<MichaelCapabilityState> inspectCapability(String capabilityId);

  /// Requests access and may trigger the host-owned OS/browser permission flow.
  Future<MichaelCapabilityState> requestCapability(String capabilityId);

  /// Stops streams and releases camera, microphone, and sensor resources
  /// owned by this plugin. It does not erase the user's saved consent.
  Future<void> releasePluginResources(String pluginId);
}

/// Consent is separate from the operating-system permission.
/// The host owns the UI and persistence for this decision.
abstract interface class MichaelPluginCapabilityConsent {
  Future<bool> isGranted(String pluginId, String capabilityId);

  Future<bool> requestGrant({
    required String pluginId,
    required String capabilityId,
    required String useCase,
  });

  Future<void> revokePluginGrants(String pluginId);
}

class MichaelRequiredCapabilityCheck {
  const MichaelRequiredCapabilityCheck(
    this.states, {
    this.platformSupported = true,
  });

  final Map<String, MichaelCapabilityState> states;
  final bool platformSupported;

  bool get canActivate => platformSupported && states.values.every(
        (state) => state == MichaelCapabilityState.available,
      );
}

class MichaelCapabilityResult {
  const MichaelCapabilityResult(this.code, {this.detail});

  final MichaelCapabilityResultCode code;
  final String? detail;

  bool get isAvailable => code == MichaelCapabilityResultCode.available;
}

/// Mediates every plugin hardware request. A manifest declaration alone is
/// never treated as user consent or as an OS/browser permission grant.
class MichaelHardwareCapabilityBroker {
  const MichaelHardwareCapabilityBroker({
    required this.adapter,
    required this.consent,
  });

  final MichaelHardwareCapabilityAdapter adapter;
  final MichaelPluginCapabilityConsent consent;

  Future<MichaelRequiredCapabilityCheck> checkRequiredCapabilities(
    MichaelPluginManifest manifest,
  ) async {
    final platformSupport = manifest.platforms[adapter.platform];
    if (platformSupport == null ||
        platformSupport == MichaelPluginPlatformSupport.unsupported) {
      return const MichaelRequiredCapabilityCheck(
        {},
        platformSupported: false,
      );
    }
    final states = <String, MichaelCapabilityState>{};
    for (final capabilityId in manifest.hardware.requiredCapabilities) {
      states[capabilityId] = await adapter.inspectCapability(capabilityId);
    }
    return MichaelRequiredCapabilityCheck(Map.unmodifiable(states));
  }

  Future<MichaelCapabilityResult> request({
    required MichaelPluginManifest manifest,
    required String capabilityId,
  }) async {
    final platformSupport = manifest.platforms[adapter.platform];
    if (platformSupport == null ||
        platformSupport == MichaelPluginPlatformSupport.unsupported) {
      return const MichaelCapabilityResult(
        MichaelCapabilityResultCode.unsupported,
        detail: 'Plugin does not support the active host platform.',
      );
    }

    final declared = manifest.hardware.requiredCapabilities.contains(capabilityId) ||
        manifest.hardware.optionalCapabilities.contains(capabilityId);
    if (!declared) {
      return const MichaelCapabilityResult(
        MichaelCapabilityResultCode.notDeclared,
        detail: 'Capability was not declared in the signed manifest.',
      );
    }

    final useCase = manifest.hardware.useCases[capabilityId];
    if (useCase == null || useCase.isEmpty) {
      return const MichaelCapabilityResult(
        MichaelCapabilityResultCode.notDeclared,
        detail: 'Capability use case is missing.',
      );
    }

    if (!await consent.isGranted(manifest.id, capabilityId)) {
      final approved = await consent.requestGrant(
        pluginId: manifest.id,
        capabilityId: capabilityId,
        useCase: useCase,
      );
      if (!approved) {
        return const MichaelCapabilityResult(
          MichaelCapabilityResultCode.userConsentDenied,
        );
      }
    }

    final state = await adapter.requestCapability(capabilityId);
    return MichaelCapabilityResult(switch (state) {
      MichaelCapabilityState.available => MichaelCapabilityResultCode.available,
      MichaelCapabilityState.permissionRequired =>
        MichaelCapabilityResultCode.permissionRequired,
      MichaelCapabilityState.denied => MichaelCapabilityResultCode.denied,
      MichaelCapabilityState.restricted => MichaelCapabilityResultCode.restricted,
      MichaelCapabilityState.unavailable => MichaelCapabilityResultCode.unavailable,
      MichaelCapabilityState.unsupported => MichaelCapabilityResultCode.unsupported,
    });
  }

  Future<void> releasePluginResources(String pluginId) =>
      adapter.releasePluginResources(pluginId);

  Future<void> revokePluginGrants(String pluginId) =>
      consent.revokePluginGrants(pluginId);
}
