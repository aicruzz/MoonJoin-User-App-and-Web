# Customer App: Customer Edit release candidate — 2026-12-26

**Status:** IMPLEMENTED and TESTED locally. NOT staged, NOT committed, NOT pushed, NOT deployed.
**Update, same day:** committed as `b53c6a0312a539823fc7a1bc52b6ac9e50f7de51`, versioned 1.0.29+40 in
`638757d1fdbef9c229af6f56ee769f0186b003c8`, both pushed. Not deployed. Three later fixes are in section 9, uncommitted.
**Base:** `752077ead26242a89e3de8a5932be0246f73f413` on `main`, level with `origin/main`.
**Requires backend:** `8b331462ce50707cc0fbfd6218cae819e07d687e` (branch `fix/delivery-man-earning-after-vendor-claim`,
local commit, not pushed or deployed when this was written).
**Order Note:** intentionally hidden on Edit Order until the backend saves it (section 5).

## 1. What changes for the customer

| Area | Change |
|---|---|
| Server preview | Every amount on Edit Order comes from `order/edit-preview`. The app no longer adds up a total. Only the newest answer is used. Update Cart is off until a complete, confirmable preview is shown |
| Accepted amount | Update Cart sends the shown `total` and `wallet.difference` as `accepted_total` and `accepted_wallet_difference` |
| Changed total | On 409 `total_changed` the new total is shown with a message that nothing was charged. Only another tap accepts it |
| Wallet | When the balance cannot cover the change, the reason is shown and Update Cart is disabled |
| Quantity | **Change** opens with the ordered quantity and keeps it when options or extras change |
| Matching | Ordered options are matched to the current menu by exact group and option name, extras by id. Never by position |
| Unresolved choices | A removed or uncertain choice is named and must be replaced or given up; a new required group must be answered. Save is refused until then |
| Order Note | The box is hidden on Edit Order, because the note was never saved. Chat with Vendor stays |
| Text | 8 new keys in `en`, `es`, `ar`, `bn`. No existing key changed |

`ItemController` and `FoodDetailsScreen` are shared with shopping. The new code runs only when Edit Order passes
`orderedSelection`; the shopping tests and the simulator shopping check are unchanged.

## 2. API contract against `8b331462`

Read from the commit itself, then exercised with it.

| Contract | App | Match |
|---|---|---|
| `POST /api/v1/customer/order/edit-preview/{order}`, body `cart` | `previewOrderEdit` | yes |
| `PUT /api/v1/customer/order/update/{order}`, `cart` + two required accepted figures | `updateOrder` | yes |
| Line rules (`quantity`, `price` required; `id`, `item_id`, `variation`, `add_on_ids`, `add_on_qtys`) | `_cartPayload` | yes |
| Line without `id` after Change is matched by item and options | `updateEditableItem` drops the id | yes |
| `total`, `wallet.*`, `can_confirm`, `breakdown.*`, `lines[].price/total_add_on_price` | `OrderEditPreview.tryParse`; anything missing means no confirmation | yes |
| 409 with `preview` | `changedTotal` | yes |
| 400/403/404 `message` or `errors[0].message` | shown on preview; an update failure shows the wallet or a generic message | yes |
| 422 `errors` keyed by field | generic message | yes |
| `order_note` | not offered on the screen; the order's existing note is still sent back unchanged and ignored | nothing lost, section 5 |

## 3. Release files

