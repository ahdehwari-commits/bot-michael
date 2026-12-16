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
    final phrases = _stringSet(json['phrases'], 'command phrases').toList();
    if (phrases.isEmpty) {
      throw const FormatException('Plugin command must define at least one phrase.');
    }
    return MichaelPluginCommand(
      id: id,
      phrases: List.unmodifiable(phrases),
      skill: skill,
    );
  }
}

class MichaelPluginContextContribution {
  const MichaelPluginContextContribution({required this.id, required this.topics, required this.description});
  final String id;
  final List<String> topics;
  final String description;
  factory MichaelPluginContextContribution.fromJson(Map<String, dynamic> json) {
    final topics = _stringSet(json['topics'], 'context topics').toList(growable: false);
    if (topics.isEmpty) throw const FormatException('Context contribution must declare topics.');
    return MichaelPluginContextContribution(id: _requiredString(json, 'id'), topics: List.unmodifiable(topics), description: _requiredString(json, 'description'));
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
    required this.options,
    this.description,
    this.defaultValue,
  });

  final String id;
  final String kind;
  final String label;
  final String? description;
  final Object? defaultValue;
  final List<String> options;

  factory MichaelPluginSettingContribution.fromJson(Map<String, dynamic> json) {
    final kind = _requiredString(json, 'kind');
    const supportedKinds = <String>{'toggle', 'text', 'number', 'select'};
    if (!supportedKinds.contains(kind)) {
      throw FormatException('Unsupported plugin setting kind: $kind');
    }
    final rawOptions = json['options'];
    final options = <String>[];
    if (rawOptions != null) {
      if (rawOptions is! List<dynamic> || rawOptions.length > 64) {
        throw const FormatException('Plugin setting options must be a list of at most 64 items.');
      }
      for (final option in rawOptions) {
        if (option is! String || option.trim().isEmpty || option.length > 120) {
          throw const FormatException('Plugin setting contains an invalid option.');
        }
        options.add(option.trim());
      }
    }
    if (kind == 'select' && options.isEmpty) {
      throw const FormatException('Select settings must declare at least one option.');
    }
    if (kind != 'select' && options.isNotEmpty) {
      throw const FormatException('Only select settings may declare options.');
    }
    final defaultValue = json['defaultValue'];
    if (defaultValue != null) {
      final valid = switch (kind) {
        'toggle' => defaultValue is bool,
        'text' => defaultValue is String && defaultValue.length <= 500,
        'number' => defaultValue is num && defaultValue.isFinite,
        'select' => defaultValue is String && options.contains(defaultValue),
        _ => false,
      };
      if (!valid) throw const FormatException('Plugin setting defaultValue does not match its kind.');
    }
    return MichaelPluginSettingContribution(
      id: _requiredString(json, 'id'),
      kind: kind,
      label: _requiredString(json, 'label'),
      description: _optionalString(json, 'description'),
      defaultValue: defaultValue,
      options: List.unmodifiable(options),
    );
  }
}

enum MichaelPluginPlatformSupport { full, partial, unsupported }

class MichaelPluginHardwareDeclaration {
  const MichaelPluginHardwareDeclaration({
    required this.requiredCapabilities,
    required this.optionalCapabilities,
    required this.useCases,
  });

  final Set<String> requiredCapabilities;
  final Set<String> optionalCapabilities;
  final Map<String, String> useCases;

