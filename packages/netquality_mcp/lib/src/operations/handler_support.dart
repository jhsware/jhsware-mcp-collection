import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

/// A placeholder handler for operations that are designed but not yet built.
OperationHandler notImplemented(String operation) {
  return (args) async => textResult(
        'The "$operation" operation is defined in the netquality_mcp design '
        'but is not implemented yet.\n'
        'See packages/netquality_mcp/docs/netquality-mcp-design.md for the '
        'planned behaviour and endpoint mapping.',
      );
}

/// Builds an [Operation] whose handler is a [notImplemented] placeholder, while
/// still declaring its real name/description/schema/disruptive flag so the tool
/// surface stays complete.
Operation pendingOperation(
  String name,
  String description, {
  Map<String, JsonSchema> schema = const {},
  bool disruptive = false,
}) =>
    Operation(
      name: name,
      description: description,
      schema: schema,
      disruptive: disruptive,
      handler: notImplemented(name),
    );

/// Wraps [handler], mapping common network failures to actionable tool results
/// so probe-backed operation handlers can focus on the happy path.
///
/// Used by the implemented operations; placeholders use [notImplemented].
OperationHandler guarded(
  Future<CallToolResult> Function(Map<String, dynamic> args) handler,
) {
  return (args) async {
    try {
      return await handler(args);
    } on TimeoutException {
      return actionableError(
        'A network probe timed out.',
        suggestion: 'The link may be down or congested; try again, or reduce '
            'the sample size / payload.',
      );
    } on SocketException catch (failure) {
      return actionableError(
        'Network error: ${failure.message}.',
        suggestion: 'Check that this machine has working internet access.',
      );
    } on http.ClientException catch (failure) {
      return actionableError(
        'HTTP client error: ${failure.message}.',
        suggestion:
            'The probe endpoint may be unreachable or returned an unexpected '
            'response.',
      );
    }
  };
}
