import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../on_demand/data/models/on_demand_config_model.dart';

typedef PosJsonMap = Map<String, dynamic>;
typedef PosStringList = List<String>;
typedef PosDynamicList = List<dynamic>;

class PosScreen extends StatefulWidget {
  const PosScreen({super.key});

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;
  final Color successGreen = const Color(0xFF10B981);

  String _customerName = 'عميل نقدي (الشركة)';
  String _customerId = 'CASH_CUSTOMER';
  String _searchQuery = '';
  bool _isLoading = false;

  final List<PosJsonMap> _cartItems = [];
  final PosStringList _enteredSerialNumbers = [];
  final double _discount = 0.0;

  double _serialRequiredThresholdEgp =
      OnDemandConfigModel.defaults().serialRequiredThresholdEgp;

  @override
  void initState() {
    super.initState();
    _loadSerialThresholdConfig();
  }

  Future<void> _loadSerialThresholdConfig() async {
    try {
      final DocumentSnapshot doc = await _firestore
          .collection('on_demand_settings')
          .doc('main_config')
          .get();
      if (!mounted || !doc.exists || doc.data() is! Map) return;
      final OnDemandConfigModel config = OnDemandConfigModel.fromJson(
        PosJsonMap.from(doc.data() as Map),
      );
      setState(() {
        _serialRequiredThresholdEgp = config.serialRequiredThresholdEgp;
      });
    } catch (_) {}
  }

  double _roundMoney(double value) {
    if (!value.isFinite) return 0.0;
    return (value * 100).round() / 100.0;
  }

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

