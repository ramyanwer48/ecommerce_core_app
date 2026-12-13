import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/routing/routes.dart';
import '../../../core/di/dependency_injection.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../cart/logic/cart_cubit.dart';
import '../data/repos/checkout_repo.dart';
import '../logic/checkout_cubit.dart';
import '../data/models/address_model.dart';
import 'addresses_screen.dart';
import '../../on_demand/data/models/on_demand_config_model.dart';
import '../../on_demand/data/models/on_demand_order_model.dart';
import '../../on_demand/data/repos/on_demand_core_repo.dart';
import '../../on_demand/data/repos/on_demand_orders_ledger_repo.dart';
import '../../on_demand/services/on_demand_ai_pipeline_service.dart';

class _CartSplitResult {
  final List<JsonMap> stockItems;
  final List<JsonMap> onDemandItems;

  const _CartSplitResult({
    required this.stockItems,
    required this.onDemandItems,
  });
}

class _GovernorateShippingRate {
  final String key;
  final String nameAr;
  final String nameEn;
  final double feeEgp;

  const _GovernorateShippingRate({
    required this.key,
    required this.nameAr,
    required this.nameEn,
    required this.feeEgp,
  });
}

class CheckoutScreen extends StatefulWidget {
  final double cartTotal;

  const CheckoutScreen({super.key, required this.cartTotal});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _couponController = TextEditingController();
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _walletPhoneController = TextEditingController();
  final TextEditingController _instapayRefController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();

  String _selectedPaymentMethod = 'cash';

  // أسعار الشحن حسب المحافظة / SideUp (قابلة للتحديث من settings/shipping_rates)
  List<_GovernorateShippingRate> _governorateRates = const [
    _GovernorateShippingRate(
      key: 'cairo',
      nameAr: 'القاهرة',
      nameEn: 'Cairo',
      feeEgp: 60.0,
    ),
    _GovernorateShippingRate(
      key: 'giza',
      nameAr: 'الجيزة',
      nameEn: 'Giza',
      feeEgp: 60.0,
    ),
    _GovernorateShippingRate(
      key: 'qalyubia',
      nameAr: 'القليوبية',
      nameEn: 'Qalyubia',
      feeEgp: 70.0,
    ),
    _GovernorateShippingRate(
      key: 'alexandria',
      nameAr: 'الإسكندرية',
      nameEn: 'Alexandria',
      feeEgp: 75.0,
    ),
    _GovernorateShippingRate(
      key: 'sharqia',
      nameAr: 'الشرقية',
      nameEn: 'Sharqia',
      feeEgp: 75.0,
    ),
    _GovernorateShippingRate(
      key: 'delta',
      nameAr: 'الدلتا (الدقهلية / الغربية / المنوفية / البحيرة / دمياط)',
      nameEn: 'Delta Governorates',
      feeEgp: 80.0,
    ),
    _GovernorateShippingRate(
      key: 'canal',
      nameAr: 'مدن القناة (الإسماعيلية / السويس / بورسعيد)',
      nameEn: 'Canal Cities',
      feeEgp: 85.0,
    ),
    _GovernorateShippingRate(
      key: 'north_upper',
      nameAr: 'شمال الصعيد (الفيوم / بني سويف / المنيا)',
      nameEn: 'North Upper Egypt',
      feeEgp: 95.0,
    ),
    _GovernorateShippingRate(
      key: 'upper_egypt',
      nameAr: 'الصعيد (أسيوط / سوهاج / قنا / الأقصر / أسوان)',
      nameEn: 'Upper Egypt',
      feeEgp: 110.0,
    ),
    _GovernorateShippingRate(
      key: 'border',
      nameAr: 'البحر الأحمر / مطروح / سيناء / الوادي الجديد',
      nameEn: 'Red Sea & Border',
      feeEgp: 130.0,
    ),
  ];
  late _GovernorateShippingRate _selectedGovernorate;

  // إعدادات الدفع والـ QR وروابط الدفع المباشر من Firestore
  bool isLoadingPaymentSettings = true;
  String activeWalletType = 'orange';
  String activeWalletPhone = '01281776444';
  String? activeWalletQrUrl;
  String activeWalletPayLink = '';

  String activeInstaBank = 'nbk';
  String activeInstaVpa = 'store@nbk';
  String? activeInstaQrUrl;
  String activeInstaPayLink = '';

  // صورة إيصال التحويل الإجبارية
  File? _receiptImageFile;
  bool _isUploadingReceipt = false;

  // إعدادات نظام كاش باك الأمانة (Honest CashBack)
  bool _isCashbackEnabled = true;
  double _cashbackPercentage = 3.0;
  double _maxCashbackPerOrder = 150.0;
  double _minOrderForCashback = 500.0;
  int _minCompletedOrdersRequired = 0;

  double _userCashbackBalance = 0.0;
  int _userCompletedOrdersCount = 0;
  bool _useAvailableCashback = false;

  // إعدادات التوريد والمصداقية والسلة المختلطة والعروض الديناميكية
  OnDemandConfigModel _storeConfig = OnDemandConfigModel.defaults();
  bool _hasStockInCart = false;
  bool _hasOnDemandInCart = false;
  bool _hasOfferOrBundleInCart = false;
  bool _combineMixedShipment = true;

  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = const Color(0xFFFF9F0A);

  // متغيرات استكمال أوردر التوريد بعد نجاح أوردر المخزون (السلة المختلطة)
  bool _isPlacingOnDemandOrder = false;
  List<JsonMap> _pendingOnDemandItems = [];
  double _pendingOnDemandDiscount = 0.0;
  double _pendingExtraSplitFee = 0.0;
  bool _pendingCombineShipment = true;
  String _pendingOnDemandUserId = 'guest';
  JsonMap _pendingOnDemandShipping = {};
  String _pendingOnDemandPaymentDesc = 'Cash';

  @override
  void initState() {
    super.initState();
    _selectedGovernorate = _governorateRates.first;
    context.read<CheckoutCubit>().initCheckout(widget.cartTotal);
    _fetchPaymentSettingsFromFirebase();
    _fetchShippingRatesFromFirebase();
    _fetchCashbackData();
    _loadStoreConfigAndInspectCart();
  }

