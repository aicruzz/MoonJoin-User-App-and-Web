import 'package:web_socket_channel/web_socket_channel.dart';

/// Web handshake headers: none. The browser sends the page's Origin itself; a page
/// cannot (and must not try to) override it.
Map<String, String> realtimeHandshakeHeaders() => const <String, String>{};

WebSocketChannel connectRealtimeSocket(Uri uri) => WebSocketChannel.connect(uri);