| File | State | sha256 |
|---|---|---|
| `assets/language/ar.json` | M | `652057a60265ef6b00847334d3b1a373970c44aa64c338e518a018f016dfbd8f` |
| `assets/language/bn.json` | M | `d7dc8785c5d023ba92bfdfc6efbfa7a1eac53b9f1e375093ed8b13bd0e9be291` |
| `assets/language/en.json` | M | `526ec5f237154c71ef1b1745dca7bcb6764b80f8eb18f3b44f1cc4d0c71a679c` |
| `assets/language/es.json` | M | `b69981d4f6cd7ddfe2cb7a7ea74f8d9e0939c0cdb6468291cc9959a42a2da0ce` |
| `lib/features/item/controllers/item_controller.dart` | M | `42d30b3cd52977d0fcc746ae713f8daf8e8f2e5219e536439254aa3adac3b53d` |
| `lib/features/item/screens/food_details_screen.dart` | M | `95f2a1ef4c33c663e414c1a269a39deb6809ccffdcbd94a17676419969db8682` |
| `lib/features/order/controllers/order_edit_controller.dart` | M | `0ceac172d645c1d141c21e69558072b0f0f2fdd2e67ada7df255e67ac1996507` |
| `lib/features/order/domain/models/order_edit_preview_model.dart` | new | `a54c9ae7d4875241ca7bfdb30529d2be5e11314feda5c00e20448c1f696bfffe` |
| `lib/features/order/domain/models/order_line_selection.dart` | new | `2c6cd1aead7a5dd64c95e454873cea4e3d39b0baf75b8dccf71abc32c002f084` |
| `lib/features/order/domain/repositories/order_repository.dart` | M | `09d7b0cd6b7217fff9fd504643777de8d6c2815a1aec95d0d7f09baa25e5b90b` |
| `lib/features/order/domain/repositories/order_repository_interface.dart` | M | `90b4b38895cb57b6253c0a282378e901893ccd6ebc8ff6341e78c1273e50a96b` |
| `lib/features/order/domain/services/order_service.dart` | M | `4a2bb101588e4e3404956b1be3b776febda2e5235cc133d8ba5d4e4ae6e18770` |
| `lib/features/order/domain/services/order_service_interface.dart` | M | `7339e8b24d0f09c78e23a5d905a111aa13ecc266dcc95bc10093f60b80ebbea4` |
| `lib/features/order/screens/order_edit_screen.dart` | M | `d284f1a30e74787fe0ad79c31f92d49ca3179b60abde8d91888ead5c03367609` |
| `lib/util/app_constants.dart` | M | `02338cd129f0d125a25247f48c413afd727cb8e552d522b3bd9dcf61206770cd` |
| `test/order/order_edit_change_item_test.dart` | new | `c4395fa19a879a1f83cf7ea50e7073c964dca7c4711aa651fcce8aee76be1950` |
| `test/order/order_edit_preview_test.dart` | new | `c2644b2d99f5007c479ff4d0ad9b4a939a53b8fe5dbee227c3bf890776d06b5d` |
| `test/order/order_line_selection_test.dart` | new | `817e235a73f82d23ba3633737f59fb6d2c2a094fa5e3518a3f239903bec56b5a` |
| `docs/CUSTOMER_EDIT_RELEASE_CANDIDATE_2026-12-26.md` | new | this file |

Every hunk in these files belongs to Customer Edit, so each can be committed whole.

### Excluded: unrelated uncommitted work, left as it was

- Percentage additional charge: `lib/common/models/config_model.dart`, `lib/features/checkout/controllers/checkout_controller.dart`,
  `lib/features/checkout/screens/checkout_screen.dart`, `lib/features/checkout/widgets/bottom_section.dart`,
  `lib/features/parcel/screens/parcel_request_screen.dart`, `lib/helper/additional_charge_helper.dart` (untracked)
- `android/app/src/main/res/drawable/notification_icon.png`
- `docs/FROZEN_REGISTRY.md`, `docs/MIGRATION_LOG.md`, `docs/USER_APP_PAGINATION_PROCESSING_TIME_COUNTDOWN_FREEZE.md`,
  `docs/MOONJOIN_SHARED_DESIGN_LANGUAGE.md` (untracked)

No release file uses a symbol added by the excluded work.

## 4. Evidence (2026-12-26, these exact file contents)

| Check | Result |
|---|---|
| Customer Edit tests | 48 pass: preview, acceptance and hidden note 14, Change/quantity/menu changes 22, matching rules 12 |
| All `test/order` and `test/item` | 287 pass (133 + 154) |
| Full suite | 713 pass, 1 fails: `test/widget_test.dart`, the unmodified Flutter starter test, failing before this work |
| Old code against the new menu-change tests | 9 of 11 fail, including all four reported scenarios |
| Analyzer | 33 issues (30 info, 3 warnings, 0 errors). None in a release file. 32 are in files unchanged from HEAD; 1 is `checkout_screen.dart:533`, a committed line in an excluded file |

**iPhone 16 Simulator (iOS 18.2):** the real app with scripted taps, against the backend exported from commit
`8b331462` and a disposable database clone. 88 checks passed, 0 failed. This run was made before the Order Note box was
hidden and was not repeated; that change only removes the box from the screen and is covered by a screen test.

