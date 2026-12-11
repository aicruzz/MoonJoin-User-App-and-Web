// P3a: the REAL OrderTrackingScreen lifecycle with realtime on and off.
//
// The secure socket transport is replaced through the screen's test-only factory; the
// HTTP side is the real OrderController over a fake OrderService, so every tracking
// poll is counted. Proves: flag OFF = polling only and no socket; guests poll;
// eligible customers get exactly one private subscription; polling never stops;
// eligibility ending, 401/403/404, pause/resume and disposal behave; the
// WidgetsBinding observer is removed on dispose.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:moonjoin/common/controllers/theme_controller.dart';
import 'package:moonjoin/common/models/config_model.dart';
import 'package:moonjoin/common/models/realtime_config_model.dart';
import 'package:moonjoin/features/address/domain/models/address_model.dart';
import 'package:moonjoin/features/auth/controllers/auth_controller.dart';
import 'package:moonjoin/features/auth/domain/services/auth_service_interface.dart';
import 'package:moonjoin/features/location/controllers/location_controller.dart';
import 'package:moonjoin/features/location/domain/services/location_service_interface.dart';
import 'package:moonjoin/features/order/controllers/order_controller.dart';
import 'package:moonjoin/features/order/domain/services/order_service_interface.dart';
import 'package:moonjoin/features/order/realtime/rider_location_transport.dart';
import 'package:moonjoin/features/order/screens/order_tracking_screen.dart';
import 'package:moonjoin/features/profile/controllers/profile_controller.dart';
import 'package:moonjoin/features/profile/domain/models/userinfo_model.dart';
import 'package:moonjoin/features/profile/domain/services/profile_service_interface.dart';
import 'package:moonjoin/features/splash/controllers/splash_controller.dart';
import 'package:moonjoin/features/splash/domain/services/splash_service_interface.dart';
import 'package:moonjoin/helper/route_helper.dart';
import 'package:moonjoin/util/app_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoSuch {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(invocation.memberName.toString());
}

class _AuthService extends _NoSuch implements AuthServiceInterface {
  @override
  bool isSharedPrefNotificationActive() => false;
  @override
  String getUserCountryCode() => 'NG';
}

class _Auth extends AuthController {
  _Auth() : super(authServiceInterface: _AuthService());
  bool loggedIn = true;
  String token = 'customer-token';
  @override
  bool isLoggedIn() => loggedIn;
  @override
  bool isGuestLoggedIn() => !loggedIn;
  @override
  String getGuestId() => '9001';
  @override
  String getUserToken() => token;
}

class _SplashService extends _NoSuch implements SplashServiceInterface {}

class _Splash extends SplashController {
  _Splash(this.realtime) : super(splashServiceInterface: _SplashService());
  final RealtimeConfigModel? realtime;
  @override
  ConfigModel? get configModel => ConfigModel(
    realtime: realtime, websocketEnabled: false, toggleStoreRegistration: false, toggleDmRegistration: false,
    moduleConfig: ModuleConfig(module: Module(showRestaurantText: true)),
  );
}

class _ProfileService extends _NoSuch implements ProfileServiceInterface {
  UserInfoModel? user = UserInfoModel(id: 7, fName: 'F', lName: 'A');
  @override
  Future<UserInfoModel?> getUserInfo() async => user;
}

class _LocationService extends _NoSuch implements LocationServiceInterface {}

class _Location extends LocationController {
  _Location() : super(locationServiceInterface: _LocationService());
  @override
  Future<AddressModel> getCurrentLocation(bool fromAddress, {GoogleMapController? mapController, LatLng? defaultLatLng, bool notify = true}) async =>
      AddressModel(latitude: '6.5', longitude: '3.3', address: 'Lagos');
}

/// customer/order/track: the status can change between polls.
class _OrderService extends _NoSuch implements OrderServiceInterface {
  String status = 'picked_up';
  bool riderAssigned = true;
  bool isGuest = false;
  final List<String?> guestIds = <String?>[];

  int get requests => guestIds.length;

  @override
  Future<Response> trackOrder(String? orderID, String? guestId, {String? contactNumber}) async {
    guestIds.add(guestId);
    return Response(statusCode: 200, body: <String, dynamic>{
      'id': 100045, 'user_id': 7, 'is_guest': isGuest, 'order_status': status, 'order_type': 'delivery', 'module_type': 'food',
      'order_amount': 5000, 'coupon_discount_amount': 0, 'total_tax_amount': 0, 'delivery_charge': 0, 'store_discount_amount': 0, 'dm_tips': 0,
      'delivery_address': <String, dynamic>{'latitude': '6.52', 'longitude': '3.37', 'address': 'Home'},
      'store': <String, dynamic>{'id': 1, 'name': 'Store', 'latitude': '6.50', 'longitude': '3.35', 'address': 'Store road', 'featured': 0, 'store_business_model': 'commission'},
      if (riderAssigned) 'delivery_man': <String, dynamic>{'id': 55, 'f_name': 'Ade', 'l_name': 'R', 'lat': '6.51', 'lng': '3.36', 'location': 'Road', 'avg_rating': 4.5, 'rating_count': 2},
    });
  }
}

