# Customer App — startup hardening fixes (cashback, zone topic, token logging)

**Status:** FROZEN 2026-12-12 (owner-approved scope). **Toolchain:** Flutter 3.47.5 / Dart 3.13.4. **Base:** `f5ec348`.
**Origin:** the canonical iOS Simulator launch of 2026-12-12 (iPhone 16 Pro, iOS 18.2). A restored signed-in session with no saved address or module showed two unhandled exceptions, and the console printed the full session token.

No backend, API contract, configuration, authentication, token storage or request-authorization behavior changed. Nothing was deployed.

## 1. Cashback offer list — failed load no longer crashes

| | |
|---|---|
| Symptom | `type 'Null' is not a subtype of type 'FutureOr<List<CashBackModel>>'` at `HomeService.getCashBackOfferList`, after `GET /api/v1/cashback/list` → 403 `moduleId: Not found`. |
| Cause | `HomeRepository.getList()` returns `null` for any non-200 (ApiClient has already reported the error), but `HomeService` declared `Future<List<CashBackModel>>` and returned that `null`. |
| Fix | `HomeServiceInterface/HomeService.getCashBackOfferList()` now returns `Future<List<CashBackModel>?>`, where `null` means unavailable. `HomeController.cashBackOfferList` and the cashback UI (FAB and dialog) already treat `null` that way. `HomeRepository.getList()` is typed and only parses a 200 whose body is a list. |
| Unchanged | A 200 list (including an empty list) is parsed exactly as before. ApiClient's own error reporting is unchanged. Genuine parse errors (e.g. a malformed offer) still surface and are not swallowed. |
| Files | `lib/features/home/domain/services/home_service.dart`, `home_service_interface.dart`, `lib/features/home/domain/repositories/home_repository.dart` |

## 2. Customer zone topic — no subscription without a saved address and zone

| | |
|---|---|
| Symptom | `Null check operator used on a null value` at `AuthRepository.updateToken` (`auth_repository.dart:160`). |
| Cause | `'zone_${AddressHelper.getUserAddressFromSharedPref()!.zoneId}_customer'` force-unwrapped a missing saved address. The throw also skipped the token-refresh listener and the FCM device-token post that follow it. |
| Fix | New `AuthRepository.customerZoneTopic()` returns `zone_{zoneId}_customer`, or `null` when there is no saved address, the address can't be read, or it has no zone. `updateToken` skips only the zone topic in that case; `all_zone_customer`, the refresh listener and the token post still run. The same force-unwrap in `clearSharedData` (logout) and `setNotificationActive(false)` now uses the helper too. |
| Later subscription | When a location is saved, the existing `LocationService.configureFirebaseMessaging` subscribes the zone topic(s), and the next `updateToken` subscribes it as well. Both paths are tested. |
| Unchanged | With a valid address, the topics, their order and the token post are identical to before. |
| Files | `lib/features/auth/domain/reposotories/auth_repository.dart` |

## 3. Auth-token logging — removed and redacted

| | |
|---|---|
| Findings | `ApiClient` printed `Token: <full session token>` at construction (debug builds). Every request log also printed the full `Authorization: Bearer …` header: `getData` (`log`), `postData`, `putData`, `deleteData`, and `postMultipartData`, whose `debugPrint` is not gated on `kDebugMode`. Request and response body logs printed login and social-login `token`/`access_token` values. |
| Fix | The constructor token print is removed. New `lib/api/log_redactor.dart` provides `LogRedactor.headers()`, which masks the Authorization value but keeps the scheme (`Bearer <redacted>`), and `LogRedactor.body()`, which masks `token`, `access_token`, `refresh_token`, `id_token` and `auth_token` at any depth, case-insensitively. Every ApiClient header and body log goes through it. |
| Unchanged | Only the logged copy is redacted. The headers and bodies that are sent or received, token storage, and `updateHeader` are untouched (asserted in tests). |
| Search | No other token-printing log was found in `lib/`. The `resetToken` hits are navigation parameters, not logs. |
| Files | `lib/api/api_client.dart`, `lib/api/log_redactor.dart` (new) |

## Tests (17 new, all pass)

- `test/home/cashback_offer_list_test.dart` (7): error-handled 403 (`const Response()`), raw 403 `moduleId: Not found`, connection failure, 200 with a non-list body, valid list parsed unchanged, empty list stays empty, and a malformed offer still throws.
- `test/auth/customer_zone_topic_test.dart` (5): no saved address, address without a zone, unreadable address, valid zone (`zone_7_customer` as before), and an address saved later followed by the next `updateToken` subscribing.
- `test/api/log_redaction_test.dart` (5): unit tests for `LogRedactor.headers` and `LogRedactor.body`. The constructor no longer prints the token. Real `ApiClient` post/put/delete runs with `MockClient`: captured output contains no synthetic token, while the requests still carry the real Authorization header and body. A source guard covers all 5 header logs and 4 body logs.
- **Deliberate-break checks:** restoring the non-null cashback signature, the force-unwrap, the raw response-body log, or the constructor token print each fails its tests. All files were restored and checksum-verified.
- **Regression suites:** `test/api` 10, `test/auth` 15, `test/home` 92, `test/splash` 9, `test/notification` 7, `test/location` 36, all passing.
- **`flutter analyze`:** whole project 33 issues, the same as before (0 errors; the 3 existing warnings are in `marker_helper.dart:18` and `pusher_helper.dart:38`). No new issues; the touched files analyze with no issues.
- **Not run:** the full suite and the order/checkout suites (the Mac was recovering), no iOS build and no simulator launch. The `getData` header log uses `dart:developer` `log()`, which isn't captured in tests; it is covered by the source guard and the `LogRedactor` unit tests.

## Remaining limitations (not in scope)

- Request-body logs still show other sensitive form fields in debug builds (e.g. `password`, OTP codes). Only token keys are masked.
- `postMultipartData` still logs in release builds (`debugPrint` without `kDebugMode`), now redacted.
- The 403 `moduleId: Not found` responses for cart, address and wish-list at startup before a module is chosen are pre-existing request-ordering behavior. Only the cashback crash was fixed.
- `apns-token-not-set` on the simulator is expected (no APNS on the simulator) and is unrelated.
- Device or simulator re-verification of these fixes has not been done in this task.
