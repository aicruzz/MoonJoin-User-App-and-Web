// P3a: RiderLocationRealtime, the per-screen service (fake transport).

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonjoin/common/models/realtime_config_model.dart';
import 'package:moonjoin/features/order/domain/models/order_model.dart';
import 'package:moonjoin/features/order/realtime/rider_location_realtime.dart';
import 'package:moonjoin/features/order/realtime/rider_location_transport.dart';
import 'package:moonjoin/features/order/realtime/rider_location_update.dart';

const RealtimeConfigModel _on = RealtimeConfigModel(riderLocationEnabled: true, host: 'admin.moonjoin.com', port: 443, scheme: 'wss', key: 'k');
const RealtimeConfigModel _off = RealtimeConfigModel(riderLocationEnabled: false, host: 'admin.moonjoin.com', port: 443, scheme: 'wss', key: 'k');

class _FakeTransport implements RiderLocationTransport {
  final RiderLocationChannelSpec spec;
  _FakeTransport(this.spec);
  RiderLocationEventCallback? onEvent;
  RiderLocationStopCallback? onStopped;
  int starts = 0;
  int closes = 0;

  @override
  void start({required RiderLocationEventCallback onEvent, required RiderLocationStopCallback onStopped}) {
    starts++;
    this.onEvent = onEvent;
    this.onStopped = onStopped;
  }

  @override
  Future<void> close() async => closes++;

  void emit({int orderId = 100045, double lat = 6.5, String at = '2026-12-11T10:00:00+01:00'}) =>
      onEvent?.call(jsonEncode(<String, dynamic>{'order_id': orderId, 'latitude': lat, 'longitude': 3.3, 'recorded_at': at}));
}

class _Harness {
  final List<_FakeTransport> transports = <_FakeTransport>[];
  final List<RiderLocationUpdate> positions = <RiderLocationUpdate>[];
  late final RiderLocationRealtime realtime = RiderLocationRealtime(
    onPosition: positions.add,
    transportFactory: (RiderLocationChannelSpec spec) {
      final _FakeTransport t = _FakeTransport(spec);
      transports.add(t);
      return t;
    },
  );

  RiderLocationChannelSpec? spec({RealtimeConfigModel? config = _on, String status = 'picked_up', int orderId = 100045, bool loggedIn = true, bool isGuestOrder = false, int? riderId = 55}) =>
      RiderLocationRealtime.specFor(
        config: config, isLoggedIn: loggedIn, isGuestSession: false, token: 'tok', customerId: 7,
        order: OrderModel(id: orderId, userId: 7, isGuest: isGuestOrder, orderStatus: status, deliveryMan: riderId == null ? null : DeliveryMan(id: riderId)),
      );
}

