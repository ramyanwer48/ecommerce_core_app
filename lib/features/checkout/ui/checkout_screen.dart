import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/routing/routes.dart';
import '../../../core/di/dependency_injection.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../cart/logic/cart_cubit.dart';
import '../logic/checkout_cubit.dart';
import '../data/models/address_model.dart';
import 'addresses_screen.dart';
import '../../on_demand/data/models/on_demand_config_model.dart';
import '../../on_demand/data/models/on_demand_order_model.dart';
import '../../on_demand/data/repos/on_demand_core_repo.dart';
import '../../on_demand/data/repos/on_demand_orders_ledger_repo.dart';
import '../../on_demand/services/on_demand_ai_pipeline_service.dart';

typedef _JsonMap = Map<String, dynamic>;

class _CartSplitResult {
  final List<_JsonMap> stockItems;
  final List<_JsonMap> onDemandItems;

  const _CartSplitResult({
    required this.stockItems,
    required this.onDemandItems,
  });
}

class CheckoutScreen extends StatefulWidget {
  final double cartTotal;

  const CheckoutScreen({super.key, required this.cartTotal});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
final _formKey = GlobalKey<FormState>();
final TextEditingController _couponController = TextEditingController();
final TextEditingController _fullNameController = TextEditingController();
final TextEditingController _phoneController = TextEditingController();
final TextEditingController _addressController = TextEditingController();
final TextEditingController _walletPhoneController = TextEditingController();
final TextEditingController _instapayRefController = TextEditingController();

String _selectedPaymentMethod = 'cash';

// إعدادات الدفع والـ QR من Firestore
bool isLoadingPaymentSettings = true;
String activeWalletType = 'orange';
String activeWalletPhone = '01281776444';
String? activeWalletQrUrl;

String activeInstaBank = 'nbk';
String activeInstaVpa = 'store@nbk';
String? activeInstaQrUrl;

// إعدادات نظام كاش باك الأمانة (Honest CashBack)
bool _isCashbackEnabled = true;
double _cashbackPercentage = 3.0;
double _maxCashbackPerOrder = 150.0;
double _minOrderForCashback = 500.0;
int _minCompletedOrdersRequired = 0;

double _userCashbackBalance = 0.0;
int _userCompletedOrdersCount = 0;
bool _useAvailableCashback = false;

// إعدادات التوريد والمصداقية والسلة المختلطة الديناميكية (صفر ثوابت)
OnDemandConfigModel _storeConfig = OnDemandConfigModel.defaults();
bool _hasStockInCart = false;
bool _hasOnDemandInCart = false;
bool _combineMixedShipment = true;

final Color primaryNavy = const Color(0xFF0D1B2A);
final Color brandOrange = const Color(0xFFFF9F0A);

// متغيرات استكمال أوردر التوريد بعد نجاح أوردر المخزون (السلة المختلطة)
bool _isPlacingOnDemandOrder = false;
List<_JsonMap> _pendingOnDemandItems = [];
double _pendingOnDemandDiscount = 0.0;
double _pendingExtraSplitFee = 0.0;
bool _pendingCombineShipment = true;
String _pendingOnDemandUserId = 'guest';
_JsonMap _pendingOnDemandShipping = {};
String _pendingOnDemandPaymentDesc = 'Cash';

@override
void initState() {
super.initState();
context.read<CheckoutCubit>().initCheckout(widget.cartTotal);
_fetchPaymentSettingsFromFirebase();
_fetchCashbackData();
_loadStoreConfigAndInspectCart();
}

Future<void> _loadStoreConfigAndInspectCart() async {
try {
final config = await OnDemandCoreRepo().getPublicConfig();
final rawItems = getIt<CartCubit>()
.cartItemsAsMap
.map((e) => Map<String, dynamic>.from(e))
.toList();
final split = await _splitCartItems(rawItems);
if (!mounted) return;
setState(() {
_storeConfig = config;
_combineMixedShipment = config.defaultCombineMixedCartShipment;
_hasStockInCart = split.stockItems.isNotEmpty;
_hasOnDemandInCart = split.onDemandItems.isNotEmpty;
});
} catch (_) {}
}

double _calcItemsSubtotal(List<_JsonMap> items) {
double total = 0.0;
for (final item in items) {
final price = double.tryParse(
(item['price'] ?? item['unitPrice'] ?? 0).toString(),
) ??
0.0;
final qty = int.tryParse(
(item['quantity'] ?? item['qty'] ?? 1).toString(),
) ??
1;
total += price * qty;
}
return total;
}

/// فصل عناصر السلة بدقة: مخزون خاص vs توريد عند الطلب
Future<_CartSplitResult> _splitCartItems(List<_JsonMap> rawItems) async {
final List<_JsonMap> stockItems = [];
final List<_JsonMap> onDemandItems = [];
final firestore = FirebaseFirestore.instance;

for (final raw in rawItems) {
final item = Map<String, dynamic>.from(raw);
final bool flaggedOnDemand = item['isOnDemand'] == true ||
item['source'] == 'on_demand' ||
item['productSource'] == 'on_demand';

if (flaggedOnDemand) {
onDemandItems.add(item);
continue;
}

final pid = (item['productId'] ?? item['id'] ?? '').toString().trim();
if (pid.isNotEmpty) {
final odDoc =
await firestore.collection('on_demand_products').doc(pid).get();
if (odDoc.exists) {
onDemandItems.add(item);
continue;
}
}

stockItems.add(item);
}

return _CartSplitResult(
stockItems: stockItems,
onDemandItems: onDemandItems,
);
}

/// تنفيذ أوردر التوريد عند الطلب (يدخل طابور الدفعة تلقائياً إلا إذا كان عاجلاً أو أمانة)
Future<OnDemandOrderModel> _submitOnDemandOrder({
required String userId,
required List<_JsonMap> onDemandItems,
required _JsonMap shippingAddress,
required String paymentMethod,
required double discountAmount,
String parentCartOrderId = '',
bool combineWithStockShipment = true,
double extraSplitShippingFee = 0.0,
String notes = '',
}) async {
final odRepo = OnDemandOrdersLedgerRepo();
final aiService = OnDemandAiPipelineService();

final createdOrder = await odRepo.placeOnDemandOrder(
userId: userId,
rawCartItems: onDemandItems,
shippingAddress: shippingAddress,
paymentMethod: paymentMethod,
discountAmount: discountAmount,
parentCartOrderId: parentCartOrderId,
combineWithStockShipment: combineWithStockShipment,
extraSplitShippingFee: extraSplitShippingFee,
notes: notes,
);

// إرسال فوري للبوت فقط إذا كان الطلب عاجلاً (awaitingSupplier) وليس في طابور الدفعة (pending)
if (createdOrder.status == OnDemandOrderStatus.awaitingSupplier &&
!createdOrder.isConsignmentInstant) {
try {
await aiService.dispatchOrderToSupplierBot(createdOrder.id);
} catch (_) {}
}

return createdOrder;
}

/// استكمال أوردر التوريد وربطه بأوردر المخزون بعد نجاح أوردر المخزون الخاص
Future<void> _finalizeAfterStockOrderSuccess(String stockOrderId) async {
final bool ar = context.isArabicRead;
final cubit = context.read<CheckoutCubit>();
OnDemandOrderModel? createdOd;
String? odError;

if (_pendingOnDemandItems.isNotEmpty) {
if (mounted) setState(() => _isPlacingOnDemandOrder = true);
try {
createdOd = await _submitOnDemandOrder(
userId: _pendingOnDemandUserId,
onDemandItems: List<_JsonMap>.from(_pendingOnDemandItems),
shippingAddress: Map<String, dynamic>.from(_pendingOnDemandShipping),
paymentMethod: _pendingOnDemandPaymentDesc,
discountAmount: _pendingOnDemandDiscount,
parentCartOrderId: stockOrderId,
combineWithStockShipment: _pendingCombineShipment,
extraSplitShippingFee: _pendingExtraSplitFee,
notes: _pendingCombineShipment
? 'طلب مختلط — تجميع في شحنة واحدة مع أوردر المخزون'
: 'طلب مختلط — شحنة مستقلة لمنتجات التوريد',
);

if (stockOrderId.isNotEmpty) {
await cubit.linkOnDemandCompanionOrder(
stockOrderId: stockOrderId,
onDemandOrderId: createdOd.id,
onDemandOrderCode: createdOd.displayCode,
combineWithOnDemandShipment: _pendingCombineShipment,
);
}
} catch (e) {
odError = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
} finally {
_pendingOnDemandItems = [];
_pendingOnDemandDiscount = 0.0;
_pendingExtraSplitFee = 0.0;
if (mounted) setState(() => _isPlacingOnDemandOrder = false);
}
}

getIt<CartCubit>().clearCart();
if (!mounted) return;

String successMsg = ar
? 'تم تسجيل طلبك وتجهيزه بنجاح 🚀\nسيتم التواصل معك قريباً.'
: 'Your order has been placed and is being prepared 🚀\nWe will contact you soon.';

if (createdOd != null) {
final slotText = createdOd.scheduledBatchSlot.isNotEmpty
? createdOd.scheduledBatchSlot
: _storeConfig.getNextBatchSlotLabel(isArabic: ar);
final batchNote = (ar
? _storeConfig.batchOrderPendingNoteAr
: _storeConfig.batchOrderPendingNoteEn)
.replaceAll('{next_batch_time}', slotText);

successMsg = ar
? 'تم تسجيل طلب المخزون وطلب التوريد (${createdOd.displayCode}) بنجاح 🚀\n\n$batchNote'
: 'Both stock order and On-Demand order (${createdOd.displayCode}) were placed 🚀\n\n$batchNote';
} else if (odError != null) {
successMsg = ar
? 'تم تسجيل طلب المخزون بنجاح ✅\nملاحظة بخصوص منتجات التوريد: $odError'
: 'Stock order placed ✅\nOn-Demand note: $odError';
}

_showCenterDialog(
ar ? 'تم الطلب بنجاح' : 'Order Placed Successfully',
successMsg,
isSuccess: true,
onDismiss: () {
if (mounted) {
context.pushReplacement(Routes.orders);
}
},
);
}

Future<void> _fetchCashbackData() async {
try {
final firestore = FirebaseFirestore.instance;
bool isCashbackEnabled = _isCashbackEnabled;
double cashbackPercentage = _cashbackPercentage;
double maxCashbackPerOrder = _maxCashbackPerOrder;
double minOrderForCashback = _minOrderForCashback;
int minCompletedOrdersRequired = _minCompletedOrdersRequired;
double userCashbackBalance = _userCashbackBalance;
int userCompletedOrdersCount = _userCompletedOrdersCount;

final settingsDoc = await firestore
.collection('settings')
.doc('loyalty_settings')
.get();
if (settingsDoc.exists && settingsDoc.data() != null) {
final s = settingsDoc.data()!;
isCashbackEnabled = s['isCashbackEnabled'] ?? true;
cashbackPercentage =
double.tryParse((s['cashbackPercentage'] ?? 3.0).toString()) ?? 3.0;
maxCashbackPerOrder =
double.tryParse((s['maxCashbackPerOrder'] ?? 150.0).toString()) ??
150.0;
minOrderForCashback =
double.tryParse((s['minOrderForCashback'] ?? 500.0).toString()) ??
500.0;
minCompletedOrdersRequired =
int.tryParse((s['minCompletedOrdersRequired'] ?? 0).toString()) ??
0;
}

final uid = FirebaseAuth.instance.currentUser?.uid;
if (uid != null && uid.isNotEmpty) {
final userDoc = await firestore.collection('users').doc(uid).get();
if (userDoc.exists && userDoc.data() != null) {
userCashbackBalance = double.tryParse(
(userDoc.data()!['cashbackBalance'] ?? 0).toString(),
) ??
0.0;
}

final ordersSnap = await firestore
.collection('orders')
.where('userId', isEqualTo: uid)
.get();

int completedCount = 0;
for (final doc in ordersSnap.docs) {
final st = (doc.data()['status'] ?? '').toString().toLowerCase();
if (st == 'delivered' || st == 'completed' || st == 'تم التسليم') {
completedCount++;
}
}
userCompletedOrdersCount = completedCount;
}

if (!mounted) return;
setState(() {
_isCashbackEnabled = isCashbackEnabled;
_cashbackPercentage = cashbackPercentage;
_maxCashbackPerOrder = maxCashbackPerOrder;
_minOrderForCashback = minOrderForCashback;
_minCompletedOrdersRequired = minCompletedOrdersRequired;
_userCashbackBalance = userCashbackBalance;
_userCompletedOrdersCount = userCompletedOrdersCount;
});
} catch (_) {}
}

Future<void> _fetchPaymentSettingsFromFirebase() async {
try {
final doc = await FirebaseFirestore.instance
.collection('settings')
.doc('payment_methods')
.get();

if (!mounted) return;

if (doc.exists && doc.data() != null) {
final data = doc.data()!;
setState(() {
activeWalletType = data['selectedWallet'] ?? 'orange';
if (activeWalletType == 'orange') {
activeWalletPhone = data['orangePhone'] ?? '01281776444';
activeWalletQrUrl = data['orangeQrUrl'];
} else if (activeWalletType == 'vodafone') {
activeWalletPhone = data['vodafonePhone'] ?? '01012345678';
activeWalletQrUrl = data['vodafoneQrUrl'];
} else {
activeWalletPhone = data['etisalatPhone'] ?? '01111111111';
activeWalletQrUrl = data['etisalatQrUrl'];
}

activeInstaBank = data['selectedInstaPayBank'] ?? 'nbk';
if (activeInstaBank == 'nbk') {
activeInstaVpa = data['nbkVpa'] ?? 'store@nbk';
activeInstaQrUrl = data['nbkQrUrl'];
} else {
activeInstaVpa = data['ahlyVpa'] ?? 'store@ahly';
activeInstaQrUrl = data['ahlyQrUrl'];
}
});
}
} catch (e) {
debugPrint("Error fetching dynamic payment settings: $e");
} finally {
if (mounted) {
setState(() => isLoadingPaymentSettings = false);
}
}
}

@override
void dispose() {
_couponController.dispose();
_fullNameController.dispose();
_phoneController.dispose();
_addressController.dispose();
_walletPhoneController.dispose();
_instapayRefController.dispose();
super.dispose();
}

Future<void> _launchWalletPayment(double amount) async {
final bool isArabic = context.isArabicRead;
final String ussdCode =
Uri.encodeComponent('*115*$activeWalletPhone*${amount.toInt()}#');
final Uri uri = Uri.parse('tel:$ussdCode');
final bool canLaunch = await canLaunchUrl(uri);
if (!mounted) return;

if (canLaunch) {
await launchUrl(uri);
} else {
_showCenterDialog(
isArabic ? 'تنبيه' : 'Notice',
isArabic
? 'تعذر فتح تطبيق الاتصال تلقائياً، يرجى المسح بالـ QR أو التحويل اليدوي.'
: 'Unable to open the dialer automatically. Please scan the QR code or transfer manually.',
);
}
}

Future<void> _launchInstaPay() async {
final bool isArabic = context.isArabicRead;
final Uri uri = Uri.parse('https://instapay.eg');
final bool canLaunch = await canLaunchUrl(uri);
if (!mounted) return;

if (canLaunch) {
await launchUrl(uri, mode: LaunchMode.externalApplication);
} else {
_showCenterDialog(
isArabic ? 'تنبيه' : 'Notice',
isArabic
? 'يرجى التحويل المباشر على حساب InstaPay للمتجر.'
: 'Please transfer directly to the store InstaPay account.',
);
}
}

Future<void> _openAddressPicker() async {
final AddressModel? selectedAddress = await Navigator.push<AddressModel>(
context,
MaterialPageRoute(
builder: (context) => const AddressesScreen(isPickerMode: true),
),
);

if (!mounted) return;

if (selectedAddress != null) {
setState(() {
_fullNameController.text = selectedAddress.fullName;
_phoneController.text = selectedAddress.phone;
_addressController.text =
'${selectedAddress.city} - ${selectedAddress.streetAddress}';
});

final bool isArabic = context.isArabicRead;
_showCenterDialog(
isArabic ? 'تنبيه' : 'Notice',
isArabic ? 'تم اختيار العنوان بنجاح ✅' : 'Address selected successfully ✅',
isSuccess: false,
);
}
}

void _showCenterDialog(
String title,
String message, {
bool isSuccess = false,
VoidCallback? onDismiss,
}) {
if (!mounted) return;
final bool isArabic = context.isArabicRead;
showDialog(
context: context,
barrierDismissible: !isSuccess,
builder: (dialogContext) => Directionality(
textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
child: Dialog(
shape:
RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
child: Padding(
padding: const EdgeInsets.all(24.0),
child: Column(
mainAxisSize: MainAxisSize.min,
children: [
Container(
padding: const EdgeInsets.all(16),
decoration: BoxDecoration(
color: isSuccess
? brandOrange.withValues(alpha: 0.1)
: primaryNavy.withValues(alpha: 0.1),
shape: BoxShape.circle,
),
child: Icon(
isSuccess
? Icons.check_circle_rounded
: Icons.info_outline_rounded,
color: isSuccess ? brandOrange : primaryNavy,
size: 48,
),
),
const SizedBox(height: 16),
Text(
title,
style: TextStyle(
fontWeight: FontWeight.bold,
fontFamily: 'Cairo',
fontSize: 20,
color: primaryNavy,
),
),
const SizedBox(height: 8),
Text(
message,
textAlign: TextAlign.center,
style: const TextStyle(
fontFamily: 'Cairo',
fontSize: 14,
color: Colors.black87,
height: 1.5,
),
),
const SizedBox(height: 24),
SizedBox(
width: double.infinity,
child: ElevatedButton(
onPressed: () {
Navigator.pop(dialogContext);
if (onDismiss != null) onDismiss();
},
style: ElevatedButton.styleFrom(
backgroundColor: primaryNavy,
elevation: 0,
shape: RoundedRectangleBorder(
borderRadius: BorderRadius.circular(12),
),
padding: const EdgeInsets.symmetric(vertical: 12),
),
child: Text(
isArabic ? 'حسناً' : 'OK',
style: const TextStyle(
color: Colors.white,
fontWeight: FontWeight.bold,
fontFamily: 'Cairo',
fontSize: 16,
),
),
),
),
],
),
),
),
),
);
}
// ================== بداية الجزء الثاني (2 من 2) ==================

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          title: Text(
            context.tr('إتمام الطلب', 'Checkout'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontFamily: 'Cairo',
              color: Colors.white,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
          automaticallyImplyLeading: false,
          leading: isArabic
              ? null
              : IconButton(
            icon: const Icon(
              Icons.chevron_left_rounded,
              color: Colors.white,
              size: 28,
            ),
            onPressed: () => Navigator.pop(context),
          ),
          actions: isArabic
              ? [
            IconButton(
              icon: const Icon(
                Icons.chevron_right_rounded,
                color: Colors.white,
                size: 28,
              ),
              onPressed: () => Navigator.pop(context),
            ),
          ]
              : null,
        ),
        body: BlocConsumer<CheckoutCubit, CheckoutState>(
          listener: (context, state) {
            final bool ar = context.isArabicRead;
            if (state is CheckoutCouponApplied) {
              _showCenterDialog(
                ar ? 'نجاح' : 'Success',
                ar
                    ? 'تم تفعيل الكوبون بنجاح! 🎉'
                    : 'Coupon applied successfully! 🎉',
              );
            } else if (state is CheckoutCouponError) {
              _showCenterDialog(ar ? 'تنبيه' : 'Notice', state.error);
            }

            if (state is CheckoutOrderSuccess) {
              _finalizeAfterStockOrderSuccess(state.orderId);
            } else if (state is CheckoutOrderError) {
              _pendingOnDemandItems = [];
              _pendingOnDemandDiscount = 0.0;
              _pendingExtraSplitFee = 0.0;
              _showCenterDialog(ar ? 'خطأ' : 'Error', state.error);
            }

            if (state is CheckoutWalletError || state is CheckoutPaymobError) {
              final errorMsg = state is CheckoutPaymobError
                  ? state.error
                  : (state as CheckoutWalletError).error;
              _showCenterDialog(ar ? 'خطأ في الدفع' : 'Payment Error', errorMsg);
            }
          },
          builder: (context, state) {
            final cubit = context.read<CheckoutCubit>();

            double baseTotalAfterCoupon = cubit.subTotal;
            double couponDiscount = 0.0;

            if (state is CheckoutCouponApplied) {
              baseTotalAfterCoupon = state.finalTotal;
              couponDiscount = state.discountAmount;
            }

            // حساب الرصيد المستخدم من كاش باك الأمانة
            double usedCashbackAmount = 0.0;
            if (_useAvailableCashback && _userCashbackBalance > 0) {
              usedCashbackAmount = _userCashbackBalance > baseTotalAfterCoupon
                  ? baseTotalAfterCoupon
                  : _userCashbackBalance;
            }

            final bool isMixedCart = _hasStockInCart && _hasOnDemandInCart;
            final double activeExtraSplitFee =
            (isMixedCart &&
                _storeConfig.allowSplitShipmentChoice &&
                !_combineMixedShipment)
                ? _storeConfig.extraSplitShipmentFeeEgp
                : 0.0;

            double finalPayableTotal = ((baseTotalAfterCoupon -
                usedCashbackAmount +
                activeExtraSplitFee))
                .clamp(0.0, double.infinity);

            // حساب الكاش باك المتوقع ربحه من هذا الطلب
            double earnedCashbackAmount = 0.0;
            bool isEligibleByOrdersCount =
                _userCompletedOrdersCount >= _minCompletedOrdersRequired;
            bool isEligibleByAmount =
                finalPayableTotal >= _minOrderForCashback;

            if (_isCashbackEnabled &&
                isEligibleByOrdersCount &&
                isEligibleByAmount) {
              double rawCashback =
                  (finalPayableTotal * _cashbackPercentage) / 100.0;
              earnedCashbackAmount = rawCashback > _maxCashbackPerOrder
                  ? _maxCashbackPerOrder
                  : rawCashback;
              earnedCashbackAmount =
                  double.parse(earnedCashbackAmount.toStringAsFixed(1));
            }

            final nextBatchLabel = _storeConfig.getNextBatchSlotLabel(
              isArabic: isArabic,
            );
            final trustNote = isArabic
                ? _storeConfig.productTrustNoteAr
                : _storeConfig.productTrustNoteEn;

            return Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _buildSectionTitle(
                    context.tr('ملخص الطلب 🧾', 'Order Summary 🧾'),
                  ),
                  Card(
                    color: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: brandOrange, width: 2.0),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                context.tr('المجموع الفرعي:', 'Subtotal:'),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  color: Colors.black54,
                                ),
                              ),
                              Text(
                                '${context.fmtNum(cubit.subTotal.toStringAsFixed(0))} ${context.currency}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'Cairo',
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                          if (couponDiscount > 0) ...[
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  context.tr('خصم الكوبون:', 'Coupon Discount:'),
                                  style: const TextStyle(
                                    color: Colors.green,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                                Text(
                                  '- ${context.fmtNum(couponDiscount.toStringAsFixed(0))} ${context.currency}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.green,
                                    fontFamily: 'Cairo',
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (usedCashbackAmount > 0) ...[
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  context.tr(
                                    'خصم رصيد كاش باك الأمانة:',
                                    'Honest CashBack Discount:',
                                  ),
                                  style: const TextStyle(
                                    color: Colors.teal,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                                Text(
                                  '- ${context.fmtNum(usedCashbackAmount.toStringAsFixed(1))} ${context.currency}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.teal,
                                    fontFamily: 'Cairo',
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (activeExtraSplitFee > 0) ...[
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  context.tr(
                                    'شحن إضافي (فصل الشحنة):',
                                    'Extra Split Shipment Fee:',
                                  ),
                                  style: const TextStyle(
                                    color: Color(0xFF0056D2),
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                                Text(
                                  '+ ${context.fmtNum(activeExtraSplitFee.toStringAsFixed(0))} ${context.currency}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0056D2),
                                    fontFamily: 'Cairo',
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Divider(height: 1, color: Color(0xFFEEEEEE)),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                context.tr('الإجمالي النهائي:', 'Final Total:'),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'Cairo',
                                  color: Color(0xFF0D1B2A),
                                ),
                              ),
                              Text(
                                '${context.fmtNum(finalPayableTotal.toStringAsFixed(0))} ${context.currency}',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: brandOrange,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // بطاقة السلة المختلطة ومواعيد التأكيد اليومية (ديناميكية من الإعدادات)
                  if (_hasOnDemandInCart) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: primaryNavy.withValues(alpha: 0.25),
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.schedule_send_rounded,
                                color: brandOrange,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  isArabic
                                      ? 'أقرب جولة تأكيد يومية لطلبات التوريد: $nextBatchLabel'
                                      : 'Next daily availability check: $nextBatchLabel',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12.5,
                                    color: primaryNavy,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            trustNote,
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                              color: Colors.black54,
                              height: 1.4,
                            ),
                          ),
                          if (isMixedCart &&
                              _storeConfig.allowSplitShipmentChoice) ...[
                            const Divider(height: 18),
                            Text(
                              isArabic
                                  ? 'طريقة شحن السلة المختلطة (متوفر + توريد):'
                                  : 'Mixed Cart Shipment Option:',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 12.5,
                                color: primaryNavy,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    onTap: () => setState(
                                          () => _combineMixedShipment = true,
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: _combineMixedShipment
                                            ? brandOrange.withValues(alpha: 0.14)
                                            : Colors.grey.shade50,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: _combineMixedShipment
                                              ? brandOrange
                                              : Colors.grey.shade300,
                                          width: 1.4,
                                        ),
                                      ),
                                      child: Text(
                                        isArabic
                                            ? 'تجميع في شحنة واحدة (مجاني)'
                                            : 'Combine in 1 shipment (Free)',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                          color: primaryNavy,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: InkWell(
                                    onTap: () => setState(
                                          () => _combineMixedShipment = false,
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: !_combineMixedShipment
                                            ? brandOrange.withValues(alpha: 0.14)
                                            : Colors.grey.shade50,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: !_combineMixedShipment
                                              ? brandOrange
                                              : Colors.grey.shade300,
                                          width: 1.4,
                                        ),
                                      ),
                                      child: Text(
                                        isArabic
                                            ? 'فصل الشحنتين (+${context.fmtNum(_storeConfig.extraSplitShipmentFeeEgp.toStringAsFixed(0))} ج)'
                                            : 'Split (+${_storeConfig.extraSplitShipmentFeeEgp.toStringAsFixed(0)} EGP)',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                          color: primaryNavy,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],

                  // بطاقة كاش باك الأمانة (Honest CashBack)
                  if (_isCashbackEnabled &&
                      (earnedCashbackAmount > 0 ||
                          _userCashbackBalance > 0 ||
                          (isEligibleByOrdersCount && !isEligibleByAmount))) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Colors.green.shade50, Colors.teal.shade50],
                          begin: isArabic
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          end: isArabic
                              ? Alignment.centerLeft
                              : Alignment.centerRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border:
                        Border.all(color: Colors.green.shade400, width: 1.5),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.green.shade600,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.verified_rounded,
                                  color: Colors.white,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      context.tr(
                                        'كاش باك الأمانة 💎',
                                        'Honest CashBack 💎',
                                      ),
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: Color(0xFF0D1B2A),
                                      ),
                                    ),
                                    if (earnedCashbackAmount > 0)
                                      Text(
                                        isArabic
                                            ? 'ستربح ${context.fmtNum(earnedCashbackAmount)} ج.م كاش باك يُضاف لمحفظتك فور استلام الطلب!'
                                            : 'You will earn $earnedCashbackAmount EGP cashback added to your wallet once delivered!',
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                          color: Colors.green.shade800,
                                        ),
                                      )
                                    else if (isEligibleByOrdersCount &&
                                        !isEligibleByAmount)
                                      Text(
                                        isArabic
                                            ? 'أضف منتجات بقيمة ${context.fmtNum((_minOrderForCashback - finalPayableTotal).toStringAsFixed(0))} ج.م لتربح كاش باك ${context.fmtNum(_cashbackPercentage)}% على طلبك!'
                                            : 'Add ${(_minOrderForCashback - finalPayableTotal).toStringAsFixed(0)} EGP more to earn $_cashbackPercentage% cashback on your order!',
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 12,
                                          color: Colors.teal.shade800,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (_userCashbackBalance > 0) ...[
                            const Divider(height: 18),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    isArabic
                                        ? 'استخدام رصيد محفظتك المتاح (${context.fmtNum(_userCashbackBalance.toStringAsFixed(1))} ج.م)'
                                        : 'Use available wallet balance (${_userCashbackBalance.toStringAsFixed(1)} EGP)',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12.5,
                                      color: Color(0xFF0D1B2A),
                                    ),
                                  ),
                                ),
                                Switch(
                                  value: _useAvailableCashback,
                                  activeThumbColor: Colors.green.shade700,
                                  onChanged: (val) => setState(
                                        () => _useAvailableCashback = val,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),

                  _buildSectionTitle(
                    context.tr('كوبون الخصم 🎁', 'Promo Code 🎁'),
                  ),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: brandOrange, width: 2.0),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _couponController,
                            decoration: InputDecoration(
                              hintText: context.tr(
                                'أدخل كود الخصم...',
                                'Enter promo code...',
                              ),
                              hintStyle: const TextStyle(
                                color: Colors.grey,
                                fontSize: 13,
                                fontFamily: 'Cairo',
                              ),
                              filled: true,
                              fillColor: Colors.grey.shade50,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: brandOrange.withValues(alpha: 0.5),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: brandOrange,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: brandOrange,
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 20,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                          onPressed: state is CheckoutCouponLoading
                              ? null
                              : () {
                            HapticFeedback.selectionClick();
                            if (_couponController.text.isNotEmpty) {
                              cubit.applyCoupon(_couponController.text);
                            }
                          },
                          child: Text(
                            context.tr('تفعيل', 'Apply'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Cairo',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildSectionTitle(
                        context.tr('بيانات التوصيل 🚚', 'Delivery Details 🚚'),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          _openAddressPicker();
                        },
                        icon: Icon(
                          Icons.bookmark_border,
                          size: 18,
                          color: brandOrange,
                        ),
                        label: Text(
                          context.tr('اختيار من عناويني', 'Saved Addresses'),
                          style: TextStyle(
                            color: brandOrange,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ),
                    ],
                  ),
                  Card(
                    color: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: Colors.grey.shade200),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _fullNameController,
                            decoration: InputDecoration(
                              labelText: context.tr(
                                'اسم المستلم الكامل',
                                'Recipient Full Name',
                              ),
                              labelStyle: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 13,
                              ),
                              prefixIcon: Icon(
                                Icons.person_outline,
                                color: brandOrange,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: brandOrange,
                                  width: 1.5,
                                ),
                              ),
                            ),
                            validator: (value) => (value == null || value.isEmpty)
                                ? context.trRead(
                              'برجاء إدخال اسم المستلم',
                              'Please enter recipient name',
                            )
                                : null,
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _phoneController,
                            keyboardType: TextInputType.phone,
                            decoration: InputDecoration(
                              labelText: context.tr(
                                'رقم الهاتف للتواصل',
                                'Contact Phone Number',
                              ),
                              labelStyle: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 13,
                              ),
                              prefixIcon: Icon(
                                Icons.phone_outlined,
                                color: brandOrange,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: brandOrange,
                                  width: 1.5,
                                ),
                              ),
                            ),
                            validator: (value) => (value == null || value.isEmpty)
                                ? context.trRead(
                              'برجاء إدخال رقم الهاتف',
                              'Please enter phone number',
                            )
                                : null,
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _addressController,
                            maxLines: 2,
                            decoration: InputDecoration(
                              labelText: context.tr(
                                'عنوان التوصيل بالتفصيل (المدينة، الشارع، رقم العمارة)',
                                'Detailed Delivery Address (City, Street, Building)',
                              ),
                              labelStyle: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                              ),
                              prefixIcon: Icon(
                                Icons.location_on_outlined,
                                color: brandOrange,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: brandOrange,
                                  width: 1.5,
                                ),
                              ),
                            ),
                            validator: (value) => (value == null || value.isEmpty)
                                ? context.trRead(
                              'برجاء إدخال العنوان',
                              'Please enter delivery address',
                            )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  _buildSectionTitle(
                    context.tr('طريقة الدفع 💳', 'Payment Method 💳'),
                  ),
                  Card(
                    color: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: Colors.grey.shade200),
                    ),
                    child: RadioGroup<String>(
                      groupValue: _selectedPaymentMethod,
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() => _selectedPaymentMethod = value);
                        if (value == 'wallet_cash') {
                          _launchWalletPayment(finalPayableTotal);
                        } else if (value == 'instapay') {
                          _launchInstaPay();
                        }
                      },
                      child: Column(
                        children: [
                          RadioListTile<String>(
                            title: Text(
                              context.tr(
                                'الدفع عند الاستلام (كاش)',
                                'Cash on Delivery',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontFamily: 'Cairo',
                                fontSize: 14,
                              ),
                            ),
                            value: 'cash',
                            activeColor: brandOrange,
                          ),
                          const Divider(height: 1, color: Color(0xFFEEEEEE)),
                          RadioListTile<String>(
                            title: Text(
                              context.tr('المحفظة الإلكترونية', 'E-Wallet'),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontFamily: 'Cairo',
                                fontSize: 14,
                              ),
                            ),
                            value: 'wallet_cash',
                            activeColor: brandOrange,
                          ),
                          const Divider(height: 1, color: Color(0xFFEEEEEE)),
                          RadioListTile<String>(
                            title: const Text(
                              'InstaPay',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontFamily: 'Cairo',
                                fontSize: 14,
                              ),
                            ),
                            value: 'instapay',
                            activeColor: brandOrange,
                          ),
                          if (_selectedPaymentMethod == 'wallet_cash') ...[
                            Container(
                              padding: const EdgeInsets.all(16),
                              margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                              decoration: BoxDecoration(
                                color: brandOrange.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: brandOrange.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          context.tr(
                                            'امسح الـ QR أو حول على الرقم:',
                                            'Scan QR or transfer to:',
                                          ),
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12,
                                            color: Color(0xFF0D1B2A),
                                          ),
                                        ),
                                      ),
                                      TextButton.icon(
                                        onPressed: () => _launchWalletPayment(
                                          finalPayableTotal,
                                        ),
                                        icon: const Icon(
                                          Icons.phone_android,
                                          size: 14,
                                        ),
                                        label: Text(
                                          context.tr('دفع سريع', 'Quick Pay'),
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  if (activeWalletQrUrl != null &&
                                      activeWalletQrUrl!.isNotEmpty)
                                    Container(
                                      width: 140,
                                      height: 140,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: Colors.grey.shade300,
                                        ),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Image.network(
                                          activeWalletQrUrl!,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 8),
                                  SelectableText(
                                    activeWalletPhone,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: brandOrange,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    controller: _walletPhoneController,
                                    keyboardType: TextInputType.phone,
                                    decoration: InputDecoration(
                                      labelText: context.tr(
                                        'رقم محفظتك المحول منها',
                                        'Your sender wallet number',
                                      ),
                                      labelStyle: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 12,
                                      ),
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    validator: (value) {
                                      if (_selectedPaymentMethod ==
                                          'wallet_cash' &&
                                          (value == null || value.isEmpty)) {
                                        return context.trRead(
                                          'برجاء إدخال رقم محفظتك للتحقق',
                                          'Please enter your wallet number for verification',
                                        );
                                      }
                                      return null;
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (_selectedPaymentMethod == 'instapay') ...[
                            Container(
                              padding: const EdgeInsets.all(16),
                              margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                              decoration: BoxDecoration(
                                color: primaryNavy.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: primaryNavy.withValues(alpha: 0.2),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          context.tr(
                                            'امسح الـ QR للتحويل الفوري:',
                                            'Scan QR for instant transfer:',
                                          ),
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12,
                                            color: Color(0xFF0D1B2A),
                                          ),
                                        ),
                                      ),
                                      TextButton.icon(
                                        onPressed: _launchInstaPay,
                                        icon: const Icon(Icons.bolt, size: 14),
                                        label: Text(
                                          context.tr(
                                            'فتح InstaPay',
                                            'Open InstaPay',
                                          ),
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  if (activeInstaQrUrl != null &&
                                      activeInstaQrUrl!.isNotEmpty)
                                    Container(
                                      width: 140,
                                      height: 140,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: Colors.grey.shade300,
                                        ),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Image.network(
                                          activeInstaQrUrl!,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 8),
                                  SelectableText(
                                    activeInstaVpa,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: primaryNavy,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    controller: _instapayRefController,
                                    decoration: InputDecoration(
                                      labelText: context.tr(
                                        'رقم مرجع التحويل (Transaction ID / Ref)',
                                        'Transfer Reference (Transaction ID / Ref)',
                                      ),
                                      labelStyle: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 12,
                                      ),
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    validator: (value) {
                                      if (_selectedPaymentMethod == 'instapay' &&
                                          (value == null || value.isEmpty)) {
                                        return context.trRead(
                                          'برجاء إدخال رقم مرجع التحويل',
                                          'Please enter the transfer reference number',
                                        );
                                      }
                                      return null;
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),

                  Builder(
                    builder: (context) {
                      bool isLoading = _isPlacingOnDemandOrder ||
                          state is CheckoutOrderLoading ||
                          state is CheckoutPaymobLoading ||
                          state is CheckoutWalletLoading;

                      return ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandOrange,
                          minimumSize: const Size(double.infinity, 54),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        onPressed: isLoading
                            ? null
                            : () async {
                          HapticFeedback.heavyImpact();
                          if (!_formKey.currentState!.validate()) return;

                          String paymentDesc = 'Cash';
                          if (_selectedPaymentMethod == 'wallet_cash') {
                            paymentDesc =
                            'المحفظة الإلكترونية (${_walletPhoneController.text.trim()})';
                          } else if (_selectedPaymentMethod ==
                              'instapay') {
                            paymentDesc =
                            'InstaPay (Ref: ${_instapayRefController.text.trim()})';
                          }

                          final userId =
                              FirebaseAuth.instance.currentUser?.uid ??
                                  'guest';
                          final _JsonMap shippingAddress = {
                            'fullName': _fullNameController.text.trim(),
                            'address': _addressController.text.trim(),
                            'phone': _phoneController.text.trim(),
                          };
                          final List<_JsonMap> rawItems = getIt<CartCubit>()
                              .cartItemsAsMap
                              .map((e) => Map<String, dynamic>.from(e))
                              .toList();

                          setState(() => _isPlacingOnDemandOrder = true);

                          try {
                            final split = await _splitCartItems(rawItems);
                            if (!mounted) return;

                            final stockItems = split.stockItems;
                            final onDemandItems = split.onDemandItems;
                            final String idemKey =
                                'chk_${userId}_${DateTime.now().millisecondsSinceEpoch}';

                            // 1) سلة مخزون خاص فقط
                            if (onDemandItems.isEmpty) {
                              setState(
                                    () => _isPlacingOnDemandOrder = false,
                              );
                              cubit.placeOrder(
                                userId: userId,
                                cartItems: stockItems,
                                totalSellingAmount: finalPayableTotal,
                                shippingAddress: shippingAddress,
                                paymentMethod: paymentDesc,
                                earnedCashback: earnedCashbackAmount,
                                usedCashback: usedCashbackAmount,
                                itemsSubtotal: cubit.subTotal,
                                idempotencyKey: idemKey,
                              );
                              return;
                            }

                            // 2) سلة توريد عند الطلب فقط (100% On-Demand)
                            if (stockItems.isEmpty) {
                              final totalDeductions =
                              (couponDiscount + usedCashbackAmount)
                                  .clamp(0.0, double.infinity);

                              final createdOd = await _submitOnDemandOrder(
                                userId: userId,
                                onDemandItems: onDemandItems,
                                shippingAddress: shippingAddress,
                                paymentMethod: paymentDesc,
                                discountAmount: totalDeductions,
                                notes: 'طلب توريد مباشر من المتجر',
                              );

                              // خصم رصيد الكاش باك المستخدم إن وجد
                              if (usedCashbackAmount > 0 &&
                                  userId != 'guest') {
                                try {
                                  await FirebaseFirestore.instance
                                      .collection('users')
                                      .doc(userId)
                                      .set({
                                    'cashbackBalance':
                                    FieldValue.increment(
                                      -usedCashbackAmount,
                                    ),
                                  }, SetOptions(merge: true));
                                } catch (_) {}
                              }

                              getIt<CartCubit>().clearCart();
                              if (!mounted) return;
                              setState(
                                    () => _isPlacingOnDemandOrder = false,
                              );

                              final ar = context.isArabicRead;
                              final slotText =
                              createdOd.scheduledBatchSlot.isNotEmpty
                                  ? createdOd.scheduledBatchSlot
                                  : _storeConfig.getNextBatchSlotLabel(
                                isArabic: ar,
                              );
                              final batchNote = (ar
                                  ? _storeConfig
                                  .batchOrderPendingNoteAr
                                  : _storeConfig
                                  .batchOrderPendingNoteEn)
                                  .replaceAll('{next_batch_time}', slotText);

                              _showCenterDialog(
                                ar
                                    ? 'تم الطلب بنجاح'
                                    : 'Order Placed Successfully',
                                ar
                                    ? 'تم تسجيل طلب التوريد (${createdOd.displayCode}) بنجاح 🚀\n\n$batchNote'
                                    : 'Your On-Demand order (${createdOd.displayCode}) has been placed 🚀\n\n$batchNote',
                                isSuccess: true,
                                onDismiss: () {
                                  if (mounted) {
                                    context.pushReplacement(Routes.orders);
                                  }
                                },
                              );
                              return;
                            }

                            // 3) سلة مختلطة (مخزون خاص + توريد عند الطلب)
                            final stockRaw = _calcItemsSubtotal(stockItems);
                            final onDemandRaw =
                            _calcItemsSubtotal(onDemandItems);
                            final totalRaw = stockRaw + onDemandRaw;
                            final totalDeductions = (couponDiscount +
                                usedCashbackAmount)
                                .clamp(0.0, double.infinity);

                            final onDemandRatio = totalRaw > 0
                                ? (onDemandRaw / totalRaw)
                                : 0.0;
                            final onDemandDiscount = double.parse(
                              (totalDeductions * onDemandRatio)
                                  .toStringAsFixed(2),
                            );
                            final stockDiscount = (totalDeductions -
                                onDemandDiscount)
                                .clamp(0.0, stockRaw);
                            final stockPayable =
                            (stockRaw - stockDiscount)
                                .clamp(0.0, double.infinity);

                            _pendingOnDemandItems = onDemandItems;
                            _pendingOnDemandDiscount = onDemandDiscount;
                            _pendingExtraSplitFee = activeExtraSplitFee;
                            _pendingCombineShipment =
                                _combineMixedShipment;
                            _pendingOnDemandUserId = userId;
                            _pendingOnDemandShipping = shippingAddress;
                            _pendingOnDemandPaymentDesc = paymentDesc;

                            setState(
                                  () => _isPlacingOnDemandOrder = false,
                            );

                            cubit.placeOrder(
                              userId: userId,
                              cartItems: stockItems,
                              totalSellingAmount: stockPayable,
                              shippingAddress: shippingAddress,
                              paymentMethod: paymentDesc,
                              earnedCashback: earnedCashbackAmount,
                              usedCashback: usedCashbackAmount,
                              itemsSubtotal: stockRaw,
                              hasOnDemandCompanion: true,
                              combineWithOnDemandShipment:
                              _combineMixedShipment,
                              extraSplitShippingFee: activeExtraSplitFee,
                              idempotencyKey: idemKey,
                            );
                          } catch (e) {
                            if (!mounted) return;
                            setState(
                                  () => _isPlacingOnDemandOrder = false,
                            );
                            final ar = context.isArabicRead;
                            _showCenterDialog(
                              ar ? 'خطأ' : 'Error',
                              e.toString().replaceFirst(
                                RegExp(r'^Exception:\s*'),
                                '',
                              ),
                            );
                          }
                        },
                        child: isLoading
                            ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        )
                            : Text(
                          context.tr(
                            'تأكيد الطلب الآن',
                            'Confirm Order Now',
                          ),
                          style: const TextStyle(
                            fontSize: 16,
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 8.0, start: 4.0),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: primaryNavy,
          fontFamily: 'Cairo',
        ),
      ),
    );
  }
}
