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

class MichaelPluginHomeComponent {
  const MichaelPluginHomeComponent({
    required this.type,
    this.text,
    this.label,
    this.value,
    this.actionId,
    this.settingId,
    this.maxValue,
    this.items = const <String>[],
  });

  final String type;
  final String? text;
  final String? label;
  final String? value;
  final String? actionId;
  final String? settingId;
  final double? maxValue;
  final List<String> items;

  factory MichaelPluginHomeComponent.fromJson(Map<String, dynamic> json) {
    final type = _requiredString(json, 'type');
    const supported = <String>{
      'text', 'metric', 'badge', 'progress', 'list', 'button', 'divider',
    };
    if (!supported.contains(type)) {
      throw FormatException('Unsupported plugin home component: $type');
    }
    String? optionalText(String key, {int max = 500}) {
      final raw = json[key];
      if (raw == null) return null;
      if (raw is! String || raw.length > max) {
        throw FormatException('Invalid plugin home component field: $key');
      }
      return raw;
    }
    final rawItems = json['items'];
    final items = <String>[];
    if (rawItems != null) {
      if (rawItems is! List<dynamic> || rawItems.length > 16) {
        throw const FormatException('Plugin home list supports at most 16 items.');
      }
      for (final item in rawItems) {
        if (item is! String || item.trim().isEmpty || item.length > 180) {
          throw const FormatException('Invalid plugin home list item.');
        }
        items.add(item.trim());
      }
    }
    final actionId = optionalText('actionId', max: 96);
    final settingId = optionalText('settingId', max: 96);
    if (settingId != null &&
        !RegExp(r'^[a-zA-Z0-9._-]{1,96}
    final value = optionalText('value', max: 120);
    final rawMax = json['maxValue'];
    double? maxValue;
    if (rawMax != null) {
      if (rawMax is! num || !rawMax.isFinite || rawMax <= 0) {
        throw const FormatException('Plugin progress maxValue must be positive.');
      }
      maxValue = rawMax.toDouble();
    }
    switch (type) {
      case 'text':
      case 'badge':
        if ((text == null || text.trim().isEmpty) && settingId == null) {
          throw FormatException('$type components require text or settingId.');
        }
        break;
      case 'metric':
        if (label == null || label.isEmpty || (value == null && settingId == null)) {
          throw const FormatException('Metric components require label and value or settingId.');
        }
        break;
      case 'progress':
        final progressValue = value == null ? null : double.tryParse(value);
        if (label == null ||
            (value == null && settingId == null) ||
            (value != null &&
                (progressValue == null ||
                    !progressValue.isFinite ||
                    progressValue < 0 ||
                    maxValue == null ||
                    progressValue > maxValue)) ||
            maxValue == null) {
          throw const FormatException('Progress components require a valid value or settingId and maxValue.');
        }
        break;
      case 'list':
        if (items.isEmpty) {
          throw const FormatException('List components require at least one item.');
        }
        break;
      case 'button':
        if (label == null || label.isEmpty || actionId == null || actionId.isEmpty) {
          throw const FormatException('Button components require label and actionId.');
        }
        break;
      case 'divider':
        break;
    }
    return MichaelPluginHomeComponent(
      type: type,
      text: text,
      label: label,
      value: value,
      actionId: actionId,
      settingId: settingId,
      maxValue: maxValue,
      items: List.unmodifiable(items),
    );
  }
}

class MichaelPluginHomeContribution {
  const MichaelPluginHomeContribution({
    required this.id,
    required this.kind,
    required this.title,
    required this.source,
    required this.description,
    required this.icon,
    required this.actionLabel,
    this.components = const <MichaelPluginHomeComponent>[],
  });

  final String id;
  final String kind;
  final String title;
  final String source;
  final String? description;
  final String icon;
  final String actionLabel;
  final List<MichaelPluginHomeComponent> components;

  factory MichaelPluginHomeContribution.fromJson(Map<String, dynamic> json) {
    const supportedKinds = <String>{'summary', 'action', 'status', 'tool'};
    const supportedIcons = <String>{
      'extension', 'sports_soccer', 'fitness_center', 'insights',
      'camera_alt', 'settings', 'robot', 'school',
    };
    final kind = _requiredString(json, 'kind');
    final icon = _optionalString(json, 'icon') ?? 'extension';
    final description = _optionalString(json, 'description');
    final actionLabel = _optionalString(json, 'actionLabel') ?? 'اجرا در مایکل';
    if (!supportedKinds.contains(kind)) {
      throw const FormatException('Unsupported home contribution kind.');
    }
    if (!supportedIcons.contains(icon)) {
      throw const FormatException('Unsupported home contribution icon.');
    }
    if ((description?.length ?? 0) > 240 || actionLabel.length > 40) {
      throw const FormatException('Home contribution display text is too long.');
    }
    final rawComponents = json['components'];
    if (rawComponents != null &&
        (rawComponents is! List<dynamic> || rawComponents.length > 24)) {
      throw const FormatException('A plugin home card supports at most 24 components.');
    }
    final components = (rawComponents as List<dynamic>? ?? const <dynamic>[])
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException('Invalid plugin home component.');
          }
          return MichaelPluginHomeComponent.fromJson(item);
        })
        .toList(growable: false);
    final actionComponents = components
        .where((item) => item.type == 'button')
        .toList(growable: false);
    final actionIds = actionComponents.map((item) => item.actionId).toSet();
    if (actionIds.length != actionComponents.length) {
      throw const FormatException('Plugin home action IDs must be unique within a card.');
    }
    return MichaelPluginHomeContribution(
      id: _requiredString(json, 'id'),
      kind: kind,
      title: _requiredString(json, 'title'),
      source: _requiredString(json, 'source'),
      description: description,
      icon: icon,
      actionLabel: actionLabel,
      components: List.unmodifiable(components),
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
    final declaredDefault = json['defaultValue'];
    if (declaredDefault != null) {
      final valid = switch (kind) {
        'toggle' => declaredDefault is bool,
        'text' => declaredDefault is String && declaredDefault.length <= 500,
        'number' => declaredDefault is num && declaredDefault.isFinite,
        'select' => declaredDefault is String && options.contains(declaredDefault),
        _ => false,
      };
      if (!valid) throw const FormatException('Plugin setting defaultValue does not match its kind.');
    }
    final defaultValue = declaredDefault ?? switch (kind) {
      'toggle' => false,
      'select' => options.first,
      _ => null,
    };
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
    if (commands.isNotEmpty && !permissions.contains('voice.registerCommand')) {
      throw const FormatException('Command contributions require voice.registerCommand permission.');
    }
    if (homeContributions.isNotEmpty && !permissions.contains('home.registerWidget')) {
      throw const FormatException('Home contributions require home.registerWidget permission.');
    }
    if (settingsContributions.isNotEmpty && !permissions.contains('settings.registerField')) {
      throw const FormatException('Settings contributions require settings.registerField permission.');
    }
    final declaredSettingIds = settingsContributions.map((item) => item.id).toSet();
    for (final card in homeContributions) {
      for (final component in card.components) {
        if (component.settingId != null &&
            !declaredSettingIds.contains(component.settingId)) {
          throw FormatException(
            'Home component references an undeclared setting: ${component.settingId}',
          );
        }
      }
    }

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
).hasMatch(settingId)) {
      throw const FormatException('Invalid plugin setting binding identifier.');
    }
    final label = optionalText('label', max: 120);
    final text = optionalText('text');
    final value = optionalText('value', max: 120);
    final rawMax = json['maxValue'];
    double? maxValue;
    if (rawMax != null) {
      if (rawMax is! num || !rawMax.isFinite || rawMax <= 0) {
        throw const FormatException('Plugin progress maxValue must be positive.');
      }
      maxValue = rawMax.toDouble();
    }
    switch (type) {
      case 'text':
      case 'badge':
        if (text == null || text.trim().isEmpty) {
          throw FormatException('$type components require text.');
        }
        break;
      case 'metric':
        if (label == null || label.isEmpty || value == null) {
          throw const FormatException('Metric components require label and value.');
        }
        break;
      case 'progress':
        final progressValue = value == null ? null : double.tryParse(value);
        if (label == null ||
            progressValue == null ||
            !progressValue.isFinite ||
            progressValue < 0 ||
            maxValue == null ||
            progressValue > maxValue) {
          throw const FormatException('Progress components require a valid value between zero and maxValue.');
        }
        break;
      case 'list':
        if (items.isEmpty) {
          throw const FormatException('List components require at least one item.');
        }
        break;
      case 'button':
        if (label == null || label.isEmpty || actionId == null || actionId.isEmpty) {
          throw const FormatException('Button components require label and actionId.');
        }
        break;
      case 'divider':
        break;
    }
    return MichaelPluginHomeComponent(
      type: type,
      text: text,
      label: label,
      value: value,
      actionId: actionId,
      maxValue: maxValue,
      items: List.unmodifiable(items),
    );
  }
}

