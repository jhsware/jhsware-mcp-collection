import 'dart:convert';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:test/test.dart';

String _text(CallToolResult result) =>
    (result.content.first as TextContent).text;

void main() {
  group('clampLimit', () {
    test('returns a value already within range unchanged', () {
      expect(clampLimit(50, fallback: 100, max: 500), 50);
    });

    test('clamps below min up to min', () {
      expect(clampLimit(0, fallback: 100, min: 5, max: 500), 5);
      expect(clampLimit(-10, fallback: 100, max: 500), 1);
    });

    test('clamps above max down to max', () {
      expect(clampLimit(99999, fallback: 100, max: 500), 500);
    });

    test('parses numeric strings then clamps', () {
      expect(clampLimit('42', fallback: 100, max: 500), 42);
      expect(clampLimit('9999', fallback: 100, max: 500), 500);
    });

    test('truncates a num to an int', () {
      expect(clampLimit(12.9, fallback: 100, max: 500), 12);
    });

    test('falls back on non-int / null / empty input', () {
      expect(clampLimit('abc', fallback: 100, max: 500), 100);
      expect(clampLimit(null, fallback: 100, max: 500), 100);
      expect(clampLimit('', fallback: 7, max: 500), 7);
      expect(clampLimit(true, fallback: 9, max: 500), 9);
    });
  });

  group('truncateText', () {
    test('returns short strings unchanged', () {
      expect(truncateText('hello', maxChars: 10), 'hello');
    });

    test('returns strings exactly at the limit unchanged', () {
      expect(truncateText('hello', maxChars: 5), 'hello');
    });

    test('truncates and appends the default marker when over the limit', () {
      expect(truncateText('hello world', maxChars: 5), 'hello…(truncated)');
    });

    test('supports a custom marker', () {
      expect(
        truncateText('hello world', maxChars: 5, marker: '...'),
        'hello...',
      );
    });

    test('never splits a surrogate pair at the cut boundary', () {
      // Two emoji, each a UTF-16 surrogate pair (length 4). Cutting at 3 would
      // split the second pair; the boundary must move back to 2 so the second
      // emoji is dropped whole and no lone surrogate remains.
      final result = truncateText('😀😀', maxChars: 3, marker: '_');
      expect(result, '😀_');
      expect(result.runes.length, 2);
    });
  });

  group('computeNextOffset', () {
    test('returns the next offset while entries remain (total known)', () {
      expect(computeNextOffset(offset: 0, returned: 50, total: 200), 50);
      expect(computeNextOffset(offset: 50, returned: 50, total: 200), 100);
    });

    test('returns null on the last page (total known)', () {
      expect(computeNextOffset(offset: 150, returned: 50, total: 200), isNull);
    });

    test('uses hasMore when total is unknown', () {
      expect(computeNextOffset(offset: 0, returned: 50, hasMore: true), 50);
      expect(
        computeNextOffset(offset: 0, returned: 50, hasMore: false),
        isNull,
      );
    });

    test('treats an empty page as the end', () {
      expect(computeNextOffset(offset: 0, returned: 0), isNull);
    });
  });

  group('paginationMeta', () {
    test('always includes returned, truncated and next_cursor', () {
      final meta = paginationMeta(
        returned: 3,
        truncated: true,
        nextCursor: 'c1',
      );
      expect(meta['returned'], 3);
      expect(meta['truncated'], true);
      expect(meta['next_cursor'], 'c1');
    });

    test('omits total and next_offset when not provided', () {
      final meta = paginationMeta(returned: 3, truncated: false);
      expect(meta.containsKey('total'), isFalse);
      expect(meta.containsKey('next_offset'), isFalse);
      expect(meta['next_cursor'], isNull);
    });

    test('includes total and next_offset when provided', () {
      final meta = paginationMeta(
        returned: 3,
        total: 9,
        truncated: false,
        nextOffset: 3,
      );
      expect(meta['total'], 9);
      expect(meta['next_offset'], 3);
    });
  });

  group('paginatedJsonResult', () {
    test('wraps entries with meta and echoes the query', () {
      final result = paginatedJsonResult(
        entries: ['a', 'b'],
        query: {'lines': 2, 'severity': 'err'},
        total: 10,
        truncated: true,
        nextCursor: 'next',
        nextOffset: 2,
      );
      final decoded = jsonDecode(_text(result)) as Map<String, dynamic>;
      expect(decoded['entries'], ['a', 'b']);
      expect(decoded['returned'], 2);
      expect(decoded['total'], 10);
      expect(decoded['truncated'], true);
      expect(decoded['next_cursor'], 'next');
      expect(decoded['next_offset'], 2);
      expect(decoded['query'], {'lines': 2, 'severity': 'err'});
    });

    test('reports an empty page with returned 0 and a null next_cursor', () {
      final result = paginatedJsonResult(entries: [], query: {'lines': 0});
      final decoded = jsonDecode(_text(result)) as Map<String, dynamic>;
      expect(decoded['returned'], 0);
      expect(decoded['truncated'], false);
      expect(decoded['next_cursor'], isNull);
    });
  });
}