void main() {
  test('flag OFF: no transport is ever created (polling only, no socket)', () {
    final _Harness h = _Harness();
    for (int i = 0; i < 5; i++) {
      h.realtime.sync(h.spec(config: _off));
    }
    h.realtime.sync(h.spec(config: null));
    expect(h.transports, isEmpty);
    expect(h.realtime.isActive, isFalse);
  });

  test('guest order, logged-out user and unassigned rider create no transport', () {
    final _Harness h = _Harness();
    h.realtime.sync(h.spec(isGuestOrder: true));
    h.realtime.sync(h.spec(loggedIn: false));
    h.realtime.sync(h.spec(riderId: null));
    expect(h.transports, isEmpty);
  });

  test('eligible: exactly one transport for the order, however often sync runs', () {
    final _Harness h = _Harness();
    for (int i = 0; i < 10; i++) {
      h.realtime.sync(h.spec());
    }
    expect(h.transports, hasLength(1));
    expect(h.transports.single.starts, 1);
    expect(h.transports.single.spec.channelName, 'private-order.100045.rider-location');
    expect(h.realtime.isActive, isTrue);
  });

  test('eligibility ending (delivered) closes the transport', () {
    final _Harness h = _Harness();
    h.realtime.sync(h.spec());
    h.realtime.sync(h.spec(status: 'delivered'));
    expect(h.transports.single.closes, 1);
    expect(h.realtime.isActive, isFalse);
  });

  test('valid events reach onPosition; malformed, wrong-order, duplicate and older ones do not', () {
    final _Harness h = _Harness();
    h.realtime.sync(h.spec());
    final _FakeTransport t = h.transports.single;
    t.emit(at: '2026-12-11T10:00:10+01:00');
    t.onEvent!('not json');
    t.onEvent!(<String, dynamic>{'order_id': 100045});
    t.emit(orderId: 999, at: '2026-12-11T10:00:20+01:00');
    t.emit(lat: 95, at: '2026-12-11T10:00:20+01:00');
    t.emit(at: '2026-12-11T10:00:10+01:00'); // duplicate
    t.emit(lat: 6.4, at: '2026-12-11T10:00:05+01:00'); // older
    t.emit(lat: 6.6, at: '2026-12-11T10:00:10+01:00'); // same second, moved
    t.emit(lat: 6.7, at: '2026-12-11T10:00:11+01:00'); // newer
    expect(h.positions.map((RiderLocationUpdate u) => u.latitude).toList(), <double>[6.5, 6.6, 6.7]);
  });

  test('a stopped (401/403/404) transport is not retried until clearFailure (resume)', () {
    final _Harness h = _Harness();
    h.realtime.sync(h.spec());
    h.transports.single.onStopped!(RiderLocationStopReason.authorizationRejected, 403);
    expect(h.realtime.isActive, isFalse);
    expect(h.realtime.failure, RiderLocationStopReason.authorizationRejected);
    expect(h.realtime.failureStatusCode, 403);
    for (int i = 0; i < 5; i++) {
      h.realtime.sync(h.spec()); // every poll
    }
    expect(h.transports, hasLength(1), reason: 'no retry storm; HTTP polling carries on');
    h.realtime.clearFailure();
    h.realtime.sync(h.spec());
    expect(h.transports, hasLength(2));
  });

  test('pause closes; resume (sync) reconnects; the last position survives the pause', () {
    final _Harness h = _Harness();
    h.realtime.sync(h.spec());
    h.transports.single.emit(at: '2026-12-11T10:00:10+01:00');
    h.realtime.pause();
    expect(h.transports.single.closes, 1);
    expect(h.realtime.isActive, isFalse);
    h.realtime.sync(h.spec());
    expect(h.transports, hasLength(2));
    h.transports.last.emit(at: '2026-12-11T10:00:05+01:00');
    expect(h.positions, hasLength(1), reason: 'an older event after reconnect is still dropped');
  });

  test('events from a closed transport are ignored', () {
    final _Harness h = _Harness();
    h.realtime.sync(h.spec());
    final _FakeTransport old = h.transports.single;
    h.realtime.pause();
    old.emit();
    expect(h.positions, isEmpty);
  });

  test('dispose is idempotent, closes once, ignores later events and syncs', () {
    final _Harness h = _Harness();
    h.realtime.sync(h.spec());
    final _FakeTransport t = h.transports.single;
    h.realtime.dispose();
    h.realtime.dispose();
    expect(t.closes, 1);
    t.emit();
    h.realtime.sync(h.spec());
    expect(h.positions, isEmpty);
    expect(h.transports, hasLength(1));
    expect(h.realtime.isDisposed, isTrue);
  });

  test('a throwing transport factory or start never escapes to the screen', () {
    final RiderLocationRealtime throwingFactory = RiderLocationRealtime(onPosition: (_) {}, transportFactory: (_) => throw StateError('boom'));
    expect(() => throwingFactory.sync(_Harness().spec()), returnsNormally);
    expect(throwingFactory.isActive, isFalse);

    final RiderLocationRealtime throwingStart = RiderLocationRealtime(onPosition: (_) {}, transportFactory: (_) => _ThrowingStart());
    expect(() => throwingStart.sync(_Harness().spec()), returnsNormally);
    expect(throwingStart.isActive, isFalse);
  });

  test('a throwing onPosition does not break later events', () {
    int calls = 0;
    late _FakeTransport t;
    final RiderLocationRealtime r = RiderLocationRealtime(
      onPosition: (_) {
        calls++;
        throw StateError('marker');
      },
      transportFactory: (RiderLocationChannelSpec spec) => t = _FakeTransport(spec),
    );
    r.sync(_Harness().spec());
    t.emit(at: '2026-12-11T10:00:10+01:00');
    t.emit(at: '2026-12-11T10:00:11+01:00');
    expect(calls, 2);
  });
}

class _ThrowingStart implements RiderLocationTransport {
  @override
  void start({required RiderLocationEventCallback onEvent, required RiderLocationStopCallback onStopped}) => throw StateError('start');
  @override
  Future<void> close() async {}
}
