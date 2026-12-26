// Customer Edit: the amount on screen is the server's, and only that amount can be
// submitted. The app used to work out its own total (no tips, packaging, service
// charge or flash discount; add-ons multiplied by quantity) while the server
// charged another. Now every cart change asks `order/edit-preview`, Update Cart
// stays disabled until that answer can be confirmed, and the update sends back the
// exact figures shown. Runs the real controller and the real Edit screen.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:moonjoin/common/models/config_model.dart';
import 'package:moonjoin/common/widgets/moonjoin/moonjoin_presentation_state.dart';
import 'package:moonjoin/features/cart/domain/models/cart_model.dart';
import 'package:moonjoin/features/item/domain/models/item_model.dart';
import 'package:moonjoin/features/order/controllers/order_edit_controller.dart';
import 'package:moonjoin/features/order/domain/models/order_details_model.dart' hide AddOn;
import 'package:moonjoin/features/order/domain/models/order_model.dart';
import 'package:moonjoin/features/order/domain/services/order_service_interface.dart';
import 'package:moonjoin/features/order/screens/order_edit_screen.dart';
import 'package:moonjoin/features/splash/controllers/splash_controller.dart';
import 'package:moonjoin/features/splash/domain/services/splash_service_interface.dart';

class _NoSuch {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(invocation.memberName.toString());
}

class _SplashService extends _NoSuch implements SplashServiceInterface {}

class _Splash extends SplashController {
  _Splash() : super(splashServiceInterface: _SplashService());
  @override
  ConfigModel? get configModel => ConfigModel(currencySymbol: 'NGN', currencySymbolDirection: 'left', digitAfterDecimalPoint: 2);
}

class _Server extends _NoSuch implements OrderServiceInterface {
  final List<List<Map<String, dynamic>>> previews = [];
  final List<Map<String, dynamic>> updates = [];
  final List<Completer<Response>> pending = [];
  bool hold = false;
  Response previewAnswer = _preview(3900, wallet: 900);
  Response updateAnswer = const Response(statusCode: 200, body: {'message': 'Order updated successfully'});

  @override
  Future<Response> previewOrderEdit({required int orderId, required List<Map<String, dynamic>> cart}) {
    previews.add(cart);
    if (!hold) return Future.value(previewAnswer);
    pending.add(Completer<Response>());
    return pending.last.future;
  }

  @override
  Future<Response> updateOrder({required int orderId, required List<Map<String, dynamic>> cart, required double acceptedTotal, required double acceptedWalletDifference, String? orderNote}) async {
    updates.add({'cart': cart, 'total': acceptedTotal, 'wallet': acceptedWalletDifference, 'note': orderNote});
    return updateAnswer;
  }
}

Map<String, dynamic> _body(double total, {double wallet = 0, bool enough = true, bool enabled = true, double other = 0, double price = 1000, int quantity = 1}) => {
  'order_id': 7, 'current_total': 3000, 'total': total, 'difference': total - 3000,
  'wallet': {'applies': wallet != 0, 'difference': wallet, 'enabled': enabled, 'sufficient_balance': enough},
  'can_confirm': enough && enabled,
  'breakdown': {'items_subtotal': total - 500 - other, 'tax': 0, 'delivery_charge': 500, 'coupon_discount': 0, 'other_charges_and_discounts': other},
  'lines': [{'item_id': 1, 'quantity': quantity, 'price': price, 'total_add_on_price': 100}],
};

Response _preview(double total, {double wallet = 0, bool enough = true, bool enabled = true, double other = 0, double price = 1000}) =>
    Response(statusCode: 200, body: _body(total, wallet: wallet, enough: enough, enabled: enabled, other: other, price: price));

OrderModel _order() => OrderModel(id: 7, orderStatus: 'confirmed', paymentStatus: 'paid', customerEditRequested: true, totalTaxAmount: 0, deliveryCharge: 500, orderNote: 'gate 2');

Item _rice() => Item(id: 1, name: 'Rice', price: 1500);

