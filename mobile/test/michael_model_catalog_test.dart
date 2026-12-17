import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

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
  test('reads architecture metadata from a GGUF header', () async {
    final file = File('${root.path}/tiny.gguf');
    final bytes = BytesBuilder();
    bytes.add(ascii.encode('GGUF'));
    void u32(int value) {
      final data = ByteData(4)..setUint32(0, value, Endian.little);
      bytes.add(data.buffer.asUint8List());
    }
    void u64(int value) {
      final data = ByteData(8)..setUint64(0, value, Endian.little);
      bytes.add(data.buffer.asUint8List());
    }
    void string(String value) {
      final data = utf8.encode(value);
      u64(data.length);
      bytes.add(data);
    }
    u32(3); // GGUF v3
    u64(0); // tensor count
    u64(1); // metadata key count
    string('general.architecture');
    u32(8); // string value
    string('llama');
    await file.writeAsBytes(bytes.takeBytes());

    final models = await MichaelModelCatalog().scan(root);
    expect(models, hasLength(1));
    expect(models.single.modelType, 'llama');
    expect(models.single.task, MichaelModelTask.causalLanguageModel);
    expect(models.single.backend, MichaelModelBackend.llamaCpp);
  });

}