  Future<void> _fetchShippingRatesFromFirebase() async {
    try {
      final DocumentSnapshot doc = await FirebaseFirestore.instance
          .collection('settings')
          .doc('shipping_rates')
          .get();
      if (!mounted || !doc.exists || doc.data() is! Map) return;

      final JsonMap data = JsonMap.from(doc.data() as Map);
      final Object? rawList = data['rates'];
      if (rawList is List && rawList.isNotEmpty) {
        final List<_GovernorateShippingRate> parsed = [];
        for (final entry in rawList) {
          if (entry is! Map) continue;
          final String key = (entry['key'] ?? '').toString().trim();
          final String nameAr = (entry['nameAr'] ?? '').toString().trim();
          final String nameEn = (entry['nameEn'] ?? nameAr).toString().trim();
          final double fee =
              double.tryParse((entry['feeEgp'] ?? 0).toString()) ?? 0.0;
          if (nameAr.isNotEmpty && fee >= 0) {
            parsed.add(
              _GovernorateShippingRate(
                key: key.isNotEmpty ? key : nameAr,
                nameAr: nameAr,
                nameEn: nameEn,
                feeEgp: fee,
              ),
            );
          }
        }
        if (parsed.isNotEmpty && mounted) {
          setState(() {
            _governorateRates = parsed;
            _selectedGovernorate = parsed.first;
          });
        }
      }
    } catch (_) {}
  }

  void _autoSelectGovernorateFromCity(String cityText) {
    final String lower = cityText.toLowerCase().trim();
    if (lower.isEmpty) return;

    for (final rate in _governorateRates) {
      if (lower.contains(rate.nameAr.toLowerCase()) ||
          lower.contains(rate.nameEn.toLowerCase()) ||
          lower.contains(rate.key.toLowerCase())) {
        _selectedGovernorate = rate;
        return;
      }
    }

    if (lower.contains('قاهر') || lower.contains('cairo')) {
      _selectedGovernorate = _governorateRates.first;
    } else if (lower.contains('جيز') || lower.contains('giza')) {
      _selectedGovernorate = _governorateRates.firstWhere(
            (r) => r.key == 'giza',
        orElse: () => _governorateRates.first,
      );
    } else if (lower.contains('اسكندري') ||
        lower.contains('إسكندري') ||
        lower.contains('alex')) {
      _selectedGovernorate = _governorateRates.firstWhere(
            (r) => r.key == 'alexandria',
        orElse: () => _governorateRates.first,
      );
    } else if (lower.contains('شرقي') ||
        lower.contains('زقازيق') ||
        lower.contains('أبو حماد') ||
        lower.contains('ابو حماد') ||
        lower.contains('sharqia')) {
      _selectedGovernorate = _governorateRates.firstWhere(
            (r) => r.key == 'sharqia',
        orElse: () => _governorateRates.first,
      );
    }
  }

  bool _detectOfferOrBundleItems(List<JsonMap> rawItems) {
    for (final item in rawItems) {
      if (item['isOffer'] == true ||
          item['isBundle'] == true ||
          item['isOfferBundle'] == true) {
        return true;
      }
      final String offerId = (item['offerId'] ?? '').toString().trim();
      if (offerId.isNotEmpty) return true;

      final double originalPrice =
          double.tryParse((item['originalPrice'] ?? 0).toString()) ?? 0.0;
      final double effectivePrice =
          double.tryParse((item['price'] ?? 0).toString()) ?? 0.0;
      if (originalPrice > 0 &&
          effectivePrice > 0 &&
          effectivePrice < originalPrice) {
        return true;
      }
    }
    return false;
  }

  Future<void> _loadStoreConfigAndInspectCart() async {
    try {
      final OnDemandConfigModel config =
      await OnDemandCoreRepo().getPublicConfig();
      final List<JsonMap> rawItems = getIt<CartCubit>()
          .cartItemsAsMap
          .map((e) => JsonMap.from(e))
          .toList();
      final _CartSplitResult split = await _splitCartItems(rawItems);
      final bool hasOffers = _detectOfferOrBundleItems(rawItems);

      if (!mounted) return;
      setState(() {
        _storeConfig = config;
        _combineMixedShipment = config.defaultCombineMixedCartShipment;
        _hasStockInCart = split.stockItems.isNotEmpty;
        _hasOnDemandInCart = split.onDemandItems.isNotEmpty;
        _hasOfferOrBundleInCart = hasOffers;
      });
    } catch (_) {}
  }

  double _calcItemsSubtotal(List<JsonMap> items) {
    double total = 0.0;
    for (final item in items) {
      final double price = double.tryParse(
        (item['price'] ?? item['unitPrice'] ?? 0).toString(),
      ) ??
          0.0;
      final int qty = int.tryParse(
        (item['quantity'] ?? item['qty'] ?? 1).toString(),
      ) ??
          1;
      total += price * qty;
    }
    return total;
  }

