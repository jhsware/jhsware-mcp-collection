import 'package:mcp_dart/mcp_dart.dart';

import 'tool_results.dart';

/// Clamps a requested page size into the inclusive range `[min, max]`.
///
/// [raw] may be an [int], a [num], a numeric [String], or `null` — the shapes a
/// JSON tool-argument map can yield. When [raw] cannot be parsed as an integer
/// the [fallback] is returned unchanged; otherwise the parsed value is clamped
/// so it never drops below [min] or exceeds [max].
///
/// ```dart
/// clampLimit(args['lines'], fallback: 100, max: 1000); // 1..1000, else 100
/// ```
int clampLimit(
  Object? raw, {
  required int fallback,
  int min = 1,
  required int max,
}) {
  final parsed = _asInt(raw);
  if (parsed == null) return fallback;
  if (parsed < min) return min;
  if (parsed > max) return max;
  return parsed;
}

int? _asInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return int.tryParse(trimmed) ?? double.tryParse(trimmed)?.toInt();
  }
  return null;
}

/// Caps [value] at [maxChars] characters, appending [marker] when it is cut.
///
/// Returns [value] unchanged when it already fits within [maxChars]. A negative
/// [maxChars] is treated as `0`. The [marker] makes truncation explicit to the
/// reader (an LLM) so it knows the text was shortened rather than complete.
///
/// The cut never splits a UTF-16 surrogate pair: if the code unit at the cut
/// boundary is a high surrogate, the boundary is moved back one unit so an
/// astral-plane character (e.g. an emoji) is dropped whole rather than halved.
String truncateText(
  String value, {
  required int maxChars,
  String marker = '…(truncated)',
}) {
  final limit = maxChars < 0 ? 0 : maxChars;
  if (value.length <= limit) return value;
  var cut = limit;
  if (cut > 0) {
    final boundaryUnit = value.codeUnitAt(cut - 1);
    if (boundaryUnit >= 0xD800 && boundaryUnit <= 0xDBFF) {
      cut -= 1;
    }
  }
  return value.substring(0, cut) + marker;
}

/// Computes the offset of the next page, or `null` when the last page is
/// reached.
///
/// When [total] is known, returns `null` once `offset + returned >= total`.
/// When [total] is unknown, [hasMore] decides whether another page exists; a
/// page that returned zero entries is always treated as the end.
int? computeNextOffset({
  required int offset,
  required int returned,
  int? total,
  bool? hasMore,
}) {
  final consumed = offset + returned;
  if (total != null) {
    return consumed >= total ? null : consumed;
  }
  if (returned == 0) return null;
  if (hasMore == false) return null;
  return consumed;
}

/// Builds the pagination metadata block shared by paginated tool results.
///
/// Always carries the [returned] count, the [truncated] flag and an explicit
/// `next_cursor` (which is `null` when there are no further pages). [total] and
/// [nextOffset] are included only when known.
Map<String, dynamic> paginationMeta({
  required int returned,
  int? total,
  required bool truncated,
  String? nextCursor,
  int? nextOffset,
}) {
  return <String, dynamic>{
    'returned': returned,
    'total': ?total,
    'truncated': truncated,
    'next_cursor': nextCursor,
    'next_offset': ?nextOffset,
  };
}

/// Wraps a page of [entries] in a JSON envelope with pagination metadata and an
/// echo of the [query] that produced it, encoded via [jsonResult].
///
/// The envelope is intentionally flat:
///
/// ```json
/// {
///   "query": { ... },
///   "entries": [ ... ],
///   "returned": 50,
///   "truncated": false,
///   "next_cursor": null
/// }
/// ```
///
/// Echoing [query] lets a caller (or an LLM) see exactly which filters/limits
/// were applied, and `next_cursor`/`next_offset` tell it how to fetch more.
CallToolResult paginatedJsonResult({
  required List<Object?> entries,
  required Map<String, dynamic> query,
  int? total,
  bool truncated = false,
  String? nextCursor,
  int? nextOffset,
}) {
  final body = <String, dynamic>{
    'query': query,
    'entries': entries,
    ...paginationMeta(
      returned: entries.length,
      total: total,
      truncated: truncated,
      nextCursor: nextCursor,
      nextOffset: nextOffset,
    ),
  };
  return jsonResult(body);
}
