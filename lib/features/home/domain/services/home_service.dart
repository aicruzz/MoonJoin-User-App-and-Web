import 'package:moonjoin/features/home/domain/models/cashback_model.dart';
import 'package:moonjoin/features/home/domain/repositories/home_repository_interface.dart';
import 'package:moonjoin/features/home/domain/services/home_service_interface.dart';

class HomeService implements HomeServiceInterface{
  final HomeRepositoryInterface homeRepositoryInterface;
  HomeService({required this.homeRepositoryInterface});

  @override
  Future<List<CashBackModel>?> getCashBackOfferList() async {
    // The repository returns null when the request fails; that is "unavailable",
    // which HomeController already models as a null list.
    final dynamic offers = await homeRepositoryInterface.getList();
    return offers is List<CashBackModel> ? offers : null;
  }

  @override
  Future<CashBackModel?> getCashBackData(double amount) async {
    return await homeRepositoryInterface.getCashBackData(amount);
  }

  @override
  Future<bool> saveRegistrationSuccessful(bool status) async {
    return await homeRepositoryInterface.saveRegistrationSuccessful(status);
  }

  @override
  Future<bool> saveIsRestaurantRegistration(bool status) async {
    return await homeRepositoryInterface.saveIsRestaurantRegistration(status);
  }

  @override
  bool getRegistrationSuccessful() {
    return homeRepositoryInterface.getRegistrationSuccessful();
  }

  @override
  bool getIsRestaurantRegistration() {
    return homeRepositoryInterface.getIsRestaurantRegistration();
  }

}