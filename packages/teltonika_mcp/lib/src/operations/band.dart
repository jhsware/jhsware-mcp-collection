import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../model/modem_config.dart';
import '../model/modem_status.dart';
import '../rutos/rest_client.dart';
import 'handler_support.dart';
import 'signal.dart' show firstModem;

Future<CallToolResult> _bandStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): /modems/{id}/config + /modems/{id}/status.
  // Live TCR100: GET modems/config returned HTTP 501 (route not implemented
  // on that firmware). Degrade to the modem status alone instead of failing
  // the whole operation — the active band is still a useful read-back.
  Map<String, dynamic>? configJson;
  String? note;
  try {
    configJson = firstModem(await client.getJson('modems/config'));
  } on HttpFailure catch (failure) {
    if (failure.statusCode == 501 || failure.statusCode == 404) {
      note = 'modems/config is not implemented on this firmware '
          '(HTTP ${failure.statusCode}); band selection/lock is unavailable.';
    } else {
      rethrow;
    }
  }
  final config = ModemConfig.fromJson(configJson ?? const <String, dynamic>{});
  final status = ModemStatus.fromJson(
      firstModem(await client.getJson('modems/status')) ??
          const <String, dynamic>{});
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
      suggestion: 'Provide a list like "B3,B7,B20", or "auto" to clear the '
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
  await client.putJson('modems/config', body: body); // TODO(verify)
  // Read back so the result reflects the device's actual new state (§8).
  return _bandStatus(client, args);
}

Future<CallToolResult> _scanOperators(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): /modems/{id}/network/operators — drops the connection.
  final response = await client.getJson('modems/network/operators');
  final raw = response['data'] ?? response['operators'] ?? response['results'];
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
      : <String, dynamic>{'operator_selection': 'manual', 'operator_code': code};
  await client.putJson('modems/config', body: body); // TODO(verify)
  final config = ModemConfig.fromJson(
      firstModem(await client.getJson('modems/config')) ??
          const <String, dynamic>{});
  return jsonResult({
    'operator_selection': config.operatorSelection,
    'operator_code': config.operatorCode,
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
