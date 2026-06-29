import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../rutos/rest_client.dart';
import 'handler_support.dart';

/// Data usage, failover & recovery group (design §5.4).
///
/// Handlers are pending (implemented in the Data/failover/recovery sub-task);
/// the full schema is declared so the tool surface stays complete.
List<Operation> dataFailoverOperations(RutosRestClient? client) {
  return <Operation>[
    pendingOperation(
      'data-usage',
      'Show mobile data usage for the current period.',
    ),
    pendingOperation(
      'set-data-limit',
      'Set the monthly mobile data limit and warning threshold.',
      schema: {
        'limit_mb': JsonSchema.integer(
          description:
              'Monthly mobile data limit in megabytes (for set-data-limit). '
              '0 disables the limit.',
        ),
        'warning_percent': JsonSchema.integer(
          description:
              'Percentage of the data limit at which to warn '
              '(for set-data-limit). Default: 80.',
        ),
      },
    ),
    pendingOperation(
      'failover-status',
      'Show the mobile failover / backup-link status.',
    ),
    pendingOperation(
      'set-ping-reboot',
      'Configure the ping-reboot watchdog.',
      schema: {
        'host': JsonSchema.string(
          description:
              'Ping target host/IP (for set-ping-reboot / ping). '
              'Default: 8.8.8.8.',
        ),
      },
    ),
    pendingOperation(
      'reboot',
      'Reboot the router (drops all connectivity).',
      disruptive: true,
    ),
  ];
}