class _Transport implements RiderLocationTransport {
  final RiderLocationChannelSpec spec;
  _Transport(this.spec);
  RiderLocationEventCallback? onEvent;
  RiderLocationStopCallback? onStopped;
  int closes = 0;
  @override
  void start({required RiderLocationEventCallback onEvent, required RiderLocationStopCallback onStopped}) {
    this.onEvent = onEvent;
    this.onStopped = onStopped;
  }
  @override
  Future<void> close() async => closes++;

  /// What the real transport does on a refusal: close itself, then report.
  void serverStops(RiderLocationStopReason reason, int? status) {
    closes++;
    onStopped!(reason, status);
  }
}

const RealtimeConfigModel _flagOn = RealtimeConfigModel(riderLocationEnabled: true, host: 'admin.moonjoin.com', port: 443, scheme: 'wss', key: 'k');
const RealtimeConfigModel _flagOff = RealtimeConfigModel(riderLocationEnabled: false, host: 'admin.moonjoin.com', port: 443, scheme: 'wss', key: 'k');

class _World {
  final _OrderService orders = _OrderService();
  final _Auth auth = _Auth();
  final _ProfileService profileService = _ProfileService();
  final List<_Transport> transports = <_Transport>[];

  _Transport factory(RiderLocationChannelSpec spec) {
    final _Transport t = _Transport(spec);
    transports.add(t);
    return t;
  }

  Future<void> install(RealtimeConfigModel? realtime) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      AppConstants.userAddress: jsonEncode(AddressModel(latitude: '6.5', longitude: '3.3', address: 'Lagos', zoneIds: <int>[1]).toJson()),
    });
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    Get.testMode = true;
    Get.put<SharedPreferences>(prefs);
    Get.put<AuthController>(auth);
    Get.put<SplashController>(_Splash(realtime));
    Get.put<ThemeController>(ThemeController(sharedPreferences: prefs));
    final ProfileController profile = ProfileController(profileServiceInterface: profileService);
    Get.put<ProfileController>(profile);
    await profile.getUserInfo(); // the customer profile, loaded the way the app loads it
    Get.put<LocationController>(_Location());
    Get.put<OrderController>(OrderController(orderServiceInterface: orders));
  }

}

/// Pumps the real screen on its real route (the poll only runs on that route).
Future<void> _open(WidgetTester tester, _World world) async {
  await tester.pumpWidget(GetMaterialApp(
    initialRoute: RouteHelper.orderTracking,
    getPages: <GetPage<dynamic>>[
      GetPage<dynamic>(name: RouteHelper.orderTracking, page: () => OrderTrackingScreen(orderID: '100045', riderTransportFactory: world.factory)),
      GetPage<dynamic>(name: '/elsewhere', page: () => const Scaffold(body: Text('elsewhere'))),
    ],
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 10));
}

Future<void> _poll(WidgetTester tester, {int times = 1}) async {
  for (int i = 0; i < times; i++) {
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Disposes the screen, then proves nothing keeps running: no further polls, even
/// after a lifecycle "resumed" (the observer must be gone), and no pending timers.
Future<void> _close(WidgetTester tester, _World w) async {
  await tester.pumpWidget(const SizedBox());
  final int before = w.orders.requests;
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  for (int i = 0; i < 12; i++) {
    await tester.pump(const Duration(seconds: 10));
  }
  expect(w.orders.requests, before, reason: 'no poll and no resume refresh after dispose (observer removed)');
  for (final _Transport t in w.transports) {
    expect(t.closes, greaterThanOrEqualTo(1), reason: 'every transport closed by dispose');
  }
}

Map<String, dynamic> _location(double lat, double lng, String at) =>
    <String, dynamic>{'order_id': 100045, 'latitude': lat, 'longitude': lng, 'recorded_at': at};

/// Lets the real asset decoding of a marker update finish, then rebuilds.
Future<void> _settleMarkers(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await tester.pump();
}

/// Waits (real time, bounded) until the rider marker shows [expected]: marker icons
/// are decoded asynchronously, which can be slow on a cold or busy test machine.
Future<void> _expectRiderMarker(WidgetTester tester, LatLng expected) async {
  final DateTime deadline = DateTime.now().add(const Duration(seconds: 5));
  while (_riderMarker(tester) != expected && DateTime.now().isBefore(deadline)) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
  expect(_riderMarker(tester), expected);
}

LatLng? _riderMarker(WidgetTester tester) {
  final Iterable<GoogleMap> maps = tester.widgetList<GoogleMap>(find.byType(GoogleMap));
  if (maps.isEmpty) return null;
  for (final Marker m in maps.first.markers) {
    if (m.markerId.value == 'delivery_boy') return m.position;
  }
  return null;
}

String _iso(DateTime utc) => '${utc.toIso8601String().split('.').first}Z';

/// Test-environment stand-ins for plugins the map and image widgets touch when real
/// async runs (marker icon decoding). They are unrelated to realtime.
void _mockPlatformChannels(Directory temp) {
  final TestDefaultBinaryMessenger messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform_views, (MethodCall call) async {
    switch (call.method) {
      case 'create':
        return 0;
      case 'resize':
        final Map<dynamic, dynamic> args = call.arguments as Map<dynamic, dynamic>;
        return <String, dynamic>{'width': args['width'], 'height': args['height']};
      default:
        return null;
    }
  });
  messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (MethodCall call) async => temp.path);
  // The map plugin's per-map channel (ids grow across tests in one isolate): the native
  // map never reports ready, so no map controller is created -- exactly as in the
  // fake-async tests. Markers are still read from the GoogleMap widget's `markers`.
  for (int id = 0; id < 64; id++) {
    messenger.setMockMethodCallHandler(MethodChannel('plugins.flutter.io/google_maps_$id'), (MethodCall call) => Completer<Object?>().future);
  }
}

