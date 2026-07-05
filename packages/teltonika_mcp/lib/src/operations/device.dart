import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../model/device_status.dart';
import '../model/firmware_status.dart';
import '../model/parsing.dart';
import '../rutos/rest_client.dart';
import 'handler_support.dart';
import 'signal.dart' show firstModem;

/// Normalizes a `system/device/status` payload for [DeviceStatus.fromJson].
///
/// Live TCR100 payloads group fields into sub-objects (e.g. `static` /
/// `dynamic`); `firstModem` returned only the first group, so firmware,
/// uptime, memory and CPU all parsed as null. Unwrap the `{data: ...}`
/// envelope (first item when it is a list), then merge every one-level
/// sub-map into a flat view while keeping the original keys, so nested
/// shapes like `memory: {total, free}` stay visible to the model too.
Map<String, dynamic> flattenDeviceStatus(Map<String, dynamic> response) {
  Object? data = response['data'] ?? response;
  if (data is List) {
    final maps = data.whereType<Map<String, dynamic>>();
    data = maps.isEmpty ? null : maps.first;
  }
  if (data is! Map<String, dynamic>) return const <String, dynamic>{};
  final merged = <String, dynamic>{};
  data.forEach((key, value) {
    if (value is Map<String, dynamic>) {
      merged.addAll(value);
    }
    merged[key] = value;
  });
  return merged;
}

Future<CallToolResult> _deviceStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // Confirmed against the TCR100 API reference (7.14.3 / v1.6.3):
  //   GET /system/device/status        → static identity (model/serial/fw)
  //   GET /system/device/usage/status  → dynamic status (memory, cpu, uptime)
  // The dynamic resource usage lives on a SEPARATE endpoint, which is why
  // memory/cpu/uptime came back null when only /system/device/status was read.
  final identity = flattenDeviceStatus(
    await client.getJson('system/device/status'),
  );
  var merged = <String, dynamic>{...identity};
  try {
    final usage = flattenDeviceStatus(
      await client.getJson('system/device/usage/status'),
    );
    merged = <String, dynamic>{...identity, ...usage};
  } on HttpFailure {
    // Older firmwares may not expose the usage endpoint; identity is still
    // useful, so fall through with what we have.
  }
  return jsonResult(DeviceStatus.fromJson(merged).toJson());
}

Future<CallToolResult> _firmwareStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // Confirmed against the TCR100 API reference (7.14.3 / v1.6.3):
  //   GET /firmware/device/status         → current firmware information
  //   GET /firmware/device/updates/status → available-update information (FOTA)
  // (was the wrong guess /system/fota/device/status).
  final current =
      firstModem(await client.getJson('firmware/device/status')) ??
      const <String, dynamic>{};
  var merged = <String, dynamic>{...current};
  try {
    final updates = firstModem(
      await client.getJson('firmware/device/updates/status'),
    );
    if (updates != null) merged = <String, dynamic>{...current, ...updates};
  } on HttpFailure {
    // Update-check endpoint may be unavailable (e.g. FOTA disabled); the
    // installed version alone is still worth returning.
  }
  return jsonResult(FirmwareStatus.fromJson(merged).toJson());
}

Future<CallToolResult> _ping(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  final host = (args['host'] as String?)?.trim();
  final target = (host == null || host.isEmpty) ? '8.8.8.8' : host;
  // Confirmed: POST /diagnostics/actions/ping (see RutosRestClient.pingPath;
  // override with --ping-path / TELTONIKA_PING_PATH).
  final response = await client.postJson(
    client.pingPath,
    body: {'host': target},
  );
  final raw = firstModem(response) ?? response;
  final loss = pickNum(raw, ['packet_loss', 'loss']);
  final reachable =
      pickBool(raw, ['reachable', 'success', 'online']) ??
      (loss != null && loss == 0);
  final rtt = pickNum(raw, ['rtt', 'time', 'avg', 'avg_rtt']);
  return jsonResult({
    'host': target,
    'reachable': reachable,
    'rtt_ms': rtt,
    'packet_loss': loss,
  });
}

Future<CallToolResult> _traceroute(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  final host = (args['host'] as String?)?.trim();
  if (host == null || host.isEmpty) {
    return actionableError(
      'The "host" parameter is required for traceroute.',
      suggestion: 'Provide a host or IP to trace a route to (e.g. 8.8.8.8).',
    );
  }
  // Confirmed: POST /diagnostics/actions/traceroute.
  final response = await client.postJson(
    'diagnostics/actions/traceroute',
    body: {'host': host},
  );
  final raw = firstModem(response) ?? response;
  // Return the hop list tolerantly under whichever key the firmware uses.
  final hops = raw['hops'] ?? raw['result'] ?? raw['output'] ?? raw['data'];
  return jsonResult({'host': host, 'hops': hops});
}

Future<CallToolResult> _nslookup(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  final host = (args['host'] as String?)?.trim();
  if (host == null || host.isEmpty) {
    return actionableError(
      'The "host" parameter is required for nslookup.',
      suggestion: 'Provide a hostname to resolve (e.g. example.com).',
    );
  }
  // Confirmed: POST /diagnostics/actions/nslookup.
  final response = await client.postJson(
    'diagnostics/actions/nslookup',
    body: {'host': host},
  );
  final raw = firstModem(response) ?? response;
  final addresses =
      raw['addresses'] ?? raw['result'] ?? raw['output'] ?? raw['data'];
  final server = pickString(raw, ['server', 'dns_server', 'nameserver']);
  return jsonResult({'host': host, 'server': server, 'addresses': addresses});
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
      schema: {'host': JsonSchema.string(description: hostParamDescription)},
      handler: withClient(client, _ping),
    ),
    Operation(
      name: 'traceroute',
      description:
          'Trace the network route from the router to a host (read-only '
          'diagnostic).',
      schema: {'host': JsonSchema.string(description: hostParamDescription)},
      handler: withClient(client, _traceroute),
    ),
    Operation(
      name: 'nslookup',
      description:
          'Resolve a hostname via the router\'s DNS (read-only diagnostic).',
      schema: {'host': JsonSchema.string(description: hostParamDescription)},
      handler: withClient(client, _nslookup),
    ),
  ];
}
