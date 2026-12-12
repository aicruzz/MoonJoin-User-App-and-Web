import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get_connect/connect.dart';
import 'package:get/get_utils/src/platform/platform.dart';
import 'package:moonjoin/api/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:moonjoin/common/models/response_model.dart';
import 'package:moonjoin/features/address/domain/models/address_model.dart';
import 'package:moonjoin/features/auth/domain/models/signup_body_model.dart';
import 'package:moonjoin/features/auth/domain/models/social_log_in_body.dart';
import 'package:moonjoin/features/auth/domain/reposotories/auth_repository_interface.dart';
import 'package:moonjoin/helper/address_helper.dart';
import 'package:moonjoin/helper/module_helper.dart';
import 'package:moonjoin/util/app_constants.dart';

class AuthRepository implements AuthRepositoryInterface{
  final ApiClient apiClient;
  final SharedPreferences sharedPreferences;
  final FirebaseMessaging? _firebaseMessaging;
  AuthRepository({ required this.sharedPreferences, required this.apiClient, FirebaseMessaging? firebaseMessaging})
      : _firebaseMessaging = firebaseMessaging;

  FirebaseMessaging get _messaging => _firebaseMessaging ?? FirebaseMessaging.instance;

  /// One FCM token-refresh listener per app process (registered by the first
  /// token registration, never per updateToken call).
  static StreamSubscription<String>? _tokenRefreshSubscription;

  @visibleForTesting
  static Future<void> resetTokenRefreshListener() async {
    await _tokenRefreshSubscription?.cancel();
    _tokenRefreshSubscription = null;
  }

  @override
  bool isSharedPrefNotificationActive() {
    return sharedPreferences.getBool(AppConstants.notification) ?? true;
  }

  @override
  Future<Response> registration(SignUpBodyModel signUpBody) async {
    return await apiClient.postData(AppConstants.registerUri, signUpBody.toJson(), handleError: false);
  }

  @override
  Future<Response> login({required String emailOrPhone, required String password, required String loginType, required String fieldType, bool alreadyInApp = false}) async {
    String guestId = getSharedPrefGuestId();
    Map<String, String> data = {
      "email_or_phone": emailOrPhone,
      "password": password,
      "login_type": loginType,
      "field_type": fieldType,
    };
    if(guestId.isNotEmpty) {
      data.addAll({"guest_id": guestId});
    }
    return await apiClient.postData(AppConstants.loginUri, data, handleError: false);
  }

  @override
  Future<Response> otpLogin({required String phone, required String otp, required String loginType, required String verified}) async {
    String guestId = getSharedPrefGuestId();
    Map<String, String> data = {
      "phone": phone,
      "login_type": loginType,
    };
    if(guestId.isNotEmpty) {
      data.addAll({"guest_id": guestId});
    }
    if(otp.isNotEmpty) {
      data.addAll({"otp": otp});
    }
    if(verified.isNotEmpty) {
      data.addAll({"verified": verified});
    }
    return await apiClient.postData(AppConstants.loginUri, data, handleError: false);
  }

  @override
  Future<ResponseModel> guestLogin() async {
    ResponseModel responseModel;
    String? deviceToken = await saveDeviceToken();
    Response response = await apiClient.postData(AppConstants.guestLoginUri, {'fcm_token': deviceToken});
    if (response.statusCode == 200) {
      await saveSharedPrefGuestId(response.body['guest_id'].toString());
      responseModel = ResponseModel(true, '${response.body['guest_id']}');
    } else {
      responseModel = ResponseModel(false, response.statusText);
    }
    return responseModel;
  }

  @override
  Future<Response> updatePersonalInfo({required String name, required String? phone, required String loginType, required String? email, required String? referCode}) async {
    Map<String, String> data = {
      "login_type": loginType,
      "name": name,
      "ref_code": referCode??'',
    };
    if(phone != null && phone.isNotEmpty) {
      data.addAll({"phone": phone});
    }
    if(email != null && email.isNotEmpty) {
      data.addAll({"email": email});
    }
    return await apiClient.postData(AppConstants.personalInformationUri, data, handleError: false);
  }

  @override
  Future<Response> loginWithSocialMedia(SocialLogInBody socialLogInModel) async {
    String guestId = getSharedPrefGuestId();
    Map<String, dynamic> data = socialLogInModel.toJson();
    if(guestId.isNotEmpty) {
      data.addAll({"guest_id": guestId});
    }
    return await apiClient.postData(AppConstants.loginUri, data);
  }