void main() {
  late Directory temp;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('p3a_tracking_');
    _mockPlatformChannels(temp);
  });
  tearDown(() {
    Get.reset();
    try {
      temp.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('production flag OFF: HTTP polling only, no socket ever created', (WidgetTester tester) async {
    final _World w = _World();
    await w.install(_flagOff);
    await _open(tester, w);
    final int afterOpen = w.orders.requests;
    expect(afterOpen, 2, reason: 'initial track + immediate refresh, as before P3a');
    await _poll(tester, times: 3);
    expect(w.orders.requests, afterOpen + 3, reason: 'the 10-second poll runs');
    expect(w.transports, isEmpty, reason: 'no socket with the flag off');
    await _close(tester, w);
  });

  testWidgets('realtime block absent (old backend / cached config): polling only, no socket', (WidgetTester tester) async {
    final _World w = _World();
    await w.install(null);
    await _open(tester, w);
    await _poll(tester, times: 2);
    expect(w.orders.requests, 4);
    expect(w.transports, isEmpty);
    await _close(tester, w);
  });

  testWidgets('guest tracking: guest_id polling unchanged, never a socket (even with the flag on)', (WidgetTester tester) async {
    final _World w = _World();
    w.auth.loggedIn = false;
    w.orders.isGuest = true;
    await w.install(_flagOn);
    await _open(tester, w);
    await _poll(tester, times: 2);
    expect(w.orders.requests, 4);
    expect(w.orders.guestIds.toSet(), <String?>{'9001'});
    expect(w.transports, isEmpty);
    await _close(tester, w);
  });

  testWidgets('missing token or unknown profile: polling only', (WidgetTester tester) async {
    final _World w = _World();
    w.auth.token = '';
    await w.install(_flagOn);
    await _open(tester, w);
    await _poll(tester);
    expect(w.transports, isEmpty);
    await _close(tester, w);
  });

  testWidgets('eligible customer: exactly one private subscription, polling continues', (WidgetTester tester) async {
    final _World w = _World();
    await w.install(_flagOn);
    await _open(tester, w);
    await _poll(tester, times: 3);
    expect(w.transports, hasLength(1), reason: 'one transport however many polls re-check eligibility');
    final RiderLocationChannelSpec spec = w.transports.single.spec;
    expect(spec.channelName, 'private-order.100045.rider-location');
    expect(spec.socketUri.scheme, 'wss');
    expect(spec.authorizationHeaders['Authorization'], 'Bearer customer-token');
    expect(w.orders.requests, 5, reason: 'realtime never replaces the poll');
    expect(w.orders.guestIds.toSet(), <String?>{null});
    await _close(tester, w);
  });

  testWidgets('a realtime event moves the rider marker; malformed and older events do not', (WidgetTester tester) async {
    final _World w = _World();
    await w.install(_flagOn);
    await _open(tester, w);
    await _settleMarkers(tester);
    final _Transport t = w.transports.single;
    final DateTime now = DateTime.now().toUtc();

    t.onEvent!(jsonEncode(_location(6.6, 3.4, _iso(now))));
    await _expectRiderMarker(tester, const LatLng(6.6, 3.4));

    t.onEvent!('{"broken"');
    t.onEvent!(jsonEncode(_location(6.0, 3.0, _iso(now.subtract(const Duration(seconds: 5))))));
    t.onEvent!(jsonEncode(<String, dynamic>{..._location(7.0, 3.0, _iso(now)), 'order_id': 999}));
    await _settleMarkers(tester);
    expect(_riderMarker(tester), const LatLng(6.6, 3.4));
    expect(tester.takeException(), isNull);
    await _close(tester, w);
  });

  testWidgets('stale HTTP poll does not pull the marker back from a fresh realtime position', (WidgetTester tester) async {
    final _World w = _World();
    await w.install(_flagOn);
    await _open(tester, w);
    await _settleMarkers(tester);
    w.transports.single.onEvent!(jsonEncode(_location(6.6, 3.4, _iso(DateTime.now().toUtc()))));
    await _expectRiderMarker(tester, const LatLng(6.6, 3.4));

    final Set<Marker> beforePoll = tester.widget<GoogleMap>(find.byType(GoogleMap)).markers;
    await _poll(tester); // the poll reports the older 6.51 / 3.36 and redraws every marker
    final DateTime deadline = DateTime.now().add(const Duration(seconds: 5));
    while (identical(tester.widget<GoogleMap>(find.byType(GoogleMap)).markers, beforePoll) && DateTime.now().isBefore(deadline)) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(identical(tester.widget<GoogleMap>(find.byType(GoogleMap)).markers, beforePoll), isFalse, reason: 'the poll redrew the markers');
    expect(_riderMarker(tester), const LatLng(6.6, 3.4), reason: 'the redraw kept the newer realtime position');
    await _close(tester, w);
  });

  testWidgets('eligibility ending (delivered) closes the subscription; polling ends as before', (WidgetTester tester) async {
    final _World w = _World();
    await w.install(_flagOn);
    await _open(tester, w);
    expect(w.transports, hasLength(1));
    w.orders.status = 'delivered';
    await _poll(tester);
    expect(w.transports.single.closes, 1);
    await _poll(tester, times: 2);
    expect(w.transports, hasLength(1), reason: 'no resubscription for a delivered order');
    await _close(tester, w);
  });

  for (final String status in <String>['delivered', 'failed', 'canceled']) {
    testWidgets('terminal status "$status" at open: never subscribes', (WidgetTester tester) async {
      final _World w = _World();
      w.orders.status = status;
      await w.install(_flagOn);
      await _open(tester, w);
      await _poll(tester);
      expect(w.transports, isEmpty);
      await _close(tester, w);
    });
  }

  testWidgets('rider assigned later: subscribes once eligibility is established', (WidgetTester tester) async {
    final _World w = _World();
    w.orders.riderAssigned = false;
    w.orders.status = 'processing';
    await w.install(_flagOn);
    await _open(tester, w);
    await _poll(tester);
    expect(w.transports, isEmpty);
    w.orders.riderAssigned = true;
    await _poll(tester);
    expect(w.transports, hasLength(1));
    await _close(tester, w);
  });

  for (final int status in <int>[401, 403, 404]) {
    testWidgets('$status refusal: realtime stops, polling continues, retry only after resume', (WidgetTester tester) async {
      final _World w = _World();
      await w.install(_flagOn);
      await _open(tester, w);
      w.transports.single.serverStops(RiderLocationStopReason.authorizationRejected, status);
      final int before = w.orders.requests;
      await _poll(tester, times: 3);
      expect(w.orders.requests, before + 3, reason: 'HTTP tracking unaffected');
      expect(w.transports, hasLength(1), reason: 'no retry storm while the screen stays open');

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 10));
      expect(w.transports, hasLength(2), reason: 'resume allows one fresh attempt');
      await _close(tester, w);
    });
  }

  testWidgets('pause closes the socket and the poll; resume refreshes at once and reconnects', (WidgetTester tester) async {
    final _World w = _World();
    await w.install(_flagOn);
    await _open(tester, w);
    expect(w.transports, hasLength(1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(w.transports.single.closes, 1);
    final int paused = w.orders.requests;
    await _poll(tester, times: 3);
    expect(w.orders.requests, paused, reason: 'existing behaviour: the poll stops while paused');
    expect(w.transports, hasLength(1), reason: 'no reconnect while paused');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 10));
    expect(w.orders.requests, paused + 1, reason: 'immediate HTTP refresh on resume');
    expect(w.transports, hasLength(2), reason: 'reconnect after the refresh');
    await _poll(tester);
    expect(w.orders.requests, paused + 2, reason: 'poll resumed');
    await _close(tester, w);
  });

  testWidgets('dispose: socket closed, observer removed, nothing runs afterwards', (WidgetTester tester) async {
    final _World w = _World();
    await w.install(_flagOn);
    await _open(tester, w);
    final _Transport t = w.transports.single;
    await _close(tester, w);
    expect(t.closes, 1);
    t.onEvent!(jsonEncode(_location(6.6, 3.4, _iso(DateTime.now().toUtc()))));
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'a late event after dispose is ignored');
  });
}
