// Auth-token log redaction.
// ApiClient printed the stored session token at construction ("Token: ...") and
// logged the full Authorization header on every request plus raw request and
// response bodies (login/social-login bodies carry `token`/`access_token`).
// The constructor print is removed. Logged headers and bodies now go through
// LogRedactor, and the values actually sent are unchanged. All tokens here are
// synthetic test values.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonjoin/api/api_client.dart';
import 'package:moonjoin/api/log_redactor.dart';
import 'package:moonjoin/util/app_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _session = 'synthetic-session-token-AAA111';
const String _issued = 'synthetic-issued-token-BBB222';
const String _social = 'synthetic-provider-token-CCC333';

Future<List<String>> _capturePrints(Future<void> Function() body) async {
  final List<String> lines = <String>[];
  await runZoned(body, zoneSpecification: ZoneSpecification(
    print: (Zone self, ZoneDelegate parent, Zone zone, String line) => lines.add(line),
  ));
  return lines;
}

void main() {
  group('LogRedactor', () {
    test('masks the Authorization value but keeps the scheme and other headers', () {
      final Map<String, String> original = <String, String>{'Authorization': 'Bearer $_session', 'zoneId': '[7]'};
      final Map<String, String> logged = LogRedactor.headers(original);
      expect(logged, <String, String>{'Authorization': 'Bearer <redacted>', 'zoneId': '[7]'});
      expect(original['Authorization'], 'Bearer $_session', reason: 'the real header map is not modified');
      expect(LogRedactor.headers(<String, String>{'authorization': _session})['authorization'], '<redacted>');
    });

    test('masks token keys at any depth and leaves everything else', () {
      final Map<String, dynamic> original = <String, dynamic>{
        'token': _issued, 'is_phone_verified': 1,
        'data': <String, dynamic>{'Access_Token': _social, 'list': <dynamic>[<String, dynamic>{'refresh_token': 'r', 'id': 3}]},
        'cm_firebase_token': 'fcm', 'token_type': null,
      };
      final dynamic logged = LogRedactor.body(original);
      expect(jsonEncode(logged), isNot(contains(_issued)));
      expect(jsonEncode(logged), isNot(contains(_social)));
      expect(logged['token'], '<redacted>');
      expect(logged['data']['Access_Token'], '<redacted>');
      expect(logged['data']['list'][0], <String, dynamic>{'refresh_token': '<redacted>', 'id': 3});
      expect(logged['is_phone_verified'], 1);
      expect(logged['cm_firebase_token'], 'fcm');
      expect(original['token'], _issued, reason: 'the real body is not modified');
      expect(LogRedactor.body('plain text'), 'plain text');
      expect(LogRedactor.body(null), isNull);
    });
  });

  group('ApiClient debug logs', () {
    late SharedPreferences prefs;
    final List<http.Request> sent = <http.Request>[];
    final MockClient client = MockClient((http.Request request) async {
      sent.add(request);
      return http.Response(jsonEncode(<String, dynamic>{'token': _issued, 'is_phone_verified': 1}), 200, request: request);
    });

    setUp(() async {
      sent.clear();
      SharedPreferences.setMockInitialValues(<String, Object>{AppConstants.token: _session});
      prefs = await SharedPreferences.getInstance();
    });

    tearDown(Get.reset);

    test('construction no longer prints the token', () async {
      final List<String> lines = await _capturePrints(() async {
        ApiClient(appBaseUrl: 'https://api.test', sharedPreferences: prefs);
      });
      expect(lines.join('\n'), isNot(contains(_session)));
      expect(lines.where((String l) => l.startsWith('Token:')), isEmpty);
    });

    test('post/put/delete logs never contain any token; requests still carry the real values', () async {
      late ApiClient api;
      final List<String> lines = await _capturePrints(() => http.runWithClient(() async {
        api = ApiClient(appBaseUrl: 'https://api.test', sharedPreferences: prefs);
        await api.postData('/api/v1/auth/social-login', <String, dynamic>{'token': _social, 'medium': 'google'}, handleError: false);
        await api.putData('/api/v1/customer/cm-firebase-token', <String, dynamic>{'_method': 'put'}, handleError: false);
        await api.deleteData('/api/v1/customer/remove-account', handleError: false);
      }, () => client));

      final String output = lines.join('\n');
      expect(output, contains('====> API Call: /api/v1/auth/social-login'));
      expect(output, contains('Bearer <redacted>'));
      expect(output, contains('====> API Response: [200]'));
      for(final String secret in <String>[_session, _issued, _social]) {
        expect(output, isNot(contains(secret)), reason: 'no log line may contain a token');
      }

      expect(sent, hasLength(3));
      for(final http.Request request in sent) {
        expect(request.headers['Authorization'], 'Bearer $_session', reason: 'authorization behavior unchanged');
      }
      expect(jsonDecode(sent.first.body)['token'], _social, reason: 'request body unchanged');
      expect(api.getHeader()['Authorization'], 'Bearer $_session');
    });

    test('source guard: no unredacted header/body/token log remains in ApiClient', () {
      final String source = File('lib/api/api_client.dart').readAsStringSync();
      expect(source, isNot(contains("print('Token")));
      final Iterable<String> headerLogs = source.split('\n').where((String l) => l.contains('Header: '));
      expect(headerLogs, hasLength(5));
      for(final String line in headerLogs) {
        expect(line, contains('LogRedactor.headers('), reason: line.trim());
      }
      final Iterable<String> rawBodyLogs = source.split('\n').where((String l) =>
          (l.contains('API Body: ') && !l.contains('LogRedactor.body(')) || l.contains("print('\${response0.body"));
      expect(rawBodyLogs, isEmpty, reason: 'body logs must go through LogRedactor.body');
      expect(RegExp(r'LogRedactor\.body\(').allMatches(source), hasLength(4));
    });
  });
}
