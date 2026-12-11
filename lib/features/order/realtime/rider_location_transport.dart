import 'dart:async';

import 'package:dart_pusher_channels/dart_pusher_channels.dart';
import 'package:moonjoin/common/models/realtime_config_model.dart';
import 'package:moonjoin/features/order/realtime/connector/realtime_socket_connector.dart';
import 'package:moonjoin/util/app_constants.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Everything needed to follow one order's rider over the secure private channel.
class RiderLocationChannelSpec {
  /// The wire name of `App\Events\RiderLocationUpdated::broadcastAs()`. (Laravel Echo
  /// writes it `.rider.location`; the leading dot is Echo syntax, not part of the name.)
  static const String eventName = 'rider.location';

  final int orderId;
  final Uri socketUri;
  final String channelName;
  final Uri authorizationEndpoint;
  final Map<String, String> authorizationHeaders;

  const RiderLocationChannelSpec._({
    required this.orderId,
    required this.socketUri,
    required this.channelName,
    required this.authorizationEndpoint,
    required this.authorizationHeaders,
  });

  static String channelNameFor(int orderId) => 'private-order.$orderId.rider-location';

  /// Null unless [config] is usable: there is no insecure or default fallback.
  static RiderLocationChannelSpec? build({
    required RealtimeConfigModel? config,
    required int orderId,
    required String token,
    String baseUrl = AppConstants.baseUrl,
  }) {
    if (config == null || !config.isRiderLocationUsable || config.scheme != 'wss' || token.trim().isEmpty) return null;
    final Uri socketUri = PusherChannelsOptions.fromHost(
      scheme: 'wss',
      host: config.host!,
      key: config.key!,
      port: config.port,
    ).uri;
    return RiderLocationChannelSpec._(
      orderId: orderId,
      socketUri: socketUri,
      channelName: channelNameFor(orderId),
      authorizationEndpoint: Uri.parse('$baseUrl${AppConstants.customerBroadcastingAuthUri}'),
      // dart_pusher_channels adds `content-type: application/x-www-form-urlencoded`
      // and posts `socket_id` + `channel_name` as the form body.
      authorizationHeaders: <String, String>{
        'Authorization': 'Bearer ${token.trim()}',
        'Accept': 'application/json',
      },
    );
  }
}

enum RiderLocationStopReason {
  /// The authorization endpoint answered 401, 403 or 404 (signed out, not this
  /// customer's trackable order, or the feature is off on the server).
  authorizationRejected,

  /// Any other authorization failure (network, 5xx, unparsable answer).
  authorizationFailed,

  /// The socket could not be (re)established within the allowed attempts, or the
  /// server sent a Pusher error that forbids reconnecting (codes 4000-4099).
  connectionFailed,
}

typedef RiderLocationEventCallback = void Function(Object? data);
typedef RiderLocationStopCallback = void Function(RiderLocationStopReason reason, int? statusCode);

/// One socket + one private channel subscription. Implementations must be
/// single-use: [start] once, [close] any number of times.
abstract class RiderLocationTransport {
  void start({required RiderLocationEventCallback onEvent, required RiderLocationStopCallback onStopped});
  Future<void> close();
}

typedef RiderLocationTransportFactory = RiderLocationTransport Function(RiderLocationChannelSpec spec);

/// Production transport over dart_pusher_channels 1.3.1 with a platform connector
/// (explicit Origin on native, browser Origin on Web).
class PusherRiderLocationTransport implements RiderLocationTransport {
  final RiderLocationChannelSpec spec;
  final WebSocketChannel Function(Uri uri) _connector;
  final Duration minimumReconnectDelay;
  final int maxReconnectsWithoutConnection;

  PusherRiderLocationTransport(
    this.spec, {
    WebSocketChannel Function(Uri uri)? connector,
    this.minimumReconnectDelay = const Duration(seconds: 3),
    this.maxReconnectsWithoutConnection = 10,
  }) : _connector = connector ?? connectRealtimeSocket;

  PusherChannelsClient? _client;
  PrivateChannel? _channel;
  final List<StreamSubscription<dynamic>> _subscriptions = <StreamSubscription<dynamic>>[];
  RiderLocationStopCallback? _onStopped;
  bool _started = false;
  bool _closed = false;
  int _reconnectsWithoutConnection = 0;

