import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/localization/locale_cubit.dart';
import '../services/purchase_service.dart';

class InvoiceReviewScreen extends StatefulWidget {
  final Map? invoiceData;

  const InvoiceReviewScreen({super.key, this.invoiceData});

  @override
  State<InvoiceReviewScreen> createState() => _InvoiceReviewScreenState();
}

class _InvoiceReviewScreenState extends State<InvoiceReviewScreen> {
  final Color appPrimaryColor = const Color(0xFF0D1B2A);
  final Color appSecondaryColor = Colors.orange.shade600;
  final Color appBackgroundColor = const Color(0xFFF4F7FB);
  final Color alertRed = Colors.red.shade600;
  final Color successGreen = const Color(0xFF10B981);

  static const String _suppliersCollection = 'suppliers';

  late TextEditingController _supplierController;
  late TextEditingController _invoiceNoController;
  late TextEditingController _dateController;
  late DateTime _selectedDate;

  final TextEditingController _discountController =
  TextEditingController(text: '0');
  final TextEditingController _taxController = TextEditingController(text: '0');
  final TextEditingController _shippingController =
  TextEditingController(text: '0');
  final TextEditingController _printedTotalController = TextEditingController();

  bool _isDiscountPercent = false;
  bool _distributeDiscountToFifo = true;
  bool _shippingIncludedInSupplierBill = false;
  bool _isSaving = false;

  double? _currentGlobalMargin;

  List<PurchaseJsonMap> _extractedItems = [];
  List<PurchaseJsonMap> _allRegisteredProducts = [];
  final Map<String, PurchaseStringList> _localTaxonomy = {};
  bool _isLoadingCategories = true;

