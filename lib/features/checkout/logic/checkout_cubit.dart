import 'package:flutter_bloc/flutter_bloc.dart';
import '../data/repos/checkout_repo.dart';
import '../data/models/coupon_model.dart';
import '../../../core/networking/paymob_manager.dart';

// --- الحالات (States) ---
abstract class CheckoutState {}

class CheckoutInitial extends CheckoutState {}

class CheckoutCouponLoading extends CheckoutState {}

class CheckoutCouponApplied extends CheckoutState {
  final CouponModel coupon;
  final double discountAmount;
  final double finalTotal;
  CheckoutCouponApplied(this.coupon, this.discountAmount, this.finalTotal);
}

class CheckoutCouponError extends CheckoutState {
  final String error;
  CheckoutCouponError(this.error);
}

class CheckoutPaymobLoading extends CheckoutState {}

class CheckoutPaymobSuccess extends CheckoutState {
  final String paymentKey;
  CheckoutPaymobSuccess(this.paymentKey);
}

class CheckoutPaymobError extends CheckoutState {
  final String error;
  CheckoutPaymobError(this.error);
}

class CheckoutWalletLoading extends CheckoutState {}

class CheckoutWalletSuccess extends CheckoutState {
  final String redirectUrl;
  CheckoutWalletSuccess(this.redirectUrl);
}

class CheckoutWalletError extends CheckoutState {
  final String error;
  CheckoutWalletError(this.error);
}

class CheckoutOrderLoading extends CheckoutState {}

class CheckoutOrderSuccess extends CheckoutState {
  final String orderId;
  CheckoutOrderSuccess([this.orderId = '']);
}

class CheckoutOrderError extends CheckoutState {
  final String error;
  CheckoutOrderError(this.error);
}

// --- المحرك (Cubit) ---
class CheckoutCubit extends Cubit<CheckoutState> {
  final CheckoutRepo _repo;

  double subTotal = 0.0;
  CouponModel? appliedCoupon;
  bool _isPlacingOrder = false;

  CheckoutCubit(this._repo) : super(CheckoutInitial());

  void _safeEmit(CheckoutState nextState) {
    if (!isClosed) emit(nextState);
  }

  double _roundMoney(double value) {
    if (!value.isFinite) return 0.0;
    return (value * 100).round() / 100.0;
  }

  void initCheckout(double cartTotal) {
    subTotal = _roundMoney(cartTotal);
    appliedCoupon = null;
    _safeEmit(CheckoutInitial());
  }

  /// إعادة التحقق الحي من السعر والتوفر لحظة تأكيد الطلب
  Future<LiveCartValidationResult> validateCartLivePricesAndStock({
    required List<JsonMap> cartItems,
    bool isArabic = true,
  }) {
    return _repo.validateCartLivePricesAndStock(
      cartItems: cartItems,
      isArabic: isArabic,
    );
  }

  Future<void> applyCoupon(
      String code, {
        bool hasBundleOrOfferItems = false,
        bool blockCouponWithOffers = false,
      }) async {
    _safeEmit(CheckoutCouponLoading());
    try {
      final CouponModel? coupon = await _repo.validateCoupon(
        code.trim(),
        hasBundleOrOfferItems: hasBundleOrOfferItems,
        blockCouponWithOffers: blockCouponWithOffers,
      );
      if (coupon != null) {
        appliedCoupon = coupon;
        final double discountAmount =
        _roundMoney((subTotal * coupon.discountPercentage) / 100.0);
        final double finalTotal = _roundMoney(
          (subTotal - discountAmount).clamp(0.0, double.infinity).toDouble(),
        );
        _safeEmit(CheckoutCouponApplied(coupon, discountAmount, finalTotal));
      } else {
        appliedCoupon = null;
        _safeEmit(CheckoutCouponError('الكوبون غير صحيح أو منتهي الصلاحية ❌'));
      }
    } catch (e) {
      appliedCoupon = null;
      final String cleanMessage =
      e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      _safeEmit(
        CheckoutCouponError(
          cleanMessage.isNotEmpty
              ? cleanMessage
              : 'حدث خطأ أثناء الاتصال بالخادم',
        ),
      );
    }
  }

  void removeCoupon() {
    appliedCoupon = null;
    _safeEmit(CheckoutInitial());
  }

  Future<void> getPaymobPaymentKey({
    required double totalAmount,
    required String phone,
    required String address,
    required List<JsonMap> items,
  }) async {
    _safeEmit(CheckoutPaymobLoading());
    try {
      final JsonMap billingData = {
        'first_name': 'Client',
        'last_name': 'Name',
        'email': 'test@test.com',
        'phone_number': phone,
        'apartment': 'NA',
        'floor': 'NA',
        'street': 'NA',
        'building': 'NA',
        'shipping_method': 'NA',
        'postal_code': 'NA',
        'city': 'Cairo',
        'country': 'EG',
        'state': 'NA',
      };

      final String paymentKey = await PaymobManager.getPaymentKey(
        amount: totalAmount,
        billingData: billingData,
        phone: phone,
        address: address,
        items: items,
      );

      _safeEmit(CheckoutPaymobSuccess(paymentKey));
    } catch (e) {
      _safeEmit(CheckoutPaymobError(e.toString()));
    }
  }

