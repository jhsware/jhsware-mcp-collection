import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../rutos/rest_client.dart';
import 'handler_support.dart';

/// Device & diagnostics group (design §5.5).
///
/// Handlers are pending (implemented in the Device & diagnostics sub-task);
/// the full schema is declared so the tool surface stays complete.
List<Operation> deviceOperations(RutosRestClient? client) {
  return <Operation>[
    pendingOperation(
      'device-status',
      'Show device identity, uptime and resource usage.',
    ),
    pendingOperation(
      'firmware-status',
      'Show the installed firmware and update availability.',
    ),
    pendingOperation(
      'ping',
      'Ping a host from the router.',
      schema: {
        'host': JsonSchema.string(
          description:
              'Ping target host/IP (for set-ping-reboot / ping). '
              'Default: 8.8.8.8.',
        ),
      },
    ),
  ];
}
