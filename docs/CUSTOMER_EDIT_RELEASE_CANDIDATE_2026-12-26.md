# Customer App: Customer Edit release candidate — 2026-12-26

**Status:** IMPLEMENTED and TESTED locally. NOT staged, NOT committed, NOT pushed, NOT deployed.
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
