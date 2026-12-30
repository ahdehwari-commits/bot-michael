import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_llama_cpp_android_driver.dart';

void main() {
  late Directory root;
  late MichaelLlamaCppAndroidDriver driver;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('michael-gguf-test-');
    driver = MichaelLlamaCppAndroidDriver(modelDirectory: root);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('only registered, existing GGUF files satisfy model readiness', () async {
    final model = File('${root.path}/qwen.gguf');
    await model.writeAsBytes([0x47, 0x47, 0x55, 0x46]);
    expect(driver.hasModel('qwen-test'), isFalse);
    driver.registerModelFile(modelId: 'qwen-test', file: model);
    expect(driver.hasModel('qwen-test'), isTrue);
    await model.delete();
    expect(driver.hasModel('qwen-test'), isFalse);
  });

  test('rejects model files outside the app-private model directory', () async {
    final outside = await Directory.systemTemp.createTemp('michael-outside-');
    addTearDown(() => outside.delete(recursive: true));
    final model = File('${outside.path}/model.gguf');
    await model.writeAsBytes([0x47, 0x47, 0x55, 0x46]);
    expect(
      () => driver.registerModelFile(modelId: 'qwen-test', file: model),
      throwsArgumentError,
    );
  });

  test('rejects empty or non-GGUF files', () async {
    final empty = File('${root.path}/empty.gguf');
    await empty.writeAsBytes([]);
    expect(
      () => driver.registerModelFile(modelId: 'empty', file: empty),
      throwsArgumentError,
    );
    final wrong = File('${root.path}/model.bin');
    await wrong.writeAsBytes([1]);
    expect(
      () => driver.registerModelFile(modelId: 'wrong', file: wrong),
      throwsArgumentError,
    );
  });
}
