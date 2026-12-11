import 'package:moonjoin/common/models/realtime_config_model.dart';
import 'package:moonjoin/features/order/domain/models/order_model.dart';

/// Why the app will not subscribe to an order's rider-location channel. Null from
/// [RiderLocationEligibility.check] means eligible.
enum RiderLocationIneligibility {
  featureDisabled,
  notAuthenticated,
  guestSession,
  missingToken,
  profileUnknown,
  noOrder,
  guestOrder,
  notOwner,
  riderUnassigned,
  statusNotTrackable,
}

/// App-side mirror of the backend's channel authorization
/// (`RiderLocationChannelAuthorizer::allowsCustomer` + `trackableOrder`):
/// the order's `user_id` is the authenticated customer, `is_guest` is 0, a rider is
/// assigned and the status is one of `RiderLocationController::TRACKABLE_STATUSES`.
///
/// The backend re-checks all of this on every subscribe; this check only stops the
/// app from opening a socket that would be refused. HTTP tracking is unaffected.
class RiderLocationEligibility {
  static const Set<String> trackableStatuses = <String>{
    'pending', 'accepted', 'confirmed', 'processing', 'handover', 'picked_up',
  };

  static RiderLocationIneligibility? check({
    required RealtimeConfigModel? config,
    required bool isLoggedIn,
    required bool isGuestSession,
    required String? token,
    required int? customerId,
    required OrderModel? order,
  }) {
    if (config == null || !config.isRiderLocationUsable) return RiderLocationIneligibility.featureDisabled;
    if (!isLoggedIn) return RiderLocationIneligibility.notAuthenticated;
    if (isGuestSession) return RiderLocationIneligibility.guestSession;
    if (token == null || token.trim().isEmpty) return RiderLocationIneligibility.missingToken;
    if (customerId == null) return RiderLocationIneligibility.profileUnknown;
    if (order == null || order.id == null) return RiderLocationIneligibility.noOrder;
    if (order.isGuest != false) return RiderLocationIneligibility.guestOrder;
    if (order.userId == null || order.userId != customerId) return RiderLocationIneligibility.notOwner;
    if (order.deliveryMan?.id == null) return RiderLocationIneligibility.riderUnassigned;
    if (!trackableStatuses.contains(order.orderStatus)) return RiderLocationIneligibility.statusNotTrackable;
    return null;
  }
}
