import 'package:moonjoin/util/app_constants.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Native handshake headers: the explicit Origin production Reverb accepts.
Map<String, String> realtimeHandshakeHeaders() => const <String, String>{'Origin': AppConstants.realtimeNativeOrigin};

WebSocketChannel connectRealtimeSocket(Uri uri) => IOWebSocketChannel.connect(
  uri,
  headers: realtimeHandshakeHeaders(),
  connectTimeout: const Duration(seconds: 15),
);