| Scenario | Result |
|---|---|
| Groups reordered; options reordered | Same options, quantity, extras and 6,000 total; no wallet movement |
| Required group added | Save refused until chosen; 6,000 → 6,750; 750 debited only after Update Cart |
| Group removed | Named; Save refused until resolved; 6,300 → 6,000; 300 refunded |
| Option and extra removed | Both named, nothing guessed; 6,600 → 4,800; 1,800 refunded |
| Quantity | 3 kept through option and extra changes; 5 saved, 8,800 |
| Total changed after it was shown | 409; order, wallet and ledger unchanged; 3,950 accepted by a second tap |
| Wallet too low | Message shown, Update Cart disabled, nothing changed |
| Shopping | Starts at 1, resets to 1 on an option tap as before, adds 2 |

The clone needed `carts.store_id` added by hand for the shopping check: no migration creates it. The backend release
record reports that production has it.

Evidence: `/Users/francisadediran/MoonJoin-review-evidence/customer-edit-release-candidate-2026-12-26`.

**Not tested:** Android, a physical device, Customer Web, grocery-style variants beyond matching tests, any production
request. The tests ran in the working tree, which also contains the excluded changes; the committed files alone must be
tested from the release clone (section 7).

## 5. Order Note: intentionally hidden, pending backend persistence

Owner decision, 2026-12-26. Edit Order had an **Order Note** box ("Add a note for the restaurant..."). The app sent it as
`order_note`, but `PUT customer/order/update/{order}` has never read it. Reproduced on the simulator: typed "No onions
please", tapped Update Cart, the app said the order was updated, and `orders.order_note` stayed NULL. The save also closes
the vendor's edit request, so a confirmed order cannot be reopened to retry. A lost dietary or allergy instruction is not
acceptable, so the box is not offered.

- **Changed:** `order_edit_screen.dart` only. The box, its text controller and its call site are removed.
- **Kept:** Chat with Vendor on the same screen; checkout notes and the note shown on Order Details; Vendor Edit Order and
  Vendor User Edit (not in this app).
- **Kept for later:** the controller, service and repository `order_note` parameters. `updateOrderNote` has no caller now.
- **Test:** `order_edit_preview_test.dart`, "offers no order note, which the server would not save; the vendor chat stays".
  It fails with the box present.
- **To bring it back:** the backend must validate and save `order_note` in the same transaction as the edit, return it, and
  show it to the vendor, with tests. Only then restore the box.

## 6. Other limitations

- Installed app versions without the accepted figures get 422 on Customer Edit once the backend is live, and show
  "Could not update your order. Please try again." Nothing is charged. They must update.
- A renamed group or option counts as removed, so the customer must choose again.
- The Edit Order card lists extras but not chosen food options.
- The `es`, `ar` and `bn` texts need a native check. Several older Edit Order texts are English only.

## 7. Commit plan (each step needs its own approval)

One commit, exactly 19 files, staged by name. Never `git add .` or `git add -A`.

```
git add -- assets/language/ar.json \
  assets/language/bn.json \
  assets/language/en.json \
  assets/language/es.json \
  lib/features/item/controllers/item_controller.dart \
  lib/features/item/screens/food_details_screen.dart \
  lib/features/order/controllers/order_edit_controller.dart \
  lib/features/order/domain/models/order_edit_preview_model.dart \
  lib/features/order/domain/models/order_line_selection.dart \
  lib/features/order/domain/repositories/order_repository.dart \
  lib/features/order/domain/repositories/order_repository_interface.dart \
  lib/features/order/domain/services/order_service.dart \
  lib/features/order/domain/services/order_service_interface.dart \
  lib/features/order/screens/order_edit_screen.dart \
  lib/util/app_constants.dart \
  test/order/order_edit_change_item_test.dart \
  test/order/order_edit_preview_test.dart \
  test/order/order_line_selection_test.dart \
  docs/CUSTOMER_EDIT_RELEASE_CANDIDATE_2026-12-26.md
```

Before committing: `git diff --cached --name-only` lists exactly these 19, the hashes match section 3 and the excluded
files are still unstaged. Proposed message:

```
feat(order): server-priced Customer Edit with accepted totals and safe option matching

Requires backend 8b331462ce50707cc0fbfd6218cae819e07d687e.

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>
```

Then, from the release clone of the pushed tag: `pub get --enforce-lockfile`, full tests, analyzer and builds. The version
is still `1.0.28+39`; the bump (`pubspec.yaml`, `AppConstants.appVersion`) is a separate release commit.