  factory MichaelPluginHardwareDeclaration.fromJson(
    Map<String, dynamic>? json,
  ) {
    if (json == null) {
      return const MichaelPluginHardwareDeclaration(
        requiredCapabilities: <String>{},
        optionalCapabilities: <String>{},
        useCases: <String, String>{},
      );
    }

    final requiredCapabilities =
        _stringSet(json['required'], 'hardware.required');
    final optionalCapabilities =
        _stringSet(json['optional'], 'hardware.optional');

    if (requiredCapabilities.intersection(optionalCapabilities).isNotEmpty) {
      throw const FormatException(
        'A hardware capability cannot be both required and optional.',
      );
    }

    const supported = <String>{
      'camera.capture',
      'microphone.capture',
      'speaker.playback',
      'sensors.accelerometer',
      'sensors.gyroscope',
      'sensors.magnetometer',
      'location.approximate',
      'location.precise',
      'bluetooth.scan',
      'bluetooth.connect',
      'robot.motion.request',
      'device.flashlight',
      'device.vibration',
      'device.battery.read',
      'security.biometric.prompt',
    };

    final declared =
        requiredCapabilities.union(optionalCapabilities);
    if (!supported.containsAll(declared)) {
      throw const FormatException(
        'Unknown hardware capability identifier.',
      );
    }

    final rawUseCases = json['useCases'];
    if (rawUseCases is! Map<String, dynamic>) {
      throw const FormatException('hardware.useCases must be an object.');
    }

    final useCases = <String, String>{};
    for (final entry in rawUseCases.entries) {
      if (!declared.contains(entry.key) ||
          entry.value is! String ||
          (entry.value as String).trim().isEmpty) {
        throw const FormatException(
          'Invalid hardware use case declaration.',
        );
      }
      useCases[entry.key] = (entry.value as String).trim();
    }

    if (!useCases.keys.toSet().containsAll(declared)) {
      throw const FormatException(
        'Every declared hardware capability needs a use case.',
      );
    }

    return MichaelPluginHardwareDeclaration(
      requiredCapabilities: Set.unmodifiable(requiredCapabilities),
      optionalCapabilities: Set.unmodifiable(optionalCapabilities),
      useCases: Map.unmodifiable(useCases),
    );
  }
}

class MichaelPluginManifest {
  const MichaelPluginManifest({
    required this.id,
    required this.name,
    required this.version,
    required this.publisherId,
    required this.publisherKeyId,
    required this.minHostVersion,
    required this.maxHostVersion,
    required this.minHostBuild,
    required this.minHostApi,
    required this.maxHostApi,
    required this.entrypoint,
    required this.permissions,
    required this.platforms,
    required this.hardware,
    required this.commands,
    required this.contextContributions,
    required this.homeContributions,
    required this.settingsContributions,
  });

  final String id;
  final String name;
  final String version;
  final String publisherId;
  final String publisherKeyId;
  final String minHostVersion;
  final String? maxHostVersion;
  final int? minHostBuild;
  final String minHostApi;
  final String? maxHostApi;
  final String entrypoint;
  final Set<String> permissions;
  final Map<String, MichaelPluginPlatformSupport> platforms;
  final MichaelPluginHardwareDeclaration hardware;
  final List<MichaelPluginCommand> commands;
  final List<MichaelPluginContextContribution> contextContributions;
  final List<MichaelPluginHomeContribution> homeContributions;
  final List<MichaelPluginSettingContribution> settingsContributions;

