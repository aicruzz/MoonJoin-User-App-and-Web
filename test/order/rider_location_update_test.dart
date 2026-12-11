// P3a: `rider.location` payload parsing and ordering (backend RiderLocationUpdated:
// order_id, latitude, longitude, recorded_at; second precision; no sequence field).

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonjoin/features/order/realtime/rider_location_update.dart';

Map<String, dynamic> _payload({Object? orderId = 100045, Object? lat = 6.5244, Object? lng = 3.3792, Object? at = '2026-12-11T10:15:30+01:00'}) =>
    <String, dynamic>{'order_id': orderId, 'latitude': lat, 'longitude': lng, 'recorded_at': at};

RiderLocationUpdate _u(String at, {double lat = 6.5, double lng = 3.3}) =>
    RiderLocationUpdate.tryParse(_payload(lat: lat, lng: lng, at: at), expectedOrderId: 100045)!;

void main() {
  group('RiderLocationUpdate.tryParse', () {
    test('valid payload as a JSON String (as Reverb delivers it)', () {
      final RiderLocationUpdate? u = RiderLocationUpdate.tryParse(jsonEncode(_payload()), expectedOrderId: 100045);
      expect(u, isNotNull);
      expect(u!.orderId, 100045);
      expect(u.latitude, 6.5244);
      expect(u.longitude, 3.3792);
      expect(u.recordedAt, DateTime.utc(2026, 12, 11, 9, 15, 30), reason: 'offset honoured, stored as UTC');
    });

    test('valid payload as a Map', () {
      expect(RiderLocationUpdate.tryParse(_payload(), expectedOrderId: 100045), isNotNull);
    });

    test('integral coordinates (PHP float 6.0 decoded as int) are accepted', () {
      expect(RiderLocationUpdate.tryParse(_payload(lat: 6, lng: 3), expectedOrderId: 100045)!.latitude, 6.0);
    });

    test('malformed payloads return null and never throw', () {
      final List<Object?> malformed = <Object?>[
        null, '', 'not json', '{"order_id":', '[1,2,3]', 42, <dynamic>[], true,
        jsonEncode(<String, dynamic>{}),
        _payload(orderId: null), _payload(orderId: 'abc'), _payload(orderId: 1.5),
        _payload(lat: null), _payload(lng: 'east'), _payload(lat: <String, dynamic>{}),
        _payload(lat: double.nan), _payload(lng: double.infinity),
        _payload(at: null), _payload(at: 12345), _payload(at: 'yesterday'), _payload(at: '2026-13-45T99:99:99+01:00'),
        _payload(at: '2026-02-30T10:00:00+01:00'), _payload(at: '2026-04-31T10:00:00Z'), _payload(at: '2026-12-11T24:00:00Z'),
        _payload(at: '2026-12-11T10:60:00Z'), _payload(at: '2026-12-11T10:00:60Z'), _payload(at: '2026-12-11T10:00:00+25:00'),
      ];
      for (final Object? data in malformed) {
        expect(RiderLocationUpdate.tryParse(data, expectedOrderId: 100045), isNull, reason: '$data');
      }
    });

    test('a timestamp without a timezone offset is rejected (ambiguous instant)', () {
      expect(RiderLocationUpdate.tryParse(_payload(at: '2026-12-11T10:15:30'), expectedOrderId: 100045), isNull);
      expect(RiderLocationUpdate.tryParse(_payload(at: '2026-12-11T09:15:30Z'), expectedOrderId: 100045), isNotNull);
      expect(RiderLocationUpdate.tryParse(_payload(at: '2026-12-11T10:15:30.123456+01:00'), expectedOrderId: 100045), isNotNull);
    });

    test('another order is rejected', () {
      expect(RiderLocationUpdate.tryParse(_payload(orderId: 100046), expectedOrderId: 100045), isNull);
      expect(RiderLocationUpdate.tryParse(_payload(orderId: '100045'), expectedOrderId: 100045), isNotNull);
    });

    test('coordinates outside the valid ranges are rejected; the bounds are accepted', () {
      for (final List<double> c in <List<double>>[<double>[90.0001, 0], <double>[-90.0001, 0], <double>[0, 180.0001], <double>[0, -180.0001]]) {
        expect(RiderLocationUpdate.tryParse(_payload(lat: c[0], lng: c[1]), expectedOrderId: 100045), isNull, reason: '$c');
      }
      for (final List<double> c in <List<double>>[<double>[90, 180], <double>[-90, -180], <double>[0, 0]]) {
        expect(RiderLocationUpdate.tryParse(_payload(lat: c[0], lng: c[1]), expectedOrderId: 100045), isNotNull, reason: '$c');
      }
    });
  });

  group('RiderLocationTracker ordering', () {
    test('first event accepted; newer accepted; older dropped', () {
      final RiderLocationTracker t = RiderLocationTracker();
      expect(t.offer(_u('2026-12-11T10:00:10+01:00')), isTrue);
      expect(t.offer(_u('2026-12-11T10:00:20+01:00', lat: 6.6)), isTrue);
      expect(t.offer(_u('2026-12-11T10:00:15+01:00', lat: 6.7)), isFalse);
      expect(t.latest!.latitude, 6.6);
    });

    test('timestamps compare as instants across offsets', () {
      final RiderLocationTracker t = RiderLocationTracker();
      expect(t.offer(_u('2026-12-11T10:00:10+01:00')), isTrue);
      // 09:00:05Z == 10:00:05+01:00, older than 10:00:10+01:00 despite the larger clock text.
      expect(t.offer(_u('2026-12-11T09:00:05Z', lat: 7)), isFalse);
      // 11:00:11+02:00 == 10:00:11+01:00, newer.
      expect(t.offer(_u('2026-12-11T11:00:11+02:00', lat: 7)), isTrue);
    });

    test('exact duplicate (same instant and coordinates) dropped, even in another offset', () {
      final RiderLocationTracker t = RiderLocationTracker();
      expect(t.offer(_u('2026-12-11T10:00:10+01:00')), isTrue);
      expect(t.offer(_u('2026-12-11T10:00:10+01:00')), isFalse);
      expect(t.offer(_u('2026-12-11T09:00:10Z')), isFalse);
    });

    test('same second, different coordinates: the later-received event wins', () {
      final RiderLocationTracker t = RiderLocationTracker();
      expect(t.offer(_u('2026-12-11T10:00:10+01:00', lat: 6.50)), isTrue);
      expect(t.offer(_u('2026-12-11T10:00:10+01:00', lat: 6.51)), isTrue);
      expect(t.latest!.latitude, 6.51);
    });

    test('reset forgets the last position', () {
      final RiderLocationTracker t = RiderLocationTracker();
      t.offer(_u('2026-12-11T10:00:10+01:00'));
      t.reset();
      expect(t.latest, isNull);
      expect(t.offer(_u('2026-12-11T09:00:00+01:00')), isTrue);
    });
  });

  group('RiderLocationTracker vs HTTP poll', () {
    test('no realtime position: the poll position is used unchanged (pre-P3a behaviour)', () {
      expect(RiderLocationTracker().preferredOver(), isNull);
    });

    test('poll without a timestamp: a fresh realtime position wins, a stale one yields to the poll', () {
      DateTime now = DateTime.utc(2026, 12, 11, 9, 0, 0);
      final RiderLocationTracker t = RiderLocationTracker(now: () => now);
      t.offer(_u('2026-12-11T10:00:00+01:00', lat: 6.6, lng: 3.4));
      now = now.add(const Duration(seconds: 25));
      final RiderPosition? fresh = t.preferredOver();
      expect(fresh!.latitude, 6.6);
      expect(fresh.longitude, 3.4);
      now = now.add(const Duration(seconds: 6));
      expect(t.preferredOver(), isNull, reason: 'a stalled socket never freezes the marker');
    });

    test('poll with a comparable timestamp: the newer instant wins', () {
      final RiderLocationTracker t = RiderLocationTracker();
      t.offer(_u('2026-12-11T10:00:20+01:00', lat: 6.6));
      expect(t.preferredOver(pollRecordedAt: DateTime.utc(2026, 12, 11, 9, 0, 10))!.latitude, 6.6, reason: 'stale poll does not overwrite');
      expect(t.preferredOver(pollRecordedAt: DateTime.utc(2026, 12, 11, 9, 0, 30)), isNull, reason: 'newer poll wins');
    });
  });
}