## 8. Commit relationship and coordinated deployment

| | Commit | Parent |
|---|---|---|
| Backend | `8b331462ce50707cc0fbfd6218cae819e07d687e` | `4db79f4d464f69a84246cb6e17e8ae9fbbdb83d9` |
| Customer App | not created; record its hash in the backend release register once committed | `752077ead26242a89e3de8a5932be0246f73f413` |

Neither side is complete alone:

| Live combination | Customer Edit |
|---|---|
| New backend, old app | 422; edits fail, nothing charged |
| Old backend, new app | Preview 404; Update Cart stays disabled, nothing charged |
| New backend, new app | Works |

Order: have the app builds approved and ready in the stores and the Web release prepared, deploy the backend, check the
preview route, then release Web and the app builds straight away. Customer Edit is unavailable on installed versions
until they update; decide whether to raise the minimum app version. Rolling back the backend turns Customer Edit off in
the new app without charging anyone.

## 9. Fixes after 638757d: Add Items and website start-up

**Status:** IMPLEMENTED and TESTED locally on top of `638757d`. NOT staged, NOT committed, NOT pushed, NOT deployed.
Version still 1.0.29+40. Backend, pricing and wallet settlement code unchanged.

| File | State | Change |
|---|---|---|
| `lib/features/order/controllers/order_edit_controller.dart` | M | Add Items asks for category 0 |
| `lib/main.dart` | M | Website start-up waits at most 5 seconds for Firebase, and at most 5 for Facebook's script |
| `test/order/order_edit_add_items_test.dart` | new | 4 tests |
| `test/startup/web_firebase_startup_test.dart` | new | 8 tests |
| `test/startup/web_facebook_startup_test.dart` | new | 10 tests |

### 9.1 Add Items hid products filed under a sub-category

- **Cause:** the list was requested without a category, which goes out as `category_id=null`. The server filters on any
  value other than 0, and MySQL compares `'null'` as 0, so only products directly under a root category
  (`parent_id` 0) matched.
- **Fix:** send category 0, the whole store, as the store page does. Search, store-page category filtering and the shared
  repository are unchanged.
- **Backend `8b331462`, same store:** `null` returns Rice, Beans, Pizza; `0` adds Shirt (sub-category); the root category
  returns all four; the sub-category returns Shirt only.
- **Limit, not changed:** Add Items loads the first 13 products only, without paging. Search finds the others.

### 9.2 Safari stayed on the loading screen

- **Cause:** `main()` waited without limit for Firebase. On the web that includes Firebase Auth reading IndexedDB, which
  Safari can leave locked after interrupted page loads. The app then never started, and reloading did not help.
- **Fix:** website only: wait at most 5 seconds, then open. A failure also opens the site. The initialization is not
  cancelled, so sign-in works once it finishes.
- **Android and iOS unchanged:** push setup needs Firebase there, so they still wait for it.
- **Website notifications unaffected:** the website does not register a push token or run the push setup.
- **While the lock lasts:** the site opens after about 6 to 7 seconds. Google sign-in and Firebase phone codes cannot
  finish; other sign-in methods do not use Firebase. Before the fix, nothing on the site worked in this state.

### 9.3 Evidence for 9.1 and 9.2 (2026-12-26)

| Check | Result |
|---|---|
| Full suite, run in two parts | 725 pass (713 before + 12 new), 1 fails: the known starter test `test/widget_test.dart` |
| New Add Items tests on the old code | 2 of 4 fail; the other 2 check unchanged behaviour |
| New tests with preview, matching and image tests, compiled for Chrome | 44 pass, 1 skipped (it reads a source file) |
| Analyzer | 33 issues, as before |
| Production web build | Success, 327 s; `main.dart.js` sha256 `fde2001c5f4a5c087ef11f8f6c14d8a45f0a711c2a8c59c39a9a929e4317e8cb` |
| Customer Edit in Chrome, new build, backend `8b331462` | 20 of 20, including Add Items (failed before) |
| Customer Edit in Safari 18.3, same | 19 of 20; the resized-window scenario cannot be run in Safari |

Start-up, time until the loading screen was gone:

