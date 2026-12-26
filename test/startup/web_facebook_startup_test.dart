// The website must open even when Facebook's sign-in script never loads.
//
// The plugin waits for the script's load event only. A content blocker, or a network
// failure, fires the error event instead, and main() then waited for ever. The wait is
// now bounded, on the website only, and the original load is left running so Facebook
// sign-in still becomes available when the script arrives late.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonjoin/main.dart';

/// Follows flutter_facebook_auth_web 6.1.2: ready only after the load event and init.
class _Facebook {
  final Completer<void> _load = Completer<void>();
  bool ready = false;
  int starts = 0;
  Object? initError;

  void loads(Duration after) => Timer(after, _load.complete);

  Future<void> initialize() async {
    starts++;
    await _load.future;
    if (initError != null) throw initError!;
    ready = true;
  }
}

void main() {
  /// Runs one start-up on the test clock and reports with what, and when, it went on.
  Future<(bool?, Duration?)> start(WidgetTester tester, Future<void> Function() initialize) async {
    bool? ready;
    Duration? after;
    final DateTime began = tester.binding.clock.now();
    waitForWebFacebook(initialize).then((r) { ready = r; after = tester.binding.clock.now().difference(began); });
    await tester.pump(const Duration(minutes: 10));
    return (ready, after);
  }

  test('the limit is 5 seconds', () => expect(webFacebookStartupLimit, const Duration(seconds: 5)));

  testWidgets('successful load: goes on when the script is ready, with Facebook ready', (tester) async {
    const Duration quick = Duration(milliseconds: 300);
    final _Facebook facebook = _Facebook()..loads(quick);
    expect(await start(tester, facebook.initialize), (true, quick));
    expect(facebook.ready, isTrue);
    expect(facebook.starts, 1);
  });

  testWidgets('delayed load within the limit: waits for it, as before', (tester) async {
    const Duration slow = Duration(milliseconds: 4900);
    final _Facebook facebook = _Facebook()..loads(slow);
    expect(await start(tester, facebook.initialize), (true, slow));
    expect(facebook.ready, isTrue);
  });

  testWidgets('delayed load past the limit: opens at the limit, then Facebook becomes ready', (tester) async {
    final _Facebook facebook = _Facebook()..loads(const Duration(seconds: 30));
    bool? ready;
    waitForWebFacebook(facebook.initialize).then((r) => ready = r);
    await tester.pump(const Duration(milliseconds: 4999));
    expect(ready, isNull);
    await tester.pump(const Duration(milliseconds: 1));
    expect(ready, isFalse);
    expect(facebook.ready, isFalse);
    await tester.pump(const Duration(seconds: 25));
    expect(facebook.ready, isTrue);
    expect(facebook.starts, 1);
  });

  testWidgets('blocked script (no load event, ever): opens at the limit, Facebook stays off', (tester) async {
    final _Facebook facebook = _Facebook();
    expect(await start(tester, facebook.initialize), (false, webFacebookStartupLimit));
    expect(facebook.ready, isFalse);
  });

  testWidgets('script failure: opens at once, Facebook stays off', (tester) async {
    // A blocker's empty replacement script loads, and then init has no FB to call.
    final _Facebook facebook = _Facebook()..initError = StateError('FB is undefined')..loads(Duration.zero);
    expect(await start(tester, facebook.initialize), (false, Duration.zero));
    expect(facebook.ready, isFalse);
    expect(await start(tester, () => throw StateError('no document head')), (false, Duration.zero));
  });

  testWidgets('a failure after the limit does not surface as an uncaught error', (tester) async {
    // An uncaught error would fail this test.
    final _Facebook facebook = _Facebook()..initError = StateError('late')..loads(const Duration(seconds: 30));
    expect(await start(tester, facebook.initialize), (false, webFacebookStartupLimit));
  });

  testWidgets('repeated blocked loads each open, and the first healthy one has Facebook again', (tester) async {
    for (int i = 0; i < 25; i++) {
      expect(await start(tester, _Facebook().initialize), (false, webFacebookStartupLimit));
    }
    final _Facebook facebook = _Facebook()..loads(Duration.zero);
    expect(await start(tester, facebook.initialize), (true, Duration.zero));
    expect(facebook.ready, isTrue);
  });

  testWidgets('Firebase and Facebook both stuck: the website still opens, after both limits', (tester) async {
    Duration? after;
    final DateTime began = tester.binding.clock.now();
    waitForWebFirebase(() => Completer<Object?>().future)
        .then((_) => waitForWebFacebook(_Facebook().initialize))
        .then((_) => after = tester.binding.clock.now().difference(began));
    await tester.pump(webFirebaseStartupLimit);
    await tester.pump(webFacebookStartupLimit);
    expect(after, webFirebaseStartupLimit + webFacebookStartupLimit);
  });

  test('only the website loads Facebook here, once, bounded, with the same settings', () {
    final String source = File('lib/main.dart').readAsStringSync();
    final String body = source.substring(source.indexOf('Future<void> main()'), source.indexOf('class MyApp'));
    expect('webAndDesktopInitialize('.allMatches(source).length, 1);
    expect(RegExp(
      r'if \(ResponsiveHelper\.isWeb\(\)\) \{\s*await waitForWebFacebook\(\(\) => FacebookAuth\.instance\.webAndDesktopInitialize\('
      r'\s*appId: "623734130303884",\s*cookie: true,\s*xfbml: true,\s*version: "v15\.0",\s*\)\);\s*\}\s*runApp\(',
    ).hasMatch(body), isTrue);
  }, skip: kIsWeb ? 'reads the source file' : false);
}
