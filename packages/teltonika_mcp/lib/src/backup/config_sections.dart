/// Catalogue of RutOS UCI configuration sections backed up by `save-state` and
/// restored by `restore-state`.
///
/// RutOS is UCI-backed; most packages expose their configuration under a
/// `<package>/config` REST resource (design §3). **(verify)**: none of these
/// endpoints are yet confirmed against a live TCR100 — they are the documented
/// best-guess paths, read and written tolerantly.
///
/// To add a section, append a [ConfigSection] with a unique [name] (also the
/// backup file stem) and [endpoint], and choose a [restoreRank] that places it
/// safely in the apply order (foundational/least-disruptive first; anything
/// that can drop management connectivity last).
library;

/// One backed-up configuration section.
class ConfigSection {
  /// Creates a [ConfigSection].
  const ConfigSection({
    required this.name,
    required this.endpoint,
    required this.restoreRank,
    required this.description,
  });

  /// Logical name; also the backup file stem (`<name>.yaml`).
  final String name;

  /// REST resource path relative to `/api/<version>`, e.g. `network/config`.
  ///
  /// **(verify)** against a live TCR100.
  final String endpoint;

  /// Relative apply order on restore (ascending — lower is applied earlier).
  ///
  /// Foundational, least-disruptive packages (system, ntp) go first;
  /// connectivity- and management-affecting packages (firewall, wireless,
  /// network, mobile) go later so the device stays reachable as long as
  /// possible during a restore.
  final int restoreRank;

  /// A short human description of what the section covers.
  final String description;
}

/// The default catalogue of sections to back up / restore, in catalogue order.
///
/// All [ConfigSection.endpoint]s are **(verify)**. [ConfigSection.restoreRank]
/// defines the safe apply order used by `restore-state`
/// (see [configSectionsByRestoreOrder]).
const List<ConfigSection> configSections = [
  ConfigSection(
    name: 'system',
    endpoint: 'system/config',
    restoreRank: 10,
    description: 'System identity, hostname, timezone and logging.',
  ),
  ConfigSection(
    name: 'ntpclient',
    endpoint: 'ntpclient/config',
    restoreRank: 20,
    description: 'NTP time-synchronisation client.',
  ),
  ConfigSection(
    name: 'dhcp',
    endpoint: 'dhcp/config',
    restoreRank: 30,
    description: 'DHCP server and DNS (dnsmasq) settings.',
  ),
  ConfigSection(
    name: 'dropbear',
    endpoint: 'dropbear/config',
    restoreRank: 40,
    description: 'SSH (Dropbear) access settings and authorized keys.',
  ),
  ConfigSection(
    name: 'openvpn',
    endpoint: 'openvpn/config',
    restoreRank: 50,
    description: 'OpenVPN client/server instances (incl. keys).',
  ),
  ConfigSection(
    name: 'ping_reboot',
    endpoint: 'ping_reboot/config',
    restoreRank: 60,
    description: 'Ping-reboot / connection watchdog rules.',
  ),
  ConfigSection(
    name: 'firewall',
    endpoint: 'firewall/config',
    restoreRank: 70,
    description: 'Firewall zones, rules, port forwards and NAT.',
  ),
  ConfigSection(
    name: 'wireless',
    endpoint: 'wireless/config',
    restoreRank: 80,
    description: 'Wi-Fi radios and interfaces (incl. WPA pre-shared keys).',
  ),
  ConfigSection(
    name: 'network',
    endpoint: 'network/config',
    restoreRank: 90,
    description: 'Interfaces, bridges, routes and protocols.',
  ),
  ConfigSection(
    name: 'mobile',
    endpoint: 'mobile/config',
    restoreRank: 100,
    description: 'Mobile / APN connection settings.',
  ),
  ConfigSection(
    name: 'simcard',
    endpoint: 'simcard/config',
    restoreRank: 110,
    description: 'Per-SIM card configuration (incl. PIN).',
  ),
];

/// [configSections] sorted ascending by [ConfigSection.restoreRank]: the order
/// in which sections should be applied during a restore.
List<ConfigSection> get configSectionsByRestoreOrder {
  final sorted = [...configSections]
    ..sort((a, b) => a.restoreRank.compareTo(b.restoreRank));
  return sorted;
}

/// Looks up a catalogue section by [name], or returns null if not present.
ConfigSection? configSectionByName(String name) {
  for (final section in configSections) {
    if (section.name == name) return section;
  }
  return null;
}
