import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../model/device_status.dart';
import '../model/firmware_status.dart';
import '../model/parsing.dart';
import '../rutos/rest_client.dart';
import 'handler_support.dart';
import 'signal.dart' show firstModem;

Future<CallToolResult> _deviceStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // GET /system/device/status (confirmed endpoint, design §5.5).
  final device = DeviceStatus.fromJson(
      firstModem(await client.getJson('system/device/status')) ??
          const <String, dynamic>{});
  return jsonResult(device.toJson());
}

Future<CallToolResult> _firmwareStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): /system/fota/device/status.
  final firmware = FirmwareStatus.fromJson(
      firstModem(await client.getJson('system/fota/device/status')) ??
          const <String, dynamic>{});
  return jsonResult(firmware.toJson());
}

Future<CallToolResult> _ping(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  final host = (args['host'] as String?)?.trim();
  final target = (host == null || host.isEmpty) ? '8.8.8.8' : host;
  // TODO(verify): router-side diagnostics ping endpoint + response shape.
  final response =
      await client.postJson('diagnostics/ping', body: {'host': target});
  final raw = firstModem(response) ?? response;
  final loss = pickNum(raw, ['packet_loss', 'loss']);
  final reachable = pickBool(raw, ['reachable', 'success', 'online']) ??
      (loss != null && loss == 0);
  final rtt = pickNum(raw, ['rtt', 'time', 'avg', 'avg_rtt']);
  return jsonResult({
    'host': target,
    'reachable': reachable,
    'rtt_ms': rtt,
    'packet_loss': loss,
  });
}

/// The device & diagnostics operation group (design §5.5).
List<Operation> deviceOperations(RutosRestClient? client) {
  return <Operation>[
    Operation(
      name: 'device-status',
      description: 'Show device identity, uptime and resource usage.',
      handler: withClient(client, _deviceStatus),
    ),
    Operation(
      name: 'firmware-status',
      description: 'Show the installed firmware and update availability.',
      handler: withClient(client, _firmwareStatus),
    ),
    Operation(
      name: 'ping',
      description: 'Ping a host from the router.',
      schema: {
        'host': JsonSchema.string(
          description:
              'Ping target host/IP (for set-ping-reboot / ping). '
              'Default: 8.8.8.8.',
        ),
      },
      handler: withClient(client, _ping),
    ),
  ];
}
