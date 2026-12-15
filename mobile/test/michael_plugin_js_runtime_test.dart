import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_js_runtime.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';

MichaelPluginManifest _manifest() => MichaelPluginManifest.decode('''
{
  "schemaVersion": 1,
  "id": "com.michael.test.runtime",
  "name": "Runtime test",
  "version": "1.0.0",
  "publisher": {"id": "org.michael.test", "keyId": "runtime-test"},
  "host": {"minVersion": "0.3.0"},
  "platforms": {"android": {"support": "full"}},
  "api": {"min": "1.0.0", "max": "1.x"},
  "entrypoint": "runtime/main.js",
  "permissions": [],
  "contributions": {}
}
''');

void main() {
  late Directory root;
  late Directory runtimeDirectory;
  late MichaelPluginJsRuntime runtime;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('michael-js-runtime-');
    runtimeDirectory = Directory('${root.path}/runtime');
    await runtimeDirectory.create(recursive: true);
    runtime = MichaelPluginJsRuntime();
  });

  tearDown(() async {
    await runtime.dispose();
    if (await root.exists()) await root.delete(recursive: true);
  });

  Future<void> writeScript(String source) async {
    await File('${runtimeDirectory.path}/main.js').writeAsString(source);
  }

  test('loads plugin and invokes JSON command handler', () async {\n    skip: (!Platform.isAndroid && !Platform.isIOS) ? 'QuickJS native bridge is only bundled for Android/iOS targets' : null,
    await writeScript('''
      globalThis.MichaelPlugin = Object.freeze({
        onCommand(input) {
          return {message: 'تمرین آغاز شد', command: input.commandId};
        }
      });
    ''');
    await runtime.load(manifest: _manifest(), packageDirectory: root);
    final result = runtime.invokeCommand('coach.start', const {'locale': 'fa-IR'});
    expect(result?['message'], 'تمرین آغاز شد');
    expect(result?['command'], 'coach.start');
  });

  test('rejects script without MichaelPlugin registration', () async {\n    skip: (!Platform.isAndroid && !Platform.isIOS) ? 'QuickJS native bridge is only bundled for Android/iOS targets' : null,
    await writeScript('globalThis.otherPlugin = {};');
    await expectLater(
      runtime.load(manifest: _manifest(), packageDirectory: root),
      throwsA(anything),
    );
    expect(runtime.isLoaded, isFalse);
  });

  test('rejects scripts exceeding the byte limit', () async {
    await writeScript('a' * (MichaelPluginJsRuntime.maxScriptBytes + 1));
    await expectLater(
      runtime.load(manifest: _manifest(), packageDirectory: root),
      throwsFormatException,
    );
  });

  test('rejects oversized JSON input before evaluation', () async {\n    skip: (!Platform.isAndroid && !Platform.isIOS) ? 'QuickJS native bridge is only bundled for Android/iOS targets' : null,
    await writeScript('globalThis.MichaelPlugin = {onCommand: () => ({message: "ok"})};');
    await runtime.load(manifest: _manifest(), packageDirectory: root);
    expect(
      () => runtime.invokeCommand(
        'coach.start',
        {'payload': 'x' * (MichaelPluginJsRuntime.maxInputBytes + 1)},
      ),
      throwsFormatException,
    );
  });

  test('rejects non-object plugin return values', () async {\n    skip: (!Platform.isAndroid && !Platform.isIOS) ? 'QuickJS native bridge is only bundled for Android/iOS targets' : null,
    await writeScript('globalThis.MichaelPlugin = {onCommand: () => "not-an-object"};');
    await runtime.load(manifest: _manifest(), packageDirectory: root);
    expect(
      () => runtime.invokeCommand('coach.start', const {}),
      throwsFormatException,
    );
  });

  test('rejects oversized JSON output', () async {\n    skip: (!Platform.isAndroid && !Platform.isIOS) ? 'QuickJS native bridge is only bundled for Android/iOS targets' : null,
    await writeScript('globalThis.MichaelPlugin = {onCommand: () => ({message: "x".repeat(40000)})};');
    await runtime.load(manifest: _manifest(), packageDirectory: root);
    expect(
      () => runtime.invokeCommand('coach.start', const {}),
      throwsFormatException,
    );
  });
}
