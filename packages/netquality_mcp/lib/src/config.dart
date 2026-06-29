/// Connectivity-quality probe configuration for `netquality_mcp`.
///
/// Every value has a sensible public default, so the server runs with **no**
/// configuration. [NetQualityConfig.parse] reads optional command-line flags
/// (with `NETQUALITY_*` environment-variable fallbacks) and, unlike
/// `mcp_core`'s `ServerConfig`, **never throws** on missing input — absent
/// values fall back to the defaults below.
class NetQualityConfig {
  /// Creates a config; each field defaults to its documented public value.
  const NetQualityConfig({
    this.downloadUrl = defaultDownloadUrl,
    this.uploadUrl = defaultUploadUrl,
    this.dohResolvers = defaultDohResolvers,
    this.latencyTargets = defaultLatencyTargets,
    this.dnsTestDomains = defaultDnsTestDomains,
    this.insecureTls = false,
  });

  /// Default Cloudflare download endpoint (payload size via `?bytes=N`).
  static const String defaultDownloadUrl =
      'https://speed.cloudflare.com/__down';

  /// Default Cloudflare upload endpoint (POST body of N bytes).
  static const String defaultUploadUrl = 'https://speed.cloudflare.com/__up';

  /// Default DoH JSON resolvers (Cloudflare, then Google).
  static const List<String> defaultDohResolvers = <String>[
    'https://cloudflare-dns.com/dns-query',
    'https://dns.google/resolve',
  ];

  /// Default latency targets as `host:port`, probed via TCP connect.
  static const List<String> defaultLatencyTargets = <String>[
    '1.1.1.1:443',
    '8.8.8.8:443',
  ];

  /// Default domains resolved by the DNS probe.
  static const List<String> defaultDnsTestDomains = <String>[
    'example.com',
    'cloudflare.com',
    'google.com',
  ];

  /// Throughput download endpoint; `?bytes=N` selects the payload size.
  final String downloadUrl;

  /// Throughput upload endpoint; the request body carries N bytes.
  final String uploadUrl;

  /// DoH JSON resolver URLs queried by the DNS probe.
  final List<String> dohResolvers;

  /// Latency targets as `host:port`, probed via TCP connect.
  final List<String> latencyTargets;

  /// Domains resolved by the DNS probe.
  final List<String> dnsTestDomains;

  /// Whether to accept self-signed TLS certificates (for self-hosted
  /// endpoints).
  final bool insecureTls;

  /// Parses [args] with `NETQUALITY_*` environment fallbacks.
  ///
  /// Supports `--flag value` and `--flag=value`. Scalar flags: `--download-url`,
  /// `--upload-url`. Repeatable list flags (each occurrence appends, and any
  /// occurrence replaces the default for that list): `--doh`,
  /// `--latency-target`, `--dns-domain`. Boolean: `--insecure-tls`.
  /// Environment fallbacks use [envPrefix] (default `NETQUALITY`); list values
  /// are comma-separated (e.g. `NETQUALITY_DOH=https://a,https://b`).
  ///
  /// Never throws: any value left unset falls back to its public default.
  factory NetQualityConfig.parse(
    List<String> args, {
    Map<String, String>? env,
    String envPrefix = 'NETQUALITY',
  }) {
    final environment = env ?? const <String, String>{};
    final scalars = <String, String>{};
    final lists = <String, List<String>>{
      'doh': <String>[],
      'latency-target': <String>[],
      'dns-domain': <String>[],
    };
    var insecureFlag = false;

    void apply(String key, String value) {
      final list = lists[key];
      if (list != null) {
        list.add(value);
      } else {
        scalars[key] = value;
      }
    }

    String? pendingKey;
    for (final arg in args) {
      if (pendingKey != null) {
        apply(pendingKey, arg);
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
          apply(key, value);
        }
      } else if (body == 'insecure-tls') {
        insecureFlag = true;
      } else {
        pendingKey = body;
      }
    }

    String scalar(String flag, String envSuffix, String fallback) =>
        scalars[flag] ?? environment['${envPrefix}_$envSuffix'] ?? fallback;

    List<String> listValue(
      String flag,
      String envSuffix,
      List<String> fallback,
    ) {
      final fromArgs = lists[flag]!;
      if (fromArgs.isNotEmpty) {
        return List<String>.unmodifiable(fromArgs);
      }
      final envValue = environment['${envPrefix}_$envSuffix'];
      if (envValue != null && envValue.trim().isNotEmpty) {
        final parsed = envValue
            .split(',')
            .map((token) => token.trim())
            .where((token) => token.isNotEmpty)
            .toList(growable: false);
        if (parsed.isNotEmpty) return parsed;
      }
      return fallback;
    }

    return NetQualityConfig(
      downloadUrl: scalar('download-url', 'DOWNLOAD_URL', defaultDownloadUrl),
      uploadUrl: scalar('upload-url', 'UPLOAD_URL', defaultUploadUrl),
      dohResolvers: listValue('doh', 'DOH', defaultDohResolvers),
      latencyTargets:
          listValue('latency-target', 'LATENCY_TARGETS', defaultLatencyTargets),
      dnsTestDomains:
          listValue('dns-domain', 'DNS_DOMAINS', defaultDnsTestDomains),
      insecureTls:
          insecureFlag || _truthy(environment['${envPrefix}_INSECURE_TLS']),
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
  String toString() => 'NetQualityConfig(downloadUrl: $downloadUrl, '
      'uploadUrl: $uploadUrl, dohResolvers: $dohResolvers, '
      'latencyTargets: $latencyTargets, dnsTestDomains: $dnsTestDomains, '
      'insecureTls: $insecureTls)';
}
