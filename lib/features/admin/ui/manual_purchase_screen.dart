import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../purchases/services/purchase_service.dart';

typedef _ItemMap = Map<String, dynamic>;

class ManualPurchaseScreen extends StatefulWidget {
  const ManualPurchaseScreen({super.key});

  @override
  State<ManualPurchaseScreen> createState() => _ManualPurchaseScreenState();
}

class _ManualPurchaseScreenState extends State<ManualPurchaseScreen> {
  static const String _suppliersCollection = 'suppliers';

  final TextEditingController _supplierController = TextEditingController();
  final TextEditingController _invoiceNumberController = TextEditingController();
  late TextEditingController _dateController;
  late DateTime _selectedDate;

  final TextEditingController _discountController =
  TextEditingController(text: '0');
  final TextEditingController _taxController = TextEditingController(text: '0');
  bool _isDiscountPercent = false;

  final List<_ItemMap> _invoiceItems = [];
  bool _isSaving = false;

  final ScrollController _scrollController = ScrollController();

  double? _currentGlobalMargin;

  List<String> _suggestedSuppliers = [];
  List<String> _suggestedInvoiceNumbers = [];
  List<String> _suggestedProductNames = [];
  List<String> _suggestedQuantities = [];
  List<String> _suggestedPrices = [];

  List<_ItemMap> _allRegisteredProducts = [];

  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;
  final Color bgSoftColor = const Color(0xFFF4F7FB);

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime.now();
    _dateController = TextEditingController(
      text:
      "${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}",
    );