  @override
  Future<bool> saveUserToken(String token, {bool alreadyInApp = false}) async {
    apiClient.token = token;
    if(alreadyInApp && sharedPreferences.getString(AppConstants.userAddress) != null){
      AddressModel? addressModel = AddressModel.fromJson(jsonDecode(sharedPreferences.getString(AppConstants.userAddress)!));
      apiClient.updateHeader(
        token, addressModel.zoneIds, addressModel.areaIds, sharedPreferences.getString(AppConstants.languageCode),
        ModuleHelper.getModule()?.id, addressModel.latitude, addressModel.longitude,
      );
    }else{
      apiClient.updateHeader(token, null, null, sharedPreferences.getString(AppConstants.languageCode), ModuleHelper.getModule()?.id, null, null);
    }
    return await sharedPreferences.setString(AppConstants.token, token);
  }

  @override
  Future<Response> updateToken({String notificationDeviceToken = ''}) async {
    // An explicit value (e.g. the '@' sentinel sent when notifications are turned
    // off) is posted as given.
    if(notificationDeviceToken.isNotEmpty) {
      return await _postFirebaseToken(notificationDeviceToken);
    }

    String? deviceToken;
    if (GetPlatform.isIOS && !GetPlatform.isWeb) {
      _messaging.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
      NotificationSettings settings = await _messaging.requestPermission(
        alert: true, announcement: false, badge: true, carPlay: false,
        criticalAlert: false, provisional: false, sound: true,
      );
      if(settings.authorizationStatus == AuthorizationStatus.authorized) {
        deviceToken = await saveDeviceToken();
      }
    }else {
      deviceToken = await saveDeviceToken();
    }
    if(!GetPlatform.isWeb) {
      _messaging.subscribeToTopic(AppConstants.topic);
      // No saved address/zone yet (e.g. a restored session before a location is
      // chosen): skip the zone topic. LocationService.configureFirebaseMessaging
      // subscribes once an address is saved, and the next updateToken does too.
      final String? zoneTopic = customerZoneTopic();
      if(zoneTopic != null) {
        _messaging.subscribeToTopic(zoneTopic);
      }
      _listenForTokenRefresh();
    }

    // No real token (fetch failed, returned nothing, or permission not granted):
    // keep the token the server already has instead of overwriting it.
    if(deviceToken == null || deviceToken.isEmpty) {
      return const Response(statusText: 'fcm_token_unavailable');
    }
    return await _postFirebaseToken(deviceToken);
  }

  Future<Response> _postFirebaseToken(String token) {
    return apiClient.postData(AppConstants.tokenUri, {"_method": "put", "cm_firebase_token": token}, handleError: false);
  }

  /// Keeps the server in sync when FCM rotates the device token. Only a signed-in
  /// customer with notifications on is updated, and only with a real token.
  void _listenForTokenRefresh() {
    if(_tokenRefreshSubscription != null) return;
    _tokenRefreshSubscription = _messaging.onTokenRefresh.listen((String token) async {
      if(token.isEmpty || token == '@' || !isLoggedIn() || !isSharedPrefNotificationActive()) return;
      try {
        await _postFirebaseToken(token);
      } catch(_) {}
    }, onError: (_) {});
  }

  /// The device's FCM registration token, or null when none is available.
  @override
  Future<String?> saveDeviceToken() async {
    if(GetPlatform.isWeb) return null;
    try {
      final String? token = await _messaging.getToken();
      return (token == null || token.isEmpty) ? null : token;
    } catch(_) {
      return null;
    }
  }

  /// `zone_{zoneId}_customer` for the saved address, or null when there is no
  /// saved address or it has no zone.
  @visibleForTesting
  String? customerZoneTopic() {
    final int? zoneId = AddressHelper.getUserAddressFromSharedPref()?.zoneId;
    return zoneId == null ? null : 'zone_${zoneId}_customer';
  }

  @override
  bool isLoggedIn() {
    return sharedPreferences.containsKey(AppConstants.token);
  }

  @override
  Future<bool> saveSharedPrefGuestId(String id) async {
    return await sharedPreferences.setString(AppConstants.guestId, id);
  }

  @override
  String getSharedPrefGuestId() {
    return sharedPreferences.getString(AppConstants.guestId) ?? "";
  }

  @override
  Future<bool> clearSharedPrefGuestId() async {
    return await sharedPreferences.remove(AppConstants.guestId);
  }

  @override
  bool isGuestLoggedIn() {
    return sharedPreferences.containsKey(AppConstants.guestId);
  }