class MichaelPluginHomeContribution {
  const MichaelPluginHomeContribution({
    required this.id,
    required this.kind,
    required this.title,
    required this.source,
    required this.description,
    required this.icon,
    required this.actionLabel,
    this.components = const <MichaelPluginHomeComponent>[],
  });

  final String id;
  final String kind;
  final String title;
  final String source;
  final String? description;
  final String icon;
  final String actionLabel;
  final List<MichaelPluginHomeComponent> components;

  factory MichaelPluginHomeContribution.fromJson(Map<String, dynamic> json) {
    const supportedKinds = <String>{'summary', 'action', 'status', 'tool'};
    const supportedIcons = <String>{
      'extension', 'sports_soccer', 'fitness_center', 'insights',
      'camera_alt', 'settings', 'robot', 'school',
    };
    final kind = _requiredString(json, 'kind');
    final icon = _optionalString(json, 'icon') ?? 'extension';
    final description = _optionalString(json, 'description');
    final actionLabel = _optionalString(json, 'actionLabel') ?? 'اجرا در مایکل';
    if (!supportedKinds.contains(kind)) {
      throw const FormatException('Unsupported home contribution kind.');
    }
    if (!supportedIcons.contains(icon)) {
      throw const FormatException('Unsupported home contribution icon.');
    }
    if ((description?.length ?? 0) > 240 || actionLabel.length > 40) {
      throw const FormatException('Home contribution display text is too long.');
    }
    final rawComponents = json['components'];
    if (rawComponents != null &&
        (rawComponents is! List<dynamic> || rawComponents.length > 24)) {
      throw const FormatException('A plugin home card supports at most 24 components.');
    }
    final components = (rawComponents as List<dynamic>? ?? const <dynamic>[])
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException('Invalid plugin home component.');
          }
          return MichaelPluginHomeComponent.fromJson(item);
        })
        .toList(growable: false);
    final actionComponents = components
        .where((item) => item.type == 'button')
        .toList(growable: false);
    final actionIds = actionComponents.map((item) => item.actionId).toSet();
    if (actionIds.length != actionComponents.length) {
      throw const FormatException('Plugin home action IDs must be unique within a card.');
    }
    return MichaelPluginHomeContribution(
      id: _requiredString(json, 'id'),
      kind: kind,
      title: _requiredString(json, 'title'),
      source: _requiredString(json, 'source'),
      description: description,
      icon: icon,
      actionLabel: actionLabel,
      components: List.unmodifiable(components),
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
    if (commands.isNotEmpty && !permissions.contains('voice.registerCommand')) {
      throw const FormatException('Command contributions require voice.registerCommand permission.');
    }
    if (homeContributions.isNotEmpty && !permissions.contains('home.registerWidget')) {
      throw const FormatException('Home contributions require home.registerWidget permission.');
    }
    if (settingsContributions.isNotEmpty && !permissions.contains('settings.registerField')) {
      throw const FormatException('Settings contributions require settings.registerField permission.');
    }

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
).hasMatch(settingId)) {
      throw const FormatException('Invalid plugin home setting reference.');
    }
    final text = optionalText('text');
    final value = optionalText('value', max: 120);
    final rawMax = json['maxValue'];
    double? maxValue;
    if (rawMax != null) {
      if (rawMax is! num || !rawMax.isFinite || rawMax <= 0) {
        throw const FormatException('Plugin progress maxValue must be positive.');
      }
      maxValue = rawMax.toDouble();
    }
    switch (type) {
      case 'text':
      case 'badge':
        if ((text == null || text.trim().isEmpty) && settingId == null) {
          throw FormatException('$type components require text or settingId.');
        }
        break;
      case 'metric':
        if (label == null || label.isEmpty || (value == null && settingId == null)) {
          throw const FormatException('Metric components require label and value or settingId.');
        }
        break;
      case 'progress':
        final progressValue = value == null ? null : double.tryParse(value);
        if (label == null ||
            (value == null && settingId == null) ||
            (value != null &&
                (progressValue == null ||
                    !progressValue.isFinite ||
                    progressValue < 0 ||
                    maxValue == null ||
                    progressValue > maxValue)) ||
            maxValue == null) {
          throw const FormatException('Progress components require a valid value or settingId and maxValue.');
        }
        break;
      case 'list':
        if (items.isEmpty) {
          throw const FormatException('List components require at least one item.');
        }
        break;
      case 'button':
        if (label == null || label.isEmpty || actionId == null || actionId.isEmpty) {
          throw const FormatException('Button components require label and actionId.');
        }
        break;
      case 'divider':
        break;
    }
    return MichaelPluginHomeComponent(
      type: type,
      text: text,
      label: label,
      value: value,
      actionId: actionId,
      settingId: settingId,
      maxValue: maxValue,
      items: List.unmodifiable(items),
    );
  }
}

