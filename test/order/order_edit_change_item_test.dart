// Customer Edit → Change. The details page looked the ordered item up in the
// shopping cart and, not finding it there, went back to quantity 1: once on opening
// and again on every option tap. Changing only an extra therefore cut "3 × Rice" to
// one. An ordered line now keeps its own quantity and selections until the customer
// changes them; the shopping flows still follow the cart exactly as before.
//
// The vendor may also have changed the menu since the order. Choices used to be carried
// over by position, so a reordered menu silently saved other options and a new group
// broke the page. They are now matched by name (extras by id), and whatever has no
// single match must be settled by the customer before Save.
// Runs the real Edit screen, details page, ItemController and ItemService.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:moonjoin/common/enums/data_source_enum.dart';
import 'package:moonjoin/common/models/module_model.dart';
import 'package:moonjoin/common/widgets/quantity_button.dart';
import 'package:moonjoin/features/cart/controllers/cart_controller.dart';
import 'package:moonjoin/features/cart/domain/models/cart_model.dart';
import 'package:moonjoin/features/cart/domain/services/cart_service_interface.dart';
import 'package:moonjoin/features/auth/controllers/auth_controller.dart';
import 'package:moonjoin/features/auth/domain/services/auth_service_interface.dart';
import 'package:moonjoin/features/favourite/controllers/favourite_controller.dart';
import 'package:moonjoin/features/favourite/domain/services/favourite_service_interface.dart';
import 'package:moonjoin/features/item/controllers/item_controller.dart';
import 'package:moonjoin/features/item/domain/models/item_model.dart';
import 'package:moonjoin/features/item/domain/repositories/item_repository_interface.dart';
import 'package:moonjoin/features/item/domain/services/item_service.dart';
import 'package:moonjoin/features/item/screens/food_details_screen.dart';
import 'package:moonjoin/features/order/controllers/order_edit_controller.dart';
import 'package:moonjoin/features/order/domain/models/order_details_model.dart' hide AddOn;
import 'package:moonjoin/features/order/domain/models/order_line_selection.dart';
import 'package:moonjoin/features/order/domain/models/order_model.dart';
import 'package:moonjoin/features/order/domain/services/order_service_interface.dart';
import 'package:moonjoin/features/order/screens/order_edit_screen.dart';
import 'package:moonjoin/features/splash/controllers/splash_controller.dart';
import 'package:moonjoin/features/splash/domain/services/splash_service_interface.dart';

class _NoSuch {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(invocation.memberName.toString());
}

class _AuthService extends _NoSuch implements AuthServiceInterface {
  @override
  bool isSharedPrefNotificationActive() => false;
}

class _Auth extends AuthController {
  _Auth() : super(authServiceInterface: _AuthService());
  @override
  bool isLoggedIn() => false;
  @override
  bool isGuestLoggedIn() => false;
}

class _FavouriteService extends _NoSuch implements FavouriteServiceInterface {}

class _CartService extends _NoSuch implements CartServiceInterface {
  @override
  int isExistInCart(List<CartModel> cartList, int? itemID, String variationType, bool isUpdate, int? cartIndex) =>
      cartList.indexWhere((c) => c.item!.id == itemID);
}

class _Cart extends CartController {
  _Cart() : super(cartServiceInterface: _CartService());
  final List<CartModel> lines = [];
  @override
  List<CartModel> get cartList => lines;
}

Map<String, dynamic> _moduleConfig({required bool food}) => {
  'stock': !food, 'add_on': food, 'show_restaurant_text': food, 'veg_non_veg': food, 'unit': !food, 'order_attachment': false,
  'order_place_to_schedule_interval': !food, 'always_open': false, 'all_zone_service': false, 'item_available_time': food,
  'is_parcel': false, 'organic': !food, 'cutlery': food, 'common_condition': false, 'nutrition': true, 'allergy': true,
  'basic': false, 'halal': true, 'brand': false, 'generic_name': false, 'is_rental': false,
};

