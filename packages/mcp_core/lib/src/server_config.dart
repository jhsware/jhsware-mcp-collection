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
  /// `--backup-secret`. Environment fallbacks use [envPrefix] (default
  /// `TELTONIKA`), e.g. `TELTONIKA_HOST`, `TELTONIKA_USERNAME`,
  /// `TELTONIKA_PASSWORD`, `TELTONIKA_INSECURE_TLS`, `TELTONIKA_API_VERSION`,
  /// `TELTONIKA_BACKUP_SECRET`.
  ///
  /// `--backup-secret` (and `${envPrefix}_BACKUP_SECRET`) is optional and is
  /// not part of the required-configuration check.
  ///
  /// Throws a [FormatException] if host, username, or password is missing.
  factory ServerConfig.parse(
    List<String> args, {
    Map<String, String>? env,
    String envPrefix = 'TELTONIKA',
  }) {
    final environment = env ?? const <String, String>{};
    final parsed = <String, String>{};
    var insecureFlag = false;

    String? pendingKey;
    for (final arg in args) {
      if (pendingKey != null) {
        parsed[pendingKey] = arg;
        pendingKey = null;
        continue;
      }
      if (!arg.startsWith('--')) continue;
      final body = arg.substring(2);
      final eq = body.indexOf('=');
      if (eq >= 0) {
        final key = body.substring(0, eq);
        final value = body.substring(eq + 1);
        if (key == 'insecure-tls') {
          insecureFlag = value.toLowerCase() != 'false';
        } else {
          parsed[key] = value;
        }
      } else if (body == 'insecure-tls') {
        insecureFlag = true;
      } else {
        pendingKey = body;
      }
    }

    String? pick(String flag, String envSuffix) =>
        parsed[flag] ?? environment['${envPrefix}_$envSuffix'];

    final host = pick('host', 'HOST');
    final username = pick('username', 'USERNAME');
    final password = pick('password', 'PASSWORD');
    final apiVersion = pick('api-version', 'API_VERSION');
    final backupSecret = pick('backup-secret', 'BACKUP_SECRET');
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
      'apiVersion: $apiVersion, backupSecret: ${redact(backupSecret)})';
}
