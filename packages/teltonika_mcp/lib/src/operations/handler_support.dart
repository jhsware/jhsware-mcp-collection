import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../rutos/rest_client.dart';

/// A handler that needs a configured [RutosRestClient].
typedef ClientHandler = Future<CallToolResult> Function(
  RutosRestClient client,
  Map<String, dynamic> args,
);

/// Adapts a [ClientHandler] into an [OperationHandler].
///
/// Returns an actionable error when no client is configured, and maps RutOS /
/// HTTP failures ([AuthFailure], [HttpFailure], [ConnectionFailure]) to
/// actionable tool results so handlers can stay focused on the happy path.
OperationHandler withClient(RutosRestClient? client, ClientHandler handler) {
  return (args) async {
    if (client == null) {
      return actionableError(
        'The teltonika server is not configured with a router connection.',
        suggestion:
            'Start the server with --host / --username / --password (or the '
            'TELTONIKA_* environment variables).',
      );
    }
    try {
      return await handler(client, args);
    } on AuthFailure catch (failure) {
      return actionableError(
        failure.message,
        suggestion:
            'Check the credentials (TELTONIKA_USERNAME / TELTONIKA_PASSWORD) '
            'and that the account is not locked.',
      );
    } on HttpFailure catch (failure) {
      return actionableError(
        'The router returned HTTP ${failure.statusCode}.',
        suggestion:
            'Verify the endpoint exists on this firmware — several RutOS paths '
            'are still marked (verify) in the design doc.',
      );
    } on ConnectionFailure catch (failure) {
      return actionableError(
        'Could not reach the router: ${failure.message}.',
        suggestion:
            'Check --host and that the MCP host has a route to the router LAN '
            'management IP.',
      );
    }
  };
}

/// A placeholder handler for operations that are designed but not yet built.
OperationHandler notImplemented(String operation) {
  return (args) async => textResult(
        'The "$operation" operation is defined in the teltonika_mcp design but '
        'is not implemented yet.\n'
        'See packages/teltonika_mcp/docs/teltonika-mcp-design.md for the REST '
        'endpoint mapping and the planned behaviour.',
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