class MichaelPluginHomeContribution {
  const MichaelPluginHomeContribution({
    required this.id,
    required this.kind,
    required this.title,
    required this.source,
    required this.description,
    required this.icon,
    required this.actionLabel,
    this.components = const <MichaelPluginHomeComponent>[],
  });

  final String id;
  final String kind;
  final String title;
  final String source;
  final String? description;
  final String icon;
  final String actionLabel;
  final List<MichaelPluginHomeComponent> components;

  factory MichaelPluginHomeContribution.fromJson(Map<String, dynamic> json) {
    const supportedKinds = <String>{'summary', 'action', 'status', 'tool'};
    const supportedIcons = <String>{
      'extension', 'sports_soccer', 'fitness_center', 'insights',
      'camera_alt', 'settings', 'robot', 'school',
    };
    final kind = _requiredString(json, 'kind');
    final icon = _optionalString(json, 'icon') ?? 'extension';
    final description = _optionalString(json, 'description');
    final actionLabel = _optionalString(json, 'actionLabel') ?? 'اجرا در مایکل';
    if (!supportedKinds.contains(kind)) {
      throw const FormatException('Unsupported home contribution kind.');
    }
    if (!supportedIcons.contains(icon)) {
      throw const FormatException('Unsupported home contribution icon.');
    }
    if ((description?.length ?? 0) > 240 || actionLabel.length > 40) {
      throw const FormatException('Home contribution display text is too long.');
    }
    final rawComponents = json['components'];
    if (rawComponents != null &&
        (rawComponents is! List<dynamic> || rawComponents.length > 24)) {
      throw const FormatException('A plugin home card supports at most 24 components.');
    }
    final components = (rawComponents as List<dynamic>? ?? const <dynamic>[])
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException('Invalid plugin home component.');
          }
          return MichaelPluginHomeComponent.fromJson(item);
        })
        .toList(growable: false);
    final actionComponents = components
        .where((item) => item.type == 'button')
        .toList(growable: false);
    final actionIds = actionComponents.map((item) => item.actionId).toSet();
    if (actionIds.length != actionComponents.length) {
      throw const FormatException('Plugin home action IDs must be unique within a card.');
    }
    return MichaelPluginHomeContribution(
      id: _requiredString(json, 'id'),
      kind: kind,
      title: _requiredString(json, 'title'),
      source: _requiredString(json, 'source'),
      description: description,
      icon: icon,
      actionLabel: actionLabel,
      components: List.unmodifiable(components),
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
    final declaredDefault = json['defaultValue'];
    if (declaredDefault != null) {
      final valid = switch (kind) {
        'toggle' => declaredDefault is bool,
        'text' => declaredDefault is String && declaredDefault.length <= 500,
        'number' => declaredDefault is num && declaredDefault.isFinite,
        'select' => declaredDefault is String && options.contains(declaredDefault),
        _ => false,
      };
      if (!valid) throw const FormatException('Plugin setting defaultValue does not match its kind.');
    }
    final defaultValue = declaredDefault ?? switch (kind) {
      'toggle' => false,
      'select' => options.first,
      _ => null,
    };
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
    if (commands.isNotEmpty && !permissions.contains('voice.registerCommand')) {
      throw const FormatException('Command contributions require voice.registerCommand permission.');
    }
    if (homeContributions.isNotEmpty && !permissions.contains('home.registerWidget')) {
      throw const FormatException('Home contributions require home.registerWidget permission.');
    }
    if (settingsContributions.isNotEmpty && !permissions.contains('settings.registerField')) {
      throw const FormatException('Settings contributions require settings.registerField permission.');
    }
    final declaredSettingIds = settingsContributions.map((item) => item.id).toSet();
    for (final card in homeContributions) {
      for (final component in card.components) {
        if (component.settingId != null &&
            !declaredSettingIds.contains(component.settingId)) {
          throw FormatException(
            'Home component references an undeclared setting: ${component.settingId}',
          );
        }
      }
    }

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
).hasMatch(settingId)) {
      throw const FormatException('Invalid plugin setting binding identifier.');
    }
    final label = optionalText('label', max: 120);
    final text = optionalText('text');
    final value = optionalText('value', max: 120);
    final rawMax = json['maxValue'];
    double? maxValue;
    if (rawMax != null) {
      if (rawMax is! num || !rawMax.isFinite || rawMax <= 0) {
        throw const FormatException('Plugin progress maxValue must be positive.');
      }
      maxValue = rawMax.toDouble();
    }
    switch (type) {
      case 'text':
      case 'badge':
        if (text == null || text.trim().isEmpty) {
          throw FormatException('$type components require text.');
        }
        break;
      case 'metric':
        if (label == null || label.isEmpty || value == null) {
          throw const FormatException('Metric components require label and value.');
        }
        break;
      case 'progress':
        final progressValue = value == null ? null : double.tryParse(value);
        if (label == null ||
            progressValue == null ||
            !progressValue.isFinite ||
            progressValue < 0 ||
            maxValue == null ||
            progressValue > maxValue) {
          throw const FormatException('Progress components require a valid value between zero and maxValue.');
        }
        break;
      case 'list':
        if (items.isEmpty) {
          throw const FormatException('List components require at least one item.');
        }
        break;
      case 'button':
        if (label == null || label.isEmpty || actionId == null || actionId.isEmpty) {
          throw const FormatException('Button components require label and actionId.');
        }
        break;
      case 'divider':
        break;
    }
    return MichaelPluginHomeComponent(
      type: type,
      text: text,
      label: label,
      value: value,
      actionId: actionId,
      maxValue: maxValue,
      items: List.unmodifiable(items),
    );
  }
}

