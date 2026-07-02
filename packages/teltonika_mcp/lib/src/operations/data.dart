import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../model/data_usage.dart';
import '../model/failover_status.dart';
import '../rutos/rest_client.dart';
import 'handler_support.dart';
import 'signal.dart' show firstModem;

Future<CallToolResult> _dataUsage(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): mobile data-usage endpoint + units.
  final usage = DataUsage.fromJson(
      firstModem(await client.getJson('mobile/usage')) ??
          const <String, dynamic>{});
  return jsonResult(usage.toJson());
}

Future<CallToolResult> _setDataLimit(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  final limit = (args['limit_mb'] as num?)?.toInt();
  if (limit == null) {
    return actionableError(
      'The "limit_mb" parameter is required for set-data-limit.',
      suggestion: 'Provide a megabyte cap (0 disables the limit).',
    );
  }
  if (limit < 0) {
    return actionableError(
      'limit_mb must be 0 or greater.',
      suggestion: 'Use 0 to disable the limit.',
    );
  }
  final warning = (args['warning_percent'] as num?)?.toInt() ?? 80;
  if (warning < 0 || warning > 100) {
    return actionableError(
      'warning_percent must be between 0 and 100.',
      suggestion: 'The default is 80.',
    );
  }
  final enabled = limit > 0;
  final body = <String, dynamic>{
    'enabled': enabled,
    'limit_mb': limit,
    'warning_percent': warning,
  };
  await client.putJson('mobile/data-limit', body: body); // TODO(verify)
  return jsonResult({
    'enabled': enabled,
    'limit_mb': limit,
    'warning_percent': warning,
  });
}

Future<CallToolResult> _failoverStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): /internet/status or mwan status.
  final status = FailoverStatus.fromJson(
      firstModem(await client.getJson('internet/status')) ??
          const <String, dynamic>{});
  return jsonResult(status.toJson());
}

Future<CallToolResult> _setPingReboot(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  final host = (args['host'] as String?)?.trim();
  final target = (host == null || host.isEmpty) ? '8.8.8.8' : host;
  // Default true for backward compatibility; enabled:false disables the
  // watchdog (and omits the host).
  final enabled = args['enabled'] as bool? ?? true;
  final body = <String, dynamic>{
    'enabled': enabled,
    if (enabled) 'host': target,
  };
  await client.putJson('ping_reboot/config', body: body); // TODO(verify)
  return jsonResult({
    'enabled': enabled,
    if (enabled) 'host': target,
  });
}

Future<CallToolResult> _reboot(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): POST /system/actions/reboot.
  await client.postJson('system/actions/reboot');
  return textResult(
    'Reboot requested. The router will drop all connectivity and should '
    'return in a minute or two.',
  );
}

/// The data usage, failover & recovery operation group (design §5.4).
///
/// `reboot` is fully disruptive and confirm-gated by the router.
List<Operation> dataFailoverOperations(RutosRestClient? client) {
  return <Operation>[
    Operation(
      name: 'data-usage',
      description: 'Show mobile data usage for the current period.',
      handler: withClient(client, _dataUsage),
    ),
    Operation(
      name: 'set-data-limit',
      description: 'Set the monthly mobile data limit and warning threshold.',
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
      handler: withClient(client, _setDataLimit),
    ),
    Operation(
      name: 'failover-status',
      description: 'Show the mobile failover / backup-link status.',
      handler: withClient(client, _failoverStatus),
    ),
    Operation(
      name: 'set-ping-reboot',
      description: 'Configure the ping-reboot watchdog.',
      schema: {
        'host': JsonSchema.string(
          description:
              'Ping target host/IP (for set-ping-reboot / ping). '
              'Default: 8.8.8.8.',
        ),
        'enabled': JsonSchema.boolean(
          description:
              'Enable (true) or disable (false) the target (for set-wifi / '
              'set-ping-reboot).',
        ),
      },
      handler: withClient(client, _setPingReboot),
    ),
    Operation(
      name: 'reboot',
      description: 'Reboot the router (drops all connectivity).',
      disruptive: true,
      handler: withClient(client, _reboot),
    ),
  ];
}
