import 'dart:convert';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:test/test.dart';

String _text(CallToolResult result) =>
    (result.content.first as TextContent).text;

void main() {
  group('tool_results', () {
    test('actionableError includes message and suggestion', () {
      final result = actionableError('bad input', suggestion: 'try again');
      expect(_text(result), 'Error: bad input\nSuggestion: try again');
    });

    test('actionableError omits the suggestion line when absent', () {
      expect(_text(actionableError('bad input')), 'Error: bad input');
    });

    test('textResult passes text through unchanged', () {
      expect(_text(textResult('hello world')), 'hello world');
    });

    test('jsonResult pretty-prints the value as JSON', () {
      final result = jsonResult({'a': 1, 'b': true});
      expect(
        _text(result),
        const JsonEncoder.withIndent('  ').convert({'a': 1, 'b': true}),
      );
    });
  });
}
