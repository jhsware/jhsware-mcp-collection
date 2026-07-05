import 'package:mcp_core/mcp_core.dart';

import 'parsing.dart';

/// Syslog severity names indexed by their numeric priority (0–7).
const Map<int, String> _syslogLevels = {
  0: 'emerg',
  1: 'alert',
  2: 'crit',
  3: 'err',
  4: 'warning',
  5: 'notice',
  6: 'info',
  7: 'debug',
};

/// A single normalized system-log record.
///
/// RutOS log payloads vary by firmware, so fields are read tolerantly from a
/// list of candidate keys. TODO(verify): confirm the real field names against a
/// live TCR100 system-log payload.
class LogEntry {
  /// Creates a [LogEntry].
  LogEntry({this.timestamp, this.severity, this.source, this.message});

  /// Parses one log record.
  ///
  /// [timestamp] accepts epoch seconds/millis or an ISO/string value (epochs
  /// are rendered as UTC ISO-8601). [severity] normalizes a numeric syslog
  /// priority to a level name (a value above 7 is treated as a full syslog PRI
  /// and reduced modulo 8); string levels pass through lower-cased.
  factory LogEntry.fromJson(Map<String, dynamic> json) {
    return LogEntry(
      timestamp: _normalizeTimestamp(
        pickRaw(json, ['time', 'timestamp', 'datetime', 'date', 'ts']),
      ),
      severity: _normalizeSeverity(
        pickRaw(json, ['severity', 'priority', 'level', 'prio', 'loglevel']),
      ),
      source: pickString(json, [
        'source',
        'program',
        'identifier',
        'ident',
        'tag',
        'facility',
        'app',
      ]),
      message: pickString(json, ['message', 'msg', 'text', 'log', 'event']),
    );
  }

  /// The event time — UTC ISO-8601 when parsed from an epoch, else the raw
  /// string.
  final String? timestamp;

  /// The normalized severity level name (e.g. `err`, `warning`, `info`).
  final String? severity;

  /// The originating program/facility/identifier.
  final String? source;

  /// The log message text.
  final String? message;

  /// Returns a copy with [message] replaced (used to apply truncation).
  LogEntry withMessage(String? newMessage) => LogEntry(
    timestamp: timestamp,
    severity: severity,
    source: source,
    message: newMessage,
  );

  /// The normalized shape emitted in tool output.
  Map<String, dynamic> toJson() => {
    'timestamp': timestamp,
    'severity': severity,
    'source': source,
    'message': message,
  };
}

String? _normalizeTimestamp(Object? raw) {
  if (raw == null) return null;
  if (raw is num) {
    final value = raw.toInt();
    // Treat large values as milliseconds, smaller ones as seconds.
    final isMillis = value > 100000000000;
    return DateTime.fromMillisecondsSinceEpoch(
      isMillis ? value : value * 1000,
      isUtc: true,
    ).toIso8601String();
  }
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final asInt = int.tryParse(trimmed);
    if (asInt != null) return _normalizeTimestamp(asInt);
    return trimmed;
  }
  return null;
}

String? _normalizeSeverity(Object? raw) {
  if (raw == null) return null;
  int? code;
  String? text;
  if (raw is num) {
    code = raw.toInt();
  } else if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    code = int.tryParse(trimmed);
    text = trimmed;
  }
  if (code != null) {
    // 0–7 is a bare severity; a larger value is a syslog PRI
    // (facility * 8 + severity), so keep the low three bits.
    final severity = (code >= 0 && code <= 7) ? code : code % 8;
    return _syslogLevels[severity] ?? text ?? code.toString();
  }
  return text?.toLowerCase();
}

/// A page of [LogEntry]s plus paging metadata.
///
/// [fromResponse] parses the raw RutOS payload tolerantly; the operation
/// handler then applies the caller's line cap and message truncation. [toJson]
/// defers the paging block to the shared mcp_core [paginationMeta] helper.
class LogPage {
  /// Creates a [LogPage].
  LogPage({
    required this.entries,
    this.total,
    this.truncated = false,
    this.nextCursor,
    this.nextOffset,
  });

  /// Parses a RutOS log response into entries plus any server-provided paging.
  ///
  /// Tolerates `{data: [...]}`, `{log: [...]}`, `{entries: [...]}`, a bare list,
  /// or a single newline-delimited string. TODO(verify): confirm the envelope
  /// and the server cursor/total field names on a live TCR100.
  factory LogPage.fromResponse(Map<String, dynamic> response) {
    final records = _extractRecords(response);
    return LogPage(
      entries: records.map(LogEntry.fromJson).toList(),
      total: pickInt(response, ['total', 'count', 'total_count', 'num']),
      nextCursor: pickString(response, [
        'next_cursor',
        'cursor',
        'next',
        'after',
      ]),
    );
  }

  /// The parsed entries.
  final List<LogEntry> entries;

  /// The server-reported total entry count, if known.
  final int? total;

  /// Whether more entries exist beyond this page.
  final bool truncated;

  /// An opaque cursor for the next page, if any.
  final String? nextCursor;

  /// An offset for the next page, if cursor paging is not used.
  final int? nextOffset;

  /// The entries plus a pagination block built by the mcp_core helper.
  Map<String, dynamic> toJson() => {
    'entries': entries.map((e) => e.toJson()).toList(),
    ...paginationMeta(
      returned: entries.length,
      total: total,
      truncated: truncated,
      nextCursor: nextCursor,
      nextOffset: nextOffset,
    ),
  };
}

List<Map<String, dynamic>> _extractRecords(Map<String, dynamic> response) {
  final data =
      pickRaw(response, [
        'data',
        'log',
        'logs',
        'entries',
        'messages',
        'items',
        'result',
      ]) ??
      response;
  if (data is List) {
    return data.map(_asRecord).whereType<Map<String, dynamic>>().toList();
  }
  if (data is Map && data['data'] is List) {
    return (data['data'] as List)
        .map(_asRecord)
        .whereType<Map<String, dynamic>>()
        .toList();
  }
  if (data is String) {
    return data
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .map((line) => <String, dynamic>{'message': line})
        .toList();
  }
  return const [];
}

Map<String, dynamic>? _asRecord(Object? item) {
  if (item is Map<String, dynamic>) return item;
  if (item is Map) {
    return item.map((key, value) => MapEntry(key.toString(), value));
  }
  if (item is String) return <String, dynamic>{'message': item};
  return null;
}
