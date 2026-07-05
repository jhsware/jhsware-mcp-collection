import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../rutos/rest_client.dart';

/// Shared description for the `host` parameter. Several operations declare it
/// (ping, traceroute, nslookup, set-ping-reboot), and the OperationRouter
/// requires a parameter shared across operations to be declared identically.
const String hostParamDescription =
    'Target host/IP for a router-side network diagnostic (ping / traceroute / '
    'nslookup) or the ping-reboot watchdog (set-ping-reboot). Default for ping '
    'and set-ping-reboot: 8.8.8.8.';

/// A handler that needs a configured [RutosRestClient].
/// A handler that needs a configured [RutosRestClient].
typedef ClientHandler =
    Future<CallToolResult> Function(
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
      // Surface the response body: RutOS error envelopes ({"errors":[...]})
      // say whether a 403 is a permission problem or an unknown path, which
      // is exactly what field triage needs.
      final body = failure.body.trim();
      final detail = body.isEmpty
          ? ''
          : ' Router response: ${truncateText(body, maxChars: 300)}';
      final suggestion = switch (failure.statusCode) {
        403 =>
          'On RutOS a 403 means either the REST path is wrong for this '
              'firmware or the API user\'s group lacks access to this endpoint '
              'group. Retry as the primary admin user — if it still fails, the '
              'path is wrong: verify it against the device\'s API reference '
              '(several paths are still marked (verify) in the design doc).',
        404 || 501 =>
          'The endpoint is not implemented on this firmware / API version. '
              'Verify the path against the device\'s API reference for the '
              'installed RutOS release.',
        _ =>
          'Verify the endpoint exists on this firmware — several RutOS paths '
              'are still marked (verify) in the design doc.',
      };
      return actionableError(
        'The router returned HTTP ${failure.statusCode}.$detail',
        suggestion: suggestion,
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
}) => Operation(
  name: name,
  description: description,
  schema: schema,
  disruptive: disruptive,
  handler: notImplemented(name),
);
