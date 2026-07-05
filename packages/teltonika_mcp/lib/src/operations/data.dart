import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../model/data_usage.dart';
import '../model/failover_status.dart';
import '../rutos/rest_client.dart';
import 'handler_support.dart';
import 'signal.dart' show firstModem;

/// Data-usage reporting intervals accepted by `data_usage/{interval}/status`.
const Set<String> _dataUsageIntervals = {'day', 'week', 'month'};

Future<CallToolResult> _dataUsage(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  final interval = (args['interval'] as String?)?.trim().toLowerCase() ?? 'day';
  if (!_dataUsageIntervals.contains(interval)) {
    return actionableError(
      'Invalid interval "$interval" for data-usage.',
      suggestion: 'Use one of: ${_dataUsageIntervals.join(", ")}.',
    );
  }
  // Confirmed against the TCR100 API reference (7.14.3 / v1.6.3):
  //   GET /data_usage/{interval}/status  (was the wrong guess mobile/usage).
  // TODO(verify): confirm the response field names/units for this firmware.
  final usage = DataUsage.fromJson(
    firstModem(await client.getJson('data_usage/$interval/status')) ??
        const <String, dynamic>{},
  );
  return jsonResult({'interval': interval, ...usage.toJson()});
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
  // Confirmed path: PUT /data_limit/config (was the wrong guess
  // mobile/data-limit). TODO(verify): request-body field names for this
  // firmware.
  await client.putJson('data_limit/config', body: body);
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
  // Confirmed against the TCR100 API reference (7.14.3 / v1.6.3):
  //   GET /failover/status  (was the wrong guess internet/status).
  final status = FailoverStatus.fromJson(
    firstModem(await client.getJson('failover/status')) ??
        const <String, dynamic>{},
  );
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
  return jsonResult({'enabled': enabled, if (enabled) 'host': target});
}

Future<CallToolResult> _reboot(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // Confirmed against the TCR100 API reference: POST /system/actions/reboot.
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
      description: 'Show mobile data usage for a reporting interval.',
      schema: {
        'interval': JsonSchema.string(
          description:
              'Reporting interval for data-usage: "day", "week" or "month". '
              'Default: day.',
        ),
      },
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
        'host': JsonSchema.string(description: hostParamDescription),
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