  /// فصل عناصر السلة بدقة: مخزون خاص vs توريد عند الطلب
  Future<_CartSplitResult> _splitCartItems(List<JsonMap> rawItems) async {
    final List<JsonMap> stockItems = [];
    final List<JsonMap> onDemandItems = [];
    final FirebaseFirestore firestore = FirebaseFirestore.instance;

    for (final raw in rawItems) {
      final JsonMap item = JsonMap.from(raw);
      final bool flaggedOnDemand = item['isOnDemand'] == true ||
          item['source'] == 'on_demand' ||
          item['productSource'] == 'on_demand';

      if (flaggedOnDemand) {
        onDemandItems.add(item);
        continue;
      }

      final String productId =
      (item['productId'] ?? item['id'] ?? '').toString().trim();
      if (productId.isNotEmpty) {
        final DocumentSnapshot odDoc = await firestore
            .collection('on_demand_products')
            .doc(productId)
            .get();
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
    required List<JsonMap> onDemandItems,
    required JsonMap shippingAddress,
    required String paymentMethod,
    required double discountAmount,
    String parentCartOrderId = '',
    bool combineWithStockShipment = true,
    double extraSplitShippingFee = 0.0,
    String notes = '',
  }) async {
    final OnDemandOrdersLedgerRepo odRepo = OnDemandOrdersLedgerRepo();
    final OnDemandAiPipelineService aiService = OnDemandAiPipelineService();

    final OnDemandOrderModel createdOrder = await odRepo.placeOnDemandOrder(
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
    final CheckoutCubit cubit = context.read<CheckoutCubit>();
    final bool isTransferPendingReview =
        _selectedPaymentMethod == 'wallet_cash' ||
            _selectedPaymentMethod == 'instapay';
    OnDemandOrderModel? createdOd;
    String? odError;

    if (_pendingOnDemandItems.isNotEmpty) {
      if (mounted) setState(() => _isPlacingOnDemandOrder = true);
      try {
        createdOd = await _submitOnDemandOrder(
          userId: _pendingOnDemandUserId,
          onDemandItems: List<JsonMap>.from(_pendingOnDemandItems),
          shippingAddress: JsonMap.from(_pendingOnDemandShipping),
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

    final String transferReviewNote = isTransferPendingReview
        ? (ar
        ? '\n\n⏳ إيصال التحويل في حالة «بانتظار مراجعة واعتماد الأدمن» قبل التجهيز.'
        : '\n\n⏳ Your transfer receipt is pending admin verification.')
        : '';

    String successMsg = (ar
        ? 'تم تسجيل طلبك وتجهيزه بنجاح 🚀\nسيتم التواصل معك قريباً.'
        : 'Your order has been placed and is being prepared 🚀\nWe will contact you soon.') +
        transferReviewNote;

    if (createdOd != null) {
      final String slotText = createdOd.scheduledBatchSlot.isNotEmpty
          ? createdOd.scheduledBatchSlot
          : _storeConfig.getNextBatchSlotLabel(isArabic: ar);
      final String batchNote = (ar
          ? _storeConfig.batchOrderPendingNoteAr
          : _storeConfig.batchOrderPendingNoteEn)
          .replaceAll('{next_batch_time}', slotText);

      successMsg = (ar
          ? 'تم تسجيل طلب المخزون وطلب التوريد (${createdOd.displayCode}) بنجاح 🚀\n\n$batchNote'
          : 'Both stock order and On-Demand order (${createdOd.displayCode}) were placed 🚀\n\n$batchNote') +
          transferReviewNote;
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
      final FirebaseFirestore firestore = FirebaseFirestore.instance;
      bool isCashbackEnabled = _isCashbackEnabled;
      double cashbackPercentage = _cashbackPercentage;
      double maxCashbackPerOrder = _maxCashbackPerOrder;
      double minOrderForCashback = _minOrderForCashback;
      int minCompletedOrdersRequired = _minCompletedOrdersRequired;
      double userCashbackBalance = _userCashbackBalance;
      int userCompletedOrdersCount = _userCompletedOrdersCount;

      final DocumentSnapshot settingsDoc = await firestore
          .collection('settings')
          .doc('loyalty_settings')
          .get();
      if (settingsDoc.exists && settingsDoc.data() is Map) {
        final JsonMap s = JsonMap.from(settingsDoc.data() as Map);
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

      final String? uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null && uid.isNotEmpty) {
        final DocumentSnapshot userDoc =
        await firestore.collection('users').doc(uid).get();
        if (userDoc.exists && userDoc.data() is Map) {
          final JsonMap userMap = JsonMap.from(userDoc.data() as Map);
          userCashbackBalance = double.tryParse(
            (userMap['cashbackBalance'] ?? 0).toString(),
          ) ??
              0.0;
        }

        final QuerySnapshot ordersSnap = await firestore
            .collection('orders')
            .where('userId', isEqualTo: uid)
            .get();

        int completedCount = 0;
        for (final doc in ordersSnap.docs) {
          final Object? raw = doc.data();
          final String st = raw is Map
              ? (raw['status'] ?? '').toString().toLowerCase()
              : '';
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
      final DocumentSnapshot doc = await FirebaseFirestore.instance
          .collection('settings')
          .doc('payment_methods')
          .get();

      if (!mounted) return;

      if (doc.exists && doc.data() is Map) {
        final JsonMap data = JsonMap.from(doc.data() as Map);
        setState(() {
          activeWalletType = (data['selectedWallet'] ?? 'orange').toString();
          if (activeWalletType == 'orange') {
            activeWalletPhone =
                (data['orangePhone'] ?? '01281776444').toString();
            activeWalletQrUrl = data['orangeQrUrl']?.toString();
            activeWalletPayLink =
                (data['orangePayLink'] ?? '').toString().trim();
          } else if (activeWalletType == 'vodafone') {
            activeWalletPhone =
                (data['vodafonePhone'] ?? '01012345678').toString();
            activeWalletQrUrl = data['vodafoneQrUrl']?.toString();
            activeWalletPayLink =
                (data['vodafonePayLink'] ?? '').toString().trim();
          } else {
            activeWalletPhone =
                (data['etisalatPhone'] ?? '01111111111').toString();
            activeWalletQrUrl = data['etisalatQrUrl']?.toString();
            activeWalletPayLink =
                (data['etisalatPayLink'] ?? '').toString().trim();
          }

          activeInstaBank =
              (data['selectedInstaPayBank'] ?? 'nbk').toString();
          if (activeInstaBank == 'nbk') {
            activeInstaVpa = (data['nbkVpa'] ?? 'store@nbk').toString();
            activeInstaQrUrl = data['nbkQrUrl']?.toString();
            activeInstaPayLink = (data['nbkPayLink'] ?? '').toString().trim();
          } else {
            activeInstaVpa = (data['ahlyVpa'] ?? 'store@ahly').toString();
            activeInstaQrUrl = data['ahlyQrUrl']?.toString();
            activeInstaPayLink = (data['ahlyPayLink'] ?? '').toString().trim();
          }
        });
      }
    } catch (e) {
      debugPrint('Error fetching dynamic payment settings: $e');
    } finally {
      if (mounted) {
        setState(() => isLoadingPaymentSettings = false);
      }
    }
  }

  String _activeWalletDisplayName(bool isArabic) {
    if (activeWalletType == 'vodafone') {
      return isArabic ? 'فودافون كاش' : 'Vodafone Cash';
    }
    if (activeWalletType == 'etisalat') {
      return isArabic ? 'اتصالات كاش' : 'Etisalat Cash';
    }
    return isArabic ? 'أورنج كاش' : 'Orange Cash';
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

  /// نافذة اختيار المحافظة وتكلفة الشحن (Modal فقط بدون Dropdown)
  void _openGovernoratePickerModal() {
    final bool isArabic = context.isArabicRead;
    final String currency = context.currency;
    FocusManager.instance.primaryFocus?.unfocus();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.72,
          ),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.local_shipping_rounded, color: brandOrange),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'اختر المحافظة (شحن SideUp / المحافظات)'
                          : 'Select Governorate (Shipping Rate)',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15.5,
                        color: primaryNavy,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 18),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _governorateRates.length,
                  separatorBuilder: (_, _) =>
                  const Divider(height: 1, color: Color(0xFFEEEEEE)),
                  itemBuilder: (_, index) {
                    final _GovernorateShippingRate rate =
                    _governorateRates[index];
                    final bool isSelected =
                        rate.key == _selectedGovernorate.key;
                    return ListTile(
                      selected: isSelected,
                      selectedTileColor: brandOrange.withValues(alpha: 0.08),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: Icon(
                        isSelected
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: isSelected ? brandOrange : Colors.grey,
                      ),
                      title: Text(
                        isArabic ? rate.nameAr : rate.nameEn,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                          color: primaryNavy,
                        ),
                      ),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: primaryNavy.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${context.fmtNum(rate.feeEgp.toStringAsFixed(0))} $currency',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5,
                            color: primaryNavy,
                          ),
                        ),
                      ),
                      onTap: () {
                        setState(() => _selectedGovernorate = rate);
                        Navigator.pop(ctx);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _copyToClipboard(String value, String label) async {
    HapticFeedback.lightImpact();
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    final bool isArabic = context.isArabicRead;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isArabic ? 'تم نسخ $label ✅' : '$label copied ✅',
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: primaryNavy,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openDirectPaymentLink(String rawUrl) async {
    final bool isArabic = context.isArabicRead;
    final String trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return;

    final String normalized =
    trimmed.startsWith('http://') || trimmed.startsWith('https://')
        ? trimmed
        : 'https://$trimmed';
    final Uri? uri = Uri.tryParse(normalized);
    if (uri == null) {
      _showCenterDialog(
        isArabic ? 'تنبيه' : 'Notice',
        isArabic
            ? 'رابط الدفع غير صالح حالياً، يرجى نسخ الرقم أو مسح الـ QR.'
            : 'Payment link is invalid. Please copy the details or scan the QR.',
      );
      return;
    }

    try {
      final bool launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        _showCenterDialog(
          isArabic ? 'تنبيه' : 'Notice',
          isArabic
              ? 'تعذر فتح التطبيق تلقائياً، يمكنك نسخ البيانات أو مسح الـ QR.'
              : 'Could not open the app automatically. Please copy the details or scan the QR.',
        );
      }
    } catch (_) {
      if (!mounted) return;
      _showCenterDialog(
        isArabic ? 'تنبيه' : 'Notice',
        isArabic
            ? 'تعذر فتح التطبيق تلقائياً، يمكنك نسخ البيانات أو مسح الـ QR.'
            : 'Could not open the app automatically. Please copy the details or scan the QR.',
      );
    }
  }

  Future<void> _launchWalletUssd(String provider, double amount) async {
    final bool isArabic = context.isArabicRead;
    final int intAmount = amount.round();
    String rawCode;
    if (provider == 'vodafone') {
      rawCode = '*9*7*$activeWalletPhone*$intAmount#';
    } else if (provider == 'etisalat') {
      rawCode = '*777*1*$activeWalletPhone*$intAmount#';
    } else {
      await Clipboard.setData(ClipboardData(text: activeWalletPhone));
      rawCode = '#115#';
    }

    final Uri uri = Uri.parse('tel:${Uri.encodeComponent(rawCode)}');
    final bool canLaunch = await canLaunchUrl(uri);
    if (!mounted) return;

    if (canLaunch) {
      await launchUrl(uri);
    } else {
      _showCenterDialog(
        isArabic ? 'تنبيه' : 'Notice',
        isArabic
            ? 'تعذر فتح تطبيق الاتصال تلقائياً، يرجى نسخ الرقم والتحويل يدوياً.'
            : 'Unable to open the dialer automatically. Please copy the number and transfer manually.',
      );
    }
  }

  Future<void> _handleInstaPayDirectTap() async {
    final bool isArabic = context.isArabicRead;
    if (activeInstaPayLink.isNotEmpty) {
      await _openDirectPaymentLink(activeInstaPayLink);
      return;
    }
    await _copyToClipboard(
      activeInstaVpa,
      isArabic ? 'عنوان InstaPay' : 'InstaPay IPA',
    );
    if (!mounted) return;
    _showCenterDialog(
      'InstaPay',
      isArabic
          ? 'تم نسخ عنوان الدفع ($activeInstaVpa) ✅\nافتح تطبيق InstaPay والصق العنوان لإتمام التحويل، ثم ارفع صورة الإيصال هنا.'
          : 'Payment address ($activeInstaVpa) copied ✅\nOpen InstaPay, paste the address to transfer, then upload the receipt here.',
    );
  }

  Future<void> _pickReceiptImage(ImageSource source) async {
    final bool isArabic = context.isArabicRead;
    try {
      final XFile? picked = await _imagePicker.pickImage(
        source: source,
        imageQuality: 70,
        maxWidth: 1280,
      );
      if (picked != null && mounted) {
        setState(() => _receiptImageFile = File(picked.path));
      }
    } catch (_) {
      if (!mounted) return;
      _showCenterDialog(
        isArabic ? 'تنبيه' : 'Notice',
        isArabic
            ? 'تعذر اختيار صورة الإيصال، يرجى المحاولة مرة أخرى.'
            : 'Could not select the receipt image. Please try again.',
      );
    }
  }

  void _showReceiptSourceModal() {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                isArabic
                    ? 'إرفاق صورة إيصال التحويل'
                    : 'Attach Transfer Receipt Photo',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: primaryNavy,
                ),
              ),
              const Divider(height: 22),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: brandOrange.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.photo_library_rounded, color: brandOrange),
                ),
                title: Text(
                  isArabic
                      ? 'اختيار سكرين شوت من المعرض'
                      : 'Choose Screenshot from Gallery',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickReceiptImage(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: primaryNavy.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.camera_alt_rounded, color: primaryNavy),
                ),
                title: Text(
                  isArabic
                      ? 'تصوير الإيصال أو شاشة موبايل آخر بالكاميرا'
                      : 'Take Photo with Camera',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickReceiptImage(ImageSource.camera);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<String> _uploadReceiptImage(String userId) async {
    final File? file = _receiptImageFile;
    if (file == null) return '';

    final String safeUser =
    userId.trim().isNotEmpty ? userId.trim() : 'guest';
    final String filePath =
        'receipts/transfers/${safeUser}_${DateTime.now().millisecondsSinceEpoch}.jpg';

    final Reference ref = FirebaseStorage.instance.ref().child(filePath);
    final TaskSnapshot snap = await ref.putFile(
      file,
      SettableMetadata(contentType: 'image/jpeg'),
    );
    return snap.ref.getDownloadURL();
  }

  Widget _buildReceiptUploadSection() {
    final bool isArabic = context.isArabic;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        if (_receiptImageFile != null)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.green.shade50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.green.shade400),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(
                    _receiptImageFile!,
                    width: 56,
                    height: 56,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isArabic
                        ? 'تم إرفاق صورة الإيصال ✅'
                        : 'Receipt photo attached ✅',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.green.shade800,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _showReceiptSourceModal,
                  child: Text(
                    isArabic ? 'تغيير' : 'Change',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      color: primaryNavy,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.red),
                  onPressed: () => setState(() => _receiptImageFile = null),
                ),
              ],
            ),
          )
        else
          OutlinedButton.icon(
            onPressed: _showReceiptSourceModal,
            style: OutlinedButton.styleFrom(
              foregroundColor: primaryNavy,
              backgroundColor: Colors.white,
              side: BorderSide(color: brandOrange, width: 1.4),
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: Icon(Icons.receipt_long_rounded, color: brandOrange),
            label: Text(
              isArabic
                  ? 'إرفاق صورة إيصال التحويل (إجباري) 📸'
                  : 'Attach Transfer Receipt Photo (Required) 📸',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                fontSize: 12.5,
                color: primaryNavy,
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _openAddressPicker() async {
    final bool isArabic = context.isArabicRead;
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
        _autoSelectGovernorateFromCity(selectedAddress.city);
      });

      _showCenterDialog(
        isArabic ? 'تنبيه' : 'Notice',
        isArabic
            ? 'تم اختيار العنوان وتحديث مصاريف الشحن ✅'
            : 'Address selected and shipping rate updated ✅',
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
    showDialog<void>(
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
                  textAlign: TextAlign.center,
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

  Future<void> _handleConfirmOrder({
    required CheckoutCubit cubit,
    required double couponDiscount,
    required double usedCashbackAmount,
    required double earnedCashbackAmount,
    required double effectiveShippingFee,
    required double activeExtraSplitFee,
    required double finalPayableTotal,
  }) async {
    HapticFeedback.heavyImpact();
    if (!_formKey.currentState!.validate()) return;

    final bool ar = context.isArabicRead;
    final String userId = FirebaseAuth.instance.currentUser?.uid ?? 'guest';

    final bool isElectronicPayment =
        _selectedPaymentMethod == 'wallet_cash' ||
            _selectedPaymentMethod == 'instapay';

    if (isElectronicPayment && _receiptImageFile == null) {
      _showCenterDialog(
        ar ? 'صورة الإيصال مطلوبة 📸' : 'Receipt Photo Required 📸',
        ar
            ? 'يرجى إرفاق صورة إيصال التحويل (سكرين شوت أو تصوير بالكاميرا) قبل تأكيد الطلب.'
            : 'Please attach the transfer receipt screenshot or photo before confirming your order.',
      );
      return;
    }

    String paymentDesc = 'Cash';
    String transferReference = '';
    bool transferVerified = true;

    if (_selectedPaymentMethod == 'wallet_cash') {
      transferReference = _walletPhoneController.text.trim();
      paymentDesc = 'المحفظة الإلكترونية ($transferReference)';
      transferVerified = false;
    } else if (_selectedPaymentMethod == 'instapay') {
      transferReference = _instapayRefController.text.trim();
      paymentDesc = 'InstaPay (Ref: $transferReference)';
      transferVerified = false;
    }

    final JsonMap shippingAddress = {
      'fullName': _fullNameController.text.trim(),
      'governorate':
      ar ? _selectedGovernorate.nameAr : _selectedGovernorate.nameEn,
      'governorateKey': _selectedGovernorate.key,
      'address': _addressController.text.trim(),
      'phone': _phoneController.text.trim(),
    };

    final List<JsonMap> rawItems = getIt<CartCubit>()
        .cartItemsAsMap
        .map((e) => JsonMap.from(e))
        .toList();

    setState(() {
      _isPlacingOnDemandOrder = true;
      _isUploadingReceipt = isElectronicPayment;
    });

    try {
      String uploadedReceiptUrl = '';
      if (isElectronicPayment && _receiptImageFile != null) {
        uploadedReceiptUrl = await _uploadReceiptImage(userId);
        if (!mounted) return;
        setState(() => _isUploadingReceipt = false);
      }

      final _CartSplitResult split = await _splitCartItems(rawItems);
      if (!mounted) return;

      final List<JsonMap> stockItems = split.stockItems;
      final List<JsonMap> onDemandItems = split.onDemandItems;

      // إعادة التحقق الحي من السعر والتوفر لحظة تأكيد الطلب لأصناف المخزون
      if (stockItems.isNotEmpty) {
        final LiveCartValidationResult liveCheck =
        await cubit.validateCartLivePricesAndStock(
          cartItems: stockItems,
          isArabic: ar,
        );
        if (!mounted) return;

        if (!liveCheck.isValid) {
          setState(() => _isPlacingOnDemandOrder = false);
          final CheckoutStringList allAlerts = [
            ...liveCheck.outOfStockMessages,
            ...liveCheck.priceChangedMessages,
          ];
          _showCenterDialog(
            ar ? 'تحديث فوري في المخزون أو السعر' : 'Live Stock / Price Update',
            '${allAlerts.join('\n')}\n\n${ar ? 'يرجى تحديث السلة ومراجعة الطلب قبل التأكيد.' : 'Please refresh your cart before confirming.'}',
          );
          return;
        }
      }

      final String idempotencyKey =
          'chk_${userId}_${DateTime.now().millisecondsSinceEpoch}';
      final double totalDeductions = (couponDiscount + usedCashbackAmount)
          .clamp(0.0, double.infinity)
          .toDouble();
      final String appliedCouponCode = cubit.appliedCoupon?.code ?? '';

      // 1) سلة مخزون خاص فقط
      if (onDemandItems.isEmpty) {
        setState(() => _isPlacingOnDemandOrder = false);
        await cubit.placeOrder(
          userId: userId,
          cartItems: stockItems,
          totalSellingAmount: finalPayableTotal,
          shippingAddress: shippingAddress,
          paymentMethod: paymentDesc,
          earnedCashback: earnedCashbackAmount,
          usedCashback: usedCashbackAmount,
          itemsSubtotal: cubit.subTotal,
          explicitDiscountAmount: totalDeductions,
          shippingFeeCharged: effectiveShippingFee,
          depositReference: transferReference,
          transferReceiptUrl: uploadedReceiptUrl,
          transferVerified: transferVerified,
          couponCode: appliedCouponCode,
          isOfferBundleOrder: _hasOfferOrBundleInCart,
          idempotencyKey: idempotencyKey,
          enforceLivePriceCheck: true,
        );
        return;
      }

      // 2) سلة توريد عند الطلب فقط (100% On-Demand)
      if (stockItems.isEmpty) {
        final String receiptNote = uploadedReceiptUrl.isNotEmpty
            ? '\nإيصال التحويل: $uploadedReceiptUrl'
            : '';
        final OnDemandOrderModel createdOd = await _submitOnDemandOrder(
          userId: userId,
          onDemandItems: onDemandItems,
          shippingAddress: shippingAddress,
          paymentMethod: paymentDesc,
          discountAmount: totalDeductions,
          extraSplitShippingFee: effectiveShippingFee,
          notes: (ar
              ? 'طلب توريد مباشر — الشحن (${_selectedGovernorate.nameAr}): ${effectiveShippingFee.toStringAsFixed(0)} ج.م'
              : 'Direct On-Demand order — Shipping (${_selectedGovernorate.nameEn}): ${effectiveShippingFee.toStringAsFixed(0)} EGP') +
              receiptNote,
        );

        if (usedCashbackAmount > 0 && userId != 'guest') {
          try {
            await FirebaseFirestore.instance
                .collection('users')
                .doc(userId)
                .set({
              'cashbackBalance': FieldValue.increment(-usedCashbackAmount),
            }, SetOptions(merge: true));
          } catch (_) {}
        }

        getIt<CartCubit>().clearCart();
        if (!mounted) return;
        setState(() => _isPlacingOnDemandOrder = false);

        final String slotText = createdOd.scheduledBatchSlot.isNotEmpty
            ? createdOd.scheduledBatchSlot
            : _storeConfig.getNextBatchSlotLabel(isArabic: ar);
        final String batchNote = (ar
            ? _storeConfig.batchOrderPendingNoteAr
            : _storeConfig.batchOrderPendingNoteEn)
            .replaceAll('{next_batch_time}', slotText);

        _showCenterDialog(
          ar ? 'تم الطلب بنجاح' : 'Order Placed Successfully',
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

      // 3) سلة مختلطة (مخزون خاص + توريد عند الطلب) — توزيع نسبي للكوبون والشحن
      final double stockRaw = _calcItemsSubtotal(stockItems);
      final double onDemandRaw = _calcItemsSubtotal(onDemandItems);

      final MixedCartAllocation allocation =
      CheckoutRepo.calculateMixedCartAllocation(
        stockSubtotal: stockRaw,
        onDemandSubtotal: onDemandRaw,
        totalCouponDiscount: totalDeductions,
        totalShippingFee: effectiveShippingFee,
        combineShipments: _combineMixedShipment,
        extraSplitShippingFee: activeExtraSplitFee,
      );

      final double stockPayable = (stockRaw -
          allocation.stockDiscountShare +
          allocation.stockShippingShare)
          .clamp(0.0, double.infinity)
          .toDouble();

      _pendingOnDemandItems = onDemandItems;
      _pendingOnDemandDiscount = allocation.onDemandDiscountShare;
      _pendingExtraSplitFee = allocation.onDemandShippingShare;
      _pendingCombineShipment = _combineMixedShipment;
      _pendingOnDemandUserId = userId;
      _pendingOnDemandShipping = shippingAddress;
      _pendingOnDemandPaymentDesc = paymentDesc;

      setState(() => _isPlacingOnDemandOrder = false);

      await cubit.placeOrder(
        userId: userId,
        cartItems: stockItems,
        totalSellingAmount: stockPayable,
        shippingAddress: shippingAddress,
        paymentMethod: paymentDesc,
        earnedCashback: earnedCashbackAmount,
        usedCashback: usedCashbackAmount,
        itemsSubtotal: stockRaw,
        explicitDiscountAmount: allocation.stockDiscountShare,
        shippingFeeCharged: allocation.stockShippingShare,
        depositReference: transferReference,
        transferReceiptUrl: uploadedReceiptUrl,
        transferVerified: transferVerified,
        couponCode: appliedCouponCode,
        isOfferBundleOrder: _hasOfferOrBundleInCart,
        hasOnDemandCompanion: true,
        combineWithOnDemandShipment: _combineMixedShipment,
        extraSplitShippingFee: activeExtraSplitFee,
        idempotencyKey: idempotencyKey,
        enforceLivePriceCheck: true,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isPlacingOnDemandOrder = false;
        _isUploadingReceipt = false;
      });
      _showCenterDialog(
        ar ? 'خطأ' : 'Error',
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
      );
    }
  }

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
              final String errorMsg = state is CheckoutPaymobError
                  ? state.error
                  : (state as CheckoutWalletError).error;
              _showCenterDialog(
                ar ? 'خطأ في الدفع' : 'Payment Error',
                errorMsg,
              );
            }
          },
          builder: (context, state) {
            final CheckoutCubit cubit = context.read<CheckoutCubit>();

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

            // حساب الشحن حسب المحافظة وتفعيل حد الشحن المجاني من الإعدادات
            final double freeShippingThreshold =
                _storeConfig.freeShippingThresholdEgp;
            final double productsNetBeforeShipping =
            (baseTotalAfterCoupon - usedCashbackAmount)
                .clamp(0.0, double.infinity)
                .toDouble();
            final bool isFreeShippingUnlocked = freeShippingThreshold > 0 &&
                productsNetBeforeShipping >= freeShippingThreshold;
            final double remainingForFreeShipping = freeShippingThreshold > 0 &&
                !isFreeShippingUnlocked
                ? (freeShippingThreshold - productsNetBeforeShipping)
                .clamp(0.0, double.infinity)
                .toDouble()
                : 0.0;
            final double effectiveShippingFee =
            isFreeShippingUnlocked ? 0.0 : _selectedGovernorate.feeEgp;

            final bool isMixedCart = _hasStockInCart && _hasOnDemandInCart;
            final double activeExtraSplitFee = (isMixedCart &&
                _storeConfig.allowSplitShipmentChoice &&
                !_combineMixedShipment)
                ? _storeConfig.extraSplitShipmentFeeEgp
                : 0.0;

            final double finalPayableTotal = (productsNetBeforeShipping +
                effectiveShippingFee +
                activeExtraSplitFee)
                .clamp(0.0, double.infinity)
                .toDouble();

            // حساب الكاش باك المتوقع ربحه من قيمة المنتجات (بدون الشحن)
            double earnedCashbackAmount = 0.0;
            final bool isEligibleByOrdersCount =
                _userCompletedOrdersCount >= _minCompletedOrdersRequired;
            final bool isEligibleByAmount =
                productsNetBeforeShipping >= _minOrderForCashback;

            if (_isCashbackEnabled &&
                isEligibleByOrdersCount &&
                isEligibleByAmount) {
              final double rawCashback =
                  (productsNetBeforeShipping * _cashbackPercentage) / 100.0;
              earnedCashbackAmount = rawCashback > _maxCashbackPerOrder
                  ? _maxCashbackPerOrder
                  : rawCashback;
              earnedCashbackAmount =
                  double.parse(earnedCashbackAmount.toStringAsFixed(1));
            }

            final String nextBatchLabel = _storeConfig.getNextBatchSlotLabel(
              isArabic: isArabic,
            );
            final String trustNote = isArabic
                ? _storeConfig.productTrustNoteAr
                : _storeConfig.productTrustNoteEn;

            final bool isCouponBlockedByBundle =
                _hasOfferOrBundleInCart && !_storeConfig.allowCouponOnBundles;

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
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  isArabic
                                      ? 'مصاريف الشحن (${_selectedGovernorate.nameAr}):'
                                      : 'Shipping (${_selectedGovernorate.nameEn}):',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    color: Colors.black54,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                isFreeShippingUnlocked
                                    ? context.tr('مجاني 🎉', 'FREE 🎉')
                                    : '+ ${context.fmtNum(effectiveShippingFee.toStringAsFixed(0))} ${context.currency}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'Cairo',
                                  fontSize: 14.5,
                                  color: isFreeShippingUnlocked
                                      ? Colors.green.shade700
                                      : primaryNavy,
                                ),
                              ),
                            ],
                          ),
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
                          if (freeShippingThreshold > 0) ...[
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: isFreeShippingUnlocked
                                    ? Colors.green.shade50
                                    : brandOrange.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isFreeShippingUnlocked
                                      ? Colors.green.shade400
                                      : brandOrange.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isFreeShippingUnlocked
                                        ? Icons.local_shipping_rounded
                                        : Icons.info_outline_rounded,
                                    size: 16,
                                    color: isFreeShippingUnlocked
                                        ? Colors.green.shade700
                                        : primaryNavy,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      isFreeShippingUnlocked
                                          ? (isArabic
                                          ? 'مبروك! حصلت على شحن مجاني (وفّرت ${context.fmtNum(_selectedGovernorate.feeEgp.toStringAsFixed(0))} ${context.currency})'
                                          : 'Congrats! Free shipping unlocked (saved ${_selectedGovernorate.feeEgp.toStringAsFixed(0)} ${context.currency})')
                                          : (isArabic
                                          ? 'أضف منتجات بقيمة ${context.fmtNum(remainingForFreeShipping.toStringAsFixed(0))} ${context.currency} للحصول على شحن مجاني'
                                          : 'Add ${remainingForFreeShipping.toStringAsFixed(0)} ${context.currency} more for FREE shipping'),
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: isFreeShippingUnlocked
                                            ? Colors.green.shade800
                                            : primaryNavy,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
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

                  // بطاقة السلة المختلطة ومواعيد التأكيد اليومية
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
                                            ? brandOrange.withValues(
                                          alpha: 0.14,
                                        )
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
                                            ? brandOrange.withValues(
                                          alpha: 0.14,
                                        )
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
                          (isEligibleByOrdersCount &&
                              !isEligibleByAmount))) ...[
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
                                            ? 'أضف منتجات بقيمة ${context.fmtNum((_minOrderForCashback - productsNetBeforeShipping).toStringAsFixed(0))} ج.م لتربح كاش باك ${context.fmtNum(_cashbackPercentage)}% على طلبك!'
                                            : 'Add ${(_minOrderForCashback - productsNetBeforeShipping).toStringAsFixed(0)} EGP more to earn $_cashbackPercentage% cashback on your order!',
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
                      border: Border.all(
                        color: isCouponBlockedByBundle
                            ? Colors.grey.shade300
                            : brandOrange,
                        width: 2.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (isCouponBlockedByBundle) ...[
                          Container(
                            padding: const EdgeInsets.all(8),
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade50,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: brandOrange.withValues(alpha: 0.6),
                              ),
                            ),
                            child: Text(
                              context.tr(
                                'تحتوي السلة على عرض مجمّع أو خصم خاص — لا يمكن دمج الكوبون مع العروض.',
                                'Cart contains a bundle/special offer — promo codes cannot be combined with offers.',
                              ),
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: primaryNavy,
                              ),
                            ),
                          ),
                        ],
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _couponController,
                                enabled: !isCouponBlockedByBundle,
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
                              onPressed: (state is CheckoutCouponLoading ||
                                  isCouponBlockedByBundle)
                                  ? null
                                  : () {
                                HapticFeedback.selectionClick();
                                if (_couponController.text
                                    .trim()
                                    .isNotEmpty) {
                                  cubit.applyCoupon(
                                    _couponController.text.trim(),
                                    hasBundleOrOfferItems:
                                    _hasOfferOrBundleInCart,
                                    blockCouponWithOffers: !_storeConfig
                                        .allowCouponOnBundles,
                                  );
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
                          // اختيار المحافظة عبر Modal لحساب مصاريف الشحن بدقة
                          InkWell(
                            onTap: _openGovernoratePickerModal,
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 13,
                              ),
                              decoration: BoxDecoration(
                                color: brandOrange.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: brandOrange.withValues(alpha: 0.65),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.local_shipping_outlined,
                                    color: brandOrange,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          context.tr(
                                            'المحافظة (تحديد سعر الشحن)',
                                            'Governorate (Shipping Rate)',
                                          ),
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 11,
                                            color: Colors.black54,
                                          ),
                                        ),
                                        Text(
                                          isArabic
                                              ? _selectedGovernorate.nameAr
                                              : _selectedGovernorate.nameEn,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.bold,
                                            color: primaryNavy,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    isFreeShippingUnlocked
                                        ? context.tr('مجاني', 'Free')
                                        : '${context.fmtNum(_selectedGovernorate.feeEgp.toStringAsFixed(0))} ${context.currency}',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: isFreeShippingUnlocked
                                          ? Colors.green.shade700
                                          : brandOrange,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    color: primaryNavy,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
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
                            validator: (value) =>
                            (value == null || value.trim().isEmpty)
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
                            validator: (value) =>
                            (value == null || value.trim().isEmpty)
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
                            validator: (value) =>
                            (value == null || value.trim().isEmpty)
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
                                  color: brandOrange.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          isArabic
                                              ? 'التحويل إلى ${_activeWalletDisplayName(true)}:'
                                              : 'Transfer to ${_activeWalletDisplayName(false)}:',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                            color: primaryNavy,
                                          ),
                                        ),
                                      ),
                                      InkWell(
                                        onTap: () => _copyToClipboard(
                                          finalPayableTotal.toStringAsFixed(0),
                                          isArabic ? 'المبلغ' : 'Amount',
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius:
                                            BorderRadius.circular(8),
                                            border: Border.all(
                                              color: brandOrange,
                                            ),
                                          ),
                                          child: Text(
                                            '${context.fmtNum(finalPayableTotal.toStringAsFixed(0))} ${context.currency}',
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                              color: primaryNavy,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (activeWalletPayLink.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    ElevatedButton.icon(
                                      onPressed: () => _openDirectPaymentLink(
                                        activeWalletPayLink,
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: primaryNavy,
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                          BorderRadius.circular(10),
                                        ),
                                      ),
                                      icon: const Icon(
                                        Icons.open_in_new_rounded,
                                        size: 18,
                                      ),
                                      label: Text(
                                        isArabic
                                            ? 'الدفع المباشر عبر ${_activeWalletDisplayName(true)}'
                                            : 'Pay Directly via ${_activeWalletDisplayName(false)}',
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (activeWalletQrUrl != null &&
                                      activeWalletQrUrl!.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    Center(
                                      child: Container(
                                        width: 150,
                                        height: 150,
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius:
                                          BorderRadius.circular(12),
                                          border: Border.all(
                                            color: Colors.grey.shade300,
                                          ),
                                        ),
                                        child: ClipRRect(
                                          borderRadius:
                                          BorderRadius.circular(12),
                                          child: Image.network(
                                            activeWalletQrUrl!,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: Colors.grey.shade200,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                      children: [
                                        SelectableText(
                                          activeWalletPhone,
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                            color: brandOrange,
                                          ),
                                        ),
                                        TextButton.icon(
                                          onPressed: () => _copyToClipboard(
                                            activeWalletPhone,
                                            isArabic
                                                ? 'رقم المحفظة'
                                                : 'Wallet number',
                                          ),
                                          icon: Icon(
                                            Icons.copy_rounded,
                                            size: 16,
                                            color: primaryNavy,
                                          ),
                                          label: Text(
                                            context.tr('نسخ', 'Copy'),
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                              color: primaryNavy,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    context.tr(
                                      'أو تحويل سريع بالكود من محفظتك:',
                                      'Or quick USSD transfer from your wallet:',
                                    ),
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: primaryNavy,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: () => _launchWalletUssd(
                                            'vodafone',
                                            finalPayableTotal,
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            backgroundColor: Colors.white,
                                            foregroundColor: Colors.red.shade700,
                                            side: BorderSide(
                                              color: Colors.red.shade200,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 6,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                              BorderRadius.circular(8),
                                            ),
                                          ),
                                          child: Text(
                                            context.tr('فودافون', 'Vodafone'),
                                            style: const TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: () => _launchWalletUssd(
                                            'etisalat',
                                            finalPayableTotal,
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            backgroundColor: Colors.white,
                                            foregroundColor:
                                            Colors.green.shade700,
                                            side: BorderSide(
                                              color: Colors.green.shade200,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 6,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                              BorderRadius.circular(8),
                                            ),
                                          ),
                                          child: Text(
                                            context.tr('اتصالات', 'Etisalat'),
                                            style: const TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: () => _launchWalletUssd(
                                            'orange',
                                            finalPayableTotal,
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            backgroundColor: Colors.white,
                                            foregroundColor:
                                            Colors.orange.shade800,
                                            side: BorderSide(
                                              color: Colors.orange.shade300,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 6,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                              BorderRadius.circular(8),
                                            ),
                                          ),
                                          child: Text(
                                            context.tr('أورنج', 'Orange'),
                                            style: const TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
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
                                          (value == null ||
                                              value.trim().isEmpty)) {
                                        return context.trRead(
                                          'برجاء إدخال رقم محفظتك للتحقق',
                                          'Please enter your wallet number for verification',
                                        );
                                      }
                                      return null;
                                    },
                                  ),
                                  _buildReceiptUploadSection(),
                                  const SizedBox(height: 10),
                                  Text(
                                    context.tr(
                                      'سيتم وضع الإيصال في حالة «بانتظار مراجعة الأدمن» قبل التجهيز.',
                                      'Transfer will be placed in "Pending Admin Review" before packing.',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.bold,
                                      color: primaryNavy,
                                    ),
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
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          context.tr(
                                            'التحويل الفوري عبر InstaPay:',
                                            'Instant Transfer via InstaPay:',
                                          ),
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                            color: primaryNavy,
                                          ),
                                        ),
                                      ),
                                      InkWell(
                                        onTap: () => _copyToClipboard(
                                          finalPayableTotal.toStringAsFixed(0),
                                          isArabic ? 'المبلغ' : 'Amount',
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius:
                                            BorderRadius.circular(8),
                                            border: Border.all(
                                              color: primaryNavy.withValues(
                                                alpha: 0.3,
                                              ),
                                            ),
                                          ),
                                          child: Text(
                                            '${context.fmtNum(finalPayableTotal.toStringAsFixed(0))} ${context.currency}',
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                              color: primaryNavy,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  ElevatedButton.icon(
                                    onPressed: _handleInstaPayDirectTap,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: primaryNavy,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 12,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.bolt_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      activeInstaPayLink.isNotEmpty
                                          ? context.tr(
                                        'الدفع المباشر عبر تطبيق InstaPay',
                                        'Pay Directly via InstaPay App',
                                      )
                                          : context.tr(
                                        'نسخ عنوان الدفع (IPA) للتحويل',
                                        'Copy InstaPay IPA to Transfer',
                                      ),
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ),
                                  if (activeInstaQrUrl != null &&
                                      activeInstaQrUrl!.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    Center(
                                      child: Container(
                                        width: 150,
                                        height: 150,
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius:
                                          BorderRadius.circular(12),
                                          border: Border.all(
                                            color: Colors.grey.shade300,
                                          ),
                                        ),
                                        child: ClipRRect(
                                          borderRadius:
                                          BorderRadius.circular(12),
                                          child: Image.network(
                                            activeInstaQrUrl!,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: Colors.grey.shade200,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: SelectableText(
                                            activeInstaVpa,
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14.5,
                                              color: primaryNavy,
                                            ),
                                          ),
                                        ),
                                        TextButton.icon(
                                          onPressed: () => _copyToClipboard(
                                            activeInstaVpa,
                                            isArabic
                                                ? 'عنوان InstaPay'
                                                : 'InstaPay IPA',
                                          ),
                                          icon: Icon(
                                            Icons.copy_rounded,
                                            size: 16,
                                            color: brandOrange,
                                          ),
                                          label: Text(
                                            context.tr('نسخ', 'Copy'),
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                              color: primaryNavy,
                                            ),
                                          ),
                                        ),
                                      ],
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
                                      if (_selectedPaymentMethod ==
                                          'instapay' &&
                                          (value == null ||
                                              value.trim().isEmpty)) {
                                        return context.trRead(
                                          'برجاء إدخال رقم مرجع التحويل',
                                          'Please enter the transfer reference number',
                                        );
                                      }
                                      return null;
                                    },
                                  ),
                                  _buildReceiptUploadSection(),
                                  const SizedBox(height: 10),
                                  Text(
                                    context.tr(
                                      'سيتم وضع الإيصال في حالة «بانتظار مراجعة الأدمن» قبل التجهيز.',
                                      'Transfer will be placed in "Pending Admin Review" before packing.',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.bold,
                                      color: primaryNavy,
                                    ),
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
                      final bool isLoading = _isPlacingOnDemandOrder ||
                          _isUploadingReceipt ||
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
                            : () => _handleConfirmOrder(
                          cubit: cubit,
                          couponDiscount: couponDiscount,
                          usedCashbackAmount: usedCashbackAmount,
                          earnedCashbackAmount: earnedCashbackAmount,
                          effectiveShippingFee: effectiveShippingFee,
                          activeExtraSplitFee: activeExtraSplitFee,
                          finalPayableTotal: finalPayableTotal,
                        ),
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