  double _getSafeDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is double) return val;
    if (val is int) return val.toDouble();
    if (val is String) return double.tryParse(val.trim()) ?? 0.0;
    return 0.0;
  }

  int _getSafeInt(dynamic val) {
    if (val == null) return 1;
    if (val is int) return val;
    if (val is double) return val.toInt();
    if (val is String) return int.tryParse(val.trim()) ?? 1;
    return 1;
  }

  String _formatNumber(dynamic val) {
    if (val == null) return '0';
    final double? number = double.tryParse(val.toString());
    if (number == null) return val.toString();
    if (number == number.toInt()) {
      return number.toInt().toString();
    }
    return number.toStringAsFixed(2);
  }

  String _formatDisplayDate(DateTime date) {
    final String day = date.day.toString().padLeft(2, '0');
    final String month = date.month.toString().padLeft(2, '0');
    return '$day/$month/${date.year}';
  }

  void _disposeControllerSafely(TextEditingController controller) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        controller.dispose();
      } catch (_) {}
    });
  }

  double get _grossTotal {
    return _extractedItems.fold(0.0, (totalSum, item) {
      final double cartonPrice = double.tryParse(
        (item['priceController'] as TextEditingController).text,
      ) ??
          0.0;
      final int qtyCarton = int.tryParse(
        (item['qtyController'] as TextEditingController).text,
      ) ??
          0;
      return totalSum + (cartonPrice * qtyCarton);
    });
  }

  double get _discountAmount {
    final double value = double.tryParse(_discountController.text) ?? 0.0;
    if (value <= 0) return 0.0;
    final double computed =
    _isDiscountPercent ? _grossTotal * (value / 100.0) : value;
    return computed.clamp(0.0, _grossTotal).toDouble();
  }

  double get _taxAmount {
    final double taxPercent = double.tryParse(_taxController.text) ?? 0.0;
    if (taxPercent <= 0) return 0.0;
    return (_grossTotal - _discountAmount) * (taxPercent / 100.0);
  }

  double get _shippingAmount {
    final double value = double.tryParse(_shippingController.text) ?? 0.0;
    return value < 0 ? 0.0 : value;
  }

  double get _baseNetPayable {
    return (_grossTotal - _discountAmount) + _taxAmount;
  }

  double get _finalSupplierPayable {
    return _shippingIncludedInSupplierBill
        ? _baseNetPayable + _shippingAmount
        : _baseNetPayable;
  }

  double get _inventoryTargetValue {
    return _distributeDiscountToFifo
        ? _baseNetPayable + _shippingAmount
        : _baseNetPayable + _discountAmount + _shippingAmount;
  }

  /// حساب التكلفة الصافية للقطعة (بعد توزيع النولون والضريبة والخصم حسب الإعداد)
  double _computeLandedUnitCost(PurchaseJsonMap item) {
    final double cartonPrice = double.tryParse(
      (item['priceController'] as TextEditingController).text,
    ) ??
        0.0;
    final int qtyCarton = int.tryParse(
      (item['qtyController'] as TextEditingController).text,
    ) ??
        0;
    int conversion = int.tryParse(
      (item['conversionFactorController'] as TextEditingController).text,
    ) ??
        1;
    if (conversion <= 0) conversion = 1;

    final int totalPieces = qtyCarton * conversion;
    if (totalPieces <= 0) return cartonPrice / conversion;

    final double rawItemTotal = cartonPrice * qtyCarton;
    final double gross = _grossTotal;
    if (gross <= 0) return cartonPrice / conversion;

    final double totalAdjustment = _inventoryTargetValue - gross;
    final double itemAdjustment = totalAdjustment * (rawItemTotal / gross);
    final double landedTotal =
    (rawItemTotal + itemAdjustment).clamp(0.0, double.infinity).toDouble();
    return landedTotal / totalPieces;
  }

  void _updateTotal() => setState(() {});

  void _calculateSellingPrice(PurchaseJsonMap item, double percentage) {
    final double unitCost = _computeLandedUnitCost(item);
    final double sellingPrice = unitCost + (unitCost * (percentage / 100));
    (item['sellingPriceController'] as TextEditingController).text =
        _formatNumber(sellingPrice);
  }

  void _recalculateAutoMargins() {
    for (final item in _extractedItems) {
      final double? margin =
          item['itemMargin'] as double? ?? _currentGlobalMargin;
      if (margin != null) {
        _calculateSellingPrice(item, margin);
      }
    }
  }

  void _applyGlobalProfitMargin(double percentage) {
    final bool isArabic = context.isArabicRead;
    setState(() {
      _currentGlobalMargin = percentage;
      for (final item in _extractedItems) {
        if (item['isCustomMargin'] != true) {
          item['itemMargin'] = percentage;
          _calculateSellingPrice(item, percentage);
        }
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isArabic
              ? 'تم تطبيق نسبة ${_formatNumber(percentage)}% على الأصناف وتحديث أسعار البيع'
              : 'Applied ${_formatNumber(percentage)}% margin and updated selling prices',
          style: const TextStyle(fontFamily: 'Cairo'),
        ),
        backgroundColor: successGreen,
      ),
    );
  }

  void _applyItemProfitMargin(int index, double percentage) {
    setState(() {
      final PurchaseJsonMap item = _extractedItems[index];
      item['itemMargin'] = percentage;
      if (_currentGlobalMargin != null && percentage == _currentGlobalMargin) {
        item['isCustomMargin'] = false;
      } else {
        item['isCustomMargin'] = true;
      }
      _calculateSellingPrice(item, percentage);
    });
  }

  void _showProfitMarginModal({int? targetItemIndex}) {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    const List<double> presetMargins = [
      10.0,
      15.0,
      20.0,
      25.0,
      30.0,
      40.0,
      50.0,
      75.0,
      100.0,
      150.0,
      200.0,
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      backgroundColor: Colors.white,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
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
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const SizedBox(width: 32),
                    Expanded(
                      child: Text(
                        targetItemIndex == null
                            ? (isArabic
                            ? 'اختر نسبة الربح العامة للفاتورة'
                            : 'Select Global Invoice Margin')
                            : (isArabic
                            ? 'اختر نسبة الربح للصنف'
                            : 'Select Item Profit Margin'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: appPrimaryColor,
                        ),
                      ),
                    ),
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.black, width: 1.5),
                      ),
                      child: IconButton(
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.black,
                          size: 16,
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 20),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: presetMargins
                      .map(
                        (margin) => ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: appBackgroundColor,
                        foregroundColor: appPrimaryColor,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        if (targetItemIndex == null) {
                          _applyGlobalProfitMargin(margin);
                        } else {
                          _applyItemProfitMargin(targetItemIndex, margin);
                        }
                      },
                      child: Text(
                        '${context.fmtNum(margin.toInt())}%',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  )
                      .toList(),
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
        ),
      ),
    );
  }

  PurchaseJsonMap _buildItemRow({
    required String rawName,
    required String mainCategory,
    required String subCategory,
    required int quantity,
    required double cost,
    String barcode = '',
    String brand = '',
    String modelNumber = '',
  }) {
    return PurchaseJsonMap.from({
      '_id': UniqueKey().toString(),
      'rawAiName': rawName,
      'mappedId': null,
      'mappedName': rawName,
      'isNewProduct': true,
      'isAutoMatched': false,
      'forceNewProduct': false,
      'matchLevel': 0,
      'matchReasonAr': '',
      'matchReasonEn': '',
      'suggestedMatch': null,
      'lastCostPrice': 0.0,
      'currentDbSellingPrice': 0.0,
      'mainCategory': mainCategory,
      'subCategory': subCategory,
      'nameController': TextEditingController(text: rawName),
      'barcodeController': TextEditingController(text: barcode),
      'brandController': TextEditingController(text: brand),
      'modelController': TextEditingController(text: modelNumber),
      'qtyController': TextEditingController(text: quantity.toString()),
      'conversionFactorController': TextEditingController(text: '1'),
      'priceController': TextEditingController(text: _formatNumber(cost)),
      'sellingPriceController': TextEditingController(text: '0'),
      'itemMargin': null,
      'isCustomMargin': false,
      'imageUrls': <String>[],
    });
  }

  PurchaseJsonMap _getDefaultItem() {
    return _buildItemRow(
      rawName: 'New Item',
      mainCategory: _localTaxonomy.keys.isNotEmpty
          ? _localTaxonomy.keys.first
          : 'General',
      subCategory: _localTaxonomy.values.isNotEmpty
          ? _localTaxonomy.values.first.first
          : 'General',
      quantity: 1,
      cost: 0.0,
    );
  }

  void _disposeItemControllers(PurchaseJsonMap itemMap, {bool deferred = false}) {
    final List<TextEditingController?> controllers = [
      itemMap['nameController'] as TextEditingController?,
      itemMap['barcodeController'] as TextEditingController?,
      itemMap['brandController'] as TextEditingController?,
      itemMap['modelController'] as TextEditingController?,
      itemMap['qtyController'] as TextEditingController?,
      itemMap['conversionFactorController'] as TextEditingController?,
      itemMap['priceController'] as TextEditingController?,
      itemMap['sellingPriceController'] as TextEditingController?,
    ];

    void disposeNow() {
      for (final controller in controllers) {
        try {
          controller?.dispose();
        } catch (_) {}
      }
    }

    if (deferred) {
      WidgetsBinding.instance.addPostFrameCallback((_) => disposeNow());
    } else {
      disposeNow();
    }
  }

  @override
  void initState() {
    super.initState();
    final Map data = widget.invoiceData ?? const {};
    final String supplier =
    (data['partnerName'] ?? data['supplier'] ?? 'Unknown Supplier')
        .toString();
    final String invoiceNo =
    (data['invoiceNumber'] ?? data['invoice_no'] ?? 'INV-AI-001')
        .toString();

    _supplierController = TextEditingController(text: supplier);
    _invoiceNoController = TextEditingController(text: invoiceNo);

    final double aiDiscount =
    _getSafeDouble(data['discountAmount'] ?? data['discount']);
    if (aiDiscount > 0) {
      _discountController.text = _formatNumber(aiDiscount);
    }
    final double aiPrintedTotal =
    _getSafeDouble(data['totalAmount'] ?? data['grandTotal']);
    if (aiPrintedTotal > 0) {
      _printedTotalController.text = _formatNumber(aiPrintedTotal);
    }

    final String? aiDate = data['invoiceDate']?.toString();
    if (aiDate != null && aiDate.isNotEmpty) {
      try {
        _selectedDate = DateTime.parse(aiDate);
      } catch (_) {
        _selectedDate = DateTime.now();
      }
    } else {
      _selectedDate = DateTime.now();
    }
    _dateController = TextEditingController(
      text: _formatDisplayDate(_selectedDate),
    );

    final Object? rawItemsObject = data['items'];
    if (rawItemsObject is List) {
      final List<PurchaseJsonMap> parsedList = [];
      for (final rawItem in rawItemsObject) {
        if (rawItem is Map) {
          parsedList.add(
            _buildItemRow(
              rawName:
              (rawItem['productName'] ?? rawItem['name'] ?? 'Unknown Item')
                  .toString(),
              mainCategory:
              (rawItem['mainCategory'] ?? 'Uncategorized').toString(),
              subCategory:
              (rawItem['subCategory'] ?? 'Uncategorized').toString(),
              quantity: _getSafeInt(rawItem['quantity'] ?? rawItem['qty']),
              cost: _getSafeDouble(rawItem['unitPrice'] ?? rawItem['price']),
              barcode: (rawItem['barcode'] ?? rawItem['sku'] ?? '').toString(),
              brand: (rawItem['brand'] ?? '').toString(),
              modelNumber:
              (rawItem['modelNumber'] ?? rawItem['model'] ?? '').toString(),
            ),
          );
        }
      }
      _extractedItems =
      parsedList.isNotEmpty ? parsedList : [_getDefaultItem()];
    } else {
      _extractedItems = [_getDefaultItem()];
    }

    _fetchCategoriesFromFirebase();
    _autoMatchProductsWithInventory();
  }

  /// ربط صنف بمنتج مسجل كدفعة FIFO جديدة
  void _linkItemToExistingProduct(
      PurchaseJsonMap itemMap,
      PurchaseJsonMap dbProduct, {
        int matchLevel = 0,
        String reasonAr = '',
        String reasonEn = '',
        bool isAuto = false,
      }) {
    itemMap['isNewProduct'] = false;
    itemMap['forceNewProduct'] = false;
    itemMap['isAutoMatched'] = isAuto;
    itemMap['mappedId'] = dbProduct['id'];
    itemMap['mappedName'] = (dbProduct['name'] ?? '').toString();
    (itemMap['nameController'] as TextEditingController).text =
        (dbProduct['name'] ?? '').toString();
    itemMap['matchLevel'] = matchLevel;
    itemMap['matchReasonAr'] = reasonAr;
    itemMap['matchReasonEn'] = reasonEn;
    itemMap['suggestedMatch'] = null;
    itemMap['lastCostPrice'] = _getSafeDouble(dbProduct['costPrice']);
    itemMap['currentDbSellingPrice'] = _getSafeDouble(dbProduct['price']);

    final String dbMain =
        dbProduct['category']?.toString() ?? itemMap['mainCategory'].toString();
    final String dbSub = dbProduct['subCategory']?.toString() ??
        itemMap['subCategory'].toString();
    itemMap['mainCategory'] = dbMain;
    itemMap['subCategory'] = dbSub;

    if (dbProduct['barcode'] != null &&
        dbProduct['barcode'].toString().trim().isNotEmpty) {
      (itemMap['barcodeController'] as TextEditingController).text =
          dbProduct['barcode'].toString().trim();
    }
    if (dbProduct['brand'] != null &&
        dbProduct['brand'].toString().trim().isNotEmpty) {
      (itemMap['brandController'] as TextEditingController).text =
          dbProduct['brand'].toString().trim();
    }
    if (dbProduct['modelNumber'] != null &&
        dbProduct['modelNumber'].toString().trim().isNotEmpty) {
      (itemMap['modelController'] as TextEditingController).text =
          dbProduct['modelNumber'].toString().trim();
    }

    if (dbProduct['price'] != null && _getSafeDouble(dbProduct['price']) > 0) {
      (itemMap['sellingPriceController'] as TextEditingController).text =
          _formatNumber(dbProduct['price']);
    }

    final Object? rawImageUrls = dbProduct['imageUrls'];
    if (rawImageUrls is List) {
      itemMap['imageUrls'] = rawImageUrls
          .map((e) => e?.toString().trim() ?? '')
          .where((url) => url.isNotEmpty)
          .toList();
    } else if (dbProduct['imageUrl'] != null &&
        dbProduct['imageUrl'].toString().trim().isNotEmpty) {
      itemMap['imageUrls'] = <String>[dbProduct['imageUrl'].toString().trim()];
    }
  }

  /// فصل الصنف كمنتج مستقل (مواصفة / حالة مختلفة)
  void _markItemAsIndependent(PurchaseJsonMap itemMap) {
    itemMap['isNewProduct'] = true;
    itemMap['forceNewProduct'] = true;
    itemMap['isAutoMatched'] = false;
    itemMap['mappedId'] = null;
    itemMap['suggestedMatch'] = null;
    itemMap['matchLevel'] = 0;
    itemMap['matchReasonAr'] = '';
    itemMap['matchReasonEn'] = '';
    itemMap['lastCostPrice'] = 0.0;
    itemMap['currentDbSellingPrice'] = 0.0;
  }

  /// تشغيل محرك المطابقة بـ 3 مستويات على صنف واحد
  void _evaluateMatchForItem(
      PurchaseJsonMap itemMap, {
        bool allowAutoLink = false,
      }) {
    if (itemMap['forceNewProduct'] == true || itemMap['isNewProduct'] != true) {
      return;
    }

    final ProductMatchResult? match = PurchaseService.findProductMatch(
      existingProducts: _allRegisteredProducts,
      name: (itemMap['nameController'] as TextEditingController).text,
      barcode: (itemMap['barcodeController'] as TextEditingController).text,
      brand: (itemMap['brandController'] as TextEditingController).text,
      modelNumber: (itemMap['modelController'] as TextEditingController).text,
    );

    if (match == null) {
      itemMap['suggestedMatch'] = null;
      itemMap['matchLevel'] = 0;
      itemMap['matchReasonAr'] = '';
      itemMap['matchReasonEn'] = '';
      return;
    }

    final bool isExactName = match.level == 3 &&
        PurchaseService.normalizeSearchText(
          (itemMap['nameController'] as TextEditingController).text,
        ) ==
            PurchaseService.normalizeSearchText(
              (match.product['name'] ?? '').toString(),
            );

    if (allowAutoLink && (match.level == 1 || isExactName)) {
      _linkItemToExistingProduct(
        itemMap,
        match.product,
        matchLevel: match.level,
        reasonAr: match.reasonAr,
        reasonEn: match.reasonEn,
        isAuto: true,
      );
    } else {
      itemMap['suggestedMatch'] = match.product;
      itemMap['matchLevel'] = match.level;
      itemMap['matchReasonAr'] = match.reasonAr;
      itemMap['matchReasonEn'] = match.reasonEn;
    }
  }

  Future<void> _autoMatchProductsWithInventory() async {
    try {
      final snapshot =
      await FirebaseFirestore.instance.collection('products').get();
      if (!mounted) return;

      _allRegisteredProducts = snapshot.docs.map((doc) {
        final PurchaseJsonMap data = PurchaseJsonMap.from(doc.data());
        data['id'] = doc.id;
        return data;
      }).toList();

      setState(() {
        for (final itemMap in _extractedItems) {
          _evaluateMatchForItem(itemMap, allowAutoLink: true);
        }
      });
    } catch (e) {
      debugPrint('Auto-match error: $e');
    }
  }

  /// Modal قرار الأدمن للتكرار (دمج كدفعة FIFO جديدة أم منتج مستقل لمواصفة/حالة مختلفة)
  void _showDuplicateDecisionModal(
      PurchaseJsonMap itemMap,
      PurchaseJsonMap matchedProduct,
      ) {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    FocusManager.instance.primaryFocus?.unfocus();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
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
                  height: 5,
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
                    Icons.compare_arrows_rounded,
                    color: appSecondaryColor,
                    size: 26,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'قرار مطابقة التكرار (${itemMap['matchReasonAr']})'
                          : 'Duplicate Decision (${itemMap['matchReasonEn']})',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: appPrimaryColor,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: appBackgroundColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isArabic ? 'الصنف في الفاتورة:' : 'Item in Invoice:',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        color: Colors.grey,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      (itemMap['nameController'] as TextEditingController).text,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: appPrimaryColor,
                      ),
                    ),
                    const Divider(height: 16),
                    Text(
                      isArabic
                          ? 'المنتج المسجل بالمخزون:'
                          : 'Existing Stock Product:',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        color: Colors.teal,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      (matchedProduct['name'] ?? '').toString(),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: Colors.teal,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isArabic
                          ? 'المخزون الحالي: ${context.fmtNum(matchedProduct['stockQuantity'] ?? 0)} • آخر تكلفة: ${context.fmtNum(_formatNumber(matchedProduct['costPrice'] ?? 0))} $currency • البيع: ${context.fmtNum(_formatNumber(matchedProduct['price'] ?? 0))} $currency'
                          : 'Stock: ${matchedProduct['stockQuantity'] ?? 0} • Last Cost: ${_formatNumber(matchedProduct['costPrice'] ?? 0)} $currency • Sell: ${_formatNumber(matchedProduct['price'] ?? 0)} $currency',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11.5,
                        color: Colors.grey.shade700,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () {
                  setState(() {
                    _linkItemToExistingProduct(
                      itemMap,
                      matchedProduct,
                      matchLevel: itemMap['matchLevel'] as int? ?? 2,
                      reasonAr: itemMap['matchReasonAr']?.toString() ?? '',
                      reasonEn: itemMap['matchReasonEn']?.toString() ?? '',
                      isAuto: false,
                    );
                  });
                  Navigator.pop(ctx);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: successGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.merge_type_rounded),
                label: Text(
                  isArabic
                      ? 'دمج كدفعة FIFO جديدة على نفس المنتج'
                      : 'Merge as New FIFO Batch',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () {
                  setState(() => _markItemAsIndependent(itemMap));
                  Navigator.pop(ctx);
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: appPrimaryColor,
                  side: BorderSide(color: appPrimaryColor, width: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.fiber_new_rounded),
                label: Text(
                  isArabic
                      ? 'منتج مستقل لمواصفة / حالة مختلفة'
                      : 'Independent Product (Different Spec/Condition)',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Modal للربط اليدوي بأي منتج مسجل في المخزون
  void _showManualProductLinkModal(PurchaseJsonMap itemMap) {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    FocusManager.instance.primaryFocus?.unfocus();
    String search = '';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final List<PurchaseJsonMap> filtered =
          _allRegisteredProducts.where((product) {
            if (search.trim().isEmpty) return true;
            final String query = search.trim().toLowerCase();
            return (product['name'] ?? '')
                .toString()
                .toLowerCase()
                .contains(query) ||
                (product['barcode'] ?? '')
                    .toString()
                    .toLowerCase()
                    .contains(query) ||
                (product['modelNumber'] ?? '')
                    .toString()
                    .toLowerCase()
                    .contains(query);
          }).toList();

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
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isArabic
                        ? 'ربط بصنف مسجل في المخزون'
                        : 'Link to Existing Stock Product',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: appPrimaryColor,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    onChanged: (value) => setSheetState(() => search = value),
                    decoration: InputDecoration(
                      hintText: isArabic
                          ? 'ابحث بالاسم أو الباركود أو الموديل...'
                          : 'Search name, barcode, or model...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: appBackgroundColor,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                      child: Text(
                        isArabic
                            ? 'لا توجد منتجات مطابقة'
                            : 'No matching products',
                        style: const TextStyle(fontFamily: 'Cairo'),
                      ),
                    )
                        : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, idx) {
                        final PurchaseJsonMap product = filtered[idx];
                        return ListTile(
                          leading: Icon(
                            Icons.inventory_2_outlined,
                            color: appSecondaryColor,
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
                                ? 'المخزون: ${context.fmtNum(product['stockQuantity'] ?? 0)} • آخر تكلفة: ${context.fmtNum(_formatNumber(product['costPrice'] ?? 0))} $currency'
                                : 'Stock: ${product['stockQuantity'] ?? 0} • Cost: ${_formatNumber(product['costPrice'] ?? 0)} $currency',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                            ),
                          ),
                          onTap: () {
                            setState(() {
                              _linkItemToExistingProduct(
                                itemMap,
                                product,
                                matchLevel: 0,
                                reasonAr: 'ربط يدوي',
                                reasonEn: 'Manual link',
                                isAuto: false,
                              );
                            });
                            Navigator.pop(ctx);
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

  Future<void> _fetchCategoriesFromFirebase() async {
    try {
      final snapshot =
      await FirebaseFirestore.instance.collection('categories').get();
      if (!mounted) return;
      setState(() {
        for (final doc in snapshot.docs) {
          final PurchaseJsonMap data = doc.data();
          final String mainCategory = data['name']?.toString() ?? doc.id;
          PurchaseStringList subCategories = [];
          final Object? rawSubs = data['subCategories'];
          if (rawSubs is List) {
            subCategories = rawSubs.map((e) => e.toString()).toList();
          }
          if (subCategories.isEmpty) subCategories = ['General'];
          _localTaxonomy[mainCategory] = subCategories;
        }

        if (_localTaxonomy.isEmpty) {
          _localTaxonomy['General'] = ['General'];
        }

        for (final itemMap in _extractedItems) {
          final String currentMain =
              itemMap['mainCategory']?.toString() ?? 'General';
          final String currentSub =
              itemMap['subCategory']?.toString() ?? 'General';

          if (!_localTaxonomy.containsKey(currentMain)) {
            itemMap['mainCategory'] = _localTaxonomy.keys.isNotEmpty
                ? _localTaxonomy.keys.first
                : 'General';
          }
          final String newMain =
              itemMap['mainCategory']?.toString() ?? 'General';
          final PurchaseStringList availableSubs =
              _localTaxonomy[newMain] ?? const ['General'];
          if (!availableSubs.contains(currentSub)) {
            itemMap['subCategory'] =
            availableSubs.isNotEmpty ? availableSubs.first : 'General';
          }
        }

        _isLoadingCategories = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingCategories = false);
    }
  }

  void _showSupplierPickerModal() {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      backgroundColor: Colors.white,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isArabic
                  ? 'اختر من الموردين المسجلين'
                  : 'Select Registered Supplier',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: appPrimaryColor,
              ),
            ),
            const Divider(),
            Flexible(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection(_suppliersCollection)
                    .snapshots(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return Center(
                      child:
                      CircularProgressIndicator(color: appSecondaryColor),
                    );
                  }
                  final docs = snapshot.data!.docs;
                  if (docs.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Text(
                        isArabic
                            ? 'لا يوجد موردون مسجلون حالياً'
                            : 'No registered suppliers found',
                        style: const TextStyle(fontFamily: 'Cairo'),
                      ),
                    );
                  }
                  return ListView.builder(
                    shrinkWrap: true,
                    itemCount: docs.length,
                    itemBuilder: (context, index) {
                      final Object? rawData = docs[index].data();
                      final String supplierName = rawData is Map
                          ? (rawData['name'] ?? '').toString()
                          : '';
                      return ListTile(
                        leading: Icon(
                          Icons.storefront,
                          color: appSecondaryColor,
                        ),
                        title: Text(
                          supplierName,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onTap: () {
                          setState(
                                () => _supplierController.text = supplierName,
                          );
                          Navigator.pop(ctx);
                        },
                      );
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _supplierController.dispose();
    _invoiceNoController.dispose();
    _dateController.dispose();
    _discountController.dispose();
    _taxController.dispose();
    _shippingController.dispose();
    _printedTotalController.dispose();
    for (final itemMap in _extractedItems) {
      _disposeItemControllers(itemMap);
    }
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2101),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              primary: appPrimaryColor,
              onPrimary: Colors.white,
              onSurface: Colors.black,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
        _dateController.text = _formatDisplayDate(picked);
      });
    }
  }

  bool get _isAllItemsReady {
    if (_extractedItems.isEmpty) return false;
    return _extractedItems.every((itemMap) {
      final String name =
      (itemMap['nameController'] as TextEditingController).text.trim();
      return name.isNotEmpty &&
          itemMap['mainCategory'] != null &&
          itemMap['subCategory'] != null;
    });
  }

  void _addNewMainCategory(PurchaseJsonMap currentItem) {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    final TextEditingController categoryController = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            left: 20,
            right: 20,
            top: 16,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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
              const SizedBox(height: 16),
              Text(
                isArabic ? 'تصنيف أساسي جديد' : 'New Main Category',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: appPrimaryColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: categoryController,
                autofocus: true,
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 14),
                decoration: InputDecoration(
                  hintText: isArabic
                      ? 'اكتب اسم التصنيف هنا...'
                      : 'Enter category name here...',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: appSecondaryColor, width: 2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: appSecondaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () async {
                    final String newCategory = categoryController.text.trim();
                    if (newCategory.isNotEmpty) {
                      FocusManager.instance.primaryFocus?.unfocus();
                      Navigator.pop(ctx);
                      Future.delayed(const Duration(milliseconds: 150), () {
                        if (mounted) {
                          setState(() {
                            _localTaxonomy[newCategory] = ['General'];
                            currentItem['mainCategory'] = newCategory;
                            currentItem['subCategory'] = 'General';
                          });
                        }
                      });
                      try {
                        await FirebaseFirestore.instance
                            .collection('categories')
                            .doc(newCategory)
                            .set(
                          {
                            'name': newCategory,
                            'subCategories': ['General'],
                          },
                          SetOptions(merge: true),
                        );
                      } catch (e) {
                        debugPrint('Category save error: $e');
                      }
                    }
                  },
                  child: Text(
                    isArabic ? 'حفظ سريع' : 'Quick Save',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() => _disposeControllerSafely(categoryController));
  }

  void _addNewSubCategory(String mainCategory, PurchaseJsonMap currentItem) {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    final TextEditingController categoryController = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            left: 20,
            right: 20,
            top: 16,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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
              const SizedBox(height: 16),
              Text(
                isArabic
                    ? 'فرعي جديد لـ ($mainCategory)'
                    : 'New Subcategory for ($mainCategory)',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: appPrimaryColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: categoryController,
                autofocus: true,
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 14),
                decoration: InputDecoration(
                  hintText: isArabic
                      ? 'اكتب اسم التصنيف هنا...'
                      : 'Enter subcategory name here...',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: appSecondaryColor, width: 2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: appSecondaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () async {
                    final String newSubCategory =
                    categoryController.text.trim();
                    if (newSubCategory.isNotEmpty) {
                      FocusManager.instance.primaryFocus?.unfocus();
                      Navigator.pop(ctx);
                      Future.delayed(const Duration(milliseconds: 150), () {
                        if (mounted) {
                          setState(() {
                            if (_localTaxonomy[mainCategory] != null) {
                              if (!_localTaxonomy[mainCategory]!
                                  .contains(newSubCategory)) {
                                _localTaxonomy[mainCategory]!
                                    .add(newSubCategory);
                              }
                            } else {
                              _localTaxonomy[mainCategory] = [newSubCategory];
                            }
                            currentItem['subCategory'] = newSubCategory;
                          });
                        }
                      });
                      try {
                        await FirebaseFirestore.instance
                            .collection('categories')
                            .doc(mainCategory)
                            .update({
                          'subCategories':
                          FieldValue.arrayUnion([newSubCategory]),
                        });
                      } catch (_) {
                        await FirebaseFirestore.instance
                            .collection('categories')
                            .doc(mainCategory)
                            .set(
                          {
                            'name': mainCategory,
                            'subCategories': [newSubCategory],
                          },
                          SetOptions(merge: true),
                        );
                      }
                    }
                  },
                  child: Text(
                    isArabic ? 'حفظ سريع' : 'Quick Save',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() => _disposeControllerSafely(categoryController));
  }

  void _showCategorySelector(PurchaseJsonMap item, bool isMain) {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();

    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      backgroundColor: Colors.white,
      builder: (ctx) {
        final PurchaseStringList options = isMain
            ? _localTaxonomy.keys.toList()
            : (_localTaxonomy[item['mainCategory']] ?? const <String>[]);

        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isMain
                    ? (isArabic
                    ? 'اختر التصنيف الأساسي'
                    : 'Select Main Category')
                    : (isArabic
                    ? 'اختر التصنيف الفرعي'
                    : 'Select Subcategory'),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: appPrimaryColor,
                ),
              ),
              const Divider(),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: options.length,
                  itemBuilder: (context, index) {
                    return ListTile(
                      leading: Icon(
                        isMain ? Icons.category : Icons.account_tree,
                        color: appSecondaryColor,
                        size: 20,
                      ),
                      title: Text(
                        options[index],
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      onTap: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        Navigator.pop(ctx);
                        Future.delayed(const Duration(milliseconds: 150), () {
                          if (mounted) {
                            setState(() {
                              if (isMain) {
                                item['mainCategory'] = options[index];
                                final PurchaseStringList subs =
                                    _localTaxonomy[options[index]] ??
                                        const ['General'];
                                item['subCategory'] =
                                subs.isNotEmpty ? subs.first : 'General';
                              } else {
                                item['subCategory'] = options[index];
                              }
                            });
                          }
                        });
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  /// بوابة التدقيق والأمان قبل الحفظ (شذوذ السعر + الخسارة + مطابقة الإجمالي + التكرارات غير المحسومة)
  Future<bool> _confirmSafetyAuditBeforeSave() async {
    final bool isArabic = context.isArabicRead;
    final PurchaseStringList warnings = [];

    // 1. مطابقة رياضيات الفاتورة مع الإجمالي المطبوع
    final double printedTotal =
        double.tryParse(_printedTotalController.text.trim()) ?? 0.0;
    if (printedTotal > 0 && (printedTotal - _finalSupplierPayable).abs() > 1.0) {
      warnings.add(
        isArabic
            ? '• فرق في رياضيات الفاتورة: الصافي المحسوب (${_formatNumber(_finalSupplierPayable)}) يختلف عن الإجمالي المطبوع (${_formatNumber(printedTotal)}) بفارق ${_formatNumber((printedTotal - _finalSupplierPayable).abs())}.'
            : '• Invoice math mismatch: Calculated net (${_formatNumber(_finalSupplierPayable)}) differs from printed total (${_formatNumber(printedTotal)}).',
      );
    }

    // 2. فحص كل صنف (التكرار غير المحسوم + شذوذ السعر + التكلفة >= البيع)
    for (int i = 0; i < _extractedItems.length; i++) {
      final PurchaseJsonMap item = _extractedItems[i];
      final String name =
      (item['nameController'] as TextEditingController).text.trim();
      final String itemLabel = name.isEmpty ? '#${i + 1}' : name;

      final Object? rawSuggested = item['suggestedMatch'];
      if (rawSuggested is Map && item['isNewProduct'] == true) {
        warnings.add(
          isArabic
              ? '• تكرار غير محسوم ($itemLabel): يشبه "${rawSuggested['name']}" — لم تقرر بعد الدمج أو الفصل.'
              : '• Unresolved duplicate ($itemLabel): similar to "${rawSuggested['name']}".',
        );
      }

      final double landedUnitCost = _computeLandedUnitCost(item);
      final double previousCost = _getSafeDouble(item['lastCostPrice']);
      final double sellingPrice = double.tryParse(
        (item['sellingPriceController'] as TextEditingController).text,
      ) ??
          0.0;

      final PriceAnomalyResult? anomaly = PurchaseService.checkPriceAnomaly(
        newUnitCost: landedUnitCost,
        previousUnitCost: previousCost,
        sellingPrice: sellingPrice,
        itemName: itemLabel,
      );
      if (anomaly != null && anomaly.hasAnyWarning) {
        warnings.add(isArabic ? anomaly.messageAr : anomaly.messageEn);
      }
    }

    if (warnings.isEmpty) return true;

    final bool? proceed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.78,
          ),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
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
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(Icons.shield_outlined, color: alertRed, size: 28),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'صمام أمان المشتريات (${context.fmtNum(warnings.length)} تنبيه)'
                          : 'Purchase Safety Guard (${warnings.length} alerts)',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: appPrimaryColor,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: warnings
                        .map(
                          (warningText) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade50,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: appSecondaryColor.withValues(alpha: 0.6),
                          ),
                        ),
                        child: Text(
                          warningText,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12.5,
                            height: 1.45,
                            fontWeight: FontWeight.w600,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    )
                        .toList(),
                  ),
                ),
              ),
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
                        isArabic ? 'مراجعة وتعديل' : 'Review & Fix',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: appSecondaryColor,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        isArabic ? 'اعتماد على مسؤوليتي' : 'Approve Anyway',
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

    return proceed == true;
  }

  Future<void> _approveAndSaveInvoice() async {
    if (_isSaving) return;
    final bool isArabic = context.isArabicRead;

    if (_extractedItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic ? 'الفاتورة فارغة!' : 'Invoice is empty!',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          backgroundColor: alertRed,
        ),
      );
      return;
    }
    if (!_isAllItemsReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'تأكد من إكمال الاسم والتصنيف لجميع الأصناف!'
                : 'Please complete name and category for all items!',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          backgroundColor: alertRed,
        ),
      );
      return;
    }

    for (final item in _extractedItems) {
      final int quantity = int.tryParse(
        (item['qtyController'] as TextEditingController).text,
      ) ??
          0;
      final double price = double.tryParse(
        (item['priceController'] as TextEditingController).text,
      ) ??
          0.0;
      final int conversion = int.tryParse(
        (item['conversionFactorController'] as TextEditingController).text,
      ) ??
          1;
      if (quantity <= 0 || price <= 0 || conversion <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isArabic
                  ? 'تأكد أن جميع الكميات والأسعار أكبر من صفر!'
                  : 'Ensure all quantities and prices are greater than zero!',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
            backgroundColor: alertRed,
          ),
        );
        return;
      }
    }

    final bool auditOk = await _confirmSafetyAuditBeforeSave();
    if (!auditOk || !mounted) return;

    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.heavyImpact();
    setState(() => _isSaving = true);

    bool loadingDialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) =>
          Center(child: CircularProgressIndicator(color: appSecondaryColor)),
    );

    try {
      final List<PurchaseJsonMap> finalItemsToSave = _extractedItems
          .map(
            (item) => PurchaseJsonMap.from({
          'mappedName':
          (item['nameController'] as TextEditingController).text.trim(),
          'rawAiName': item['rawAiName'],
          'mappedId': item['mappedId'],
          'isNewProduct': item['isNewProduct'],
          'forceNewProduct': item['forceNewProduct'] == true,
          'barcode': (item['barcodeController'] as TextEditingController)
              .text
              .trim(),
          'brand': (item['brandController'] as TextEditingController)
              .text
              .trim(),
          'modelNumber': (item['modelController'] as TextEditingController)
              .text
              .trim(),
          'mainCategory': item['mainCategory'],
          'subCategory': item['subCategory'],
          'conversionFactor': int.tryParse(
            (item['conversionFactorController']
            as TextEditingController)
                .text,
          ) ??
              1,
          'imageUrls': item['imageUrls'] ?? <String>[],
          'qty': int.tryParse(
            (item['qtyController'] as TextEditingController).text,
          ) ??
              1,
          'price': double.tryParse(
            (item['priceController'] as TextEditingController).text,
          ) ??
              0.0,
          'sellingPrice': double.tryParse(
            (item['sellingPriceController'] as TextEditingController)
                .text,
          ) ??
              0.0,
        }),
      )
          .toList();

      await PurchaseService().processApprovedInvoice(
        supplierName: _supplierController.text.trim(),
        invoiceNumber: _invoiceNoController.text.trim(),
        invoiceDate: _selectedDate,
        items: finalItemsToSave,
        source: 'ai',
        discountAmount: _discountAmount,
        taxAmount: _taxAmount,
        landedShippingCost: _shippingAmount,
        distributeDiscountToFifo: _distributeDiscountToFifo,
        shippingIncludedInSupplierBill: _shippingIncludedInSupplierBill,
        netPayableOverride: _baseNetPayable,
      );

      if (loadingDialogOpen && mounted) {
        loadingDialogOpen = false;
        Navigator.of(context).pop();
      }
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Dialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            backgroundColor: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: successGreen.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_circle_rounded,
                      color: successGreen,
                      size: 60,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    isArabic
                        ? 'تم ترحيل الفاتورة بنجاح!'
                        : 'Invoice Posted Successfully!',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                      color: appPrimaryColor,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isArabic
                        ? 'تم تحديث دفعات الـ FIFO، وتحديث حساب المورد، وإنشاء القيد المحاسبي المتوازن بنجاح.'
                        : 'FIFO batches, supplier balance, and balanced ledger entry updated successfully.',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 14,
                      color: Colors.black87,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: appSecondaryColor,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      onPressed: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        Navigator.pop(dialogContext);
                        if (mounted) {
                          context.pop();
                        }
                      },
                      child: Text(
                        isArabic ? 'العودة للسجل' : 'Back to Log',
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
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
    } catch (e) {
      if (loadingDialogOpen && mounted) {
        loadingDialogOpen = false;
        Navigator.of(context).pop();
      }
      if (mounted) {
        final String cleanError =
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              cleanError.isNotEmpty
                  ? cleanError
                  : (isArabic
                  ? 'حدث خطأ أثناء الترحيل'
                  : 'Error while posting invoice'),
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
            backgroundColor: alertRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _addNewItemManually() {
    setState(() => _extractedItems.add(_getDefaultItem()));
    HapticFeedback.lightImpact();
  }

  void _removeItem(int index) {
    final PurchaseJsonMap removed = _extractedItems[index];
    setState(() => _extractedItems.removeAt(index));
    _disposeItemControllers(removed, deferred: true);
    HapticFeedback.lightImpact();
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';

    if (_isLoadingCategories) {
      return Scaffold(
        backgroundColor: appBackgroundColor,
        body: Center(
          child: CircularProgressIndicator(color: appSecondaryColor),
        ),
      );
    }

    return Directionality(
      textDirection: context.appDirection,
      child: GestureDetector(
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: Scaffold(
          backgroundColor: appBackgroundColor,
          appBar: AppBar(
            automaticallyImplyLeading: false,
            leading: (!isArabic && Navigator.canPop(context))
                ? IconButton(
              icon: const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: Colors.white,
                size: 22,
              ),
              onPressed: () => Navigator.pop(context),
            )
                : null,
            title: Text(
              context.tr(
                'مراجعة وتسكين الفاتورة',
                'Review & Map Invoice',
              ),
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                fontSize: 18,
                color: Colors.white,
              ),
            ),
            centerTitle: true,
            backgroundColor: appPrimaryColor,
            elevation: 0,
            actions: (isArabic && Navigator.canPop(context))
                ? [
              Directionality(
                textDirection: TextDirection.ltr,
                child: IconButton(
                  icon: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              const SizedBox(width: 8),
            ]
                : null,
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  elevation: 4,
                  shadowColor: appPrimaryColor.withValues(alpha: 0.2),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          context.tr(
                            'بيانات الفاتورة والمورد',
                            'Invoice & Supplier Details',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: appSecondaryColor,
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _supplierController,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          minLines: 1,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                          decoration: InputDecoration(
                            labelText: context.tr(
                              'اسم المورد',
                              'Supplier Name',
                            ),
                            labelStyle: TextStyle(
                              color: appSecondaryColor,
                              fontSize: 12,
                              fontFamily: 'Cairo',
                            ),
                            suffixIcon: IconButton(
                              tooltip: context.tr(
                                'اختر من الموردين المسجلين',
                                'Select registered supplier',
                              ),
                              icon: Icon(
                                Icons.storefront,
                                color: appSecondaryColor,
                                size: 20,
                              ),
                              onPressed: _showSupplierPickerModal,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: appSecondaryColor,
                                width: 2,
                              ),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 10,
                              horizontal: 8,
                            ),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _invoiceNoController,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                                decoration: InputDecoration(
                                  labelText: context.tr(
                                    'رقم الفاتورة',
                                    'Invoice Number',
                                  ),
                                  labelStyle: TextStyle(
                                    color: appSecondaryColor,
                                    fontSize: 13,
                                    fontFamily: 'Cairo',
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(
                                      color: appSecondaryColor,
                                      width: 2,
                                    ),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                    horizontal: 8,
                                  ),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _dateController,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                                readOnly: true,
                                onTap: () => _selectDate(context),
                                decoration: InputDecoration(
                                  labelText: context.tr(
                                    'تاريخ الفاتورة',
                                    'Invoice Date',
                                  ),
                                  labelStyle: TextStyle(
                                    color: appSecondaryColor,
                                    fontSize: 13,
                                    fontFamily: 'Cairo',
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(
                                      color: appSecondaryColor,
                                      width: 2,
                                    ),
                                  ),
                                  suffixIcon: Icon(
                                    Icons.calendar_month,
                                    color: appSecondaryColor,
                                    size: 18,
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                    horizontal: 8,
                                  ),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: () => _showProfitMarginModal(),
                            icon: const Icon(Icons.percent_rounded, size: 18),
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _currentGlobalMargin == null
                                    ? context.tr(
                                  'نسبة الربح العامة للفاتورة (اضغط للتطبيق)',
                                  'Global Invoice Profit Margin (Tap to apply)',
                                )
                                    : (isArabic
                                    ? 'نسبة الربح المطبقة: ${context.fmtNum(_formatNumber(_currentGlobalMargin))}% (اضغط للتغيير)'
                                    : 'Applied Margin: ${_formatNumber(_currentGlobalMargin)}% (Tap to change)'),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _currentGlobalMargin == null
                                  ? Colors.teal
                                  : Colors.teal.shade700,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(
                                  color: Colors.teal.shade200,
                                  width: 1.5,
                                ),
                              ),
                              padding: const EdgeInsets.symmetric(
                                vertical: 10,
                                horizontal: 10,
                              ),
                              elevation: 0,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _extractedItems.length,
                  itemBuilder: (context, index) {
                    final PurchaseJsonMap item = _extractedItems[index];
                    final bool isNew = item['isNewProduct'] == true;
                    final bool isAutoMatched = item['isAutoMatched'] == true;
                    final bool isCustom = item['isCustomMargin'] == true;
                    final Object? rawSuggested = item['suggestedMatch'];
                    final PurchaseJsonMap? suggestedMatch = rawSuggested is Map
                        ? PurchaseJsonMap.from(rawSuggested)
                        : null;

                    final String itemName =
                    (item['nameController'] as TextEditingController)
                        .text
                        .trim();
                    final bool isItemComplete = itemName.isNotEmpty &&
                        item['mainCategory'] != null &&
                        item['subCategory'] != null;

                    final int qtyCarton = int.tryParse(
                      (item['qtyController'] as TextEditingController).text,
                    ) ??
                        0;
                    int conversionFactor = int.tryParse(
                      (item['conversionFactorController']
                      as TextEditingController)
                          .text,
                    ) ??
                        1;
                    if (conversionFactor <= 0) conversionFactor = 1;
                    final int totalPieces = qtyCarton * conversionFactor;

                    final double cartonPrice = double.tryParse(
                      (item['priceController'] as TextEditingController)
                          .text,
                    ) ??
                        0.0;
                    final double landedUnitCost = _computeLandedUnitCost(item);
                    final double previousCost =
                    _getSafeDouble(item['lastCostPrice']);
                    final double sellingPrice = double.tryParse(
                      (item['sellingPriceController']
                      as TextEditingController)
                          .text,
                    ) ??
                        0.0;

                    final PriceAnomalyResult? anomaly =
                    PurchaseService.checkPriceAnomaly(
                      newUnitCost: landedUnitCost,
                      previousUnitCost: previousCost,
                      sellingPrice: sellingPrice,
                      itemName: itemName,
                    );

                    final Color cardBorderColor = !isItemComplete
                        ? alertRed
                        : (anomaly != null && anomaly.hasAnyWarning)
                        ? alertRed
                        : (suggestedMatch != null
                        ? appSecondaryColor
                        : (isNew ? appSecondaryColor : successGreen));

                    return Card(
                      key: ValueKey(item['_id']),
                      color: Colors.white,
                      margin: const EdgeInsets.only(bottom: 16),
                      elevation: 3,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: cardBorderColor, width: 2),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        color: appPrimaryColor,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Center(
                                        child: Text(
                                          context.fmtNum(index + 1),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        color: Colors.red,
                                      ),
                                      onPressed: () {
                                        FocusManager.instance.primaryFocus
                                            ?.unfocus();
                                        _removeItem(index);
                                      },
                                    ),
                                  ],
                                ),
                                InkWell(
                                  onTap: () {
                                    if (!isNew) {
                                      setState(
                                            () => _markItemAsIndependent(item),
                                      );
                                    } else {
                                      _showManualProductLinkModal(item);
                                    }
                                  },
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (isAutoMatched || !isNew)
                                          ? successGreen.withValues(alpha: 0.15)
                                          : appSecondaryColor.withValues(
                                        alpha: 0.15,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          isAutoMatched
                                              ? Icons.auto_awesome
                                              : (isNew
                                              ? Icons.link_rounded
                                              : Icons.link_off_rounded),
                                          size: 16,
                                          color: (isAutoMatched || !isNew)
                                              ? successGreen
                                              : appSecondaryColor,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          !isNew
                                              ? context.tr(
                                            'مربوط (اضغط للفصل)',
                                            'Linked (Tap to unlink)',
                                          )
                                              : (item['forceNewProduct'] == true
                                              ? context.tr(
                                            'منتج مستقل ✓',
                                            'Independent ✓',
                                          )
                                              : context.tr(
                                            'جديد (ربط بمنتج)',
                                            'New (Link)',
                                          )),
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: (isAutoMatched || !isNew)
                                                ? successGreen
                                                : appSecondaryColor,
                                            fontWeight: FontWeight.bold,
                                            fontFamily: 'Cairo',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            // تنبيه مطابقة التكرار مع زر Modal القرار
                            if (suggestedMatch != null && isNew) ...[
                              const SizedBox(height: 10),
                              InkWell(
                                onTap: () => _showDuplicateDecisionModal(
                                  item,
                                  suggestedMatch,
                                ),
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.shade50,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: appSecondaryColor,
                                      width: 1.3,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.warning_amber_rounded,
                                        color: appSecondaryColor,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          isArabic
                                              ? '${item['matchReasonAr']}: يشبه "${suggestedMatch['name']}" — اضغط لاتخاذ قرار (دمج / مستقل)'
                                              : '${item['matchReasonEn']}: matches "${suggestedMatch['name']}" — Tap to decide',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.bold,
                                            color: appPrimaryColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],

                            // تنبيه شذوذ السعر أو الخسارة المباشر
                            if (anomaly != null && anomaly.hasAnyWarning) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: alertRed.withValues(alpha: 0.7),
                                  ),
                                ),
                                child: Text(
                                  isArabic
                                      ? anomaly.messageAr
                                      : anomaly.messageEn,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: alertRed,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],

                            const SizedBox(height: 12),
                            TextFormField(
                              controller: item['nameController']
                              as TextEditingController,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                              decoration: InputDecoration(
                                labelText:
                                context.tr('اسم الصنف', 'Item Name'),
                                labelStyle: TextStyle(
                                  color: appSecondaryColor,
                                  fontSize: 12,
                                  fontFamily: 'Cairo',
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(
                                    color: appSecondaryColor,
                                    width: 2,
                                  ),
                                ),
                                fillColor: isNew
                                    ? Colors.white
                                    : Colors.grey.shade100,
                                filled: true,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 8,
                                ),
                              ),
                              readOnly: !isNew,
                              onChanged: (value) {
                                item['mappedName'] = value;
                                setState(() => _evaluateMatchForItem(item));
                              },
                            ),
                            const SizedBox(height: 8),

                            // حقول الباركود والماركة والموديل لمطابقة الـ 3 مستويات
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: item['barcodeController']
                                    as TextEditingController,
                                    readOnly: !isNew,
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.5,
                                    ),
                                    decoration: InputDecoration(
                                      labelText:
                                      context.tr('باركود', 'Barcode'),
                                      isDense: true,
                                      contentPadding:
                                      const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 8,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    onChanged: (_) => setState(
                                          () => _evaluateMatchForItem(item),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: TextFormField(
                                    controller: item['brandController']
                                    as TextEditingController,
                                    readOnly: !isNew,
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.5,
                                    ),
                                    decoration: InputDecoration(
                                      labelText: context.tr('ماركة', 'Brand'),
                                      isDense: true,
                                      contentPadding:
                                      const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 8,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    onChanged: (_) => setState(
                                          () => _evaluateMatchForItem(item),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: TextFormField(
                                    controller: item['modelController']
                                    as TextEditingController,
                                    readOnly: !isNew,
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.5,
                                    ),
                                    decoration: InputDecoration(
                                      labelText: context.tr('موديل', 'Model'),
                                      isDense: true,
                                      contentPadding:
                                      const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 8,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    onChanged: (_) => setState(
                                          () => _evaluateMatchForItem(item),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: item['qtyController']
                                    as TextEditingController,
                                    keyboardType: TextInputType.number,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: Colors.teal,
                                    ),
                                    decoration: InputDecoration(
                                      labelText: context.tr(
                                        'الكمية (كرتونة)',
                                        'Qty (Cartons)',
                                      ),
                                      labelStyle: const TextStyle(
                                        fontSize: 12,
                                        fontFamily: 'Cairo',
                                      ),
                                      isDense: true,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(
                                          color: appSecondaryColor,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                    onChanged: (_) {
                                      _recalculateAutoMargins();
                                      _updateTotal();
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    controller:
                                    item['conversionFactorController']
                                    as TextEditingController,
                                    keyboardType: TextInputType.number,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    decoration: InputDecoration(
                                      labelText: context.tr(
                                        'القطع بالكرتونة',
                                        'Units / Carton',
                                      ),
                                      labelStyle: const TextStyle(
                                        fontSize: 12,
                                        fontFamily: 'Cairo',
                                      ),
                                      hintText: context.tr(
                                        'مثال: 12',
                                        'e.g., 12',
                                      ),
                                      isDense: true,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(
                                          color: appSecondaryColor,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                    onChanged: (_) {
                                      _recalculateAutoMargins();
                                      _updateTotal();
                                    },
                                  ),
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 8.0,
                                bottom: 8.0,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.inventory_2_rounded,
                                    size: 14,
                                    color: Colors.grey.shade600,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isArabic
                                        ? 'إجمالي عدد القطع = ${context.fmtNum(totalPieces)} قطعة'
                                        : 'Total Units = $totalPieces pcs',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.grey.shade700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    children: [
                                      TextFormField(
                                        controller: item['priceController']
                                        as TextEditingController,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(
                                          decimal: true,
                                        ),
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                        decoration: InputDecoration(
                                          labelText: context.tr(
                                            'سعر الشراء (للكرتونة)',
                                            'Cost / Carton',
                                          ),
                                          labelStyle: const TextStyle(
                                            fontSize: 11,
                                            fontFamily: 'Cairo',
                                          ),
                                          isDense: true,
                                          border: OutlineInputBorder(
                                            borderRadius:
                                            BorderRadius.circular(8),
                                          ),
                                          focusedBorder: OutlineInputBorder(
                                            borderRadius:
                                            BorderRadius.circular(8),
                                            borderSide: BorderSide(
                                              color: appSecondaryColor,
                                              width: 2,
                                            ),
                                          ),
                                        ),
                                        onChanged: (_) {
                                          _recalculateAutoMargins();
                                          _updateTotal();
                                        },
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          top: 4.0,
                                        ),
                                        child: Text(
                                          isArabic
                                              ? 'تكلفة FIFO للقطعة = ${context.fmtNum(_formatNumber(landedUnitCost))} $currency'
                                              : 'FIFO Unit Cost = ${_formatNumber(landedUnitCost)} $currency',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.blue.shade700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.center,
                                    children: [
                                      Row(
                                        mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              context.tr(
                                                'سعر البيع (للقطعة)',
                                                'Sell / Unit',
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontFamily: 'Cairo',
                                                fontSize: 11,
                                                fontWeight: FontWeight.w900,
                                                color: appSecondaryColor,
                                              ),
                                            ),
                                          ),
                                          InkWell(
                                            onTap: () => _showProfitMarginModal(
                                              targetItemIndex: index,
                                            ),
                                            child: Container(
                                              padding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: isCustom
                                                    ? Colors.orange.shade700
                                                    : Colors.teal,
                                                borderRadius:
                                                BorderRadius.circular(6),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(
                                                    Icons.percent_rounded,
                                                    size: 10,
                                                    color: Colors.white,
                                                  ),
                                                  const SizedBox(width: 2),
                                                  Text(
                                                    item['itemMargin'] != null
                                                        ? context.fmtNum(
                                                      _formatNumber(
                                                        item['itemMargin'],
                                                      ),
                                                    )
                                                        : context.tr(
                                                      'نسبة',
                                                      'Margin',
                                                    ),
                                                    style: const TextStyle(
                                                      fontFamily: 'Cairo',
                                                      fontSize: 10,
                                                      fontWeight:
                                                      FontWeight.bold,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      TextFormField(
                                        controller:
                                        item['sellingPriceController']
                                        as TextEditingController,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(
                                          decimal: true,
                                        ),
                                        textAlign: TextAlign.center,
                                        onChanged: (_) => _updateTotal(),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontFamily: 'Cairo',
                                          fontSize: 16,
                                          color: Colors.black87,
                                        ),
                                        decoration: InputDecoration(
                                          contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 12,
                                          ),
                                          filled: true,
                                          fillColor: isCustom
                                              ? Colors.orange
                                              .withValues(alpha: 0.12)
                                              : Colors.orange
                                              .withValues(alpha: 0.08),
                                          border: OutlineInputBorder(
                                            borderRadius:
                                            BorderRadius.circular(10),
                                            borderSide: BorderSide.none,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 24),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  context.tr(
                                    'إجمالي قيمة الصنف:',
                                    'Item Total Value:',
                                  ),
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                    color: Colors.grey,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '${context.fmtNum(_formatNumber(cartonPrice * qtyCarton))} $currency',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 14,
                                    color: appPrimaryColor,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: appPrimaryColor.withValues(alpha: 0.02),
                                border: Border.all(
                                  color: appSecondaryColor.withValues(
                                    alpha: 0.4,
                                  ),
                                ),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    context.tr(
                                      'التصنيف المحاسبي والمخزني:',
                                      'Accounting & Stock Category:',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: appSecondaryColor,
                                      fontFamily: 'Cairo',
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: InkWell(
                                          onTap: !isNew
                                              ? null
                                              : () => _showCategorySelector(
                                            item,
                                            true,
                                          ),
                                          borderRadius:
                                          BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 10,
                                            ),
                                            decoration: BoxDecoration(
                                              border: Border.all(
                                                color: Colors.grey.shade400,
                                              ),
                                              borderRadius:
                                              BorderRadius.circular(8),
                                              color: isNew
                                                  ? Colors.white
                                                  : Colors.grey.shade100,
                                            ),
                                            child: Row(
                                              mainAxisAlignment:
                                              MainAxisAlignment
                                                  .spaceBetween,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    item['mainCategory']
                                                        ?.toString() ??
                                                        context.tr(
                                                          'التصنيف الأساسي',
                                                          'Main Category',
                                                        ),
                                                    style: TextStyle(
                                                      fontFamily: 'Cairo',
                                                      fontSize: 12,
                                                      fontWeight:
                                                      FontWeight.bold,
                                                      color: isNew
                                                          ? Colors.black87
                                                          : Colors.grey,
                                                    ),
                                                    overflow:
                                                    TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                const Icon(
                                                  Icons.keyboard_arrow_down,
                                                  color: Colors.grey,
                                                  size: 20,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (isNew) ...[
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          width: 40,
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            icon: Icon(
                                              Icons.add_circle,
                                              color: appSecondaryColor,
                                              size: 28,
                                            ),
                                            onPressed: () =>
                                                _addNewMainCategory(item),
                                            tooltip: context.tr(
                                              'إضافة تصنيف',
                                              'Add Category',
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: InkWell(
                                          onTap: !isNew
                                              ? null
                                              : () => _showCategorySelector(
                                            item,
                                            false,
                                          ),
                                          borderRadius:
                                          BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 10,
                                            ),
                                            decoration: BoxDecoration(
                                              border: Border.all(
                                                color: Colors.grey.shade400,
                                              ),
                                              borderRadius:
                                              BorderRadius.circular(8),
                                              color: isNew
                                                  ? Colors.white
                                                  : Colors.grey.shade100,
                                            ),
                                            child: Row(
                                              mainAxisAlignment:
                                              MainAxisAlignment
                                                  .spaceBetween,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    item['subCategory']
                                                        ?.toString() ??
                                                        context.tr(
                                                          'التصنيف الفرعي',
                                                          'Subcategory',
                                                        ),
                                                    style: TextStyle(
                                                      fontFamily: 'Cairo',
                                                      fontSize: 12,
                                                      fontWeight:
                                                      FontWeight.bold,
                                                      color: isNew
                                                          ? Colors.black87
                                                          : Colors.grey,
                                                    ),
                                                    overflow:
                                                    TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                const Icon(
                                                  Icons.keyboard_arrow_down,
                                                  color: Colors.grey,
                                                  size: 20,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (isNew) ...[
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          width: 40,
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            icon: Icon(
                                              Icons.add_circle,
                                              color: appSecondaryColor,
                                              size: 28,
                                            ),
                                            onPressed: () => _addNewSubCategory(
                                              item['mainCategory'].toString(),
                                              item,
                                            ),
                                            tooltip: context.tr(
                                              'إضافة تصنيف',
                                              'Add Subcategory',
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),

                Padding(
                  padding: const EdgeInsets.only(bottom: 16.0),
                  child: OutlinedButton.icon(
                    onPressed: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      _addNewItemManually();
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: appPrimaryColor,
                      side: BorderSide(color: appPrimaryColor, width: 2),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.add),
                    label: Text(
                      context.tr(
                        'إضافة صنف جديد للفاتورة',
                        'Add New Item to Invoice',
                      ),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),

                // بطاقة الخصم والضريبة والنولون ومطابقة رياضيات الفاتورة
                if (_extractedItems.isNotEmpty)
                  Card(
                    elevation: 3,
                    margin: const EdgeInsets.only(bottom: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: appPrimaryColor, width: 1.5),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            context.tr(
                              'التسوية المالية وتوزيع التكاليف على الـ FIFO',
                              'Financial Totals & FIFO Cost Allocation',
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 14.5,
                              color: appPrimaryColor,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _discountController,
                                  keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  onChanged: (_) {
                                    _recalculateAutoMargins();
                                    _updateTotal();
                                  },
                                  decoration: InputDecoration(
                                    labelText: context.tr('الخصم', 'Discount'),
                                    labelStyle: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                    ),
                                    filled: true,
                                    fillColor: appBackgroundColor,
                                    suffixIcon: IconButton(
                                      icon: Icon(
                                        _isDiscountPercent
                                            ? Icons.percent_rounded
                                            : Icons.payments_outlined,
                                        size: 18,
                                      ),
                                      onPressed: () {
                                        setState(() {
                                          _isDiscountPercent =
                                          !_isDiscountPercent;
                                          _recalculateAutoMargins();
                                        });
                                      },
                                    ),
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
                                  controller: _taxController,
                                  keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  onChanged: (_) {
                                    _recalculateAutoMargins();
                                    _updateTotal();
                                  },
                                  decoration: InputDecoration(
                                    labelText:
                                    context.tr('ضريبة (%)', 'Tax (%)'),
                                    labelStyle: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                    ),
                                    filled: true,
                                    fillColor: appBackgroundColor,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _shippingController,
                                  keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  onChanged: (_) {
                                    _recalculateAutoMargins();
                                    _updateTotal();
                                  },
                                  decoration: InputDecoration(
                                    labelText: context.tr(
                                      'شحن / نولون (ج.م)',
                                      'Freight / Shipping',
                                    ),
                                    labelStyle: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                    ),
                                    prefixIcon: const Icon(
                                      Icons.local_shipping_outlined,
                                      size: 18,
                                    ),
                                    filled: true,
                                    fillColor: appBackgroundColor,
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
                                  controller: _printedTotalController,
                                  keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  onChanged: (_) => _updateTotal(),
                                  decoration: InputDecoration(
                                    labelText: context.tr(
                                      'الإجمالي المطبوع (للمطابقة)',
                                      'Printed Total (Verify)',
                                    ),
                                    labelStyle: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.5,
                                    ),
                                    filled: true,
                                    fillColor: appBackgroundColor,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            activeThumbColor: appSecondaryColor,
                            title: Text(
                              context.tr(
                                'توزيع الخصم على تكلفة الـ FIFO (إيقافه = خصم مكتسب)',
                                'Distribute discount into FIFO cost (OFF = Earned Discount)',
                              ),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            value: _distributeDiscountToFifo,
                            onChanged: (value) {
                              setState(() {
                                _distributeDiscountToFifo = value;
                                _recalculateAutoMargins();
                              });
                            },
                          ),
                          if (_shippingAmount > 0)
                            SwitchListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              activeThumbColor: appSecondaryColor,
                              title: Text(
                                context.tr(
                                  'النولون مضاف على فاتورة المورد (إيقافه = مدفوع كاش خارجي)',
                                  'Freight on supplier bill (OFF = Paid external cash)',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              value: _shippingIncludedInSupplierBill,
                              onChanged: (value) => setState(
                                    () => _shippingIncludedInSupplierBill = value,
                              ),
                            ),
                          const Divider(height: 18),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                context.tr(
                                  'صافي مستحق المورد:',
                                  'Supplier Net Payable:',
                                ),
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: appPrimaryColor,
                                ),
                              ),
                              Text(
                                '${context.fmtNum(_formatNumber(_finalSupplierPayable))} $currency',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.w900,
                                  fontSize: 18,
                                  color: appSecondaryColor,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                context.tr(
                                  'قيمة المخزون المُرحّلة (FIFO):',
                                  'Inventory Value Posted (FIFO):',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  color: Colors.grey,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                '${context.fmtNum(_formatNumber(_inventoryTargetValue))} $currency',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13,
                                  color: Colors.teal,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                Container(
                  margin: const EdgeInsets.only(bottom: 40),
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _approveAndSaveInvoice,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: appSecondaryColor,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: const Icon(Icons.save_alt, color: Colors.white),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        isArabic
                            ? 'تأكيد وحفظ الفاتورة (${context.fmtNum(_formatNumber(_finalSupplierPayable))} $currency)'
                            : 'Confirm & Save Invoice (${_formatNumber(_finalSupplierPayable)} $currency)',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          fontFamily: 'Cairo',
                        ),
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
}