| State | Old build | New build |
|---|---|---|
| Safari, real lock made by 8 interrupted loads | Never, also after a reload | 5.8 to 6.9 s on 3 loads; 6.4 s after 8 more interrupted loads |
| Same locked site, old build again, then new | Never | 6.6 s |
| Firebase database held (simulated) | Chrome: never | Chrome 7.1 s, Safari 7.0 s |
| Held, then released after 9 s | Chrome: 9.1 s | 6.3 and 6.4 s; Firebase Auth ready in the same page after the release |
| Firebase scripts blocked | Chrome: never | Chrome 6.3 s, Safari 6.7 s |
| Next healthy load | Chrome: 1.2 s | Chrome 1.1 s, Safari 1.8 s |

An earlier run of 24 interrupted loads on the old build did not produce the lock: it depends on timing.

The build was made in the working tree, so it also contains the uncommitted percentage-charge work. **It is test evidence,
not a release artifact.** Build the release from a clean clone once these files are committed.

Evidence: `/Users/francisadediran/MoonJoin-review-evidence/customer-edit-web-fixes-2026-12-26`.

### 9.4 The website stayed on the loading screen when Facebook's script was blocked

- **Cause:** `main()` waited without limit for `connect.facebook.net/en_US/sdk.js`. The plugin
  (`flutter_facebook_auth_web` 6.1.2) listens only for the script's load event, not its error event, so a content blocker
  or a network failure meant waiting for ever. An empty replacement script failed too: it raised an error before `runApp`.
  Older than this release.
- **Fix:** website only: wait at most 5 seconds, then open. An error also opens the site. The load is not cancelled, so
  Facebook sign-in works once a late script arrives. App id, version and options are unchanged.
- **Android and iOS unchanged:** this call was already website only.
- **Sign-in is not weakened:** until the script is ready the plugin refuses Facebook login. No other method uses it.
- **A blocked script costs the full 5 seconds on each load,** because the plugin gives no earlier signal. If Firebase is
  also stuck, the two waits add up: 10 seconds plus normal loading.

Time until the loading screen was gone. The script came from a local stand-in, loaded by the real plugin:

| Facebook script | Old build, Chrome | New build, Chrome | New build, Safari 18.3 (slowed Mac) |
|---|---|---|---|
| Loads | Opens | 1.6 s | 5.6 s |
| Arrives after 2.5 s | Opens | 4.1 s | 7.9 s |
| Arrives after 9 s | Only after it arrives | 6.3 s; Facebook ready later in the same page | 14.3 s; same |
| Never answers | Never | 5.8 s | 8.9 s |
| Server failure | Never | 6.4 s | 10.4 s |
| Empty replacement | Never | 1.7 s | 5.7 s |
| Blocked by policy | Never | 6.3 s | 9.7 s |
| Fails, and Firebase held | Never | 10.9 s | 14.3 s |

The Safari and interrupted-load runs were made while the Mac limited its processor for heat, so those times are high.

| Check | Result |
|---|---|
| 16 interrupted loads for each of: failing, never answering, failing with Firebase held | Always opened. Chrome 7.1 to 12.9 s, Safari 10.7 to 19.5 s. The next healthy load had Facebook ready |
| Real Safari database lock, same site | Old build never opened, also after a reload; new build 8.9 to 12.5 s on 5 loads |
| Facebook button, script loaded or late | Login runs and the token goes to `/api/v1/auth/login`, as in the old build |
| Facebook button, script failed or empty | No login, no request |
| Google button | Reaches Google's own script in every state, where the test network stops it |
| Email and password | Signs in, in every state |
| Full suite, two parts | 735 pass (725 + 10 new), 1 fails: the known starter test |
| Start-up, Customer Edit and image tests compiled for Chrome | 53 pass, 2 skipped (they read a source file) |
| Analyzer | 33 issues, as before |
| Production web build | Success; `main.dart.js` sha256 `c9be571230e1d50e74d8470ae131fdfb16199a32717025a47dd573d1cddbedea`. Working tree build: test evidence only |
| Customer Edit, backend `8b331462` | Chrome 20 of 20, Safari 19 of 20 (resized window cannot be run there) |

Evidence: `/Users/francisadediran/MoonJoin-review-evidence/customer-web-facebook-startup-2026-12-26`.

### 9.5 Open

- With the script blocked, the Facebook button does nothing and shows no message. The app already ignored every failed
  Facebook login in this way; not changed here.

- The existing 1.0.29+40 Android and iOS builds do not contain the Add Items fix.
- Not tested: a real Google, Facebook, Apple or phone sign-in, Safari on iPhone, production, a physical device.
