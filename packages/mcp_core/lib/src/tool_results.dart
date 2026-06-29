import 'dart:convert';

import 'package:mcp_dart/mcp_dart.dart';

/// Returns an actionable error as a [CallToolResult].
///
/// Combines a human-readable [message] with an optional [suggestion] for how to
/// proceed, mirroring the convention used across the MCP servers in this
/// workspace.
CallToolResult actionableError(String message, {String? suggestion}) {
  final text = (suggestion == null || suggestion.isEmpty)
      ? 'Error: $message'
      : 'Error: $message\nSuggestion: $suggestion';
  return CallToolResult.fromContent([TextContent(text: text)]);
}

/// Returns a plain-text [CallToolResult].
CallToolResult textResult(String text) {
  return CallToolResult.fromContent([TextContent(text: text)]);
}

/// Returns a [CallToolResult] whose body is [value] encoded as pretty JSON.
CallToolResult jsonResult(Object? value) {
  const encoder = JsonEncoder.withIndent('  ');
  return CallToolResult.fromContent([
    TextContent(text: encoder.convert(value)),
  ]);
}
