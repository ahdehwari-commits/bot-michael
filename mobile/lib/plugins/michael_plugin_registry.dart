import '../services/michael_persian_speech.dart';
import 'michael_plugin_manifest.dart';

class MichaelPluginCommandMatch {
  const MichaelPluginCommandMatch({
    required this.pluginId,
    required this.pluginName,
    required this.commandId,
    required this.skill,
  });

  final String pluginId;
  final String pluginName;
  final String commandId;
  final String skill;
}

/// In-memory contribution registry. Package installation and script execution
/// are deliberately separate layers; registering a manifest never executes code.
class MichaelPluginRegistry {
  MichaelPluginRegistry({
    this.hostApiVersion = '1.2.0',
    this.hostVersion = '0.3.0',
    this.hostBuild = 3,
    this.platform = 'android',
  });

  final String hostApiVersion;
  final String hostVersion;
  final int hostBuild;
  final String platform;
  final Map<String, _RegisteredPlugin> _plugins = {};

  List<MichaelPluginManifest> get enabledPlugins => _plugins.values
      .where((plugin) => plugin.enabled)
      .map((plugin) => plugin.manifest)
      .toList(growable: false);

  List<MichaelPluginContextContribution> get contextContributions => _plugins.values
      .where((plugin) => plugin.enabled)
      .expand((plugin) => plugin.manifest.contextContributions)
      .toList(growable: false);

  List<MichaelPluginHomeContribution> get homeContributions => _plugins.values
      .where((plugin) => plugin.enabled)
      .expand((plugin) => plugin.manifest.homeContributions)
      .toList(growable: false);

  List<MichaelPluginSettingContribution> get settingsContributions =>
      _plugins.values
          .where((plugin) => plugin.enabled)
          .expand((plugin) => plugin.manifest.settingsContributions)
          .toList(growable: false);

  void register(MichaelPluginManifest manifest, {bool enabled = false}) {
    if (_plugins.containsKey(manifest.id)) {
      throw StateError('Plugin is already registered: ${manifest.id}');
    }
    if (!michaelPluginVersionInRange(
      current: hostVersion,
      minimum: manifest.minHostVersion,
      maximum: manifest.maxHostVersion,
    )) {
      throw StateError('Plugin ${manifest.id} requires Michael ${manifest.minHostVersion}'
          '${manifest.maxHostVersion == null ? ' or later' : ' through ${manifest.maxHostVersion}'}; host is $hostVersion.');
    }
    if (manifest.minHostBuild != null && hostBuild < manifest.minHostBuild!) {
      throw StateError('Plugin ${manifest.id} requires build ${manifest.minHostBuild}; host build is $hostBuild.');
    }
    if (!michaelPluginVersionInRange(
      current: hostApiVersion,
      minimum: manifest.minHostApi,
      maximum: manifest.maxHostApi,
    )) {
      throw StateError('Plugin ${manifest.id} requires Host API ${manifest.minHostApi}'
          '${manifest.maxHostApi == null ? ' or later' : ' through ${manifest.maxHostApi}'}; host API is $hostApiVersion.');
    }
    final platformSupport = manifest.platforms[platform];
    if (platformSupport == null ||
        platformSupport == MichaelPluginPlatformSupport.unsupported) {
      throw StateError('Plugin does not support platform: $platform');
    }
    _plugins[manifest.id] = _RegisteredPlugin(manifest, enabled);
  }

  void setEnabled(String pluginId, bool enabled) {
    final plugin = _plugins[pluginId];
    if (plugin == null) throw StateError('Unknown plugin: $pluginId');
    plugin.enabled = enabled;
  }

  bool unregister(String pluginId) => _plugins.remove(pluginId) != null;

  MichaelPluginCommandMatch? resolveCommand(String input) {
    final normalized = _normalize(input);
    if (normalized.isEmpty) return null;

    for (final plugin in _plugins.values) {
      if (!plugin.enabled) continue;
      for (final command in plugin.manifest.commands) {
        for (final phrase in command.phrases) {
          final candidate = _normalize(phrase);
          if (candidate == normalized ||
              _matchesPoliteVariant(normalized, candidate)) {
            return MichaelPluginCommandMatch(
              pluginId: plugin.manifest.id,
              pluginName: plugin.manifest.name,
              commandId: command.id,
              skill: command.skill,
            );
          }
        }
      }
    }
    return null;
  }

  static String _normalize(String value) => MichaelPersianSpeech.normalize(value)
      .replaceAll(RegExp(r'[،.!؟?]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static bool _matchesPoliteVariant(String input, String phrase) =>
      input == '$phrase لطفا' || input == 'لطفا $phrase';
}

class _RegisteredPlugin {
  _RegisteredPlugin(this.manifest, this.enabled);

  final MichaelPluginManifest manifest;
  bool enabled;
}
