/// The `realtime` block of `GET /api/v1/config` (backend `RealtimeClientConfig`).
///
/// Public values only: the socket endpoint and the public Reverb application key,
/// which identifies the app on the socket and is not a credential.
///
/// Parsing is defensive. A value of the wrong type or shape becomes null, and any
/// missing or unusable value makes [isRiderLocationUsable] false, so the app falls
/// back to HTTP tracking. There is deliberately NO insecure fallback: a scheme other
/// than `wss`, or a missing host, port or key, never yields a connectable endpoint.
class RealtimeConfigModel {
  /// `realtime.rider_location_enabled`. True only for a JSON `true` (or `1`).
  final bool riderLocationEnabled;

  /// A bare host name (no scheme, path or port), lower case, or null.
  final String? host;

  /// 1..65535, or null.
  final int? port;

  /// Always `wss` when usable. Any other value is kept as null.
  final String? scheme;

  /// The public Reverb application key, or null.
  final String? key;

  const RealtimeConfigModel({
    required this.riderLocationEnabled,
    this.host,
    this.port,
    this.scheme,
    this.key,
  });

  static final RegExp _bareHost = RegExp(r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*$');

  /// Null when [json] is not a JSON object (block absent or malformed).
  static RealtimeConfigModel? tryParse(Object? json) {
    if (json is! Map) return null;
    final Object? enabled = json['rider_location_enabled'];
    return RealtimeConfigModel(
      riderLocationEnabled: enabled == true || enabled == 1,
      host: _parseHost(json['host']),
      port: _parsePort(json['port']),
      scheme: json['scheme'] is String && (json['scheme'] as String).trim().toLowerCase() == 'wss' ? 'wss' : null,
      key: json['key'] is String && (json['key'] as String).trim().isNotEmpty ? (json['key'] as String).trim() : null,
    );
  }

  static String? _parseHost(Object? value) {
    if (value is! String) return null;
    final String host = value.trim().toLowerCase();
    return _bareHost.hasMatch(host) ? host : null;
  }

  static int? _parsePort(Object? value) {
    final int? port = value is int ? value : (value is String ? int.tryParse(value.trim()) : null);
    return (port != null && port >= 1 && port <= 65535) ? port : null;
  }

  /// The feature is on AND the endpoint is complete and secure.
  bool get isRiderLocationUsable => riderLocationEnabled && host != null && port != null && scheme == 'wss' && key != null;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'rider_location_enabled': riderLocationEnabled,
    'host': host,
    'port': port,
    'scheme': scheme,
    'key': key,
  };
}
