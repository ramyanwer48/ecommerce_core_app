import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../purchases/services/purchase_service.dart';

class ManualPurchaseScreen extends StatefulWidget {
  const ManualPurchaseScreen({super.key});

  @override
  State<ManualPurchaseScreen> createState() => _ManualPurchaseScreenState();
}

class _ManualPurchaseScreenState extends State<ManualPurchaseScreen> {
  static const String _suppliersCollection = 'suppliers';

  final TextEditingController _supplierController = TextEditingController();
  final TextEditingController _invoiceNumberController =
  TextEditingController();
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

  final List<PurchaseJsonMap> _invoiceItems = [];
  bool _isSaving = false;

  final ScrollController _scrollController = ScrollController();

  double? _currentGlobalMargin;

  PurchaseStringList _suggestedSuppliers = [];
  PurchaseStringList _suggestedInvoiceNumbers = [];
  PurchaseStringList _suggestedProductNames = [];
  PurchaseStringList _suggestedQuantities = [];
  PurchaseStringList _suggestedPrices = [];

  List<PurchaseJsonMap> _allRegisteredProducts = [];

  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;
  final Color bgSoftColor = const Color(0xFFF4F7FB);
  final Color alertRed = Colors.red.shade600;
  final Color successGreen = const Color(0xFF10B981);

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

  void _disposeItemResources(PurchaseJsonMap item, {bool deferred = false}) {
    final List<TextEditingController?> controllers = [
      item['qtyController'] as TextEditingController?,
      item['conversionFactorController'] as TextEditingController?,
      item['priceController'] as TextEditingController?,
      item['sellingPriceController'] as TextEditingController?,
      item['nameController'] as TextEditingController?,
      item['barcodeController'] as TextEditingController?,
      item['brandController'] as TextEditingController?,
      item['modelController'] as TextEditingController?,
    ];
    final List<FocusNode?> focusNodes = [
      item['nameFocus'] as FocusNode?,
      item['qtyFocus'] as FocusNode?,
      item['convFocus'] as FocusNode?,
      item['priceFocus'] as FocusNode?,
      item['sellFocus'] as FocusNode?,
    ];

    void disposeNow() {
      for (final controller in controllers) {
        try {
          controller?.dispose();
        } catch (_) {}
      }
      for (final node in focusNodes) {
        try {
          node?.dispose();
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
    _selectedDate = DateTime.now();
    _dateController = TextEditingController(
      text: _formatDisplayDate(_selectedDate),
    );
    _loadRegisteredProducts();
  }

  Future<void> _loadRegisteredProducts() async {
    try {
      final snapshot =
      await FirebaseFirestore.instance.collection('products').get();
      if (!mounted) return;
      _allRegisteredProducts = snapshot.docs.map((doc) {
        final PurchaseJsonMap data = PurchaseJsonMap.from(doc.data());
        data['id'] = doc.id;
        return data;
      }).toList();
    } catch (e) {
      debugPrint('Error loading products: $e');
    }
  }

  @override
  void dispose() {
    _supplierController.dispose();
    _invoiceNumberController.dispose();
    _dateController.dispose();
    _discountController.dispose();
    _taxController.dispose();
    _shippingController.dispose();
    _printedTotalController.dispose();
    _scrollController.dispose();
    for (final item in _invoiceItems) {
      _disposeItemResources(item);
    }
    super.dispose();
  }

  double _getSafeDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim()) ?? 0.0;
  }

  String _formatNumber(dynamic value) {
    if (value == null) return '0';
    final double? number = double.tryParse(value.toString());
    if (number == null) return value.toString();
    if (number == number.toInt()) {
      return number.toInt().toString();
    }
    return number.toStringAsFixed(2);
  }

  double get _grossAmount {
    return _invoiceItems.fold(0.0, (totalSum, item) {
      final double price = double.tryParse(
        (item['priceController'] as TextEditingController).text,
      ) ??
          0.0;
      final int quantity = int.tryParse(
        (item['qtyController'] as TextEditingController).text,
      ) ??
          0;
      return totalSum + (price * quantity);
    });
  }

  double get _discountAmount {
    final double discountVal =
        double.tryParse(_discountController.text) ?? 0.0;
    if (discountVal <= 0) return 0.0;
    final double computed =
    _isDiscountPercent ? _grossAmount * (discountVal / 100.0) : discountVal;
    return computed.clamp(0.0, _grossAmount).toDouble();
  }

  double get _taxAmount {
    final double taxPercent = double.tryParse(_taxController.text) ?? 0.0;
    if (taxPercent <= 0) return 0.0;
    return (_grossAmount - _discountAmount) * (taxPercent / 100.0);
  }

  double get _shippingAmount {
    final double value = double.tryParse(_shippingController.text) ?? 0.0;
    return value < 0 ? 0.0 : value;
  }

  double get _baseNetAmount {
    return (_grossAmount - _discountAmount) + _taxAmount;
  }

  double get _finalSupplierPayable {
    return _shippingIncludedInSupplierBill
        ? _baseNetAmount + _shippingAmount
        : _baseNetAmount;
  }

  double get _inventoryTargetValue {
    return _distributeDiscountToFifo
        ? _baseNetAmount + _shippingAmount
        : _baseNetAmount + _discountAmount + _shippingAmount;
  }

  /// حساب التكلفة الصافية للقطعة (FIFO) بعد توزيع النولون والضريبة والخصم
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
    final double gross = _grossAmount;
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
    final double sellingPrice = unitCost + (unitCost * (percentage / 100.0));
    (item['sellingPriceController'] as TextEditingController).text =
        _formatNumber(sellingPrice);
  }

