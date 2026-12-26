import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';

void main() {
  test('Balochi Brain template declares a training provider and teacher settings', () {
    final manifest = MichaelPluginManifest.decode(r'''
{
  "schemaVersion": 1,
  "id": "org.michael.balochi-brain",
  "name": "Balochi Brain",
  "version": "0.1.0",
  "publisher": {"id": "org.michael.samples", "keyId": "replace-with-real-publisher-key-id"},
  "host": {"minVersion": "0.3.0", "minBuild": 1},
  "api": {"min": "1.2.0"},
  "entrypoint": "main.js",
  "permissions": ["voice.registerCommand", "settings.registerField", "models.registerProvider", "storage.localKnowledge"],
  "platforms": {
    "android": {"support": "partial"},
    "ios": {"support": "partial"},
    "web": {"support": "partial"}
  },
  "contributions": {
    "commands": [
      {"id": "balochi.lesson.start", "phrases": ["شروع آموزش بلوچی", "تمرین بلوچی"], "skill": "balochi.lesson.start"}
    ],
    "context": [
      {"id": "balochi.teacher.context", "topics": ["بلوچی", "بلوچی مکرانی", "واژگان بلوچی"], "description": "کاربر آموزگار است و مایکل زبان‌آموز."}
    ],
    "settings": [
      {"id": "balochi.variant", "kind": "select", "label": "گونه زبانی", "options": ["مکرانی"], "defaultValue": "مکرانی"},
      {"id": "balochi.script", "kind": "select", "label": "خط نمایش", "options": ["عربی", "لاتین"], "defaultValue": "عربی"},
      {"id": "balochi.level", "kind": "select", "label": "سطح آموزشی", "options": ["مقدماتی", "پایه", "متوسط", "پیشرفته"], "defaultValue": "مقدماتی"},
      {"id": "balochi.teacherApproval", "kind": "toggle", "label": "تأیید آموزگار", "defaultValue": true}
    ],
    "models": [
      {
        "id": "org.michael.balochi.training",
        "displayName": "موتور آموزش بلوچی",
        "role": "training",
        "adapter": {"kind": "michael.model-provider", "protocolVersion": "1.0.0", "entrypoint": "adapters/model_adapter.js"},
        "runtime": {"engine": "llama.cpp.android", "format": ["gguf"], "execution": "on-device"},
        "capabilities": ["chat.completions"],
        "modelIds": ["balochi-qwen-2.5-7b-instruct"]
      }
    ]
  }
}
''');

    expect(manifest.id, 'org.michael.balochi-brain');
    expect(manifest.commands.single.id, 'balochi.lesson.start');
    expect(manifest.settingsContributions.map((setting) => setting.id).toSet(), {
      'balochi.variant',
      'balochi.script',
      'balochi.level',
      'balochi.teacherApproval',
    });
    expect(manifest.permissions, contains('storage.localKnowledge'));
    expect(manifest.modelProviders.single.role, 'training');
    expect(manifest.modelProviders.single.runtime.engine, 'llama.cpp.android');
    expect(manifest.modelProviders.single.modelIds.single, 'qwen2.5-0.5b-instruct-q4km');
  });
}
