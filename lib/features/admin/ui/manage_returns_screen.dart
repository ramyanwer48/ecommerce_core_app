import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/localization/locale_cubit.dart';
import '../logic/admin_returns_cubit.dart';
import '../logic/admin_returns_state.dart';
import '../data/repos/admin_returns_repo.dart';
import 'returns_log_screen.dart';

class ManageReturnsScreen extends StatelessWidget {
  const ManageReturnsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<AdminReturnsCubit>(
      create: (context) {
        final AdminReturnsCubit cubit = AdminReturnsCubit(AdminReturnsRepo());
        cubit.fetchPendingReturns();
        return cubit;
      },
      child: const ManageReturnsView(),
    );
  }
}

class ManageReturnsView extends StatefulWidget {
  const ManageReturnsView({super.key});

  @override
  State<ManageReturnsView> createState() => _ManageReturnsViewState();
}

class _ManageReturnsViewState extends State<ManageReturnsView> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = const Color(0xFFFF9F0A);
  final Color successGreen = const Color(0xFF10B981);

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  bool _isLoadingDialogOpen = false;

  double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim()) ?? 0.0;
  }

  int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim()) ?? 0;
  }

  double _roundMoney(double value) {
    if (!value.isFinite) return 0.0;
    return (value * 100).round() / 100.0;
  }

  String _formatCleanMoney(double value) {
    final double rounded = _roundMoney(value);
    if (rounded == rounded.toInt()) {
      return rounded.toInt().toString();
    }
    return rounded.toStringAsFixed(2);
  }

  void _disposeControllersSafely(List<TextEditingController> controllers) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in controllers) {
        try {
          controller.dispose();
        } catch (_) {}
      }
    });
  }

  void _dismissLoadingIfOpen(BuildContext context) {
    if (_isLoadingDialogOpen) {
      _isLoadingDialogOpen = false;
      final NavigatorState nav = Navigator.of(context, rootNavigator: true);
      if (nav.canPop()) {
        nav.pop();
      }
    }
  }

  ReturnsStringList _extractSerialNumbers(ReturnsJsonMap orderData) {
    final Object? raw = orderData['serialNumbers'];
    if (raw is! List) return const [];
    return raw
        .map((e) => e?.toString().trim() ?? '')
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// جلب مستند الطلب الأصلي لفحص السيريال والكاش باك والكوبون والعربون قبل قرار الأدمن
  Future<ReturnsJsonMap> _fetchOriginalOrderData(ReturnsJsonMap returnData) async {
    final String orderId = (returnData['orderId'] ?? '').toString().trim();
    if (orderId.isEmpty) return ReturnsJsonMap();

    try {
      final DocumentSnapshot stockSnap =
      await _firestore.collection('orders').doc(orderId).get();
      if (stockSnap.exists && stockSnap.data() is Map) {
        final ReturnsJsonMap data = ReturnsJsonMap.from(stockSnap.data() as Map);
        data['_isOnDemandDoc'] = false;
        return data;
      }

      final DocumentSnapshot odSnap =
      await _firestore.collection('on_demand_orders').doc(orderId).get();
      if (odSnap.exists && odSnap.data() is Map) {
        final ReturnsJsonMap data = ReturnsJsonMap.from(odSnap.data() as Map);
        data['_isOnDemandDoc'] = true;
        return data;
      }
    } catch (_) {}

    return ReturnsJsonMap();
  }

  /// Modal لاختيار منتج من المخزون (للاستبدال أو للدمج في مرتجع التوريد)
  Future<ReturnsJsonMap?> _openProductPickerModal({
    required BuildContext hostContext,
    required String title,
    bool requireInStock = true,
  }) async {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    String search = '';

    return showModalBottomSheet<ReturnsJsonMap>(
      context: hostContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Container(
              height: MediaQuery.of(ctx).size.height * 0.78,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: primaryNavy,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    onChanged: (val) =>
                        setSheetState(() => search = val.toLowerCase()),
                    decoration: InputDecoration(
                      hintText: isArabic
                          ? 'ابحث باسم المنتج...'
                          : 'Search product name...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: const Color(0xFFF4F7FB),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: _firestore.collection('products').snapshots(),
                      builder: (context, snapshot) {
                        if (!snapshot.hasData) {
                          return Center(
                            child: CircularProgressIndicator(color: brandOrange),
                          );
                        }
                        final List<ReturnsJsonMap> products = [];
                        for (final doc in snapshot.data!.docs) {
                          final Object? raw = doc.data();
                          if (raw is! Map) continue;
                          final ReturnsJsonMap data = ReturnsJsonMap.from(raw);
                          data['id'] = doc.id;
                          final int stock = _toInt(data['stockQuantity']);
                          if (requireInStock && stock <= 0) continue;
                          if (search.isNotEmpty) {
                            final String n =
                            (data['name'] ?? '').toString().toLowerCase();
                            if (!n.contains(search)) continue;
                          }
                          products.add(data);
                        }

                        if (products.isEmpty) {
                          return Center(
                            child: Text(
                              isArabic
                                  ? 'لا توجد منتجات مطابقة'
                                  : 'No matching products',
                              style: const TextStyle(fontFamily: 'Cairo'),
                            ),
                          );
                        }

                        return ListView.separated(
                          itemCount: products.length,
                          separatorBuilder: (_, _) =>
                          const Divider(height: 1, color: Color(0xFFEEEEEE)),
                          itemBuilder: (_, idx) {
                            final ReturnsJsonMap product = products[idx];
                            final int stock = _toInt(product['stockQuantity']);
                            final double sellPrice = _toDouble(product['price']);
                            return ListTile(
                              leading: CircleAvatar(
                                backgroundColor:
                                brandOrange.withValues(alpha: 0.12),
                                child: Icon(
                                  Icons.inventory_2_outlined,
                                  color: brandOrange,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                (product['name'] ?? '').toString(),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                ),
                              ),
                              subtitle: Text(
                                isArabic
                                    ? 'السعر: ${context.fmtNum(_formatCleanMoney(sellPrice))} $currency • المتاح: ${context.fmtNum(stock)}'
                                    : 'Price: ${_formatCleanMoney(sellPrice)} $currency • Stock: $stock',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.5,
                                ),
                              ),
                              onTap: () => Navigator.pop(ctx, product),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Modal لاختيار مورد (لتحميل RMA على المورد في حالة المرتجع التالف)
  Future<ReturnsJsonMap?> _openSupplierPickerModal({
    required BuildContext hostContext,
  }) async {
    final bool isArabic = context.isArabicRead;
    return showModalBottomSheet<ReturnsJsonMap>(
      context: hostContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          height: MediaQuery.of(ctx).size.height * 0.65,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                isArabic
                    ? 'اختر المورد لتحميل التالف (RMA)'
                    : 'Select Supplier for RMA Claim',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 15.5,
                  color: primaryNavy,
                ),
              ),
              const Divider(height: 18),
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: _firestore.collection('suppliers').snapshots(),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return Center(
                        child: CircularProgressIndicator(color: brandOrange),
                      );
                    }
                    final docs = snapshot.data!.docs;
                    if (docs.isEmpty) {
                      return Center(
                        child: Text(
                          isArabic
                              ? 'لا يوجد موردون مسجلون'
                              : 'No suppliers found',
                          style: const TextStyle(fontFamily: 'Cairo'),
                        ),
                      );
                    }
                    return ListView.builder(
                      itemCount: docs.length,
                      itemBuilder: (_, idx) {
                        final Object? raw = docs[idx].data();
                        final ReturnsJsonMap data =
                        raw is Map ? ReturnsJsonMap.from(raw) : ReturnsJsonMap();
                        data['id'] = docs[idx].id;
                        return ListTile(
                          leading: Icon(Icons.storefront_rounded, color: brandOrange),
                          title: Text(
                            (data['name'] ?? '').toString(),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onTap: () => Navigator.pop(ctx, data),
                        );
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

  /// Modal قرار الأدمن الشامل للـ 5 مسارات + مطابقة السيريال + تنبيه الكاش باك والكوبون
  Future<void> _openAdminReturnDecisionModal({
    required BuildContext hostContext,
    required String returnId,
    required ReturnsJsonMap returnData,
  }) async {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    final AdminReturnsCubit cubit = hostContext.read<AdminReturnsCubit>();

    // قراءة بيانات الطلب الأصلي أولاً
    bool fetchingDialogOpen = true;
    showDialog<void>(
      context: hostContext,
      barrierDismissible: false,
      builder: (_) => Center(child: CircularProgressIndicator(color: brandOrange)),
    );

    final ReturnsJsonMap originalOrder = await _fetchOriginalOrderData(returnData);

    if (fetchingDialogOpen && mounted) {
      fetchingDialogOpen = false;
      Navigator.of(hostContext, rootNavigator: true).pop();
    }
    if (!mounted) return;

    final bool isOnDemandSource = originalOrder['_isOnDemandDoc'] == true ||
        returnData['isOnDemandOrder'] == true;
    final ReturnsStringList recordedSerials = _extractSerialNumbers(originalOrder);
    final double orderEarnedCashback =
    _roundMoney(_toDouble(originalOrder['earnedCashback']));
    final bool orderCashbackCredited = originalOrder['cashbackCredited'] == true;
    final double orderDiscountAmount =
    _roundMoney(_toDouble(originalOrder['discountAmount']));
    final String orderCouponCode =
    (originalOrder['couponCode'] ?? '').toString().trim();
    final double orderDepositAmount =
    _roundMoney(_toDouble(originalOrder['depositAmount']));
    final double baseRefundAmount =
    _roundMoney(_toDouble(returnData['totalRefund']));

    // استخراج بيانات افتراضية لمسار مرتجع التوريد
    final Object? rawItemsObj =
        returnData['returnedItems'] ?? returnData['items'] ?? originalOrder['items'];
    String defaultOdProductName = '';
    int defaultOdQty = 1;
    double defaultOdUnitCost = 0.0;
    double defaultOdSellPrice = 0.0;
    if (rawItemsObj is List && rawItemsObj.isNotEmpty && rawItemsObj.first is Map) {
      final ReturnsJsonMap firstItem = ReturnsJsonMap.from(rawItemsObj.first as Map);
      defaultOdProductName =
          (firstItem['productName'] ?? firstItem['name'] ?? '').toString();
      defaultOdQty = _toInt(firstItem['returnQuantity'] ?? firstItem['quantity']);
      if (defaultOdQty <= 0) defaultOdQty = 1;
      defaultOdSellPrice = _toDouble(firstItem['unitPrice'] ?? firstItem['price']);
      final double itemTotalCost = _toDouble(firstItem['totalCost']);
      defaultOdUnitCost = itemTotalCost > 0
          ? _roundMoney(itemTotalCost / defaultOdQty)
          : _toDouble(
        firstItem['costPrice'] ??
            firstItem['wholesalePrice'] ??
            (defaultOdQty > 0
                ? _toDouble(originalOrder['totalWholesaleCost']) / defaultOdQty
                : 0.0),
      );
    }

    String selectedPath = isOnDemandSource
        ? AdminReturnsRepo.pathOnDemandReject
        : AdminReturnsRepo.pathGoodFifo;
    String selectedTreasury = 'cash_drawer';
    String damagedAction = 'damaged_expense'; // damaged_expense | supplier_rma
    String rmaSupplierId = '';
    String rmaSupplierName = '';

    ReturnsJsonMap? selectedExchangeProduct;
    bool exchangeReturnedIsGood = true;

    String rtsDepositAction = orderDepositAmount > 0 ? 'forfeit' : 'none';
    String onDemandAction = 'convert_to_stock'; // convert_to_stock | charge_supplier
    ReturnsJsonMap? targetStockProductForOd;

    bool serialMatchConfirmed = recordedSerials.isEmpty;
    bool applyCashbackClawback =
        orderCashbackCredited && orderEarnedCashback > 0;
    bool applyCouponClawback = false;

    final TextEditingController serialVerifyCtrl = TextEditingController();
    final TextEditingController cashbackClawbackCtrl = TextEditingController(
      text: (orderCashbackCredited && orderEarnedCashback > 0)
          ? _formatCleanMoney(orderEarnedCashback)
          : '0',
    );
    final TextEditingController couponClawbackCtrl = TextEditingController(
      text: orderDiscountAmount > 0 ? _formatCleanMoney(orderDiscountAmount) : '0',
    );
    final TextEditingController exchangeQtyCtrl =
    TextEditingController(text: '1');
    final TextEditingController exchangePriceCtrl =
    TextEditingController(text: '0');
    final TextEditingController rtsShippingLossCtrl = TextEditingController(
      text: _formatCleanMoney(
        _toDouble(
          originalOrder['actualShippingCost'] ??
              originalOrder['shippingFeeCharged'],
        ),
      ),
    );
    final TextEditingController odNameCtrl =
    TextEditingController(text: defaultOdProductName);
    final TextEditingController odQtyCtrl =
    TextEditingController(text: defaultOdQty.toString());
    final TextEditingController odCostCtrl = TextEditingController(
      text: defaultOdUnitCost > 0 ? _formatCleanMoney(defaultOdUnitCost) : '',
    );
    final TextEditingController odSellCtrl = TextEditingController(
      text: defaultOdSellPrice > 0 ? _formatCleanMoney(defaultOdSellPrice) : '',
    );

    final List<TextEditingController> allControllers = [
      serialVerifyCtrl,
      cashbackClawbackCtrl,
      couponClawbackCtrl,
      exchangeQtyCtrl,
      exchangePriceCtrl,
      rtsShippingLossCtrl,
      odNameCtrl,
      odQtyCtrl,
      odCostCtrl,
      odSellCtrl,
    ];

    String? inlineError;

    final ReturnsJsonMap? finalDecision =
    await showModalBottomSheet<ReturnsJsonMap>(
      context: hostContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final double couponClawbackVal = applyCouponClawback
                ? _roundMoney(_toDouble(couponClawbackCtrl.text))
                : 0.0;
            final double cashbackClawbackVal = applyCashbackClawback
                ? _roundMoney(_toDouble(cashbackClawbackCtrl.text))
                : 0.0;
            final double effectiveRefundBase = _roundMoney(
              (baseRefundAmount - couponClawbackVal)
                  .clamp(0.0, double.infinity)
                  .toDouble(),
            );

            final int exQty = _toInt(exchangeQtyCtrl.text);
            final double exUnitPrice = _toDouble(exchangePriceCtrl.text);
            final double exTotalSelling =
            _roundMoney((exQty > 0 ? exQty : 0) * exUnitPrice);
            final double exchangeDiff =
            _roundMoney(exTotalSelling - effectiveRefundBase);

            Widget pathOptionCard({
              required String value,
              required String titleAr,
              required String titleEn,
              required String subtitleAr,
              required String subtitleEn,
              required IconData icon,
            }) {
              final bool active = selectedPath == value;
              return InkWell(
                onTap: () => setModalState(() {
                  selectedPath = value;
                  inlineError = null;
                }),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: active
                        ? brandOrange.withValues(alpha: 0.12)
                        : const Color(0xFFF5F7FA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: active ? brandOrange : Colors.grey.shade300,
                      width: active ? 1.6 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        icon,
                        color: active ? brandOrange : primaryNavy,
                        size: 21,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isArabic ? titleAr : titleEn,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: primaryNavy,
                              ),
                            ),
                            Text(
                              isArabic ? subtitleAr : subtitleEn,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                color: Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        active
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: active ? brandOrange : Colors.grey,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              );
            }

            Widget smallChip({
              required String key,
              required String labelAr,
              required String labelEn,
              required String current,
              required ValueChanged<String> onSelect,
            }) {
              final bool active = current == key;
              return Expanded(
                child: InkWell(
                  onTap: () => onSelect(key),
                  borderRadius: BorderRadius.circular(9),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 4,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active ? primaryNavy : const Color(0xFFF4F7FB),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: active ? brandOrange : Colors.grey.shade300,
                      ),
                    ),
                    child: Text(
                      isArabic ? labelAr : labelEn,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: active ? Colors.white : primaryNavy,
                      ),
                    ),
                  ),
                ),
              );
            }

            return Directionality(
              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.92,
                ),
                padding: EdgeInsets.fromLTRB(
                  18,
                  14,
                  18,
                  MediaQuery.of(ctx).viewInsets.bottom + 18,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(Icons.gavel_rounded, color: brandOrange, size: 25),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isArabic
                                  ? 'قرار الأدمن للمرتجع (الـ 5 مسارات)'
                                  : 'Admin Return Decision (5 Paths)',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: primaryNavy,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 18),

                      // 1. بوابة مطابقة السيريال نمبر (عند وجود سيريال على الطلب الأصلي)
                      if (recordedSerials.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(11),
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: serialMatchConfirmed
                                ? Colors.green.shade50
                                : Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: serialMatchConfirmed
                                  ? Colors.green.shade400
                                  : brandOrange,
                              width: 1.3,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.qr_code_scanner_rounded,
                                    size: 19,
                                    color: primaryNavy,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      isArabic
                                          ? 'مطابقة السيريال نمبر للطلب الأصلي:'
                                          : 'Original Order Serial Verification:',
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
                              const SizedBox(height: 4),
                              Text(
                                recordedSerials.join('  •  '),
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12.5,
                                  color: Colors.teal.shade800,
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: serialVerifyCtrl,
                                onChanged: (val) {
                                  final String cleaned = val.trim();
                                  final bool matched = recordedSerials.any(
                                        (s) =>
                                    s.toLowerCase() == cleaned.toLowerCase(),
                                  );
                                  if (matched && !serialMatchConfirmed) {
                                    setModalState(
                                          () => serialMatchConfirmed = true,
                                    );
                                  }
                                },
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: InputDecoration(
                                  hintText: isArabic
                                      ? 'امسح أو اكتب سيريال القطعة المرتجعة للمطابقة...'
                                      : 'Enter returned item serial to match...',
                                  filled: true,
                                  fillColor: Colors.white,
                                  isDense: true,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                              CheckboxListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                activeColor: successGreen,
                                value: serialMatchConfirmed,
                                onChanged: (val) => setModalState(
                                      () => serialMatchConfirmed = val == true,
                                ),
                                title: Text(
                                  isArabic
                                      ? 'تم فحص ومطابقة السيريال نمبر فعلياً'
                                      : 'Verified serial number matches physically',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      // 2. تنبيه فوري باسترداد الكاش باك أو فرق الكوبون قبل رد الفلوس
                      if ((orderCashbackCredited && orderEarnedCashback > 0) ||
                          orderDiscountAmount > 0) ...[
                        Container(
                          padding: const EdgeInsets.all(11),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: Colors.red.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.red.shade300,
                              width: 1.2,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    color: Colors.red.shade700,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      isArabic
                                          ? 'تنبيه استرداد الكاش باك / الكوبون قبل رد المبلغ'
                                          : 'CashBack / Coupon Clawback Alert',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                        color: Colors.red.shade900,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (orderCashbackCredited &&
                                  orderEarnedCashback > 0) ...[
                                SwitchListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  activeThumbColor: Colors.red.shade700,
                                  value: applyCashbackClawback,
                                  onChanged: (v) => setModalState(
                                        () => applyCashbackClawback = v,
                                  ),
                                  title: Text(
                                    isArabic
                                        ? 'خصم كاش باك مُضاف للعميل (${context.fmtNum(_formatCleanMoney(orderEarnedCashback))} $currency)'
                                        : 'Clawback credited CashBack (${_formatCleanMoney(orderEarnedCashback)} $currency)',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                if (applyCashbackClawback)
                                  TextField(
                                    controller: cashbackClawbackCtrl,
                                    keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    inputFormatters: [_decimalFormatter],
                                    onChanged: (_) => setModalState(() {}),
                                    decoration: InputDecoration(
                                      labelText: isArabic
                                          ? 'قيمة الكاش باك المسترد من المحفظة'
                                          : 'CashBack Clawback Amount',
                                      isDense: true,
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                  ),
                              ],
                              if (orderDiscountAmount > 0) ...[
                                SwitchListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  activeThumbColor: Colors.red.shade700,
                                  value: applyCouponClawback,
                                  onChanged: (v) => setModalState(
                                        () => applyCouponClawback = v,
                                  ),
                                  title: Text(
                                    isArabic
                                        ? 'استرداد فرق كوبون/خصم (${orderCouponCode.isNotEmpty ? '$orderCouponCode - ' : ''}${context.fmtNum(_formatCleanMoney(orderDiscountAmount))} $currency)'
                                        : 'Deduct coupon/discount difference (${_formatCleanMoney(orderDiscountAmount)} $currency)',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                if (applyCouponClawback)
                                  TextField(
                                    controller: couponClawbackCtrl,
                                    keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    inputFormatters: [_decimalFormatter],
                                    onChanged: (_) => setModalState(() {}),
                                    decoration: InputDecoration(
                                      labelText: isArabic
                                          ? 'فرق الكوبون المخصوم من الاسترداد'
                                          : 'Coupon Diff Deducted',
                                      isDense: true,
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ],

                      // 3. اختيار أحد المسارات الخمسة
                      Text(
                        isArabic
                            ? 'اختر مسار المعالجة المحاسبية والمخزنية:'
                            : 'Select Accounting & Inventory Resolution Path:',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: primaryNavy,
                        ),
                      ),
                      const SizedBox(height: 8),

                      pathOptionCard(
                        value: AdminReturnsRepo.pathGoodFifo,
                        titleAr: '1) مرتجع سليم (إرجاع FIFO)',
                        titleEn: '1) Good Return (FIFO Restock)',
                        subtitleAr: 'يرجع للمخزون القابل للبيع بنفس تكلفته الأصلية',
                        subtitleEn: 'Returns to sellable stock at original FIFO cost',
                        icon: Icons.inventory_2_rounded,
                      ),
                      pathOptionCard(
                        value: AdminReturnsRepo.pathDamaged,
                        titleAr: '2) مرتجع تالف / عيب',
                        titleEn: '2) Damaged / Defective Return',
                        subtitleAr:
                        'خارج المخزون القابل للبيع ← تحميل RMA على المورد أو مصروف توالف',
                        subtitleEn: 'Excluded from sellable stock (Supplier RMA or Loss)',
                        icon: Icons.broken_image_outlined,
                      ),
                      pathOptionCard(
                        value: AdminReturnsRepo.pathExchange,
                        titleAr: '3) استبدال بمنتج بديل + فرق السعر',
                        titleEn: '3) Exchange + Net Price Difference',
                        subtitleAr:
                        'إرجاع المرتجع وخصم البديل FIFO وحساب تحصيل/رد الفرق',
                        subtitleEn: 'Restock/scrap old, deduct new FIFO & settle diff',
                        icon: Icons.swap_horiz_rounded,
                      ),
                      pathOptionCard(
                        value: AdminReturnsRepo.pathRts,
                        titleAr: '4) رفض استلام (RTS)',
                        titleEn: '4) Refused Delivery (RTS)',
                        subtitleAr:
                        'إرجاع للمخزون + قيد خسائر الشحن + قرار الأدمن في العربون',
                        subtitleEn: 'Restock + shipping loss + deposit decision',
                        icon: Icons.local_shipping_outlined,
                      ),
                      pathOptionCard(
                        value: AdminReturnsRepo.pathOnDemandReject,
                        titleAr: '5) مرتجع توريد رفضه المورد',
                        titleEn: '5) Supplier-Rejected On-Demand Return',
                        subtitleAr:
                        'تحويله رسمياً لدفعة مخزون FIFO بتكلفته الفعلية أو خصمه من المورد',
                        subtitleEn: 'Convert to owned FIFO batch or charge supplier',
                        icon: Icons.transform_rounded,
                      ),

                      // 4. تفاصيل المسار المختار ديناميكياً
                      if (selectedPath == AdminReturnsRepo.pathDamaged) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            smallChip(
                              key: 'damaged_expense',
                              labelAr: 'مصروف توالف',
                              labelEn: 'Damaged Expense',
                              current: damagedAction,
                              onSelect: (v) =>
                                  setModalState(() => damagedAction = v),
                            ),
                            const SizedBox(width: 8),
                            smallChip(
                              key: 'supplier_rma',
                              labelAr: 'تحميل على المورد RMA',
                              labelEn: 'Supplier RMA',
                              current: damagedAction,
                              onSelect: (v) =>
                                  setModalState(() => damagedAction = v),
                            ),
                          ],
                        ),
                        if (damagedAction == 'supplier_rma') ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () async {
                              final ReturnsJsonMap? picked =
                              await _openSupplierPickerModal(
                                hostContext: ctx,
                              );
                              if (picked != null && ctx.mounted) {
                                setModalState(() {
                                  rmaSupplierId =
                                      (picked['id'] ?? '').toString();
                                  rmaSupplierName =
                                      (picked['name'] ?? '').toString();
                                });
                              }
                            },
                            icon: Icon(Icons.storefront_rounded, color: brandOrange),
                            label: Text(
                              rmaSupplierName.isNotEmpty
                                  ? (isArabic
                                  ? 'المورد المختار: $rmaSupplierName'
                                  : 'Supplier: $rmaSupplierName')
                                  : (isArabic
                                  ? 'اختر المورد لتحميل الـ RMA'
                                  : 'Select RMA Supplier'),
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                color: primaryNavy,
                              ),
                            ),
                          ),
                        ],
                      ],

                      if (selectedPath == AdminReturnsRepo.pathExchange) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final ReturnsJsonMap? picked =
                            await _openProductPickerModal(
                              hostContext: ctx,
                              title: isArabic
                                  ? 'اختر المنتج البديل من المخزون'
                                  : 'Select Replacement Product',
                              requireInStock: true,
                            );
                            if (picked != null && ctx.mounted) {
                              setModalState(() {
                                selectedExchangeProduct = picked;
                                exchangePriceCtrl.text = _formatCleanMoney(
                                  _toDouble(picked['price']),
                                );
                              });
                            }
                          },
                          icon: Icon(Icons.inventory_2_outlined, color: brandOrange),
                          label: Text(
                            selectedExchangeProduct != null
                                ? (selectedExchangeProduct!['name'] ?? '').toString()
                                : (isArabic
                                ? 'اختيار المنتج البديل من المخزون *'
                                : 'Pick Replacement Product *'),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              color: primaryNavy,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: exchangeQtyCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                onChanged: (_) => setModalState(() {}),
                                decoration: InputDecoration(
                                  labelText: isArabic ? 'كمية البديل' : 'Qty',
                                  filled: true,
                                  fillColor: const Color(0xFFF5F7FA),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: exchangePriceCtrl,
                                keyboardType:
                                const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                inputFormatters: [_decimalFormatter],
                                onChanged: (_) => setModalState(() {}),
                                decoration: InputDecoration(
                                  labelText: isArabic
                                      ? 'سعر القطعة البديلة'
                                      : 'Unit Price',
                                  filled: true,
                                  fillColor: const Color(0xFFF5F7FA),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          activeThumbColor: brandOrange,
                          value: exchangeReturnedIsGood,
                          onChanged: (v) =>
                              setModalState(() => exchangeReturnedIsGood = v),
                          title: Text(
                            isArabic
                                ? 'المنتج المرتجع سليم (يعود للمخزون FIFO)'
                                : 'Returned item is good (Restock FIFO)',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF4F7FB),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                exchangeDiff > 0
                                    ? (isArabic
                                    ? 'فرق مطلوب تحصيله من العميل:'
                                    : 'Collect from Customer:')
                                    : (exchangeDiff < 0
                                    ? (isArabic
                                    ? 'فرق يُرد للعميل:'
                                    : 'Refund Diff to Customer:')
                                    : (isArabic
                                    ? 'صافي فرق السعر:'
                                    : 'Net Difference:')),
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5,
                                  color: primaryNavy,
                                ),
                              ),
                              Text(
                                '${context.fmtNum(_formatCleanMoney(exchangeDiff.abs()))} $currency',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15,
                                  color: exchangeDiff >= 0
                                      ? Colors.green.shade700
                                      : Colors.red.shade700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      if (selectedPath == AdminReturnsRepo.pathRts) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: rtsShippingLossCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [_decimalFormatter],
                          decoration: InputDecoration(
                            labelText: isArabic
                                ? 'خسارة الشحن / المندوب (RTS)'
                                : 'RTS Shipping / Runner Loss',
                            prefixIcon: const Icon(Icons.local_shipping_outlined),
                            filled: true,
                            fillColor: const Color(0xFFF5F7FA),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                        if (orderDepositAmount > 0) ...[
                          const SizedBox(height: 8),
                          Text(
                            isArabic
                                ? 'قرار الأدمن في العربون (${context.fmtNum(_formatCleanMoney(orderDepositAmount))} $currency):'
                                : 'Deposit Decision (${_formatCleanMoney(orderDepositAmount)} $currency):',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: primaryNavy,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              smallChip(
                                key: 'forfeit',
                                labelAr: 'مصادرة للشحن',
                                labelEn: 'Forfeit',
                                current: rtsDepositAction,
                                onSelect: (v) =>
                                    setModalState(() => rtsDepositAction = v),
                              ),
                              const SizedBox(width: 6),
                              smallChip(
                                key: 'refund',
                                labelAr: 'رد للعميل',
                                labelEn: 'Refund',
                                current: rtsDepositAction,
                                onSelect: (v) =>
                                    setModalState(() => rtsDepositAction = v),
                              ),
                              const SizedBox(width: 6),
                              smallChip(
                                key: 'none',
                                labelAr: 'تركه معلقاً',
                                labelEn: 'Hold',
                                current: rtsDepositAction,
                                onSelect: (v) =>
                                    setModalState(() => rtsDepositAction = v),
                              ),
                            ],
                          ),
                        ],
                      ],

                      if (selectedPath == AdminReturnsRepo.pathOnDemandReject) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            smallChip(
                              key: 'convert_to_stock',
                              labelAr: 'تحويل لمخزون FIFO',
                              labelEn: 'Convert to FIFO',
                              current: onDemandAction,
                              onSelect: (v) =>
                                  setModalState(() => onDemandAction = v),
                            ),
                            const SizedBox(width: 8),
                            smallChip(
                              key: 'charge_supplier',
                              labelAr: 'خصم من المورد',
                              labelEn: 'Charge Supplier',
                              current: onDemandAction,
                              onSelect: (v) =>
                                  setModalState(() => onDemandAction = v),
                            ),
                          ],
                        ),
                        if (onDemandAction == 'convert_to_stock') ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () async {
                              final ReturnsJsonMap? picked =
                              await _openProductPickerModal(
                                hostContext: ctx,
                                title: isArabic
                                    ? 'دمج في منتج موجود (اختياري)'
                                    : 'Merge into Existing Product (Optional)',
                                requireInStock: false,
                              );
                              if (picked != null && ctx.mounted) {
                                setModalState(() {
                                  targetStockProductForOd = picked;
                                  odNameCtrl.text =
                                      (picked['name'] ?? '').toString();
                                });
                              }
                            },
                            icon: Icon(Icons.merge_type_rounded, color: brandOrange),
                            label: Text(
                              targetStockProductForOd != null
                                  ? (isArabic
                                  ? 'دمج في: ${targetStockProductForOd!['name']}'
                                  : 'Merge into: ${targetStockProductForOd!['name']}')
                                  : (isArabic
                                  ? 'إضافة كمنتج مخزون جديد (أو اضغط للدمج)'
                                  : 'New Stock Item (Tap to merge)'),
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: primaryNavy,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: odNameCtrl,
                            decoration: InputDecoration(
                              labelText: isArabic ? 'اسم المنتج بالمخزون' : 'Name',
                              filled: true,
                              fillColor: const Color(0xFFF5F7FA),
                              isDense: true,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: odQtyCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  decoration: InputDecoration(
                                    labelText: isArabic ? 'الكمية' : 'Qty',
                                    filled: true,
                                    fillColor: const Color(0xFFF5F7FA),
                                    isDense: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: TextField(
                                  controller: odCostCtrl,
                                  keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  inputFormatters: [_decimalFormatter],
                                  decoration: InputDecoration(
                                    labelText: isArabic ? 'التكلفة الفعلية' : 'Cost',
                                    filled: true,
                                    fillColor: const Color(0xFFF5F7FA),
                                    isDense: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: TextField(
                                  controller: odSellCtrl,
                                  keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  inputFormatters: [_decimalFormatter],
                                  decoration: InputDecoration(
                                    labelText: isArabic ? 'سعر البيع' : 'Sell',
                                    filled: true,
                                    fillColor: const Color(0xFFF5F7FA),
                                    isDense: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],

                      // 5. اختيار الخزينة للرد / التحصيل
                      const SizedBox(height: 12),
                      Text(
                        isArabic
                            ? 'حساب الخزينة للتسوية المالية:'
                            : 'Treasury Account for Financial Settlement:',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          color: primaryNavy,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          smallChip(
                            key: 'cash_drawer',
                            labelAr: 'كاش الدرج',
                            labelEn: 'Cash',
                            current: selectedTreasury,
                            onSelect: (v) =>
                                setModalState(() => selectedTreasury = v),
                          ),
                          const SizedBox(width: 6),
                          smallChip(
                            key: 'bank_instapay',
                            labelAr: 'بنك / إنستا',
                            labelEn: 'Bank/Insta',
                            current: selectedTreasury,
                            onSelect: (v) =>
                                setModalState(() => selectedTreasury = v),
                          ),
                          const SizedBox(width: 6),
                          smallChip(
                            key: 'e_wallet',
                            labelAr: 'محفظة',
                            labelEn: 'Wallet',
                            current: selectedTreasury,
                            onSelect: (v) =>
                                setModalState(() => selectedTreasury = v),
                          ),
                        ],
                      ),

                      if (inlineError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          inlineError!,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade700,
                          ),
                        ),
                      ],

                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(ctx),
                              style: OutlinedButton.styleFrom(
                                padding:
                                const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                isArabic ? 'تراجع' : 'Cancel',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              onPressed: () {
                                if (recordedSerials.isNotEmpty &&
                                    !serialMatchConfirmed) {
                                  setModalState(() {
                                    inlineError = isArabic
                                        ? 'يرجى فحص ومطابقة السيريال نمبر أولاً قبل الاعتماد.'
                                        : 'Please verify serial number match first.';
                                  });
                                  return;
                                }

                                if (selectedPath ==
                                    AdminReturnsRepo.pathExchange &&
                                    selectedExchangeProduct == null) {
                                  setModalState(() {
                                    inlineError = isArabic
                                        ? 'اختر المنتج البديل من المخزون أولاً.'
                                        : 'Select a replacement product first.';
                                  });
                                  return;
                                }

                                if (selectedPath ==
                                    AdminReturnsRepo.pathOnDemandReject &&
                                    onDemandAction == 'convert_to_stock' &&
                                    _toDouble(odCostCtrl.text) <= 0) {
                                  setModalState(() {
                                    inlineError = isArabic
                                        ? 'أدخل التكلفة الفعلية للقطعة قبل تحويلها لمخزون FIFO.'
                                        : 'Enter actual unit cost before converting to FIFO stock.';
                                  });
                                  return;
                                }

                                final ReturnsStringList verifiedSerialsList = [];
                                if (serialVerifyCtrl.text.trim().isNotEmpty) {
                                  verifiedSerialsList
                                      .add(serialVerifyCtrl.text.trim());
                                } else if (serialMatchConfirmed &&
                                    recordedSerials.isNotEmpty) {
                                  verifiedSerialsList.addAll(recordedSerials);
                                }

                                final ReturnsJsonMap payload =
                                ReturnsJsonMap.from(returnData);
                                payload['resolutionType'] = selectedPath;
                                payload['treasuryAccount'] = selectedTreasury;
                                payload['verifiedSerialNumbers'] =
                                    verifiedSerialsList;
                                payload['cashbackClawbackAmount'] =
                                    cashbackClawbackVal;
                                payload['couponClawbackAmount'] =
                                    couponClawbackVal;
                                payload['damagedAction'] = damagedAction;
                                payload['rmaSupplierId'] = rmaSupplierId;
                                payload['rmaSupplierName'] = rmaSupplierName;
                                payload['exchangeProductId'] =
                                    (selectedExchangeProduct?['id'] ?? '')
                                        .toString();
                                payload['exchangeProductName'] =
                                    (selectedExchangeProduct?['name'] ?? '')
                                        .toString();
                                payload['exchangeQuantity'] =
                                exQty > 0 ? exQty : 1;
                                payload['exchangeUnitPrice'] = exUnitPrice;
                                payload['exchangeReturnedIsGood'] =
                                    exchangeReturnedIsGood;
                                payload['rtsShippingLoss'] =
                                    _toDouble(rtsShippingLossCtrl.text);
                                payload['rtsDepositAction'] = rtsDepositAction;
                                payload['onDemandAction'] = onDemandAction;
                                payload['targetStockProductId'] =
                                    (targetStockProductForOd?['id'] ?? '')
                                        .toString();
                                payload['odConvertProductName'] =
                                    odNameCtrl.text.trim();
                                payload['odConvertQuantity'] =
                                _toInt(odQtyCtrl.text) > 0
                                    ? _toInt(odQtyCtrl.text)
                                    : 1;
                                payload['odConvertUnitCost'] =
                                    _toDouble(odCostCtrl.text);
                                payload['odConvertSellingPrice'] =
                                    _toDouble(odSellCtrl.text);
                                payload['isOnDemandOrder'] = isOnDemandSource;

                                Navigator.pop(ctx, payload);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: successGreen,
                                foregroundColor: Colors.white,
                                padding:
                                const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(Icons.check_circle_rounded),
                              label: Text(
                                isArabic
                                    ? 'تنفيذ واعتماد القرار'
                                    : 'Execute & Approve',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    _disposeControllersSafely(allControllers);

    if (finalDecision != null && mounted) {
      HapticFeedback.heavyImpact();
      cubit.approveRequest(returnId, finalDecision);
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
            context.tr('إدارة المرتجعات والاستبدال', 'Returns & Exchanges'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontFamily: 'Cairo',
              fontSize: 17,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
          automaticallyImplyLeading: false,
          leading: !isArabic
              ? IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new,
              color: Colors.white,
              size: 22,
            ),
            onPressed: () => Navigator.pop(context),
          )
              : null,
          actions: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: TextButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const ReturnsLogScreen(),
                    ),
                  );
                },
                style: TextButton.styleFrom(
                  backgroundColor: Colors.orange.withValues(alpha: 0.15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 0,
                  ),
                ),
                icon: const Icon(
                  Icons.archive_rounded,
                  color: Colors.orangeAccent,
                  size: 20,
                ),
                label: Text(
                  context.tr('الأرشيف', 'Archive'),
                  style: const TextStyle(
                    color: Colors.orangeAccent,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    fontSize: 13,
                  ),
                ),
              ),
            ),
            if (isArabic) ...[
              const SizedBox(width: 4),
              Directionality(
                textDirection: TextDirection.ltr,
                child: IconButton(
                  icon: const Icon(
                    Icons.arrow_back_ios_new,
                    color: Colors.white,
                    size: 22,
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ],
            const SizedBox(width: 8),
          ],
        ),
        body: BlocConsumer<AdminReturnsCubit, AdminReturnsState>(
          listener: (context, state) {
            if (state is AdminReturnsActionLoading) {
              if (!_isLoadingDialogOpen && mounted) {
                _isLoadingDialogOpen = true;
                showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (ctx) => Center(
                    child: CircularProgressIndicator(color: brandOrange),
                  ),
                );
              }
            } else if (state is AdminReturnsActionSuccess) {
              _dismissLoadingIfOpen(context);
              if (mounted) {
                _showSuccessModal(context, state.message);
              }
            } else if (state is AdminReturnsError) {
              _dismissLoadingIfOpen(context);
              if (mounted) {
                _showErrorModal(context, state.error);
              }
            }
          },
          buildWhen: (previous, current) =>
          current is AdminReturnsLoading || current is AdminReturnsLoaded,
          builder: (context, state) {
            if (state is AdminReturnsLoading) {
              return Center(
                child: CircularProgressIndicator(color: brandOrange),
              );
            }

            if (state is AdminReturnsLoaded) {
              final ReturnsDynamicList returns =
              ReturnsDynamicList.from(state.pendingReturns);

              if (returns.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.assignment_turned_in_rounded,
                        size: 80,
                        color: Colors.grey.shade300,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        context.tr(
                          'لا توجد طلبات مرتجعات معلقة',
                          'No pending return requests',
                        ),
                        style: TextStyle(
                          fontSize: 18,
                          color: Colors.grey.shade600,
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                );
              }

              return ListView.builder(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: returns.length,
                itemBuilder: (context, index) {
                  final ReturnsJsonMap returnData =
                  ReturnsJsonMap.from(returns[index] as Map);
                  return _buildReturnCard(context, returnData);
                },
              );
            }

            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  Widget _buildReturnCard(BuildContext context, ReturnsJsonMap returnData) {
    final bool isArabic = context.isArabic;
    final String returnId = returnData['id']?.toString() ?? '';
    final String orderId = returnData['orderId']?.toString() ?? '';
    final String orderNumber = returnData['orderNumber']?.toString() ??
        context.tr('غير متوفر', 'N/A');
    final double totalRefund = _toDouble(returnData['totalRefund']);
    final String reason = returnData['reason']?.toString() ??
        context.tr('لم يتم تحديد سبب', 'No reason specified');
    final bool isPartial = returnData['isPartial'] == true;

    String formattedDate = '';
    if (returnData['requestDate'] is Timestamp) {
      final DateTime date = (returnData['requestDate'] as Timestamp).toDate();
      final String rawDate =
          '\u200E${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
      formattedDate = context.fmtNum(rawDate);
    }

    final Object? rawItems =
        returnData['returnedItems'] ?? returnData['items'];
    final ReturnsDynamicList items =
    rawItems is List ? ReturnsDynamicList.from(rawItems) : [];

    String productsSummary = context.tr('منتجات غير محددة', 'Unspecified items');
    if (items.isNotEmpty && items.first is Map) {
      final Map first = items.first as Map;
      final String firstName =
      (first['name'] ?? first['productName'] ?? context.tr('صنف', 'Item'))
          .toString();
      productsSummary = items.length > 1
          ? '$firstName${isArabic ? ' + ${context.fmtNum(items.length - 1)} منتج آخر' : ' + ${items.length - 1} more'}'
          : firstName;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: brandOrange, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isPartial
                        ? context.tr('مرتجع جزئي', 'Partial Return')
                        : context.tr('طلب مرتجع', 'Return Request'),
                    style: TextStyle(
                      color: Colors.orange.shade800,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      fontFamily: 'Cairo',
                    ),
                  ),
                ),
                Text(
                  formattedDate,
                  style: const TextStyle(
                    color: Colors.black54,
                    fontSize: 13,
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                  textDirection: TextDirection.ltr,
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(
                height: 1,
                thickness: 1,
                color: Color(0xFFEEEEEE),
              ),
            ),
            _buildInfoRow(
              context.tr('رقم الطلب الأصلي:', 'Original Order #:'),
              orderNumber,
              Icons.receipt_long_rounded,
            ),
            const SizedBox(height: 12),
            _buildInfoRow(
              context.tr('المنتجات المرتجعة:', 'Returned Items:'),
              productsSummary,
              Icons.shopping_bag_outlined,
            ),
            const SizedBox(height: 12),
            _buildInfoRow(
              context.tr('سبب الإرجاع:', 'Return Reason:'),
              reason,
              Icons.help_outline_rounded,
              isMultiLine: true,
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(
                height: 1,
                thickness: 1,
                color: Color(0xFFEEEEEE),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.tr('المبلغ المسترد:', 'Refund Amount:'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Colors.black87,
                  ),
                ),
                Text(
                  '${context.fmtNum(totalRefund.toStringAsFixed(2))} ${isArabic ? 'ج.م' : 'EGP'}',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    color: Colors.red.shade700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      _openAdminReturnDecisionModal(
                        hostContext: context,
                        returnId: returnId,
                        returnData: returnData,
                      );
                    },
                    icon: const Icon(
                      Icons.gavel_rounded,
                      color: Colors.white,
                      size: 19,
                    ),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        context.tr('قرار الأدمن (5 مسارات)', 'Admin Decision'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade600,
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 8,
                      ),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      _showRejectConfirmation(
                        context: context,
                        onConfirm: () => context
                            .read<AdminReturnsCubit>()
                            .rejectRequest(returnId, orderId),
                      );
                    },
                    icon: const Icon(
                      Icons.cancel_outlined,
                      color: Colors.redAccent,
                      size: 20,
                    ),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        context.tr('رفض الطلب', 'Reject Request'),
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade50,
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 8,
                      ),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: Colors.red.shade200),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(
      String title,
      String value,
      IconData icon, {
        bool isMultiLine = false,
      }) {
    return Row(
      crossAxisAlignment:
      isMultiLine ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Icon(icon, size: 18, color: primaryNavy),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 13,
            color: Colors.black54,
            fontWeight: FontWeight.bold,
            fontFamily: 'Cairo',
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              color: Colors.black87,
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
            ),
            maxLines: isMultiLine ? 3 : 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  void _showRejectConfirmation({
    required BuildContext context,
    required VoidCallback onConfirm,
  }) {
    final bool isArabic = context.isArabicRead;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.red,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  isArabic ? 'رفض المرتجع' : 'Reject Return',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            isArabic
                ? 'هل أنت متأكد من رفض هذا الطلب؟ لن يتم استرداد أي مبالغ.'
                : 'Are you sure you want to reject this request? No amount will be refunded.',
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 14,
              height: 1.5,
            ),
          ),
          actionsPadding: const EdgeInsets.only(
            bottom: 16,
            left: 16,
            right: 16,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                isArabic ? 'تراجع' : 'Cancel',
                style: const TextStyle(
                  color: Colors.grey,
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                HapticFeedback.heavyImpact();
                Navigator.pop(dialogContext);
                onConfirm();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
              ),
              child: Text(
                isArabic ? 'تأكيد الرفض' : 'Confirm Rejection',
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
    );
  }

  void _showSuccessModal(BuildContext context, String message) {
    final bool isArabic = context.isArabicRead;
    showDialog<void>(
      context: context,
      builder: (successContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_circle_rounded,
                    color: Colors.green,
                    size: 48,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isArabic ? 'تمت العملية بنجاح' : 'Operation Successful',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    fontSize: 20,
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
                    onPressed: () => Navigator.pop(successContext),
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

  void _showErrorModal(BuildContext context, String error) {
    final bool isArabic = context.isArabicRead;
    showDialog<void>(
      context: context,
      builder: (errorContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(Icons.error_outline, color: Colors.redAccent),
              const SizedBox(width: 8),
              Text(
                isArabic ? 'تنبيه' : 'Notice',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
            ],
          ),
          content: Text(
            error,
            style: const TextStyle(fontFamily: 'Cairo', height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(errorContext),
              child: Text(
                isArabic ? 'حسناً' : 'OK',
                style: TextStyle(
                  color: primaryNavy,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}