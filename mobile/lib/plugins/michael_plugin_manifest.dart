import 'dart:convert';

class MichaelPluginCommand {
  const MichaelPluginCommand({
    required this.id,
    required this.phrases,
    required this.skill,
  });

  final String id;
  final List<String> phrases;
  final String skill;

  factory MichaelPluginCommand.fromJson(Map<String, dynamic> json) {
    final id = _requiredString(json, 'id');
    final skill = _requiredString(json, 'skill');
    final phrases = (json['phrases'] as List<dynamic>? ?? const [])
        .map((value) => value.toString().trim())
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    if (phrases.isEmpty) {
      throw const FormatException('Plugin command must define at least one phrase.');
    }
    return MichaelPluginCommand(id: id, phrases: phrases, skill: skill);
  }
}

class MichaelPluginHomeContribution {
  const MichaelPluginHomeContribution({
    required this.id,
    required this.kind,
    required this.title,
    required this.source,
  });

  final String id;
  final String kind;
  final String title;
  final String source;

  factory MichaelPluginHomeContribution.fromJson(Map<String, dynamic> json) {
    return MichaelPluginHomeContribution(
      id: _requiredString(json, 'id'),
      kind: _requiredString(json, 'kind'),
      title: _requiredString(json, 'title'),
      source: _requiredString(json, 'source'),
    );
  }
}

class MichaelPluginSettingContribution {
  const MichaelPluginSettingContribution({
    required this.id,
    required this.kind,
    required this.label,
  });

  final String id;
  final String kind;
  final String label;

  factory MichaelPluginSettingContribution.fromJson(Map<String, dynamic> json) {
    return MichaelPluginSettingContribution(
      id: _requiredString(json, 'id'),
      kind: _requiredString(json, 'kind'),
      label: _requiredString(json, 'label'),
    );
  }
}

class MichaelPluginManifest {
  const MichaelPluginManifest({
    required this.id,
    required this.name,
    required this.version,
    required this.minHostApi,
    required this.entrypoint,
    required this.permissions,
    required this.commands,
    required this.homeContributions,
    required this.settingsContributions,
  });

  final String id;
  final String name;
  final String version;
  final String minHostApi;
  final String entrypoint;
  final Set<String> permissions;
  final List<MichaelPluginCommand> commands;
  final List<MichaelPluginHomeContribution> homeContributions;
  final List<MichaelPluginSettingContribution> settingsContributions;

  factory MichaelPluginManifest.fromJson(Map<String, dynamic> json) {
    if (json['schemaVersion'] != 1) {
      throw const FormatException('Unsupported Michael plugin manifest schema.');
    }

    final id = _requiredString(json, 'id');
    if (!RegExp(r'^[a-zA-Z0-9]+(\.[a-zA-Z0-9_-]+){2,}$').hasMatch(id)) {
      throw const FormatException('Plugin id must be a reverse-domain identifier.');
    }

    final version = _requiredString(json, 'version');
    if (!RegExp(r'^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$')
        .hasMatch(version)) {
      throw const FormatException('Plugin version must be semantic versioning.');
    }

    final entrypoint = _requiredString(json, 'entrypoint');
    if (entrypoint.startsWith('/') ||
        entrypoint.contains('\\') ||
        entrypoint.split('/').any((part) => part == '..' || part.isEmpty)) {
      throw const FormatException('Plugin entrypoint must be a safe relative path.');
    }

    final api = json['api'];
    if (api is! Map<String, dynamic>) {
      throw const FormatException('Plugin API compatibility is required.');
    }
    final minHostApi = _requiredString(api, 'min');

    final permissions = (json['permissions'] as List<dynamic>? ?? const [])
        .map((value) => value.toString().trim())
        .where((value) => value.isNotEmpty)
        .toSet();

    final contributions = json['contributions'] as Map<String, dynamic>? ?? const {};
    List<T> parseList<T>(
      String key,
      T Function(Map<String, dynamic>) parser,
    ) {
      final values = contributions[key] as List<dynamic>? ?? const [];
      return values.map((value) {
        if (value is! Map<String, dynamic>) {
          throw FormatException('Invalid $key contribution.');
        }
        return parser(value);
      }).toList(growable: false);
    }

    final commands = parseList('commands', MichaelPluginCommand.fromJson);
    final commandIds = <String>{};
    for (final command in commands) {
      if (!commandIds.add(command.id)) {
        throw const FormatException('Duplicate plugin command id.');
      }
    }

    return MichaelPluginManifest(
      id: id,
      name: _requiredString(json, 'name'),
      version: version,
      minHostApi: minHostApi,
      entrypoint: entrypoint,
      permissions: permissions,
      commands: commands,
      homeContributions: parseList(
        'home',
        MichaelPluginHomeContribution.fromJson,
      ),
      settingsContributions: parseList(
        'settings',
        MichaelPluginSettingContribution.fromJson,
      ),
    );
  }

  static MichaelPluginManifest decode(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Plugin manifest root must be a JSON object.');
    }
    return MichaelPluginManifest.fromJson(decoded);
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('Missing required plugin field: $key');
  }
  return value.trim();
}
