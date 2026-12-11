# P3a — Customer App & Web: Secure Rider-Location Realtime

**Status:** 🧊 **IMPLEMENTED · TESTED · DOCUMENTED · FROZEN** (owner-approved 2026-12-11). Committed and pushed as a P3a-only commit on `main` (parent `f5a69c7`).
**Live verification: PENDING.** Device (iPhone/Android) and live-Web verification have **not** been performed. Production realtime delivery to the app has **not** been verified. These are the future controlled verification phases **P4a / P4b**.

**Production feature flag: OFF.** `REALTIME_RIDER_LOCATION=false` · `REALTIME_VENDOR_ORDERS=false` · `websocket_status=0`. P3a did not change it, and nothing in this phase may switch it on. With the flag OFF the shipped app behaves exactly as before P3a (HTTP polling only) and opens no socket.

**Repository:** `/Users/francisadediran/User app and web` · branch `main` · parent commit `f5a69c76055826faf4eb3f4f789dd7c7f5401fcb`

**Toolchain:** Flutter 3.47.5 / Dart 3.13.4 · `dart_pusher_channels` 1.3.1 · `web_socket_channel` 3.0.3

**Backend:** unchanged. P2b-2 contract used as given; the admin codebase was read only (event name, payload, authorizer rules, config block).

---

## What changed for the customer

Nothing visible while `REALTIME_RIDER_LOCATION=false` (production today): order tracking polls over HTTP every 10 seconds exactly as before, and **no socket is opened at all**. Previously the tracking screen opened a `ws://…:6001` connection on every visit, whatever the flag.

When the flag is on, an eligible signed-in customer's rider marker also moves live between polls.

## Backend contract (verified)

| Item | Value |
|---|---|
| Config | `GET /api/v1/config` → `realtime: {rider_location_enabled, host, port, scheme, key}` (`RealtimeClientConfig::toArray`; `key` may be null) |
| Socket | `wss://{host}:{port}/app/{key}` (production: `admin.moonjoin.com:443`) |
| Channel | `private-order.{orderId}.rider-location` |
| Event (wire name) | `rider.location` — `RiderLocationUpdated::broadcastAs()`. Laravel Echo writes it `.rider.location`; the dot is Echo syntax, not part of the name the raw Pusher client receives |
| Payload | exactly `order_id` (int), `latitude`, `longitude` (float), `recorded_at` (ISO-8601 with offset, second precision); no sequence |
| Authorization | `POST https://admin.moonjoin.com/api/v1/customer/broadcasting/auth`, `Authorization: Bearer <customer token>`, `Accept: application/json`, form body `socket_id`, `channel_name`. 404 while the flag is off; 403 when not allowed |
| Who may subscribe | the order's `user_id` customer, `is_guest = 0`, rider assigned, status in `pending, accepted, confirmed, processing, handover, picked_up` |
| Native Origin | `Origin: https://moonjoin.com` on the WebSocket handshake. Web: browser-supplied Origin, never overridden |

## Architecture

```
OrderTrackingScreen (one per visit)
 ├─ 10 s HTTP poll (OrderController.timerTrackOrder) ── ALWAYS, flag on or off
 │    └─ after every poll / resume: _syncRiderRealtime()  → eligibility re-check
 └─ RiderLocationRealtime (one instance per screen, no statics)
      ├─ RiderLocationRealtime.specFor → RiderLocationEligibility.check (backend rules mirrored)
      │                                → RiderLocationChannelSpec.build (wss only, no fallback)
      ├─ RiderLocationTransport (injectable factory)
      │    └─ PusherRiderLocationTransport (dart_pusher_channels 1.3.1, PusherChannelsClient.custom)
      │         ├─ RealtimeWebSocketConnection → connector/realtime_socket_connector.dart
      │         │     ├─ _io.dart  : IOWebSocketChannel + Origin https://moonjoin.com (native)
      │         │     └─ _web.dart : WebSocketChannel.connect, no headers (browser Origin)
      │         ├─ private channel + EndpointAuthorizableChannelTokenAuthorizationDelegate
      │         ├─ re-subscribe on every connection established (one listener)
      │         └─ stop on 401/403/404, other auth failure, Pusher 4000-4099, or 10 reconnects without a connection
      └─ RiderLocationUpdate.tryParse + RiderLocationTracker (validation + ordering)
```

