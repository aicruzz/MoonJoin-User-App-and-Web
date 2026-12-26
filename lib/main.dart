import 'dart:async';
import 'dart:ui';
import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';
import 'package:moonjoin/features/auth/controllers/auth_controller.dart';
import 'package:moonjoin/features/cart/controllers/cart_controller.dart';
import 'package:moonjoin/features/language/controllers/language_controller.dart';
import 'package:moonjoin/features/splash/controllers/splash_controller.dart';
import 'package:moonjoin/common/controllers/theme_controller.dart';
import 'package:moonjoin/features/notification/domain/models/notification_body_model.dart';
import 'package:moonjoin/helper/address_helper.dart';
import 'package:moonjoin/helper/auth_helper.dart';
import 'package:moonjoin/helper/notification_helper.dart';
import 'package:moonjoin/helper/responsive_helper.dart';
import 'package:moonjoin/helper/route_helper.dart';
import 'package:moonjoin/theme/dark_theme.dart';
import 'package:moonjoin/theme/light_theme.dart';
import 'package:moonjoin/util/app_constants.dart';
import 'package:moonjoin/util/messages.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:moonjoin/features/home/widgets/cookies_view.dart';
import 'helper/get_di.dart' as di;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_web_plugins/url_strategy.dart';

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();

/// How long the website waits for Firebase before it opens without it.
const Duration webFirebaseStartupLimit = Duration(seconds: 5);

/// Waits for [initialize], but never longer than [limit], and never throws.
/// Returns whether Firebase was ready in time.
///
/// Website only. Firebase Auth reads the browser's IndexedDB before it reports
/// ready, and Safari can leave that database locked after interrupted page loads.
/// The wait then never ended and the loading screen stayed for good.
///
/// Nothing is cancelled: a slow start finishes in the background, and Google and
/// phone sign-in, the website's only uses of Firebase, work from then on.
@visibleForTesting
Future<bool> waitForWebFirebase(Future<Object?> Function() initialize, {Duration limit = webFirebaseStartupLimit}) async {
  try {
    await initialize().timeout(limit);
    return true;
  } catch (e) {
    debugPrint('Website opened before Firebase was ready: $e');
    return false;
  }
}

/// How long the website waits for Facebook's sign-in script before it opens without it.
const Duration webFacebookStartupLimit = Duration(seconds: 5);

/// Waits for [initialize], but never longer than [limit], and never throws.
/// Returns whether Facebook sign-in was ready in time.
///
/// Website only. The plugin waits for the script's load event and ignores its error
/// event, so a script stopped by a content blocker left the loading screen for good.
///
/// Nothing is cancelled: a slow script still finishes in the background, and Facebook
/// sign-in works from then on. Until then the plugin refuses it; no other method uses it.
@visibleForTesting
Future<bool> waitForWebFacebook(Future<void> Function() initialize, {Duration limit = webFacebookStartupLimit}) async {
  try {
    await initialize().timeout(limit);
    return true;
  } catch (e) {
    debugPrint('Website opened before Facebook sign-in was ready: $e');
    return false;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (kIsWeb) {
    usePathUrlStrategy();
  }
  /*///Pass all uncaught "fatal" errors from the framework to Crashlytics
  FlutterError.onError = (errorDetails) {
    FirebaseCrashlytics.instance.recordFlutterFatalError(errorDetails);
  };


  ///Pass all uncaught asynchronous errors that aren't handled by the Flutter framework to Crashlytics
  PlatformDispatcher.instance.onError = (error, stack) {
    FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    return true;
  };*/

  if(GetPlatform.isWeb){
    await waitForWebFirebase(() => Firebase.initializeApp(options: const FirebaseOptions(
        apiKey: "AIzaSyBGEnFwuoMTj1dmAcgf4tlkWC6A8txWE3c",
        authDomain: "moonjoin-870e5.firebaseapp.com",
        projectId: "moonjoin-870e5",
        storageBucket: "moonjoin-870e5.firebasestorage.app",
        messagingSenderId: "423147747880",
        appId: "1:423147747880:web:285792fec0541c34df931d"
    )));
  } else if(GetPlatform.isAndroid) {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: "AIzaSyAhtx-Oz6_7UEedH3Yg-wlGlaJpapN91x0",
        appId: "1:423147747880:android:943a09632bad4f9ddf931d",
        messagingSenderId: "423147747880",
        projectId: "moonjoin-870e5",
      ),
    );
  } else {
    await Firebase.initializeApp();
  }

  Map<String, Map<String, String>> languages = await di.init();

  NotificationBodyModel? body;
  try {
    if (GetPlatform.isMobile) {
      final RemoteMessage? remoteMessage = await FirebaseMessaging.instance.getInitialMessage();
      if (remoteMessage != null) {
        body = NotificationHelper.convertNotification(remoteMessage.data);
      }
      await NotificationHelper.initialize(flutterLocalNotificationsPlugin);
      FirebaseMessaging.onBackgroundMessage(myBackgroundMessageHandler);
    }
  }catch(_) {}

  if (ResponsiveHelper.isWeb()) {
    await waitForWebFacebook(() => FacebookAuth.instance.webAndDesktopInitialize(
      appId: "623734130303884",
      cookie: true,
      xfbml: true,
      version: "v15.0",
    ));
  }

  runApp(MyApp(languages: languages, body: body));
}