    FirebaseFirestore.instance.collection('products').get().then((snapshot) {
      if (mounted) {
        _allRegisteredProducts = snapshot.docs.map((doc) {
          var data = doc.data();
          data['id'] = doc.id;
          return data;
        }).toList();
      }
    });
  }

  @override
  void dispose() {
    _supplierController.dispose();
    _invoiceNumberController.dispose();
    _dateController.dispose();
    _discountController.dispose();
    _taxController.dispose();
    _scrollController.dispose();
    for (var item in _invoiceItems) {
      (item['qtyController'] as TextEditingController?)?.dispose();
      (item['conversionFactorController'] as TextEditingController?)
          ?.dispose();
      (item['priceController'] as TextEditingController?)?.dispose();
      (item['sellingPriceController'] as TextEditingController?)?.dispose();
      (item['nameController'] as TextEditingController?)?.dispose();
      (item['nameFocus'] as FocusNode?)?.dispose();
      (item['qtyFocus'] as FocusNode?)?.dispose();
      (item['convFocus'] as FocusNode?)?.dispose();
      (item['priceFocus'] as FocusNode?)?.dispose();
      (item['sellFocus'] as FocusNode?)?.dispose();
    }
    super.dispose();
  }

  String _formatNumber(dynamic val) {
    if (val == null) return '0';
    double? number = double.tryParse(val.toString());
    if (number == null) return val.toString();
    if (number == number.toInt()) {
      return number.toInt().toString();
    }
    return number.toStringAsFixed(2);
  }

  double get _grossAmount {
    return _invoiceItems.fold(0.0, (totalSum, item) {
      double price = double.tryParse(
        (item['priceController'] as TextEditingController).text,
      ) ??
          0.0;
      int qty = int.tryParse(
        (item['qtyController'] as TextEditingController).text,
      ) ??
          0;
      return totalSum + (price * qty);
    });
  }

  double get _discountAmount {
    double discountVal = double.tryParse(_discountController.text) ?? 0.0;
    if (_isDiscountPercent) {
      return _grossAmount * (discountVal / 100);
    }
    return discountVal;
  }

  double get _taxAmount {
    double taxPercent = double.tryParse(_taxController.text) ?? 0.0;
    return (_grossAmount - _discountAmount) * (taxPercent / 100);
  }

  double get _netAmount {
    return (_grossAmount - _discountAmount) + _taxAmount;
  }

  void _updateTotal() => setState(() {});

  void _calculateSellingPrice(_ItemMap item, double percentage) {
    double costPrice = double.tryParse(
      (item['priceController'] as TextEditingController).text,
    ) ??
        0.0;
    double conversion = double.tryParse(
      (item['conversionFactorController'] as TextEditingController).text,
    ) ??
        1.0;
    if (conversion <= 0) conversion = 1.0;

    double unitCost = costPrice / conversion;
    double sellingPrice = unitCost + (unitCost * (percentage / 100));
    (item['sellingPriceController'] as TextEditingController).text =
        _formatNumber(sellingPrice);
  }

  void _applyGlobalProfitMargin(double percentage) {
    final bool isArabic = context.isArabicRead;
    setState(() {
      _currentGlobalMargin = percentage;
      for (var item in _invoiceItems) {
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
      var item = _invoiceItems[index];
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
    List<double> presetMargins = [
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

    showModalBottomSheet(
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
                    _showCustomPercentageDialog(targetItemIndex: targetItemIndex);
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
    TextEditingController customController = TextEditingController();
    showDialog(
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
                double? val = double.tryParse(customController.text);
                if (val != null) {
                  Navigator.pop(ctx);
                  if (targetItemIndex == null) {
                    _applyGlobalProfitMargin(val);
                  } else {
                    _applyItemProfitMargin(targetItemIndex, val);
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
    );
  }

  void _showSupplierPickerModal() {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    showModalBottomSheet(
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
                  var docs = snapshot.data!.docs;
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
                      var data = docs[index].data() as Map<String, dynamic>;
                      String sName = (data['name'] ?? '').toString();
                      return ListTile(
                        leading:
                        Icon(Icons.storefront, color: brandOrange),
                        title: Text(
                          sName,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onTap: () {
                          setState(() => _supplierController.text = sName);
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
        _dateController.text =
        "${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
      });
    }
  }

  Future<void> _extractTextFromClipboard() async {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    ClipboardData? clipboardData =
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

    String text = clipboardData.text!;
    _suggestedSuppliers.clear();
    _suggestedInvoiceNumbers.clear();
    _suggestedProductNames.clear();
    _suggestedQuantities.clear();
    _suggestedPrices.clear();

    List<String> lines = text.split(RegExp(r'\r?\n'));

    for (String line in lines) {
      String cleanLine = line.trim();
      if (cleanLine.isEmpty) continue;

      if (RegExp(
        r'(?:مورد|المورد|للمورد|شركة|محلات|مؤسسة|العميل)[\s:*-]*(.+)',
      ).hasMatch(cleanLine)) {
        String supplierName = cleanLine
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

      var invMatch = RegExp(
        r'(?:فاتورة|رقم|inv|invoice)[\s:#*-]*([a-zA-Z0-9-]+)',
        caseSensitive: false,
      ).firstMatch(cleanLine);
      if (invMatch != null) {
        String invNumber = invMatch.group(1)!.trim();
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

      RegExp numRegex = RegExp(r'\b\d+(\.\d+)?\b');
      Iterable<Match> numMatches = numRegex.allMatches(cleanLine);
      for (Match m in numMatches) {
        double? val = double.tryParse(m.group(0)!);
        if (val != null) {
          if (val > 100 || m.group(0)!.contains('.')) {
            _suggestedPrices.add(_formatNumber(val));
          } else if (val > 0 && val <= 100) {
            _suggestedQuantities.add(_formatNumber(val));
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
    setState(() {
      _supplierController.clear();
      _invoiceNumberController.clear();
      _discountController.text = '0';
      _taxController.text = '0';
      _currentGlobalMargin = null;
      _selectedDate = DateTime.now();
      _dateController.text =
      "${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}";

      _suggestedSuppliers.clear();
      _suggestedInvoiceNumbers.clear();
      _suggestedProductNames.clear();
      _suggestedQuantities.clear();
      _suggestedPrices.clear();

      for (var item in _invoiceItems) {
        (item['nameController'] as TextEditingController?)?.dispose();
        (item['qtyController'] as TextEditingController?)?.dispose();
        (item['priceController'] as TextEditingController?)?.dispose();
        (item['conversionFactorController'] as TextEditingController?)
            ?.dispose();
        (item['sellingPriceController'] as TextEditingController?)?.dispose();
        (item['nameFocus'] as FocusNode?)?.dispose();
        (item['qtyFocus'] as FocusNode?)?.dispose();
        (item['convFocus'] as FocusNode?)?.dispose();
        (item['priceFocus'] as FocusNode?)?.dispose();
        (item['sellFocus'] as FocusNode?)?.dispose();
      }
      _invoiceItems.clear();
    });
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
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
        backgroundColor:
        isSuccess ? const Color(0xFF10B981) : Colors.red.shade600,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        margin: const EdgeInsets.all(20),
      ),
    );
  }

  void _showSmartMenu(
      BuildContext context,
      TextEditingController controller,
      String fieldCategory,
      bool isItemName,
      ) {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();

    List<String> sourceList = [];
    String menuTitle = '';
    IconData titleIcon = Icons.list;

    switch (fieldCategory) {
      case 'supplier':
        sourceList = _suggestedSuppliers;
        menuTitle = isArabic
            ? 'أسماء الموردين المستخرجة'
            : 'Extracted Suppliers';
        titleIcon = Icons.store_mall_directory_rounded;
        break;
      case 'invoice':
        sourceList = _suggestedInvoiceNumbers;
        menuTitle = isArabic
            ? 'أرقام الفواتير المستخرجة'
            : 'Extracted Invoice Numbers';
        titleIcon = Icons.receipt_long_rounded;
        break;
      case 'product':
        sourceList = _suggestedProductNames;
        menuTitle = isArabic
            ? 'أسماء الأصناف المستخرجة'
            : 'Extracted Product Names';
        titleIcon = Icons.inventory_2_rounded;
        break;
      case 'qty':
        sourceList = _suggestedQuantities;
        menuTitle = isArabic ? 'الكميات المستخرجة' : 'Extracted Quantities';
        titleIcon = Icons.production_quantity_limits_rounded;
        break;
      case 'price':
        sourceList = _suggestedPrices;
        menuTitle = isArabic ? 'الأسعار المستخرجة' : 'Extracted Prices';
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

    List<PopupMenuEntry<String>> menuItems = [
      PopupMenuItem<String>(
        enabled: false,
        height: 35,
        child: Row(
          children: [
            Icon(titleIcon, size: 16, color: Colors.grey),
            const SizedBox(width: 8),
            Text(
              menuTitle,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: Colors.grey,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
      const PopupMenuDivider(height: 1),
    ];

    for (String item in sourceList) {
      menuItems.add(
        PopupMenuItem<String>(
          value: item,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                (fieldCategory == 'price' ||
                    fieldCategory == 'qty' ||
                    fieldCategory == 'invoice')
                    ? Icons.tag_rounded
                    : Icons.label_important_rounded,
                size: 16,
                color: brandOrange.withValues(alpha: 0.7),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: fieldCategory == 'supplier'
                    ? FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    item,
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: primaryNavy,
                    ),
                  ),
                )
                    : Text(
                  item,
                  maxLines: 2,
                  overflow: TextOverflow.visible,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: primaryNavy,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final RenderBox button = context.findRenderObject() as RenderBox;
    final RenderBox overlay =
    Overlay.of(context).context.findRenderObject() as RenderBox;
    final RelativeRect position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(
          Offset(0, button.size.height),
          ancestor: overlay,
        ),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );

    showMenu<String>(
      context: context,
      position: position,
      items: menuItems,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: Colors.white,
      elevation: 8,
    ).then((String? value) {
      if (value != null) {
        controller.text = value;
        controller.selection = const TextSelection.collapsed(offset: 0);

        if (isItemName) {
          int currentIndex = _invoiceItems
              .indexWhere((item) => item['nameController'] == controller);
          if (currentIndex != -1 &&
              _invoiceItems[currentIndex]['isNewProduct'] == true) {
            int internalExistIndex = _invoiceItems.indexWhere(
                  (item) =>
              item['mappedName'] == value &&
                  _invoiceItems.indexOf(item) != currentIndex,
            );
            if (internalExistIndex != -1) {
              _invoiceItems.removeAt(currentIndex);
              _showInternalDuplicateWarning(internalExistIndex, value);
            } else {
              var similar = _checkSimilarProduct(value);
              if (similar != null) {
                Future.delayed(const Duration(milliseconds: 300), () {
                  if (mounted) {
                    _showSimilarityWarningDialog(
                      currentIndex,
                      similar,
                      value,
                    );
                  }
                });
              }
            }
          }
        }
        setState(() {});
        FocusManager.instance.primaryFocus?.unfocus();
      }
    });
  }

  Widget? _buildSmartIcon(
      BuildContext context,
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
          _showSmartMenu(context, controller, fieldCategory, isItemName),
    );
  }

  void _openMultiSelectProductsDialog() {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    FocusManager.instance.primaryFocus?.unfocus();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final List<_ItemMap> tempSelectedProducts = [];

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
                          var products = snapshot.data!.docs;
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
                              final data = doc.data() as Map<String, dynamic>;

                              bool isAlreadyInInvoice = _invoiceItems.any(
                                    (item) => item['mappedId'] == doc.id,
                              );
                              bool isSelectedHere = tempSelectedProducts.any(
                                    (item) => item['mappedId'] == doc.id,
                              );
                              bool isChecked =
                                  isAlreadyInInvoice || isSelectedHere;

                              String? thumbUrl;
                              if (data['imageUrls'] != null &&
                                  (data['imageUrls'] as List).isNotEmpty) {
                                thumbUrl = data['imageUrls'][0];
                              } else if (data['imageUrl'] != null &&
                                  data['imageUrl'].toString().isNotEmpty) {
                                thumbUrl = data['imageUrl'];
                              }

                              final String nameAr = (data['name'] ?? '').toString();
                              final String nameEn =
                              (data['nameEn'] ?? '').toString().trim();
                              final String displayName = isArabic
                                  ? nameAr
                                  : (nameEn.isNotEmpty ? nameEn : nameAr);

                              return CheckboxListTile(
                                activeColor: primaryNavy,
                                checkColor: Colors.white,
                                secondary: thumbUrl != null
                                    ? ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.network(
                                    thumbUrl,
                                    width: 45,
                                    height: 45,
                                    fit: BoxFit.cover,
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
                                    color:
                                    primaryNavy.withValues(alpha: 0.5),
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
                                      tempSelectedProducts.add(
                                        Map<String, dynamic>.from({
                                          'mappedId': doc.id,
                                          'mappedName': nameAr,
                                          'displayName': displayName,
                                          'category':
                                          data['category'] ?? 'الكل',
                                          'subCategory':
                                          data['subCategory'] ??
                                              'الكل',
                                          'lastCostPrice':
                                          data['costPrice'] ?? 0.0,
                                          'lastSellingPrice':
                                          data['price'] ?? 0.0,
                                          'imageUrls': data['imageUrls'] !=
                                              null
                                              ? List<String>.from(
                                            data['imageUrls'],
                                          )
                                              : (data['imageUrl'] !=
                                              null &&
                                              data['imageUrl']
                                                  .toString()
                                                  .isNotEmpty
                                              ? [data['imageUrl']]
                                              : <String>[]),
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
                              for (var prod in tempSelectedProducts) {
                                final _ItemMap newItem =
                                Map<String, dynamic>.from({
                                  'mappedName': prod['mappedName'],
                                  'displayName': prod['displayName'],
                                  'rawAiName': prod['mappedName'],
                                  'mappedId': prod['mappedId'],
                                  'isNewProduct': false,
                                  'mainCategory': prod['category'],
                                  'subCategory': prod['subCategory'],
                                  'imageUrls': prod['imageUrls'],
                                  'itemMargin': _currentGlobalMargin,
                                  'isCustomMargin': false,
                                  'nameController': TextEditingController(
                                    text: prod['mappedName'],
                                  ),
                                  'conversionFactorController':
                                  TextEditingController(text: '1'),
                                  'qtyController':
                                  TextEditingController(text: '1'),
                                  'priceController': TextEditingController(
                                    text: _formatNumber(prod['lastCostPrice']),
                                  ),
                                  'sellingPriceController':
                                  TextEditingController(
                                    text: _formatNumber(
                                      prod['lastSellingPrice'],
                                    ),
                                  ),
                                  'nameFocus': FocusNode(),
                                  'qtyFocus': FocusNode(),
                                  'convFocus': FocusNode(),
                                  'priceFocus': FocusNode(),
                                  'sellFocus': FocusNode(),
                                });

                                (newItem['priceController']
                                as TextEditingController)
                                    .addListener(() {
                                  _updateTotal();
                                  double? currentMargin =
                                      newItem['itemMargin'] as double? ??
                                          _currentGlobalMargin;
                                  if (currentMargin != null) {
                                    _calculateSellingPrice(
                                      newItem,
                                      currentMargin,
                                    );
                                  }
                                });
                                (newItem['conversionFactorController']
                                as TextEditingController)
                                    .addListener(() {
                                  _updateTotal();
                                  double? currentMargin =
                                      newItem['itemMargin'] as double? ??
                                          _currentGlobalMargin;
                                  if (currentMargin != null) {
                                    _calculateSellingPrice(
                                      newItem,
                                      currentMargin,
                                    );
                                  }
                                });
                                (newItem['qtyController']
                                as TextEditingController)
                                    .addListener(() {
                                  _updateTotal();
                                });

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
      final _ItemMap newItem = Map<String, dynamic>.from({
        'mappedName': '',
        'displayName': '',
        'rawAiName': '',
        'mappedId': null,
        'isNewProduct': true,
        'mainCategory': 'الكل',
        'subCategory': 'الكل',
        'imageUrls': <String>[],
        'itemMargin': _currentGlobalMargin,
        'isCustomMargin': false,
        'nameController': TextEditingController(),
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

      (newItem['priceController'] as TextEditingController).addListener(() {
        _updateTotal();
        double? currentMargin =
            newItem['itemMargin'] as double? ?? _currentGlobalMargin;
        if (currentMargin != null) {
          _calculateSellingPrice(newItem, currentMargin);
        }
      });
      (newItem['conversionFactorController'] as TextEditingController)
          .addListener(() {
        _updateTotal();
        double? currentMargin =
            newItem['itemMargin'] as double? ?? _currentGlobalMargin;
        if (currentMargin != null) {
          _calculateSellingPrice(newItem, currentMargin);
        }
      });
      (newItem['qtyController'] as TextEditingController).addListener(() {
        _updateTotal();
      });

      _invoiceItems.add(newItem);
    });
  }

  void _showInternalDuplicateWarning(int existingIndex, String prodName) {
    final bool isArabic = context.isArabicRead;
    showDialog(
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
                ? 'الصنف "$prodName" مضاف بالفعل في هذه الفاتورة. هل تريد زيادة كميته بمقدار 1 بدلاً من إضافته كسطر جديد؟'
                : 'Item "$prodName" is already in this invoice. Increase its quantity by 1 instead of adding a new row?',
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
                  int currentQty = int.tryParse(
                    (_invoiceItems[existingIndex]['qtyController']
                    as TextEditingController)
                        .text,
                  ) ??
                      0;
                  (_invoiceItems[existingIndex]['qtyController']
                  as TextEditingController)
                      .text = (currentQty + 1).toString();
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

  _ItemMap? _checkSimilarProduct(String inputName) {
    if (inputName.trim().length < 3) return null;

    Map<String, String> commonTranslations = {
      'samsung': 'سامسونج',
      'iphone': 'ايفون',
      'charger': 'شاحن',
      'cable': 'كابل',
      'screen': 'شاشة',
      'mouse': 'ماوس',
      'cover': 'جراب',
      'glass': 'اسكرينة',
    };

    String normalize(String s) {
      String temp = s.toLowerCase();
      commonTranslations.forEach(
            (eng, ar) => temp = temp.replaceAll(eng, ar),
      );
      return temp
          .replaceAll('أ', 'ا')
          .replaceAll('إ', 'ا')
          .replaceAll('آ', 'ا')
          .replaceAll('ة', 'ه')
          .replaceAll('ى', 'ي')
          .replaceAll(RegExp(r'[^a-z0-9ا-ي]'), '');
    }

    String normInput = normalize(inputName);

    for (var prod in _allRegisteredProducts) {
      String prodName = (prod['name'] ?? '').toString();
      String normProd = normalize(prodName);
      if (normProd.isEmpty) continue;

      if (normProd == normInput) return prod;
      if (normInput.length > 5 &&
          normProd.length > 5 &&
          (normProd.contains(normInput) || normInput.contains(normProd))) {
        return prod;
      }
    }
    return null;
  }

  void _showSimilarityWarningDialog(
      int itemIndex,
      _ItemMap similarProduct,
      String typedName,
      ) {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: Colors.orange,
                size: 28,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isArabic ? 'صنف مشابه موجود' : 'Similar Product Found',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          content: RichText(
            text: TextSpan(
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 14,
                color: Colors.black87,
              ),
              children: [
                TextSpan(
                  text: isArabic
                      ? 'أنت تحاول إضافة:\n'
                      : 'You are trying to add:\n',
                ),
                TextSpan(
                  text: '"$typedName"\n\n',
                  style: TextStyle(
                    color: Colors.red.shade700,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                TextSpan(
                  text: isArabic
                      ? 'وهو يشبه الصنف المسجل:\n'
                      : 'Which matches existing product:\n',
                ),
                TextSpan(
                  text: '"${similarProduct['name']}"\n\n',
                  style: TextStyle(
                    color: Colors.teal.shade700,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                TextSpan(
                  text: isArabic
                      ? 'هل ندمجهم معاً لتحديث المخزون؟'
                      : 'Merge them to update existing stock?',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                isArabic ? 'لا، اتركه جديد' : 'No, Keep as New',
                style: const TextStyle(fontFamily: 'Cairo', color: Colors.grey),
              ),
            ),
            ElevatedButton.icon(
              onPressed: () {
                setState(() {
                  var item = _invoiceItems[itemIndex];
                  item['isNewProduct'] = false;
                  item['mappedId'] = similarProduct['id'];
                  item['mappedName'] = similarProduct['name'];
                  item['displayName'] = similarProduct['name'];
                  item['rawAiName'] = similarProduct['name'];
                  (item['nameController'] as TextEditingController).text =
                  similarProduct['name'];

                  (item['priceController'] as TextEditingController).text =
                      _formatNumber(similarProduct['costPrice'] ?? 0);
                  (item['sellingPriceController'] as TextEditingController)
                      .text = _formatNumber(similarProduct['price'] ?? 0);

                  item['imageUrls'] = similarProduct['imageUrls'] != null
                      ? List<String>.from(similarProduct['imageUrls'])
                      : (similarProduct['imageUrl'] != null
                      ? [similarProduct['imageUrl']]
                      : <String>[]);
                });
                Navigator.pop(ctx);
                _showCustomSnackBar(
                  isArabic
                      ? 'تم دمج الصنف بنجاح!'
                      : 'Items merged successfully!',
                  true,
                );
              },
              icon: const Icon(Icons.merge_type_rounded, size: 18),
              label: Text(
                isArabic ? 'نعم، ادمج الصنفين' : 'Yes, Merge Items',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: brandOrange,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _confirmProfitGuardIfNeeded() async {
    final bool isArabic = context.isArabicRead;
    final List<String> warnings = [];

    for (int i = 0; i < _invoiceItems.length; i++) {
      final item = _invoiceItems[i];
      final String name = item['isNewProduct']
          ? (item['nameController'] as TextEditingController).text.trim()
          : (item['displayName'] ?? item['mappedName'] ?? '').toString().trim();
      final double costCarton = double.tryParse(
        (item['priceController'] as TextEditingController).text,
      ) ??
          0.0;
      int conv = int.tryParse(
        (item['conversionFactorController'] as TextEditingController).text,
      ) ??
          1;
      if (conv <= 0) conv = 1;
      final double unitCost = costCarton / conv;
      final double sellPrice = double.tryParse(
        (item['sellingPriceController'] as TextEditingController).text,
      ) ??
          0.0;

      if (sellPrice > 0 && unitCost > 0 && sellPrice <= unitCost) {
        warnings.add(
          isArabic
              ? '• ${name.isEmpty ? 'صنف #${i + 1}' : name}: البيع (${_formatNumber(sellPrice)}) أقل من أو يساوي تكلفة القطعة (${_formatNumber(unitCost)}).'
              : '• ${name.isEmpty ? 'Item #${i + 1}' : name}: Sell (${_formatNumber(sellPrice)}) <= Cost (${_formatNumber(unitCost)}).',
        );
      }
    }

    if (warnings.isEmpty) return true;

    final bool? proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: brandOrange, size: 26),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isArabic ? 'تنبيه هامش الربح' : 'Profit Margin Alert',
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
          content: Text(
            '${warnings.join('\n')}\n\n${isArabic ? 'هل تريد اعتماد الفاتورة رغم ذلك؟' : 'Approve invoice anyway?'}',
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 13,
              height: 1.5,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                isArabic ? 'مراجعة الأسعار' : 'Review Prices',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: brandOrange),
              child: Text(
                isArabic ? 'اعتماد على أي حال' : 'Approve Anyway',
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

    return proceed == true;
  }

  Future<void> _saveInvoice() async {
    final bool isArabic = context.isArabicRead;

    if (_supplierController.text.trim().isEmpty) {
      _showCustomSnackBar(
        isArabic
            ? 'يجب إدخال اسم المورد'
            : 'Supplier name is required',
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

    for (var item in _invoiceItems) {
      if (item['isNewProduct'] &&
          ((item['nameController'] as TextEditingController).text.trim().isEmpty)) {
        _showCustomSnackBar(
          isArabic
              ? 'يوجد صنف جديد بدون اسم، يرجى كتابة اسمه'
              : 'A new item has no name, please enter it',
          false,
        );
        return;
      }

      double price = double.tryParse(
        (item['priceController'] as TextEditingController).text,
      ) ??
          0.0;
      int qty = int.tryParse(
        (item['qtyController'] as TextEditingController).text,
      ) ??
          0;
      int conversion = int.tryParse(
        (item['conversionFactorController'] as TextEditingController).text,
      ) ??
          1;

      if (price <= 0 || qty <= 0 || conversion <= 0) {
        _showCustomSnackBar(
          isArabic
              ? 'تأكد من صحة كميات وأسعار الصنف'
              : 'Please check item quantities and prices',
          false,
        );
        return;
      }
    }

    final bool marginOk = await _confirmProfitGuardIfNeeded();
    if (!marginOk || !mounted) return;

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _isSaving = true);

    try {
      final List<_ItemMap> finalItemsToSave = _invoiceItems
          .map(
            (item) => Map<String, dynamic>.from({
          'mappedName': item['isNewProduct']
              ? (item['nameController'] as TextEditingController).text
              : item['mappedName'],
          'rawAiName': item['rawAiName'],
          'mappedId': item['mappedId'],
          'isNewProduct': item['isNewProduct'],
          'mainCategory': item['mainCategory'],
          'subCategory': item['subCategory'],
          'conversionFactor': int.parse(
            (item['conversionFactorController'] as TextEditingController)
                .text,
          ),
          'imageUrls': item['imageUrls'] ?? <String>[],
          'qty': int.parse(
            (item['qtyController'] as TextEditingController).text,
          ),
          'price': double.parse(
            (item['priceController'] as TextEditingController).text,
          ),
          'sellingPrice': double.parse(
            (item['sellingPriceController'] as TextEditingController).text,
          ),
        }),
      )
          .toList();

      final purchaseService = PurchaseService();
      await purchaseService.processApprovedInvoice(
        supplierName: _supplierController.text.trim(),
        invoiceNumber: _invoiceNumberController.text.trim(),
        invoiceDate: _selectedDate,
        items: finalItemsToSave,
        source: 'manual_clipboard_smart',
        discountAmount: _discountAmount,
        taxAmount: _taxAmount,
        netPayableOverride: _netAmount,
      );

      if (mounted) {
        _showCustomSnackBar(
          isArabic
              ? 'تم اعتماد الفاتورة بنجاح'
              : 'Invoice approved successfully',
          true,
        );
        _clearForm();
      }
    } catch (e) {
      if (mounted) {
        _showCustomSnackBar(
          isArabic
              ? 'حدث خطأ أثناء الاعتماد'
              : 'An error occurred while approving',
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
            _invoiceItems.clear();
            setState(() {});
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
                        Builder(
                          builder: (iconContext) {
                            return TextFormField(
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
                                      iconContext,
                                      _supplierController,
                                      fieldCategory: 'supplier',
                                    ) !=
                                        null)
                                      _buildSmartIcon(
                                        iconContext,
                                        _supplierController,
                                        fieldCategory: 'supplier',
                                      )!,
                                    IconButton(
                                      tooltip: context.tr(
                                        'اختر من الموردين المسجلين',
                                        'Select registered supplier',
                                      ),
                                      icon: Icon(
                                        Icons
                                            .arrow_drop_down_circle_outlined,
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
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        Builder(
                          builder: (iconContext) {
                            return TextFormField(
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
                                  iconContext,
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
                            );
                          },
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
                      final item = _invoiceItems[index];
                      List<String> productUrls = List<String>.from(
                        item['imageUrls'] ?? const <String>[],
                      );
                      bool isCustom = item['isCustomMargin'] == true;

                      int qtyCarton = int.tryParse(
                        (item['qtyController']
                        as TextEditingController)
                            .text,
                      ) ??
                          0;
                      int convFactor = int.tryParse(
                        (item['conversionFactorController']
                        as TextEditingController)
                            .text,
                      ) ??
                          1;
                      if (convFactor <= 0) convFactor = 1;
                      int totalPieces = qtyCarton * convFactor;

                      double cartonPrice = double.tryParse(
                        (item['priceController']
                        as TextEditingController)
                            .text,
                      ) ??
                          0.0;
                      double unitCost = cartonPrice / convFactor;
                      final String existingDisplayName =
                      (item['displayName'] ??
                          item['mappedName'] ??
                          '')
                          .toString();

                      return Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: item['isNewProduct']
                                ? brandOrange.withValues(
                              alpha: 0.8,
                            )
                                : primaryNavy.withValues(
                              alpha: 0.3,
                            ),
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
                                if (!item['isNewProduct'] &&
                                    productUrls.isNotEmpty) ...[
                                  ClipRRect(
                                    borderRadius:
                                    BorderRadius.circular(8),
                                    child: Image.network(
                                      productUrls.first,
                                      width: 45,
                                      height: 45,
                                      fit: BoxFit.cover,
                                      errorBuilder: (c, e, s) =>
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
                                      item['isNewProduct']
                                          ? Builder(
                                        builder:
                                            (iconContext) {
                                          return TextFormField(
                                            controller: item[
                                            'nameController']
                                            as TextEditingController,
                                            focusNode: item[
                                            'nameFocus']
                                            as FocusNode,
                                            textInputAction:
                                            TextInputAction
                                                .next,
                                            maxLines: 2,
                                            minLines: 1,
                                            onFieldSubmitted:
                                                (_) =>
                                                FocusScope.of(
                                                  context,
                                                ).requestFocus(
                                                  item['qtyFocus']
                                                  as FocusNode,
                                                ),
                                            style: TextStyle(
                                              fontFamily:
                                              'Cairo',
                                              fontWeight:
                                              FontWeight
                                                  .bold,
                                              fontSize: 15,
                                              color:
                                              brandOrange,
                                            ),
                                            decoration:
                                            InputDecoration(
                                              hintText: context
                                                  .tr(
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
                                                horizontal:
                                                12,
                                                vertical:
                                                10,
                                              ),
                                              border:
                                              OutlineInputBorder(
                                                borderRadius:
                                                BorderRadius.circular(
                                                  10,
                                                ),
                                                borderSide:
                                                BorderSide
                                                    .none,
                                              ),
                                              suffixIcon:
                                              _buildSmartIcon(
                                                iconContext,
                                                item['nameController']
                                                as TextEditingController,
                                                fieldCategory:
                                                'product',
                                                isItemName:
                                                true,
                                              ),
                                            ),
                                            onChanged: (val) {
                                              item[
                                              'mappedName'] =
                                                  val;
                                              item[
                                              'displayName'] =
                                                  val;
                                              item[
                                              'rawAiName'] =
                                                  val;
                                              if (val.length >
                                                  3) {
                                                var similar =
                                                _checkSimilarProduct(
                                                  val,
                                                );
                                                if (similar !=
                                                    null) {
                                                  Future.delayed(
                                                    const Duration(
                                                      milliseconds:
                                                      500,
                                                    ),
                                                        () {
                                                      if (mounted &&
                                                          item['mappedName'] ==
                                                              val) {
                                                        _showSimilarityWarningDialog(
                                                          index,
                                                          similar,
                                                          val,
                                                        );
                                                      }
                                                    },
                                                  );
                                                }
                                              }
                                            },
                                          );
                                        },
                                      )
                                          : Text(
                                        existingDisplayName,
                                        style: TextStyle(
                                          fontFamily:
                                          'Cairo',
                                          fontWeight:
                                          FontWeight.bold,
                                          fontSize: 16,
                                          color: primaryNavy,
                                          height: 1.2,
                                        ),
                                      ),
                                      if (item['isNewProduct'])
                                        Padding(
                                          padding:
                                          const EdgeInsets.only(
                                            top: 4.0,
                                          ),
                                          child: Text(
                                            context.tr(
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
                                      setState(
                                            () => _invoiceItems
                                            .removeAt(index),
                                      );
                                    },
                                    padding: EdgeInsets.zero,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 20),
                            Row(
                              children: [
                                Expanded(
                                  child: _buildCenteredInput(
                                    context: context,
                                    label: context.tr(
                                      'الكمية (كرتونة)',
                                      'Qty (Cartons)',
                                    ),
                                    controller: item['qtyController']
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
                                    context: context,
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
                                        context: context,
                                        label: context.tr(
                                          'سعر الشراء (للكرتونة)',
                                          'Cost / Carton',
                                        ),
                                        controller:
                                        item['priceController']
                                        as TextEditingController,
                                        focusNode: item['priceFocus']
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
                                              ? 'تكلفة القطعة = ${context.fmtNum(_formatNumber(unitCost))} $currency'
                                              : 'Unit Cost = ${_formatNumber(unitCost)} $currency',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 11,
                                            fontWeight:
                                            FontWeight.bold,
                                            color:
                                            Colors.blue.shade700,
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
                                              overflow:
                                              TextOverflow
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
                                                    color:
                                                    Colors.white,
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
                                                        item['itemMargin'],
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
                                        controller:
                                        item['sellingPriceController']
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
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w900,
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
                                          if (item['isNewProduct'] ==
                                              true) {
                                            _addNewInlineProduct();
                                          } else {
                                            FocusManager.instance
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
                                  keyboardType: TextInputType.number,
                                  onChanged: (v) => _updateTotal(),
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
                                      onPressed: () => setState(
                                            () => _isDiscountPercent =
                                        !_isDiscountPercent,
                                      ),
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
                                  keyboardType: TextInputType.number,
                                  onChanged: (v) => _updateTotal(),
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
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 20),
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
                            const SizedBox(height: 10),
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
                            const SizedBox(height: 10),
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
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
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
                                    'الصافي للدفع:',
                                    'Net Payable:',
                                  ),
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.w900,
                                    fontSize: 18,
                                    color: primaryNavy,
                                  ),
                                ),
                                Text(
                                  '${context.fmtNum(_formatNumber(_netAmount))} $currency',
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
                      onPressed: _invoiceItems.isEmpty ? null : _saveInvoice,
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
    required BuildContext context,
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
        Builder(
          builder: (iconContext) {
            return TextFormField(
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
                  iconContext,
                  controller,
                  fieldCategory: fieldCategory,
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}