import 'package:flutter_bloc/flutter_bloc.dart';
import '../data/repos/checkout_repo.dart';
import '../data/models/coupon_model.dart';
import '../../../core/networking/paymob_manager.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
// --- الحالات (States) ---
abstract class CheckoutState {}
class CheckoutInitial extends CheckoutState {}

// حالات الكوبون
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

// حالات بوابات الدفع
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

// الحالات الخاصة بإنشاء الطلب وخصم المخزون (FIFO)
class CheckoutOrderLoading extends CheckoutState {}
class CheckoutOrderSuccess extends CheckoutState {}
class CheckoutOrderError extends CheckoutState {
  final String error;
  CheckoutOrderError(this.error);
}

// --- المحرك (Cubit) ---
class CheckoutCubit extends Cubit<CheckoutState> {
  final CheckoutRepo _repo;

  double subTotal = 0.0;
  CouponModel? appliedCoupon;

  CheckoutCubit(this._repo) : super(CheckoutInitial());

  void initCheckout(double cartTotal) {
    subTotal = cartTotal;
    emit(CheckoutInitial());
  }

  Future<void> applyCoupon(String code) async {
    emit(CheckoutCouponLoading());
    try {
      final coupon = await _repo.validateCoupon(code.trim());

      if (coupon != null) {
        appliedCoupon = coupon;
        double discountAmount = (subTotal * coupon.discountPercentage) / 100;
        double finalTotal = subTotal - discountAmount;
        emit(CheckoutCouponApplied(coupon, discountAmount, finalTotal));
      } else {
        emit(CheckoutCouponError('الكوبون غير صحيح أو منتهي الصلاحية ❌'));
      }
    } catch (e) {
      emit(CheckoutCouponError('حدث خطأ أثناء الاتصال بالخادم'));
    }
  }

  void removeCoupon() {
    appliedCoupon = null;
    emit(CheckoutInitial());
  }

  // الدفع الآمن عبر Paymob
  Future<void> getPaymobPaymentKey({
    required double totalAmount,
    required String phone,
    required String address,
    required List<Map<String, dynamic>> items,
  }) async {
    emit(CheckoutPaymobLoading());
    try {
      Map<String, dynamic> billingData = {
        "first_name": "Client",
        "last_name": "Name",
        "email": "test@test.com",
        "phone_number": phone,
        "apartment": "NA",
        "floor": "NA",
        "street": "NA",
        "building": "NA",
        "shipping_method": "NA",
        "postal_code": "NA",
        "city": "Cairo",
        "country": "EG",
        "state": "NA"
      };

      String paymentKey = await PaymobManager.getPaymentKey(
        amount: totalAmount,
        billingData: billingData,
        phone: phone,
        address: address,
        items: items,
      );

      emit(CheckoutPaymobSuccess(paymentKey));
    } catch (e) {
      emit(CheckoutPaymobError(e.toString()));
    }
  }

  // الدفع بالمحفظة الإلكترونية
  Future<void> payWithWallet({
    required double totalAmount,
    required String walletPhoneNumber,
  }) async {
    emit(CheckoutWalletLoading());
    try {
      throw Exception('خدمة المحافظ الإلكترونية قيد التحديث لرفع مستوى الأمان.');
    } catch (e) {
      emit(CheckoutWalletError(e.toString()));
    }
  }

  // الدالة الجديدة: إنشاء الطلب وخصم المخزون بنظام الدفعات (FIFO) والقيد المحاسبي
  // الدالة الجديدة: إنشاء الطلب وخصم المخزون بنظام الدفعات (FIFO) والقيد المحاسبي + كاش باك الأمانة
  // الدالة الجديدة: إنشاء الطلب وخصم المخزون بنظام الدفعات (FIFO) والقيد المحاسبي + كاش باك الأمانة
  // الدالة الجديدة: إنشاء الطلب وخصم المخزون بنظام الدفعات (FIFO) والقيد المحاسبي + كاش باك الأمانة
  Future<void> placeOrder({
    required String userId,
    required List cartItems,
    required double totalSellingAmount,
    required Map shippingAddress,
    required String paymentMethod,
    String orderType = 'online',
    double earnedCashback = 0.0,
    double usedCashback = 0.0,
  }) async {
    emit(CheckoutOrderLoading());
    try {
      double discountAmount = subTotal - totalSellingAmount;

      String finalStatus = (orderType == 'pos') ? 'Delivered' : 'Pending';

      await _repo.placeOrderWithFIFO(
        userId: userId,
        cartItems: cartItems.cast(),
        subtotal: subTotal,
        discountAmount: discountAmount,
        totalSellingAmount: totalSellingAmount,
        shippingAddress: shippingAddress.cast(),
        paymentMethod: paymentMethod,
        orderType: orderType,
        status: finalStatus,
      );

      // ربط بيانات كاش باك الأمانة بالأوردر وتحديث محفظة العميل
      if (userId != 'guest' && userId.isNotEmpty) {
        final firestore = FirebaseFirestore.instance;

        // 1. خصم الرصيد المستخدم من محفظة العميل فوراً
        if (usedCashback > 0) {
          await firestore.collection('users').doc(userId).set({
            'cashbackBalance': FieldValue.increment(-usedCashback),
          }, SetOptions(merge: true));
        }

        // 2. تسجيل قيمة الكاش باك المستحقة داخل مستند الأوردر ليُصرف عند التسليم (Delivered)
        if (earnedCashback > 0 || usedCashback > 0) {
          final userOrdersSnap = await firestore
              .collection('orders')
              .where('userId', isEqualTo: userId)
              .get();

          if (userOrdersSnap.docs.isNotEmpty) {
            final sortedDocs = userOrdersSnap.docs.toList()
              ..sort((a, b) {
                final aTime = (a.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
                final bTime = (b.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
                return bTime.compareTo(aTime);
              });

            await sortedDocs.first.reference.update({
              'earnedCashback': earnedCashback,
              'usedCashback': usedCashback,
              'cashbackCredited': orderType == 'pos',
            });

            if (orderType == 'pos' && earnedCashback > 0) {
              await firestore.collection('users').doc(userId).set({
                'cashbackBalance': FieldValue.increment(earnedCashback),
              }, SetOptions(merge: true));
            }
          }
        }
      }

      emit(CheckoutOrderSuccess());
    } catch (e) {
      emit(CheckoutOrderError(e.toString().replaceAll('Exception: ', '')));
    }
  }
}