  void _recalculateAutoMargins() {
    for (final item in _invoiceItems) {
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
      for (final item in _invoiceItems) {
        if (item['isCustomMargin'] != true) {
          item['itemMargin'] = percentage;
          _calculateSellingPrice(item, percentage);
        }
      }
    });
    _showCustomSnackBar(
      isArabic
          ? 'تم تطبيق نسبة ${_formatNumber(percentage)}% على الأصناف التلقائية'
          : 'Applied ${_formatNumber(percentage)}% margin to automatic items',
      true,
    );
  }

  void _applyItemProfitMargin(int index, double percentage) {
    final bool isArabic = context.isArabicRead;
    setState(() {
      final PurchaseJsonMap item = _invoiceItems[index];
      item['itemMargin'] = percentage;
      if (_currentGlobalMargin != null && percentage == _currentGlobalMargin) {
        item['isCustomMargin'] = false;
      } else {
        item['isCustomMargin'] = true;
      }
      _calculateSellingPrice(item, percentage);
    });
    _showCustomSnackBar(
      isArabic
          ? 'تم تثبيت نسبة ${_formatNumber(percentage)}% لهذا الصنف'
          : 'Set ${_formatNumber(percentage)}% margin for this item',
      true,
    );
  }

  void _showProfitMarginModal({int? targetItemIndex}) {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    const List<double> presetMargins = [
      10,
      15,
      20,
      25,
      30,
      40,
      50,
      75,
      100,
      150,
      200,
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
                          color: primaryNavy,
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
                        backgroundColor: bgSoftColor,
                        foregroundColor: primaryNavy,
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
                        '${context.fmtNum(_formatNumber(margin))}%',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  )
                      .toList(),
                ),
                const Divider(height: 30),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showCustomPercentageDialog(
                      targetItemIndex: targetItemIndex,
                    );
                  },
                  icon: Icon(Icons.add_rounded, color: brandOrange),
                  label: Text(
                    isArabic
                        ? 'إضافة نسبة مخصصة...'
                        : 'Add Custom Margin...',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      color: brandOrange,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: brandOrange),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    minimumSize: const Size(double.infinity, 45),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showCustomPercentageDialog({int? targetItemIndex}) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController customController = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            isArabic ? 'نسبة ربح مخصصة' : 'Custom Profit Margin',
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
            ),
          ),
          content: TextField(
            controller: customController,
            keyboardType:
            const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: isArabic
                  ? 'أدخل النسبة المئوية (مثال: 13.5)'
                  : 'Enter percentage (e.g., 13.5)',
              labelStyle: const TextStyle(fontFamily: 'Cairo'),
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                isArabic ? 'إلغاء' : 'Cancel',
                style: const TextStyle(fontFamily: 'Cairo'),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                final double? value = double.tryParse(customController.text);
                if (value != null) {
                  Navigator.pop(ctx);
                  if (targetItemIndex == null) {
                    _applyGlobalProfitMargin(value);
                  } else {
                    _applyItemProfitMargin(targetItemIndex, value);
                  }
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: brandOrange),
              child: Text(
                isArabic ? 'تطبيق' : 'Apply',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    ).whenComplete(() => _disposeControllerSafely(customController));
  }

  void _showSupplierPickerModal() {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
                color: primaryNavy,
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
                      child: CircularProgressIndicator(color: brandOrange),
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
                        leading: Icon(Icons.storefront, color: brandOrange),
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

  Future<void> _selectDate(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2101),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: ColorScheme.light(
            primary: primaryNavy,
            onPrimary: Colors.white,
            onSurface: Colors.black,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
        _dateController.text = _formatDisplayDate(picked);
      });
    }
  }

  Future<void> _extractTextFromClipboard() async {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    final ClipboardData? clipboardData =
    await Clipboard.getData(Clipboard.kTextPlain);

    if (clipboardData == null ||
        clipboardData.text == null ||
        clipboardData.text!.trim().isEmpty) {
      _showCustomSnackBar(
        isArabic ? 'الحافظة فارغة!' : 'Clipboard is empty!',
        false,
      );
      return;
    }

    final String text = clipboardData.text!;
    _suggestedSuppliers.clear();
    _suggestedInvoiceNumbers.clear();
    _suggestedProductNames.clear();
    _suggestedQuantities.clear();
    _suggestedPrices.clear();

    final PurchaseStringList lines = text.split(RegExp(r'\r?\n'));

    for (final line in lines) {
      String cleanLine = line.trim();
      if (cleanLine.isEmpty) continue;

      if (RegExp(
        r'(?:مورد|المورد|للمورد|شركة|محلات|مؤسسة|العميل)[\s:*-]*(.+)',
      ).hasMatch(cleanLine)) {
        final String supplierName = cleanLine
            .replaceAll(
          RegExp(
            r'(اسم|المورد|للمورد|شركة|محلات|مؤسسة|العميل|جديد|:|-|\(|\))',
          ),
          '',
        )
            .trim();
        if (supplierName.length > 2 &&
            !RegExp(r'^\d+$').hasMatch(supplierName)) {
          _suggestedSuppliers.add(supplierName);
        }
        continue;
      }

      final Match? invoiceMatch = RegExp(
        r'(?:فاتورة|رقم|inv|invoice)[\s:#*-]*([a-zA-Z0-9-]+)',
        caseSensitive: false,
      ).firstMatch(cleanLine);
      if (invoiceMatch != null) {
        final String invNumber = invoiceMatch.group(1)!.trim();
        if (invNumber.length > 2 &&
            !RegExp(r'^(202[0-9]|203[0-9])$').hasMatch(invNumber)) {
          _suggestedInvoiceNumbers.add(invNumber);
          cleanLine = cleanLine.replaceAll(invNumber, '').trim();
        }
      }

      if (RegExp(
        r'(تاريخ|وقت|إجمالي|اجمالي|صافي|خصم|ضريبة|تليفون|هاتف|توقيع|مدفوع|متبقي|مطلوب|ملاحظة|النظام|المقترح|تغير|تكلفة|مشتريات|سابقة)',
      ).hasMatch(cleanLine)) {
        continue;
      }

      final RegExp numRegex = RegExp(r'\b\d+(\.\d+)?\b');
      final Iterable<Match> numMatches = numRegex.allMatches(cleanLine);
      for (final match in numMatches) {
        final double? value = double.tryParse(match.group(0)!);
        if (value != null) {
          if (value > 100 || match.group(0)!.contains('.')) {
            _suggestedPrices.add(_formatNumber(value));
          } else if (value > 0 && value <= 100) {
            _suggestedQuantities.add(_formatNumber(value));
          }
        }
      }

      String productNameOnly = cleanLine
          .replaceAll(numRegex, '')
          .replaceAll(RegExp(r'[-=*_:/\\+!@#(),\[\]]+'), ' ')
          .replaceAll(
        RegExp(
          r'\b(قطعة|كرتونة|كيس|جنيه|ج\.م|egp|كمية|شراء|بيع|سعر|بوصة|م|سم|كجم|جم|لتر|ملي)\b',
          caseSensitive: false,
        ),
        '',
      )
          .trim();

      productNameOnly = productNameOnly.replaceAll(RegExp(r'\s+'), ' ');

      if (productNameOnly.length > 3 &&
          RegExp(r'[a-zA-Zأ-ي]{3,}').hasMatch(productNameOnly)) {
        if (!RegExp(
          r'^(ح ب|بدل|سعر|بيع|شراء|اجمالي|خصم|ضريبة|صافي|مجموع|فاتورة|رقم)$',
        ).hasMatch(productNameOnly)) {
          _suggestedProductNames.add(productNameOnly);
        }
      }
    }

    _suggestedSuppliers = _suggestedSuppliers.toSet().toList();
    _suggestedInvoiceNumbers = _suggestedInvoiceNumbers.toSet().toList();
    _suggestedProductNames = _suggestedProductNames.toSet().toList();
    _suggestedQuantities = _suggestedQuantities.toSet().toList();
    _suggestedPrices = _suggestedPrices.toSet().toList();

    setState(() {});

    if (_suggestedProductNames.isEmpty &&
        _suggestedPrices.isEmpty &&
        _suggestedSuppliers.isEmpty) {
      _showCustomSnackBar(
        isArabic
            ? 'لم يتم العثور على بيانات مفيدة في النص'
            : 'No useful data found in clipboard text',
        false,
      );
    } else {
      _showCustomSnackBar(
        isArabic
            ? 'تم تفريغ الفاتورة بنجاح'
            : 'Invoice data extracted successfully',
        true,
      );
      _addNewInlineProduct();
    }
  }

  void _clearForm() {
    final List<PurchaseJsonMap> oldItems = List<PurchaseJsonMap>.from(
      _invoiceItems,
    );
    setState(() {
      _supplierController.clear();
      _invoiceNumberController.clear();
      _discountController.text = '0';
      _taxController.text = '0';
      _shippingController.text = '0';
      _printedTotalController.clear();
      _distributeDiscountToFifo = true;
      _shippingIncludedInSupplierBill = false;
      _currentGlobalMargin = null;
      _selectedDate = DateTime.now();
      _dateController.text = _formatDisplayDate(_selectedDate);

      _suggestedSuppliers.clear();
      _suggestedInvoiceNumbers.clear();
      _suggestedProductNames.clear();
      _suggestedQuantities.clear();
      _suggestedPrices.clear();
      _invoiceItems.clear();
    });
    for (final item in oldItems) {
      _disposeItemResources(item, deferred: true);
    }
  }

  void _showCustomSnackBar(String message, bool isSuccess) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isSuccess
                  ? Icons.check_circle_rounded
                  : Icons.error_outline_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: isSuccess ? successGreen : alertRed,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        margin: const EdgeInsets.all(20),
      ),
    );
  }

  /// Modal لاختيار القيم المستخرجة من الحافظة (بدون أي Dropdown / PopupMenu)
  void _showSmartPickerModal(
      TextEditingController controller,
      String fieldCategory,
      bool isItemName,
      ) {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();

    PurchaseStringList sourceList = [];
    String modalTitle = '';
    IconData titleIcon = Icons.list;

    switch (fieldCategory) {
      case 'supplier':
        sourceList = _suggestedSuppliers;
        modalTitle =
        isArabic ? 'أسماء الموردين المستخرجة' : 'Extracted Suppliers';
        titleIcon = Icons.store_mall_directory_rounded;
        break;
      case 'invoice':
        sourceList = _suggestedInvoiceNumbers;
        modalTitle = isArabic
            ? 'أرقام الفواتير المستخرجة'
            : 'Extracted Invoice Numbers';
        titleIcon = Icons.receipt_long_rounded;
        break;
      case 'product':
        sourceList = _suggestedProductNames;
        modalTitle =
        isArabic ? 'أسماء الأصناف المستخرجة' : 'Extracted Product Names';
        titleIcon = Icons.inventory_2_rounded;
        break;
      case 'qty':
        sourceList = _suggestedQuantities;
        modalTitle = isArabic ? 'الكميات المستخرجة' : 'Extracted Quantities';
        titleIcon = Icons.production_quantity_limits_rounded;
        break;
      case 'price':
        sourceList = _suggestedPrices;
        modalTitle = isArabic ? 'الأسعار المستخرجة' : 'Extracted Prices';
        titleIcon = Icons.monetization_on_rounded;
        break;
    }

    sourceList = sourceList.toSet().toList();

    if (sourceList.isEmpty) {
      _showCustomSnackBar(
        isArabic
            ? 'لم يتم العثور على بيانات نظيفة لهذه الخانة'
            : 'No extracted values found for this field',
        false,
      );
      return;
    }

    showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      backgroundColor: Colors.white,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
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
                  Icon(titleIcon, color: brandOrange, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      modalTitle,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: primaryNavy,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 18),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: sourceList.length,
                  itemBuilder: (_, idx) {
                    final String val = sourceList[idx];
                    return ListTile(
                      leading: Icon(
                        (fieldCategory == 'price' ||
                            fieldCategory == 'qty' ||
                            fieldCategory == 'invoice')
                            ? Icons.tag_rounded
                            : Icons.label_important_rounded,
                        color: brandOrange,
                        size: 18,
                      ),
                      title: Text(
                        val,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: primaryNavy,
                        ),
                      ),
                      onTap: () => Navigator.pop(ctx, val),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ).then((String? value) {
      if (value == null || !mounted) return;
      controller.text = value;
      controller.selection = TextSelection.collapsed(offset: value.length);

      if (isItemName) {
        final int currentIndex = _invoiceItems
            .indexWhere((item) => item['nameController'] == controller);
        if (currentIndex != -1 &&
            _invoiceItems[currentIndex]['isNewProduct'] == true) {
          final PurchaseJsonMap currentItem = _invoiceItems[currentIndex];
          currentItem['mappedName'] = value;
          currentItem['displayName'] = value;
          currentItem['rawAiName'] = value;

          final int internalExistIndex = _invoiceItems.indexWhere(
                (item) =>
            PurchaseService.normalizeSearchText(
              (item['mappedName'] ?? '').toString(),
            ) ==
                PurchaseService.normalizeSearchText(value) &&
                _invoiceItems.indexOf(item) != currentIndex,
          );
          if (internalExistIndex != -1) {
            final PurchaseJsonMap removed =
            _invoiceItems.removeAt(currentIndex);
            _disposeItemResources(removed, deferred: true);
            _showInternalDuplicateWarning(internalExistIndex, value);
          } else {
            _evaluateMatchForItem(currentItem);
          }
        }
      }

      _recalculateAutoMargins();
      setState(() {});
      FocusManager.instance.primaryFocus?.unfocus();
    });
  }

  Widget? _buildSmartIcon(
      TextEditingController controller, {
        required String fieldCategory,
        bool isItemName = false,
      }) {
    bool hasData = false;
    switch (fieldCategory) {
      case 'supplier':
        hasData = _suggestedSuppliers.isNotEmpty;
        break;
      case 'invoice':
        hasData = _suggestedInvoiceNumbers.isNotEmpty;
        break;
      case 'product':
        hasData = _suggestedProductNames.isNotEmpty;
        break;
      case 'qty':
        hasData = _suggestedQuantities.isNotEmpty;
        break;
      case 'price':
        hasData = _suggestedPrices.isNotEmpty;
        break;
    }

    if (!hasData) return null;

    return IconButton(
      icon: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.blue.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(
          Icons.touch_app_rounded,
          color: Colors.blue,
          size: 20,
        ),
      ),
      tooltip: context.tr(
        'اختيار من التفريغ',
        'Pick from extracted data',
      ),
      onPressed: () =>
          _showSmartPickerModal(controller, fieldCategory, isItemName),
    );
  }

  /// ربط صنف بمنتج مسجل كدفعة FIFO جديدة
  void _linkItemToExistingProduct(
      PurchaseJsonMap item,
      PurchaseJsonMap dbProduct, {
        int matchLevel = 0,
        String reasonAr = '',
        String reasonEn = '',
      }) {
    final String name = (dbProduct['name'] ?? '').toString();
    item['isNewProduct'] = false;
    item['forceNewProduct'] = false;
    item['mappedId'] = dbProduct['id'];
    item['mappedName'] = name;
    item['displayName'] = name;
    item['rawAiName'] = name;
    item['mainCategory'] = (dbProduct['category'] ?? 'الكل').toString();
    item['subCategory'] = (dbProduct['subCategory'] ?? 'الكل').toString();
    item['lastCostPrice'] = _getSafeDouble(dbProduct['costPrice']);
    item['suggestedMatch'] = null;
    item['matchLevel'] = matchLevel;
    item['matchReasonAr'] = reasonAr;
    item['matchReasonEn'] = reasonEn;

    (item['nameController'] as TextEditingController).text = name;
    if (dbProduct['barcode'] != null &&
        dbProduct['barcode'].toString().trim().isNotEmpty) {
      (item['barcodeController'] as TextEditingController).text =
          dbProduct['barcode'].toString().trim();
    }
    if (dbProduct['brand'] != null &&
        dbProduct['brand'].toString().trim().isNotEmpty) {
      (item['brandController'] as TextEditingController).text =
          dbProduct['brand'].toString().trim();
    }
    if (dbProduct['modelNumber'] != null &&
        dbProduct['modelNumber'].toString().trim().isNotEmpty) {
      (item['modelController'] as TextEditingController).text =
          dbProduct['modelNumber'].toString().trim();
    }

    final double currentPriceField = double.tryParse(
      (item['priceController'] as TextEditingController).text,
    ) ??
        0.0;
    if (currentPriceField <= 0 && _getSafeDouble(dbProduct['costPrice']) > 0) {
      (item['priceController'] as TextEditingController).text =
          _formatNumber(dbProduct['costPrice']);
    }

    final double currentSellField = double.tryParse(
      (item['sellingPriceController'] as TextEditingController).text,
    ) ??
        0.0;
    if (currentSellField <= 0 && _getSafeDouble(dbProduct['price']) > 0) {
      (item['sellingPriceController'] as TextEditingController).text =
          _formatNumber(dbProduct['price']);
    }

    final Object? rawImages = dbProduct['imageUrls'];
    if (rawImages is List) {
      item['imageUrls'] = rawImages
          .map((e) => e?.toString().trim() ?? '')
          .where((u) => u.isNotEmpty)
          .toList();
    } else if (dbProduct['imageUrl'] != null &&
        dbProduct['imageUrl'].toString().trim().isNotEmpty) {
      item['imageUrls'] = <String>[dbProduct['imageUrl'].toString().trim()];
    }
  }

  /// فصل الصنف كمنتج مستقل (مواصفة / حالة مختلفة)
  void _markItemAsIndependent(PurchaseJsonMap item) {
    item['isNewProduct'] = true;
    item['forceNewProduct'] = true;
    item['mappedId'] = null;
    item['suggestedMatch'] = null;
    item['matchLevel'] = 0;
    item['matchReasonAr'] = '';
    item['matchReasonEn'] = '';
    item['lastCostPrice'] = 0.0;
  }

  /// تشغيل محرك المطابقة بـ 3 مستويات على صنف واحد
  void _evaluateMatchForItem(PurchaseJsonMap item) {
    if (item['forceNewProduct'] == true || item['isNewProduct'] != true) {
      return;
    }

    final ProductMatchResult? match = PurchaseService.findProductMatch(
      existingProducts: _allRegisteredProducts,
      name: (item['nameController'] as TextEditingController).text,
      barcode: (item['barcodeController'] as TextEditingController).text,
      brand: (item['brandController'] as TextEditingController).text,
      modelNumber: (item['modelController'] as TextEditingController).text,
    );

    if (match == null) {
      item['suggestedMatch'] = null;
      item['matchLevel'] = 0;
      item['matchReasonAr'] = '';
      item['matchReasonEn'] = '';
    } else {
      item['suggestedMatch'] = match.product;
      item['matchLevel'] = match.level;
      item['matchReasonAr'] = match.reasonAr;
      item['matchReasonEn'] = match.reasonEn;
    }
  }

  /// Modal قرار الأدمن للتكرار (دمج كدفعة FIFO جديدة أم منتج مستقل لمواصفة/حالة مختلفة)
  void _showDuplicateDecisionModal(
      PurchaseJsonMap item,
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
                    color: brandOrange,
                    size: 26,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'قرار مطابقة التكرار (${item['matchReasonAr']})'
                          : 'Duplicate Decision (${item['matchReasonEn']})',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: primaryNavy,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: bgSoftColor,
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
                      (item['nameController'] as TextEditingController).text,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: primaryNavy,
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
                          ? 'المخزون: ${context.fmtNum(matchedProduct['stockQuantity'] ?? 0)} • آخر تكلفة: ${context.fmtNum(_formatNumber(matchedProduct['costPrice'] ?? 0))} $currency • البيع: ${context.fmtNum(_formatNumber(matchedProduct['price'] ?? 0))} $currency'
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
                      item,
                      matchedProduct,
                      matchLevel: item['matchLevel'] as int? ?? 2,
                      reasonAr: item['matchReasonAr']?.toString() ?? '',
                      reasonEn: item['matchReasonEn']?.toString() ?? '',
                    );
                  });
                  Navigator.pop(ctx);
                  _showCustomSnackBar(
                    isArabic
                        ? 'تم ربط الصنف كدفعة FIFO جديدة!'
                        : 'Linked as new FIFO batch!',
                    true,
                  );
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
                  setState(() => _markItemAsIndependent(item));
                  Navigator.pop(ctx);
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: primaryNavy,
                  side: BorderSide(color: primaryNavy, width: 1.5),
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

  void _attachItemListeners(PurchaseJsonMap item) {
    void onCostOrConversionChanged() {
      _recalculateAutoMargins();
      _updateTotal();
    }

    (item['priceController'] as TextEditingController)
        .addListener(onCostOrConversionChanged);
    (item['conversionFactorController'] as TextEditingController)
        .addListener(onCostOrConversionChanged);
    (item['qtyController'] as TextEditingController)
        .addListener(onCostOrConversionChanged);
  }

  void _openMultiSelectProductsDialog() {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    FocusManager.instance.primaryFocus?.unfocus();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final List<PurchaseJsonMap> tempSelectedProducts = [];

        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Directionality(
              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                height: MediaQuery.of(context).size.height * 0.85,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
                  children: [
                    const SizedBox(height: 16),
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
                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const SizedBox(width: 32),
                          Expanded(
                            child: Text(
                              isArabic
                                  ? 'تحديد الأصناف للفاتورة'
                                  : 'Select Invoice Items',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.w900,
                                fontSize: 18,
                                color: primaryNavy,
                              ),
                            ),
                          ),
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(6),
                              border:
                              Border.all(color: primaryNavy, width: 1.5),
                            ),
                            child: IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                color: primaryNavy,
                                size: 16,
                              ),
                              onPressed: () => Navigator.pop(sheetCtx),
                              padding: EdgeInsets.zero,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 10),
                    Expanded(
                      child: StreamBuilder<QuerySnapshot>(
                        stream: FirebaseFirestore.instance
                            .collection('products')
                            .snapshots(),
                        builder: (context, snapshot) {
                          if (!snapshot.hasData) {
                            return Center(
                              child: CircularProgressIndicator(
                                color: primaryNavy,
                              ),
                            );
                          }
                          final products = snapshot.data!.docs;
                          if (products.isEmpty) {
                            return Center(
                              child: Text(
                                isArabic
                                    ? 'لا توجد منتجات مسجلة.'
                                    : 'No registered products found.',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  color: Colors.grey,
                                ),
                              ),
                            );
                          }

                          return ListView.builder(
                            itemCount: products.length,
                            itemBuilder: (context, index) {
                              final doc = products[index];
                              final Object? rawData = doc.data();
                              final PurchaseJsonMap data = rawData is Map
                                  ? PurchaseJsonMap.from(rawData)
                                  : PurchaseJsonMap();

                              final bool isAlreadyInInvoice = _invoiceItems.any(
                                    (item) => item['mappedId'] == doc.id,
                              );
                              final bool isSelectedHere =
                              tempSelectedProducts.any(
                                    (item) => item['mappedId'] == doc.id,
                              );
                              final bool isChecked =
                                  isAlreadyInInvoice || isSelectedHere;

                              String? thumbUrl;
                              final Object? rawImgs = data['imageUrls'];
                              if (rawImgs is List && rawImgs.isNotEmpty) {
                                thumbUrl = rawImgs.first?.toString();
                              } else if (data['imageUrl'] != null &&
                                  data['imageUrl'].toString().isNotEmpty) {
                                thumbUrl = data['imageUrl'].toString();
                              }

                              final String nameAr =
                              (data['name'] ?? '').toString();
                              final String nameEn =
                              (data['nameEn'] ?? '').toString().trim();
                              final String displayName = isArabic
                                  ? nameAr
                                  : (nameEn.isNotEmpty ? nameEn : nameAr);

                              return CheckboxListTile(
                                activeColor: primaryNavy,
                                checkColor: Colors.white,
                                secondary: thumbUrl != null &&
                                    thumbUrl.isNotEmpty
                                    ? ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.network(
                                    thumbUrl,
                                    width: 45,
                                    height: 45,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Container(
                                      width: 45,
                                      height: 45,
                                      color: bgSoftColor,
                                      child: Icon(
                                        Icons.inventory_2_rounded,
                                        color: primaryNavy.withValues(
                                          alpha: 0.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                                    : Container(
                                  width: 45,
                                  height: 45,
                                  decoration: BoxDecoration(
                                    color: bgSoftColor,
                                    borderRadius:
                                    BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    Icons.inventory_2_rounded,
                                    color: primaryNavy.withValues(
                                      alpha: 0.5,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  displayName,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: isAlreadyInInvoice
                                        ? Colors.grey
                                        : primaryNavy,
                                  ),
                                ),
                                subtitle: Text(
                                  isArabic
                                      ? 'السعر الحالي: ${context.fmtNum(_formatNumber(data['costPrice'] ?? 0))} $currency'
                                      : 'Current Cost: ${_formatNumber(data['costPrice'] ?? 0)} $currency',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                                value: isChecked,
                                onChanged: isAlreadyInInvoice
                                    ? null
                                    : (bool? value) {
                                  setSheetState(() {
                                    if (value == true) {
                                      final PurchaseStringList urls = [];
                                      if (rawImgs is List) {
                                        for (final u in rawImgs) {
                                          final s =
                                              u?.toString().trim() ?? '';
                                          if (s.isNotEmpty) urls.add(s);
                                        }
                                      } else if (data['imageUrl'] !=
                                          null &&
                                          data['imageUrl']
                                              .toString()
                                              .trim()
                                              .isNotEmpty) {
                                        urls.add(
                                          data['imageUrl']
                                              .toString()
                                              .trim(),
                                        );
                                      }

                                      tempSelectedProducts.add(
                                        PurchaseJsonMap.from({
                                          'mappedId': doc.id,
                                          'mappedName': nameAr,
                                          'displayName': displayName,
                                          'barcode':
                                          (data['barcode'] ?? '')
                                              .toString(),
                                          'brand': (data['brand'] ?? '')
                                              .toString(),
                                          'modelNumber':
                                          (data['modelNumber'] ?? '')
                                              .toString(),
                                          'category':
                                          data['category'] ?? 'الكل',
                                          'subCategory':
                                          data['subCategory'] ??
                                              'الكل',
                                          'lastCostPrice': _getSafeDouble(
                                            data['costPrice'],
                                          ),
                                          'lastSellingPrice':
                                          _getSafeDouble(
                                            data['price'],
                                          ),
                                          'imageUrls': urls,
                                        }),
                                      );
                                    } else {
                                      tempSelectedProducts.removeWhere(
                                            (item) =>
                                        item['mappedId'] == doc.id,
                                      );
                                    }
                                  });
                                },
                              );
                            },
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryNavy,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            elevation: 0,
                          ),
                          onPressed: () {
                            setState(() {
                              for (final product in tempSelectedProducts) {
                                final PurchaseJsonMap newItem =
                                PurchaseJsonMap.from({
                                  'mappedName': product['mappedName'],
                                  'displayName': product['displayName'],
                                  'rawAiName': product['mappedName'],
                                  'mappedId': product['mappedId'],
                                  'isNewProduct': false,
                                  'forceNewProduct': false,
                                  'suggestedMatch': null,
                                  'matchLevel': 0,
                                  'matchReasonAr': '',
                                  'matchReasonEn': '',
                                  'lastCostPrice': product['lastCostPrice'],
                                  'mainCategory': product['category'],
                                  'subCategory': product['subCategory'],
                                  'imageUrls': product['imageUrls'],
                                  'itemMargin': _currentGlobalMargin,
                                  'isCustomMargin': false,
                                  'nameController': TextEditingController(
                                    text: (product['mappedName'] ?? '')
                                        .toString(),
                                  ),
                                  'barcodeController': TextEditingController(
                                    text: (product['barcode'] ?? '').toString(),
                                  ),
                                  'brandController': TextEditingController(
                                    text: (product['brand'] ?? '').toString(),
                                  ),
                                  'modelController': TextEditingController(
                                    text: (product['modelNumber'] ?? '')
                                        .toString(),
                                  ),
                                  'conversionFactorController':
                                  TextEditingController(text: '1'),
                                  'qtyController':
                                  TextEditingController(text: '1'),
                                  'priceController': TextEditingController(
                                    text: _formatNumber(
                                      product['lastCostPrice'],
                                    ),
                                  ),
                                  'sellingPriceController':
                                  TextEditingController(
                                    text: _formatNumber(
                                      product['lastSellingPrice'],
                                    ),
                                  ),
                                  'nameFocus': FocusNode(),
                                  'qtyFocus': FocusNode(),
                                  'convFocus': FocusNode(),
                                  'priceFocus': FocusNode(),
                                  'sellFocus': FocusNode(),
                                });

                                _attachItemListeners(newItem);
                                _invoiceItems.add(newItem);
                              }
                            });
                            Navigator.pop(sheetCtx);
                          },
                          child: Text(
                            isArabic
                                ? 'إضافة (${context.fmtNum(tempSelectedProducts.length)}) منتج للفاتورة'
                                : 'Add (${tempSelectedProducts.length}) Items to Invoice',
                            style: const TextStyle(
                              color: Colors.white,
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _addNewInlineProduct() {
    FocusManager.instance.primaryFocus?.unfocus();

    setState(() {
      final PurchaseJsonMap newItem = PurchaseJsonMap.from({
        'mappedName': '',
        'displayName': '',
        'rawAiName': '',
        'mappedId': null,
        'isNewProduct': true,
        'forceNewProduct': false,
        'suggestedMatch': null,
        'matchLevel': 0,
        'matchReasonAr': '',
        'matchReasonEn': '',
        'lastCostPrice': 0.0,
        'mainCategory': 'الكل',
        'subCategory': 'الكل',
        'imageUrls': <String>[],
        'itemMargin': _currentGlobalMargin,
        'isCustomMargin': false,
        'nameController': TextEditingController(),
        'barcodeController': TextEditingController(),
        'brandController': TextEditingController(),
        'modelController': TextEditingController(),
        'conversionFactorController': TextEditingController(text: '1'),
        'qtyController': TextEditingController(text: '1'),
        'priceController': TextEditingController(text: '0'),
        'sellingPriceController': TextEditingController(text: '0'),
        'nameFocus': FocusNode(),
        'qtyFocus': FocusNode(),
        'convFocus': FocusNode(),
        'priceFocus': FocusNode(),
        'sellFocus': FocusNode(),
      });

      _attachItemListeners(newItem);
      _invoiceItems.add(newItem);
    });
  }

  void _showInternalDuplicateWarning(int existingIndex, String productName) {
    final bool isArabic = context.isArabicRead;
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            isArabic ? 'صنف مكرر بالفاتورة' : 'Duplicate Item in Invoice',
            style: const TextStyle(
              fontFamily: 'Cairo',
              color: Colors.orange,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            isArabic
                ? 'الصنف "$productName" مضاف بالفعل في هذه الفاتورة. هل تريد زيادة كميته بمقدار 1 بدلاً من إضافته كسطر جديد؟'
                : 'Item "$productName" is already in this invoice. Increase its quantity by 1 instead of adding a new row?',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                isArabic ? 'إلغاء' : 'Cancel',
                style: const TextStyle(fontFamily: 'Cairo'),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  final int currentQuantity = int.tryParse(
                    (_invoiceItems[existingIndex]['qtyController']
                    as TextEditingController)
                        .text,
                  ) ??
                      0;
                  (_invoiceItems[existingIndex]['qtyController']
                  as TextEditingController)
                      .text = (currentQuantity + 1).toString();
                });
                Navigator.pop(ctx);
                _showCustomSnackBar(
                  isArabic
                      ? 'تم زيادة الكمية بنجاح'
                      : 'Quantity increased successfully',
                  true,
                );
              },
              style: ElevatedButton.styleFrom(backgroundColor: brandOrange),
              child: Text(
                isArabic ? 'زيادة الكمية' : 'Increase Qty',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// بوابة التدقيق والأمان قبل الاعتماد (شذوذ السعر + الخسارة + مطابقة الإجمالي + التكرارات غير المحسومة)
  Future<bool> _confirmSafetyAuditBeforeSave() async {
    final bool isArabic = context.isArabicRead;
    final PurchaseStringList warnings = [];

    final double printedTotal =
        double.tryParse(_printedTotalController.text.trim()) ?? 0.0;
    if (printedTotal > 0 && (printedTotal - _finalSupplierPayable).abs() > 1.0) {
      warnings.add(
        isArabic
            ? '• فرق في رياضيات الفاتورة: الصافي المحسوب (${_formatNumber(_finalSupplierPayable)}) يختلف عن الإجمالي المطبوع (${_formatNumber(printedTotal)}) بفارق ${_formatNumber((printedTotal - _finalSupplierPayable).abs())}.'
            : '• Invoice math mismatch: Calculated net (${_formatNumber(_finalSupplierPayable)}) differs from printed total (${_formatNumber(printedTotal)}).',
      );
    }

    for (int i = 0; i < _invoiceItems.length; i++) {
      final PurchaseJsonMap item = _invoiceItems[i];
      final String name = item['isNewProduct'] == true
          ? (item['nameController'] as TextEditingController).text.trim()
          : (item['displayName'] ?? item['mappedName'] ?? '').toString().trim();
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
                        color: primaryNavy,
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
                            color: brandOrange.withValues(alpha: 0.6),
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
                        backgroundColor: brandOrange,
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

  Future<void> _saveInvoice() async {
    if (_isSaving) return;
    final bool isArabic = context.isArabicRead;

    if (_supplierController.text.trim().isEmpty) {
      _showCustomSnackBar(
        isArabic ? 'يجب إدخال اسم المورد' : 'Supplier name is required',
        false,
      );
      return;
    }
    if (_invoiceNumberController.text.trim().isEmpty) {
      _showCustomSnackBar(
        isArabic ? 'رقم الفاتورة مطلوب' : 'Invoice number is required',
        false,
      );
      return;
    }
    if (_invoiceItems.isEmpty) {
      _showCustomSnackBar(
        isArabic
            ? 'الفاتورة فارغة، أضف أصنافاً'
            : 'Invoice is empty, add items first',
        false,
      );
      return;
    }

    for (final item in _invoiceItems) {
      if (item['isNewProduct'] == true &&
          (item['nameController'] as TextEditingController)
              .text
              .trim()
              .isEmpty) {
        _showCustomSnackBar(
          isArabic
              ? 'يوجد صنف جديد بدون اسم، يرجى كتابة اسمه'
              : 'A new item has no name, please enter it',
          false,
        );
        return;
      }

      final double price = double.tryParse(
        (item['priceController'] as TextEditingController).text,
      ) ??
          0.0;
      final int quantity = int.tryParse(
        (item['qtyController'] as TextEditingController).text,
      ) ??
          0;
      final int conversion = int.tryParse(
        (item['conversionFactorController'] as TextEditingController).text,
      ) ??
          1;

      if (price <= 0 || quantity <= 0 || conversion <= 0) {
        _showCustomSnackBar(
          isArabic
              ? 'تأكد من صحة كميات وأسعار الصنف'
              : 'Please check item quantities and prices',
          false,
        );
        return;
      }
    }

    final bool auditOk = await _confirmSafetyAuditBeforeSave();
    if (!auditOk || !mounted) return;

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _isSaving = true);

    try {
      final List<PurchaseJsonMap> finalItemsToSave = _invoiceItems
          .map(
            (item) => PurchaseJsonMap.from({
          'mappedName': item['isNewProduct'] == true
              ? (item['nameController'] as TextEditingController)
              .text
              .trim()
              : item['mappedName'],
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
        invoiceNumber: _invoiceNumberController.text.trim(),
        invoiceDate: _selectedDate,
        items: finalItemsToSave,
        source: 'manual_clipboard_smart',
        discountAmount: _discountAmount,
        taxAmount: _taxAmount,
        landedShippingCost: _shippingAmount,
        distributeDiscountToFifo: _distributeDiscountToFifo,
        shippingIncludedInSupplierBill: _shippingIncludedInSupplierBill,
        netPayableOverride: _baseNetAmount,
      );

      if (mounted) {
        _showCustomSnackBar(
          isArabic
              ? 'تم اعتماد الفاتورة وتحديث الـ FIFO بنجاح'
              : 'Invoice approved and FIFO updated successfully',
          true,
        );
        _clearForm();
        await _loadRegisteredProducts();
      }
    } catch (e) {
      if (mounted) {
        final String cleanError =
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
        _showCustomSnackBar(
          cleanError.isNotEmpty
              ? cleanError
              : (isArabic
              ? 'حدث خطأ أثناء الاعتماد'
              : 'An error occurred while approving'),
          false,
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';

    return Directionality(
      textDirection: context.appDirection,
      child: PopScope(
        canPop: _invoiceItems.isEmpty,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;
          final bool ar = context.isArabicRead;
          final bool? confirm = await showDialog<bool>(
            context: context,
            builder: (ctx) => Directionality(
              textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
              child: Dialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                backgroundColor: Colors.white,
                elevation: 10,
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: brandOrange.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.warning_amber_rounded,
                          color: brandOrange,
                          size: 38,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        ar ? 'تنبيه هام!' : 'Important Notice!',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.w900,
                          fontSize: 20,
                          color: primaryNavy,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        ar
                            ? 'لديك أصناف لم يتم حفظها، هل أنت متأكد من الخروج وفقدان بيانات الفاتورة؟'
                            : 'You have unsaved items. Are you sure you want to exit and lose invoice data?',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 14,
                          color: Colors.grey.shade700,
                          height: 1.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 28),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(
                                  color: Colors.red.shade400,
                                  width: 1.5,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                padding:
                                const EdgeInsets.symmetric(vertical: 12),
                              ),
                              child: Text(
                                ar ? 'خروج' : 'Exit',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  color: Colors.red.shade600,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primaryNavy,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                padding:
                                const EdgeInsets.symmetric(vertical: 12),
                                elevation: 0,
                              ),
                              child: Text(
                                ar ? 'إلغاء' : 'Cancel',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  fontSize: 14,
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
            ),
          );
          if (confirm == true && context.mounted) {
            final List<PurchaseJsonMap> oldItems = List<PurchaseJsonMap>.from(
              _invoiceItems,
            );
            _invoiceItems.clear();
            setState(() {});
            for (final item in oldItems) {
              _disposeItemResources(item, deferred: true);
            }
            Future.delayed(Duration.zero, () {
              if (context.mounted) Navigator.pop(context);
            });
          }
        },
        child: Scaffold(
          backgroundColor: bgSoftColor,
          appBar: AppBar(
            automaticallyImplyLeading: false,
            leading: (!isArabic && Navigator.canPop(context))
                ? IconButton(
              icon: const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: Colors.white,
                size: 22,
              ),
              onPressed: () => Navigator.maybePop(context),
            )
                : null,
            title: Text(
              context.tr(
                'إدخال فاتورة (يدوي)',
                'Manual Purchase Invoice',
              ),
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                fontSize: 18,
                color: Colors.white,
              ),
            ),
            centerTitle: true,
            backgroundColor: primaryNavy,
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
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
              const SizedBox(width: 8),
            ]
                : null,
          ),
          body: GestureDetector(
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: _isSaving
                ? Center(child: CircularProgressIndicator(color: brandOrange))
                : SingleChildScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment:
                          MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                context.tr(
                                  'بيانات الفاتورة',
                                  'Invoice Details',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: Colors.black87,
                                ),
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: _extractTextFromClipboard,
                              icon: const Icon(
                                Icons.content_paste_rounded,
                                size: 16,
                              ),
                              label: Text(
                                context.tr(
                                  'تفريغ من الحافظة',
                                  'Paste from Clipboard',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor:
                                primaryNavy.withValues(alpha: 0.1),
                                foregroundColor: primaryNavy,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _supplierController,
                          maxLines: 2,
                          minLines: 1,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                          decoration: InputDecoration(
                            labelText: context.tr(
                              'اسم المورد / الشركة',
                              'Supplier / Company Name',
                            ),
                            labelStyle: const TextStyle(
                              fontSize: 13,
                              color: Colors.grey,
                              fontFamily: 'Cairo',
                            ),
                            prefixIcon: Icon(
                              Icons.store_rounded,
                              color: primaryNavy,
                            ),
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_buildSmartIcon(
                                  _supplierController,
                                  fieldCategory: 'supplier',
                                ) !=
                                    null)
                                  _buildSmartIcon(
                                    _supplierController,
                                    fieldCategory: 'supplier',
                                  )!,
                                IconButton(
                                  tooltip: context.tr(
                                    'اختر من الموردين المسجلين',
                                    'Select registered supplier',
                                  ),
                                  icon: Icon(
                                    Icons.storefront_rounded,
                                    color: brandOrange,
                                  ),
                                  onPressed: _showSupplierPickerModal,
                                ),
                              ],
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                            filled: true,
                            fillColor: bgSoftColor,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _invoiceNumberController,
                          keyboardType: TextInputType.text,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            labelText: context.tr(
                              'رقم الفاتورة (مطلوب)',
                              'Invoice Number (Required)',
                            ),
                            labelStyle: const TextStyle(
                              fontSize: 13,
                              color: Colors.grey,
                              fontFamily: 'Cairo',
                            ),
                            prefixIcon: const Icon(
                              Icons.numbers_rounded,
                              color: Colors.grey,
                            ),
                            suffixIcon: _buildSmartIcon(
                              _invoiceNumberController,
                              fieldCategory: 'invoice',
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                            filled: true,
                            fillColor: bgSoftColor,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _dateController,
                          readOnly: true,
                          onTap: () => _selectDate(context),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            labelText: context.tr('التاريخ', 'Date'),
                            labelStyle: const TextStyle(
                              fontSize: 13,
                              color: Colors.grey,
                              fontFamily: 'Cairo',
                            ),
                            prefixIcon: Icon(
                              Icons.calendar_month_rounded,
                              color: brandOrange,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                            filled: true,
                            fillColor: bgSoftColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Column(
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _openMultiSelectProductsDialog,
                          icon: const Icon(
                            Icons.checklist_rtl_rounded,
                            size: 20,
                          ),
                          label: Text(
                            context.tr(
                              'تحديد الأصناف من المخزن',
                              'Select Items from Stock',
                            ),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: Colors.white,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: brandOrange,
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () => _showProfitMarginModal(),
                          icon: const Icon(
                            Icons.percent_rounded,
                            size: 20,
                          ),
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
                                fontSize: 13,
                              ),
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _currentGlobalMargin == null
                                ? Colors.teal
                                : Colors.teal.shade700,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: Colors.teal.shade200,
                                width: 1.5,
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 12,
                            ),
                            elevation: 0,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _invoiceItems.isEmpty
                      ? Container(
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.grey.shade200,
                      ),
                    ),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(
                            Icons.post_add_rounded,
                            size: 60,
                            color: Colors.grey.shade300,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            context.tr(
                              'حدد الأصناف وابدأ التسعير..',
                              'Select items and start pricing..',
                            ),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              color: Colors.grey,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                      : ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _invoiceItems.length,
                    itemBuilder: (context, index) {
                      final PurchaseJsonMap item =
                      _invoiceItems[index];
                      final bool isNew =
                          item['isNewProduct'] == true;
                      final PurchaseStringList productUrls = [];
                      final Object? rawUrls = item['imageUrls'];
                      if (rawUrls is List) {
                        for (final u in rawUrls) {
                          final s = u?.toString().trim() ?? '';
                          if (s.isNotEmpty) productUrls.add(s);
                        }
                      }

                      final bool isCustom =
                          item['isCustomMargin'] == true;
                      final Object? rawSuggested =
                      item['suggestedMatch'];
                      final PurchaseJsonMap? suggestedMatch =
                      rawSuggested is Map
                          ? PurchaseJsonMap.from(rawSuggested)
                          : null;

                      final int qtyCarton = int.tryParse(
                        (item['qtyController']
                        as TextEditingController)
                            .text,
                      ) ??
                          0;
                      int conversionFactor = int.tryParse(
                        (item['conversionFactorController']
                        as TextEditingController)
                            .text,
                      ) ??
                          1;
                      if (conversionFactor <= 0) {
                        conversionFactor = 1;
                      }
                      final int totalPieces =
                          qtyCarton * conversionFactor;

                      final double cartonPrice = double.tryParse(
                        (item['priceController']
                        as TextEditingController)
                            .text,
                      ) ??
                          0.0;
                      final double landedUnitCost =
                      _computeLandedUnitCost(item);
                      final double previousCost =
                      _getSafeDouble(item['lastCostPrice']);
                      final double sellingPrice = double.tryParse(
                        (item['sellingPriceController']
                        as TextEditingController)
                            .text,
                      ) ??
                          0.0;

                      final String existingDisplayName =
                      (item['displayName'] ??
                          item['mappedName'] ??
                          '')
                          .toString();
                      final String currentItemLabel = isNew
                          ? (item['nameController']
                      as TextEditingController)
                          .text
                          .trim()
                          : existingDisplayName;

                      final PriceAnomalyResult? anomaly =
                      PurchaseService.checkPriceAnomaly(
                        newUnitCost: landedUnitCost,
                        previousUnitCost: previousCost,
                        sellingPrice: sellingPrice,
                        itemName: currentItemLabel,
                      );

                      final Color cardBorderColor =
                      (anomaly != null && anomaly.hasAnyWarning)
                          ? alertRed
                          : (isNew
                          ? brandOrange.withValues(
                        alpha: 0.8,
                      )
                          : primaryNavy.withValues(
                        alpha: 0.35,
                      ));

                      return Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: cardBorderColor,
                            width: 2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black
                                  .withValues(alpha: 0.05),
                              blurRadius: 5,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment:
                          CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment:
                              CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 26,
                                  height: 26,
                                  margin:
                                  const EdgeInsetsDirectional
                                      .only(end: 8, top: 4),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: primaryNavy.withValues(
                                      alpha: 0.1,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(
                                    context.fmtNum(index + 1),
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                      color: primaryNavy,
                                    ),
                                  ),
                                ),
                                if (!isNew &&
                                    productUrls.isNotEmpty) ...[
                                  ClipRRect(
                                    borderRadius:
                                    BorderRadius.circular(8),
                                    child: Image.network(
                                      productUrls.first,
                                      width: 45,
                                      height: 45,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                      const SizedBox(),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                    children: [
                                      isNew
                                          ? TextFormField(
                                        controller: item[
                                        'nameController']
                                        as TextEditingController,
                                        focusNode:
                                        item['nameFocus']
                                        as FocusNode,
                                        textInputAction:
                                        TextInputAction
                                            .next,
                                        maxLines: 2,
                                        minLines: 1,
                                        onFieldSubmitted:
                                            (_) => FocusScope
                                            .of(
                                          context,
                                        )
                                            .requestFocus(
                                          item['qtyFocus']
                                          as FocusNode,
                                        ),
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight:
                                          FontWeight.bold,
                                          fontSize: 15,
                                          color: brandOrange,
                                        ),
                                        decoration:
                                        InputDecoration(
                                          hintText:
                                          context.tr(
                                            'اكتب اسم الصنف هنا...',
                                            'Enter item name here...',
                                          ),
                                          hintStyle:
                                          TextStyle(
                                            fontSize: 13,
                                            color: Colors
                                                .grey
                                                .shade400,
                                            fontWeight:
                                            FontWeight
                                                .normal,
                                          ),
                                          filled: true,
                                          fillColor:
                                          bgSoftColor,
                                          contentPadding:
                                          const EdgeInsets
                                              .symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                          border:
                                          OutlineInputBorder(
                                            borderRadius:
                                            BorderRadius
                                                .circular(
                                              10,
                                            ),
                                            borderSide:
                                            BorderSide
                                                .none,
                                          ),
                                          suffixIcon:
                                          _buildSmartIcon(
                                            item['nameController']
                                            as TextEditingController,
                                            fieldCategory:
                                            'product',
                                            isItemName: true,
                                          ),
                                        ),
                                        onChanged: (value) {
                                          item['mappedName'] =
                                              value;
                                          item['displayName'] =
                                              value;
                                          item['rawAiName'] =
                                              value;
                                          setState(
                                                () =>
                                                _evaluateMatchForItem(
                                                  item,
                                                ),
                                          );
                                        },
                                      )
                                          : Text(
                                        existingDisplayName,
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight:
                                          FontWeight.bold,
                                          fontSize: 16,
                                          color: primaryNavy,
                                          height: 1.2,
                                        ),
                                      ),
                                      if (isNew)
                                        Padding(
                                          padding:
                                          const EdgeInsets.only(
                                            top: 4.0,
                                          ),
                                          child: Text(
                                            item['forceNewProduct'] ==
                                                true
                                                ? context.tr(
                                              'منتج مستقل (بموافقة الأدمن) ✓',
                                              'Independent Product ✓',
                                            )
                                                : context.tr(
                                              'صنف جديد',
                                              'New Item',
                                            ),
                                            style: TextStyle(
                                              color: brandOrange,
                                              fontSize: 11,
                                              fontWeight:
                                              FontWeight.bold,
                                              fontFamily: 'Cairo',
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius:
                                    BorderRadius.circular(6),
                                    border: Border.all(
                                      color: Colors.black,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: IconButton(
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      color: Colors.black,
                                      size: 16,
                                    ),
                                    onPressed: () {
                                      FocusManager
                                          .instance.primaryFocus
                                          ?.unfocus();
                                      final PurchaseJsonMap
                                      removed =
                                      _invoiceItems[index];
                                      setState(
                                            () => _invoiceItems
                                            .removeAt(index),
                                      );
                                      _disposeItemResources(
                                        removed,
                                        deferred: true,
                                      );
                                    },
                                    padding: EdgeInsets.zero,
                                  ),
                                ),
                              ],
                            ),

                            // حقول الباركود والماركة والموديل للأصناف الجديدة
                            if (isNew) ...[
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller:
                                      item['barcodeController']
                                      as TextEditingController,
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11.5,
                                      ),
                                      decoration: InputDecoration(
                                        labelText: context.tr(
                                          'باركود',
                                          'Barcode',
                                        ),
                                        isDense: true,
                                        filled: true,
                                        fillColor: bgSoftColor,
                                        contentPadding:
                                        const EdgeInsets
                                            .symmetric(
                                          horizontal: 8,
                                          vertical: 8,
                                        ),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                          BorderRadius.circular(
                                            8,
                                          ),
                                          borderSide:
                                          BorderSide.none,
                                        ),
                                      ),
                                      onChanged: (_) => setState(
                                            () => _evaluateMatchForItem(
                                          item,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: TextFormField(
                                      controller:
                                      item['brandController']
                                      as TextEditingController,
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11.5,
                                      ),
                                      decoration: InputDecoration(
                                        labelText: context.tr(
                                          'ماركة',
                                          'Brand',
                                        ),
                                        isDense: true,
                                        filled: true,
                                        fillColor: bgSoftColor,
                                        contentPadding:
                                        const EdgeInsets
                                            .symmetric(
                                          horizontal: 8,
                                          vertical: 8,
                                        ),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                          BorderRadius.circular(
                                            8,
                                          ),
                                          borderSide:
                                          BorderSide.none,
                                        ),
                                      ),
                                      onChanged: (_) => setState(
                                            () => _evaluateMatchForItem(
                                          item,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: TextFormField(
                                      controller:
                                      item['modelController']
                                      as TextEditingController,
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11.5,
                                      ),
                                      decoration: InputDecoration(
                                        labelText: context.tr(
                                          'موديل',
                                          'Model',
                                        ),
                                        isDense: true,
                                        filled: true,
                                        fillColor: bgSoftColor,
                                        contentPadding:
                                        const EdgeInsets
                                            .symmetric(
                                          horizontal: 8,
                                          vertical: 8,
                                        ),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                          BorderRadius.circular(
                                            8,
                                          ),
                                          borderSide:
                                          BorderSide.none,
                                        ),
                                      ),
                                      onChanged: (_) => setState(
                                            () => _evaluateMatchForItem(
                                          item,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],

                            // تنبيه مطابقة التكرار بـ 3 مستويات + زر Modal القرار
                            if (suggestedMatch != null &&
                                isNew) ...[
                              const SizedBox(height: 10),
                              InkWell(
                                onTap: () =>
                                    _showDuplicateDecisionModal(
                                      item,
                                      suggestedMatch,
                                    ),
                                borderRadius:
                                BorderRadius.circular(10),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.shade50,
                                    borderRadius:
                                    BorderRadius.circular(10),
                                    border: Border.all(
                                      color: brandOrange,
                                      width: 1.3,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons
                                            .warning_amber_rounded,
                                        color: brandOrange,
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
                                            fontWeight:
                                            FontWeight.bold,
                                            color: primaryNavy,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],

                            // تنبيه شذوذ السعر أو الخسارة المباشر
                            if (anomaly != null &&
                                anomaly.hasAnyWarning) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius:
                                  BorderRadius.circular(10),
                                  border: Border.all(
                                    color: alertRed.withValues(
                                      alpha: 0.7,
                                    ),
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

                            const Divider(height: 20),
                            Row(
                              children: [
                                Expanded(
                                  child: _buildCenteredInput(
                                    label: context.tr(
                                      'الكمية (كرتونة)',
                                      'Qty (Cartons)',
                                    ),
                                    controller:
                                    item['qtyController']
                                    as TextEditingController,
                                    focusNode: item['qtyFocus']
                                    as FocusNode,
                                    keyboardType:
                                    TextInputType.number,
                                    textInputAction:
                                    TextInputAction.next,
                                    fieldCategory: 'qty',
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _buildCenteredInput(
                                    label: context.tr(
                                      'القطع بالكرتونة',
                                      'Units / Carton',
                                    ),
                                    controller: item[
                                    'conversionFactorController']
                                    as TextEditingController,
                                    focusNode: item['convFocus']
                                    as FocusNode,
                                    keyboardType:
                                    TextInputType.number,
                                    textInputAction:
                                    TextInputAction.next,
                                    fieldCategory: 'qty',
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
                                mainAxisAlignment:
                                MainAxisAlignment.center,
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
                                      _buildCenteredInput(
                                        label: context.tr(
                                          'سعر الشراء (للكرتونة)',
                                          'Cost / Carton',
                                        ),
                                        controller:
                                        item['priceController']
                                        as TextEditingController,
                                        focusNode:
                                        item['priceFocus']
                                        as FocusNode,
                                        keyboardType:
                                        const TextInputType
                                            .numberWithOptions(
                                          decimal: true,
                                        ),
                                        textInputAction:
                                        TextInputAction.next,
                                        fieldCategory: 'price',
                                      ),
                                      Padding(
                                        padding:
                                        const EdgeInsets.only(
                                          top: 4.0,
                                        ),
                                        child: Text(
                                          isArabic
                                              ? 'تكلفة FIFO للقطعة = ${context.fmtNum(_formatNumber(landedUnitCost))} $currency'
                                              : 'FIFO Unit Cost = ${_formatNumber(landedUnitCost)} $currency',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 11,
                                            fontWeight:
                                            FontWeight.bold,
                                            color: Colors
                                                .blue.shade700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.center,
                                    children: [
                                      Row(
                                        mainAxisAlignment:
                                        MainAxisAlignment
                                            .spaceBetween,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              context.tr(
                                                'سعر البيع (للقطعة)',
                                                'Sell / Unit',
                                              ),
                                              overflow: TextOverflow
                                                  .ellipsis,
                                              style: TextStyle(
                                                fontFamily: 'Cairo',
                                                fontSize: 11,
                                                fontWeight:
                                                FontWeight.w900,
                                                color: brandOrange,
                                              ),
                                            ),
                                          ),
                                          InkWell(
                                            onTap: () =>
                                                _showProfitMarginModal(
                                                  targetItemIndex:
                                                  index,
                                                ),
                                            child: Container(
                                              padding:
                                              const EdgeInsets
                                                  .symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration:
                                              BoxDecoration(
                                                color: isCustom
                                                    ? Colors.orange
                                                    .shade700
                                                    : Colors.teal,
                                                borderRadius:
                                                BorderRadius
                                                    .circular(
                                                  6,
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize:
                                                MainAxisSize
                                                    .min,
                                                children: [
                                                  const Icon(
                                                    Icons
                                                        .percent_rounded,
                                                    size: 10,
                                                    color: Colors
                                                        .white,
                                                  ),
                                                  const SizedBox(
                                                    width: 2,
                                                  ),
                                                  Text(
                                                    item['itemMargin'] !=
                                                        null
                                                        ? context
                                                        .fmtNum(
                                                      _formatNumber(
                                                        item[
                                                        'itemMargin'],
                                                      ),
                                                    )
                                                        : '',
                                                    style:
                                                    const TextStyle(
                                                      fontFamily:
                                                      'Cairo',
                                                      fontSize: 10,
                                                      fontWeight:
                                                      FontWeight
                                                          .bold,
                                                      color: Colors
                                                          .white,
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
                                        controller: item[
                                        'sellingPriceController']
                                        as TextEditingController,
                                        focusNode: item['sellFocus']
                                        as FocusNode,
                                        keyboardType:
                                        const TextInputType
                                            .numberWithOptions(
                                          decimal: true,
                                        ),
                                        textInputAction:
                                        TextInputAction.done,
                                        textAlign: TextAlign.center,
                                        onChanged: (_) =>
                                            _updateTotal(),
                                        style: const TextStyle(
                                          fontWeight:
                                          FontWeight.w900,
                                          fontFamily: 'Cairo',
                                          fontSize: 16,
                                          color: Colors.black87,
                                        ),
                                        decoration: InputDecoration(
                                          contentPadding:
                                          const EdgeInsets
                                              .symmetric(
                                            horizontal: 8,
                                            vertical: 12,
                                          ),
                                          filled: true,
                                          fillColor: isCustom
                                              ? Colors.orange
                                              .withValues(
                                            alpha: 0.12,
                                          )
                                              : Colors.orange
                                              .withValues(
                                            alpha: 0.08,
                                          ),
                                          border:
                                          OutlineInputBorder(
                                            borderRadius:
                                            BorderRadius
                                                .circular(10),
                                            borderSide:
                                            BorderSide.none,
                                          ),
                                        ),
                                        onFieldSubmitted: (_) {
                                          if (isNew) {
                                            _addNewInlineProduct();
                                          } else {
                                            FocusManager
                                                .instance
                                                .primaryFocus
                                                ?.unfocus();
                                          }
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 24),
                            Row(
                              mainAxisAlignment:
                              MainAxisAlignment.spaceBetween,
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
                                    color: primaryNavy,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: ElevatedButton.icon(
                      onPressed: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        _addNewInlineProduct();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryNavy,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      icon: const Icon(
                        Icons.add_circle_outline_rounded,
                        color: Colors.white,
                      ),
                      label: Text(
                        context.tr('إضافة صنف جديد', 'Add New Item'),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (_invoiceItems.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: primaryNavy, width: 2),
                        boxShadow: [
                          BoxShadow(
                            color: primaryNavy.withValues(alpha: 0.08),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _discountController,
                                  keyboardType: const TextInputType
                                      .numberWithOptions(decimal: true),
                                  onChanged: (_) {
                                    _recalculateAutoMargins();
                                    _updateTotal();
                                  },
                                  decoration: InputDecoration(
                                    labelText:
                                    context.tr('الخصم', 'Discount'),
                                    labelStyle: const TextStyle(
                                      fontFamily: 'Cairo',
                                    ),
                                    prefixIcon: const Icon(
                                      Icons.discount_outlined,
                                      color: Colors.green,
                                    ),
                                    suffixIcon: IconButton(
                                      icon: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(
                                          color: Colors.grey.shade200,
                                          borderRadius:
                                          BorderRadius.circular(6),
                                        ),
                                        child: Icon(
                                          _isDiscountPercent
                                              ? Icons.percent_rounded
                                              : Icons.payments_outlined,
                                          size: 16,
                                          color: Colors.black87,
                                        ),
                                      ),
                                      onPressed: () {
                                        setState(() {
                                          _isDiscountPercent =
                                          !_isDiscountPercent;
                                          _recalculateAutoMargins();
                                        });
                                      },
                                    ),
                                    filled: true,
                                    fillColor: bgSoftColor,
                                    border: OutlineInputBorder(
                                      borderRadius:
                                      BorderRadius.circular(12),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _taxController,
                                  keyboardType: const TextInputType
                                      .numberWithOptions(decimal: true),
                                  onChanged: (_) {
                                    _recalculateAutoMargins();
                                    _updateTotal();
                                  },
                                  decoration: InputDecoration(
                                    labelText: context.tr(
                                      'ضريبة (%)',
                                      'Tax (%)',
                                    ),
                                    labelStyle: const TextStyle(
                                      fontFamily: 'Cairo',
                                    ),
                                    prefixIcon: const Icon(
                                      Icons
                                          .account_balance_wallet_outlined,
                                      color: Colors.redAccent,
                                    ),
                                    suffixIcon: const Icon(
                                      Icons.percent_rounded,
                                      size: 16,
                                      color: Colors.grey,
                                    ),
                                    filled: true,
                                    fillColor: bgSoftColor,
                                    border: OutlineInputBorder(
                                      borderRadius:
                                      BorderRadius.circular(12),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _shippingController,
                                  keyboardType: const TextInputType
                                      .numberWithOptions(decimal: true),
                                  onChanged: (_) {
                                    _recalculateAutoMargins();
                                    _updateTotal();
                                  },
                                  decoration: InputDecoration(
                                    labelText: context.tr(
                                      'شحن / نولون',
                                      'Freight / Shipping',
                                    ),
                                    labelStyle: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                    ),
                                    prefixIcon: const Icon(
                                      Icons.local_shipping_outlined,
                                      color: Colors.blueGrey,
                                    ),
                                    filled: true,
                                    fillColor: bgSoftColor,
                                    border: OutlineInputBorder(
                                      borderRadius:
                                      BorderRadius.circular(12),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _printedTotalController,
                                  keyboardType: const TextInputType
                                      .numberWithOptions(decimal: true),
                                  onChanged: (_) => _updateTotal(),
                                  decoration: InputDecoration(
                                    labelText: context.tr(
                                      'المطبوع (للمطابقة)',
                                      'Printed Total',
                                    ),
                                    labelStyle: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                    ),
                                    prefixIcon: const Icon(
                                      Icons.fact_check_outlined,
                                      color: Colors.teal,
                                    ),
                                    filled: true,
                                    fillColor: bgSoftColor,
                                    border: OutlineInputBorder(
                                      borderRadius:
                                      BorderRadius.circular(12),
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
                            activeThumbColor: brandOrange,
                            title: Text(
                              context.tr(
                                'توزيع الخصم على تكلفة الـ FIFO (إيقافه = خصم مكتسب)',
                                'Distribute discount into FIFO (OFF = Earned Discount)',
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
                              activeThumbColor: brandOrange,
                              title: Text(
                                context.tr(
                                  'النولون مضاف على فاتورة المورد (إيقافه = مدفوع كاش خارجي)',
                                  'Freight on supplier bill (OFF = External cash)',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              value: _shippingIncludedInSupplierBill,
                              onChanged: (value) => setState(
                                    () => _shippingIncludedInSupplierBill =
                                    value,
                              ),
                            ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 14),
                            child: Divider(height: 1),
                          ),
                          Row(
                            mainAxisAlignment:
                            MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                context.tr(
                                  'الإجمالي قبل الخصم:',
                                  'Subtotal:',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  color: Colors.grey,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                '${context.fmtNum(_formatNumber(_grossAmount))} $currency',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                            ],
                          ),
                          if (_discountAmount > 0) ...[
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment:
                              MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  context.tr('الخصم:', 'Discount:'),
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    color: Colors.green,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '-${context.fmtNum(_formatNumber(_discountAmount))} $currency',
                                  style: const TextStyle(
                                    color: Colors.green,
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (_taxAmount > 0) ...[
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment:
                              MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  context.tr('الضريبة:', 'Tax:'),
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    color: Colors.red,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '+${context.fmtNum(_formatNumber(_taxAmount))} $currency',
                                  style: const TextStyle(
                                    color: Colors.red,
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (_shippingAmount > 0) ...[
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment:
                              MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  context.tr(
                                    'الشحن / النولون:',
                                    'Freight / Shipping:',
                                  ),
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    color: Colors.blueGrey,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '+${context.fmtNum(_formatNumber(_shippingAmount))} $currency',
                                  style: const TextStyle(
                                    color: Colors.blueGrey,
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment:
                            MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                context.tr(
                                  'قيمة المخزون (FIFO):',
                                  'Inventory Value (FIFO):',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  color: Colors.teal,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5,
                                ),
                              ),
                              Text(
                                '${context.fmtNum(_formatNumber(_inventoryTargetValue))} $currency',
                                style: const TextStyle(
                                  color: Colors.teal,
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                ),
                              ),
                            ],
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 14),
                            child: Divider(height: 1),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF0F4F8),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: primaryNavy,
                                width: 2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: primaryNavy.withValues(
                                    alpha: 0.1,
                                  ),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisAlignment:
                              MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  context.tr(
                                    'الصافي للمورد:',
                                    'Supplier Net:',
                                  ),
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.w900,
                                    fontSize: 18,
                                    color: primaryNavy,
                                  ),
                                ),
                                Text(
                                  '${context.fmtNum(_formatNumber(_finalSupplierPayable))} $currency',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.w900,
                                    fontSize: 24,
                                    color: brandOrange,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 55,
                    child: ElevatedButton.icon(
                      onPressed: (_invoiceItems.isEmpty || _isSaving)
                          ? null
                          : _saveInvoice,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: brandOrange,
                        disabledBackgroundColor:
                        Colors.grey.withValues(alpha: 0.3),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 0,
                      ),
                      icon: const Icon(
                        Icons.check_circle_rounded,
                        color: Colors.white,
                      ),
                      label: Text(
                        context.tr('اعتماد الفاتورة', 'Approve Invoice'),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 300),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCenteredInput({
    required String label,
    required TextEditingController controller,
    required FocusNode focusNode,
    required TextInputType keyboardType,
    required TextInputAction textInputAction,
    required String fieldCategory,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 13,
            fontWeight: FontWeight.w900,
            color: primaryNavy,
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontWeight: FontWeight.w900,
            fontFamily: 'Cairo',
            fontSize: 16,
            color: Colors.black87,
          ),
          decoration: InputDecoration(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
            filled: true,
            fillColor: bgSoftColor,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            suffixIcon: _buildSmartIcon(
              controller,
              fieldCategory: fieldCategory,
            ),
          ),
        ),
      ],
    );
  }
}