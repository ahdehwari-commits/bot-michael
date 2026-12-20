/// Contract for an installable AI-model engine plugin.
///
/// Personality and conversation policy stay in Michael's core. A model plugin
/// only performs inference and can be replaced without changing that identity.
abstract interface class MichaelModelEnginePlugin {
  String get id;
  String get displayName;
  Future<bool> isAvailable();

  Future<String> generate({
    required String prompt,
    required List<Map<String, String>> history,
  });
}

/// Runtime registry for model-engine plugins. The registry intentionally has
/// no built-in/cloud default: a model engine must be explicitly installed and
/// selected by the host before inference can run.
class MichaelModelEngineRegistry {
  final Map<String, MichaelModelEnginePlugin> _engines = <String, MichaelModelEnginePlugin>{};
  String? _activeId;

  List<MichaelModelEnginePlugin> get engines =>
      List<MichaelModelEnginePlugin>.unmodifiable(_engines.values);
  String? get activeId => _activeId;
  MichaelModelEnginePlugin? get activeEngine =>
      _activeId == null ? null : _engines[_activeId];

  void register(MichaelModelEnginePlugin engine) {
    final id = engine.id.trim();
    if (id.isEmpty || !RegExp(r'^[a-zA-Z0-9._-]{1,96}$').hasMatch(id)) {
      throw ArgumentError.value(engine.id, 'engine.id', 'Invalid model engine ID');
    }
    if (_engines.containsKey(id)) {
      throw StateError('Model engine is already registered: $id');
    }
    _engines[id] = engine;
  }

  Future<void> activate(String id) async {
    final engine = _engines[id];
    if (engine == null) throw StateError('Model engine is not installed: $id');
    if (!await engine.isAvailable()) {
      throw StateError('Model engine is installed but unavailable: $id');
    }
    _activeId = id;
  }

  void deactivate() => _activeId = null;

  bool unregister(String id) {
    if (_activeId == id) _activeId = null;
    return _engines.remove(id) != null;
  }

  Future<String?> generate({
    required String prompt,
    required List<Map<String, String>> history,
  }) async {
    final engine = activeEngine;
    if (engine == null) return null;
    if (!await engine.isAvailable()) {
      _activeId = null;
      throw StateError('Active model engine became unavailable: ${engine.id}');
    }
    final answer = (await engine.generate(prompt: prompt, history: history)).trim();
    if (answer.isEmpty) throw StateError('Model engine returned an empty answer: ${engine.id}');
    return answer.length > 12000 ? answer.substring(0, 12000) : answer;
  }
}