### Eligibility (all must hold)

`realtime` block usable (flag true, bare host, port 1–65535, scheme exactly `wss`, non-empty key) · logged in · not a guest session · non-empty token (`AuthController.getUserToken()`, the same stored token `ApiClient` sends) · customer profile loaded · `order.isGuest == false` · `order.userId ==` customer id · rider assigned · status in the six trackable statuses. Re-checked after every poll, so realtime starts when a rider is assigned and stops when the order is delivered, failed or canceled.

### Event handling and ordering

- `data` accepted as a JSON String or a Map; never throws.
- Rejected: malformed JSON, wrong `order_id`, non-finite or out-of-range coordinates, a `recorded_at` without an explicit offset, impossible date-time fields (Dart's `DateTime.tryParse` silently rolls `2026-13-45` over — fields are range-checked).
- Timestamps compared as instants (UTC). Older: dropped. Same instant and coordinates: dropped. Same instant, different coordinates: accepted (second precision). After dispose or from a closed transport: ignored.

### HTTP poll vs realtime marker

The customer track response carries the rider's `lat`/`lng` **without a timestamp** (backend `deliverymen_data_formatting` drops `last_location`), so a poll position cannot be compared with a realtime one as instants. Rule implemented (`RiderLocationTracker.preferredOver`):

- poll with a timestamp (future-ready): newer instant wins;
- poll without one (today): the realtime position is kept while it is at most **30 s** old (3 poll intervals); after that the poll position is used, so a stalled socket can never freeze the marker;
- no realtime position (flag off, guests): the poll position, exactly as before.

### Lifecycle

| Event | Behaviour |
|---|---|
| Open | initial track → poll starts → realtime only if eligible |
| Every poll | HTTP refresh, then eligibility re-check (start / keep / stop) |
| 401/403/404 or failure | realtime stops for this visit; polling continues; no retry storm |
| Pause | realtime closed; poll cancelled (existing behaviour) |
| Resume | failure cleared, immediate HTTP refresh, poll restarted, reconnect if eligible |
| Dispose | observer removed first, timer cancelled, realtime disposed (idempotent, cannot throw), map controller disposed |

### Pre-existing defects fixed (lifecycle only, no UI change)

1. `initState` always called `PusherHelper.initializePusher()` → `ws://<websocket_url or 192.168.1.62>:6001`, key `6ammart`, endless `refresh()` retries, on every tracking visit regardless of the flag. **Removed.**
2. `dispose` called `super.dispose()` first, then `PusherHelper().pusherDisconnectPusher()` on a fresh instance whose `late publicChannel` was unset → `LateInitializationError` → `removeObserver` never ran (observer leak; lifecycle callbacks on a disposed screen). **Fixed** (order changed, guarded).
3. The legacy websocket branch stopped periodic polling. **Removed**: polling always runs.
4. `setMarker` / `updateMarker` could `setState` after dispose when their asset decoding finished late. **Guarded** with `mounted`.

### dart_pusher_channels 1.3.1 notes

- Custom auth headers are supported (`EndpointAuthorizableChannelTokenAuthorizationDelegate`), but the package's own WebSocket connection cannot send handshake headers → `PusherChannelsClient.custom` with our `RealtimeWebSocketConnection`.
- `pusherErrorEventStream` never emits in 1.3.1 (it maps to `PusherChannelsReadEvent` before filtering by the error type); we filter `eventStream` by `pusher:error` instead.
- After a server close the package reconnects indefinitely without calling the error handler; we bound it via `lifecycleStream`.

## Files

**New**

- `lib/common/models/realtime_config_model.dart`
- `lib/features/order/realtime/rider_location_realtime.dart`
- `lib/features/order/realtime/rider_location_transport.dart`
- `lib/features/order/realtime/rider_location_update.dart`
- `lib/features/order/realtime/rider_location_eligibility.dart`
- `lib/features/order/realtime/connector/realtime_socket_connector.dart` (+ `_io.dart`, `_web.dart`)
- Tests: `test/common/realtime_config_model_test.dart`, `test/order/rider_location_update_test.dart`, `test/order/rider_location_eligibility_test.dart`, `test/order/rider_location_transport_test.dart`, `test/order/rider_location_realtime_test.dart`, `test/order/order_tracking_realtime_test.dart`

**Changed**

- `lib/common/models/config_model.dart` — additive only: import, `realtime` field, constructor param, `fromJson` line, `toJson` block. The owner's uncommitted additional-charge changes are byte-for-byte intact.
- `lib/features/order/domain/models/order_model.dart` — additive: nullable `isGuest` parsed from `is_guest` (not serialized back).
- `lib/features/order/screens/order_tracking_screen.dart` — lifecycle wiring only; test-only `riderTransportFactory` parameter (routes never pass it).
- `lib/util/app_constants.dart` — `customerBroadcastingAuthUri`, `realtimeNativeOrigin`.
- `lib/helper/pusher_helper.dart` — marked OBSOLETE + `@Deprecated`; no code change; no callers.
- `pubspec.yaml` / `pubspec.lock` — `web_socket_channel: ^3.0.3` promoted from transitive to direct; lock change is the single line `dependency: transitive` → `"direct main"`, version unchanged (3.0.3).

## Test evidence (2026-12-11)

| Suite | Result |
|---|---|
| `test/common/realtime_config_model_test.dart` | 12/12 |
| `test/order/rider_location_update_test.dart` | 15/15 |
| `test/order/rider_location_eligibility_test.dart` | 13/13 |
| `test/order/rider_location_transport_test.dart` (real dart_pusher_channels client, scripted Pusher server, `http.runWithClient`, real local handshake for Origin) | 14/14, 3/3 runs |
| `test/order/rider_location_realtime_test.dart` | 11/11 |
| `test/order/order_tracking_realtime_test.dart` (real `OrderTrackingScreen`) | 17/17, 3/3 runs |
| **New total** | **82/82** |
| Regression: `test/order` (85), `checkout` (24), `notification` (7), `splash` (9), `api` (5), `common` (41) | all passed |
| Full `flutter test` | 648 passed, 1 failed: `test/widget_test.dart` (unmodified Flutter counter template — **pre-existing**, already recorded) |
| Deliberate breaks (realtime preference removed, re-subscribe removed, `removeObserver` removed, polling skipped when realtime active) | 4/4 caught; files restored and checksum-verified |
| `flutter analyze` (all P3a source + tests) | only the 2 **pre-existing** `invalid_use_of_protected_member` warnings at `pusher_helper.dart:38` (unchanged legacy line) |
| `flutter analyze` (whole project) | 33 issues (30 info, 3 warnings); none in P3a code besides the 2 above; the third is the pre-existing `marker_helper.dart:18` |
| `flutter build web --release` | succeeded; bundle contains no `IOWebSocketChannel`, `dart:io`, `:6001` or `dm_location_` |

**Test flake note.** One `test/order` run (first, cold compile) reported 1 failure that did not recur in 8 further runs (5 normal, 3 under parallel load). The likely cause was a fixed 300 ms real-time wait for marker-icon decoding in the screen test; it was replaced with a bounded condition wait. While strengthening it, a false pass was found and fixed (the test fixture lacked `moduleConfig`, so the poll redraw failed silently); the stale-poll test now waits for the redraw and checks the kept position.

**Flag-OFF proof.** `order_tracking_realtime_test.dart`: with `rider_location_enabled: false` (and with the block absent), the screen makes the initial track + immediate refresh + one request per 10 s, and the transport factory is never called — no socket. The legacy `PusherHelper.initializePusher()` call is gone from the screen (source sweep below).

**Legacy sweep (`lib/`, excluding `pusher_helper.dart`).** No `dm_location_`, `6001` (one comment), `key: '6ammart'`, `scheme: 'ws'`, `publicChannel(`, `pusherDriverStatus`, or `pusher_helper.dart` import. One pre-existing commented line `// PusherHelper.initializePusher();` in `home_screen.dart:174` (inactive, untouched). `ConfigModel.websocketEnabled` remains parsed but has no readers.

## Not verified — for release QA (flag ON test window, owner-approved)

- iPhone, Android and https Web against production Reverb: live marker movement; network capture shows only `wss://admin.moonjoin.com` (no `:6001`); native handshake accepted with `Origin: https://moonjoin.com`; Web auth POST passes CORS from `https://moonjoin.com`.
- Airplane mode on/off → reconnect + re-subscribe; background/foreground; logout mid-tracking (401 → polling only).
- Guest tracking and flag-off behaviour on device (polling only).
- Real Reverb `pusher:error` data shape (tested with both object and string forms via the package's parser).

## Freeze record

| | |
|---|---|
| Frozen on | 2026-12-11, after owner approval of the implementation and test report |
| Branch / parent | `main` / `f5a69c76055826faf4eb3f4f789dd7c7f5401fcb` |
| Toolchain | Flutter 3.47.5 (stable) · Dart 3.13.4 |
| Packages | `dart_pusher_channels` 1.3.1 (locked, unchanged) · `web_socket_channel` 3.0.3 (transitive → direct, version unchanged) |
| Commit content | ONLY the files listed below. For `lib/common/models/config_model.dart` the commit carries ONLY the P3a hunks; the owner's separate, uncommitted additional-charge work in that file was deliberately left out of the commit and remains in the working tree |
| Validation | the *Test evidence* section above (82/82 new; regression suites green; full suite 648 passed + 1 pre-existing failure; analyzer no new issues; Web release build clean; 4/4 mutation checks caught) — and the exact commit contents (git index exported to an isolated directory, without the owner's uncommitted work) re-validated before commit: analyzer 0 errors / same 33 pre-existing issues, 82/82 new tests, regression suites green, full suite 648 passed + the same 1 pre-existing failure |
| Live status | **not production-verified**; flag OFF; P4a/P4b pending |

**Frozen source files**

- `lib/common/models/realtime_config_model.dart`
- `lib/common/models/config_model.dart` (P3a hunks only)
- `lib/features/order/domain/models/order_model.dart`
- `lib/features/order/realtime/rider_location_realtime.dart`
- `lib/features/order/realtime/rider_location_transport.dart`
- `lib/features/order/realtime/rider_location_update.dart`
- `lib/features/order/realtime/rider_location_eligibility.dart`
- `lib/features/order/realtime/connector/realtime_socket_connector.dart`
- `lib/features/order/realtime/connector/realtime_socket_connector_io.dart`
- `lib/features/order/realtime/connector/realtime_socket_connector_web.dart`
- `lib/features/order/screens/order_tracking_screen.dart`
- `lib/util/app_constants.dart`
- `lib/helper/pusher_helper.dart` (obsolete marker only)
- `pubspec.yaml`, `pubspec.lock`

**Frozen test files**

- `test/common/realtime_config_model_test.dart` (12)
- `test/order/rider_location_update_test.dart` (15)
- `test/order/rider_location_eligibility_test.dart` (13)
- `test/order/rider_location_transport_test.dart` (14)
- `test/order/rider_location_realtime_test.dart` (11)
- `test/order/order_tracking_realtime_test.dart` (17)

**Frozen rules**

- Realtime only supplements HTTP tracking; the 10-second poll must never be removed or made conditional on realtime.
- Only `wss` + the private `private-order.{id}.rider-location` channel; never `ws://`, port 6001, the old key, or `dm_location_*`.
- Native sends `Origin: https://moonjoin.com`; Web never sets Origin. `dart:io` stays behind the conditional export.
- One `RiderLocationRealtime` per tracking screen; no static/shared socket client.
- Eligibility mirrors the backend authorizer; do not loosen it app-side.

## Known limitations

- The 30 s realtime preference is a policy choice forced by the missing poll timestamp; a backend `last_location` timestamp in the track response would allow an exact instant comparison (the code already supports `pollRecordedAt`).
- Realtime needs the customer profile loaded (ownership check); if it is not loaded yet, realtime starts on a later poll once it is.
- After a refusal or connection failure, realtime retries only on app resume or a new tracking visit (by design: no retry storms).
- Order Details (`order_details_screen.dart`) has its own 10 s poll and no rider map; not in P3a scope.
- `pusher_helper.dart` stays (obsolete, unreferenced, tree-shaken from Web) until the owner-approved Legacy Cleanup phase.