class MichaelPluginHomeContribution {
  const MichaelPluginHomeContribution({
    required this.id,
    required this.kind,
    required this.title,
    required this.source,
    required this.description,
    required this.icon,
    required this.actionLabel,
    this.components = const <MichaelPluginHomeComponent>[],
  });

  final String id;
  final String kind;
  final String title;
  final String source;
  final String? description;
  final String icon;
  final String actionLabel;
  final List<MichaelPluginHomeComponent> components;

  factory MichaelPluginHomeContribution.fromJson(Map<String, dynamic> json) {
    const supportedKinds = <String>{'summary', 'action', 'status', 'tool'};
    const supportedIcons = <String>{
      'extension', 'sports_soccer', 'fitness_center', 'insights',
      'camera_alt', 'settings', 'robot', 'school',
    };
    final kind = _requiredString(json, 'kind');
    final icon = _optionalString(json, 'icon') ?? 'extension';
    final description = _optionalString(json, 'description');
    final actionLabel = _optionalString(json, 'actionLabel') ?? 'اجرا در مایکل';
    if (!supportedKinds.contains(kind)) {
      throw const FormatException('Unsupported home contribution kind.');
    }
    if (!supportedIcons.contains(icon)) {
      throw const FormatException('Unsupported home contribution icon.');
    }
    if ((description?.length ?? 0) > 240 || actionLabel.length > 40) {
      throw const FormatException('Home contribution display text is too long.');
    }
    final rawComponents = json['components'];
    if (rawComponents != null &&
        (rawComponents is! List<dynamic> || rawComponents.length > 24)) {
      throw const FormatException('A plugin home card supports at most 24 components.');
    }
    final components = (rawComponents as List<dynamic>? ?? const <dynamic>[])
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException('Invalid plugin home component.');
          }
          return MichaelPluginHomeComponent.fromJson(item);
        })
        .toList(growable: false);
    final actionComponents = components
        .where((item) => item.type == 'button')
        .toList(growable: false);
    final actionIds = actionComponents.map((item) => item.actionId).toSet();
    if (actionIds.length != actionComponents.length) {
      throw const FormatException('Plugin home action IDs must be unique within a card.');
    }
    return MichaelPluginHomeContribution(
      id: _requiredString(json, 'id'),
      kind: kind,
      title: _requiredString(json, 'title'),
      source: _requiredString(json, 'source'),
      description: description,
      icon: icon,
      actionLabel: actionLabel,
      components: List.unmodifiable(components),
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
    if (commands.isNotEmpty && !permissions.contains('voice.registerCommand')) {
      throw const FormatException('Command contributions require voice.registerCommand permission.');
    }
    if (homeContributions.isNotEmpty && !permissions.contains('home.registerWidget')) {
      throw const FormatException('Home contributions require home.registerWidget permission.');
    }
    if (settingsContributions.isNotEmpty && !permissions.contains('settings.registerField')) {
      throw const FormatException('Settings contributions require settings.registerField permission.');
    }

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