  @override
  Future<bool> clearSharedAddress() async {
    await sharedPreferences.remove(AppConstants.userAddress);
    return true;
  }

  @override
  Future<bool> clearSharedData({bool removeToken = true}) async {
    if(!GetPlatform.isWeb) {
      FirebaseMessaging.instance.unsubscribeFromTopic(AppConstants.topic);
      final String? zoneTopic = customerZoneTopic();
      if(zoneTopic != null) {
        FirebaseMessaging.instance.unsubscribeFromTopic(zoneTopic);
      }
      if(removeToken){
        apiClient.postData(AppConstants.tokenUri, {"_method": "put", "cm_firebase_token": '@'}, handleError: false);
      }
    }
    sharedPreferences.remove(AppConstants.token);
    sharedPreferences.remove(AppConstants.guestId);
    sharedPreferences.setStringList(AppConstants.cartList, []);
    apiClient.token = null;
    await guestLogin();
    if(sharedPreferences.getString(AppConstants.userAddress) != null){
      AddressModel? addressModel = AddressModel.fromJson(jsonDecode(sharedPreferences.getString(AppConstants.userAddress)!));
      apiClient.updateHeader(
        null, addressModel.zoneIds, null, sharedPreferences.getString(AppConstants.languageCode), null,
        addressModel.latitude, addressModel.longitude,
      );
    }
    return true;
  }

  @override
  Future<void> saveUserNumberAndPassword(String number, String password, String countryCode) async {
    try {
      await sharedPreferences.setString(AppConstants.userPassword, password);
      await sharedPreferences.setString(AppConstants.userNumber, number);
      await sharedPreferences.setString(AppConstants.userCountryCode, countryCode);
    } catch (e) {
      rethrow;
    }
  }

  @override
  String getUserNumber() {
    return sharedPreferences.getString(AppConstants.userNumber) ?? "";
  }

  @override
  String getUserCountryCode() {
    return sharedPreferences.getString(AppConstants.userCountryCode) ?? "";
  }

  @override
  String getUserPassword() {
    return sharedPreferences.getString(AppConstants.userPassword) ?? "";
  }

  @override
  Future<bool> clearUserNumberAndPassword() async {
    await sharedPreferences.remove(AppConstants.userPassword);
    await sharedPreferences.remove(AppConstants.userCountryCode);
    return await sharedPreferences.remove(AppConstants.userNumber);
  }

  @override
  String getUserToken() {
    return sharedPreferences.getString(AppConstants.token) ?? "";
  }

  @override
  Future<Response> updateZone() async {
    return await apiClient.getData(AppConstants.updateZoneUri);
  }

  @override
  Future<bool> saveGuestContactNumber(String number) async {
    return await sharedPreferences.setString(AppConstants.guestNumber, number);
  }

  @override
  String getGuestContactNumber() {
    return sharedPreferences.getString(AppConstants.guestNumber) ?? "";
  }

  @override
  Future<bool> saveDmTipIndex(String index) async {
    return await sharedPreferences.setString(AppConstants.dmTipIndex, index);
  }

  @override
  String getDmTipIndex() {
    return sharedPreferences.getString(AppConstants.dmTipIndex) ?? "";
  }

  @override
  Future<bool> saveEarningPoint(String point) async {
    return await sharedPreferences.setString(AppConstants.earnPoint, point);
  }

  @override
  String getEarningPint() {
    return sharedPreferences.getString(AppConstants.earnPoint) ?? "";
  }

  @override
  Future<void> setNotificationActive(bool isActive) async {
    if(isActive) {
      await updateToken();
    }else {
      if(!GetPlatform.isWeb) {
        await updateToken(notificationDeviceToken: '@');
        FirebaseMessaging.instance.unsubscribeFromTopic(AppConstants.topic);
        final String? zoneTopic = customerZoneTopic();
        if(isLoggedIn() && zoneTopic != null) {
          FirebaseMessaging.instance.unsubscribeFromTopic(zoneTopic);
        }
      }
    }
    sharedPreferences.setBool(AppConstants.notification, isActive);
  }

  @override
  Future add(value) {
    throw UnimplementedError();
  }

  @override
  Future delete(int? id) {
    throw UnimplementedError();
  }

  @override
  Future get(String? id) {
    throw UnimplementedError();
  }

  @override
  Future getList({int? offset}) {
    throw UnimplementedError();
  }

  @override
  Future update(Map<String, dynamic> body, int? id) {
    throw UnimplementedError();
  }

}