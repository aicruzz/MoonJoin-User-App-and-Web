// Customer zone-topic subscription without a saved address.
// updateToken() force-unwrapped the saved address to build zone_{id}_customer.
// A restored session with no address yet (seen on a fresh simulator launch) threw
// "Null check operator used on a null value", which also skipped the token-refresh
// listener and the device-token post that follow. The zone topic is now skipped
// until an address with a zone exists; everything else runs as before.

import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:moonjoin/api/api_client.dart';
import 'package:moonjoin/features/auth/domain/reposotories/auth_repository.dart';
import 'package:moonjoin/util/app_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMessaging implements FirebaseMessaging {
  final List<String> subscribed = <String>[];
  final StreamController<String> refresh = StreamController<String>.broadcast();

  @override
  Future<String?> getToken({String? vapidKey}) async => 'device-token-1';

  @override
  Stream<String> get onTokenRefresh => refresh.stream;

  @override
  Future<void> subscribeToTopic(String topic) async => subscribed.add(topic);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(invocation.memberName.toString());
}

class _ApiClient extends GetxService implements ApiClient {
  final List<Object?> sentTokens = <Object?>[];
  @override
  Future<Response> postData(String uri, dynamic body, {Map<String, String>? headers, int? timeout, bool handleError = true}) async {
    if(uri == AppConstants.tokenUri) sentTokens.add((body as Map<String, dynamic>)['cm_firebase_token']);
    return const Response(statusCode: 200);
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _address({Object? zoneId = 7}) => jsonEncode(<String, dynamic>{
  'latitude': '8.16', 'longitude': '4.25',
  'zone_id': ?zoneId,
});

void main() {
  late _FakeMessaging messaging;
  late _ApiClient api;
  late SharedPreferences prefs;
  late AuthRepository repository;

  Future<void> start(Map<String, Object> extra) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      AppConstants.token: 'auth-token',
      AppConstants.notification: true,
      ...extra,
    });
    prefs = await SharedPreferences.getInstance();
    Get.put<SharedPreferences>(prefs);
    messaging = _FakeMessaging();
    api = _ApiClient();
    repository = AuthRepository(sharedPreferences: prefs, apiClient: api, firebaseMessaging: messaging);
  }

  tearDown(() async {
    await AuthRepository.resetTokenRefreshListener();
    await messaging.refresh.close();
    Get.reset();
  });

  test('no saved address: no throw, no zone topic, token still posted and refresh listened', () async {
    await start(<String, Object>{});
    await repository.updateToken();
    expect(messaging.subscribed, <String>[AppConstants.topic]);
    expect(api.sentTokens, <Object?>['device-token-1']);
    expect(messaging.refresh.hasListener, isTrue);
    expect(repository.customerZoneTopic(), isNull);
  });

  test('saved address without a zone: zone topic skipped', () async {
    await start(<String, Object>{AppConstants.userAddress: _address(zoneId: null)});
    await repository.updateToken();
    expect(messaging.subscribed, <String>[AppConstants.topic]);
    expect(api.sentTokens, <Object?>['device-token-1']);
  });

  test('unreadable saved address: zone topic skipped', () async {
    await start(<String, Object>{AppConstants.userAddress: '{not json'});
    await repository.updateToken();
    expect(messaging.subscribed, <String>[AppConstants.topic]);
    expect(api.sentTokens, <Object?>['device-token-1']);
  });

  test('valid address and zone: subscribes zone_{id}_customer as before', () async {
    await start(<String, Object>{AppConstants.userAddress: _address()});
    await repository.updateToken();
    expect(messaging.subscribed, <String>[AppConstants.topic, 'zone_7_customer']);
    expect(api.sentTokens, <Object?>['device-token-1']);
    expect(repository.customerZoneTopic(), 'zone_7_customer');
  });

  test('address saved later: the next updateToken subscribes the zone topic', () async {
    await start(<String, Object>{});
    await repository.updateToken();
    expect(messaging.subscribed, isNot(contains('zone_3_customer')));
    await prefs.setString(AppConstants.userAddress, _address(zoneId: 3));
    await repository.updateToken();
    expect(messaging.subscribed, <String>[AppConstants.topic, AppConstants.topic, 'zone_3_customer']);
  });
}
