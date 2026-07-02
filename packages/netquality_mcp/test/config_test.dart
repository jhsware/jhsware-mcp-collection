import 'package:netquality_mcp/netquality_mcp.dart';
import 'package:test/test.dart';

void main() {
  group('NetQualityConfig.parse', () {
    test('applies public defaults when no args or env are given', () {
      final c = NetQualityConfig.parse(const []);
      expect(c.downloadUrl, 'https://speed.cloudflare.com/__down');
      expect(c.uploadUrl, 'https://speed.cloudflare.com/__up');
      expect(c.dohResolvers, <String>[
        'https://cloudflare-dns.com/dns-query',
        'https://dns.google/resolve',
      ]);
      expect(c.latencyTargets, <String>['1.1.1.1:443', '8.8.8.8:443']);
      expect(
        c.dnsTestDomains,
        <String>['example.com', 'cloudflare.com', 'google.com'],
      );
      expect(c.insecureTls, isFalse);
    });

    test('never throws on unknown or dangling input', () {
      expect(
        () => NetQualityConfig.parse(const ['--what', 'ever', '--dangling']),
        returnsNormally,
      );
      expect(NetQualityConfig.parse(const []).downloadUrl, isNotEmpty);
    });

    test('scalar overrides via --flag value and --flag=value', () {
      expect(
        NetQualityConfig.parse(const ['--download-url', 'https://d/x'])
            .downloadUrl,
        'https://d/x',
      );
      expect(
        NetQualityConfig.parse(const ['--upload-url=https://u/y']).uploadUrl,
        'https://u/y',
      );
    });

    test('repeatable list flags accumulate and replace defaults', () {
      final c = NetQualityConfig.parse(const [
        '--latency-target', '9.9.9.9:443',
        '--latency-target=1.0.0.1:443',
        '--doh', 'https://my/doh',
        '--dns-domain', 'mybox.local',
      ]);
      expect(c.latencyTargets, <String>['9.9.9.9:443', '1.0.0.1:443']);
      expect(c.dohResolvers, <String>['https://my/doh']);
      expect(c.dnsTestDomains, <String>['mybox.local']);
    });

    test('--insecure-tls boolean flag (and =false)', () {
      expect(
        NetQualityConfig.parse(const ['--insecure-tls']).insecureTls,
        isTrue,
      );
      expect(
        NetQualityConfig.parse(const ['--insecure-tls=false']).insecureTls,
        isFalse,
      );
    });

    test('environment fallbacks with comma-separated lists', () {
      final c = NetQualityConfig.parse(const [], env: const {
        'NETQUALITY_DOWNLOAD_URL': 'https://env/down',
        'NETQUALITY_DOH': 'https://a/doh, https://b/doh',
        'NETQUALITY_LATENCY_TARGETS': '2.2.2.2:443',
        'NETQUALITY_INSECURE_TLS': 'true',
      });
      expect(c.downloadUrl, 'https://env/down');
      expect(c.dohResolvers, <String>['https://a/doh', 'https://b/doh']);
      expect(c.latencyTargets, <String>['2.2.2.2:443']);
      expect(c.insecureTls, isTrue);
      // Lists not set by env keep their defaults.
      expect(
        c.dnsTestDomains,
        <String>['example.com', 'cloudflare.com', 'google.com'],
      );
    });

    test('command-line args take precedence over the environment', () {
      final c = NetQualityConfig.parse(
        const ['--download-url', 'https://arg/down'],
        env: const {'NETQUALITY_DOWNLOAD_URL': 'https://env/down'},
      );
      expect(c.downloadUrl, 'https://arg/down');
      expect(c.downloadUrl, 'https://arg/down');
    });

    test('a valueless list flag does not consume the next flag', () {
      // `--doh` has no value and must NOT swallow `--download-url`; the DoH list
      // stays at its defaults and download-url is set to x.
      final c = NetQualityConfig.parse(const [
        '--doh',
        '--download-url',
        'x',
      ]);
      expect(c.downloadUrl, 'x');
      expect(c.dohResolvers, <String>[
        'https://cloudflare-dns.com/dns-query',
        'https://dns.google/resolve',
      ]);
    });
  });
}