class _SplashService extends _NoSuch implements SplashServiceInterface {
  ModuleModel? cache;
  @override
  bool? showIntro() => false;
  @override
  Future<Response> getConfigData({required DataSourceEnum source}) async => Response(statusCode: 200, body: <String, dynamic>{
    'maintenance_mode': false, 'app_minimum_version_android': 0, 'app_minimum_version_ios': 0,
    'currency_symbol': 'NGN', 'currency_symbol_direction': 'left', 'digit_after_decimal_point': 0, 'toggle_veg_non_veg': true,
    'module_config': <String, dynamic>{
      'module_type': <String>['grocery', 'food'], 'grocery': _moduleConfig(food: false), 'food': _moduleConfig(food: true),
    },
  });
  @override
  Future<void> setModule(ModuleModel? module) async {}
  @override
  Future<ModuleModel?> setCacheModule(ModuleModel? module) async => cache = module;
  @override
  ModuleModel? getCacheModule() => cache;
}

class _ItemRepository extends _NoSuch implements ItemRepositoryInterface {}

class _ItemService extends ItemService {
  _ItemService() : super(itemRepositoryInterface: _ItemRepository());
  Map<String, dynamic> Function() details = _rice;
  @override
  Future<Item?> getItemDetails(int? itemID, {int? moduleId}) async => Item.fromJson(details());
}

/// Prices whatever cart it is sent, as the backend does: options and quantity from
/// the line, extras at their own quantity. The app's own figures are not read.
class _Server extends _NoSuch implements OrderServiceInterface {
  final List<List<Map<String, dynamic>>> previews = [];
  final List<Map<String, dynamic>> updates = [];

  static const Map<String, double> options = {'Medium': 0, 'Large': 500, 'Beef': 0, 'Fish': 200, 'Mild': 0, 'Hot': 0, 'Slaw': 0, 'Beans': 250};
  static const Map<int, double> extras = {1: 500, 2: 300};

  @override
  Future<Response> previewOrderEdit({required int orderId, required List<Map<String, dynamic>> cart}) async {
    previews.add(cart);
    double subtotal = 0;
    final List<Map<String, dynamic>> lines = [];
    for (final line in cart) {
      double price = 1000;
      for (final group in line['variation'] as List) {
        for (final label in group['values']['label'] as List) {
          price += options[label]!;
        }
      }
      double extrasTotal = 0;
      for (int i = 0; i < (line['add_on_ids'] as List).length; i++) {
        extrasTotal += extras[line['add_on_ids'][i]]! * (line['add_on_qtys'][i] as int);
      }
      subtotal += price * (line['quantity'] as int) + extrasTotal;
      lines.add({'item_id': line['item_id'], 'quantity': line['quantity'], 'price': price, 'total_add_on_price': extrasTotal});
    }
    return Response(statusCode: 200, body: {
      'order_id': 7, 'current_total': 0, 'total': subtotal + 500, 'difference': 0,
      'wallet': {'applies': false, 'difference': 0, 'enabled': true, 'sufficient_balance': true}, 'can_confirm': true,
      'breakdown': {'items_subtotal': subtotal, 'tax': 0, 'delivery_charge': 500, 'coupon_discount': 0, 'other_charges_and_discounts': 0},
      'lines': lines,
    });
  }

  @override
  Future<Response> updateOrder({required int orderId, required List<Map<String, dynamic>> cart, required double acceptedTotal, required double acceptedWalletDifference, String? orderNote}) async {
    updates.add({'cart': cart, 'total': acceptedTotal});
    return const Response(statusCode: 422, body: {}); // keeps the screen open
  }
}

Map<String, dynamic> _group(String name, List<String> labels, {String type = 'single', int min = 0, int max = 0}) => {
  'name': name, 'type': type, 'min': min, 'max': max, 'required': 'on',
  'values': [for (final l in labels) {'label': l, 'optionPrice': _Server.options[l]}],
};

