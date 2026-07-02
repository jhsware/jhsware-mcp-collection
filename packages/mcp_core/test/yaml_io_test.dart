import 'package:mcp_core/mcp_core.dart';
import 'package:test/test.dart';

void main() {
  group('writeYaml', () {
    test('emits a deterministic golden document with sorted keys', () {
      final doc = {
        'zeta': 1,
        'alpha': {
          'nested': true,
          'list': [1, 2, 3],
        },
        'token': 'ENC[v1:AAAA]',
        'note': 'has: colon and # hash',
        'empty_map': <String, dynamic>{},
        'empty_list': <dynamic>[],
        'nothing': null,
      };

      final expected = [
        'alpha:',
        '  list:',
        '    - 1',
        '    - 2',
        '    - 3',
        '  nested: true',
        'empty_list: []',
        'empty_map: {}',
        'note: "has: colon and # hash"',
        'nothing: null',
        'token: "ENC[v1:AAAA]"',
        'zeta: 1',
        '',
      ].join('\n');

      expect(writeYaml(doc), expected);
    });

    test('quotes reserved words, numeric-looking and special strings', () {
      expect(writeYaml('plain'), 'plain\n');
      expect(writeYaml('true'), '"true"\n');
      expect(writeYaml('null'), '"null"\n');
      expect(writeYaml('123'), '"123"\n');
      expect(writeYaml(''), '""\n');
      expect(writeYaml('ENC[v1:abc==]'), '"ENC[v1:abc==]"\n');
      expect(writeYaml(42), '42\n');
      expect(writeYaml(true), 'true\n');
      expect(writeYaml(null), 'null\n');
    });

    test('throws on non-finite doubles so backups stay round-trippable', () {
      expect(() => writeYaml(double.nan), throwsArgumentError);
      expect(() => writeYaml(double.infinity), throwsArgumentError);
      expect(() => writeYaml(double.negativeInfinity), throwsArgumentError);
      // Also when nested inside a structure.
      expect(() => writeYaml({'x': double.infinity}), throwsArgumentError);
      expect(() => writeYaml([1.0, double.nan]), throwsArgumentError);
    });

    test('finite doubles still round-trip', () {
      expect(readYaml(writeYaml(3.14)), 3.14);
      expect(readYaml(writeYaml(-0.5)), -0.5);
      expect(readYaml(writeYaml(0.0)), 0.0);
    });
  });

  group('writeYaml -> readYaml round-trip', () {
    final samples = <Object?>[
      'plain',
      '',
      'true',
      'null',
      '123',
      '2.4GHz',
      'eth0',
      'ENC[v1:abc==]',
      'multi\nline\twith\r"quotes" and \\ backslash',
      42,
      -7,
      3.14,
      true,
      false,
      null,
      {
        'b': 2,
        'a': 1,
        'nested': {
          'x': [
            1,
            {'y': 'z'},
          ],
        },
      },
      [
        1,
        'two',
        false,
        null,
        {'k': 'v'},
      ],
      <String, dynamic>{},
      <dynamic>[],
    ];

    for (var i = 0; i < samples.length; i++) {
      test('round-trips sample #$i', () {
        final sample = samples[i];
        expect(readYaml(writeYaml(sample)), sample);
      });
    }
  });

  group('yamlToPlain', () {
    test('produces plain Map/List/scalars', () {
      final parsed = readYaml('a: 1\nb:\n  - x\n  - y\n');
      expect(parsed, {
        'a': 1,
        'b': ['x', 'y'],
      });
      expect(parsed, isA<Map<String, dynamic>>());
    });
  });
}
