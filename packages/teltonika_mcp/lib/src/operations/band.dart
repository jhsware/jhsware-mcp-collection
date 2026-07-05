import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../model/modem_config.dart';
import '../model/modem_status.dart';
import '../model/parsing.dart';
import '../rutos/rest_client.dart';
import 'handler_support.dart';
import 'signal.dart' show firstModem;

Future<CallToolResult> _bandStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // The active band is read from the confirmed GET /modems/status. Band lock /
  // operator SELECTION is part of the per-SIM configuration on RutOS, exposed
  // at the confirmed GET /sim_cards/config (the earlier guess /modems/config
  // does not exist on the TCR100 and returned HTTP 501).
  // TODO(verify): the exact band/operator field names within sim_cards/config.
  Map<String, dynamic>? configJson;
  String? note;
  try {
    configJson = firstModem(await client.getJson('sim_cards/config'));
  } on HttpFailure catch (failure) {
    if (failure.statusCode == 501 || failure.statusCode == 404) {
      note =
          'sim_cards/config is unavailable on this firmware '
          '(HTTP ${failure.statusCode}); band selection/lock is unavailable.';
    } else {
      rethrow;
    }
  }
  final config = ModemConfig.fromJson(configJson ?? const <String, dynamic>{});
  final status = ModemStatus.fromJson(
    firstModem(await client.getJson('modems/status')) ??
        const <String, dynamic>{},
  );
  return jsonResult({
    'band_selection': config.bandSelection,
    'locked_bands': config.lockedBands,
    'active_band': status.band,
    'note': ?note,
  });
}

/// Parses & validates a `bands` argument.
///
/// Returns null for `"auto"` (clear the lock) or a normalized band list
/// (`["B3","B7"]`). Throws [FormatException] on invalid input.
List<String>? parseBands(String input) {
  if (input.toLowerCase() == 'auto') return null;
  final tokens = input
      .split(',')
      .map((token) => token.trim())
      .where((token) => token.isNotEmpty)
      .toList();
  if (tokens.isEmpty) throw const FormatException('no bands provided');
  final pattern = RegExp(r'^B?(\d{1,3})$', caseSensitive: false);
  final bands = <String>[];
  for (final token in tokens) {
    final match = pattern.firstMatch(token);
    if (match == null) throw FormatException('invalid band "$token"');
    bands.add('B${match.group(1)}');
  }
  return bands;
}

Future<CallToolResult> _setBand(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  final input = (args['bands'] as String?)?.trim();
  if (input == null || input.isEmpty) {
    return actionableError(
      'The "bands" parameter is required for set-band.',
      suggestion:
          'Provide a list like "B3,B7,B20", or "auto" to clear the '
          'lock.',
    );
  }
  final List<String>? bands;
  try {
    bands = parseBands(input);
  } on FormatException catch (failure) {
    return actionableError(
      'Invalid bands value: ${failure.message}.',
      suggestion: 'Use comma-separated LTE bands like "B3,B7,B20", or "auto".',
    );
  }
  final body = bands == null
      ? <String, dynamic>{'band_selection': 'auto'}
      : <String, dynamic>{'band_selection': 'manual', 'bands': bands};
  // Band lock is per-SIM config on RutOS: PUT /sim_cards/config (the earlier
  // guess /modems/config does not exist). TODO(verify): request-body field
  // names for band selection on this firmware.
  await client.putJson('sim_cards/config', body: body);
  // Read back so the result reflects the device's actual new state (§8).
  return _bandStatus(client, args);
}

Future<CallToolResult> _scanOperators(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // Confirmed against the TCR100 API reference (7.14.3 / v1.6.3):
  //   GET /modems/scan/status → last operator-scan values for all modems.
  // (The earlier guess /modems/network/operators does not exist.) Triggering a
  // fresh scan is POST /modems/{id}/actions/scan_network, which needs a modem
  // id and briefly drops the connection; this read returns the latest results.
  final response = await client.getJson('modems/scan/status');
  var raw = response['data'] ?? response['operators'] ?? response['results'];
  // The multi-modem shape may nest the operator list under the first modem.
  if (raw is Map) {
    final modem = firstModem(response);
    raw = modem?['operators'] ?? modem?['scanlist'] ?? modem?['results'] ?? raw;
  }
  final operators = <Map<String, dynamic>>[];
  if (raw is List) {
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        operators.add({
          'name': item['name'] ?? item['operator'] ?? item['longname'],
          'code': (item['code'] ?? item['plmn'] ?? item['numeric'])?.toString(),
          'status': item['status'] ?? item['state'],
        });
      }
    }
  }
  return jsonResult({'operators': operators});
}

