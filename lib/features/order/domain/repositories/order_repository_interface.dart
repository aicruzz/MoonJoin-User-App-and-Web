import 'package:get/get_connect/http/src/response/response.dart';
import 'package:image_picker/image_picker.dart';
import 'package:moonjoin/features/checkout/domain/models/payment_model.dart';
import 'package:moonjoin/interfaces/repository_interface.dart';

abstract class OrderRepositoryInterface extends RepositoryInterface {
  @override
  Future get(String? id, {String? guestId});
  @override
  Future getList({int? offset, bool isRunningOrder = false, bool isHistoryOrder = false, bool isCancelReasons = false, bool isRefundReasons = false, bool fromDashboard, bool isSupportReasons = false});
  Future<Response> submitRefundRequest(Map<String, String> body, XFile? data);
  Future<Response> trackOrder(String? orderID, String? guestId, {String? contactNumber});
  Future<bool> cancelOrder({required String orderID, String? reason, String? guestId, required bool isParcel, List<String>? reasons, String? comment});
  Future<Response> switchToCOD(String? orderID, {String? guestId});
  Future<Response> switchToWalletPayment(String? orderID);
  Future<bool> submitParcelReturn({required int orderId, required String orderStatus, required int returnOtp});
  Future<PaymentModel?> getPaymentFailedDetails(String? orderID);
  Future<Response> previewOrderEdit({required int orderId, required List<Map<String, dynamic>> cart});
  Future<Response> updateOrder({required int orderId, required List<Map<String, dynamic>> cart, required double acceptedTotal, required double acceptedWalletDifference, String? orderNote});
}