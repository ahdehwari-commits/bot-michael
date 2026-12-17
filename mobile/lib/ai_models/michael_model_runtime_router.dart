import 'michael_model_catalog.dart';

/// Native adapters implement this contract inside the host app. Plugins only
/// request operations through a permission-checked host bridge; they never
/// load arbitrary native libraries or execute model files themselves.
abstract interface class MichaelModelRuntimeAdapter {
  String get id;
  bool supports(MichaelModelDescriptor model);
  Future<bool> isAvailable();
  Future<void> load(MichaelModelDescriptor model);
  Future<String> generate(String prompt, {int maxTokens = 256});
  Future<void> unload();
}

class MichaelModelRuntimeRouter {
  MichaelModelRuntimeRouter(this.adapters);

  final List<MichaelModelRuntimeAdapter> adapters;

  Future<MichaelModelRuntimeAdapter?> select(MichaelModelDescriptor model) async {
    for (final adapter in adapters) {
      if (adapter.supports(model) && await adapter.isAvailable()) return adapter;
    }
    return null;
  }

  Future<String> explainUnavailable(MichaelModelDescriptor model) async {
    final adapter = await select(model);
    if (adapter != null) return 'Adapter ${adapter.id} is available.';
    switch (model.readiness) {
      case MichaelModelReadiness.needsRuntime:
        return 'The file format is recognized, but its native runtime is not installed or registered.';
      case MichaelModelReadiness.needsConversion:
        return 'This checkpoint needs a compatible Transformers/ONNX export or a dedicated runtime adapter.';
      case MichaelModelReadiness.unsupported:
        return 'No supported model format was found.';
      case MichaelModelReadiness.runnableCandidate:
        return 'The model is a candidate; a runtime self-test is still required.';
    }
  }
}
