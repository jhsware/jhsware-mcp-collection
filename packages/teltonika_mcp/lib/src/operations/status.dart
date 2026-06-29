import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../model/antenna_status.dart';
import '../model/modem_detail_status.dart';
import '../model/uplink_status.dart';
import '../rutos/rest_client.dart';
import 'handler_support.dart';
import 'signal.dart';

Future<CallToolResult> _modemStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): /modems/status path + envelope.
  final modem = firstModem(await client.getJson('modems/status'));
  if (modem == null) {
    return actionableError(
      'No modem was found in the status response.',
      suggestion:
          'Confirm the /modems/status endpoint and shape for this firmware.',
    );
  }
  return jsonResult(ModemDetailStatus.fromJson(modem).toJson());
}

Future<CallToolResult> _antennaStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): per-antenna RSRP fields live on /modems/status.
  final modem = firstModem(await client.getJson('modems/status'));
  if (modem == null) {
    return actionableError(
      'No modem was found in the status response.',
      suggestion:
          'Confirm the /modems/status endpoint and shape for this firmware.',
    );
  }
  return jsonResult(AntennaStatus.fromJson(modem).toJson());
}

Future<CallToolResult> _uplinkStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): /interfaces/status (or /internet/status) path + envelope.
  final response = await client.getJson('interfaces/status');
  final object = firstModem(response) ?? response;
  return jsonResult(UplinkStatus.fromJson(object).toJson());
}

/// The verification / read-back status group (design §5.7).
///
/// Three read-only operations whose purpose is to let an LLM confirm the effect
/// of a disruptive change: `modem-status` (after `set-operator`/`set-band`),
/// `antenna-status` (external-antenna aim/connection) and `uplink-status`
/// (after `set-connection-mode`/`reboot`).
List<Operation> statusOperations(RutosRestClient? client) {
  return <Operation>[
    Operation(
      name: 'modem-status',
      description:
          'Show focused modem registration / SIM / data-session state — the '
          'read-back to verify set-operator/set-band. Identifiers are redacted.',
      handler: withClient(client, _modemStatus),
    ),
    Operation(
      name: 'antenna-status',
      description:
          'Show per-antenna signal (main/aux RSRP + balance, with ratings) to '
          'verify the external antenna; falls back to overall metrics.',
      handler: withClient(client, _antennaStatus),
    ),
    Operation(
      name: 'uplink-status',
      description:
          'Show WAN/uplink delivery (interface, IP, gateway, DNS, uptime) — the '
          'read-back to verify set-connection-mode / reboot.',
      handler: withClient(client, _uplinkStatus),
    ),
  ];
}