  @override
  void start({required RiderLocationEventCallback onEvent, required RiderLocationStopCallback onStopped}) {
    if (_started || _closed) return;
    _started = true;
    _onStopped = onStopped;

    final PusherChannelsClient client = PusherChannelsClient.custom(
      connectionDelegate: () => RealtimeWebSocketConnection(uri: spec.socketUri, connector: _connector),
      // A failed attempt: let the package retry after [minimumReconnectDelay]; the
      // lifecycle listener below bounds the number of attempts.
      connectionErrorHandler: (Object? exception, StackTrace trace, void Function() refresh) {
        if (!_closed) refresh();
      },
      minimumReconnectDelayDuration: minimumReconnectDelay,
    );
    _client = client;

    final PrivateChannel channel = client.privateChannel(
      spec.channelName,
      authorizationDelegate: EndpointAuthorizableChannelTokenAuthorizationDelegate.forPrivateChannel(
        authorizationEndpoint: spec.authorizationEndpoint,
        headers: spec.authorizationHeaders,
        onAuthFailed: _onAuthFailed,
      ),
    );
    _channel = channel;

    // Exactly one listener of each kind for the transport's lifetime.
    _subscriptions.add(client.lifecycleStream.listen((PusherChannelsClientLifeCycleState state) {
      if (_closed) return;
      if (state == PusherChannelsClientLifeCycleState.establishedConnection) {
        _reconnectsWithoutConnection = 0;
        // (Re)subscribe after every (re)connection; a no-op once we unsubscribed.
        channel.subscribeIfNotUnsubscribed();
      } else if (state == PusherChannelsClientLifeCycleState.reconnecting) {
        _reconnectsWithoutConnection++;
        if (_reconnectsWithoutConnection > maxReconnectsWithoutConnection) {
          _stop(RiderLocationStopReason.connectionFailed, null);
        }
      }
    }));
    // Filter `eventStream` by name: in 1.3.1 `pusherErrorEventStream` maps to
    // PusherChannelsReadEvent BEFORE `whereType<PusherChannelsErrorEvent>()`, so it
    // never emits.
    _subscriptions.add(client.eventStream.where((PusherChannelsReadEvent event) => event.name == 'pusher:error')
        .listen((PusherChannelsReadEvent event) {
      if (_closed) return;
      final int? code = int.tryParse('${event.tryGetDataAsMap()?['code'] ?? ''}');
      // Pusher protocol: 4000-4099 means "do not reconnect" (e.g. origin not allowed,
      // app does not exist). Stop instead of looping.
      if (code != null && code >= 4000 && code <= 4099) {
        _stop(RiderLocationStopReason.connectionFailed, code);
      }
    }));
    _subscriptions.add(channel.bind(RiderLocationChannelSpec.eventName).listen((ChannelReadEvent event) {
      if (!_closed) onEvent(event.data);
    }));

    unawaited(client.connect().catchError((Object _) {}));
  }

  void _onAuthFailed(Object? exception, StackTrace trace) {
    if (_closed) return;
    final int? status = exception is EndpointAuthorizableChannelTokenAuthorizationException ? exception.response.statusCode : null;
    final bool rejected = status == 401 || status == 403 || status == 404;
    _stop(rejected ? RiderLocationStopReason.authorizationRejected : RiderLocationStopReason.authorizationFailed, status);
  }

  void _stop(RiderLocationStopReason reason, int? statusCode) {
    if (_closed) return;
    final RiderLocationStopCallback? callback = _onStopped;
    unawaited(close());
    callback?.call(reason, statusCode);
  }

  /// Idempotent and never throws.
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _onStopped = null;
    for (final StreamSubscription<dynamic> subscription in _subscriptions) {
      try {
        await subscription.cancel();
      } catch (_) {}
    }
    _subscriptions.clear();
    final PrivateChannel? channel = _channel;
    final PusherChannelsClient? client = _client;
    _channel = null;
    _client = null;
    try {
      channel?.unsubscribe();
    } catch (_) {}
    try {
      if (client != null && !client.isDisposed) client.dispose();
    } catch (_) {}
  }
}

/// A [PusherChannelsConnection] over a [WebSocketChannel] opened by a platform
/// connector, so native builds can send the Origin header the package's own
/// connection cannot. Behaviour otherwise mirrors `PusherChannelsWebSocketConnection`.
class RealtimeWebSocketConnection implements PusherChannelsConnection {
  final Uri uri;
  final WebSocketChannel Function(Uri uri) connector;

  RealtimeWebSocketConnection({required this.uri, required this.connector});

  WebSocketChannel? _socket;
  StreamSubscription<dynamic>? _subscription;
  bool _closed = false;

  @override
  void connect({
    required PusherChannelsConnectionOnDoneCallback onDoneCallback,
    required PusherChannelsConnectionOnErrorCallback onErrorCallback,
    required PusherChannelsConnectionOnEventCallback onEventCallback,
  }) {
    if (_closed) return;
    try {
      final WebSocketChannel socket = _socket ??= connector(uri);
      // The stream reports a failed handshake too; keep `ready` from surfacing it
      // a second time as an unhandled error.
      unawaited(socket.ready.then((_) {}, onError: (Object _) {}));
      _subscription ??= socket.stream.listen(
        (dynamic event) {
          if (!_closed) onEventCallback(event.toString());
        },
        cancelOnError: true,
        onDone: () {
          if (!_closed) onDoneCallback();
        },
        onError: (Object error, StackTrace trace) {
          if (_closed) return;
          _socket = null;
          onErrorCallback(error, trace);
        },
      );
    } catch (error, trace) {
      onErrorCallback(error, trace);
    }
  }

  @override
  void sendEvent(String eventEncoded) {
    if (_closed) return;
    try {
      _socket?.sink.add(eventEncoded);
    } catch (_) {}
  }

  @override
  void ping() => sendEvent('{"event":"pusher:ping","data":"{}"}');

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _subscription?.cancel();
    } catch (_) {}
    try {
      await _socket?.sink.close();
    } catch (_) {}
    _subscription = null;
    _socket = null;
  }
}