Map<String, dynamic> _rice() => {
  'id': 617, 'name': 'Rice', 'module_id': 3, 'module_type': 'food', 'store_id': 1, 'store_name': 'Chruzz', 'price': 1000, 'discount': 0,
  'discount_type': 'percent', 'tax': 0, 'store_discount': 0, 'stock': 0, 'schedule_order': true, 'veg': 0, 'avg_rating': 0, 'rating_count': 0,
  'variations': <dynamic>[], 'choice_options': <dynamic>[], 'attributes': <dynamic>[],
  'food_variations': [
    _group('Size', ['Medium', 'Large']),
    _group('Protein', ['Beef', 'Fish'], type: 'multi', min: 1, max: 2),
  ],
  'available_time_starts': '00:00:00', 'available_time_ends': '23:59:59',
  'add_ons': [{'id': 1, 'name': 'Chicken', 'price': 500}, {'id': 2, 'name': 'Plantain', 'price': 300}],
};

/// 3 × Rice, Large, Beef + Fish, with 2 × Chicken — as order/details returns it.
OrderDetailsModel _line() => OrderDetailsModel.fromJson({
  'id': 11, 'item_id': 617, 'order_id': 7, 'price': 1700, 'quantity': 3, 'total_add_on_price': 1000, 'discount_on_item': 0, 'tax_amount': 0,
  'add_ons': [{'id': 1, 'name': 'Chicken', 'price': 500, 'quantity': 2}], 'item_campaign_id': null, 'variant': '',
  'variation': [_group('Size', ['Large']), _group('Protein', ['Beef', 'Fish'], type: 'multi', min: 1, max: 2)],
  'item_details': _rice(),
});

const List<Map<String, dynamic>> _orderedOptions = [
  {'name': 'Size', 'values': {'label': ['Large']}},
  {'name': 'Protein', 'values': {'label': ['Beef', 'Fish']}},
];

CartModel _shoppingCartLine(int quantity, {int? id}) => CartModel(id, 1000, 1000, <Variation>[], [[false, true], [true, true]], 0, quantity,
    <AddOn>[AddOn(id: 2, quantity: 4)], <AddOns>[], false, 0, Item.fromJson(_rice()), null);

