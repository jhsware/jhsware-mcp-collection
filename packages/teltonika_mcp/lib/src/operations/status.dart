import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../model/antenna_status.dart';
import '../model/modem_detail_status.dart';
import '../model/parsing.dart';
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

/// Selects the WAN/uplink entry from an `interfaces/status`-style payload.
///
/// The response may be a bare object, a `{data: [...]}` list of every network
/// interface, or a map keyed by interface name. Taking the first entry is
/// wrong — on a live TCR100 the list starts with LAN-side bridges, which made
/// `uplink-status` report the `guest` bridge (down, no WAN IP) while the
/// mobile uplink was up. Candidates are scored and the most WAN-like, up
/// interface wins; a single candidate is returned as-is.
Map<String, dynamic>? selectUplinkInterface(Map<String, dynamic> response) {
  final data = response['data'] ?? response['interfaces'] ?? response;
  final candidates = <Map<String, dynamic>>[];
  if (data is List) {
    candidates.addAll(data.whereType<Map<String, dynamic>>());
  } else if (data is Map<String, dynamic>) {
    final keyed =
        data.values.isNotEmpty && data.values.every((value) => value is Map);
    if (keyed) {
      // Keyed by interface name: keep the key as a `name` fallback field.
      data.forEach((name, value) {
        candidates.add(<String, dynamic>{
          'name': name,
          ...(value as Map).cast<String, dynamic>(),
        });
      });
    } else {
      candidates.add(data);
    }
  }
  if (candidates.isEmpty) return null;
  if (candidates.length == 1) return candidates.first;

  Map<String, dynamic>? best;
  var bestScore = -0x7fffffff;
  for (final candidate in candidates) {
    final score = _uplinkScore(candidate);
    if (score > bestScore) {
      best = candidate;
      bestScore = score;
    }
  }
  return best;
}

/// Scores how likely [json] is to be the WAN/uplink interface.
int _uplinkScore(Map<String, dynamic> json) {
  final name =
      (pickString(json, [
                'interface',
                'name',
                'ifname',
                'l3_device',
                'device',
              ]) ??
              '')
          .toLowerCase();
  final area = (pickString(json, ['area_type', 'zone']) ?? '').toLowerCase();
  final state =
      (pickString(json, [
                'status',
                'state',
                'connection_state',
                'conn_state',
              ]) ??
              '')
          .toLowerCase();
  final up =
      pickBool(json, ['up', 'connected', 'online']) ??
      (state == 'connected' || state == 'up' || state == 'online');
  var score = 0;
  if (area.contains('wan')) score += 8;
  if (name.startsWith('mob') || name.contains('wan')) score += 4;
  if (up) score += 2;
  if (pickString(json, ['wan_ip', 'ipaddr', 'ip', 'ipv4', 'address']) != null) {
    score += 1;
  }
  if (pickString(json, ['gateway', 'gw', 'nexthop']) != null) score += 1;
  // LAN-side interfaces must never beat a plausible WAN candidate.
  if (name.contains('guest') ||
      name.startsWith('lan') ||
      name.startsWith('br-')) {
    score -= 8;
  }
  return score;
}

Future<CallToolResult> _uplinkStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): /interfaces/status (or /internet/status) path + envelope.
  final response = await client.getJson('interfaces/status');
  final object = selectUplinkInterface(response) ?? response;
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
