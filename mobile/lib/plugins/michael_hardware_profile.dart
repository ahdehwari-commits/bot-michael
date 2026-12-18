import 'dart:convert';

/// Declarative device profile. It describes hardware; it never contains
/// executable driver code and cannot grant permissions by itself.
class MichaelHardwareProfile {
  const MichaelHardwareProfile({
    required this.id,
    required this.displayName,
    required this.vendor,
    required this.model,
    required this.revision,
    required this.transport,
    required this.driverId,
    required this.protocolId,
    required this.protocolVersion,
    required this.capabilities,
    required this.actuators,
    this.minimumHostApi = 1,
  });

  final String id;
  final String displayName;
  final String vendor;
  final String model;
  final String revision;
  final String transport;
  final String driverId;
  final String protocolId;
  final int protocolVersion;
  final int minimumHostApi;
  final List<String> capabilities;
  final List<MichaelActuatorProfile> actuators;

  factory MichaelHardwareProfile.decode(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Hardware profile باید یک شیء JSON باشد.');
    }
    return MichaelHardwareProfile.fromJson(decoded);
  }

  factory MichaelHardwareProfile.fromJson(Map<String, dynamic> json) {
    String readRequired(String key, {int max = 96}) {
      final value = json[key];
      if (value is! String ||
          value.trim().isEmpty ||
          value.length > max ||
          value.trim() != value) {
        throw FormatException('فیلد $key در Hardware Profile معتبر نیست.');
      }
      return value;
    }

    int readPositiveInt(String key, int fallback) {
      final value = json[key] ?? fallback;
      if (value is! int || value < 1 || value > 100000) {
        throw FormatException('فیلد $key باید عدد صحیح مثبت باشد.');
      }
      return value;
    }

    List<String> readStringList(String key, {int maxItems = 32}) {
      final value = json[key];
      if (value is! List ||
          value.isEmpty ||
          value.length > maxItems ||
          value.any((item) =>
              item is! String ||
              item.trim().isEmpty ||
              item.length > 96 ||
              item.trim() != item)) {
        throw FormatException('فهرست $key در Hardware Profile معتبر نیست.');
      }
      final result = value.cast<String>();
      if (result.toSet().length != result.length) {
        throw FormatException('مقادیر $key نباید تکراری باشند.');
      }
      return List.unmodifiable(result);
    }

    final rawActuators = json['actuators'];
    if (rawActuators is! List || rawActuators.length > 24) {
      throw const FormatException('فهرست عملگرها معتبر نیست.');
    }
    final parsedActuators = rawActuators.map((item) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('ساختار عملگر معتبر نیست.');
      }
      return MichaelActuatorProfile.fromJson(item);
    }).toList(growable: false);
    final actuatorIds = parsedActuators.map((item) => item.id).toSet();
    if (actuatorIds.length != parsedActuators.length) {
      throw const FormatException('شناسه عملگرها باید یکتا باشد.');
    }

    final transport = readRequired('transport');
    const transports = {'ble', 'usb_serial', 'local_wifi', 'host'};
    if (!transports.contains(transport)) {
      throw FormatException('Transport ناشناخته است: $transport');
    }

    final capabilities = readStringList('capabilities');
    final id = readRequired('id');
    if (!RegExp(r'^[a-zA-Z0-9._-]{3,128}$').hasMatch(id) ||
        capabilities.any(
          (item) => !RegExp(r'^[a-zA-Z0-9._-]{1,96}$').hasMatch(item),
        )) {
      throw const FormatException('شناسه پروفایل یا capability نامعتبر است.');
    }
    final driverId = readRequired('driverId');
    if (!RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(driverId)) {
      throw const FormatException('شناسه driver نامعتبر است.');
    }

    return MichaelHardwareProfile(
      id: id,
      displayName: readRequired('displayName', max: 120),
      vendor: readRequired('vendor'),
      model: readRequired('model'),
      revision: readRequired('revision'),
      transport: transport,
      driverId: driverId,
      protocolId: readRequired('protocolId'),
      protocolVersion: readPositiveInt('protocolVersion', 1),
      minimumHostApi: readPositiveInt('minimumHostApi', 1),
      capabilities: capabilities,
      actuators: List.unmodifiable(parsedActuators),
    );
  }
}

class MichaelActuatorProfile {
  const MichaelActuatorProfile({
    required this.id,
    required this.kind,
    required this.unit,
    required this.minimum,
    required this.maximum,
    required this.command,
  });

  final String id;
  final String kind;
  final String unit;
  final num minimum;
  final num maximum;
  final String command;

  factory MichaelActuatorProfile.fromJson(Map<String, dynamic> json) {
    String read(String key, {int max = 80}) {
      final value = json[key];
      if (value is! String ||
          value.trim().isEmpty ||
          value.length > max ||
          value.trim() != value) {
        throw FormatException('مشخصه عملگر $key معتبر نیست.');
      }
      return value;
    }

    final minimum = json['minimum'];
    final maximum = json['maximum'];
    if (minimum is! num ||
        maximum is! num ||
        !minimum.isFinite ||
        !maximum.isFinite ||
        minimum >= maximum ||
        minimum < -1000000 ||
        maximum > 1000000) {
      throw const FormatException('محدوده عملگر معتبر نیست.');
    }
    const kinds = {
      'dc_motor',
      'servo',
      'stepper',
      'linear_actuator',
      'gripper',
    };
    final kind = read('kind');
    if (!kinds.contains(kind)) {
      throw FormatException('نوع عملگر پشتیبانی نمی‌شود: $kind');
    }
    final id = read('id');
    if (!RegExp(r'^[a-zA-Z0-9._-]{1,96}$').hasMatch(id)) {
      throw const FormatException('شناسه عملگر نامعتبر است.');
    }
    return MichaelActuatorProfile(
      id: id,
      kind: kind,
      unit: read('unit', max: 24),
      minimum: minimum,
      maximum: maximum,
      command: read('command'),
    );
  }
}

/// Resolves declarative profiles only against trusted, host-registered
/// drivers. A profile cannot inject code or dynamically load a native library.
class MichaelHardwareDriverRegistry {
  MichaelHardwareDriverRegistry({this.hostApiVersion = 1});

  final int hostApiVersion;
  final Map<String, int> _drivers = <String, int>{};

  void registerDriver(String driverId, {required int protocolVersion}) {
    if (!RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(driverId) ||
        protocolVersion < 1) {
      throw ArgumentError('Driver registration is invalid.');
    }
    _drivers[driverId] = protocolVersion;
  }

  bool canResolve(MichaelHardwareProfile profile) {
    final driverVersion = _drivers[profile.driverId];
    return profile.minimumHostApi <= hostApiVersion &&
        driverVersion != null &&
        driverVersion == profile.protocolVersion;
  }

  String? missingReason(MichaelHardwareProfile profile) {
    if (profile.minimumHostApi > hostApiVersion) {
      return 'نسخه میزبان برای این پروفایل قدیمی است.';
    }
    final version = _drivers[profile.driverId];
    if (version == null) {
      return 'درایور ${profile.driverId} در میزبان ثبت نشده است.';
    }
    if (version != profile.protocolVersion) {
      return 'نسخه پروتکل درایور با پروفایل سازگار نیست.';
    }
    return null;
  }
}