class MyApp extends StatefulWidget {
  final Map<String, Map<String, String>>? languages;
  final NotificationBodyModel? body;
  const MyApp({super.key, required this.languages, required this.body});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {

  @override
  void initState() {
    super.initState();

    _route();
  }

  void _route() async {
    if(GetPlatform.isWeb) {
       Get.find<SplashController>().initSharedData();
      if(AddressHelper.getUserAddressFromSharedPref() != null && AddressHelper.getUserAddressFromSharedPref()!.zoneIds == null) {
        Get.find<AuthController>().clearSharedAddress();
      }

      if(!AuthHelper.isLoggedIn() && !AuthHelper.isGuestLoggedIn()) {
        await Get.find<AuthController>().guestLogin();
      }

      if((AuthHelper.isLoggedIn() || AuthHelper.isGuestLoggedIn()) && Get.find<SplashController>().cacheModule != null) {
        Get.find<CartController>().getCartDataOnline();
      }

      Get.find<SplashController>().getConfigData(loadLandingData: (GetPlatform.isWeb && AddressHelper.getUserAddressFromSharedPref() == null), fromMainFunction: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<ThemeController>(builder: (themeController) {
      return GetBuilder<LocalizationController>(builder: (localizeController) {
        return GetBuilder<SplashController>(builder: (splashController) {
          return (GetPlatform.isWeb && splashController.configModel == null) ? const SizedBox() : GetMaterialApp(
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            navigatorKey: Get.key,
            scrollBehavior: const MaterialScrollBehavior().copyWith(
              dragDevices: {PointerDeviceKind.mouse, PointerDeviceKind.touch},
            ),
            theme: themeController.darkTheme ? dark() : light(),
            locale: localizeController.locale,
            translations: Messages(languages: widget.languages),
            fallbackLocale: Locale(AppConstants.languages[0].languageCode!, AppConstants.languages[0].countryCode),
            initialRoute: GetPlatform.isWeb ? RouteHelper.getInitialRoute() : RouteHelper.getSplashRoute(widget.body),
            getPages: RouteHelper.routes,
            defaultTransition: Transition.topLevel,
            transitionDuration: const Duration(milliseconds: 500),
            builder: (BuildContext context, widget) {
              return MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1)), child: Material(
                child: SafeArea(
                  top: false, bottom: GetPlatform.isAndroid,
                  child: Stack(children: [
                    widget!,

                    GetBuilder<SplashController>(builder: (splashController){
                      if(!splashController.savedCookiesData && !splashController.getAcceptCookiesStatus(splashController.configModel != null ? splashController.configModel!.cookiesText! : '')){
                        return ResponsiveHelper.isWeb() ? const Align(alignment: Alignment.bottomCenter, child: CookiesView()) : const SizedBox();
                      }else{
                        return const SizedBox();
                      }
                    })
                  ]),
                ),
              ));
            },
          );
        });
      });
    });
  }
}