// Customer Edit > Add Items: products filed under a sub-category were missing.
//
// The list was requested without a category, which goes out as `category_id=null`.
// The server reads any value other than 0 as a filter, and MySQL compares 'null' as
// 0, so only products filed directly under a root category (parent_id 0) matched.
// Runs the real controllers, service and repository against a server that applies
// the same rule as ProductLogic::get_latest_products.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:moonjoin/api/api_client.dart';
import 'package:moonjoin/features/order/controllers/order_edit_controller.dart';
import 'package:moonjoin/features/order/domain/models/order_details_model.dart';
import 'package:moonjoin/features/order/domain/models/order_model.dart';
import 'package:moonjoin/features/order/domain/services/order_service_interface.dart';
import 'package:moonjoin/features/store/controllers/store_controller.dart';
import 'package:moonjoin/features/store/domain/repositories/store_repository.dart';
import 'package:moonjoin/features/store/domain/services/store_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const int _clothes = 5, _shirts = 51, _food = 6;
const Map<int, int> _parent = {_clothes: 0, _shirts: _clothes, _food: 0};
const Map<int, ({String name, int category})> _menu = {
  1: (name: 'Rice', category: _food),
  2: (name: 'Beans', category: _food),
  3: (name: 'Hat', category: _clothes),
  4: (name: 'Shirt', category: _shirts),
};

class _Server implements ApiClient {
  final List<Uri> calls = [];

  @override
  Map<String, String> getHeader() => {};

  @override
  Future<Response> getData(String uri, {Map<String, dynamic>? query, Map<String, String>? headers, bool handleError = true}) async {
    final Uri call = Uri.parse(uri);
    calls.add(call);
    final String category = call.queryParameters['category_id']!;
    final String? name = call.queryParameters['name'];
    // Search treats an empty category as none; the item list has no such case.
    final bool unfiltered = category == '0' || (name != null && category.isEmpty);
    final int id = int.tryParse(category) ?? 0;   // how MySQL compares 'null'
    return Response(statusCode: 200, body: {
      'total_size': _menu.length, 'limit': '13', 'offset': 1,
      'products': [
        for (final e in _menu.entries)
          if ((unfiltered || e.value.category == id || _parent[e.value.category] == id)
              && (name == null || e.value.name.toLowerCase().contains(name.toLowerCase())))
            {'id': e.key, 'name': e.value.name, 'price': 100, 'discount': 0},
      ],
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(invocation.memberName.toString());
}

class _Orders implements OrderServiceInterface {
  @override
  Future<Response> previewOrderEdit({required int orderId, required List<Map<String, dynamic>> cart}) async => const Response(statusCode: 500);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(invocation.memberName.toString());
}

void main() {
  late _Server server;
  late StoreController stores;
  late OrderEditController edit;

  setUp(() async {
    Get.testMode = true;
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    final prefs = await SharedPreferences.getInstance();
    stores = StoreController(storeServiceInterface: StoreService(
      storeRepositoryInterface: StoreRepository(apiClient: server, sharedPreferences: prefs)));
    Get.put<StoreController>(stores);
    edit = OrderEditController(orderServiceInterface: _Orders());
  });
  tearDown(Get.reset);

  List<String?> names(List<dynamic> items) => [for (final i in items) i.name as String?];

  void openOrderWithRice() => edit.loadOrder(OrderModel(id: 7), [
    OrderDetailsModel(id: 11, itemId: 1, orderId: 7, price: 100, quantity: 1, variation: [], foodVariation: [], addOns: []),
  ]);

  test('root-category and sub-category products are both offered', () async {
    await edit.loadStoreItems(9);
    expect(names(edit.storeItems), ['Rice', 'Beans', 'Hat', 'Shirt']);
    expect(server.calls.single.queryParameters, containsPair('category_id', '0'));
    expect(server.calls.single.queryParameters, containsPair('store_id', '9'));
  });

  test('a product already in the order is still left out', () async {
    openOrderWithRice();
    await edit.loadStoreItems(9);
    expect(names(edit.storeItems), ['Beans', 'Hat', 'Shirt']);
  });

  test('search is unchanged: same request, sub-category products found, ordered ones left out', () async {
    openOrderWithRice();
    await edit.searchStoreItems('shirt', 9);
    expect(names(edit.storeSearchItems), ['Shirt']);
    expect(server.calls.last.path, endsWith('items/search'));
    expect(server.calls.last.queryParameters, {'store_id': '9', 'name': 'shirt', 'offset': '1', 'limit': '10', 'type': 'all', 'category_id': ''});
    await edit.searchStoreItems('rice', 9);
    expect(edit.storeSearchItems, isEmpty);
    edit.clearSearch();
    expect(edit.storeSearchItems, isEmpty);
  });

  test('the store page still filters by the chosen category', () async {
    Future<List<String?>> list(int category) async =>
        names((await stores.storeServiceInterface.getStoreItemList(storeID: 9, offset: 1, categoryID: category, type: 'all'))!.items!);
    expect(await list(0), ['Rice', 'Beans', 'Hat', 'Shirt']);
    expect(await list(_clothes), ['Hat', 'Shirt']);
    expect(await list(_shirts), ['Shirt']);
    expect(await list(_food), ['Rice', 'Beans']);
  });
}
