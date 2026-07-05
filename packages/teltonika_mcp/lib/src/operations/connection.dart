import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../model/interface_config.dart';
import '../model/wireless.dart';
import '../rutos/rest_client.dart';
import 'handler_support.dart';
import 'signal.dart' show firstModem;

const Set<String> _modes = {'nat', 'bridge', 'passthrough'};
const Set<String> _radios = {'2g', '5g', 'all'};

Future<CallToolResult> _connectionModeStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): /interfaces/config (mobile) — mode + passthrough MAC.
  final config = InterfaceConfig.fromJson(
    firstModem(await client.getJson('interfaces/config')) ??
        const <String, dynamic>{},
  );
  return jsonResult({'mode': config.mode, 'target_mac': config.passthroughMac});
}

Future<CallToolResult> _setConnectionMode(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  final mode = (args['mode'] as String?)?.trim().toLowerCase();
  if (mode == null || mode.isEmpty) {
    return actionableError(
      'The "mode" parameter is required for set-connection-mode.',
      suggestion: 'Use "nat", "bridge" or "passthrough".',
    );
  }
  if (!_modes.contains(mode)) {
    return actionableError(
      'Invalid mode "$mode".',
      suggestion: 'Use "nat", "bridge" or "passthrough".',
    );
  }
  final mac = (args['mac'] as String?)?.trim();
  if ((mode == 'bridge' || mode == 'passthrough') &&
      (mac == null || mac.isEmpty)) {
    return actionableError(
      'A target MAC is required for $mode mode.',
      suggestion:
          'Provide mac=<the downstream UniFi router WAN MAC> so the '
          'public IP is handed to it.',
    );
  }
  final body = <String, dynamic>{
    'mode': mode,
    if (mac != null && mac.isNotEmpty) 'mac': mac,
  };
  await client.putJson('interfaces/config/mobile', body: body); // TODO(verify)
  // Read back so the result reflects the device's actual new state (§8).
  return _connectionModeStatus(client, args);
}

Future<CallToolResult> _wifiStatus(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  // TODO(verify): /wireless/devices/status + /wireless/interfaces/config.
  final response = await client.getJson('wireless/status');
  final raw =
      response['data'] ??
      response['radios'] ??
      response['interfaces'] ??
      response['results'];
  final list = raw is List
      ? raw
      : (raw is Map ? raw.values.toList() : const <dynamic>[]);
  return jsonResult(WirelessStatus.fromList(list).toJson());
}

Future<CallToolResult> _setWifi(
  RutosRestClient client,
  Map<String, dynamic> args,
) async {
  final radio = (args['radio'] as String?)?.trim().toLowerCase();
  if (radio == null || radio.isEmpty) {
    return actionableError(
      'The "radio" parameter is required for set-wifi.',
      suggestion: 'Use "2g", "5g" or "all".',
    );
  }
  if (!_radios.contains(radio)) {
    return actionableError(
      'Invalid radio "$radio".',
      suggestion: 'Use "2g", "5g" or "all".',
    );
  }
  final enabled = args['enabled'] as bool?;
  final ssid = (args['ssid'] as String?)?.trim();
  final password = (args['password'] as String?)?.trim();
  if (enabled == null &&
      (ssid == null || ssid.isEmpty) &&
      (password == null || password.isEmpty)) {
    return actionableError(
      'Nothing to change for set-wifi.',
      suggestion: 'Provide "enabled", "ssid" and/or "password".',
    );
  }
  final body = <String, dynamic>{
    'radio': radio,
    'enabled': ?enabled,
    if (ssid != null && ssid.isNotEmpty) 'ssid': ssid,
    if (password != null && password.isNotEmpty) 'password': password,
  };
  await client.putJson('wireless/config', body: body); // TODO(verify)
  return jsonResult({
    'applied': {
      'radio': radio,
      'enabled': ?enabled,
      if (ssid != null && ssid.isNotEmpty) 'ssid': ssid,
      // Never echo the password back in the result.
      if (password != null && password.isNotEmpty) 'password': '***',
    },
  });
}

/// The connection mode (passthrough / bridge / NAT) & WiFi operation group
/// (design §2.1, §5.3). `set-connection-mode` is connection-affecting and
/// confirm-gated by the router.
List<Operation> connectionOperations(RutosRestClient? client) {
  return <Operation>[
    Operation(
      name: 'connection-mode-status',
      description: 'Show the current mobile connection mode.',
      handler: withClient(client, _connectionModeStatus),
    ),
    Operation(
      name: 'set-connection-mode',
      description:
          'Set the mobile connection mode (nat / bridge / passthrough).',
      disruptive: true,
      schema: {
        'mode': JsonSchema.string(
          description:
              'Mobile connection mode for set-connection-mode: '
              '"nat", "bridge" or "passthrough".',
        ),
        'mac': JsonSchema.string(
          description:
              'Target device MAC address that should receive the public IP '
              '(for set-connection-mode in bridge/passthrough mode) — '
              'typically the UniFi router WAN MAC.',
        ),
      },
      handler: withClient(client, _setConnectionMode),
    ),
    Operation(
      name: 'wifi-status',
      description: 'Show the WiFi radio and SSID status.',
      handler: withClient(client, _wifiStatus),
    ),
    Operation(
      name: 'set-wifi',
      description:
          'Enable, disable or reconfigure a WiFi radio. May drop WiFi client '
          'connectivity (disabling a radio or changing its SSID/password '
          'disconnects associated clients).',
      disruptive: true,
      schema: {
        'radio': JsonSchema.string(
          description:
              'WiFi radio to act on for set-wifi: "2g", "5g" or "all".',
        ),
        'enabled': JsonSchema.boolean(
          description:
              'Enable (true) or disable (false) the target (for set-wifi / '
              'set-ping-reboot).',
        ),
        'ssid': JsonSchema.string(
          description: 'WiFi SSID to set (for set-wifi).',
        ),
        'password': JsonSchema.string(
          description: 'WiFi password to set (for set-wifi).',
        ),
      },
      handler: withClient(client, _setWifi),
    ),
  ];
}