  factory MichaelPluginManifest.fromJson(Map<String, dynamic> json) {
    if (json['schemaVersion'] != 1) {
      throw const FormatException(
        'Unsupported Michael plugin manifest schema.',
      );
    }

    final id = _requiredString(json, 'id');
    if (!RegExp(r'^[a-z0-9]+(\.[a-z0-9_-]+){2,}$').hasMatch(id)) {
      throw const FormatException(
        'Plugin id must be a lowercase reverse-domain identifier.',
      );
    }

    final version = _requiredString(json, 'version');
    if (!RegExp(
      r'^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$',
    ).hasMatch(version)) {
      throw const FormatException(
        'Plugin version must use semantic versioning.',
      );
    }

    final publisher = json['publisher'];
    if (publisher is! Map<String, dynamic>) {
      throw const FormatException(
        'Plugin publisher identity is required.',
      );
    }
    final publisherId = _requiredString(publisher, 'id');
    final publisherKeyId = _requiredString(publisher, 'keyId');
    if (publisherId.length > 128 ||
        !RegExp(r'^[a-zA-Z0-9]+(\.[a-zA-Z0-9_-]+){1,}$')
            .hasMatch(publisherId) ||
        !RegExp(r'^[A-Za-z0-9._-]{1,64}$')
            .hasMatch(publisherKeyId)) {
      throw const FormatException(
        'Plugin publisher identity is invalid.',
      );
    }

    final host = json['host'];
    if (host is! Map<String, dynamic>) {
      throw const FormatException('Host compatibility is required.');
    }
    final minHostVersion = _requiredString(host, 'minVersion');
    _parseVersion(minHostVersion, 'host.minVersion');
    final maxHostVersion = _optionalString(host, 'maxVersion');
    if (maxHostVersion != null) {
      _validateVersionRange(maxHostVersion, 'host.maxVersion');
    }
    final minHostBuild = host['minBuild'];
    if (minHostBuild != null &&
        (minHostBuild is! int || minHostBuild < 1)) {
      throw const FormatException(
        'host.minBuild must be a positive integer.',
      );
    }
    if (maxHostVersion != null &&
        _compareVersionRanges(minHostVersion, maxHostVersion) > 0) {
      throw const FormatException(
        'host.maxVersion cannot be lower than host.minVersion.',
      );
    }

    final api = json['api'];
    if (api is! Map<String, dynamic>) {
      throw const FormatException(
        'Plugin API compatibility is required.',
      );
    }
    final minHostApi = _requiredString(api, 'min');
    _parseVersion(minHostApi, 'api.min');
    final maxHostApi = _optionalString(api, 'max');
    if (maxHostApi != null) {
      _validateVersionRange(maxHostApi, 'api.max');
    }
    if (maxHostApi != null &&
        _compareVersionRanges(minHostApi, maxHostApi) > 0) {
      throw const FormatException(
        'api.max cannot be lower than api.min.',
      );
    }

    final entrypoint = _requiredString(json, 'entrypoint');
    if (entrypoint.startsWith('/') ||
        entrypoint.contains(r'\') ||
        entrypoint.split('/').any(
          (part) => part == '..' || part == '.' || part.isEmpty,
        )) {
      throw const FormatException(
        'Plugin entrypoint must be a safe relative path.',
      );
    }

    final permissions = _stringSet(json['permissions'], 'permissions');

    final rawPlatforms = json['platforms'];
    final platforms = <String, MichaelPluginPlatformSupport>{};
    if (rawPlatforms != null) {
      if (rawPlatforms is! Map<String, dynamic>) {
        throw const FormatException('platforms must be an object.');
      }
      const platformNames = <String>{'android', 'web', 'ios'};
      for (final entry in rawPlatforms.entries) {
        if (!platformNames.contains(entry.key) ||
            entry.value is! Map<String, dynamic>) {
          throw const FormatException(
            'Unknown or invalid plugin platform declaration.',
          );
        }
        final support = _requiredString(
          entry.value as Map<String, dynamic>,
          'support',
        );
        final parsed = switch (support) {
          'full' => MichaelPluginPlatformSupport.full,
          'partial' => MichaelPluginPlatformSupport.partial,
          'unsupported' => MichaelPluginPlatformSupport.unsupported,
          _ => throw const FormatException(
              'Invalid platform support value.',
            ),
        };
        platforms[entry.key] = parsed;
      }
    }

    final hardwareJson = json['hardware'];
    if (hardwareJson != null &&
        hardwareJson is! Map<String, dynamic>) {
      throw const FormatException('hardware must be an object.');
    }
    final hardware = MichaelPluginHardwareDeclaration.fromJson(
      hardwareJson as Map<String, dynamic>?,
    );

    final rawContributions = json['contributions'];
    if (rawContributions is! Map<String, dynamic>) {
      throw const FormatException(
        'Plugin contributions must be an object.',
      );
    }
    const allowedContributionTypes = <String>{
      'commands',
      'context',
      'home',
      'settings',
    };
    if (!allowedContributionTypes.containsAll(rawContributions.keys)) {
      throw const FormatException(
        'Unknown plugin contribution type.',
      );
    }

    List<T> parseList<T>(
      String key,
      T Function(Map<String, dynamic>) parser,
    ) {
      final rawValues = rawContributions[key] ?? const <dynamic>[];
      if (rawValues is! List<dynamic> || rawValues.length > 100) {
        throw FormatException('Invalid $key contribution list.');
      }
      return rawValues.map((value) {
        if (value is! Map<String, dynamic>) {
          throw FormatException('Invalid $key contribution.');
        }
        return parser(value);
      }).toList(growable: false);
    }

    final commands = parseList(
      'commands',
      MichaelPluginCommand.fromJson,
    );
    final contextContributions = parseList('context', MichaelPluginContextContribution.fromJson);
    final homeContributions = parseList(
      'home',
      MichaelPluginHomeContribution.fromJson,
    );
    final settingsContributions = parseList(
      'settings',
      MichaelPluginSettingContribution.fromJson,
    );

    final contributionIds = <String>{};
    for (final id in <String>[
      ...commands.map((item) => item.id),
      ...contextContributions.map((item) => item.id),
      ...homeContributions.map((item) => item.id),
      ...settingsContributions.map((item) => item.id),
    ]) {
      if (!contributionIds.add(id)) {
        throw const FormatException(
          'Duplicate plugin contribution id.',
        );
      }
    }

    return MichaelPluginManifest(
      id: id,
      name: _requiredString(json, 'name'),
      version: version,
      publisherId: publisherId,
      publisherKeyId: publisherKeyId,
      minHostVersion: minHostVersion,
      maxHostVersion: maxHostVersion,
      minHostBuild: minHostBuild as int?,
      minHostApi: minHostApi,
      maxHostApi: maxHostApi,
      entrypoint: entrypoint,
      permissions: Set.unmodifiable(permissions),
      platforms: Map.unmodifiable(platforms),
      hardware: hardware,
      commands: List.unmodifiable(commands),
      contextContributions: List.unmodifiable(contextContributions),
      homeContributions: List.unmodifiable(homeContributions),
      settingsContributions: List.unmodifiable(settingsContributions),
    );
  }

  static MichaelPluginManifest decode(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Plugin manifest root must be a JSON object.',
      );
    }
    return MichaelPluginManifest.fromJson(decoded);
  }
}

