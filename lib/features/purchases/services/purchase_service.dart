import 'package:cloud_firestore/cloud_firestore.dart';

typedef PurchaseJsonMap = Map<String, dynamic>;
typedef PurchaseStringList = List<String>;

/// نتيجة مطابقة التكرار بـ 3 مستويات (باركود ← ماركة وموديل ← تشابه اسم)
class ProductMatchResult {
  /// 1 = باركود، 2 = ماركة وموديل، 3 = تشابه اسم
  final int level;
  final String reasonAr;
  final String reasonEn;
  final PurchaseJsonMap product;

  const ProductMatchResult({
    required this.level,
    required this.reasonAr,
    required this.reasonEn,
    required this.product,
  });
}

/// نتيجة فحص شذوذ السعر أو البيع بالخسارة
class PriceAnomalyResult {
  final bool isCartonOrZeroAnomaly;
  final bool isLossOrZeroMargin;
  final String messageAr;
  final String messageEn;

  const PriceAnomalyResult({
    required this.isCartonOrZeroAnomaly,
    required this.isLossOrZeroMargin,
    required this.messageAr,
    required this.messageEn,
  });

  bool get hasAnyWarning => isCartonOrZeroAnomaly || isLossOrZeroMargin;
}

class PurchaseService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const String _suppliersCollection = 'suppliers';

  double _toDouble(dynamic value, {double fallback = 0.0}) {
    if (value == null) return fallback;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim()) ?? fallback;
  }

  int _toInt(dynamic value, {int fallback = 1}) {
    if (value == null) return fallback;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim()) ?? fallback;
  }

  static double _roundMoneyStatic(double val) {
    if (!val.isFinite) return 0.0;
    return (val * 100).round() / 100.0;
  }

  double _roundMoney(double val) => _roundMoneyStatic(val);

  String _normalizePhone(String raw) {
    return raw
        .replaceAll(RegExp(r'[\u200E\u200F\u202A-\u202E\s\-\(\)+]'), '')
        .trim();
  }

  /// تطبيع النصوص للمطابقة الذكية بين العربي والإنجليزي
  static String normalizeSearchText(String raw) {
    const Map<String, String> commonMap = {
      'samsung': 'سامسونج',
      'iphone': 'ايفون',
      'apple': 'ابل',
      'xiaomi': 'شاومي',
      'huawei': 'هواوي',
      'lenovo': 'لينوفو',
      'dell': 'ديل',
      'hp': 'اتشبي',
      'asus': 'اسوس',
      'charger': 'شاحن',
      'cable': 'كابل',
      'screen': 'شاشه',
      'mouse': 'ماوس',
      'keyboard': 'كيبورد',
      'cover': 'جراب',
      'glass': 'اسكرينه',
      'battery': 'بطاريه',
      'adapter': 'ادابتور',
      'router': 'راوتر',
      'camera': 'كاميرا',
      'laptop': 'لاب',
    };

    String temp = raw.toLowerCase().trim();
    commonMap.forEach((eng, ar) {
      temp = temp.replaceAll(eng, ar);
    });
    return temp
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .replaceAll(RegExp(r'[^a-z0-9\u0621-\u064A\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _normalizeCode(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\u0621-\u064A]'), '')
        .trim();
  }

  /// مطابقة التكرار بـ 3 مستويات:
  /// 1) الباركود / SKU
  /// 2) الماركة والموديل
  /// 3) تشابه الاسم
  static ProductMatchResult? findProductMatch({
    required List<PurchaseJsonMap> existingProducts,
    String name = '',
    String barcode = '',
    String brand = '',
    String modelNumber = '',
    String? excludeProductId,
  }) {
    final String cleanBarcode = _normalizeCode(barcode);
    final String cleanBrand = normalizeSearchText(brand);
    final String cleanModel = _normalizeCode(modelNumber);
    final String cleanName = normalizeSearchText(name);
    final String compactName = cleanName.replaceAll(' ', '');

    // المستوى 1: مطابقة الباركود / SKU
    if (cleanBarcode.length >= 4) {
      for (final product in existingProducts) {
        final String productId = (product['id'] ?? '').toString();
        if (excludeProductId != null && productId == excludeProductId) continue;
        final String storedBarcode = _normalizeCode(
          (product['barcode'] ?? product['sku'] ?? '').toString(),
        );
        if (storedBarcode.isNotEmpty && storedBarcode == cleanBarcode) {
          return ProductMatchResult(
            level: 1,
            reasonAr: 'تطابق باركود (المستوى ١)',
            reasonEn: 'Barcode match (Level 1)',
            product: product,
          );
        }
      }
    }

    // المستوى 2: مطابقة الماركة والموديل
    if (cleanModel.length >= 3) {
      for (final product in existingProducts) {
        final String productId = (product['id'] ?? '').toString();
        if (excludeProductId != null && productId == excludeProductId) continue;

        final String storedModel = _normalizeCode(
          (product['modelNumber'] ?? product['model'] ?? '').toString(),
        );
        final String storedBrand = normalizeSearchText(
          (product['brand'] ?? '').toString(),
        );
        final String storedNameNormalized = normalizeSearchText(
          (product['name'] ?? '').toString(),
        );
        final String storedNameCompact = storedNameNormalized.replaceAll(' ', '');

        final bool modelMatched = (storedModel.isNotEmpty &&
            storedModel == cleanModel) ||
            (cleanModel.length >= 4 && storedNameCompact.contains(cleanModel));

        if (!modelMatched) continue;

        final bool brandOk = cleanBrand.isEmpty ||
            storedBrand.isEmpty ||
            storedBrand == cleanBrand ||
            storedNameNormalized.contains(cleanBrand);

        if (brandOk) {
          return ProductMatchResult(
            level: 2,
            reasonAr: 'تطابق ماركة وموديل (المستوى ٢)',
            reasonEn: 'Brand & model match (Level 2)',
            product: product,
          );
        }
      }
    }

    // المستوى 3: تشابه الاسم
    if (compactName.length < 3) return null;

    final Set<String> inputTokens = cleanName
        .split(' ')
        .where((token) => token.length >= 2)
        .toSet();

    ProductMatchResult? bestLevel3;
    double bestScore = 0.0;

    for (final product in existingProducts) {
      final String productId = (product['id'] ?? '').toString();
      if (excludeProductId != null && productId == excludeProductId) continue;

      final String storedNameNormalized = normalizeSearchText(
        (product['name'] ?? '').toString(),
      );
      final String storedCompact = storedNameNormalized.replaceAll(' ', '');
      if (storedCompact.length < 3) continue;

      if (storedCompact == compactName) {
        return ProductMatchResult(
          level: 3,
          reasonAr: 'تطابق اسم كامل (المستوى ٣)',
          reasonEn: 'Exact name match (Level 3)',
          product: product,
        );
      }

      double score = 0.0;
      if (compactName.length >= 6 &&
          storedCompact.length >= 6 &&
          (storedCompact.contains(compactName) ||
              compactName.contains(storedCompact))) {
        score = 0.85;
      } else if (inputTokens.isNotEmpty) {
        final Set<String> storedTokens = storedNameNormalized
            .split(' ')
            .where((token) => token.length >= 2)
            .toSet();
        if (storedTokens.isNotEmpty) {
          final int overlap = inputTokens.intersection(storedTokens).length;
          final int unionCount = inputTokens.union(storedTokens).length;
          if (unionCount > 0) {
            score = overlap / unionCount;
          }
        }
      }

      if (score >= 0.65 && score > bestScore) {
        bestScore = score;
        bestLevel3 = ProductMatchResult(
          level: 3,
          reasonAr: 'تشابه اسم بنسبة ${(score * 100).round()}% (المستوى ٣)',
          reasonEn: 'Name similarity ${(score * 100).round()}% (Level 3)',
          product: product,
        );
      }
    }

    return bestLevel3;
  }

  /// حارس شذوذ السعر (كشف الكرتونة/الدستة أو سقوط صفر) + تحذير التكلفة >= البيع
  static PriceAnomalyResult? checkPriceAnomaly({
    required double newUnitCost,
    double previousUnitCost = 0.0,
    double sellingPrice = 0.0,
    String itemName = '',
  }) {
    if (newUnitCost <= 0) return null;

    final PurchaseStringList messagesAr = [];
    final PurchaseStringList messagesEn = [];
    bool cartonOrZero = false;
    bool lossOrZeroMargin = false;

    final String labelAr = itemName.trim().isEmpty ? 'الصنف' : itemName.trim();
    final String labelEn = itemName.trim().isEmpty ? 'Item' : itemName.trim();

    if (previousUnitCost > 0) {
      final double ratio = newUnitCost / previousUnitCost;
      if (ratio >= 3.0) {
        cartonOrZero = true;
        messagesAr.add(
          '• شذوذ سعر ($labelAr): التكلفة الجديدة (${_roundMoneyStatic(newUnitCost)}) أعلى بـ ${ratio.toStringAsFixed(1)}× من آخر تكلفة (${_roundMoneyStatic(previousUnitCost)}) — تأكد إنك لم تُدخل سعر كرتونة/دستة أو صفراً زائداً.',
        );
        messagesEn.add(
          '• Price anomaly ($labelEn): New cost (${_roundMoneyStatic(newUnitCost)}) is ${ratio.toStringAsFixed(1)}x previous cost (${_roundMoneyStatic(previousUnitCost)}) — check carton/extra zero.',
        );
      } else if (ratio <= 0.35) {
        cartonOrZero = true;
        messagesAr.add(
          '• شذوذ سعر ($labelAr): التكلفة الجديدة (${_roundMoneyStatic(newUnitCost)}) أقل بكثير من آخر تكلفة (${_roundMoneyStatic(previousUnitCost)}) — تأكد من عدم سقوط صفر.',
        );
        messagesEn.add(
          '• Price anomaly ($labelEn): New cost (${_roundMoneyStatic(newUnitCost)}) is far below previous cost (${_roundMoneyStatic(previousUnitCost)}) — check for a dropped zero.',
        );
      }
    }

    if (sellingPrice > 0 && newUnitCost >= sellingPrice) {
      lossOrZeroMargin = true;
      messagesAr.add(
        '• تنبيه خسارة ($labelAr): التكلفة الصافية للقطعة (${_roundMoneyStatic(newUnitCost)}) أعلى من أو تساوي سعر البيع (${_roundMoneyStatic(sellingPrice)}).',
      );
      messagesEn.add(
        '• Loss alert ($labelEn): Landed unit cost (${_roundMoneyStatic(newUnitCost)}) is >= selling price (${_roundMoneyStatic(sellingPrice)}).',
      );
    }

    if (!cartonOrZero && !lossOrZeroMargin) return null;

    return PriceAnomalyResult(
      isCartonOrZeroAnomaly: cartonOrZero,
      isLossOrZeroMargin: lossOrZeroMargin,
      messageAr: messagesAr.join('\n'),
      messageEn: messagesEn.join('\n'),
    );
  }

  /// توليد بصمة فريدة للفاتورة لمنع إدخال نفس الفاتورة مرتين
  static String buildInvoiceFingerprint({
    required String supplierName,
    required String invoiceNumber,
    required DateTime invoiceDate,
    required double netAmount,
    required int itemCount,
  }) {
    final String supplierKey =
    normalizeSearchText(supplierName).replaceAll(' ', '');
    final String invoiceKey = _normalizeCode(invoiceNumber);
    final String dateKey =
        '${invoiceDate.year}-${invoiceDate.month.toString().padLeft(2, '0')}-${invoiceDate.day.toString().padLeft(2, '0')}';
    final String amountKey = _roundMoneyStatic(netAmount).toStringAsFixed(2);
    return '${supplierKey}_${invoiceKey}_${dateKey}_${amountKey}_$itemCount';
  }

  /// دالة ترحيل الفاتورة المعتمدة (بصمة منع التكرار + توزيع الخصم والنولون على FIFO + WriteBatch ذري)
  Future<String> processApprovedInvoice({
    required String supplierName,
    required String invoiceNumber,
    required DateTime invoiceDate,
    required List<PurchaseJsonMap> items,
    String source = 'manual',
    String supplierPhone = '',
    double discountAmount = 0.0,
    double taxAmount = 0.0,
    double landedShippingCost = 0.0,
    bool distributeDiscountToFifo = true,
    bool shippingIncludedInSupplierBill = false,
    bool allowDuplicateInvoice = false,
    double? netPayableOverride,
  }) async {
    if (items.isEmpty) {
      throw Exception('الفاتورة فارغة — أضف صنفاً واحداً على الأقل.');
    }

    final String cleanSupplierName =
    supplierName.trim().isEmpty ? 'مورد عام' : supplierName.trim();
    final String cleanPhone = _normalizePhone(supplierPhone);
    final String cleanInvoiceNumber =
    invoiceNumber.trim().isEmpty ? 'INV-AUTO' : invoiceNumber.trim();
    final Timestamp firestoreInvoiceDate = Timestamp.fromDate(invoiceDate);

    // 1. حساب الإجمالي الخام قبل التوزيع
    double grossInvoiceAmount = 0.0;
    for (final item in items) {
      final int rawQuantity = _toInt(item['qty'], fallback: 1);
      final double unitPrice = _toDouble(item['price'], fallback: 0.0);
      grossInvoiceAmount =
          _roundMoney(grossInvoiceAmount + (rawQuantity * unitPrice));
    }

    final double safeDiscount = _roundMoney(
      discountAmount.clamp(0.0, grossInvoiceAmount).toDouble(),
    );
    final double safeTax = _roundMoney(taxAmount < 0 ? 0.0 : taxAmount);
    final double safeShipping =
    _roundMoney(landedShippingCost < 0 ? 0.0 : landedShippingCost);

    final double computedSupplierNet =
    _roundMoney((grossInvoiceAmount - safeDiscount) + safeTax);
    final double baseSupplierNet =
    (netPayableOverride != null && netPayableOverride > 0)
        ? _roundMoney(netPayableOverride)
        : computedSupplierNet;

    final double supplierCreditAmount = shippingIncludedInSupplierBill
        ? _roundMoney(baseSupplierNet + safeShipping)
        : baseSupplierNet;

    // قيمة المخزون المضافة (توزيع الخصم على FIFO أم قيد خصم مكتسب)
    final double targetInventoryValue = distributeDiscountToFifo
        ? _roundMoney(baseSupplierNet + safeShipping)
        : _roundMoney(baseSupplierNet + safeDiscount + safeShipping);

    final double totalAdjustmentToDistribute =
    _roundMoney(targetInventoryValue - grossInvoiceAmount);

    // 2. فحص بصمة الفاتورة لمنع التكرار قبل أي كتابة
    final String invoiceFingerprint = buildInvoiceFingerprint(
      supplierName: cleanSupplierName,
      invoiceNumber: cleanInvoiceNumber,
      invoiceDate: invoiceDate,
      netAmount: supplierCreditAmount,
      itemCount: items.length,
    );

    if (!allowDuplicateInvoice) {
      final fingerprintSnap = await _firestore
          .collection('purchases')
          .where('invoiceFingerprint', isEqualTo: invoiceFingerprint)
          .limit(1)
          .get();
      if (fingerprintSnap.docs.isNotEmpty) {
        throw Exception(
          'تم منع التكرار: الفاتورة رقم #$cleanInvoiceNumber للمورد "$cleanSupplierName" مسجلة مسبقاً بنفس القيمة والتاريخ.',
        );
      }

      if (cleanInvoiceNumber != 'INV-AUTO') {
        final legacySnap = await _firestore
            .collection('purchases')
            .where('invoiceNumber', isEqualTo: cleanInvoiceNumber)
            .where('supplierName', isEqualTo: cleanSupplierName)
            .limit(1)
            .get();
        if (legacySnap.docs.isNotEmpty) {
          throw Exception(
            'تم منع التكرار: يوجد فاتورة سابقة بنفس الرقم (#$cleanInvoiceNumber) للمورد "$cleanSupplierName".',
          );
        }
      }
    }

    // 3. تحديد المورد (أو تجهيز مستند مورد جديد) قبل بناء دفعات الـ FIFO
    String supplierId = '';
    DocumentSnapshot? existingSupplierDoc;
    final byNameSnap = await _firestore
        .collection(_suppliersCollection)
        .where('name', isEqualTo: cleanSupplierName)
        .limit(1)
        .get();
    if (byNameSnap.docs.isNotEmpty) {
      existingSupplierDoc = byNameSnap.docs.first;
    } else if (cleanPhone.length >= 7) {
      final byPhoneSnap = await _firestore
          .collection(_suppliersCollection)
          .where('phone', isEqualTo: cleanPhone)
          .limit(1)
          .get();
      if (byPhoneSnap.docs.isNotEmpty) {
        existingSupplierDoc = byPhoneSnap.docs.first;
      }
    }

    final WriteBatch batch = _firestore.batch();
    if (existingSupplierDoc != null) {
      supplierId = existingSupplierDoc.id;
      final PurchaseJsonMap supplierUpdate = {
        'balance': FieldValue.increment(-supplierCreditAmount),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (cleanPhone.isNotEmpty) {
        final Object? rawSupplierData = existingSupplierDoc.data();
        final String existingPhone = rawSupplierData is Map
            ? (rawSupplierData['phone']?.toString().trim() ?? '')
            : '';
        if (existingPhone.isEmpty) {
          supplierUpdate['phone'] = cleanPhone;
        }
      }
      batch.update(existingSupplierDoc.reference, supplierUpdate);
    } else {
      final DocumentReference newSupplierRef =
      _firestore.collection(_suppliersCollection).doc();
      supplierId = newSupplierRef.id;
      batch.set(newSupplierRef, {
        'id': supplierId,
        'name': cleanSupplierName,
        'phone': cleanPhone,
        'type': 'supplier',
        'supplierMode': 'stock',
        'balance': -supplierCreditAmount,
        'createdAt': firestoreInvoiceDate,
      });
    }

    // 4. تجهيز الأصناف وتوزيع الخصم/النولون/الضريبة على تكلفة الـ FIFO
    final List<PurchaseJsonMap> archivedItems = [];
    double allocatedAdjustmentSoFar = 0.0;
    final int nowMillis = DateTime.now().millisecondsSinceEpoch;

    for (int index = 0; index < items.length; index++) {
      final PurchaseJsonMap item = items[index];
      final String name =
      (item['mappedName'] ?? item['rawAiName'] ?? 'Unknown Product')
          .toString()
          .trim();
      final int rawQuantity = _toInt(item['qty'], fallback: 1);
      final double unitPrice = _toDouble(item['price'], fallback: 0.0);
      int conversionFactor = _toInt(item['conversionFactor'], fallback: 1);
      if (conversionFactor <= 0) conversionFactor = 1;

      final int totalPieces = rawQuantity * conversionFactor;
      final double rawItemTotal = _roundMoney(rawQuantity * unitPrice);

      // نصيب هذا الصنف من تعديل التكلفة (النولون + الضريبة - الخصم إن كان موزعاً)
      double itemAdjustment = 0.0;
      if (index == items.length - 1) {
        itemAdjustment =
            _roundMoney(totalAdjustmentToDistribute - allocatedAdjustmentSoFar);
      } else if (grossInvoiceAmount > 0) {
        final double weight = rawItemTotal / grossInvoiceAmount;
        itemAdjustment = _roundMoney(totalAdjustmentToDistribute * weight);
        allocatedAdjustmentSoFar =
            _roundMoney(allocatedAdjustmentSoFar + itemAdjustment);
      }

      final double landedItemTotal = _roundMoney(
        (rawItemTotal + itemAdjustment).clamp(0.0, double.infinity).toDouble(),
      );
      final double rawCostPerPiece =
      totalPieces > 0 ? _roundMoney(rawItemTotal / totalPieces) : 0.0;
      final double landedCostPerPiece =
      totalPieces > 0 ? _roundMoney(landedItemTotal / totalPieces) : 0.0;

      final double rawSell = _toDouble(
        item['sellingPrice'],
        fallback: landedCostPerPiece * 1.25,
      );
      final double sellingPrice = _roundMoney(rawSell);
      final String mainCategory =
      (item['mainCategory'] ?? 'Computers & Systems').toString();
      final String subCategory = (item['subCategory'] ?? 'Laptops').toString();
      final String barcode = (item['barcode'] ?? '').toString().trim();
      final String brand = (item['brand'] ?? '').toString().trim();
      final String modelNumber = (item['modelNumber'] ?? '').toString().trim();
      final bool forceNewProduct = item['forceNewProduct'] == true;

      final String batchId = 'batch_${cleanInvoiceNumber}_${nowMillis}_$index';
      final PurchaseJsonMap newBatchData = {
        'batchId': batchId,
        'quantity': totalPieces,
        'costPrice': landedCostPerPiece,
        'rawUnitCost': rawCostPerPiece,
        'supplier': cleanSupplierName,
        'supplierName': cleanSupplierName,
        'supplierId': supplierId,
        'invoiceNumber': cleanInvoiceNumber,
        'dateAdded': firestoreInvoiceDate,
      };

      PurchaseStringList imageUrls = [];
      final Object? rawImages = item['imageUrls'];
      if (rawImages is List) {
        imageUrls = rawImages
            .map((e) => e?.toString().trim() ?? '')
            .where((url) => url.isNotEmpty)
            .toList();
      }

      String? mappedId =
      forceNewProduct ? null : item['mappedId']?.toString().trim();

      if (!forceNewProduct && (mappedId == null || mappedId.isEmpty)) {
        if (barcode.isNotEmpty) {
          final byBarcodeSnap = await _firestore
              .collection('products')
              .where('barcode', isEqualTo: barcode)
              .limit(1)
              .get();
          if (byBarcodeSnap.docs.isNotEmpty) {
            mappedId = byBarcodeSnap.docs.first.id;
          }
        }
        if (mappedId == null || mappedId.isEmpty) {
          final querySnap = await _firestore
              .collection('products')
              .where('name', isEqualTo: name)
              .limit(1)
              .get();
          if (querySnap.docs.isNotEmpty) {
            mappedId = querySnap.docs.first.id;
          }
        }
      }

      String resolvedProductId = '';
      if (mappedId != null && mappedId.isNotEmpty) {
        resolvedProductId = mappedId;
        final DocumentReference productRef =
        _firestore.collection('products').doc(mappedId);
        final PurchaseJsonMap updateData = {
          'batches': FieldValue.arrayUnion([newBatchData]),
          'stockQuantity': FieldValue.increment(totalPieces),
          'inStock': totalPieces > 0,
          'costPrice': landedCostPerPiece,
          'updatedAt': FieldValue.serverTimestamp(),
        };
        if (sellingPrice > 0) {
          updateData['price'] = sellingPrice;
        }
        if (barcode.isNotEmpty) updateData['barcode'] = barcode;
        if (brand.isNotEmpty) updateData['brand'] = brand;
        if (modelNumber.isNotEmpty) updateData['modelNumber'] = modelNumber;
        if (imageUrls.isNotEmpty) {
          updateData['imageUrl'] = imageUrls.first;
          updateData['imageUrls'] = FieldValue.arrayUnion(imageUrls);
        }
        batch.update(productRef, updateData);
      } else {
        final DocumentReference newProductRef =
        _firestore.collection('products').doc();
        resolvedProductId = newProductRef.id;
        batch.set(newProductRef, {
          'name': name,
          'description':
          'Added via purchase invoice #$cleanInvoiceNumber from supplier: $cleanSupplierName',
          'price': sellingPrice,
          'costPrice': landedCostPerPiece,
          'category': mainCategory,
          'subCategory': subCategory,
          if (barcode.isNotEmpty) 'barcode': barcode,
          if (brand.isNotEmpty) 'brand': brand,
          if (modelNumber.isNotEmpty) 'modelNumber': modelNumber,
          'imageUrl': imageUrls.isNotEmpty ? imageUrls.first : '',
          'imageUrls': imageUrls,
          'images': <String>[],
          'variations': <dynamic>[],
          'inStock': totalPieces > 0,
          'isActive': false,
          'stockQuantity': totalPieces,
          'batches': [newBatchData],
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      archivedItems.add({
        'productId': resolvedProductId,
        'batchId': batchId,
        'productName': name,
        if (barcode.isNotEmpty) 'barcode': barcode,
        if (brand.isNotEmpty) 'brand': brand,
        if (modelNumber.isNotEmpty) 'modelNumber': modelNumber,
        'quantity': rawQuantity,
        'conversionFactor': conversionFactor,
        'totalPieces': totalPieces,
        'unitPrice': _roundMoney(unitPrice),
        'rawCostPerPiece': rawCostPerPiece,
        'costPerPiece': landedCostPerPiece,
        'sellingPrice': sellingPrice,
        'rawTotalCost': rawItemTotal,
        'totalCost': landedItemTotal,
        'category': mainCategory,
        'subCategory': subCategory,
      });
    }

    // 5. بناء القيد المحاسبي المزدوج المتوازن 100% في ledger_entries
    final List<PurchaseJsonMap> journalEntries = [
      {
        'account': 'المخزون',
        'debit': targetInventoryValue,
        'credit': 0.0,
      },
      {
        'account': 'المورد: $cleanSupplierName',
        'debit': 0.0,
        'credit': supplierCreditAmount,
      },
    ];

    if (!distributeDiscountToFifo && safeDiscount > 0) {
      journalEntries.add({
        'account': 'خصم مكتسب (مشتريات)',
        'debit': 0.0,
        'credit': safeDiscount,
      });
    }

    if (safeShipping > 0 && !shippingIncludedInSupplierBill) {
      journalEntries.add({
        'account': 'الخزينة (كاش)',
        'debit': 0.0,
        'credit': safeShipping,
      });
    }

    final DocumentReference ledgerRef =
    _firestore.collection('ledger_entries').doc();
    final int numericInvoiceNumber =
        int.tryParse(cleanInvoiceNumber.replaceAll(RegExp(r'[^0-9]'), '')) ??
            1000;
    batch.set(ledgerRef, {
      'id': ledgerRef.id,
      'date': firestoreInvoiceDate,
      'timestamp': firestoreInvoiceDate,
      'type': 'purchase',
      'transactionType': 'purchase_invoice',
      'sourceTrack': 'owned_stock',
      'partnerId': supplierId,
      'accountId': supplierId,
      'partnerName': cleanSupplierName,
      'orderId': cleanInvoiceNumber,
      'orderNumber': numericInvoiceNumber,
      'supplierId': supplierId,
      'supplierName': cleanSupplierName,
      'amount': supplierCreditAmount,
      'inventoryValue': targetInventoryValue,
      'discountAmount': safeDiscount,
      'earnedDiscount': distributeDiscountToFifo ? 0.0 : safeDiscount,
      'landedShippingCost': safeShipping,
      'totalDebit': targetInventoryValue,
      'totalCredit': targetInventoryValue,
      'description':
      'فاتورة مشتريات #$cleanInvoiceNumber — $cleanSupplierName (${archivedItems.length} أصناف)',
      'entries': journalEntries,
    });

    // 6. أرشفة الفاتورة (سجل ثابت لا يُعدّل ولا يُحذف)
    final DocumentReference purchaseInvoiceRef =
    _firestore.collection('purchases').doc();
    batch.set(purchaseInvoiceRef, {
      'invoiceId': purchaseInvoiceRef.id,
      'invoiceNumber': cleanInvoiceNumber,
      'invoiceFingerprint': invoiceFingerprint,
      'supplierId': supplierId,
      'supplierName': cleanSupplierName,
      'date': firestoreInvoiceDate,
      'grossAmount': grossInvoiceAmount,
      'discountAmount': safeDiscount,
      'distributeDiscountToFifo': distributeDiscountToFifo,
      'taxAmount': safeTax,
      'landedShippingCost': safeShipping,
      'shippingIncludedInSupplierBill': shippingIncludedInSupplierBill,
      'inventoryTotalValue': targetInventoryValue,
      'totalAmount': supplierCreditAmount,
      'itemCount': items.length,
      'items': archivedItems,
      'status': 'approved',
      'source': source,
    });

    await batch.commit();
    return purchaseInvoiceRef.id;
  }

  /// مسار مرتجع المشتريات للمورد (خصم ذري من دفعة الـ FIFO + تحديث رصيد المورد + قيد عكسي في ledger_entries)
  Future<void> processSupplierPurchaseReturn({
    required String purchaseInvoiceNumber,
    required String supplierId,
    required String supplierName,
    required String productId,
    required String productName,
    required int returnQuantity,
    required double unitCost,
    String? targetBatchId,
    String reason = 'مرتجع مشتريات للمورد',
    String refundMethod = 'supplier_balance', // supplier_balance | cash
  }) async {
    if (returnQuantity <= 0) {
      throw Exception('الكمية المرتجعة يجب أن تكون أكبر من صفر.');
    }
    if (productId.trim().isEmpty) {
      throw Exception('معرّف المنتج غير صالح.');
    }

    final DocumentReference productRef =
    _firestore.collection('products').doc(productId.trim());
    final DocumentReference? supplierRef = supplierId.trim().isNotEmpty
        ? _firestore.collection(_suppliersCollection).doc(supplierId.trim())
        : null;

    await _firestore.runTransaction((tx) async {
      // 1. جميع القراءات أولاً
      final DocumentSnapshot productSnap = await tx.get(productRef);
      final Object? rawProductData = productSnap.data();
      if (!productSnap.exists || rawProductData is! Map) {
        throw Exception('المنتج غير موجود في المخزون.');
      }

      DocumentSnapshot? supplierSnap;
      if (supplierRef != null) {
        supplierSnap = await tx.get(supplierRef);
      }

      final PurchaseJsonMap productData =
      Map<String, dynamic>.from(rawProductData);
      final int currentStock = _toInt(productData['stockQuantity'], fallback: 0);
      if (currentStock < returnQuantity) {
        throw Exception(
          'الكمية المتاحة في المخزون ($currentStock) أقل من الكمية المطلوب إرجاعها للمورد ($returnQuantity).',
        );
      }

      final List<PurchaseJsonMap> batches = [];
      final Object? rawBatches = productData['batches'];
      if (rawBatches is List) {
        for (final entry in rawBatches) {
          if (entry is Map) {
            batches.add(Map<String, dynamic>.from(entry));
          }
        }
      }

      int remainingToDeduct = returnQuantity;
      double actualDeductedCost = 0.0;

      // الأولوية 1: خصم من نفس الدفعة المحددة (targetBatchId) إن وجدت
      if (targetBatchId != null && targetBatchId.trim().isNotEmpty) {
        for (int i = 0; i < batches.length && remainingToDeduct > 0; i++) {
          if ((batches[i]['batchId'] ?? '').toString() == targetBatchId) {
            final int batchQuantity =
            _toInt(batches[i]['quantity'], fallback: 0);
            if (batchQuantity <= 0) continue;
            final int take = batchQuantity >= remainingToDeduct
                ? remainingToDeduct
                : batchQuantity;
            final double batchCost = _toDouble(
              batches[i]['costPrice'],
              fallback: unitCost,
            );
            batches[i]['quantity'] = batchQuantity - take;
            remainingToDeduct -= take;
            actualDeductedCost =
                _roundMoney(actualDeductedCost + (take * batchCost));
          }
        }
      }

      // الأولوية 2: خصم من دفعات نفس المورد
      if (remainingToDeduct > 0) {
        for (int i = 0; i < batches.length && remainingToDeduct > 0; i++) {
          final String batchSupplierId =
          (batches[i]['supplierId'] ?? '').toString();
          final String batchSupplierName =
          (batches[i]['supplierName'] ?? batches[i]['supplier'] ?? '')
              .toString();
          final bool sameSupplier =
              (supplierId.isNotEmpty && batchSupplierId == supplierId) ||
                  (supplierName.isNotEmpty &&
                      batchSupplierName == supplierName);
          if (!sameSupplier) continue;

          final int batchQuantity = _toInt(batches[i]['quantity'], fallback: 0);
          if (batchQuantity <= 0) continue;
          final int take = batchQuantity >= remainingToDeduct
              ? remainingToDeduct
              : batchQuantity;
          final double batchCost = _toDouble(
            batches[i]['costPrice'],
            fallback: unitCost,
          );
          batches[i]['quantity'] = batchQuantity - take;
          remainingToDeduct -= take;
          actualDeductedCost =
              _roundMoney(actualDeductedCost + (take * batchCost));
        }
      }

      // الأولوية 3: استكمال المتبقي بنظام FIFO من أقدم الدفعات
      if (remainingToDeduct > 0) {
        for (int i = 0; i < batches.length && remainingToDeduct > 0; i++) {
          final int batchQuantity = _toInt(batches[i]['quantity'], fallback: 0);
          if (batchQuantity <= 0) continue;
          final int take = batchQuantity >= remainingToDeduct
              ? remainingToDeduct
              : batchQuantity;
          final double batchCost = _toDouble(
            batches[i]['costPrice'],
            fallback: unitCost,
          );
          batches[i]['quantity'] = batchQuantity - take;
          remainingToDeduct -= take;
          actualDeductedCost =
              _roundMoney(actualDeductedCost + (take * batchCost));
        }
      }

      // حذف الدفعات الفارغة وإعادة حساب المخزون الفعلي من مجموع الدفعات
      final List<PurchaseJsonMap> remainingBatches = [];
      int batchesTotalStock = 0;
      for (final batchItem in batches) {
        final int quantity = _toInt(batchItem['quantity'], fallback: 0);
        if (quantity > 0) {
          remainingBatches.add(batchItem);
          batchesTotalStock += quantity;
        }
      }

      final int fallbackStock =
      currentStock > returnQuantity ? currentStock - returnQuantity : 0;
      final int newStock =
      batches.isNotEmpty ? batchesTotalStock : fallbackStock;

      final double totalReturnValue = actualDeductedCost > 0
          ? actualDeductedCost
          : _roundMoney(returnQuantity * unitCost);

      // 2. جميع الكتابات الذرية
      tx.update(productRef, {
        'batches': remainingBatches,
        'stockQuantity': newStock,
        'inStock': newStock > 0,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      final String cleanSupplierName =
      supplierName.trim().isEmpty ? 'مورد' : supplierName.trim();

      if (refundMethod == 'supplier_balance' &&
          supplierRef != null &&
          supplierSnap != null &&
          supplierSnap.exists) {
        tx.update(supplierRef, {
          'balance': FieldValue.increment(totalReturnValue),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      final Timestamp nowTimestamp = Timestamp.now();
      final DocumentReference ledgerRef =
      _firestore.collection('ledger_entries').doc();
      final String debitAccount = refundMethod == 'cash'
          ? 'الخزينة (كاش)'
          : 'المورد: $cleanSupplierName';

      tx.set(ledgerRef, {
        'id': ledgerRef.id,
        'date': nowTimestamp,
        'timestamp': nowTimestamp,
        'type': 'purchase_return',
        'transactionType': 'purchase_return',
        'sourceTrack': 'owned_stock',
        'isReversal': true,
        'partnerId': supplierId,
        'accountId': supplierId,
        'partnerName': cleanSupplierName,
        'supplierId': supplierId,
        'supplierName': cleanSupplierName,
        'orderId': purchaseInvoiceNumber,
        'productId': productId,
        'productName': productName,
        'quantity': returnQuantity,
        'unitCost': _roundMoney(totalReturnValue / returnQuantity),
        'refundMethod': refundMethod,
        'amount': totalReturnValue,
        'totalDebit': totalReturnValue,
        'totalCredit': totalReturnValue,
        'description':
        'مرتجع مشتريات للمورد ($cleanSupplierName) — $productName × $returnQuantity — فاتورة #$purchaseInvoiceNumber ($reason)',
        'entries': [
          {
            'account': debitAccount,
            'debit': totalReturnValue,
            'credit': 0.0,
          },
          {
            'account': 'المخزون',
            'debit': 0.0,
            'credit': totalReturnValue,
          },
        ],
      });
    });
  }
}