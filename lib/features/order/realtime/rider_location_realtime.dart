import 'dart:async';

import 'package:moonjoin/common/models/realtime_config_model.dart';
import 'package:moonjoin/features/order/domain/models/order_model.dart';
import 'package:moonjoin/features/order/realtime/rider_location_eligibility.dart';
import 'package:moonjoin/features/order/realtime/rider_location_transport.dart';
import 'package:moonjoin/features/order/realtime/rider_location_update.dart';

/// P3a: the customer's live rider position for ONE order, over the secure private
/// channel `private-order.{orderId}.rider-location`. One instance per tracking screen;
/// never shared, never static.
///
/// It only supplements HTTP tracking: the tracking screen keeps its 10-second poll in
/// every case, and any realtime failure simply leaves the poll in charge.
///
/// - [sync] is called whenever eligibility may have changed (after each poll, on
///   resume). Eligible: one transport for the order. Not eligible: none.
/// - A transport that stops itself (401/403/404, other auth failure, connection
///   failure) is not retried until [clearFailure] (the screen calls it on resume).
/// - Events are parsed defensively and ordered by [tracker]; [onPosition] receives
///   only accepted, newer positions, never after [dispose].
class RiderLocationRealtime {
  final void Function(RiderLocationUpdate update) onPosition;
  final RiderLocationTransportFactory _transportFactory;
  final RiderLocationTracker tracker;

  RiderLocationRealtime({
    required this.onPosition,
    RiderLocationTransportFactory? transportFactory,
    RiderLocationTracker? tracker,
  })  : _transportFactory = transportFactory ?? ((RiderLocationChannelSpec spec) => PusherRiderLocationTransport(spec)),
        tracker = tracker ?? RiderLocationTracker();

  RiderLocationTransport? _transport;
  int? _orderId;
  RiderLocationStopReason? _failure;
  int? _failureStatusCode;
  bool _disposed = false;

  bool get isActive => _transport != null;
  bool get isDisposed => _disposed;
  RiderLocationStopReason? get failure => _failure;
  int? get failureStatusCode => _failureStatusCode;

  /// The channel to follow for these inputs, or null when the app must not subscribe.
  static RiderLocationChannelSpec? specFor({
    required RealtimeConfigModel? config,
    required bool isLoggedIn,
    required bool isGuestSession,
    required String? token,
    required int? customerId,
    required OrderModel? order,
  }) {
    final RiderLocationIneligibility? reason = RiderLocationEligibility.check(
      config: config, isLoggedIn: isLoggedIn, isGuestSession: isGuestSession,
      token: token, customerId: customerId, order: order,
    );
    if (reason != null) return null;
    return RiderLocationChannelSpec.build(config: config, orderId: order!.id!, token: token!);
  }

  /// Subscribe for [spec], or unsubscribe when it is null.
  void sync(RiderLocationChannelSpec? spec) {
    if (_disposed) return;
    if (spec == null) {
      _closeTransport();
      return;
    }
    if (_failure != null) return;
    if (_transport != null && _orderId == spec.orderId) return;

    _closeTransport();
    if (_orderId != spec.orderId) tracker.reset();
    _orderId = spec.orderId;

    final RiderLocationTransport transport;
    try {
      transport = _transportFactory(spec);
    } catch (_) {
      _failure = RiderLocationStopReason.connectionFailed;
      return;
    }
    _transport = transport;
    try {
      transport.start(
        onEvent: (Object? data) => _onEvent(transport, data),
        onStopped: (RiderLocationStopReason reason, int? statusCode) {
          if (!identical(_transport, transport)) return;
          _transport = null;
          _failure = reason;
          _failureStatusCode = statusCode;
        },
      );
    } catch (_) {
      if (identical(_transport, transport)) {
        _transport = null;
        _failure = RiderLocationStopReason.connectionFailed;
      }
      unawaited(_safeClose(transport));
    }
  }

  void _onEvent(RiderLocationTransport source, Object? data) {
    if (_disposed || !identical(_transport, source) || _orderId == null) return;
    final RiderLocationUpdate? update = RiderLocationUpdate.tryParse(data, expectedOrderId: _orderId!);
    if (update == null) return;
    if (tracker.offer(update)) {
      try {
        onPosition(update);
      } catch (_) {}
    }
  }

  /// App paused or eligibility ended: drop the socket. Polling is unaffected.
  void pause() => _closeTransport();

  /// Allow a new attempt after a self-stopped transport (used on resume).
  void clearFailure() {
    _failure = null;
    _failureStatusCode = null;
  }

  /// Idempotent; never throws; no callback is delivered afterwards.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _closeTransport();
  }

  void _closeTransport() {
    final RiderLocationTransport? transport = _transport;
    _transport = null;
    if (transport != null) unawaited(_safeClose(transport));
  }

  static Future<void> _safeClose(RiderLocationTransport transport) async {
    try {
      await transport.close();
    } catch (_) {}
  }
}
