import 'dart:convert';

/// One `rider.location` event on `private-order.{orderId}.rider-location`.
///
/// Backend contract (`App\Events\RiderLocationUpdated::broadcastWith`): exactly
/// `order_id` (int), `latitude` (float), `longitude` (float) and `recorded_at`
/// (ISO-8601 with a timezone offset, second precision). There is no sequence field.
class RiderLocationUpdate {
  final int orderId;
  final double latitude;
  final double longitude;

  /// The instant the rider's location was recorded, in UTC.
  final DateTime recordedAt;

  const RiderLocationUpdate({
    required this.orderId,
    required this.latitude,
    required this.longitude,
    required this.recordedAt,
  });

  /// Requires an explicit `Z` or `±hh:mm` / `±hhmm` / `±hh` offset: without one,
  /// Dart would read the time as device-local and the ordering would be wrong.
  static final RegExp _explicitOffset = RegExp(r'(Z|z|[+-]\d{2}(:?\d{2})?)$');

  /// ISO-8601 date-time fields. `DateTime.tryParse` silently rolls impossible values
  /// over (month 13 becomes January), so each field is range-checked separately.
  static final RegExp _isoFields = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[Tt ](\d{2}):(\d{2}):(\d{2})(\.\d{1,9})?(Z|z|([+-])(\d{2})(:?(\d{2}))?)$',
  );

  static bool _hasValidFields(String text) {
    final RegExpMatch? m = _isoFields.firstMatch(text);
    if (m == null) return false;
    final int year = int.parse(m.group(1)!);
    final int month = int.parse(m.group(2)!);
    final int day = int.parse(m.group(3)!);
    final int hour = int.parse(m.group(4)!);
    final int minute = int.parse(m.group(5)!);
    final int second = int.parse(m.group(6)!);
    if (month < 1 || month > 12 || day < 1 || hour > 23 || minute > 59 || second > 59) return false;
    // Day must exist in that month (e.g. no 31 April / 30 February).
    if (DateTime.utc(year, month, day).day != day) return false;
    if (m.group(9) != null) {
      final int offsetHours = int.parse(m.group(10)!);
      final int offsetMinutes = m.group(12) == null ? 0 : int.parse(m.group(12)!);
      if (offsetHours > 23 || offsetMinutes > 59) return false;
    }
    return true;
  }

  /// Parses the event's `data`, which may arrive as a JSON String or a Map.
  /// Returns null for anything malformed, for another order, or for out-of-range
  /// coordinates. Never throws.
  static RiderLocationUpdate? tryParse(Object? data, {required int expectedOrderId}) {
    try {
      Object? decoded = data;
      if (decoded is String) {
        decoded = jsonDecode(decoded);
      }
      if (decoded is! Map) return null;

      final int? orderId = _asInt(decoded['order_id']);
      if (orderId == null || orderId != expectedOrderId) return null;

      final double? latitude = _asFiniteDouble(decoded['latitude']);
      final double? longitude = _asFiniteDouble(decoded['longitude']);
      if (latitude == null || longitude == null) return null;
      if (latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) return null;

      final Object? recorded = decoded['recorded_at'];
      if (recorded is! String) return null;
      final String recordedText = recorded.trim();
      if (!_explicitOffset.hasMatch(recordedText) || !_hasValidFields(recordedText)) return null;
      final DateTime? recordedAt = DateTime.tryParse(recordedText);
      if (recordedAt == null) return null;

      return RiderLocationUpdate(
        orderId: orderId,
        latitude: latitude,
        longitude: longitude,
        recordedAt: recordedAt.toUtc(),
      );
    } catch (_) {
      return null;
    }
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is double && value.isFinite && value == value.truncateToDouble()) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static double? _asFiniteDouble(Object? value) {
    double? result;
    if (value is num) {
      result = value.toDouble();
    } else if (value is String) {
      result = double.tryParse(value.trim());
    }
    return (result != null && result.isFinite) ? result : null;
  }

  bool sameInstantAndPlace(RiderLocationUpdate other) =>
      recordedAt.isAtSameMomentAs(other.recordedAt) && latitude == other.latitude && longitude == other.longitude;
}

/// A rider position chosen for display.
class RiderPosition {
  final double latitude;
  final double longitude;
  const RiderPosition(this.latitude, this.longitude);
}

/// Keeps the newest realtime position of one order and decides which position the
/// rider marker shows when an HTTP tracking poll also reports one.
///
/// Ordering of realtime events (timestamps compared as instants):
///  - older than the last accepted event: dropped;
///  - same instant and same coordinates: dropped (exact duplicate);
///  - same instant, different coordinates: accepted, because the backend's
///    timestamps have second precision and the later-received event is newer;
///  - newer: accepted.
class RiderLocationTracker {
  /// How long a realtime position is preferred over an HTTP position that carries
  /// no timestamp. The customer `order/track` response has none today (the backend
  /// drops `last_location` from the rider payload), so the two cannot be compared as
  /// instants; within this window the realtime position is at least as recent as any
  /// poll could be, and after it the poll is used, so a stalled socket can never
  /// freeze the marker.
  static const Duration defaultRealtimePreference = Duration(seconds: 30);

  final Duration realtimePreference;
  final DateTime Function() _now;

  RiderLocationUpdate? _latest;
  DateTime? _latestReceivedAt;

  RiderLocationTracker({this.realtimePreference = defaultRealtimePreference, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  RiderLocationUpdate? get latest => _latest;

  /// True when [update] was accepted as the newest position.
  bool offer(RiderLocationUpdate update) {
    final RiderLocationUpdate? last = _latest;
    if (last != null) {
      if (update.recordedAt.isBefore(last.recordedAt)) return false;
      if (update.sameInstantAndPlace(last)) return false;
    }
    _latest = update;
    _latestReceivedAt = _now();
    return true;
  }

  /// The position the rider marker should show after an HTTP poll.
  ///
  /// [pollRecordedAt] is the poll position's own timestamp when the response has one:
  /// then the two are compared as instants and the newer wins. Without it, the realtime
  /// position wins while it is fresher than [realtimePreference]. Returns null to mean
  /// "use the poll position unchanged" (the pre-P3a behaviour).
  RiderPosition? preferredOver({DateTime? pollRecordedAt}) {
    final RiderLocationUpdate? last = _latest;
    final DateTime? receivedAt = _latestReceivedAt;
    if (last == null || receivedAt == null) return null;
    if (pollRecordedAt != null) {
      return pollRecordedAt.toUtc().isAfter(last.recordedAt) ? null : RiderPosition(last.latitude, last.longitude);
    }
    return _now().difference(receivedAt) <= realtimePreference ? RiderPosition(last.latitude, last.longitude) : null;
  }

  void reset() {
    _latest = null;
    _latestReceivedAt = null;
  }
}
