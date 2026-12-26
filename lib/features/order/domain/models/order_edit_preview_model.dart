/// The server's price for an edited order, from `order/edit-preview`.
///
/// Every amount on the Edit screen comes from here. [total] and
/// [walletDifference] are what the customer accepts by tapping Update Cart and
/// are sent back unchanged; the server settles only if they still hold.
class OrderEditPreview {
  final double total;
  final double walletDifference;
  final bool walletEnabled;
  final bool sufficientBalance;
  final bool canConfirm;

  final double itemsSubtotal;
  final double tax;
  final double deliveryCharge;
  final double couponDiscount;
  final double otherChargesAndDiscounts;

  /// In the order the cart was sent.
  final List<OrderEditPreviewLine> lines;

  const OrderEditPreview({
    required this.total,
    required this.walletDifference,
    required this.walletEnabled,
    required this.sufficientBalance,
    required this.canConfirm,
    required this.itemsSubtotal,
    required this.tax,
    required this.deliveryCharge,
    required this.couponDiscount,
    required this.otherChargesAndDiscounts,
    required this.lines,
  });

  /// Null when anything the customer must see or accept is missing: an incomplete
  /// preview must never be confirmable.
  static OrderEditPreview? tryParse(dynamic json) {
    try {
      final wallet = json['wallet'];
      final breakdown = json['breakdown'];
      return OrderEditPreview(
        total: (json['total'] as num).toDouble(),
        walletDifference: (wallet['difference'] as num).toDouble(),
        walletEnabled: wallet['enabled'] as bool,
        sufficientBalance: wallet['sufficient_balance'] as bool,
        canConfirm: json['can_confirm'] as bool,
        itemsSubtotal: (breakdown['items_subtotal'] as num).toDouble(),
        tax: (breakdown['tax'] as num).toDouble(),
        deliveryCharge: (breakdown['delivery_charge'] as num).toDouble(),
        couponDiscount: (breakdown['coupon_discount'] as num).toDouble(),
        otherChargesAndDiscounts: (breakdown['other_charges_and_discounts'] as num).toDouble(),
        lines: (json['lines'] as List).map((l) => OrderEditPreviewLine(
          price: (l['price'] as num).toDouble(),
          totalAddOnPrice: (l['total_add_on_price'] as num).toDouble(),
        )).toList(),
      );
    } catch (_) {
      return null;
    }
  }
}

class OrderEditPreviewLine {
  final double price;
  final double totalAddOnPrice;
  const OrderEditPreviewLine({required this.price, required this.totalAddOnPrice});
}
