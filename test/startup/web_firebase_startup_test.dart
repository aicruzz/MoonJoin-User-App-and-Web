// The website must open even when Firebase never reports ready.
//
// Firebase Auth waits for the browser's IndexedDB. Safari can leave that database
// locked after interrupted page loads, and main() then waited for ever: no API call,
// no app, only the loading screen. The wait is now bounded, on the website only, and
// the original initialization is left running so sign-in recovers when it finishes.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonjoin/main.dart';

void main() {
  /// Runs one start-up on the test clock and reports with what, and when, it went on.
  Future<(bool?, Duration?)> start(WidgetTester tester, Future<Object?> Function() initialize) async {
    bool? ready;
    Duration? after;
    final DateTime began = tester.binding.clock.now();
    waitForWebFirebase(initialize).then((r) { ready = r; after = tester.binding.clock.now().difference(began); });
    await tester.pump(const Duration(minutes: 10));
    return (ready, after);
  }

  testWidgets('ready at once: goes on at once', (tester) async {
    expect(await start(tester, () async => 'app'), (true, Duration.zero));
  });

  testWidgets('slow but within the limit: waits for it, as before', (tester) async {
    const Duration slow = Duration(milliseconds: 4900);
    expect(await start(tester, () => Future.delayed(slow, () => 'app')), (true, slow));
  });

  testWidgets('never ready (the Safari lock): goes on at the limit', (tester) async {
    expect(await start(tester, () => Completer<Object?>().future), (false, webFirebaseStartupLimit));
  });

  testWidgets('fails, now or before returning a future: goes on at once', (tester) async {
    expect(await start(tester, () async => throw Exception('blocked')), (false, Duration.zero));
    expect(await start(tester, () => throw StateError('no script')), (false, Duration.zero));
  });

  testWidgets('recovers: a start that outlasts the limit is not cancelled and still completes', (tester) async {
    bool initialized = false;
    expect(await start(tester, () => Future.delayed(const Duration(seconds: 30), () => initialized = true)),
        (false, webFirebaseStartupLimit));
    expect(initialized, isTrue);
  });

  testWidgets('a failure after the limit does not surface as an uncaught error', (tester) async {
    // An uncaught error would fail this test.
    expect(await start(tester, () => Future.delayed(const Duration(seconds: 30), () => throw Exception('late'))),
        (false, webFirebaseStartupLimit));
  });

  testWidgets('repeated locked loads each open, and the first healthy one is ready again', (tester) async {
    for (int i = 0; i < 25; i++) {
      expect(await start(tester, () => Completer<Object?>().future), (false, webFirebaseStartupLimit));
    }
    expect(await start(tester, () async => 'app'), (true, Duration.zero));
  });

  // Push setup needs Firebase, so Android and iOS must keep waiting for it.
  test('only the website start is bounded', () {
    final String source = File('lib/main.dart').readAsStringSync();
    final String body = source.substring(source.indexOf('Future<void> main()'), source.indexOf('class MyApp'));
    expect(RegExp(r'waitForWebFirebase\(').allMatches(body).length, 1);
    expect(RegExp(r'if\(GetPlatform\.isWeb\)\{\s*await waitForWebFirebase\(\(\) => Firebase\.initializeApp\(').hasMatch(body), isTrue);
    expect(RegExp(r'await Firebase\.initializeApp\(').allMatches(body).length, 2);
  }, skip: kIsWeb ? 'reads the source file' : false);
}