List<OrderDetailsModel> _details() => [
  OrderDetailsModel(id: 11, itemId: 1, orderId: 7, price: 1000, quantity: 2, totalAddOnPrice: 100, variation: [], foodVariation: [], addOns: [], itemDetails: _rice()),
];

CartModel _cart(Item item, int quantity) => CartModel(null, item.price, item.price!, [], [], 0, quantity, [], [], false, 10, item, null);

void main() {
  late _Server server;
  late OrderEditController controller;

  setUp(() {
    Get.testMode = true;
    server = _Server();
    controller = OrderEditController(orderServiceInterface: server);
    Get.put<SplashController>(_Splash());
    Get.put<OrderEditController>(controller);
  });
  tearDown(Get.reset);

  Future<void> openScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(500, 1400);   // the whole list, summary included
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(home: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () => Get.to(() => OrderEditScreen(orderModel: _order(), orderDetails: _details())), child: const Text('open')),
    ))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  ElevatedButton updateCart(WidgetTester tester) =>
      tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'update_cart'));

  Future<void> tapUpdateCart(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(ElevatedButton, 'update_cart'), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> closeSnackbar(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }

  Finder row(String label) => find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
  Finder inRow(String label, String value) => find.descendant(of: row(label), matching: find.text(value));

  group('Edit screen', () {
    testWidgets('waits for the server total before Update Cart can be tapped', (tester) async {
      server.hold = true;
      await openScreen(tester);
      expect(server.previews, hasLength(1));
      expect(updateCart(tester).onPressed, isNull);
      await tapUpdateCart(tester);
      expect(server.updates, isEmpty);

      server.pending.single.complete(_preview(3900, wallet: 900));
      await tester.pumpAndSettle();
      expect(updateCart(tester).onPressed, isNotNull);
      expect(inRow('Total', 'NGN 3,900.00'), findsOneWidget);
    });

    testWidgets('submits exactly the figures shown, then leaves as before', (tester) async {
      await openScreen(tester);
      await tapUpdateCart(tester);
      expect(server.updates.single['total'], 3900);
      expect(server.updates.single['wallet'], 900);
      expect(server.updates.single['note'], 'gate 2');
      expect(server.updates.single['cart'], server.previews.last, reason: 'the cart that was priced is the cart sent');
      await closeSnackbar(tester);
      expect(find.byType(OrderEditScreen), findsNothing);
    });

    testWidgets('a changed total is shown in place, charged only after another tap', (tester) async {
      await openScreen(tester);
      server.updateAnswer = Response(statusCode: 409, body: {
        'errors': [{'code': 'total_changed', 'message': 'changed'}], 'preview': _body(4100, wallet: 1100),
      });
      await tapUpdateCart(tester);
      expect(server.updates, hasLength(1));
      expect(find.text('Order Total Changed'), findsOneWidget);
      expect(inRow('Total', 'NGN 4,100.00'), findsOneWidget);
      await closeSnackbar(tester);
      expect(find.byType(OrderEditScreen), findsOneWidget);
      expect(server.updates, hasLength(1), reason: 'never resubmitted by itself');

      server.updateAnswer = const Response(statusCode: 200, body: {});
      await tapUpdateCart(tester);
      expect(server.updates.last['total'], 4100);
      expect(server.updates.last['wallet'], 1100);
      await closeSnackbar(tester);
    });

    testWidgets('an uncovered amount shows the wallet message and cannot be submitted', (tester) async {
      server.previewAnswer = _preview(9000, wallet: 6000, enough: false);
      await openScreen(tester);
      expect(find.text(OrderEditController.walletInsufficientMessage), findsOneWidget);
      expect(inRow('Total', 'NGN 9,000.00'), findsOneWidget);
      expect(updateCart(tester).onPressed, isNull);
      await controller.submitEditedOrder();
      expect(server.updates, isEmpty);

      // Funded meanwhile: tapping the message checks again.
      server.previewAnswer = _preview(9000, wallet: 6000);
      await tester.tap(find.text(OrderEditController.walletInsufficientMessage));
      await tester.pumpAndSettle();
      expect(updateCart(tester).onPressed, isNotNull);
    });

    testWidgets('the extra row appears only when it is needed', (tester) async {
      await openScreen(tester);
      expect(find.text('Other charges and discounts'), findsNothing);
      expect(find.text('Tax'), findsNothing);
      expect(inRow('Delivery Fee', 'NGN 500.00'), findsOneWidget);

      server.previewAnswer = _preview(3900, other: 450);
      await controller.refreshPreview();
      await tester.pumpAndSettle();
      expect(inRow('Other charges and discounts', 'NGN 450.00'), findsOneWidget);

      server.previewAnswer = _preview(3900, other: -120);
      await controller.refreshPreview();
      await tester.pumpAndSettle();
      expect(inRow('Other charges and discounts', '-NGN 120.00'), findsOneWidget);
    });

    testWidgets('offers no order note, which the server would not save; the vendor chat stays', (tester) async {
      await openScreen(tester);
      expect(find.text('Order Summary'), findsOneWidget, reason: 'the whole screen is built');
      expect(find.byType(EditableText), findsNothing);
      expect(find.textContaining(RegExp('note', caseSensitive: false)), findsNothing);
      expect(find.text('gate 2'), findsNothing, reason: 'nor the note the order already has, as if it could be changed');
      expect(find.text('chat_with_vendor'), findsOneWidget);
    });

    testWidgets('a failed preview blocks submission and can be retried', (tester) async {
      server.previewAnswer = const Response(statusCode: 1, statusText: 'offline');
      await openScreen(tester);
      expect(updateCart(tester).onPressed, isNull);
      server.previewAnswer = _preview(3000);
      await tester.tap(find.textContaining('Tap here to try again'));
      await tester.pumpAndSettle();
      expect(updateCart(tester).onPressed, isNotNull);
    });
  });

  group('OrderEditController', () {
    void load() => controller.loadOrder(_order(), _details());

    test('every cart change asks for a new total', () async {
      load();
      await pumpEventQueue();
      final Item beans = Item(id: 2, name: 'Beans', price: 400);
      final List<void Function()> changes = [
        () => controller.addCartItem(_cart(beans, 1)),
        () => controller.updateEditableItem(0, _cart(_rice(), 3)),
        () => controller.increaseQuantity(1),
        () => controller.decreaseQuantity(1),
        () => controller.removeItem(2),
      ];
      for (int i = 0; i < changes.length; i++) {
        changes[i]();
        expect(controller.preview, isNull, reason: 'the old total is gone at once');
        expect(controller.canSubmit, isFalse);
        await pumpEventQueue();
        expect(server.previews, hasLength(i + 2));
        expect(controller.canSubmit, isTrue);
      }
    });

    test('a late answer for an earlier cart is ignored', () async {
      server.hold = true;
      load();
      controller.increaseQuantity(1);
      server.pending[1].complete(_preview(4800, wallet: 1800));
      await pumpEventQueue();
      server.pending[0].complete(_preview(3000));
      await pumpEventQueue();
      expect(controller.preview!.total, 4800);
    });

    test('the cards take the price the server will charge', () async {
      server.previewAnswer = _preview(3900, price: 1000);
      load();
      await pumpEventQueue();
      controller.updateEditableItem(0, _cart(_rice(), 3)); // the catalogue says 1,500
      expect(controller.editableItems.single.price, 1500);
      await pumpEventQueue();
      expect(controller.editableItems.single.price, 1000);
    });

    test('an incomplete preview can never be confirmed', () async {
      for (final String key in ['total', 'wallet', 'can_confirm', 'breakdown', 'lines']) {
        server.previewAnswer = Response(statusCode: 200, body: _body(3900)..remove(key));
        load();
        await pumpEventQueue();
        expect(controller.canSubmit, isFalse, reason: key);
      }
    });

    test('the server reason is shown, and a wallet refusal keeps its wording', () async {
      server.previewAnswer = const Response(statusCode: 400, body: {'message': 'Order cannot be updated at this stage'});
      load();
      await pumpEventQueue();
      expect(controller.previewMessage, 'Order cannot be updated at this stage');
      server.previewAnswer = const Response(statusCode: 422, body: {'errors': {'cart': ['x']}});
      await controller.refreshPreview();
      expect(controller.previewMessage, contains('Tap here to try again'));
    });

    test('a food line keeps its options when the order is opened', () async {
      // As order/details returns it, so the copy made on opening is a full round trip.
      final Map<String, dynamic> json = {
        'id': 11, 'item_id': 1, 'order_id': 7, 'price': 1000, 'quantity': 1, 'total_add_on_price': 0, 'discount_on_item': 0, 'tax_amount': 0,
        'add_ons': [], 'item_campaign_id': null, 'variant': '',
        'variation': [{'name': 'Size', 'type': 'single', 'min': 0, 'max': 0, 'required': 'on', 'values': [{'label': 'Large', 'optionPrice': 0}]}],
        'item_details': {'id': 1, 'name': 'Rice', 'price': 1500, 'tax': 0, 'discount': 0, 'store_discount': 0, 'avg_rating': 0, 'rating_count': 0, 'add_ons': [], 'variations': [], 'food_variations': [], 'attributes': [], 'choice_options': []},
      };
      final OrderDetailsModel line = OrderDetailsModel.fromJson(json);
      expect(OrderDetailsModel.fromJson(line.toJson()).id, 11, reason: 'the copy itself succeeds');
      controller.loadOrder(_order(), [line]);
      await pumpEventQueue();
      expect(server.previews.last.single['variation'], [{'name': 'Size', 'values': {'label': ['Large']}}]);
      expect(identical(controller.editableItems.single, line), isFalse);
    });

    test('the Edit button rule: the vendor-confirmed stage, with or without a rider', () {
      OrderModel o(String s, String p, bool r, {String? confirmed}) => OrderModel(orderStatus: s, paymentStatus: p, customerEditRequested: r, confirmed: confirmed);
      expect(OrderEditController.canEdit(o('pending', 'unpaid', false)), isTrue);
      expect(OrderEditController.canEdit(o('pending', 'paid', false)), isFalse);
      expect(OrderEditController.canEdit(o('confirmed', 'paid', true)), isTrue);
      expect(OrderEditController.canEdit(o('confirmed', 'paid', false)), isFalse);
      expect(OrderEditController.canEdit(o('processing', 'paid', true)), isFalse);

      // A rider accepting a confirmed order keeps the vendor's timestamp and the edit.
      const String at = '2026-12-26 20:07:45';
      expect(OrderEditController.canEdit(o('accepted', 'paid', true, confirmed: at)), isTrue);
      expect(OrderEditController.canEdit(o('accepted', 'paid', false, confirmed: at)), isFalse, reason: 'the vendor has not asked');
      expect(OrderEditController.canEdit(o('accepted', 'unpaid', true)), isFalse, reason: 'never confirmed by the vendor');
      for (final String s in ['processing', 'handover', 'picked_up', 'delivered', 'canceled', 'refunded', 'failed']) {
        expect(OrderEditController.canEdit(o(s, 'paid', true, confirmed: at)), isFalse, reason: s);
      }

      // The backend never lets a guest edit, so the button is not offered.
      expect(OrderEditController.canEdit(OrderModel(orderStatus: 'pending', paymentStatus: 'unpaid', isGuest: true)), isFalse);
      expect(OrderEditController.canEdit(OrderModel(orderStatus: 'confirmed', paymentStatus: 'paid', customerEditRequested: true, isGuest: true)), isFalse);
      expect(OrderEditController.canEdit(OrderModel(orderStatus: 'pending', paymentStatus: 'unpaid', isGuest: false)), isTrue);

      // The order badge and the unavailable banner follow the same rule.
      expect(MoonJoinPresentationState.fromOrder(o('accepted', 'paid', true, confirmed: at)).unavailable, isTrue);
      expect(MoonJoinPresentationState.fromOrder(o('accepted', 'paid', true)).unavailable, isFalse);
      expect(MoonJoinPresentationState.fromOrder(o('confirmed', 'paid', true)).unavailable, isTrue);
      expect(MoonJoinPresentationState.fromOrder(o('processing', 'paid', true, confirmed: at)).unavailable, isFalse);
    });
  });
}
