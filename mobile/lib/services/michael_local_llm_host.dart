import 'michael_engine_resource_manager.dart';

/// A model backend implemented by a concrete on-device inference engine.
///
/// The host owns resource leases; the adapter owns tokenizer, model files,
/// native runtime and inference details. Implementations must never silently
/// send prompts or conversation data to a network service.
abstract interface class MichaelLocalLlmAdapter {
  String get id;
  String get displayName;
  int get estimatedMemoryMb;
  bool get isHeavy;

  Future<bool> isAvailable();
  Future<void> load();
  Future<void> unload();

  Future<String> generate({
    required String prompt,
    required List<Map<String, String>> history,
    String pluginContext = '',
  });
}

/// Shared request boundary for local inference adapters. This is an
/// integration contract, not an inference engine; a real adapter is still
/// required before offline generative chat can run.
class MichaelLocalLlmHost {
  MichaelLocalLlmHost({required MichaelEngineResourceManager resources})
      : _resources = resources;

  final MichaelEngineResourceManager _resources;
  final Map<String, MichaelLocalLlmAdapter> _adapters = <String, MichaelLocalLlmAdapter>{};
  String? _preferredAdapterId;

  String? get preferredAdapterId => _preferredAdapterId;
  List<String> get registeredAdapterIds => List<String>.unmodifiable(_adapters.keys);

  void register(
    MichaelLocalLlmAdapter adapter, {
    bool preferred = false,
    MichaelEnginePriority priority = MichaelEnginePriority.interactive,
  }) {
    final id = adapter.id.trim();
    if (id != adapter.id ||
        !RegExp(r'^[a-zA-Z0-9._-]{1,96}$').hasMatch(id) ||
        adapter.estimatedMemoryMb < 1) {
      throw ArgumentError('مشخصات موتور زبانی محلی معتبر نیست.');
    }
    if (_adapters.containsKey(id)) {
      throw ArgumentError('موتور زبانی قبلاً ثبت شده است: $id');
    }

    _resources.register(MichaelEngineSpec(
      id: id,
      estimatedMemoryMb: adapter.estimatedMemoryMb,
      heavy: adapter.isHeavy,
      priority: priority,
      onLoad: adapter.load,
      onUnload: adapter.unload,
    ));
    _adapters[id] = adapter;
    if (preferred || _preferredAdapterId == null) {
      _preferredAdapterId = id;
    }
  }

  Future<void> unregister(String id) async {
    final adapter = _adapters[id];
    if (adapter == null) return;
    // Keep the adapter registered if the resource manager refuses removal
    // (for example, while a lease is active).
    await _resources.unregister(id);
    _adapters.remove(id);
    if (_preferredAdapterId == id) {
      _preferredAdapterId = _adapters.isEmpty ? null : _orderedAdapters().first.id;
    }
  }

  Future<bool> hasAvailableRuntime() async {
    for (final adapter in _orderedAdapters()) {
      try {
        if (await adapter.isAvailable()) return true;
      } catch (_) {
        // A broken optional runtime must not block other local backends.
      }
    }
    return false;
  }

  Future<String?> generate({
    required String prompt,
    required List<Map<String, String>> history,
    String pluginContext = '',
  }) async {
    for (final adapter in _orderedAdapters()) {
      bool available;
      try {
        available = await adapter.isAvailable();
      } catch (_) {
        continue;
      }
      if (!available) continue;

      MichaelEngineLease? lease;
      try {
        lease = await _resources.acquire(adapter.id);
        final result = await adapter.generate(
          prompt: prompt,
          history: List<Map<String, String>>.unmodifiable(history),
          pluginContext: pluginContext,
        );
        if (result.trim().isNotEmpty) return result.trim();
      } on MichaelEngineResourceException {
        rethrow;
      } catch (_) {
        // Try another installed local adapter. Never use a cloud fallback.
      } finally {
        await lease?.release();
      }
    }
    return null;
  }

  List<MichaelLocalLlmAdapter> _orderedAdapters() {
    final values = _adapters.values.toList();
    values.sort((a, b) {
      if (a.id == _preferredAdapterId) return -1;
      if (b.id == _preferredAdapterId) return 1;
      return a.id.compareTo(b.id);
    });
    return values;
  }
}
