// Cashback offer list when the request fails.
// HomeRepository.getList() returns null when /api/v1/cashback/list is not a 200
// (e.g. 403 `moduleId: Not found` before a module/address is chosen), but
// HomeService declared a non-null List and returned that null, throwing
// "type 'Null' is not a subtype of type 'FutureOr<List<CashBackModel>>'".
// A failed load is now null ("unavailable"), which HomeController and the
// cashback UI already model; a 200 is parsed exactly as before.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:moonjoin/api/api_client.dart';
import 'package:moonjoin/features/home/controllers/home_controller.dart';
import 'package:moonjoin/features/home/domain/models/cashback_model.dart';
import 'package:moonjoin/features/home/domain/repositories/home_repository.dart';
import 'package:moonjoin/features/home/domain/services/home_service.dart';
import 'package:moonjoin/util/app_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ApiClient extends GetxService implements ApiClient {
  _ApiClient(this.respond);
  Future<Response> Function() respond;
  final List<String> calls = <String>[];

  @override
  Future<Response> getData(String uri, {Map<String, dynamic>? query, Map<String, String>? headers, bool handleError = true}) {
    calls.add(uri);
    return respond();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _offer(int id) => <String, dynamic>{
  'id': id, 'title': 'Offer $id', 'cashback_type': 'amount', 'cashback_amount': 100,
  'min_purchase': 500, 'max_discount': 0, 'start_date': '2026-12-01', 'end_date': '2026-12-31', 'status': true,
};

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
  });

  HomeController controllerWith(_ApiClient api) {
    final HomeService service = HomeService(homeRepositoryInterface: HomeRepository(sharedPreferences: prefs, apiClient: api));
    return HomeController(homeServiceInterface: service);
  }

  test('403 moduleId: Not found (ApiClient error-handled response) gives null, no throw', () async {
    // With handleError: true ApiClient reports the error and returns const Response().
    final _ApiClient api = _ApiClient(() async => const Response());
    final HomeController controller = controllerWith(api);
    await controller.getCashBackOfferList();
    expect(controller.cashBackOfferList, isNull);
    expect(api.calls, <String>[AppConstants.cashBackOfferListUri]);
  });

  test('raw 403 response body gives null, no throw', () async {
    final _ApiClient api = _ApiClient(() async => const Response(statusCode: 403, body: <String, dynamic>{
      'errors': <Map<String, dynamic>>[<String, dynamic>{'code': 'moduleId', 'message': 'Not found'}],
    }));
    final HomeController controller = controllerWith(api);
    await controller.getCashBackOfferList();
    expect(controller.cashBackOfferList, isNull);
  });

  test('connection failure (statusCode 1) gives null', () async {
    final _ApiClient api = _ApiClient(() async => const Response(statusCode: 1, statusText: 'offline'));
    final HomeController controller = controllerWith(api);
    await controller.getCashBackOfferList();
    expect(controller.cashBackOfferList, isNull);
  });

  test('200 with a non-list body gives null instead of a parse crash', () async {
    final _ApiClient api = _ApiClient(() async => const Response(statusCode: 200, body: <String, dynamic>{'message': 'unexpected'}));
    final HomeController controller = controllerWith(api);
    await controller.getCashBackOfferList();
    expect(controller.cashBackOfferList, isNull);
  });

  test('valid 200 list is parsed unchanged', () async {
    final _ApiClient api = _ApiClient(() async => Response(statusCode: 200, body: <dynamic>[_offer(1), _offer(2)]));
    final HomeController controller = controllerWith(api);
    await controller.getCashBackOfferList();
    final List<CashBackModel> offers = controller.cashBackOfferList!;
    expect(offers.map((CashBackModel o) => o.id), <int>[1, 2]);
    expect(offers.first.title, 'Offer 1');
    expect(offers.first.cashbackAmount, 100);
    expect(offers.first.minPurchase, 500);
  });

  test('valid empty 200 list stays an empty list (not null)', () async {
    final _ApiClient api = _ApiClient(() async => const Response(statusCode: 200, body: <dynamic>[]));
    final HomeController controller = controllerWith(api);
    await controller.getCashBackOfferList();
    expect(controller.cashBackOfferList, isEmpty);
  });

  test('a genuine error (e.g. malformed offer) is not swallowed', () async {
    final _ApiClient api = _ApiClient(() async => const Response(statusCode: 200, body: <dynamic>['not-an-object']));
    final HomeController controller = controllerWith(api);
    await expectLater(controller.getCashBackOfferList(), throwsA(isA<TypeError>()));
  });
}
