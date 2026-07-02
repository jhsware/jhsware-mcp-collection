import 'flag_args.dart';
import 'logging.dart';

/// Connection settings for an MCP server that talks to an HTTP device or API.
///
/// Build one from command-line arguments (with environment-variable fallbacks)
/// via [ServerConfig.parse].
class ServerConfig {
  /// Creates a [ServerConfig].
  ServerConfig({
    required this.host,
    required this.username,
    required this.password,
    this.insecureTls = false,
    this.apiVersion,
    this.scheme = 'https',
    this.backupSecret,
    this.backupRoot,
  });

  /// The device host (may include a scheme; otherwise [scheme] is prepended).
  final String host;

  /// The login username.
  final String username;

  /// The login password.
  final String password;

  /// Whether to accept self-signed TLS certificates.
  final bool insecureTls;

  /// An optional API version selector.
  final String? apiVersion;

  /// The URL scheme used when [host] does not already include one.
  final String scheme;

  /// An optional passphrase used to encrypt/decrypt sensitive values in state
  /// backups (e.g. the `save-state`/`restore-state` operations).
  ///
  /// Optional: servers that do not perform encrypted backups simply ignore it.
  /// It is redacted in [toString] and must never be logged.
  final String? backupSecret;

  /// An optional filesystem root that backup paths must resolve inside.
  ///
  /// Optional: when set, `save-state`/`restore-state` reject any path that does
  /// not resolve within this directory. When null, backup paths are unrestricted
  /// (aside from the `..`-segment check). It is not a secret, so it is shown in
  /// full in [toString].
  final String? backupRoot;

  /// The base URL derived from [scheme] and [host], without a trailing slash.
  String get baseUrl {
    final withScheme = host.contains('://') ? host : '$scheme://$host';
    return withScheme.endsWith('/')
        ? withScheme.substring(0, withScheme.length - 1)
        : withScheme;
  }

  /// Parses [args] (CLI) with environment-variable fallbacks.
  ///
  /// Supports both `--flag value` and `--flag=value`. Recognised flags:
  /// `--host`, `--username`, `--password`, `--insecure-tls`, `--api-version`,
  /// `--backup-secret`, `--backup-root`. Environment fallbacks use [envPrefix]
  /// (default `TELTONIKA`), e.g. `TELTONIKA_HOST`, `TELTONIKA_USERNAME`,
  /// `TELTONIKA_PASSWORD`, `TELTONIKA_INSECURE_TLS`, `TELTONIKA_API_VERSION`,
  /// `TELTONIKA_BACKUP_SECRET`, `TELTONIKA_BACKUP_ROOT`.
  ///
  /// `--backup-secret` and `--backup-root` (and their `${envPrefix}_*` forms)
  /// are optional and are not part of the required-configuration check.
  ///
  /// A `--flag` immediately followed by another `--flag` is treated as having no
  /// value (see [parseFlagArgs]), so `--host --username admin` leaves host
  /// unset. Secrets passed as CLI flags (e.g. `--password`) are visible in
  /// process listings; prefer the environment fallbacks (`${envPrefix}_PASSWORD`
  /// etc.).
  ///
  /// Throws a [FormatException] if host, username, or password is missing.
  factory ServerConfig.parse(
    List<String> args, {
    Map<String, String>? env,
    String envPrefix = 'TELTONIKA',
  }) {
    final environment = env ?? const <String, String>{};
    final scan = parseFlagArgs(args, booleanFlags: const <String>{'insecure-tls'});
    final parsed = scan.scalars;
    final insecureFlag = scan.booleans.contains('insecure-tls');

    String? pick(String flag, String envSuffix) =>
        parsed[flag] ?? environment['${envPrefix}_$envSuffix'];

    final host = pick('host', 'HOST');
    final username = pick('username', 'USERNAME');
    final password = pick('password', 'PASSWORD');
    final apiVersion = pick('api-version', 'API_VERSION');
    final backupSecret = pick('backup-secret', 'BACKUP_SECRET');
    final backupRoot = pick('backup-root', 'BACKUP_ROOT');
    final insecureTls =
        insecureFlag || _truthy(environment['${envPrefix}_INSECURE_TLS']);

    final missing = <String>[
      if (host == null || host.isEmpty) '--host (or ${envPrefix}_HOST)',
      if (username == null || username.isEmpty)
        '--username (or ${envPrefix}_USERNAME)',
      if (password == null || password.isEmpty)
        '--password (or ${envPrefix}_PASSWORD)',
    ];
    if (missing.isNotEmpty) {
      throw FormatException(
        'Missing required configuration: ${missing.join(", ")}.',
      );
    }

    return ServerConfig(
      host: host!,
      username: username!,
      password: password!,
      insecureTls: insecureTls,
      apiVersion: apiVersion,
      backupSecret: backupSecret,
      backupRoot: backupRoot,
    );
  }

  static bool _truthy(String? value) {
    if (value == null) return false;
    final normalized = value.toLowerCase();
    return normalized == '1' ||
        normalized == 'true' ||
        normalized == 'yes' ||
        normalized == 'on';
  }

  @override
  String toString() =>
      'ServerConfig(host: $host, username: $username, '
      'password: ${redact(password)}, insecureTls: $insecureTls, '
      'apiVersion: $apiVersion, backupSecret: ${redact(backupSecret)}, '
      'backupRoot: $backupRoot)';
}