  void _disposeControllersSafely(List<TextEditingController> controllers) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in controllers) {
        try {
          controller.dispose();
        } catch (_) {}
      }
    });
  }

  void _disposeNotifiersSafely(List<ChangeNotifier> notifiers) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final notifier in notifiers) {
        try {
          notifier.dispose();
        } catch (_) {}
      }
    });
  }

  double get _subtotal => _roundMoney(
    _cartItems.fold<double>(
      0.0,
          (sum, item) =>
      sum + (_toDouble(item['price']) * _toInt(item['qty'])),
    ),
  );

  double get _total => _roundMoney(
    (_subtotal - _discount).clamp(0.0, double.infinity).toDouble(),
  );

  bool get _cartRequiresSerial {
    if (_serialRequiredThresholdEgp <= 0) return false;
    return _cartItems.any(
          (item) => _toDouble(item['price']) >= _serialRequiredThresholdEgp,
    );
  }

  PosStringList _buildRequiredSerialSlotLabels(bool isArabic) {
    final PosStringList labels = [];
    for (final item in _cartItems) {
      final double price = _toDouble(item['price']);
      if (_serialRequiredThresholdEgp > 0 &&
          price < _serialRequiredThresholdEgp &&
          _cartRequiresSerial) {
        continue;
      }
      final String nameAr = (item['name'] ?? '').toString();
      final String nameEn = (item['nameEn'] ?? '').toString();
      final String displayName =
      isArabic ? nameAr : (nameEn.isNotEmpty ? nameEn : nameAr);
      final int qty = _toInt(item['qty']);
      final int units = qty > 0 ? qty : 1;
      for (int i = 0; i < units && labels.length < 20; i++) {
        labels.add(units > 1 ? '$displayName (#${i + 1})' : displayName);
      }
    }
    if (labels.isEmpty) {
      labels.add(isArabic ? 'السيريال نمبر للفاتورة' : 'Invoice Serial Number');
    }
    return labels;
  }

  String _treasuryLabelFromKey(String key, bool isArabic) {
    switch (key) {
      case 'bank_instapay':
        return isArabic ? 'حساب إنستا باي / البنك' : 'Bank / InstaPay';
      case 'e_wallet':
        return isArabic ? 'المحفظة الإلكترونية' : 'E-Wallet';
      default:
        return isArabic ? 'الخزينة (كاش)' : 'Cash Drawer';
    }
  }

  String _getDisplayCustomerName(bool isArabic) {
    if (_customerId == 'CASH_CUSTOMER') {
      return isArabic ? 'عميل نقدي (الشركة)' : 'Cash Customer (Walk-in)';
    }
    return _customerName;
  }

  void _showCustomSnackBar(String message, bool isError) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isError ? Icons.warning_rounded : Icons.check_circle_rounded,
              color: isError ? Colors.redAccent : brandOrange,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: primaryNavy,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: isError ? Colors.redAccent : brandOrange,
            width: 1.5,
          ),
        ),
        margin: const EdgeInsets.only(bottom: 20, left: 20, right: 20),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _startNewInvoice() {
    setState(() {
      _cartItems.clear();
      _enteredSerialNumbers.clear();
      _customerName = 'عميل نقدي (الشركة)';
      _customerId = 'CASH_CUSTOMER';
    });
  }

  void _addToCart(DocumentSnapshot doc) {
    final bool isArabic = context.isArabicRead;
    final Object? raw = doc.data();
    if (raw is! Map) return;
    final PosJsonMap data = PosJsonMap.from(raw);
    final String id = doc.id;
    final String name = (data['name'] ?? 'منتج').toString();
    final String nameEn = (data['nameEn'] ?? '').toString().trim();
    final double price = _toDouble(data['price']);
    final double cost = _toDouble(data['costPrice']);
    final int stock = _toInt(data['stockQuantity']);

    if (stock <= 0) {
      _showCustomSnackBar(
        isArabic ? 'المنتج غير متوفر بالمخزن!' : 'Product is out of stock!',
        true,
      );
      return;
    }

    setState(() {
      final int index = _cartItems.indexWhere((item) => item['id'] == id);
      if (index >= 0) {
        final int currentQty = _toInt(_cartItems[index]['qty']);
        if (currentQty < stock) {
          _cartItems[index]['qty'] = currentQty + 1;
        } else {
          _showCustomSnackBar(
            isArabic
                ? 'الكمية تتجاوز رصيد المخزن!'
                : 'Quantity exceeds available stock!',
            true,
          );
        }
      } else {
        _cartItems.add({
          'id': id,
          'name': name,
          'nameEn': nameEn,
          'price': price,
          'cost': cost,
          'qty': 1,
          'stock': stock,
        });
      }
    });
  }

  void _showCreditAlert(BuildContext hostContext) {
    final bool isArabic = context.isArabicRead;
    showDialog<void>(
      context: hostContext,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: brandOrange, width: 2),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: primaryNavy.withValues(alpha: 0.05),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.warning_amber_rounded,
                    color: brandOrange,
                    size: 45,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isArabic ? 'إجراء غير مسموح' : 'Action Not Allowed',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    color: primaryNavy,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  isArabic
                      ? 'لا يمكن تسجيل فاتورة آجلة لعميل نقدي.\nيرجى اختيار عميل مسجل أولاً.'
                      : 'Cannot record a credit invoice for a cash customer.\nPlease select a registered customer first.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    color: Colors.grey,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 45,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryNavy,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(
                      isArabic ? 'حسناً' : 'OK',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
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

  /// Modal تسجيل السيريال نمبر في الـ POS (إجباري للأصناف فوق السقف أو اختياري)
  Future<bool> _openPosSerialNumbersModal({
    required BuildContext hostContext,
    bool isMandatoryGate = false,
  }) async {
    final bool isArabic = context.isArabicRead;
    final PosStringList slotLabels = _buildRequiredSerialSlotLabels(isArabic);
    final List<TextEditingController> controllers = [];

    for (int i = 0; i < slotLabels.length; i++) {
      final String prefill =
      i < _enteredSerialNumbers.length ? _enteredSerialNumbers[i] : '';
      controllers.add(TextEditingController(text: prefill));
    }

    String? inlineError;

    final bool? confirmed = await showModalBottomSheet<bool>(
      context: hostContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Directionality(
              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.80,
                ),
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.of(ctx).viewInsets.bottom + 20,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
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
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Icon(
                          Icons.qr_code_scanner_rounded,
                          color: brandOrange,
                          size: 26,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isArabic
                                ? 'تسجيل السيريال نمبر (POS)'
                                : 'Record Serial Numbers (POS)',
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
                    const SizedBox(height: 6),
                    Text(
                      _serialRequiredThresholdEgp > 0
                          ? (isArabic
                          ? 'إلزامي للأصناف بسعر ${context.fmtNum(_serialRequiredThresholdEgp.toStringAsFixed(0))} ج.م فأكثر لحفظ الضمان والمرتجعات.'
                          : 'Required for items priced at ${_serialRequiredThresholdEgp.toStringAsFixed(0)} EGP or above.')
                          : (isArabic
                          ? 'سجّل السيريال نمبر للقطع المباعة لحفظها على الفاتورة.'
                          : 'Save serial numbers on the POS invoice.'),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                    const Divider(height: 18),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          children: List.generate(slotLabels.length, (idx) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: TextField(
                                controller: controllers[idx],
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                ),
                                decoration: InputDecoration(
                                  labelText: slotLabels[idx],
                                  hintText: isArabic
                                      ? 'أدخل السيريال نمبر S/N...'
                                      : 'Enter Serial Number S/N...',
                                  labelStyle: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                  ),
                                  prefixIcon: Icon(
                                    Icons.confirmation_number_outlined,
                                    color: brandOrange,
                                    size: 19,
                                  ),
                                  filled: true,
                                  fillColor: const Color(0xFFF5F7FA),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                    ),
                    if (inlineError != null) ...[
                      const SizedBox(height: 6),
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
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              isArabic ? 'إلغاء' : 'Cancel',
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
                              final PosStringList entered = controllers
                                  .map((c) => c.text.trim())
                                  .where((s) => s.isNotEmpty)
                                  .toList();

                              if (isMandatoryGate &&
                                  entered.length < slotLabels.length) {
                                setModalState(() {
                                  inlineError = isArabic
                                      ? 'برجاء إدخال السيريال لجميع القطع المطلوبة (${context.fmtNum(slotLabels.length)}) قبل الحفظ.'
                                      : 'Please enter serial numbers for all ${slotLabels.length} required items.';
                                });
                                return;
                              }

                              setState(() {
                                _enteredSerialNumbers
                                  ..clear()
                                  ..addAll(entered);
                              });
                              Navigator.pop(ctx, true);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: brandOrange,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(Icons.save_rounded),
                            label: Text(
                              isArabic ? 'اعتماد السيريال' : 'Confirm Serials',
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
            );
          },
        );
      },
    );

    _disposeControllersSafely(controllers);
    return confirmed == true;
  }

  /// حفظ فاتورة المبيعات المباشرة داخل Transaction (خصم FIFO ذري + السيريال + sourceTrack + الخزينة)
  Future<void> _saveInvoice({
    required BuildContext sheetContext,
    required double paidAmount,
    required String paymentType,
    required String treasuryAccountKey,
  }) async {
    if (_cartItems.isEmpty || _isLoading) return;

    final bool isArabic = context.isArabicRead;
    final double cleanTotal = _total;
    final double cleanPaid =
    _roundMoney(paidAmount.clamp(0.0, cleanTotal).toDouble());
    final double remainingAmount = _roundMoney(
      (cleanTotal - cleanPaid).clamp(0.0, double.infinity).toDouble(),
    );

    if (remainingAmount > 0 && _customerId == 'CASH_CUSTOMER') {
      _showCreditAlert(sheetContext);
      return;
    }

    final String currentUserId = _auth.currentUser?.uid ?? '';
    if (currentUserId.isEmpty) {
      _showCustomSnackBar(
        isArabic ? 'يجب تسجيل الدخول' : 'Please sign in first',
        true,
      );
      return;
    }

    // بوابة السيريال نمبر الإجباري للأصناف فوق السقف
    if (_cartRequiresSerial) {
      final int requiredCount = _buildRequiredSerialSlotLabels(isArabic).length;
      if (_enteredSerialNumbers.length < requiredCount) {
        final bool serialsReady = await _openPosSerialNumbersModal(
          hostContext: sheetContext,
          isMandatoryGate: true,
        );
        if (!serialsReady || !mounted) return;
      }
    }

    final String orderId = _firestore.collection('orders').doc().id;
    final String invoiceNumber =
        'POS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    final List<PosJsonMap> itemsSnapshot =
    _cartItems.map((item) => PosJsonMap.from(item)).toList();
    final PosStringList serialsSnapshot =
    PosStringList.from(_enteredSerialNumbers);

    final String resolvedTreasuryKey =
    cleanPaid > 0 ? treasuryAccountKey : 'customer_credit';
    final String resolvedTreasuryLabelAr =
    _treasuryLabelFromKey(treasuryAccountKey, true);
    final String resolvedPaymentMethodLabel = cleanPaid <= 0
        ? 'آجل'
        : (paymentType == 'جزئي'
        ? 'جزئي ($resolvedTreasuryLabelAr)'
        : resolvedTreasuryLabelAr);

    setState(() => _isLoading = true);
    if (sheetContext.mounted && Navigator.canPop(sheetContext)) {
      Navigator.pop(sheetContext);
    }

    try {
      await _firestore.runTransaction((tx) async {
        // 1. جميع القراءات أولاً (منع Overselling)
        final Map<String, DocumentSnapshot> productSnaps = {};
        for (final item in itemsSnapshot) {
          final String productId = (item['id'] ?? '').toString().trim();
          if (productId.isEmpty || productSnaps.containsKey(productId)) {
            continue;
          }
          final DocumentReference prodRef =
          _firestore.collection('products').doc(productId);
          final DocumentSnapshot snap = await tx.get(prodRef);
          if (!snap.exists || snap.data() is! Map) {
            throw Exception(
              'المنتج "${item['name'] ?? ''}" غير موجود بالمخزون!',
            );
          }
          productSnaps[productId] = snap;
        }

        DocumentSnapshot? customerSnap;
        DocumentReference? customerRef;
        if (remainingAmount > 0 && _customerId != 'CASH_CUSTOMER') {
          customerRef = _firestore.collection('customers').doc(_customerId);
          customerSnap = await tx.get(customerRef);
        }

        // 2. تجهيز حالة المخزون ودفعات الـ FIFO في الذاكرة
        final Map<String, PosDynamicList> productBatchesState = {};
        final Map<String, int> productStockState = {};
        final Map<String, PosJsonMap> productDataById = {};

        for (final entry in productSnaps.entries) {
          final PosJsonMap pData = PosJsonMap.from(entry.value.data() as Map);
          productDataById[entry.key] = pData;
          final Object? rawBatches = pData['batches'];
          final PosDynamicList batches =
          rawBatches is List ? PosDynamicList.from(rawBatches) : [];
          batches.sort((a, b) {
            final Timestamp tA = (a is Map && a['dateAdded'] is Timestamp)
                ? a['dateAdded'] as Timestamp
                : Timestamp.now();
            final Timestamp tB = (b is Map && b['dateAdded'] is Timestamp)
                ? b['dateAdded'] as Timestamp
                : Timestamp.now();
            return tA.compareTo(tB);
          });
          productBatchesState[entry.key] = batches;
          productStockState[entry.key] = _toInt(pData['stockQuantity']);
        }

        // 3. خصم FIFO دقيق لكل صنف وحساب التكلفة الفعلية
        final List<PosJsonMap> finalOrderItems = [];
        double totalFifoCostPrice = 0.0;

        for (final item in itemsSnapshot) {
          final String productId = (item['id'] ?? '').toString().trim();
          final int qtyToDeduct = _toInt(item['qty']);
          if (productId.isEmpty || qtyToDeduct <= 0) continue;

          final PosJsonMap pData = productDataById[productId]!;
          final String liveName =
          (pData['name'] ?? item['name'] ?? 'منتج').toString();
          final double unitPrice = _roundMoney(_toDouble(item['price']));
          final int currentStock = productStockState[productId] ?? 0;

          if (currentStock < qtyToDeduct) {
            throw Exception(
              'الكمية المطلوبة من "$liveName" ($qtyToDeduct) أكبر من المتاح حالياً ($currentStock)!',
            );
          }

          final PosDynamicList batches = productBatchesState[productId]!;
          final List<PosJsonMap> updatedBatches = [];
          final List<PosJsonMap> consumedBatches = [];
          double itemTotalCost = 0.0;
          int remainingToDeduct = qtyToDeduct;

          if (batches.isNotEmpty) {
            for (final rawBatch in batches) {
              if (rawBatch is! Map) continue;
              final PosJsonMap batchMap = PosJsonMap.from(rawBatch);
              final int batchQty = _toInt(batchMap['quantity']);
              final double batchCost =
              _roundMoney(_toDouble(batchMap['costPrice']));
              if (batchQty <= 0) continue;

              if (remainingToDeduct > 0) {
                if (batchQty > remainingToDeduct) {
                  batchMap['quantity'] = batchQty - remainingToDeduct;
                  itemTotalCost = _roundMoney(
                    itemTotalCost + (remainingToDeduct * batchCost),
                  );
                  consumedBatches.add({
                    'quantity': remainingToDeduct,
                    'costPrice': batchCost,
                    'batchId': batchMap['batchId'] ??
                        'pos_batch_${DateTime.now().millisecondsSinceEpoch}',
                    'supplierName': batchMap['supplierName'] ??
                        batchMap['supplier'] ??
                        'غير معروف',
                    'supplierId': batchMap['supplierId'] ?? '',
                  });
                  remainingToDeduct = 0;
                  updatedBatches.add(batchMap);
                } else {
                  itemTotalCost = _roundMoney(
                    itemTotalCost + (batchQty * batchCost),
                  );
                  consumedBatches.add({
                    'quantity': batchQty,
                    'costPrice': batchCost,
                    'batchId': batchMap['batchId'] ??
                        'pos_batch_${DateTime.now().millisecondsSinceEpoch}',
                    'supplierName': batchMap['supplierName'] ??
                        batchMap['supplier'] ??
                        'غير معروف',
                    'supplierId': batchMap['supplierId'] ?? '',
                  });
                  remainingToDeduct -= batchQty;
                }
              } else {
                updatedBatches.add(batchMap);
              }
            }

            if (remainingToDeduct > 0) {
              throw Exception(
                'دفعات الـ FIFO المتاحة للمنتج "$liveName" غير كافية لإتمام الخصم!',
              );
            }

            productBatchesState[productId] = updatedBatches;
            final int batchesRemainingQty = updatedBatches.fold<int>(
              0,
                  (acc, b) => acc + _toInt(b['quantity']),
            );
            productStockState[productId] = batchesRemainingQty;
          } else {
            // احتياطي فقط للمنتجات القديمة التي لم تُسجل لها دفعات بعد
            final double fallbackCost = _roundMoney(
              _toDouble(pData['costPrice'] ?? item['cost']),
            );
            itemTotalCost = _roundMoney(fallbackCost * qtyToDeduct);
            consumedBatches.add({
              'quantity': qtyToDeduct,
              'costPrice': fallbackCost,
              'batchId': 'pos_legacy_${DateTime.now().millisecondsSinceEpoch}',
              'supplierName': 'مخزون سابق',
              'supplierId': '',
            });
            productStockState[productId] = currentStock - qtyToDeduct;
          }

          final double avgUnitCost = qtyToDeduct > 0
              ? _roundMoney(itemTotalCost / qtyToDeduct)
              : 0.0;

          finalOrderItems.add({
            'productId': productId,
            'productName': liveName,
            'name': liveName,
            'price': unitPrice,
            'unitPrice': unitPrice,
            'costPrice': avgUnitCost,
            'totalCost': itemTotalCost,
            'quantity': qtyToDeduct,
            'consumedBatches': consumedBatches,
            'imageUrl': (pData['imageUrl'] ?? '').toString(),
          });

          totalFifoCostPrice =
              _roundMoney(totalFifoCostPrice + itemTotalCost);
        }

        // 4. تنفيذ جميع عمليات الكتابة الذرية داخل نفس الـ Transaction
        final Timestamp nowTs = Timestamp.now();
        final double grossProfit =
        _roundMoney(cleanTotal - totalFifoCostPrice);

        for (final entry in productSnaps.entries) {
          final String productId = entry.key;
          final int newStock = productStockState[productId] ?? 0;
          tx.update(entry.value.reference, {
            'batches': productBatchesState[productId] ?? const [],
            'stockQuantity': newStock,
            'inStock': newStock > 0,
            'updatedAt': nowTs,
          });
        }

        final DocumentReference orderRef =
        _firestore.collection('orders').doc(orderId);
        tx.set(orderRef, {
          'id': orderId,
          'userId': currentUserId,
          'orderNumber': invoiceNumber,
          'customerId': _customerId,
          'customerName': _customerName,
          'phone': 'عميل مقر',
          'address': 'مبيعات مباشرة (الشركة)',
          'items': finalOrderItems,
          'totalPrice': cleanTotal,
          'totalAmount': cleanTotal,
          'totalCostPrice': totalFifoCostPrice,
          'subtotal': _subtotal,
          'discountAmount': _discount,
          'shippingFeeCharged': 0.0,
          'actualShippingCost': 0.0,
          'paymentCommission': 0.0,
          'depositAmount': 0.0,
          'remainingCodAmount': 0.0,
          'paidAmount': cleanPaid,
          'remainingAmount': remainingAmount,
          'paymentMethod': resolvedPaymentMethodLabel,
          'paymentType': paymentType,
          'treasuryAccount': resolvedTreasuryKey,
          'transferVerified': true,
          'transferStatus': 'verified',
          'sourceTrack': 'pos_owned_stock',
          'orderSource': 'stock',
          'serialNumbers': serialsSnapshot,
          'status': 'Delivered',
          'orderType': 'pos',
          'financialSnapshot': {
            'subtotal': _subtotal,
            'discountAmount': _discount,
            'totalSellingAmount': cleanTotal,
            'totalCostPrice': totalFifoCostPrice,
            'grossProfit': grossProfit,
            'paidAmount': cleanPaid,
            'remainingAmount': remainingAmount,
            'treasuryAccount': resolvedTreasuryKey,
            'sourceTrack': 'pos_owned_stock',
            'lockedAt': nowTs,
          },
          'orderDate': nowTs,
          'createdAt': nowTs,
        });

        // قيد المبيعات وتكلفة البضاعة المباعة (FIFO) المتوازن
        final String receivableAccount = _customerId == 'CASH_CUSTOMER'
            ? 'مبيعات نقدية (POS)'
            : 'العميل: $_customerName';

        final DocumentReference saleRef =
        _firestore.collection('ledger_entries').doc('sale_$orderId');
        tx.set(saleRef, {
          'id': saleRef.id,
          'orderId': orderId,
          'orderNumber': invoiceNumber,
          'partnerId': _customerId,
          'accountId': _customerId,
          'partnerName': _customerName,
          'type': 'sale',
          'transactionType': 'pos_sale',
          'sourceTrack': 'pos_owned_stock',
          'treasuryAccount': resolvedTreasuryKey,
          'amount': cleanTotal,
          'totalCostPrice': totalFifoCostPrice,
          'grossProfit': grossProfit,
          'totalDebit': _roundMoney(cleanTotal + totalFifoCostPrice),
          'totalCredit': _roundMoney(cleanTotal + totalFifoCostPrice),
          'date': nowTs,
          'timestamp': nowTs,
          'note': 'مبيعات مباشرة (الشركة) - $invoiceNumber',
          'description': 'مبيعات مباشرة (POS) #$invoiceNumber — $_customerName',
          'entries': [
            {
              'account': receivableAccount,
              'debit': cleanTotal,
              'credit': 0.0,
            },
            {
              'account': 'إيرادات المبيعات (POS)',
              'debit': 0.0,
              'credit': cleanTotal,
            },
            {
              'account': 'تكلفة البضاعة المباعة',
              'debit': totalFifoCostPrice,
              'credit': 0.0,
            },
            {
              'account': 'المخزون',
              'debit': 0.0,
              'credit': totalFifoCostPrice,
            },
          ],
        });

        // قيد التحصيل الفعلي على الخزينة المختارة
        if (cleanPaid > 0) {
          final DocumentReference receiptRef =
          _firestore.collection('ledger_entries').doc('receipt_$orderId');
          tx.set(receiptRef, {
            'id': receiptRef.id,
            'orderId': orderId,
            'orderNumber': invoiceNumber,
            'partnerId': _customerId,
            'accountId': _customerId,
            'partnerName': _customerName,
            'type': 'receipt',
            'transactionType': 'pos_receipt',
            'sourceTrack': 'pos_owned_stock',
            'treasuryAccount': treasuryAccountKey,
            'transferVerified': true,
            'amount': cleanPaid,
            'totalDebit': cleanPaid,
            'totalCredit': cleanPaid,
            'date': nowTs,
            'timestamp': nowTs,
            'note': 'تحصيل ($resolvedTreasuryLabelAr) - $invoiceNumber',
            'description':
            'تحصيل مبيعات POS #$invoiceNumber ($resolvedTreasuryLabelAr)',
            'entries': [
              {
                'account': resolvedTreasuryLabelAr,
                'debit': cleanPaid,
                'credit': 0.0,
              },
              {
                'account': receivableAccount,
                'debit': 0.0,
                'credit': cleanPaid,
              },
            ],
          });
        }

        if (remainingAmount > 0 &&
            customerRef != null &&
            customerSnap != null &&
            customerSnap.exists) {
          tx.update(customerRef, {
            'balance': FieldValue.increment(remainingAmount),
            'updatedAt': nowTs,
          });
        }
      });

      if (mounted) {
        _startNewInvoice();
        _showCustomSnackBar(
          isArabic
              ? 'تم إتمام البيع وخصم الـ FIFO وتحديث الخزينة بنجاح'
              : 'Sale completed, FIFO deducted & treasury updated',
          false,
        );
      }
    } catch (e) {
      if (mounted) {
        final String cleanErr =
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
        _showCustomSnackBar(
          cleanErr.isNotEmpty
              ? cleanErr
              : (isArabic ? 'حدث خطأ أثناء الحفظ' : 'Error while saving'),
          true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _showCustomersSheet(StateSetter parentSetState) {
    final bool isArabic = context.isArabicRead;
    bool isAddingNew = false;
    bool isSaving = false;
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController phoneCtrl = TextEditingController();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setLocalState) {
          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Container(
                height: MediaQuery.of(context).size.height * 0.70,
                padding: const EdgeInsets.only(top: 16, left: 16, right: 16),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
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
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isAddingNew
                              ? (isArabic
                              ? 'إضافة عميل جديد'
                              : 'Add New Customer')
                              : (isArabic ? 'اختر العميل' : 'Select Customer'),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: Colors.black87,
                                width: 1.2,
                              ),
                            ),
                            child: const Icon(
                              Icons.close_rounded,
                              color: Colors.black87,
                              size: 20,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(),
                    if (isAddingNew) ...[
                      Expanded(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 10),
                              TextField(
                                controller: nameCtrl,
                                autofocus: true,
                                style: const TextStyle(fontFamily: 'Cairo'),
                                decoration: InputDecoration(
                                  labelText: isArabic
                                      ? 'اسم العميل *'
                                      : 'Customer Name *',
                                  labelStyle:
                                  const TextStyle(fontFamily: 'Cairo'),
                                  filled: true,
                                  fillColor: Colors.grey.shade50,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: phoneCtrl,
                                keyboardType: TextInputType.phone,
                                style: const TextStyle(fontFamily: 'Cairo'),
                                decoration: InputDecoration(
                                  labelText: isArabic
                                      ? 'رقم الهاتف (اختياري)'
                                      : 'Phone Number (Optional)',
                                  labelStyle:
                                  const TextStyle(fontFamily: 'Cairo'),
                                  filled: true,
                                  fillColor: Colors.grey.shade50,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 24),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                          BorderRadius.circular(10),
                                        ),
                                      ),
                                      onPressed: () =>
                                          setLocalState(() => isAddingNew = false),
                                      child: Text(
                                        isArabic
                                            ? 'رجوع للقائمة'
                                            : 'Back to List',
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          color: Colors.grey,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    flex: 2,
                                    child: ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: brandOrange,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                          BorderRadius.circular(10),
                                        ),
                                      ),
                                      onPressed: isSaving
                                          ? null
                                          : () async {
                                        if (nameCtrl.text
                                            .trim()
                                            .isEmpty) {
                                          _showCustomSnackBar(
                                            isArabic
                                                ? 'يرجى إدخال اسم العميل'
                                                : 'Please enter customer name',
                                            true,
                                          );
                                          return;
                                        }
                                        setLocalState(
                                              () => isSaving = true,
                                        );
                                        try {
                                          final DocumentReference
                                          newCustomer = _firestore
                                              .collection('customers')
                                              .doc();
                                          await newCustomer.set({
                                            'id': newCustomer.id,
                                            'name': nameCtrl.text.trim(),
                                            'phone':
                                            phoneCtrl.text.trim(),
                                            'type': 'customer',
                                            'balance': 0.0,
                                            'createdAt': FieldValue
                                                .serverTimestamp(),
                                          });
                                          if (mounted) {
                                            setState(() {
                                              _customerName =
                                                  nameCtrl.text.trim();
                                              _customerId =
                                                  newCustomer.id;
                                            });
                                            parentSetState(() {});
                                            if (ctx.mounted) {
                                              Navigator.pop(ctx);
                                            }
                                            _showCustomSnackBar(
                                              isArabic
                                                  ? 'تمت الإضافة'
                                                  : 'Customer added',
                                              false,
                                            );
                                          }
                                        } catch (_) {
                                          if (ctx.mounted) {
                                            setLocalState(
                                                  () => isSaving = false,
                                            );
                                          }
                                          _showCustomSnackBar(
                                            isArabic
                                                ? 'خطأ أثناء الحفظ'
                                                : 'Error while saving',
                                            true,
                                          );
                                        }
                                      },
                                      child: isSaving
                                          ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                          strokeWidth: 2,
                                        ),
                                      )
                                          : Text(
                                        isArabic
                                            ? 'حفظ واختيار'
                                            : 'Save & Select',
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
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
                    ] else ...[
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.green.shade50,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            Icons.person,
                            color: Colors.green.shade700,
                          ),
                        ),
                        title: Text(
                          isArabic
                              ? 'عميل نقدي (الشركة)'
                              : 'Cash Customer (Walk-in)',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        onTap: () {
                          setState(() {
                            _customerName = 'عميل نقدي (الشركة)';
                            _customerId = 'CASH_CUSTOMER';
                          });
                          parentSetState(() {});
                          Navigator.pop(ctx);
                        },
                      ),
                      const Divider(),
                      Expanded(
                        child: StreamBuilder<QuerySnapshot>(
                          stream:
                          _firestore.collection('customers').snapshots(),
                          builder: (context, snapshot) {
                            if (!snapshot.hasData) {
                              return Center(
                                child: CircularProgressIndicator(
                                  color: brandOrange,
                                ),
                              );
                            }
                            final List<QueryDocumentSnapshot> docs =
                            snapshot.data!.docs.toList();
                            if (docs.isEmpty) {
                              return Center(
                                child: Text(
                                  isArabic
                                      ? 'لا يوجد عملاء مسجلين'
                                      : 'No registered customers',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    color: Colors.grey,
                                  ),
                                ),
                              );
                            }

                            docs.sort((a, b) {
                              final Object? rawA = a.data();
                              final Object? rawB = b.data();
                              final Timestamp? timeA = rawA is Map
                                  ? rawA['createdAt'] as Timestamp?
                                  : null;
                              final Timestamp? timeB = rawB is Map
                                  ? rawB['createdAt'] as Timestamp?
                                  : null;
                              if (timeA == null && timeB == null) return 0;
                              if (timeA == null) return 1;
                              if (timeB == null) return -1;
                              return timeB.compareTo(timeA);
                            });

                            return ListView.builder(
                              itemCount: docs.length,
                              itemBuilder: (context, index) {
                                final QueryDocumentSnapshot doc = docs[index];
                                final Object? raw = doc.data();
                                final PosJsonMap data = raw is Map
                                    ? PosJsonMap.from(raw)
                                    : PosJsonMap();
                                final String cName = (data['name'] ??
                                    (isArabic ? 'بدون اسم' : 'No Name'))
                                    .toString();
                                final String cPhone =
                                (data['phone'] ?? '').toString();

                                return Card(
                                  elevation: 0,
                                  color: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    side:
                                    BorderSide(color: Colors.grey.shade200),
                                  ),
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor:
                                      primaryNavy.withValues(alpha: 0.05),
                                      child: Icon(
                                        Icons.person_outline,
                                        color: primaryNavy,
                                        size: 20,
                                      ),
                                    ),
                                    title: Text(
                                      cName,
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                    subtitle: Text(
                                      cPhone.isEmpty
                                          ? (isArabic ? 'بدون رقم' : 'No Phone')
                                          : cPhone,
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 12,
                                        color: Colors.grey.shade600,
                                      ),
                                    ),
                                    onTap: () {
                                      setState(() {
                                        _customerName = cName;
                                        _customerId = doc.id;
                                      });
                                      parentSetState(() {});
                                      Navigator.pop(ctx);
                                    },
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 8),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryNavy.withValues(alpha: 0.05),
                          foregroundColor: primaryNavy,
                          elevation: 0,
                          minimumSize: const Size(double.infinity, 50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () =>
                            setLocalState(() => isAddingNew = true),
                        icon: const Icon(Icons.person_add),
                        label: Text(
                          isArabic
                              ? 'إضافة عميل جديد للسيستم'
                              : 'Add New Customer',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(() => _disposeControllersSafely([nameCtrl, phoneCtrl]));
  }

  Widget _buildOptionChipBtn({
    required String label,
    required String value,
    required String currentSelection,
    required ValueChanged<String> onSelect,
    Color? activeColor,
  }) {
    final bool isSelected = value == currentSelection;
    final Color fill = activeColor ?? primaryNavy;
    return InkWell(
      onTap: () => onSelect(value),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          color: isSelected ? fill : Colors.transparent,
          border: Border.all(
            color: isSelected ? fill : Colors.grey.shade300,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: isSelected ? Colors.white : Colors.grey.shade700,
            ),
          ),
        ),
      ),
    );
  }

  void _showCartAndCheckoutSheet() {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    final ValueNotifier<String> paymentTypeNotifier =
    ValueNotifier<String>('كاش');
    final ValueNotifier<String> treasuryAccountNotifier =
    ValueNotifier<String>('cash_drawer');
    final TextEditingController partialAmountCtrl = TextEditingController();
    final ValueNotifier<double> partialAmountNotifier =
    ValueNotifier<double>(0.0);

    partialAmountCtrl.addListener(() {
      partialAmountNotifier.value =
          double.tryParse(partialAmountCtrl.text) ?? 0.0;
    });

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bool requiresSerial = _cartRequiresSerial;
          final int requiredSerialCount =
              _buildRequiredSerialSlotLabels(isArabic).length;
          final bool missingSerials = requiresSerial &&
              _enteredSerialNumbers.length < requiredSerialCount;

          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.92,
                ),
                padding: const EdgeInsets.only(top: 16),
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
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            isArabic ? 'إتمام البيع' : 'Complete Sale',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Colors.black87,
                                  width: 1.2,
                                ),
                              ),
                              child: const Icon(
                                Icons.close_rounded,
                                color: Colors.black87,
                                size: 20,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(),
                    InkWell(
                      onTap: () => _showCustomersSheet(setSheetState),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.blue.shade50,
                          border: Border.all(color: Colors.blue.shade200),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: Colors.blue.shade100,
                              child: Icon(
                                Icons.person,
                                color: Colors.blue.shade700,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isArabic
                                        ? 'العميل الحالي:'
                                        : 'Current Customer:',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11,
                                      color: Colors.blue.shade700,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    _getDisplayCustomerName(isArabic),
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      color: primaryNavy,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                isArabic ? 'تغيير العميل' : 'Change',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // شريط تسجيل السيريال نمبر للأصناف فوق السقف
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: InkWell(
                        onTap: () async {
                          await _openPosSerialNumbersModal(
                            hostContext: sheetContext,
                            isMandatoryGate: false,
                          );
                          if (ctx.mounted) setSheetState(() {});
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: missingSerials
                                ? Colors.amber.shade50
                                : (_enteredSerialNumbers.isNotEmpty
                                ? Colors.green.shade50
                                : const Color(0xFFF5F7FA)),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: missingSerials
                                  ? brandOrange
                                  : (_enteredSerialNumbers.isNotEmpty
                                  ? Colors.green.shade400
                                  : Colors.grey.shade300),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.qr_code_2_rounded,
                                size: 19,
                                color: missingSerials
                                    ? Colors.orange.shade800
                                    : (_enteredSerialNumbers.isNotEmpty
                                    ? Colors.green.shade700
                                    : primaryNavy),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _enteredSerialNumbers.isNotEmpty
                                      ? (isArabic
                                      ? 'السيريال (${context.fmtNum(_enteredSerialNumbers.length)}): ${_enteredSerialNumbers.join(' • ')}'
                                      : 'Serials (${_enteredSerialNumbers.length}): ${_enteredSerialNumbers.join(' • ')}')
                                      : (missingSerials
                                      ? (isArabic
                                      ? 'مطلوب تسجيل السيريال (${context.fmtNum(requiredSerialCount)} قطعة فوق السقف)'
                                      : 'Serial required ($requiredSerialCount items above threshold)')
                                      : (isArabic
                                      ? 'تسجيل السيريال نمبر (اختياري)'
                                      : 'Record Serial Numbers (Optional)')),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                    color: missingSerials
                                        ? Colors.orange.shade900
                                        : primaryNavy,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                isArabic ? 'إدخال' : 'Edit',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: brandOrange,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Divider(height: 12),

                    Flexible(
                      child: _cartItems.isEmpty
                          ? Center(
                        child: Text(
                          isArabic ? 'السلة فارغة' : 'Cart is empty',
                          style: const TextStyle(fontFamily: 'Cairo'),
                        ),
                      )
                          : ListView.builder(
                        shrinkWrap: true,
                        itemCount: _cartItems.length,
                        itemBuilder: (context, index) {
                          final PosJsonMap item = _cartItems[index];
                          final String itemNameAr =
                          (item['name'] ?? '').toString();
                          final String itemNameEn =
                          (item['nameEn'] ?? '').toString();
                          final String displayItemName = isArabic
                              ? itemNameAr
                              : (itemNameEn.isNotEmpty
                              ? itemNameEn
                              : itemNameAr);
                          final int qty = _toInt(item['qty']);
                          final int stock = _toInt(item['stock']);

                          return ListTile(
                            dense: true,
                            title: Text(
                              displayItemName,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            subtitle: Text(
                              '${context.fmtNum(item['price'])} $currency',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                color: Colors.grey,
                                fontSize: 11,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(
                                    Icons.remove_circle_outline,
                                    color: Colors.red,
                                    size: 20,
                                  ),
                                  onPressed: () {
                                    setSheetState(() {
                                      setState(() {
                                        if (qty > 1) {
                                          item['qty'] = qty - 1;
                                        } else {
                                          _cartItems.removeAt(index);
                                          if (_cartItems.isEmpty) {
                                            Navigator.pop(sheetContext);
                                          }
                                        }
                                      });
                                    });
                                  },
                                ),
                                Text(
                                  context.fmtNum(qty),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.add_circle_outline,
                                    color: Colors.green,
                                    size: 20,
                                  ),
                                  onPressed: () {
                                    if (qty < stock) {
                                      setSheetState(
                                            () => setState(
                                              () => item['qty'] = qty + 1,
                                        ),
                                      );
                                    } else {
                                      _showCustomSnackBar(
                                        isArabic
                                            ? 'المخزون لا يكفي'
                                            : 'Insufficient stock',
                                        true,
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),

                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 10,
                            offset: const Offset(0, -5),
                          ),
                        ],
                      ),
                      child: ValueListenableBuilder<String>(
                        valueListenable: paymentTypeNotifier,
                        builder: (context, paymentType, child) {
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    isArabic ? 'الإجمالي:' : 'Total:',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.grey,
                                    ),
                                  ),
                                  Text(
                                    '${context.fmtNum(_total.toStringAsFixed(2))} $currency',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: primaryNavy,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),

                              // نوع السداد (كاش / آجل / جزئي)
                              Row(
                                children: [
                                  Expanded(
                                    child: _buildOptionChipBtn(
                                      label: isArabic ? 'كاش' : 'Cash',
                                      value: 'كاش',
                                      currentSelection: paymentType,
                                      onSelect: (val) =>
                                      paymentTypeNotifier.value = val,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _buildOptionChipBtn(
                                      label: isArabic ? 'آجل' : 'Credit',
                                      value: 'آجل',
                                      currentSelection: paymentType,
                                      onSelect: (val) =>
                                      paymentTypeNotifier.value = val,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _buildOptionChipBtn(
                                      label: isArabic ? 'جزئي' : 'Partial',
                                      value: 'جزئي',
                                      currentSelection: paymentType,
                                      onSelect: (val) =>
                                      paymentTypeNotifier.value = val,
                                    ),
                                  ),
                                ],
                              ),

                              // حساب الخزينة المستقبِل للتحصيل عند وجود دفعة فعلية
                              if (paymentType != 'آجل') ...[
                                const SizedBox(height: 8),
                                ValueListenableBuilder<String>(
                                  valueListenable: treasuryAccountNotifier,
                                  builder: (_, selectedTreasury, _) {
                                    return Row(
                                      children: [
                                        Expanded(
                                          child: _buildOptionChipBtn(
                                            label: isArabic
                                                ? 'كاش الدرج'
                                                : 'Drawer',
                                            value: 'cash_drawer',
                                            currentSelection: selectedTreasury,
                                            activeColor: successGreen,
                                            onSelect: (val) =>
                                            treasuryAccountNotifier.value =
                                                val,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: _buildOptionChipBtn(
                                            label: isArabic
                                                ? 'إنستا باي'
                                                : 'InstaPay',
                                            value: 'bank_instapay',
                                            currentSelection: selectedTreasury,
                                            activeColor: successGreen,
                                            onSelect: (val) =>
                                            treasuryAccountNotifier.value =
                                                val,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: _buildOptionChipBtn(
                                            label:
                                            isArabic ? 'محفظة' : 'Wallet',
                                            value: 'e_wallet',
                                            currentSelection: selectedTreasury,
                                            activeColor: successGreen,
                                            onSelect: (val) =>
                                            treasuryAccountNotifier.value =
                                                val,
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ],
                              const SizedBox(height: 10),

                              if (paymentType == 'جزئي')
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: TextField(
                                    controller: partialAmountCtrl,
                                    keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                    decoration: InputDecoration(
                                      labelText: isArabic
                                          ? 'المبلغ المدفوع الآن'
                                          : 'Amount Paid Now',
                                      labelStyle: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 13,
                                      ),
                                      prefixIcon:
                                      const Icon(Icons.attach_money),
                                      contentPadding:
                                      const EdgeInsets.symmetric(
                                        vertical: 8,
                                        horizontal: 12,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        borderSide: BorderSide(
                                          color: brandOrange,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                              if (paymentType != 'كاش')
                                ValueListenableBuilder<double>(
                                  valueListenable: partialAmountNotifier,
                                  builder: (context, partialAmount, child) {
                                    final double paidAmount =
                                    paymentType == 'آجل'
                                        ? 0.0
                                        : partialAmount;
                                    final double remaining =
                                    _roundMoney(_total - paidAmount);

                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Row(
                                        mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            isArabic
                                                ? 'المتبقي للآجل:'
                                                : 'Remaining Credit:',
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.red.shade700,
                                            ),
                                          ),
                                          Text(
                                            '${context.fmtNum(remaining.toStringAsFixed(2))} $currency',
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.red.shade700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),

                              const SizedBox(height: 6),
                              SizedBox(
                                width: double.infinity,
                                height: 46,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: brandOrange,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  onPressed: _isLoading
                                      ? null
                                      : () {
                                    double paidAmount = _total;
                                    if (paymentType == 'آجل') {
                                      paidAmount = 0.0;
                                    }
                                    if (paymentType == 'جزئي') {
                                      paidAmount =
                                          partialAmountNotifier.value;
                                    }

                                    if (paymentType == 'جزئي' &&
                                        (paidAmount <= 0 ||
                                            paidAmount >= _total)) {
                                      _showCustomSnackBar(
                                        isArabic
                                            ? 'المبلغ المدفوع غير صحيح'
                                            : 'Invalid paid amount',
                                        true,
                                      );
                                      return;
                                    }
                                    _saveInvoice(
                                      sheetContext: sheetContext,
                                      paidAmount: paidAmount,
                                      paymentType: paymentType,
                                      treasuryAccountKey:
                                      treasuryAccountNotifier.value,
                                    );
                                  },
                                  icon: const Icon(Icons.check_circle_outline),
                                  label: Text(
                                    isArabic
                                        ? 'تأكيد وحفظ الفاتورة'
                                        : 'Confirm & Save Invoice',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      _disposeControllersSafely([partialAmountCtrl]);
      _disposeNotifiersSafely([
        paymentTypeNotifier,
        treasuryAccountNotifier,
        partialAmountNotifier,
      ]);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: !isArabic
              ? IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 20,
              color: Colors.white,
            ),
            onPressed: () => Navigator.pop(context),
          )
              : null,
          actions: isArabic
              ? [
            IconButton(
              icon: const Icon(
                Icons.arrow_forward_ios,
                size: 20,
                color: Colors.white,
              ),
              onPressed: () => Navigator.pop(context),
            ),
            const SizedBox(width: 8),
          ]
              : null,
          title: Text(
            context.tr('المبيعات المباشرة (الشركة)', 'Direct Sales (POS)'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontSize: 16,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
        ),
        body: Stack(
          children: [
            Column(
              children: [
                Container(
                  padding: const EdgeInsets.only(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    top: 8,
                  ),
                  color: primaryNavy,
                  child: TextField(
                    onChanged: (val) =>
                        setState(() => _searchQuery = val.toLowerCase()),
                    decoration: InputDecoration(
                      hintText: context.tr(
                        'ابحث عن منتج...',
                        'Search for a product...',
                      ),
                      prefixIcon: const Icon(Icons.search, color: Colors.grey),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(vertical: 0),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    style: const TextStyle(fontFamily: 'Cairo'),
                  ),
                ),
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: _firestore.collection('products').snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return Center(
                          child: CircularProgressIndicator(color: brandOrange),
                        );
                      }
                      if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                        return Center(
                          child: Text(
                            context.tr('المخزن فارغ', 'Inventory is empty'),
                            style: const TextStyle(fontFamily: 'Cairo'),
                          ),
                        );
                      }

                      List<QueryDocumentSnapshot> docs = snapshot.data!.docs;
                      if (_searchQuery.isNotEmpty) {
                        docs = docs.where((doc) {
                          final Object? raw = doc.data();
                          if (raw is! Map) return false;
                          final String nAr =
                          (raw['name'] ?? '').toString().toLowerCase();
                          final String nEn =
                          (raw['nameEn'] ?? '').toString().toLowerCase();
                          return nAr.contains(_searchQuery) ||
                              nEn.contains(_searchQuery);
                        }).toList();
                      }

                      return GridView.builder(
                        padding: const EdgeInsets.all(12),
                        gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          childAspectRatio: 0.72,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                        itemCount: docs.length,
                        itemBuilder: (context, index) {
                          final QueryDocumentSnapshot doc = docs[index];
                          final Object? raw = doc.data();
                          final PosJsonMap data =
                          raw is Map ? PosJsonMap.from(raw) : PosJsonMap();
                          final String nameAr = (data['name'] ??
                              context.tr('منتج', 'Product'))
                              .toString();
                          final String nameEn =
                          (data['nameEn'] ?? '').toString().trim();
                          final String displayName = isArabic
                              ? nameAr
                              : (nameEn.isNotEmpty ? nameEn : nameAr);

                          String imageUrl = '';
                          if (data['imageUrl'] != null &&
                              data['imageUrl'].toString().isNotEmpty) {
                            imageUrl = data['imageUrl'].toString();
                          } else if (data['imageUrls'] is List &&
                              (data['imageUrls'] as List).isNotEmpty) {
                            imageUrl =
                                (data['imageUrls'] as List).first.toString();
                          }

                          final double price = _toDouble(data['price']);
                          final int stock = _toInt(data['stockQuantity']);

                          final PosJsonMap matchingItem = _cartItems.firstWhere(
                                (item) => item['id'] == doc.id,
                            orElse: () => {'qty': 0},
                          );
                          final int qtyInCart = _toInt(matchingItem['qty']);

                          return InkWell(
                            onTap: () => _addToCart(doc),
                            borderRadius: BorderRadius.circular(16),
                            child: Card(
                              elevation: 2,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: qtyInCart > 0
                                      ? brandOrange
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(8.0),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Expanded(
                                      child: Stack(
                                        alignment: AlignmentDirectional.topStart,
                                        children: [
                                          Container(
                                            width: double.infinity,
                                            decoration: BoxDecoration(
                                              color: primaryNavy.withValues(
                                                alpha: 0.05,
                                              ),
                                              borderRadius:
                                              BorderRadius.circular(10),
                                            ),
                                            child: imageUrl.isNotEmpty
                                                ? ClipRRect(
                                              borderRadius:
                                              BorderRadius.circular(
                                                10,
                                              ),
                                              child: Image.network(
                                                imageUrl,
                                                fit: BoxFit.cover,
                                                errorBuilder:
                                                    (_, _, _) => Icon(
                                                  Icons
                                                      .image_not_supported,
                                                  size: 30,
                                                  color: Colors
                                                      .grey.shade400,
                                                ),
                                              ),
                                            )
                                                : Icon(
                                              Icons.inventory_2,
                                              size: 40,
                                              color: primaryNavy
                                                  .withValues(alpha: 0.3),
                                            ),
                                          ),
                                          if (qtyInCart > 0)
                                            Padding(
                                              padding:
                                              const EdgeInsets.all(4.0),
                                              child: CircleAvatar(
                                                radius: 12,
                                                backgroundColor: brandOrange,
                                                child: Text(
                                                  context.fmtNum(qtyInCart),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      displayName,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                        height: 1.2,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${context.fmtNum(price)} $currency',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        color: brandOrange,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      isArabic
                                          ? 'المخزون: ${context.fmtNum(stock)}'
                                          : 'Stock: $stock',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11,
                                        color: stock > 0
                                            ? Colors.green
                                            : Colors.red,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
            if (_isLoading)
              Container(
                color: Colors.black45,
                child: Center(
                  child: CircularProgressIndicator(color: brandOrange),
                ),
              ),
          ],
        ),
        bottomNavigationBar: _cartItems.isEmpty
            ? null
            : Container(
          color: Colors.white,
          padding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              InkWell(
                onTap: _startNewInvoice,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 55,
                  width: 55,
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Icon(
                    Icons.cleaning_services_rounded,
                    color: Colors.red.shade700,
                    size: 28,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  onTap: _showCartAndCheckoutSheet,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    height: 55,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: primaryNavy,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: primaryNavy.withValues(alpha: 0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: brandOrange,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                context.fmtNum(_cartItems.length),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              context.tr(
                                'مراجعة وإتمام',
                                'Review & Checkout',
                              ),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${context.fmtNum(_total.toStringAsFixed(2))} $currency',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}