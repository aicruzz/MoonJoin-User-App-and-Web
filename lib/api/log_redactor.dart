/// Masks credentials in values that ApiClient writes to debug logs.
///
/// Only the logged copy is changed: the headers and bodies actually sent or
/// received are never modified.
class LogRedactor {
  LogRedactor._();

  static const String redacted = '<redacted>';

  /// Body keys whose values are credentials (session, social-provider and reset
  /// tokens). Compared case-insensitively.
  static const Set<String> sensitiveBodyKeys = <String>{
    'token', 'access_token', 'refresh_token', 'id_token', 'auth_token',
  };

  /// A copy of [headers] with the Authorization value masked, keeping only the
  /// scheme (e.g. `Bearer <redacted>`) so logs still show whether one was sent.
  static Map<String, String> headers(Map<String, String> headers) {
    return headers.map((String key, String value) {
      if (key.toLowerCase() != 'authorization') return MapEntry<String, String>(key, value);
      final int space = value.indexOf(' ');
      return MapEntry<String, String>(key, space > 0 ? '${value.substring(0, space)} $redacted' : redacted);
    });
  }

  /// A copy of a decoded JSON [body] (Map/List, nested) with sensitive values
  /// masked. Any other value is returned unchanged.
  static dynamic body(dynamic body) {
    if (body is Map) {
      return body.map((dynamic key, dynamic value) {
        final bool sensitive = key is String && sensitiveBodyKeys.contains(key.toLowerCase());
        return MapEntry<dynamic, dynamic>(key, sensitive && value != null ? redacted : LogRedactor.body(value));
      });
    }
    if (body is List) {
      return body.map(LogRedactor.body).toList();
    }
    return body;
  }
}
