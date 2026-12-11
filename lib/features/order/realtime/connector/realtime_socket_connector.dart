// Opens the realtime WebSocket for the current platform.
//
// Native (dart:io available): an explicit `Origin: https://moonjoin.com` header,
// which production Reverb's origin check requires. Web: the browser supplies the
// page's Origin itself and it must not be overridden, so no header is sent.
//
// The conditional export keeps `dart:io` out of the Web compilation path.
export 'realtime_socket_connector_web.dart'
    if (dart.library.io) 'realtime_socket_connector_io.dart';