Set<String> _stringSet(dynamic value, String field) {
  if (value == null) return <String>{};
  if (value is! List<dynamic>) {
    throw FormatException('$field must be an array.');
  }
  final result = <String>{};
  for (final item in value) {
    if (item is! String || item.trim().isEmpty) {
      throw FormatException('$field contains an invalid value.');
    }
    result.add(item.trim());
  }
  return Set.unmodifiable(result);
}

String? _optionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('$key must be a non-empty string.');
  }
  return value.trim();
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('Missing required plugin field: $key');
  }
  return value.trim();
}

List<int> _parseVersion(String value, String field) {
  final match = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(value);
  if (match == null) {
    throw FormatException(
      '$field must use stable x.y.z version syntax.',
    );
  }
  return [
    int.parse(match[1]!),
    int.parse(match[2]!),
    int.parse(match[3]!),
  ];
}

void _validateVersionRange(String value, String field) {
  if (RegExp(r'^\d+\.x$').hasMatch(value)) return;
  _parseVersion(value, field);
}

int _compareVersionRanges(String minimum, String maximum) {
  final lower = _rangeLowerBound(minimum);
  if (RegExp(r'^\d+\.x$').hasMatch(maximum)) {
    final upperExclusive = [
      int.parse(maximum.split('.')[0]) + 1,
      0,
      0,
    ];
    return _compareParts(lower, upperExclusive) < 0 ? -1 : 1;
  }
  return _compareParts(
    lower,
    _parseVersion(maximum, 'maximum version'),
  );
}

List<int> _rangeLowerBound(String value) {
  if (RegExp(r'^\d+\.x$').hasMatch(value)) {
    return [
      int.parse(value.split('.')[0]),
      0,
      0,
    ];
  }
  return _parseVersion(value, 'version range');
}

bool michaelPluginVersionInRange({
  required String current,
  required String minimum,
  String? maximum,
}) {
  final currentParts = _parseVersion(current, 'host version');
  final minParts = _rangeLowerBound(minimum);
  if (_compareParts(currentParts, minParts) < 0) return false;
  if (maximum == null) return true;
  if (RegExp(r'^\d+\.x$').hasMatch(maximum)) {
    final major = int.parse(maximum.split('.')[0]);
    return currentParts[0] < major + 1;
  }
  return _compareParts(
    currentParts,
    _parseVersion(maximum, 'maximum version'),
  ) <= 0;
}

int _compareParts(List<int> a, List<int> b) {
  for (var i = 0; i < 3; i++) {
    final comparison = a[i].compareTo(b[i]);
    if (comparison != 0) return comparison;
  }
  return 0;
}
