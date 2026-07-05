import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../model/log_entry.dart';
import '../rutos/rest_client.dart';
import 'handler_support.dart';

/// Default number of log lines returned when the caller does not specify.
const int _defaultLines = 100;

/// Hard cap on the number of log lines returned in one page.
const int _maxLines = 1000;

/// Per-message character cap; longer messages are truncated with a marker.
const int _maxMessageChars = 500;

/// Syslog severity ranks (RFC 5424): lower is more severe. Common aliases
/// (`error`→err, `warn`→warning) are included so callers can use either name.
const Map<String, int> _syslogSeverity = {
  'emerg': 0,
  'alert': 1,
  'crit': 2,
  'err': 3,
  'error': 3,
  'warning': 4,
  'warn': 4,
  'notice': 5,
  'info': 6,
  'debug': 7,
};

/// The syslog rank of [name], or `null` when [name] is null or unrecognised.
int? _severityRank(String? name) =>
    name == null ? null : _syslogSeverity[name.trim().toLowerCase()];

Future<CallToolResult> _systemLog(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // 1. Validate the user-supplied grep filter before it reaches the device.
  final grep = (args['grep'] as String?)?.trim();
  if (grep != null && grep.isNotEmpty) {
    final verdict = validateFilter(grep);
    if (!verdict.isAllowed) {
      return actionableError(
        'The grep filter was rejected: ${verdict.reason}',
        suggestion:
            'Use a plain substring or simple pattern without shell '
            'metacharacters (;, |, &&, ||, \$, backticks, subshells or "..").',
      );
    }
  }

  // 2. Clamp the requested line count into a context-safe range.
  final lines = clampLimit(
    args['lines'],
    fallback: _defaultLines,
    max: _maxLines,
  );
  final severity = (args['severity'] as String?)?.trim();
  final since = (args['since'] as String?)?.trim();
  final until = (args['until'] as String?)?.trim();
  final cursor = (args['cursor'] as String?)?.trim();
  final newestFirst = args['newest_first'] as bool? ?? true;
  // A numeric cursor doubles as an offset for the fallback paging model.
  final offset = int.tryParse(cursor ?? '') ?? 0;

  // 3. Fetch from the (verify) log endpoint with the filters as query params.
  final response = await client.getJsonWithQuery(
    client.systemLogPath,
    params: <String, String?>{
      'limit': lines.toString(),
      'severity': severity,
      'since': since,
      'until': until,
      'grep': grep,
      'cursor': cursor,
      'order': newestFirst ? 'desc' : 'asc',
    },
  );

  // 4. Parse, then apply client-side safety nets in case the endpoint ignores
  // a query param: severity filter, substring grep, line cap and per-message
  // truncation. These keep the result bounded and predictable regardless of
  // firmware behaviour.
  final page = LogPage.fromResponse(response);
  var entries = page.entries;

  if (severity != null && severity.isNotEmpty) {
    final wantedRank = _severityRank(severity);
    // Minimum-severity match: keep entries at-or-more-severe than the requested
    // level (lower rank = more severe). Entries with an unknown/absent severity
    // are kept (tolerant). If the requested level itself is unrecognised, skip
    // the client-side filter.
    if (wantedRank != null) {
      entries = entries.where((e) {
        final rank = _severityRank(e.severity);
        return rank == null || rank <= wantedRank;
      }).toList();
    }
  }
  if (grep != null && grep.isNotEmpty) {
    final needle = grep.toLowerCase();
    entries = entries
        .where((e) => (e.message ?? '').toLowerCase().contains(needle))
        .toList();
  }

  final capped = entries.length > lines;
  final visible = capped ? entries.sublist(0, lines) : entries;
  final truncatedEntries = visible
      .map(
        (e) => e.withMessage(
          e.message == null
              ? null
              : truncateText(e.message!, maxChars: _maxMessageChars),
        ),
      )
      .toList();

  // 5. Derive the next page pointer and return the bounded, paginated envelope.
  final nextOffset = computeNextOffset(
    offset: offset,
    returned: visible.length,
    total: page.total,
    hasMore: capped,
  );
  final nextCursor = page.nextCursor ?? nextOffset?.toString();

  return paginatedJsonResult(
    entries: truncatedEntries.map((e) => e.toJson()).toList(),
    query: <String, dynamic>{
      'lines': lines,
      if (severity != null && severity.isNotEmpty) 'severity': severity,
      if (since != null && since.isNotEmpty) 'since': since,
      if (until != null && until.isNotEmpty) 'until': until,
      if (grep != null && grep.isNotEmpty) 'grep': grep,
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      'newest_first': newestFirst,
    },
    total: page.total,
    truncated: capped,
    nextCursor: nextCursor,
    nextOffset: nextOffset,
  );
}

/// The diagnostics / system-log operation group (design §5.6).
///
/// A single read-only `system-log` operation, batched and paginated so it never
/// floods context. Filter params mirror `journalctl` (lines/severity/since/
/// until/grep/cursor); the nix-infra-machine `journalctl` tool is the design
/// reference. The grep filter is injection-validated via mcp_core
/// `validateFilter`.
List<Operation> logOperations(RutosRestClient? client) {
  return <Operation>[
    Operation(
      name: 'system-log',
      description:
          'Read the router system log (read-only). Batched and paginated; '
          'filter by lines, severity, since/until, grep and cursor.',
      schema: {
        'lines': JsonSchema.integer(
          description:
              'Maximum log lines to return (for system-log). Clamped to '
              '1..$_maxLines. Default: $_defaultLines.',
        ),
        'severity': JsonSchema.string(
          description:
              'Minimum severity filter (for system-log), e.g. err, warning, '
              'info: returns entries at or above the given syslog level '
              '(emerg>alert>crit>err>warning>notice>info>debug; error/warn '
              'aliases accepted).',
        ),
        'since': JsonSchema.string(
          description:
              'Only entries at or after this time (for system-log). Epoch or '
              'ISO-8601; passed to the device. (verify)',
        ),
        'until': JsonSchema.string(
          description:
              'Only entries at or before this time (for system-log). Epoch or '
              'ISO-8601; passed to the device. (verify)',
        ),
        'grep': JsonSchema.string(
          description:
              'Substring/pattern to match in the message (for system-log). '
              'Validated for injection safety; shell metacharacters are '
              'rejected.',
        ),
        'cursor': JsonSchema.string(
          description:
              'Opaque pagination cursor from a previous page\'s next_cursor '
              '(for system-log).',
        ),
        'newest_first': JsonSchema.boolean(
          description:
              'Return newest entries first (for system-log). Default: true.',
        ),
      },
      handler: withClient(client, _systemLog),
    ),
  ];
}
