import 'parsing.dart';

/// System device status.
///
/// Source endpoint `GET /system/device/status` is *confirmed* in the design
/// (§5.5); the exact memory/CPU field shapes are still TODO(verify).
class DeviceStatus {
  /// Creates a [DeviceStatus].
  DeviceStatus({
    this.model,
    this.firmware,
    this.serial,
    this.uptimeSeconds,
    this.memoryUsage,
    this.cpuUsage,
  });

  /// Parses a device-status object (pre-flattened by `flattenDeviceStatus`
  /// when the firmware groups fields into sub-objects).
  factory DeviceStatus.fromJson(Map<String, dynamic> json) {
    return DeviceStatus(
      model: pickString(json, ['model', 'board_name', 'device', 'name']),
      firmware: pickString(json, [
        'firmware',
        'fw_version',
        'firmware_version',
        'version',
        'fw',
      ]),
      serial: pickString(json, ['serial', 'serial_number', 'sn']),
      uptimeSeconds: pickInt(json, ['uptime', 'uptime_seconds']),
      // TODO(verify): units (percent vs fraction vs bytes).
      memoryUsage: _memoryUsage(json),
      cpuUsage: _cpuUsage(json),
    );
  }

  /// Memory usage from a direct key, or derived (used percent, rounded) from
  /// a nested `memory: {total, free|available}` object.
  static num? _memoryUsage(Map<String, dynamic> json) {
    final direct = pickNum(json, [
      'mem_usage',
      'memory_usage',
      'ram_usage',
      'mem',
    ]);
    if (direct != null) return direct;
    final memory = json['memory'];
    if (memory is Map<String, dynamic>) {
      final total = pickNum(memory, ['total', 'mem_total']);
      final free = pickNum(memory, ['free', 'available', 'mem_free']);
      if (total != null && total > 0 && free != null) {
        return ((total - free) / total * 100).round();
      }
      return pickNum(memory, ['usage', 'used_percent', 'percent']);
    }
    return pickNum(json, ['memory']);
  }

  /// CPU usage from a direct key, or the 1-minute load average when the
  /// payload carries a loadavg-style list.
  static num? _cpuUsage(Map<String, dynamic> json) {
    final direct = pickNum(json, ['cpu_usage', 'cpu', 'cpu_percent']);
    if (direct != null) return direct;
    final load = json['load'] ?? json['loadavg'] ?? json['load_average'];
    if (load is List && load.isNotEmpty) {
      final first = load.first;
      if (first is num) return first;
      if (first is String) return num.tryParse(first.trim());
    }
    if (load is num) return load;
    if (load is String) return num.tryParse(load.trim());
    return null;
  }

  /// Device model.
  final String? model;

  /// Installed firmware version.
  final String? firmware;

  /// Device serial number.
  final String? serial;

  /// Uptime in seconds.
  final int? uptimeSeconds;

  /// Memory usage (units TODO(verify)).
  final num? memoryUsage;

  /// CPU usage (units TODO(verify)).
  final num? cpuUsage;

  /// A normalized map for tool output.
  Map<String, dynamic> toJson() => {
    'model': model,
    'firmware': firmware,
    'serial': serial,
    'uptime_seconds': uptimeSeconds,
    'memory_usage': memoryUsage,
    'cpu_usage': cpuUsage,
  };
}
