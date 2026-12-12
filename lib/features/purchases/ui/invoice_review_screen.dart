import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/localization/locale_cubit.dart';
import '../services/purchase_service.dart';

typedef _RowMap = Map<String, dynamic>;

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

  double? _currentGlobalMargin;

  List<_RowMap> _extractedItems = [];
  final Map<String, List<String>> _localTaxonomy = {};
  bool _isLoadingCategories = true;

  double _getSafeDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is double) return val;
    if (val is int) return val.toDouble();
    if (val is String) return double.tryParse(val) ?? 0.0;
    return 0.0;
  }

  int _getSafeInt(dynamic val) {
    if (val == null) return 1;
    if (val is int) return val;
    if (val is double) return val.toInt();
    if (val is String) return int.tryParse(val) ?? 1;
    return 1;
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

  void _updateTotal() => setState(() {});

  void _calculateSellingPrice(_RowMap item, double percentage) {
    double cartonPrice = double.tryParse(
      (item['priceController'] as TextEditingController).text,
    ) ??
        0.0;
    double conversion = double.tryParse(
      (item['conversionFactorController'] as TextEditingController).text,
    ) ??
        1.0;
    if (conversion <= 0) conversion = 1.0;

    double unitCost = cartonPrice / conversion;
    double sellingPrice = unitCost + (unitCost * (percentage / 100));
    (item['sellingPriceController'] as TextEditingController).text =
        _formatNumber(sellingPrice);
  }

  void _applyGlobalProfitMargin(double percentage) {
    final bool isArabic = context.isArabicRead;
    setState(() {
      _currentGlobalMargin = percentage;
      for (var item in _extractedItems) {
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
      var item = _extractedItems[index];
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
    final List<double> presetMargins = [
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

  double get _calculateGrandTotal {
    return _extractedItems.fold(0.0, (totalSum, item) {
      double cartonPrice = double.tryParse(
        (item['priceController'] as TextEditingController).text,
      ) ??
          0.0;
      int qtyCarton = int.tryParse(
        (item['qtyController'] as TextEditingController).text,
      ) ??
          0;
      return totalSum + (cartonPrice * qtyCarton);
    });
  }

  @override
  void initState() {
    super.initState();
    final data = widget.invoiceData ?? {};
    String supplier =
    (data['partnerName'] ?? data['supplier'] ?? 'Unknown Supplier')
        .toString();
    String invoiceNo =
    (data['invoiceNumber'] ?? data['invoice_no'] ?? 'INV-AI-001')
        .toString();

    _supplierController = TextEditingController(text: supplier);
    _invoiceNoController = TextEditingController(text: invoiceNo);

    String? aiDate = data['invoiceDate']?.toString();
    if (aiDate != null && aiDate.isNotEmpty) {
      try {
        _selectedDate = DateTime.parse(aiDate);
      } catch (e) {
        _selectedDate = DateTime.now();
      }
    } else {
      _selectedDate = DateTime.now();
    }
    _dateController = TextEditingController(
      text:
      "${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}",
    );

    if (data['items'] != null && data['items'] is List) {
      try {
        var rawItems = List.from(data['items'] as List);
        _extractedItems = rawItems
            .map((rawItem) {
          if (rawItem == null) return _getDefaultItem();
          Map item = Map.from(rawItem as Map);

          String aiMainCat =
          (item['mainCategory'] ?? 'Uncategorized').toString();
          String aiSubCat =
          (item['subCategory'] ?? 'Uncategorized').toString();

          double parsedCost =
          _getSafeDouble(item['unitPrice'] ?? item['price']);
          int parsedQty = _getSafeInt(item['quantity'] ?? item['qty']);

          return Map<String, dynamic>.from({
            '_id': UniqueKey().toString(),
            'rawAiName':
            (item['productName'] ?? item['name'] ?? 'Unknown Item')
                .toString(),
            'mappedId': null,
            'mappedName':
            (item['productName'] ?? item['name'] ?? 'Unknown Item')
                .toString(),
            'isNewProduct': true,
            'isAutoMatched': false,
            'mainCategory': aiMainCat,
            'subCategory': aiSubCat,
            'qtyController':
            TextEditingController(text: parsedQty.toString()),
            'conversionFactorController':
            TextEditingController(text: '1'),
            'priceController':
            TextEditingController(text: _formatNumber(parsedCost)),
            'sellingPriceController': TextEditingController(text: '0'),
            'itemMargin': null,
            'isCustomMargin': false,
            'imageUrls': <String>[],
          });
        })
            .cast<_RowMap>()
            .toList();
      } catch (e) {
        _extractedItems = [_getDefaultItem()];
      }
    } else {
      _extractedItems = [_getDefaultItem()];
    }

    _fetchCategoriesFromFirebase();
    _autoMatchProductsWithInventory();
  }

  Future<void> _autoMatchProductsWithInventory() async {
    try {
      var snapshot =
      await FirebaseFirestore.instance.collection('products').get();
      var existingProducts = snapshot.docs;

      if (!mounted) return;

      setState(() {
        for (int i = 0; i < _extractedItems.length; i++) {
          _RowMap itemMap = _extractedItems[i];
          String aiName =
          itemMap['rawAiName'].toString().toLowerCase().trim();

          for (var doc in existingProducts) {
            Map<String, dynamic> data = doc.data();
            String dbName = (data['name'] ?? '').toString().toLowerCase().trim();

            if (aiName == dbName) {
              itemMap['isNewProduct'] = false;
              itemMap['isAutoMatched'] = true;
              itemMap['mappedId'] = doc.id;
              itemMap['mappedName'] = data['name'];

              String dbMain =
                  data['category']?.toString() ?? itemMap['mainCategory'];
              String dbSub =
                  data['subCategory']?.toString() ?? itemMap['subCategory'];
              itemMap['mainCategory'] = dbMain;
              itemMap['subCategory'] = dbSub;

              if (data['price'] != null) {
                (itemMap['sellingPriceController'] as TextEditingController)
                    .text = _formatNumber(data['price']);
              }
              break;
            }
          }
        }
      });
    } catch (e) {
      debugPrint("Auto-match error: $e");
    }
  }

  Future<void> _fetchCategoriesFromFirebase() async {
    try {
      var snapshot =
      await FirebaseFirestore.instance.collection('categories').get();
      if (!mounted) return;
      setState(() {
        for (var doc in snapshot.docs) {
          Map<String, dynamic> data = doc.data();
          String mainCat = data['name']?.toString() ?? doc.id;
          List<String> subCats = [];
          if (data['subCategories'] != null) {
            subCats = (data['subCategories'] as List)
                .map((e) => e.toString())
                .toList();
          }
          if (subCats.isEmpty) subCats = ['General'];
          _localTaxonomy[mainCat] = subCats;
        }

        if (_localTaxonomy.isEmpty) {
          _localTaxonomy['General'] = ['General'];
        }

        for (var itemMap in _extractedItems) {
          String currentMain = itemMap['mainCategory']?.toString() ?? 'General';
          String currentSub = itemMap['subCategory']?.toString() ?? 'General';

          if (!_localTaxonomy.containsKey(currentMain)) {
            itemMap['mainCategory'] = _localTaxonomy.keys.isNotEmpty
                ? _localTaxonomy.keys.first
                : 'General';
          }
          String newMain = itemMap['mainCategory']?.toString() ?? 'General';
          List<String> availableSubs =
              _localTaxonomy[newMain] ?? const ['General'];
          if (!availableSubs.contains(currentSub)) {
            itemMap['subCategory'] =
            availableSubs.isNotEmpty ? availableSubs.first : 'General';
          }
        }

        _isLoadingCategories = false;
      });
    } catch (e) {
      if (mounted) setState(() => _isLoadingCategories = false);
    }
  }

  void _showSupplierPickerModal() {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    showModalBottomSheet(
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
                      child: CircularProgressIndicator(color: appSecondaryColor),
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
                      Map<String, dynamic> data =
                      docs[index].data() as Map<String, dynamic>;
                      String sName = (data['name'] ?? '').toString();
                      return ListTile(
                        leading: Icon(
                          Icons.storefront,
                          color: appSecondaryColor,
                        ),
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

  _RowMap _getDefaultItem() {
    return Map<String, dynamic>.from({
      '_id': UniqueKey().toString(),
      'rawAiName': 'New Item',
      'mappedId': null,
      'mappedName': 'New Item',
      'isNewProduct': true,
      'isAutoMatched': false,
      'mainCategory':
      _localTaxonomy.keys.isNotEmpty ? _localTaxonomy.keys.first : 'General',
      'subCategory': _localTaxonomy.values.isNotEmpty
          ? _localTaxonomy.values.first.first
          : 'General',
      'qtyController': TextEditingController(text: '1'),
      'conversionFactorController': TextEditingController(text: '1'),
      'priceController': TextEditingController(text: '0'),
      'sellingPriceController': TextEditingController(text: '0'),
      'itemMargin': null,
      'isCustomMargin': false,
      'imageUrls': <String>[],
    });
  }

  @override
  void dispose() {
    _supplierController.dispose();
    _invoiceNoController.dispose();
    _dateController.dispose();
    for (var itemMap in _extractedItems) {
      (itemMap['qtyController'] as TextEditingController?)?.dispose();
      (itemMap['conversionFactorController'] as TextEditingController?)
          ?.dispose();
      (itemMap['priceController'] as TextEditingController?)?.dispose();
      (itemMap['sellingPriceController'] as TextEditingController?)?.dispose();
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
        _dateController.text =
        "${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
      });
    }
  }

  bool get _isAllItemsReady {
    if (_extractedItems.isEmpty) return false;
    return _extractedItems.every((itemMap) {
      return itemMap['mappedName'] != null &&
          itemMap['mappedName'].toString().isNotEmpty &&
          itemMap['mainCategory'] != null &&
          itemMap['subCategory'] != null;
    });
  }

  void _addNewMainCategory(_RowMap currentItem) {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    TextEditingController catController = TextEditingController();
    showModalBottomSheet(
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
                controller: catController,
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
                    String newCat = catController.text.trim();
                    if (newCat.isNotEmpty) {
                      FocusManager.instance.primaryFocus?.unfocus();
                      Navigator.pop(ctx);
                      Future.delayed(const Duration(milliseconds: 150), () {
                        if (mounted) {
                          setState(() {
                            _localTaxonomy[newCat] = ['General'];
                            currentItem['mainCategory'] = newCat;
                            currentItem['subCategory'] = 'General';
                          });
                        }
                      });
                      try {
                        await FirebaseFirestore.instance
                            .collection('categories')
                            .doc(newCat)
                            .set(
                          {
                            'name': newCat,
                            'subCategories': ['General'],
                          },
                          SetOptions(merge: true),
                        );
                      } catch (e) {
                        debugPrint("خطأ: $e");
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
    );
  }

  void _addNewSubCategory(String mainCategory, _RowMap currentItem) {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();
    TextEditingController catController = TextEditingController();
    showModalBottomSheet(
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
                controller: catController,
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
                    String newSubCat = catController.text.trim();
                    if (newSubCat.isNotEmpty) {
                      FocusManager.instance.primaryFocus?.unfocus();
                      Navigator.pop(ctx);
                      Future.delayed(const Duration(milliseconds: 150), () {
                        if (mounted) {
                          setState(() {
                            if (_localTaxonomy[mainCategory] != null) {
                              if (!_localTaxonomy[mainCategory]!
                                  .contains(newSubCat)) {
                                _localTaxonomy[mainCategory]!.add(newSubCat);
                              }
                            } else {
                              _localTaxonomy[mainCategory] = [newSubCat];
                            }
                            currentItem['subCategory'] = newSubCat;
                          });
                        }
                      });
                      try {
                        await FirebaseFirestore.instance
                            .collection('categories')
                            .doc(mainCategory)
                            .update({
                          'subCategories': FieldValue.arrayUnion([newSubCat]),
                        });
                      } catch (e) {
                        await FirebaseFirestore.instance
                            .collection('categories')
                            .doc(mainCategory)
                            .set(
                          {
                            'name': mainCategory,
                            'subCategories': [newSubCat],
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
    );
  }

  void _showCategorySelector(_RowMap item, bool isMain) {
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      backgroundColor: Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          List<String> options = isMain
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
                                  final subs =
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
      ),
    );
  }

  Future<bool> _confirmReviewProfitGuardIfNeeded() async {
    final bool isArabic = context.isArabicRead;
    final List<String> warnings = [];

    for (int i = 0; i < _extractedItems.length; i++) {
      final _RowMap item = _extractedItems[i];
      final String name =
      (item['mappedName'] ?? item['rawAiName'] ?? '').toString().trim();
      final double cartonCost = double.tryParse(
        (item['priceController'] as TextEditingController).text,
      ) ??
          0.0;
      int conv = int.tryParse(
        (item['conversionFactorController'] as TextEditingController).text,
      ) ??
          1;
      if (conv <= 0) conv = 1;
      final double unitCost = cartonCost / conv;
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
              Icon(
                Icons.warning_amber_rounded,
                color: appSecondaryColor,
                size: 26,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isArabic ? 'تنبيه هامش الربح' : 'Profit Margin Alert',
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
          content: Text(
            '${warnings.join('\n')}\n\n${isArabic ? 'هل تريد ترحيل الفاتورة رغم ذلك؟' : 'Post invoice anyway?'}',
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
              style:
              ElevatedButton.styleFrom(backgroundColor: appSecondaryColor),
              child: Text(
                isArabic ? 'ترحيل على أي حال' : 'Post Anyway',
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

  Future<void> _approveAndSaveInvoice() async {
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
                ? 'تأكد من إكمال بيانات التصنيف لجميع الأصناف!'
                : 'Please complete category details for all items!',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          backgroundColor: alertRed,
        ),
      );
      return;
    }

    final bool marginOk = await _confirmReviewProfitGuardIfNeeded();
    if (!marginOk || !mounted) return;

    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.heavyImpact();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) =>
          Center(child: CircularProgressIndicator(color: appSecondaryColor)),
    );

    try {
      final List<_RowMap> finalItemsToSave = _extractedItems
          .map(
            (item) => Map<String, dynamic>.from({
          'mappedName': item['mappedName'],
          'rawAiName': item['rawAiName'],
          'mappedId': item['mappedId'],
          'isNewProduct': item['isNewProduct'],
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
      );

      if (mounted) Navigator.pop(context);
      if (mounted) {
        showDialog(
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
                          ? 'تم تحديث المخزون، وتحديث حساب المورد، وإنشاء القيد المحاسبي بنجاح.'
                          : 'Inventory, supplier account, and ledger entry have been updated successfully.',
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
                          context.pop();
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
      }
    } catch (e) {
      if (mounted) Navigator.pop(context);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isArabic
                  ? 'حدث خطأ أثناء الترحيل: $e'
                  : 'Error while posting invoice: $e',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
            backgroundColor: alertRed,
          ),
        );
      }
    }
  }

  void _addNewItemManually() {
    setState(() => _extractedItems.add(_getDefaultItem()));
    HapticFeedback.lightImpact();
  }

  void _removeItem(int index) {
    setState(() => _extractedItems.removeAt(index));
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
                    final _RowMap item = _extractedItems[index];
                    bool isNew = item['isNewProduct'] == true;
                    bool isAutoMatched = item['isAutoMatched'] == true;
                    bool isCustom = item['isCustomMargin'] == true;
                    bool isItemComplete = item['mappedName'] != null &&
                        item['mappedName'].toString().isNotEmpty &&
                        item['mainCategory'] != null &&
                        item['subCategory'] != null;
                    Color cardBorderColor = isItemComplete
                        ? (isNew ? appSecondaryColor : successGreen)
                        : alertRed;

                    int qtyCarton = int.tryParse(
                      (item['qtyController'] as TextEditingController).text,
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
                      (item['priceController'] as TextEditingController)
                          .text,
                    ) ??
                        0.0;
                    double unitCost = cartonPrice / convFactor;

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
                                    const SizedBox(width: 8),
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
                                Container(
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
                                            ? Icons.fiber_new_rounded
                                            : Icons.check_circle),
                                        size: 16,
                                        color: (isAutoMatched || !isNew)
                                            ? successGreen
                                            : appSecondaryColor,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        isAutoMatched
                                            ? context.tr(
                                          'تم التعرف تلقائياً',
                                          'Auto-Matched',
                                        )
                                            : (isNew
                                            ? context.tr(
                                          'صنف جديد',
                                          'New Item',
                                        )
                                            : context.tr(
                                          'مربوط بصنف مسجل',
                                          'Linked to Existing',
                                        )),
                                        style: TextStyle(
                                          fontSize: 12,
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
                              ],
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              initialValue: item['mappedName']?.toString(),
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
                              onChanged: (val) =>
                                  setState(() => item['mappedName'] = val),
                            ),
                            const SizedBox(height: 12),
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
                                    onChanged: (val) => _updateTotal(),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    controller: item['conversionFactorController']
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
                                    onChanged: (val) {
                                      double? currentMargin =
                                          item['itemMargin'] as double? ??
                                              _currentGlobalMargin;
                                      if (currentMargin != null) {
                                        _calculateSellingPrice(
                                          item,
                                          currentMargin,
                                        );
                                      }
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
                                        onChanged: (val) {
                                          _updateTotal();
                                          double? currentMargin =
                                              item['itemMargin'] as double? ??
                                                  _currentGlobalMargin;
                                          if (currentMargin != null) {
                                            _calculateSellingPrice(
                                              item,
                                              currentMargin,
                                            );
                                          }
                                        },
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          top: 4.0,
                                        ),
                                        child: Text(
                                          isArabic
                                              ? 'تكلفة القطعة = ${context.fmtNum(_formatNumber(unitCost))} $currency'
                                              : 'Unit Cost = ${_formatNumber(unitCost)} $currency',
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
                                        controller: item['sellingPriceController']
                                        as TextEditingController,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(
                                          decimal: true,
                                        ),
                                        textAlign: TextAlign.center,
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
                                          borderRadius: BorderRadius.circular(8),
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
                                              MainAxisAlignment.spaceBetween,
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
                                                      fontWeight: FontWeight.bold,
                                                      color: isNew
                                                          ? Colors.black87
                                                          : Colors.grey,
                                                    ),
                                                    overflow:
                                                    TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                const Icon(
                                                  Icons.arrow_drop_down,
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
                                          borderRadius: BorderRadius.circular(8),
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
                                              MainAxisAlignment.spaceBetween,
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
                                                      fontWeight: FontWeight.bold,
                                                      color: isNew
                                                          ? Colors.black87
                                                          : Colors.grey,
                                                    ),
                                                    overflow:
                                                    TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                const Icon(
                                                  Icons.arrow_drop_down,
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
                Container(
                  margin: const EdgeInsets.only(bottom: 40),
                  child: ElevatedButton.icon(
                    onPressed: _approveAndSaveInvoice,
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
                            ? 'تأكيد وحفظ الفاتورة (${context.fmtNum(_formatNumber(_calculateGrandTotal))} $currency)'
                            : 'Confirm & Save Invoice (${_formatNumber(_calculateGrandTotal)} $currency)',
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