Future<CallToolResult> _setOperator(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  final code = (args['operator_code'] as String?)?.trim();
  if (code == null || code.isEmpty) {
    return actionableError(
      'The "operator_code" parameter is required for set-operator.',
      suggestion: 'Provide a PLMN code (MCC+MNC, e.g. "24001") or "auto".',
    );
  }
  final body = code.toLowerCase() == 'auto'
      ? <String, dynamic>{'operator_selection': 'auto'}
      : <String, dynamic>{
          'operator_selection': 'manual',
          'operator_code': code,
        };
  // Operator selection is per-SIM config: PUT /sim_cards/config (the earlier
  // guess /modems/config does not exist). TODO(verify): request-body field
  // names for operator selection on this firmware.
  await client.putJson('sim_cards/config', body: body);
  final config = ModemConfig.fromJson(
    firstModem(await client.getJson('sim_cards/config')) ??
        const <String, dynamic>{},
  );
  return jsonResult({
    'operator_selection': config.operatorSelection,
    'operator_code': config.operatorCode,
  });
}

Future<CallToolResult> _simStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // Confirmed against the TCR100 API reference (7.14.3 / v1.6.3):
  //   GET /sim_cards/status → per-SIM state.
  final sim =
      firstModem(await client.getJson('sim_cards/status')) ??
      const <String, dynamic>{};
  // Redact the ICCID in line with the identifier-redaction used by
  // modem-status.
  final hasIccid = pickString(sim, ['iccid', 'sim_id']) != null;
  return jsonResult({
    'state': pickString(sim, ['state', 'status', 'sim_state']),
    'active': pickBool(sim, ['active', 'selected', 'in_use', 'primary']),
    'slot': pickString(sim, ['slot', 'sim', 'position', 'sim_slot']),
    'operator': pickString(sim, ['operator', 'network', 'operator_name']),
    'pin_state': pickString(sim, ['pin_state', 'pin_status']),
    'iccid': hasIccid ? '***' : null,
  });
}

/// The band & operator control operation group (design §5.2).
///
/// All mutations are connection-affecting and are confirm-gated by the router.
List<Operation> bandOperations(RutosRestClient? client) {
  return <Operation>[
    Operation(
      name: 'band-status',
      description: 'Show the active LTE bands and any current band lock.',
      handler: withClient(client, _bandStatus),
    ),
    Operation(
      name: 'sim-status',
      description:
          'Show SIM card state (slot, active SIM, operator, PIN state). '
          'The ICCID is redacted.',
      handler: withClient(client, _simStatus),
    ),
    Operation(
      name: 'set-band',
      description: 'Lock the modem to specific LTE bands.',
      disruptive: true,
      schema: {
        'bands': JsonSchema.string(
          description:
              'Comma-separated list of LTE bands to lock to (for set-band), '
              'e.g. "B3,B7,B20". Use "auto" to clear the lock.',
        ),
      },
      handler: withClient(client, _setBand),
    ),
    Operation(
      name: 'scan-operators',
      description:
          'Scan for available mobile operators (briefly drops the connection).',
      disruptive: true,
      handler: withClient(client, _scanOperators),
    ),
    Operation(
      name: 'set-operator',
      description: 'Select a mobile operator by PLMN code.',
      disruptive: true,
      schema: {
        'operator_code': JsonSchema.string(
          description:
              'PLMN / operator numeric code (MCC+MNC) to select for '
              'set-operator. Use "auto" for automatic selection.',
        ),
      },
      handler: withClient(client, _setOperator),
    ),
  ];
}
