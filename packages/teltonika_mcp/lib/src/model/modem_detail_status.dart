import 'package:mcp_core/mcp_core.dart';

import 'parsing.dart';

/// Focused modem registration / SIM / data-session status.
///
/// Distinct from `signal-status` (RF metrics): this is the read-back an LLM
/// needs to confirm a `set-operator` / `set-band` change took effect.
/// Identifiers (IMEI/ICCID/IMSI) are redacted in [toJson] via mcp_core's
/// [redact] so they never reach tool output.
///
/// TODO(verify): confirm field names against a live TCR100 `/modems/status`
/// payload for the installed firmware (design §5.7).
class ModemDetailStatus {
  /// Creates a [ModemDetailStatus].
  ModemDetailStatus({
    this.simState,
    this.registration,
    this.connectionState,
    this.networkType,
    this.operatorName,
    this.operatorState,
    this.apn,
    this.wanIp,
    this.dataSessionUptimeSeconds,
    this.imei,
    this.iccid,
    this.imsi,
  });

  /// Parses a single modem object.
  factory ModemDetailStatus.fromJson(Map<String, dynamic> json) {
    return ModemDetailStatus(
      simState: pickString(json, [
        'sim_state',
        'simstate',
        'sim',
        'sim_status',
      ]),
      registration: pickString(json, [
        'registration',
        'reg',
        'regstate',
        'netstate',
        'net_state',
      ]),
      connectionState: pickString(json, [
        'connstate',
        'connection_state',
        'state',
      ]),
      networkType: pickString(json, [
        'conntype',
        'network_type',
        'nettype',
        'service',
      ]),
      operatorName: pickString(json, ['operator', 'opname', 'network']),
      operatorState: pickString(json, ['opstate', 'operator_state', 'reg']),
      apn: pickString(json, ['apn', 'access_point', 'apn_name']),
      wanIp: pickString(json, ['wan_ip', 'ipaddr', 'ip', 'ipv4', 'address']),
      dataSessionUptimeSeconds: pickInt(json, [
        'session_uptime',
        'conn_uptime',
        'uptime',
        'data_uptime',
      ]),
      imei: pickString(json, ['imei', 'IMEI']),
      iccid: pickString(json, ['iccid', 'ICCID', 'sim_iccid']),
      imsi: pickString(json, ['imsi', 'IMSI']),
    );
  }

  /// SIM state (e.g. inserted / ready / pin-required).
  final String? simState;

  /// Network registration state.
  final String? registration;

  /// Mobile connection state.
  final String? connectionState;

  /// Network type (e.g. "4G (LTE)").
  final String? networkType;

  /// Operator / network name.
  final String? operatorName;

  /// Operator registration state.
  final String? operatorState;

  /// Active APN.
  final String? apn;

  /// Assigned WAN IP for the mobile session.
  final String? wanIp;

  /// Data-session uptime in seconds.
  final int? dataSessionUptimeSeconds;

  /// Modem IMEI (redacted in output).
  final String? imei;

  /// SIM ICCID (redacted in output).
  final String? iccid;

  /// Subscriber IMSI (redacted in output).
  final String? imsi;

  /// A normalized map for tool output; identifiers are redacted.
  Map<String, dynamic> toJson() => {
    'sim_state': simState,
    'registration': registration,
    'connection_state': connectionState,
    'network': {
      'type': networkType,
      'operator': operatorName,
      'operator_state': operatorState,
      'apn': apn,
    },
    'wan_ip': wanIp,
    'data_session_uptime_seconds': dataSessionUptimeSeconds,
    'identifiers': {
      'imei': redact(imei),
      'iccid': redact(iccid),
      'imsi': redact(imsi),
    },
  };
}
