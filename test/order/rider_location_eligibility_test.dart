// P3a: app-side mirror of the backend's customer channel authorization
// (RiderLocationChannelAuthorizer::allowsCustomer + TRACKABLE_STATUSES).

import 'package:flutter_test/flutter_test.dart';
import 'package:moonjoin/common/models/realtime_config_model.dart';
import 'package:moonjoin/features/order/domain/models/order_model.dart';
import 'package:moonjoin/features/order/realtime/rider_location_eligibility.dart';
import 'package:moonjoin/features/order/realtime/rider_location_realtime.dart';

const RealtimeConfigModel _on = RealtimeConfigModel(riderLocationEnabled: true, host: 'admin.moonjoin.com', port: 443, scheme: 'wss', key: 'k');
const RealtimeConfigModel _off = RealtimeConfigModel(riderLocationEnabled: false, host: 'admin.moonjoin.com', port: 443, scheme: 'wss', key: 'k');

OrderModel _order({String status = 'picked_up', int? userId = 7, bool? isGuest = false, int? riderId = 55, int? id = 100045}) => OrderModel(
  id: id, userId: userId, isGuest: isGuest, orderStatus: status, deliveryMan: riderId == null ? null : DeliveryMan(id: riderId),
);

RiderLocationIneligibility? _check({
  RealtimeConfigModel? config = _on, bool isLoggedIn = true, bool isGuestSession = false,
  String? token = 'tok', int? customerId = 7, OrderModel? order,
}) => RiderLocationEligibility.check(
  config: config, isLoggedIn: isLoggedIn, isGuestSession: isGuestSession, token: token,
  customerId: customerId, order: order ?? _order(),
);

void main() {
  test('all six backend trackable statuses are eligible', () {
    for (final String status in <String>['pending', 'accepted', 'confirmed', 'processing', 'handover', 'picked_up']) {
      expect(_check(order: _order(status: status)), isNull, reason: status);
    }
    expect(RiderLocationEligibility.trackableStatuses, hasLength(6));
  });

  test('terminal and other statuses are not', () {
    for (final String status in <String>['delivered', 'failed', 'canceled', 'refunded', 'refund_requested', 'refund_request_canceled', '']) {
      expect(_check(order: _order(status: status)), RiderLocationIneligibility.statusNotTrackable, reason: status);
    }
  });

  test('feature flag off, or no / unusable realtime block', () {
    expect(_check(config: _off), RiderLocationIneligibility.featureDisabled);
    expect(_check(config: null), RiderLocationIneligibility.featureDisabled);
    expect(_check(config: const RealtimeConfigModel(riderLocationEnabled: true, host: 'admin.moonjoin.com', port: 443, scheme: 'wss')), RiderLocationIneligibility.featureDisabled);
  });

  test('unauthenticated customer', () {
    expect(_check(isLoggedIn: false), RiderLocationIneligibility.notAuthenticated);
  });

  test('guest session (guest tracking stays on HTTP)', () {
    expect(_check(isLoggedIn: false, isGuestSession: true), RiderLocationIneligibility.notAuthenticated);
    expect(_check(isGuestSession: true), RiderLocationIneligibility.guestSession);
  });

  test('missing or blank token', () {
    expect(_check(token: null), RiderLocationIneligibility.missingToken);
    expect(_check(token: ''), RiderLocationIneligibility.missingToken);
    expect(_check(token: '   '), RiderLocationIneligibility.missingToken);
  });

  test('profile not loaded yet (ownership cannot be confirmed)', () {
    expect(_check(customerId: null), RiderLocationIneligibility.profileUnknown);
  });

  test('guest order, or is_guest missing from the response', () {
    expect(_check(order: _order(isGuest: true)), RiderLocationIneligibility.guestOrder);
    expect(_check(order: _order(isGuest: null)), RiderLocationIneligibility.guestOrder);
  });

  test("another customer's order", () {
    expect(_check(order: _order(userId: 8)), RiderLocationIneligibility.notOwner);
    expect(_check(order: _order(userId: null)), RiderLocationIneligibility.notOwner);
  });

  test('unassigned rider', () {
    expect(_check(order: _order(riderId: null)), RiderLocationIneligibility.riderUnassigned);
    expect(_check(order: OrderModel(id: 1, userId: 7, isGuest: false, orderStatus: 'picked_up', deliveryMan: DeliveryMan())), RiderLocationIneligibility.riderUnassigned);
  });

  test('no order loaded', () {
    expect(RiderLocationEligibility.check(config: _on, isLoggedIn: true, isGuestSession: false, token: 't', customerId: 7, order: null), RiderLocationIneligibility.noOrder);
    expect(_check(order: _order(id: null)), RiderLocationIneligibility.noOrder);
  });

  test('specFor builds the private channel only when eligible', () {
    expect(RiderLocationRealtime.specFor(config: _off, isLoggedIn: true, isGuestSession: false, token: 't', customerId: 7, order: _order()), isNull);
    final spec = RiderLocationRealtime.specFor(config: _on, isLoggedIn: true, isGuestSession: false, token: 't', customerId: 7, order: _order());
    expect(spec!.channelName, 'private-order.100045.rider-location');
  });

  test('OrderModel.fromJson reads is_guest as the backend casts it (boolean), absent = null', () {
    OrderModel parse(Object? isGuest) => OrderModel.fromJson(<String, dynamic>{
      'id': 100045, 'user_id': 7, 'order_status': 'picked_up',
      'order_amount': 5000, 'coupon_discount_amount': 0, 'total_tax_amount': 0, 'delivery_charge': 0, 'store_discount_amount': 0, 'dm_tips': 0,
      'delivery_man': <String, dynamic>{'id': 55, 'lat': '6.5', 'lng': '3.3', 'avg_rating': 4.5, 'rating_count': 2},
      if (isGuest != #absent) 'is_guest': isGuest,
    });
    expect(parse(false).isGuest, isFalse);
    expect(parse(0).isGuest, isFalse);
    expect(parse(true).isGuest, isTrue);
    expect(parse(1).isGuest, isTrue);
    expect(parse(#absent).isGuest, isNull);
    expect(parse(null).isGuest, isNull);
    expect(_check(order: parse(false)), isNull, reason: 'a real track payload of an owned order is eligible');
  });
}
