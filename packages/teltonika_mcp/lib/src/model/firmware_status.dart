import 'parsing.dart';

/// Firmware / FOTA status.
///
/// Sourced from the confirmed `GET /firmware/device/status` (installed) and
/// `GET /firmware/device/updates/status` (available). Field names are parsed
/// tolerantly across firmwares.
class FirmwareStatus {
  /// Creates a [FirmwareStatus].
  FirmwareStatus({this.installed, this.available, this.updateAvailable});

  /// Parses a firmware-status object.
  ///
  /// If an explicit update flag is absent, it is inferred from a difference
  /// between the installed and available versions.
  factory FirmwareStatus.fromJson(Map<String, dynamic> json) {
    final installed = pickString(json, ['version', 'installed', 'current']);
    final available = pickString(json, ['available', 'latest', 'new_version']);
    final explicit = pickBool(json, ['update_available', 'upgrade_available']);
    final updateAvailable =
        explicit ??
        (available != null && available.isNotEmpty && available != installed);
    return FirmwareStatus(
      installed: installed,
      available: available,
      updateAvailable: updateAvailable,
    );
  }

  /// Installed firmware version.
  final String? installed;

  /// Available firmware version, if any.
  final String? available;

  /// Whether an update is available.
  final bool? updateAvailable;

  /// A normalized map for tool output.
  Map<String, dynamic> toJson() => {
    'installed': installed,
    'available': available,
    'update_available': updateAvailable,
  };
}
