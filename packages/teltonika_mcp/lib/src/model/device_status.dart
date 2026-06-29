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

  /// Parses a device-status object.
  factory DeviceStatus.fromJson(Map<String, dynamic> json) {
    return DeviceStatus(
      model: pickString(json, ['model', 'board_name', 'device', 'name']),
      firmware: pickString(json, ['firmware', 'fw_version', 'version']),
      serial: pickString(json, ['serial', 'serial_number', 'sn']),
      uptimeSeconds: pickInt(json, ['uptime']),
      // TODO(verify): units (percent vs fraction vs bytes).
      memoryUsage: pickNum(json, ['mem_usage', 'memory', 'ram_usage']),
      cpuUsage: pickNum(json, ['cpu_usage', 'cpu', 'load']),
    );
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