void main() {
  late _Server server;
  late _Cart cart;
  late _ItemService itemService;
  late ItemController items;
  late OrderEditController orders;
  late SplashController splash;

  setUp(() {
    Get.testMode = true;
    server = _Server();
    cart = _Cart();
    itemService = _ItemService();
    items = ItemController(itemServiceInterface: itemService);
    orders = OrderEditController(orderServiceInterface: server);
    splash = SplashController(splashServiceInterface: _SplashService());
    Get.put<AuthController>(_Auth());
    Get.put<SplashController>(splash);
    Get.put<CartController>(cart);
    Get.put<FavouriteController>(FavouriteController(favouriteServiceInterface: _FavouriteService()));
    Get.put<ItemController>(items);
    Get.put<OrderEditController>(orders);
  });
  tearDown(Get.reset);

  Future<void> start(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(600, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await splash.getConfigData(routeAfterLoad: false);
    await tester.pump();
    await splash.setModule(ModuleModel(id: 3, moduleType: 'food'));
    await tester.pumpWidget(GetMaterialApp(home: home));
    await tester.pumpAndSettle();
  }

  Future<void> openEdit(WidgetTester tester) => start(tester, OrderEditScreen(
    orderModel: OrderModel(id: 7, orderStatus: 'confirmed', paymentStatus: 'paid', customerEditRequested: true), orderDetails: [_line()],
  ));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }
  Future<void> change(WidgetTester tester) async {
    await tap(tester, find.text('change'));
    expect(find.byType(FoodDetailsScreen), findsOneWidget);
  }
  Future<void> save(WidgetTester tester) async {
    await tap(tester, find.text('save'));
    expect(find.byType(FoodDetailsScreen), findsNothing);
  }

  /// The item's own stepper, in the footer beside Save.
  Finder stepper({required bool plus}) => find.byWidgetPredicate((w) => w is QuantityButton && w.isIncrement == plus);
  Finder shownQuantity(int quantity) => find.descendant(
      of: find.ancestor(of: stepper(plus: true), matching: find.byType(Row)).first, matching: find.text('$quantity'));
  Map<String, dynamic> sent() => server.previews.last.single;

  group('Change on an ordered item', () {
    testWidgets('opens with the ordered quantity, options and extras', (tester) async {
      await openEdit(tester);
      await change(tester);
      expect(shownQuantity(3), findsOneWidget);
      expect(items.selectedVariations, [[false, true], [true, true]]);
      expect(items.addOnActiveList, [true, false]);
      expect(items.addOnQtyList, [2, 1]);
    });

    testWidgets('saving without a change sends the same line and the same total', (tester) async {
      await openEdit(tester);
      final double total = orders.preview!.total;
      expect(total, 3 * 1700 + 2 * 500 + 500);
      await change(tester);
      await save(tester);
      expect(sent()['quantity'], 3);
      expect(sent()['variation'], _orderedOptions);
      expect(sent()['add_on_ids'], [1]);
      expect(sent()['add_on_qtys'], [2]);
      expect(orders.preview!.total, total);
    });

    testWidgets('changing only an extra keeps the quantity and the options', (tester) async {
      await openEdit(tester);
      await change(tester);
      await tap(tester, find.text('Plantain'));
      expect(shownQuantity(3), findsOneWidget);
      await save(tester);
      expect(sent()['quantity'], 3);
      expect(sent()['variation'], _orderedOptions);
      expect(sent()['add_on_ids'], [1, 2]);
      expect(sent()['add_on_qtys'], [2, 1]);
      expect(orders.preview!.total, 3 * 1700 + 2 * 500 + 300 + 500);
    });

    testWidgets('changing only a food option keeps the quantity, extras and other options', (tester) async {
      await openEdit(tester);
      await change(tester);
      await tap(tester, find.text('Medium'));
      expect(shownQuantity(3), findsOneWidget);
      await tap(tester, find.text('Fish')); // multi-select: turned off
      expect(shownQuantity(3), findsOneWidget);
      await save(tester);
      expect(sent()['quantity'], 3);
      expect(sent()['variation'], [
        {'name': 'Size', 'values': {'label': ['Medium']}},
        {'name': 'Protein', 'values': {'label': ['Beef']}},
      ]);
      expect(sent()['add_on_ids'], [1]);
      expect(sent()['add_on_qtys'], [2]);
      expect(orders.preview!.total, 3 * 1000 + 2 * 500 + 500);
    });

    testWidgets('an intentional quantity change is kept, also after an option tap', (tester) async {
      await openEdit(tester);
      await change(tester);
      await tap(tester, stepper(plus: true));
      await tap(tester, stepper(plus: true));
      await tap(tester, stepper(plus: false));
      expect(shownQuantity(4), findsOneWidget);
      await tap(tester, find.text('Medium'));
      expect(shownQuantity(4), findsOneWidget);
      await save(tester);
      expect(sent()['quantity'], 4);
      expect(orders.preview!.total, 4 * 1200 + 2 * 500 + 500);

      // And Change again starts from what was just chosen.
      await change(tester);
      expect(shownQuantity(4), findsOneWidget);
      expect(items.selectedVariations, [[true, false], [true, true]]);
    });

    testWidgets('the same item in the shopping cart does not leak into the order', (tester) async {
      cart.lines.add(_shoppingCartLine(9, id: 5));
      await openEdit(tester);
      await change(tester);
      expect(shownQuantity(3), findsOneWidget);
      expect(items.addOnActiveList, [true, false]);
      expect(items.addOnQtyList, [2, 1]);
      await save(tester);
      expect(sent()['quantity'], 3);
      expect(cart.lines.single.quantity, 9);
    });

    testWidgets('Update Cart submits the previewed cart and total', (tester) async {
      await openEdit(tester);
      await change(tester);
      await tap(tester, find.text('Plantain'));
      await save(tester);
      final Map<String, dynamic> priced = sent();
      await tester.tap(find.widgetWithText(ElevatedButton, 'update_cart'));
      await tester.pump();
      // The app's own figures are replaced by the previewed ones and never read back.
      const List<String> figures = ['price', 'total_add_on_price'];
      Map<String, dynamic> chosen(Map<String, dynamic> line) => {...line}..removeWhere((key, _) => figures.contains(key));
      expect(chosen((server.updates.single['cart'] as List).single), chosen(priced));
      expect(server.updates.single['total'], 3 * 1700 + 2 * 500 + 300 + 500);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });
  });

  group('The menu changed after the order', () {
    /// The menu as it is now; the order still carries the one it was placed from.
    void menu(void Function(List<Map<String, dynamic>> groups, Map<String, dynamic> item) edit) => itemService.details = () {
      final Map<String, dynamic> item = _rice();
      edit(item['food_variations'] as List<Map<String, dynamic>>, item);
      return item;
    };
    const String changed = 'menu_changed_since_you_ordered';
    Finder gone(String what) => find.text('$what is_no_longer_available');

    /// Save is refused: the page stays, nothing is priced, the line is as it was.
    Future<void> refused(WidgetTester tester) async {
      final int previews = server.previews.length;
      await tester.tap(find.text('save'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(FoodDetailsScreen), findsOneWidget);
      expect(server.previews, hasLength(previews));
      expect(orders.editableItems.single.id, 11);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    }

    testWidgets('reordered groups keep the ordered options and total', (tester) async {
      menu((groups, _) => groups.insert(0, groups.removeLast()));
      await openEdit(tester);
      final double total = orders.preview!.total;
      await change(tester);
      expect(find.text(changed), findsNothing);
      expect(items.selectedVariations, [[true, true], [false, true]]);
      await save(tester);
      expect(sent()['variation'], unorderedEquals(_orderedOptions));
      expect([sent()['quantity'], sent()['add_on_ids'], sent()['add_on_qtys']], [3, [1], [2]]);
      expect(orders.preview!.total, total);
    });

    testWidgets('reordered options within a group keep the ordered options and total', (tester) async {
      menu((groups, _) => groups[0] = _group('Size', ['Large', 'Medium']));
      await openEdit(tester);
      final double total = orders.preview!.total;
      await change(tester);
      expect(find.text(changed), findsNothing);
      expect(items.selectedVariations.first, [true, false]);
      await save(tester);
      expect(sent()['variation'], _orderedOptions);
      expect(orders.preview!.total, total);
    });

    testWidgets('a new required group must be answered; the rest is kept and priced again', (tester) async {
      menu((groups, _) => groups.insert(0, _group('Side', ['Slaw', 'Beans'])));
      await openEdit(tester);
      await change(tester);
      expect(tester.takeException(), isNull);
      expect(find.text(changed), findsOneWidget);
      expect(find.text('choose_an_option_for Side'), findsOneWidget);
      expect(items.selectedVariations, [[false, false], [false, true], [true, true]]);
      await refused(tester);

      await tap(tester, find.text('Beans'));
      expect(find.text(changed), findsNothing);
      expect(shownQuantity(3), findsOneWidget);
      await save(tester);
      expect(sent()['variation'], [{'name': 'Side', 'values': {'label': ['Beans']}}, ..._orderedOptions]);
      expect([sent()['quantity'], sent()['add_on_ids'], sent()['add_on_qtys']], [3, [1], [2]]);
      final double total = 3 * 1950 + 2 * 500 + 500;
      expect(orders.preview!.total, total);

      // Nothing is submitted until this total is accepted.
      expect(server.updates, isEmpty);
      await tester.tap(find.widgetWithText(ElevatedButton, 'update_cart'));
      await tester.pump();
      expect(server.updates.single['total'], total);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });

    testWidgets('a new required choose-several group without a minimum must be answered too', (tester) async {
      menu((groups, _) => groups.add(_group('Side', ['Slaw', 'Beans'], type: 'multi', max: 2)));
      await openEdit(tester);
      await change(tester);
      await refused(tester);
      await tap(tester, find.text('Slaw'));
      await save(tester);
      expect(sent()['quantity'], 3);
    });

    testWidgets('a new optional group needs nothing', (tester) async {
      menu((groups, _) => groups.add(_group('Side', ['Slaw', 'Beans'])..['required'] = 'off'));
      await openEdit(tester);
      await change(tester);
      expect(find.text(changed), findsNothing);
      await save(tester);
      expect(sent()['variation'], _orderedOptions);
    });

    testWidgets('a removed group is named and must be given up explicitly', (tester) async {
      menu((groups, _) => groups.removeAt(0));
      await openEdit(tester);
      await change(tester);
      expect(gone('Size: Large'), findsOneWidget);
      await refused(tester);
      await tap(tester, find.text('continue_without_it'));
      expect(find.text(changed), findsNothing);
      await save(tester);
      expect(sent()['variation'], [_orderedOptions[1]]);
      expect([sent()['quantity'], sent()['add_on_ids'], sent()['add_on_qtys']], [3, [1], [2]]);
      expect(orders.preview!.total, 3 * 1200 + 2 * 500 + 500);
    });

    testWidgets('a removed option in a required group needs a replacement, not just an OK', (tester) async {
      menu((groups, _) => groups[0] = _group('Size', ['Medium', 'Mild']));
      await openEdit(tester);
      await change(tester);
      expect(gone('Size: Large'), findsOneWidget);
      expect(find.text('choose_an_option_for Size'), findsOneWidget);
      expect(items.selectedVariations.first, [false, false]);
      await tap(tester, find.text('continue_without_it'));
      await refused(tester);
      await tap(tester, find.text('Medium'));
      await save(tester);
      expect(sent()['variation'], [{'name': 'Size', 'values': {'label': ['Medium']}}, _orderedOptions[1]]);
    });

    testWidgets('picking the replacement settles a choose-one group', (tester) async {
      menu((groups, _) => groups[0] = _group('Size', ['Medium', 'Mild']));
      await openEdit(tester);
      await change(tester);
      await tap(tester, find.text('Medium'));
      expect(find.text(changed), findsNothing);
      expect(shownQuantity(3), findsOneWidget);
      await save(tester);
      expect(sent()['quantity'], 3);
    });

    testWidgets('a removed option in a choose-several group keeps the others and must be given up explicitly', (tester) async {
      menu((groups, _) => groups[1] = _group('Protein', ['Hot', 'Beef'], type: 'multi', min: 1, max: 2));
      await openEdit(tester);
      await change(tester);
      expect(gone('Protein: Fish'), findsOneWidget);
      expect(items.selectedVariations[1], [false, true]);
      await tap(tester, find.text('Hot')); // may be a replacement or just another choice
      await refused(tester);
      await tap(tester, find.text('Hot'));
      await tap(tester, find.text('continue_without_it'));
      await save(tester);
      expect(sent()['variation'], [_orderedOptions[0], {'name': 'Protein', 'values': {'label': ['Beef']}}]);
    });

    testWidgets('a removed extra is named and must be given up explicitly', (tester) async {
      menu((_, item) => (item['add_ons'] as List).removeAt(0));
      await openEdit(tester);
      await change(tester);
      expect(gone('Chicken'), findsOneWidget);
      await refused(tester);
      await tap(tester, find.text('continue_without_it'));
      await save(tester);
      expect(sent()['add_on_ids'], isEmpty);
      expect(sent()['variation'], _orderedOptions);
    });

    testWidgets('leaving without saving changes nothing', (tester) async {
      menu((groups, _) => groups.removeAt(0));
      await openEdit(tester);
      await change(tester);
      await tap(tester, find.byIcon(Icons.arrow_back).last);
      expect(server.previews, hasLength(1));
      expect(orders.editableItems.single.foodVariation!.map((g) => g.name), ['Size', 'Protein']);
      expect(items.orderLineSaveBlocker, isNull, reason: 'the edit is over');
    });
  });

  group('Shopping flows are unchanged', () {
    testWidgets('a new item starts at 1, and an option tap goes back to 1', (tester) async {
      await start(tester, FoodDetailsScreen(itemId: 617, item: Item.fromJson(_rice())));
      expect(shownQuantity(1), findsOneWidget);
      await tap(tester, stepper(plus: true));
      expect(shownQuantity(2), findsOneWidget);
      await tap(tester, find.text('Medium'));
      expect(shownQuantity(1), findsOneWidget);
    });

    testWidgets('a cart line opens with, and follows, the cart', (tester) async {
      cart.lines.add(_shoppingCartLine(9, id: 5));
      await start(tester, FoodDetailsScreen(itemId: 617, item: Item.fromJson(_rice()), cart: _shoppingCartLine(9, id: 5)));
      expect(items.cartIndex, 0);
      expect(shownQuantity(9), findsOneWidget);
      await tap(tester, find.text('Medium')); // not a cart line
      expect(items.cartIndex, -1);
      expect(shownQuantity(1), findsOneWidget);
    });

    testWidgets('after Change is closed, items follow the cart again', (tester) async {
      await openEdit(tester);
      await change(tester);
      await tap(tester, find.byIcon(Icons.arrow_back).last);
      expect(find.byType(FoodDetailsScreen), findsNothing);
      expect(orders.editableItems.single.quantity, 3, reason: 'leaving without Save changes nothing');

      cart.lines.add(_shoppingCartLine(9, id: 5));
      expect(await items.setExistInCart(Item.fromJson(_rice()), [[false, true], [true, true]]), 0);
      expect(items.quantity, 9);
    });
  });

  testWidgets('a non-food variation change keeps the ordered quantity; shopping still resets', (tester) async {
    await start(tester, const SizedBox());
    await splash.setModule(ModuleModel(id: 5, moduleType: 'grocery'));
    itemService.details = () => {
      ..._rice(), 'module_type': 'grocery', 'module_id': 5, 'food_variations': <dynamic>[], 'add_ons': <dynamic>[],
      'choice_options': [{'name': 'choice_1', 'title': 'Pack', 'options': ['Small', 'Big']}],
      'variations': [{'type': 'Small', 'price': 1000, 'stock': 9}, {'type': 'Big', 'price': 2000, 'stock': 9}],
    };
    final Item item = Item.fromJson(itemService.details());
    final CartModel line = CartModel(null, 2000, 2000, [Variation(type: 'Big', price: 2000, stock: 9)], [], 0, 3, [], [], false, 9, item, null);

    items.beginOrderLineEdit(line, OrderLineSelection(OrderDetailsModel(variation: [Variation(type: 'Big')])));
    await items.getItemDetails(itemId: 617, cart: line);
    await tester.pump();
    expect([items.quantity, items.variationIndex], [3, [1]]);
    items.setCartVariationIndex(0, 0, items.item);
    await tester.pump();
    expect([items.quantity, items.variationIndex], [3, [0]]);
    items.endOrderLineEdit(line);

    await items.getItemDetails(itemId: 617);
    await tester.pump();
    await items.setQuantity(true, 9, null);
    expect(items.quantity, 2);
    items.setCartVariationIndex(0, 1, items.item);
    await tester.pump();
    expect(items.quantity, 1);
  });
}