  Future<void> payWithWallet({
    required double totalAmount,
    required String walletPhoneNumber,
  }) async {
    _safeEmit(CheckoutWalletLoading());
    try {
      throw Exception('خدمة المحافظ الإلكترونية قيد التحديث لرفع مستوى الأمان.');
    } catch (e) {
      _safeEmit(CheckoutWalletError(e.toString()));
    }
  }

  Future<void> placeOrder({
    required String userId,
    required List cartItems,
    required double totalSellingAmount,
    required Map shippingAddress,
    required String paymentMethod,
    String orderType = 'online',
    double earnedCashback = 0.0,
    double usedCashback = 0.0,
    double? itemsSubtotal,
    double? explicitDiscountAmount,
    bool hasOnDemandCompanion = false,
    bool combineWithOnDemandShipment = true,
    double extraSplitShippingFee = 0.0,
    String idempotencyKey = '',
    double shippingFeeCharged = 0.0,
    double actualShippingCost = 0.0,
    double depositAmount = 0.0,
    String depositPaymentMethod = '',
    String depositReference = '',
    String transferReceiptUrl = '',
    bool transferVerified = false,
    double paymentCommission = 0.0,
    String sourceTrack = '',
    String couponCode = '',
    bool isOfferBundleOrder = false,
    CheckoutStringList serialNumbers = const [],
    bool enforceLivePriceCheck = false,
  }) async {
    if (_isPlacingOrder) return;
    _isPlacingOrder = true;
    _safeEmit(CheckoutOrderLoading());

    try {
      final double effectiveSubtotal = _roundMoney(itemsSubtotal ?? subTotal);
      final double cleanSelling = _roundMoney(totalSellingAmount);
      final double cleanShipping = _roundMoney(
        shippingFeeCharged < 0 ? 0.0 : shippingFeeCharged,
      );
      final double derivedDiscount = _roundMoney(
        (effectiveSubtotal + cleanShipping - cleanSelling)
            .clamp(0.0, double.infinity)
            .toDouble(),
      );
      final double finalDiscountAmount = explicitDiscountAmount != null
          ? _roundMoney(
        explicitDiscountAmount
            .clamp(0.0, effectiveSubtotal)
            .toDouble(),
      )
          : derivedDiscount;

      final String finalStatus = (orderType == 'pos') ? 'Delivered' : 'Pending';
      final String effectiveKey = idempotencyKey.trim().isNotEmpty
          ? idempotencyKey.trim()
          : 'ord_${userId}_${DateTime.now().millisecondsSinceEpoch}';

      final List<JsonMap> normalizedItems = cartItems
          .map((item) => JsonMap.from(item as Map))
          .toList();

      final String createdOrderId = await _repo.placeOrderWithFIFO(
        userId: userId,
        cartItems: normalizedItems,
        subtotal: effectiveSubtotal,
        discountAmount: finalDiscountAmount,
        totalSellingAmount: cleanSelling,
        shippingAddress: JsonMap.from(shippingAddress),
        paymentMethod: paymentMethod,
        orderType: orderType,
        status: finalStatus,
        earnedCashback: _roundMoney(earnedCashback),
        usedCashback: _roundMoney(usedCashback),
        hasOnDemandCompanion: hasOnDemandCompanion,
        combineWithOnDemandShipment: combineWithOnDemandShipment,
        extraSplitShippingFee: _roundMoney(extraSplitShippingFee),
        idempotencyKey: effectiveKey,
        shippingFeeCharged: cleanShipping,
        actualShippingCost: _roundMoney(actualShippingCost),
        depositAmount: _roundMoney(depositAmount),
        depositPaymentMethod: depositPaymentMethod,
        depositReference: depositReference,
        transferReceiptUrl: transferReceiptUrl,
        transferVerified: transferVerified,
        paymentCommission: _roundMoney(paymentCommission),
        sourceTrack: sourceTrack,
        couponCode: couponCode.trim().isNotEmpty
            ? couponCode.trim()
            : (appliedCoupon?.code ?? ''),
        isOfferBundleOrder: isOfferBundleOrder,
        serialNumbers: serialNumbers,
        enforceLivePriceCheck: enforceLivePriceCheck,
      );

      _safeEmit(CheckoutOrderSuccess(createdOrderId));
    } catch (e) {
      final String cleanMessage =
      e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      _safeEmit(
        CheckoutOrderError(
          cleanMessage.isNotEmpty ? cleanMessage : e.toString(),
        ),
      );
    } finally {
      _isPlacingOrder = false;
    }
  }

  Future<void> linkOnDemandCompanionOrder({
    required String stockOrderId,
    required String onDemandOrderId,
    required String onDemandOrderCode,
    required bool combineWithOnDemandShipment,
  }) async {
    try {
      await _repo.linkOnDemandCompanionOrder(
        stockOrderId: stockOrderId,
        onDemandOrderId: onDemandOrderId,
        onDemandOrderCode: onDemandOrderCode,
        combineWithOnDemandShipment: combineWithOnDemandShipment,
      );
    } catch (_) {}
  }
}