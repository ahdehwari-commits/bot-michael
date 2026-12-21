import 'dart:async';

import 'michael_plugin_manifest.dart';

enum MichaelModelProviderState { installed, ready, running, unavailable }

class MichaelModelProviderEntry {
  const MichaelModelProviderEntry({
    required this.pluginId,
    required this.pluginName,
    required this.enabled,
    required this.contribution,
    required this.state,
    this.unavailableReason,
  });
  final String pluginId;
  final String pluginName;
  final bool enabled;
  final MichaelPluginModelProviderContribution contribution;
  final MichaelModelProviderState state;
  final String? unavailableReason;
  String get id => contribution.id;
  String get role => contribution.role;
  String get displayName => contribution.displayName;
  bool get selectable => enabled && state == MichaelModelProviderState.ready;

  MichaelModelProviderEntry copyWith({
    bool? enabled,
    MichaelModelProviderState? state,
    String? unavailableReason,
    bool clearUnavailableReason = false,
  }) => MichaelModelProviderEntry(
    pluginId: pluginId,
    pluginName: pluginName,
    enabled: enabled ?? this.enabled,
    contribution: contribution,
    state: state ?? this.state,
    unavailableReason: clearUnavailableReason ? null : unavailableReason ?? this.unavailableReason,
  );
}

/// Host-owned registry. It accepts only contributions from the verified plugin
/// host and does not execute adapter code or load native runtimes itself.
class MichaelModelHubRegistry {
  final Map<String, MichaelModelProviderEntry> _providers = {};
  final StreamController<int> _changes = StreamController<int>.broadcast();
  int _revision = 0;

  int get revision => _revision;
  Stream<int> get changes => _changes.stream;
  List<MichaelModelProviderEntry> get providers => List.unmodifiable(_providers.values);

  List<MichaelModelProviderEntry> providersForRole(String role) =>
      List.unmodifiable(_providers.values.where((entry) => entry.enabled && entry.role == role));

  void registerPlugin({
    required String pluginId,
    required String pluginName,
    required bool enabled,
    required Iterable<MichaelPluginModelProviderContribution> contributions,
  }) {
    final incoming = contributions.toList(growable: false);
    final incomingIds = <String>{};
    for (final contribution in incoming) {
      if (!incomingIds.add(contribution.id)) {
        throw StateError('Duplicate model provider ID in plugin: \${contribution.id}');
      }
      final existing = _providers[contribution.id];
      if (existing != null && existing.pluginId != pluginId) {
        throw StateError('Model provider ID is already owned by another plugin: \${contribution.id}');
      }
    }
    final previous = <String, MichaelModelProviderEntry>{
      for (final entry in _providers.values)
        if (entry.pluginId == pluginId) entry.id: entry,
    };
    _providers.removeWhere((_, entry) => entry.pluginId == pluginId);
    for (final contribution in incoming) {
      final old = previous[contribution.id];
      _providers[contribution.id] = MichaelModelProviderEntry(
        pluginId: pluginId,
        pluginName: pluginName,
        enabled: enabled,
        contribution: contribution,
        state: old?.state ?? MichaelModelProviderState.installed,
        unavailableReason: old?.unavailableReason,
      );
    }
    _notify();
  }

  void setPluginEnabled(String pluginId, bool enabled) {
    var changed = false;
    for (final entry in _providers.values.toList(growable: false)) {
      if (entry.pluginId != pluginId || entry.enabled == enabled) continue;
      _providers[entry.id] = entry.copyWith(enabled: enabled);
      changed = true;
    }
    if (changed) _notify();
  }

  void removePlugin(String pluginId) {
    final before = _providers.length;
    _providers.removeWhere((_, entry) => entry.pluginId == pluginId);
    if (_providers.length != before) _notify();
  }

  void setProviderState(String providerId, MichaelModelProviderState state, {String? unavailableReason}) {
    final entry = _providers[providerId];
    if (entry == null) throw StateError('Unknown model provider: $providerId');
    if (state == MichaelModelProviderState.unavailable &&
        (unavailableReason == null || unavailableReason.trim().isEmpty)) {
      throw ArgumentError('Unavailable providers require a reason.');
    }
    final reason = unavailableReason?.trim();
    _providers[providerId] = entry.copyWith(
      state: state,
      unavailableReason: state == MichaelModelProviderState.unavailable
          ? reason!.substring(0, reason.length > 240 ? 240 : reason.length)
          : null,
      clearUnavailableReason: state != MichaelModelProviderState.unavailable,
    );
    _notify();
  }

  void _notify() {
    _revision++;
    if (!_changes.isClosed) _changes.add(_revision);
  }

  Future<void> dispose() => _changes.close();
}
