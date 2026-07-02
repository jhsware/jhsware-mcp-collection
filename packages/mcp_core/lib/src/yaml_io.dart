// Canonical, deterministic YAML I/O for human-readable backups.
//
// `package:yaml` only parses YAML; it cannot emit it. [writeYaml] is a
// deterministic block-style emitter (map keys sorted ascending, two-space
// indentation, conservative quoting) so backups are stable and diffable.
// [readYaml]/[yamlToPlain] parse YAML back into plain Dart trees.

import 'package:yaml/yaml.dart';

/// Emits [value] as a canonical, deterministic YAML document.
///
/// Supported value types: `Map` (keys are stringified and sorted ascending),
/// `List`, `String`, `int`, `double`, `bool` and `null`. Strings are emitted as
/// plain scalars only when unambiguous (start with a letter/underscore, contain
/// only `[A-Za-z0-9_-./]`, and are not a reserved word such as `true`/`null`);
/// everything else (empty strings, numeric-looking strings, reserved words,
/// `ENC[...]` tokens, strings with special characters) is double-quoted and
/// escaped. The output always ends with a trailing newline.
///
/// The round-trip contract holds for the supported types:
/// `readYaml(writeYaml(x))` deep-equals `x` (map keys normalised to strings).
/// Non-finite doubles (`NaN`, `Infinity`, `-Infinity`) have no canonical YAML
/// form that [readYaml] can recover, so they throw [ArgumentError] rather than
/// silently breaking the round-trip contract of a backup.
String writeYaml(Object? value) {
  final sb = StringBuffer();
  if (_isScalar(value)) {
    sb.writeln(_scalar(value));
  } else if (value is Map) {
    if (value.isEmpty) {
      sb.writeln('{}');
    } else {
      _writeMap(sb, value, 0);
    }
  } else if (value is List) {
    if (value.isEmpty) {
      sb.writeln('[]');
    } else {
      _writeList(sb, value, 0);
    }
  } else {
    sb.writeln(_scalar(value));
  }
  return sb.toString();
}

/// Parses [text] into a plain `Map<String, dynamic>`/`List`/scalar tree.
Object? readYaml(String text) => yamlToPlain(loadYaml(text));

/// Converts a `package:yaml` [node] (or an already-plain value) into plain Dart
/// types: `YamlMap`/`Map` become `Map<String, dynamic>` (keys stringified),
/// `YamlList`/`List` become `List`, and scalars are returned unchanged.
Object? yamlToPlain(dynamic node) {
  if (node is YamlMap) {
    final out = <String, dynamic>{};
    node.forEach((dynamic key, dynamic value) {
      out['$key'] = yamlToPlain(value);
    });
    return out;
  }
  if (node is YamlList) {
    return [for (final dynamic value in node) yamlToPlain(value)];
  }
  if (node is Map) {
    final out = <String, dynamic>{};
    node.forEach((dynamic key, dynamic value) {
      out['$key'] = yamlToPlain(value);
    });
    return out;
  }
  if (node is List) {
    return [for (final dynamic value in node) yamlToPlain(value)];
  }
  return node;
}

bool _isScalar(Object? v) => v == null || v is String || v is num || v is bool;

void _writeMap(StringBuffer sb, Map<dynamic, dynamic> map, int indent) {
  final pad = ' ' * indent;
  final entries = map.entries.map((e) => MapEntry('${e.key}', e.value)).toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  for (final entry in entries) {
    final key = _scalar(entry.key);
    final value = entry.value;
    if (_isScalar(value)) {
      sb.writeln('$pad$key: ${_scalar(value)}');
    } else if (value is Map) {
      if (value.isEmpty) {
        sb.writeln('$pad$key: {}');
      } else {
        sb.writeln('$pad$key:');
        _writeMap(sb, value, indent + 2);
      }
    } else if (value is List) {
      if (value.isEmpty) {
        sb.writeln('$pad$key: []');
      } else {
        sb.writeln('$pad$key:');
        _writeList(sb, value, indent + 2);
      }
    } else {
      sb.writeln('$pad$key: ${_scalar(value)}');
    }
  }
}

void _writeList(StringBuffer sb, List<dynamic> list, int indent) {
  final pad = ' ' * indent;
  for (final value in list) {
    if (_isScalar(value)) {
      sb.writeln('$pad- ${_scalar(value)}');
    } else if (value is Map) {
      if (value.isEmpty) {
        sb.writeln('$pad- {}');
      } else {
        sb.writeln('$pad-');
        _writeMap(sb, value, indent + 2);
      }
    } else if (value is List) {
      if (value.isEmpty) {
        sb.writeln('$pad- []');
      } else {
        sb.writeln('$pad-');
        _writeList(sb, value, indent + 2);
      }
    } else {
      sb.writeln('$pad- ${_scalar(value)}');
    }
  }
}

final RegExp _safePlain = RegExp(r'^[A-Za-z_][A-Za-z0-9_\-./]*$');
const Set<String> _reservedWords = {
  'true',
  'false',
  'null',
  'yes',
  'no',
  'on',
  'off',
};

bool _isSafePlain(String s) {
  if (!_safePlain.hasMatch(s)) return false;
  if (_reservedWords.contains(s.toLowerCase())) return false;
  return true;
}

String _scalar(Object? value) {
  if (value == null) return 'null';
  if (value is bool) return value ? 'true' : 'false';
  if (value is int) return '$value';
  if (value is double) {
    if (value.isNaN || value.isInfinite) {
      throw ArgumentError.value(
        value,
        'value',
        'non-finite doubles are not supported in canonical YAML',
      );
    }
    return '$value';
  }
  if (value is String) return _isSafePlain(value) ? value : _quote(value);
  return _quote('$value');
}

String _quote(String s) {
  final sb = StringBuffer('"');
  for (final unit in s.codeUnits) {
    if (unit == 0x22) {
      sb.write(r'\"');
    } else if (unit == 0x5C) {
      sb.write(r'\\');
    } else if (unit == 0x0A) {
      sb.write(r'\n');
    } else if (unit == 0x0D) {
      sb.write(r'\r');
    } else if (unit == 0x09) {
      sb.write(r'\t');
    } else if (unit < 0x20) {
      sb.write('\\x${unit.toRadixString(16).padLeft(2, '0')}');
    } else {
      sb.writeCharCode(unit);
    }
  }
  sb.write('"');
  return sb.toString();
}
