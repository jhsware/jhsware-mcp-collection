import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../model/modem_status.dart';
import '../rutos/rest_client.dart';
import 'handler_support.dart';

/// Extracts the first modem object from a `/modems/status` payload.
///
/// Tolerates a `{data: [...]}` envelope, a map keyed by modem id, or a single
/// modem object. TODO(verify): confirm the envelope shape on the live device.
Map<String, dynamic>? firstModem(Map<String, dynamic> response) {
  final data = response['data'] ?? response['modems'] ?? response;
  if (data is List) {
    for (final item in data) {
      if (item is Map<String, dynamic>) return item;
    }
    return null;
  }
  if (data is Map<String, dynamic>) {
    final looksKeyed =
        data.values.isNotEmpty && data.values.every((value) => value is Map);
    if (looksKeyed) {
      final first = data.values.first;
      return first is Map<String, dynamic> ? first : null;
    }
    return data;
  }
  return null;
}

Future<CallToolResult> _signalStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): /modems/status path + envelope.
  final modem = firstModem(await client.getJson('modems/status'));
  if (modem == null) {
    return actionableError(
      'No modem was found in the status response.',
      suggestion: 'Confirm the /modems/status endpoint and shape for this '
          'firmware.',
    );
  }
  return jsonResult(ModemStatus.fromJson(modem).toJson());
}

Future<CallToolResult> _signalSample(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  final requested = (args['samples'] as num?)?.toInt() ?? 5;
  final intervalMs = (args['interval_ms'] as num?)?.toInt() ?? 1000;
  final count = requested.clamp(1, 60);
  final interval = Duration(milliseconds: intervalMs.clamp(0, 10000));

  final series = <Map<String, dynamic>>[];
  final rsrp = <num>[];
  final rsrq = <num>[];
  final sinr = <num>[];
  final rssi = <num>[];

  for (var i = 0; i < count; i++) {
    final modem = firstModem(await client.getJson('modems/status'));
    if (modem != null) {
      final status = ModemStatus.fromJson(modem);
      if (status.rsrp != null) rsrp.add(status.rsrp!);
      if (status.rsrq != null) rsrq.add(status.rsrq!);
      if (status.sinr != null) sinr.add(status.sinr!);
      if (status.rssi != null) rssi.add(status.rssi!);
      series.add({
        'index': i,
        'rsrp': status.rsrp,
        'rsrq': status.rsrq,
        'sinr': status.sinr,
        'rssi': status.rssi,
      });
    }
    if (i < count - 1 && interval > Duration.zero) {
      await Future<void>.delayed(interval);
    }
  }

  return jsonResult({
    'requested_samples': count,
    'collected_samples': series.length,
    'interval_ms': interval.inMilliseconds,
    'series': series,
    'summary': {
      'rsrp': _stats(rsrp),
      'rsrq': _stats(rsrq),
      'sinr': _stats(sinr),
      'rssi': _stats(rssi),
    },
  });
}

Map<String, dynamic>? _stats(List<num> values) {
  if (values.isEmpty) return null;
  var min = values.first;
  var max = values.first;
  var sum = 0.0;
  for (final value in values) {
    if (value < min) min = value;
    if (value > max) max = value;
    sum += value;
  }
  return {'min': min, 'max': max, 'avg': sum / values.length};
}

Future<CallToolResult> _servingCell(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): serving-cell fields live on /modems/{id}/status.
  final modem = firstModem(await client.getJson('modems/status'));
  if (modem == null) {
    return actionableError(
      'No modem was found in the status response.',
      suggestion: 'Confirm the /modems/{id}/status endpoint for this firmware.',
    );
  }
  final status = ModemStatus.fromJson(modem);
  return jsonResult({
    'modem_id': status.modemId,
    'cell_id': status.cellId,
    'band': status.band,
    'network_type': status.networkType,
    'operator': status.operatorName,
    'operator_state': status.operatorState,
  });
}

/// The signal & antenna tuning operation group (design §5.1).
List<Operation> signalOperations(RutosRestClient? client) {
  return <Operation>[
    Operation(
      name: 'signal-status',
      description: 'Show the current LTE signal metrics (RSRP/RSRQ/SINR).',
      handler: withClient(client, _signalStatus),
    ),
    Operation(
      name: 'signal-sample',
      description:
          'Sample signal metrics repeatedly to help aim the external antenna.',
      schema: {
        'samples': JsonSchema.integer(
          description:
              'Number of signal samples to take (for signal-sample). '
              'Default: 5.',
        ),
        'interval_ms': JsonSchema.integer(
          description:
              'Delay between samples in milliseconds (for signal-sample). '
              'Default: 1000.',
        ),
      },
      handler: withClient(client, _signalSample),
    ),
    Operation(
      name: 'serving-cell',
      description: 'Show the current serving cell / tower details.',
      handler: withClient(client, _servingCell),
    ),
  ];
}
