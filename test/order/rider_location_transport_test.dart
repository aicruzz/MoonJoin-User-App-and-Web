// P3a: the production transport over the REAL dart_pusher_channels 1.3.1 client.
// A scripted in-memory Pusher server stands in for Reverb, and http.runWithClient
// captures the package's authorization POST. Also proves, on a real local socket,
// that native handshakes carry `Origin: https://moonjoin.com` and Web sends none.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonjoin/common/models/realtime_config_model.dart';
import 'package:moonjoin/features/order/realtime/connector/realtime_socket_connector.dart' as platform;
import 'package:moonjoin/features/order/realtime/connector/realtime_socket_connector_web.dart' as web;
import 'package:moonjoin/features/order/realtime/rider_location_transport.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

const RealtimeConfigModel _config = RealtimeConfigModel(
  riderLocationEnabled: true, host: 'admin.moonjoin.com', port: 443, scheme: 'wss', key: 'moonjoin-key',
);
const String _channel = 'private-order.100045.rider-location';

/// One socket of the fake server: what the client sent, and a way to push frames.
class _FakeSocket implements WebSocketChannel {
  final StreamController<dynamic> _toClient = StreamController<dynamic>();
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];
  bool closedByClient = false;
  late final WebSocketSink _sink = _FakeSink(this);

  void push(Map<String, dynamic> frame) {
    if (!_toClient.isClosed) _toClient.add(jsonEncode(frame));
  }

  void serverClose() {
    if (!_toClient.isClosed) _toClient.close();
  }

  Iterable<Map<String, dynamic>> sentEvents(String name) => sent.where((Map<String, dynamic> e) => e['event'] == name);

  @override
  Stream<dynamic> get stream => _toClient.stream;
  @override
  WebSocketSink get sink => _sink;
  @override
  Future<void> get ready => Future<void>.value();
  @override
  String? get protocol => null;
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSink implements WebSocketSink {
  final _FakeSocket socket;
  _FakeSink(this.socket);
  @override
  void add(dynamic data) => socket.sent.add(jsonDecode(data as String) as Map<String, dynamic>);
  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    socket.closedByClient = true;
    socket.serverClose();
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Scripted Reverb: establishes every connection (unless told not to) and confirms
/// every authorized subscription.
class _FakeReverb {
  final List<_FakeSocket> sockets = <_FakeSocket>[];
  final List<Uri> uris = <Uri>[];
  bool establish = true;

  WebSocketChannel connect(Uri uri) {
    uris.add(uri);
    final _FakeSocket socket = _FakeSocket();
    sockets.add(socket);
    final int n = sockets.length;
    scheduleMicrotask(() {
      if (!establish) {
        socket.serverClose();
        return;
      }
      socket.push(<String, dynamic>{
        'event': 'pusher:connection_established',
        'data': jsonEncode(<String, dynamic>{'socket_id': '1234.$n', 'activity_timeout': 120}),
      });
    });
    _watchSubscribe(socket);
    return socket;
  }

  void _watchSubscribe(_FakeSocket socket) {
    Timer.periodic(const Duration(milliseconds: 2), (Timer t) {
      if (socket._toClient.isClosed) {
        t.cancel();
        return;
      }
      final Iterable<Map<String, dynamic>> subs = socket.sentEvents('pusher:subscribe');
      if (subs.isNotEmpty && !socket.sent.any((Map<String, dynamic> e) => e['_acked'] == true)) {
        socket.sent.add(<String, dynamic>{'_acked': true});
        socket.push(<String, dynamic>{'event': 'pusher_internal:subscription_succeeded', 'channel': _channel, 'data': '{}'});
      }
    });
  }

  _FakeSocket get last => sockets.last;
}

Future<void> _until(bool Function() condition, {String reason = ''}) async {
  final DateTime deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('timed out: $reason');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

class _Harness {
  final _FakeReverb reverb = _FakeReverb();
  final List<http.Request> authRequests = <http.Request>[];
  final List<Object?> events = <Object?>[];
  final List<List<Object?>> stops = <List<Object?>>[];
  int authStatus = 200;
  late final PusherRiderLocationTransport transport;

  _Harness({int maxReconnects = 10}) {
    transport = PusherRiderLocationTransport(
      RiderLocationChannelSpec.build(config: _config, orderId: 100045, token: 'customer-token')!,
      connector: reverb.connect,
      minimumReconnectDelay: const Duration(milliseconds: 1),
      maxReconnectsWithoutConnection: maxReconnects,
    );
  }

  late final MockClient client = MockClient((http.Request request) async {
    authRequests.add(request);
    if (authStatus != 200) return http.Response('{"errors":[{"code":"access_denied"}]}', authStatus);
    return http.Response('{"auth":"moonjoin-key:signature"}', 200);
  });

  /// Runs [body] with the package's top-level `http.post` routed to [client].
  Future<void> run(Future<void> Function() body) => http.runWithClient(body, () => client);

  void start() => transport.start(
    onEvent: events.add,
    onStopped: (RiderLocationStopReason reason, int? code) => stops.add(<Object?>[reason, code]),
  );
}

Map<String, dynamic> _locationFrame({double lat = 6.5}) => <String, dynamic>{
  'event': 'rider.location',
  'channel': _channel,
  'data': jsonEncode(<String, dynamic>{'order_id': 100045, 'latitude': lat, 'longitude': 3.3, 'recorded_at': '2026-12-11T10:00:00+01:00'}),
};

void main() {
  group('RiderLocationChannelSpec', () {
    test('exact configured WSS endpoint; never ws:// or port 6001', () {
      final RiderLocationChannelSpec spec = RiderLocationChannelSpec.build(config: _config, orderId: 100045, token: 'customer-token')!;
      expect(spec.socketUri.scheme, 'wss');
      expect(spec.socketUri.host, 'admin.moonjoin.com');
      expect(spec.socketUri.port, 443);
      expect(spec.socketUri.path, '/app/moonjoin-key');
      expect(spec.socketUri.queryParameters['protocol'], isNotEmpty);
      expect(spec.socketUri.toString(), isNot(contains('6001')));
      expect(spec.socketUri.toString(), startsWith('wss://admin.moonjoin.com'));
      expect(spec.channelName, _channel);
      expect(spec.channelName, isNot(contains('dm_location_')));
    });

    test('authorization: the customer endpoint with Bearer token and Accept', () {
      final RiderLocationChannelSpec spec = RiderLocationChannelSpec.build(config: _config, orderId: 100045, token: ' customer-token ')!;
      expect(spec.authorizationEndpoint.toString(), 'https://admin.moonjoin.com/api/v1/customer/broadcasting/auth');
      expect(spec.authorizationHeaders, <String, String>{'Authorization': 'Bearer customer-token', 'Accept': 'application/json'});
    });

    test('no spec at all without a usable secure config or a token (no insecure fallback)', () {
      expect(RiderLocationChannelSpec.build(config: null, orderId: 1, token: 't'), isNull);
      expect(RiderLocationChannelSpec.build(config: const RealtimeConfigModel(riderLocationEnabled: false, host: 'admin.moonjoin.com', port: 443, scheme: 'wss', key: 'k'), orderId: 1, token: 't'), isNull);
      expect(RiderLocationChannelSpec.build(config: const RealtimeConfigModel(riderLocationEnabled: true, host: 'admin.moonjoin.com', port: 6001, scheme: null, key: 'k'), orderId: 1, token: 't'), isNull);
      expect(RiderLocationChannelSpec.build(config: _config, orderId: 1, token: '  '), isNull);
    });
  });

  group('platform connector', () {
    test('native (this VM) declares the explicit Origin; Web declares none', () {
      expect(platform.realtimeHandshakeHeaders(), <String, String>{'Origin': 'https://moonjoin.com'});
      expect(web.realtimeHandshakeHeaders(), isEmpty);
    });

    test('a real native handshake carries Origin: https://moonjoin.com', () async {
      final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final Completer<String?> origin = Completer<String?>();
      server.listen((HttpRequest request) async {
        if (!origin.isCompleted) origin.complete(request.headers.value('origin'));
        final WebSocket socket = await WebSocketTransformer.upgrade(request);
        await socket.close();
      });
      // Loopback test server only: production endpoints are always wss (see above).
      final WebSocketChannel channel = platform.connectRealtimeSocket(Uri.parse('ws://127.0.0.1:${server.port}/app/k'));
      expect(await origin.future.timeout(const Duration(seconds: 5)), 'https://moonjoin.com');
      await channel.sink.close();
      await server.close(force: true);
    });
  });

  group('PusherRiderLocationTransport (real dart_pusher_channels client)', () {
    test('connects to the spec URI, authorizes exactly, subscribes, delivers events', () async {
      final _Harness h = _Harness();
      await h.run(() async {
        h.start();
        await _until(() => h.reverb.sockets.isNotEmpty && h.reverb.last.sentEvents('pusher:subscribe').isNotEmpty, reason: 'subscribe');

        expect(h.reverb.uris.single.scheme, 'wss');
        expect(h.reverb.uris.single.host, 'admin.moonjoin.com');
        expect(h.reverb.uris.single.path, '/app/moonjoin-key');

        final http.Request auth = h.authRequests.single;
        expect(auth.method, 'POST');
        expect(auth.url.toString(), 'https://admin.moonjoin.com/api/v1/customer/broadcasting/auth');
        expect(auth.headers['Authorization'], 'Bearer customer-token');
        expect(auth.headers['Accept'], 'application/json');
        expect(auth.headers['content-type'], startsWith('application/x-www-form-urlencoded'));
        expect(auth.bodyFields, <String, String>{'socket_id': '1234.1', 'channel_name': _channel});

        final Map<String, dynamic> subscribe = h.reverb.last.sentEvents('pusher:subscribe').single;
        final Map<String, dynamic> data = subscribe['data'] is String ? jsonDecode(subscribe['data'] as String) as Map<String, dynamic> : subscribe['data'] as Map<String, dynamic>;
        expect(data['channel'], _channel);
        expect(data['auth'], 'moonjoin-key:signature');

        await Future<void>.delayed(const Duration(milliseconds: 20));
        h.reverb.last.push(_locationFrame());
        await _until(() => h.events.isNotEmpty, reason: 'event');
        expect(jsonDecode(h.events.single as String)['order_id'], 100045);

        // Other channels' and other events' frames are not delivered.
        h.reverb.last.push(<String, dynamic>{'event': 'rider.location', 'channel': 'private-order.999.rider-location', 'data': '{}'});
        h.reverb.last.push(<String, dynamic>{'event': 'something.else', 'channel': _channel, 'data': '{}'});
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(h.events, hasLength(1));
        expect(h.stops, isEmpty);
        await h.transport.close();
      });
    });

    test('reconnects and re-subscribes; one listener, no duplicate events', () async {
      final _Harness h = _Harness();
      await h.run(() async {
        h.start();
        await _until(() => h.reverb.sockets.isNotEmpty && h.reverb.last.sentEvents('pusher:subscribe').isNotEmpty, reason: 'first subscribe');
        await Future<void>.delayed(const Duration(milliseconds: 20));

        h.reverb.last.serverClose(); // network drop
        await _until(() => h.reverb.sockets.length == 2 && h.reverb.last.sentEvents('pusher:subscribe').isNotEmpty, reason: 're-subscribe');
        expect(h.authRequests, hasLength(2), reason: 'a fresh socket id needs a fresh signature');
        expect(h.authRequests.last.bodyFields['socket_id'], '1234.2');
        expect(h.reverb.last.sentEvents('pusher:subscribe'), hasLength(1));

        await Future<void>.delayed(const Duration(milliseconds: 20));
        h.reverb.last.push(_locationFrame(lat: 6.7));
        await _until(() => h.events.isNotEmpty, reason: 'event after reconnect');
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(h.events, hasLength(1), reason: 'exactly one bound listener');
        await h.transport.close();
      });
    });

    for (final int status in <int>[401, 403, 404]) {
      test('$status from the authorization endpoint stops realtime as rejected', () async {
        final _Harness h = _Harness()..authStatus = status;
        await h.run(() async {
          h.start();
          await _until(() => h.stops.isNotEmpty, reason: 'stop');
          expect(h.stops.single, <Object?>[RiderLocationStopReason.authorizationRejected, status]);
          await _until(() => h.reverb.last.closedByClient, reason: 'socket closed');
          await Future<void>.delayed(const Duration(milliseconds: 50));
          expect(h.reverb.sockets, hasLength(1), reason: 'no reconnect loop after a refusal');
        });
      });
    }

    test('other authorization failures (500) stop realtime as failed', () async {
      final _Harness h = _Harness()..authStatus = 500;
      await h.run(() async {
        h.start();
        await _until(() => h.stops.isNotEmpty, reason: 'stop');
        expect(h.stops.single, <Object?>[RiderLocationStopReason.authorizationFailed, 500]);
      });
    });

    test('a Pusher 4xxx error (e.g. origin not allowed) stops instead of looping', () async {
      final _Harness h = _Harness();
      await h.run(() async {
        h.start();
        await _until(() => h.reverb.sockets.isNotEmpty, reason: 'socket');
        await Future<void>.delayed(const Duration(milliseconds: 10));
        h.reverb.last.push(<String, dynamic>{'event': 'pusher:error', 'data': <String, dynamic>{'code': 4009, 'message': 'Origin not allowed'}});
        await _until(() => h.stops.isNotEmpty, reason: 'stop');
        expect(h.stops.single, <Object?>[RiderLocationStopReason.connectionFailed, 4009]);
      });
    });

    test('a server that never establishes stops after the bounded attempts', () async {
      final _Harness h = _Harness(maxReconnects: 3);
      h.reverb.establish = false;
      await h.run(() async {
        h.start();
        await _until(() => h.stops.isNotEmpty, reason: 'stop');
        expect(h.stops.single.first, RiderLocationStopReason.connectionFailed);
        final int attempts = h.reverb.sockets.length;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(h.reverb.sockets.length, attempts, reason: 'no more attempts after stopping');
        expect(h.authRequests, isEmpty);
      });
    });

    test('close is idempotent, closes the socket and delivers nothing afterwards', () async {
      final _Harness h = _Harness();
      await h.run(() async {
        h.start();
        await _until(() => h.reverb.sockets.isNotEmpty && h.reverb.last.sentEvents('pusher:subscribe').isNotEmpty, reason: 'subscribe');
        final _FakeSocket socket = h.reverb.last;
        await h.transport.close();
        await h.transport.close();
        expect(socket.closedByClient, isTrue);
        socket.push(_locationFrame());
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(h.events, isEmpty);
        expect(h.stops, isEmpty, reason: 'a deliberate close is not reported as a failure');
        expect(h.reverb.sockets, hasLength(1), reason: 'no reconnect after close');
      });
    });
  });
}
