import 'dart:convert';
import 'dart:io';

import 'package:teltonika_mcp/src/model/data_usage.dart';
import 'package:teltonika_mcp/src/model/device_status.dart';
import 'package:teltonika_mcp/src/model/failover_status.dart';
import 'package:teltonika_mcp/src/model/firmware_status.dart';
import 'package:teltonika_mcp/src/model/interface_config.dart';
import 'package:teltonika_mcp/src/model/modem_config.dart';
import 'package:teltonika_mcp/src/model/modem_status.dart';
import 'package:teltonika_mcp/src/model/wireless.dart';
import 'package:teltonika_mcp/src/signal_quality.dart';
import 'package:test/test.dart';

Object _fixture(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync());

Map<String, dynamic> _object(String name) =>
    _fixture(name) as Map<String, dynamic>;

void main() {
  group('SignalQuality', () {
    test('rates RSRP across the bands', () {
      expect(SignalQuality.rateRsrp(-80), SignalRating.excellent);
      expect(SignalQuality.rateRsrp(-100), SignalRating.good);
      expect(SignalQuality.rateRsrp(-110), SignalRating.fair);
      expect(SignalQuality.rateRsrp(-120), SignalRating.poor);
      expect(SignalQuality.rateRsrp(null), SignalRating.unknown);
    });

    test('rates SINR across the bands', () {
      expect(SignalQuality.rateSinr(25), SignalRating.excellent);
      expect(SignalQuality.rateSinr(15), SignalRating.good);
      expect(SignalQuality.rateSinr(5), SignalRating.fair);
      expect(SignalQuality.rateSinr(-2), SignalRating.poor);
    });

    test('rates RSRQ and RSSI', () {
      expect(SignalQuality.rateRsrq(-9), SignalRating.excellent);
      expect(SignalQuality.rateRsrq(-18), SignalRating.fair);
      expect(SignalQuality.rateRssi(-60), SignalRating.excellent);
      expect(SignalQuality.rateRssi(-90), SignalRating.poor);
    });
  });

  group('ModemStatus', () {
    test('parses metrics and identity from the fixture', () {
      final status = ModemStatus.fromJson(_object('modem_status'));
      expect(status.rsrp, -95);
      expect(status.rsrq, -11);
      expect(status.sinr, 15);
      expect(status.rssi, -67);
      expect(status.networkType, '4G (LTE)');
      expect(status.operatorName, 'Telia');
      expect(status.band, 'B3');
      expect(status.cellId, '1A2B3C');
    });

    test('derives quality ratings and a normalized map', () {
      final status = ModemStatus.fromJson(_object('modem_status'));
      expect(status.rsrpRating, SignalRating.good);
      expect(status.sinrRating, SignalRating.good);
      final json = status.toJson();
      expect((json['signal'] as Map)['rsrp'], {
        'value': -95,
        'unit': 'dBm',
        'rating': 'good',
      });
      expect((json['network'] as Map)['operator'], 'Telia');
    });

    test('tolerates numeric strings and missing fields', () {
      final status = ModemStatus.fromJson({'rsrp': '-101', 'operator': 'X'});
      expect(status.rsrp, -101);
      expect(status.rsrpRating, SignalRating.good);
      expect(status.sinr, isNull);
      expect(status.sinrRating, SignalRating.unknown);
    });
  });

  group('config + status models', () {
    test('ModemConfig parses band list and selection modes', () {
      final config = ModemConfig.fromJson(_object('modem_config'));
      expect(config.bandSelection, 'manual');
      expect(config.lockedBands, ['B3', 'B7']);
      expect(config.operatorCode, '24001');
    });

    test('InterfaceConfig parses the mode and passthrough MAC', () {
      final config = InterfaceConfig.fromJson(_object('interface_config'));
      expect(config.mode, 'passthrough');
      expect(config.passthroughMac, 'AA:BB:CC:DD:EE:FF');
    });

    test('WirelessStatus parses a list of radios', () {
      final wireless = WirelessStatus.fromList(
        _fixture('wireless') as List<dynamic>,
      );
      expect(wireless.radios, hasLength(2));
      expect(wireless.radios.first.band, '2g');
      expect(wireless.radios.first.enabled, isTrue);
      expect(wireless.radios.last.enabled, isFalse);
    });

    test('DataUsage sums sent and received bytes', () {
      final usage = DataUsage.fromJson(_object('data_usage'));
      expect(usage.sentBytes, 1048576);
      expect(usage.receivedBytes, 5242880);
      expect(usage.totalBytes, 6291456);
    });

    test('FailoverStatus parses state and uptime', () {
      final failover = FailoverStatus.fromJson(_object('failover_status'));
      expect(failover.state, 'online');
      expect(failover.uptimeSeconds, 86400);
    });

    test('DeviceStatus parses identity and uptime', () {
      final device = DeviceStatus.fromJson(_object('device_status'));
      expect(device.model, 'TCR100');
      expect(device.firmware, 'TCR1_R_00.07.06.3');
      expect(device.uptimeSeconds, 123456);
    });

    test('FirmwareStatus reports an available update', () {
      final firmware = FirmwareStatus.fromJson(_object('firmware_status'));
      expect(firmware.updateAvailable, isTrue);
      expect(firmware.available, 'TCR1_R_00.07.07.1');
    });

    test('FirmwareStatus infers update availability from versions', () {
      final firmware = FirmwareStatus.fromJson({
        'version': '1.0',
        'available': '1.1',
      });
      expect(firmware.updateAvailable, isTrue);
      final current = FirmwareStatus.fromJson({
        'version': '1.1',
        'available': '1.1',
      });
      expect(current.updateAvailable, isFalse);
    });
  });
}
