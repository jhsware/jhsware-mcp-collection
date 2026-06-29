import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../rutos/rest_client.dart';
import 'handler_support.dart';

/// Connection mode (passthrough / bridge / NAT) & WiFi group (design §5.3).
///
/// Handlers are pending (implemented in the Connection mode & WiFi sub-task);
/// the full schema is declared so the tool surface stays complete.
List<Operation> connectionOperations(RutosRestClient? client) {
  return <Operation>[
    pendingOperation(
      'connection-mode-status',
      'Show the current mobile connection mode.',
    ),
    pendingOperation(
      'set-connection-mode',
      'Set the mobile connection mode (nat / bridge / passthrough).',
      disruptive: true,
      schema: {
        'mode': JsonSchema.string(
          description:
              'Mobile connection mode for set-connection-mode: '
              '"nat", "bridge" or "passthrough".',
        ),
        'mac': JsonSchema.string(
          description:
              'Target device MAC address that should receive the public IP '
              '(for set-connection-mode in bridge/passthrough mode) — '
              'typically the UniFi router WAN MAC.',
        ),
      },
    ),
    pendingOperation('wifi-status', 'Show the WiFi radio and SSID status.'),
    pendingOperation(
      'set-wifi',
      'Enable, disable or reconfigure a WiFi radio.',
      schema: {
        'radio': JsonSchema.string(
          description:
              'WiFi radio to act on for set-wifi: "2g", "5g" or "all".',
        ),
        'enabled': JsonSchema.boolean(
          description:
              'Enable (true) or disable (false) the target (for set-wifi).',
        ),
        'ssid': JsonSchema.string(
          description: 'WiFi SSID to set (for set-wifi).',
        ),
        'password': JsonSchema.string(
          description: 'WiFi password to set (for set-wifi).',
        ),
      },
    ),
  ];
}
