import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/ai_models/michael_model_catalog.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('michael-model-catalog-');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('detects GGUF and routes a Qwen config to llama.cpp candidate', () async {
    final model = Directory('${root.path}/qwen-local')..createSync();
    File('${model.path}/config.json').writeAsStringSync(
      '{"model_type":"qwen2","architectures":["Qwen2ForCausalLM"]}',
    );
    File('${model.path}/qwen.Q4_K_M.gguf').writeAsStringSync('fixture');
    final models = await MichaelModelCatalog().scan(root);
    expect(models, hasLength(1));
    expect(models.single.task, MichaelModelTask.causalLanguageModel);
    expect(models.single.backend, MichaelModelBackend.llamaCpp);
    expect(models.single.readiness, MichaelModelReadiness.needsRuntime);
  });

  test('recognizes mT5 as text-to-text, not a causal chat model', () async {
    final model = Directory('${root.path}/mt5')..createSync();
    File('${model.path}/config.json').writeAsStringSync(
      '{"model_type":"mt5","is_encoder_decoder":true,"architectures":["MT5ForConditionalGeneration"]}',
    );
    File('${model.path}/model.safetensors').writeAsStringSync('fixture');
    final models = await MichaelModelCatalog().scan(root);
    expect(models.single.task, MichaelModelTask.textToText);
    expect(models.single.backend, MichaelModelBackend.transformersRuntime);
    expect(models.single.readiness, MichaelModelReadiness.needsConversion);
  });

  test('does not treat a raw safetensors checkpoint as directly runnable', () async {
    final model = Directory('${root.path}/raw')..createSync();
    File('${model.path}/model.safetensors').writeAsStringSync('fixture');
    final models = await MichaelModelCatalog().scan(root);
    expect(models.single.readiness, MichaelModelReadiness.needsConversion);
  });
}
