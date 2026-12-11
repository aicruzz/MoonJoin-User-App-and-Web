// P3a: the `realtime` block of GET /api/v1/config (backend RealtimeClientConfig).
// Present, absent, malformed, flag off, an old cached config without the block, and
// the additional-charge fields (uncommitted owner work in the same model) unaffected.

import 'package:flutter_test/flutter_test.dart';
import 'package:moonjoin/common/models/config_model.dart';
import 'package:moonjoin/common/models/realtime_config_model.dart';

Map<String, dynamic> _production({bool enabled = false, Object? key = 'moonjoin-public-key'}) => <String, dynamic>{
  'rider_location_enabled': enabled,
  'host': 'admin.moonjoin.com',
  'port': 443,
  'scheme': 'wss',
  'key': key,
};

/// The smallest config JSON ConfigModel.fromJson accepts (it dereferences these).
Map<String, dynamic> _baseConfig() => <String, dynamic>{
  'additional_charge': 50,
  'additional_charge_status': 1,
  'additional_charge_name': 'Service charge',
  'additional_charge_type': 'percentage',
  'additional_charge_percentage': 2.5,
  'additional_charge_min_amount': 100,
  'additional_charge_max_amount': 1000,
  'websocket_status': 0,
  'websocket_url': '',
};

void main() {
  group('RealtimeConfigModel.tryParse', () {
    test('production block (flag off) parses and is not usable', () {
      final RealtimeConfigModel config = RealtimeConfigModel.tryParse(_production())!;
      expect(config.riderLocationEnabled, isFalse);
      expect(config.host, 'admin.moonjoin.com');
      expect(config.port, 443);
      expect(config.scheme, 'wss');
      expect(config.key, 'moonjoin-public-key');
      expect(config.isRiderLocationUsable, isFalse);
    });

    test('flag on with a complete secure endpoint is usable', () {
      expect(RealtimeConfigModel.tryParse(_production(enabled: true))!.isRiderLocationUsable, isTrue);
    });

    test('absent or non-object block is null', () {
      expect(RealtimeConfigModel.tryParse(null), isNull);
      expect(RealtimeConfigModel.tryParse('wss://admin.moonjoin.com'), isNull);
      expect(RealtimeConfigModel.tryParse(<dynamic>[1, 2]), isNull);
      expect(RealtimeConfigModel.tryParse(42), isNull);
    });

    test('backend null key (no production credentials yet) is not usable', () {
      expect(RealtimeConfigModel.tryParse(_production(enabled: true, key: null))!.isRiderLocationUsable, isFalse);
      expect(RealtimeConfigModel.tryParse(_production(enabled: true, key: '   '))!.isRiderLocationUsable, isFalse);
    });

    test('insecure or malformed values never produce a usable endpoint (no fallback)', () {
      final List<Map<String, dynamic>> bad = <Map<String, dynamic>>[
        <String, dynamic>{..._production(enabled: true), 'scheme': 'ws'},
        <String, dynamic>{..._production(enabled: true), 'scheme': 'http'},
        <String, dynamic>{..._production(enabled: true), 'scheme': null},
        <String, dynamic>{..._production(enabled: true), 'port': 0},
        <String, dynamic>{..._production(enabled: true), 'port': 70000},
        <String, dynamic>{..._production(enabled: true), 'port': 'abc'},
        <String, dynamic>{..._production(enabled: true), 'port': null},
        <String, dynamic>{..._production(enabled: true), 'host': 'wss://admin.moonjoin.com'},
        <String, dynamic>{..._production(enabled: true), 'host': 'admin.moonjoin.com:6001'},
        <String, dynamic>{..._production(enabled: true), 'host': 'admin.moonjoin.com/app'},
        <String, dynamic>{..._production(enabled: true), 'host': ''},
        <String, dynamic>{..._production(enabled: true), 'host': 123},
        <String, dynamic>{..._production(enabled: true), 'key': 7},
      ];
      for (final Map<String, dynamic> json in bad) {
        expect(RealtimeConfigModel.tryParse(json)!.isRiderLocationUsable, isFalse, reason: '$json');
      }
    });

    test('only a JSON true (or 1) enables the feature', () {
      for (final Object? value in <Object?>['true', 'yes', 0, null, 'false', <String, dynamic>{}]) {
        final RealtimeConfigModel config = RealtimeConfigModel.tryParse(<String, dynamic>{..._production(), 'rider_location_enabled': value})!;
        expect(config.riderLocationEnabled, isFalse, reason: '$value');
      }
      expect(RealtimeConfigModel.tryParse(<String, dynamic>{..._production(), 'rider_location_enabled': 1})!.riderLocationEnabled, isTrue);
    });

    test('a numeric-string port and upper-case host/scheme are normalized', () {
      final RealtimeConfigModel config = RealtimeConfigModel.tryParse(<String, dynamic>{
        ..._production(enabled: true), 'port': '443', 'host': ' Admin.MoonJoin.com ', 'scheme': 'WSS',
      })!;
      expect(config.port, 443);
      expect(config.host, 'admin.moonjoin.com');
      expect(config.scheme, 'wss');
      expect(config.isRiderLocationUsable, isTrue);
    });
  });

  group('ConfigModel.realtime', () {
    test('block present', () {
      final ConfigModel model = ConfigModel.fromJson(<String, dynamic>{..._baseConfig(), 'realtime': _production(enabled: true)});
      expect(model.realtime, isNotNull);
      expect(model.realtime!.isRiderLocationUsable, isTrue);
    });

    test('old cached config without the block: realtime null, legacy websocket off', () {
      final ConfigModel model = ConfigModel.fromJson(_baseConfig());
      expect(model.realtime, isNull);
      expect(model.websocketEnabled, isFalse);
    });

    test('malformed block does not break the rest of the config', () {
      final ConfigModel model = ConfigModel.fromJson(<String, dynamic>{..._baseConfig(), 'realtime': 'garbage'});
      expect(model.realtime, isNull);
      expect(model.additionalChargeName, 'Service charge');
    });

    test('round trip through toJson keeps the block; absent stays absent', () {
      final ConfigModel withBlock = ConfigModel.fromJson(<String, dynamic>{..._baseConfig(), 'realtime': _production(enabled: true)});
      final ConfigModel again = ConfigModel.fromJson(withBlock.toJson());
      expect(again.realtime!.isRiderLocationUsable, isTrue);
      expect(again.realtime!.key, 'moonjoin-public-key');
      expect(ConfigModel.fromJson(_baseConfig()).toJson().containsKey('realtime'), isFalse);
    });

    test('every other field (incl. additional-charge) is untouched by the realtime block', () {
      // Field-agnostic: parsing with and without the block yields the same model apart
      // from `realtime`, so no existing or in-progress field can be affected by P3a.
      final Map<String, dynamic> without = ConfigModel.fromJson(_baseConfig()).toJson();
      final Map<String, dynamic> withBlock = ConfigModel.fromJson(<String, dynamic>{..._baseConfig(), 'realtime': _production()}).toJson()
        ..remove('realtime');
      expect(withBlock, equals(without));
      final ConfigModel model = ConfigModel.fromJson(<String, dynamic>{..._baseConfig(), 'realtime': _production()});
      expect(model.additionalChargeStatus, isTrue);
      expect(model.additionalChargeName, 'Service charge');
      expect(model.additionCharge, 50);
    });
  });
}
