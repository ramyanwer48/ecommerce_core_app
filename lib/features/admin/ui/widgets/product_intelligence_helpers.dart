import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_config_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_product_model.dart';
typedef JsonMap = Map<String, dynamic>;
class StockCostSnapshot {
  final double fifoCost;
  final double latestCost;
  final String lastSupplier;

  const StockCostSnapshot({
    required this.fifoCost,
    required this.latestCost,
    required this.lastSupplier,
  });

  double get effectiveCost => fifoCost > 0 ? fifoCost : latestCost;
}

class StockProductRef {
  final String id;
  final String name;
  final String brand;
  final String modelNumber;
  final String barcode;
  final double sellingPrice;
  final int stockQuantity;
  final bool isActive;
  final StockCostSnapshot cost;

  const StockProductRef({
    required this.id,
    required this.name,
    required this.brand,
    required this.modelNumber,
    required this.barcode,
    required this.sellingPrice,
    required this.stockQuantity,
    required this.isActive,
    required this.cost,
  });

  factory StockProductRef.fromDoc(QueryDocumentSnapshot doc) {
    final data = Map<String, dynamic>.from((doc.data() as Map?) ?? const {});
    return StockProductRef(
      id: doc.id,
      name: (data['name'] ?? '').toString().trim(),
      brand: (data['brand'] ?? '').toString().trim(),
      modelNumber: (data['modelNumber'] ?? data['model'] ?? '').toString().trim(),
      barcode: (data['barcode'] ?? data['sku'] ?? '').toString().trim(),
      sellingPrice: odParseDouble(data['price']),
      stockQuantity: odParseInt(data['stockQuantity']),
      isActive: data['isActive'] != false,
      cost: ProductIntelligenceHelpers.extractStockCost(data),
    );
  }
}

class ProductIntelligenceHelpers {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static Stream<OnDemandConfigModel> watchConfig() {
    return _firestore
        .collection('on_demand_settings')
        .doc('main_config')
        .snapshots()
        .map((snap) {
      if (!snap.exists || snap.data() == null) {
        return OnDemandConfigModel.defaults();
      }
      return OnDemandConfigModel.fromJson(snap.data()!);
    });
  }

  static StockCostSnapshot extractStockCost(Map<String, dynamic> data) {
    double fifoCost = 0.0;
    double latestCost = 0.0;
    String lastSupplier = '';

    final rawBatches = data['batches'];
    if (rawBatches is List && rawBatches.isNotEmpty) {
      for (final raw in rawBatches) {
        if (raw is! Map) continue;
        final qty = odParseInt(raw['quantity']);
        final cost = odParseDouble(raw['costPrice']);
        final sup = (raw['supplier'] ?? '').toString().trim();
        if (qty > 0 && fifoCost <= 0 && cost > 0) {
          fifoCost = cost;
        }
        if (cost > 0) {
          latestCost = cost;
        }
        if (sup.isNotEmpty && sup != 'غير محدد') {
          lastSupplier = sup;
        }
      }
    }

    final fallbackCost = odParseDouble(
      data['costPrice'] ?? data['purchasePrice'] ?? data['wholesalePrice'],
    );
    if (fifoCost <= 0) fifoCost = latestCost > 0 ? latestCost : fallbackCost;
    if (latestCost <= 0) latestCost = fifoCost;

    return StockCostSnapshot(
      fifoCost: odRoundMoney(fifoCost),
      latestCost: odRoundMoney(latestCost),
      lastSupplier: lastSupplier,
    );
  }

  static String normalizeToken(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'[\u064B-\u065F]'), '')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'[^a-z0-9\u0621-\u064A]+'), ' ')
        .trim();
  }

  static Set<String> _meaningfulTokens(String raw) {
    const stopWords = {
      'the',
      'and',
      'with',
      'for',
      'original',
      'new',
      'pro',
      'plus',
      'من',
      'مع',
      'جديد',
      'اصلي',
      'أصلي',
      'ممتاز',
    };
    return normalizeToken(raw)
        .split(' ')
        .where((t) => t.length >= 2 && !stopWords.contains(t))
        .toSet();
  }

  static bool _isStrongNameMatch(String a, String b) {
    final normA = normalizeToken(a);
    final normB = normalizeToken(b);
    if (normA.isEmpty || normB.isEmpty) return false;
    if (normA == normB) return true;

    final tokensA = _meaningfulTokens(normA);
    final tokensB = _meaningfulTokens(normB);
    if (tokensA.length < 2 || tokensB.length < 2) return false;

    final intersection = tokensA.intersection(tokensB).length;
    final minLen =
    tokensA.length < tokensB.length ? tokensA.length : tokensB.length;
    final ratio = intersection / minLen;

    // تحقق إضافي: تطابق رموز الموديل الرقمية (مثل M185 أو 5410)
    final modelCodesA = tokensA
        .where((t) => RegExp(r'^[a-z]*\d+[a-z\d]*$').hasMatch(t) && t.length >= 3)
        .toSet();
    final modelCodesB = tokensB
        .where((t) => RegExp(r'^[a-z]*\d+[a-z\d]*$').hasMatch(t) && t.length >= 3)
        .toSet();
    if (modelCodesA.isNotEmpty && modelCodesB.isNotEmpty) {
      final sharedCodes = modelCodesA.intersection(modelCodesB);
      if (sharedCodes.isEmpty) return false;
    }

    return intersection >= 2 && ratio >= 0.72;
  }

  /// مطابقة منتج مخزون مع كتالوج التوريد بـ 3 مستويات (باركود -> ماركة+موديل -> تشابه اسم)
  static OnDemandProductModel? findMatchingOnDemand({
    required String name,
    required String brand,
    required String modelNumber,
    required String barcode,
    required List<OnDemandProductModel> onDemandProducts,
  }) {
    final cleanBarcode = barcode.trim().toLowerCase();
    final stockKey = OnDemandProductModel.buildNormalizedKey(brand, modelNumber);

    for (final od in onDemandProducts) {
      if (od.isArchived) continue;
      // المستوى 1: باركود
      if (cleanBarcode.isNotEmpty &&
          od.barcodes.any((b) => b.trim().toLowerCase() == cleanBarcode)) {
        return od;
      }
      // المستوى 2: ماركة + موديل
      if (stockKey.length >= 4 &&
          od.normalizedMatchKey.isNotEmpty &&
          od.normalizedMatchKey == stockKey) {
        return od;
      }
    }

    // المستوى 3: تشابه الاسم الذكي
    for (final od in onDemandProducts) {
      if (od.isArchived) continue;
      if (_isStrongNameMatch(name, od.name)) {
        return od;
      }
    }
    return null;
  }

  /// مطابقة منتج توريد مع المخزون بـ 3 مستويات
  static StockProductRef? findMatchingStock({
    required OnDemandProductModel odProduct,
    required List<StockProductRef> stockProducts,
  }) {
    final odBarcodes =
    odProduct.barcodes.map((b) => b.trim().toLowerCase()).toSet();

    for (final st in stockProducts) {
      if (st.barcode.isNotEmpty &&
          odBarcodes.contains(st.barcode.toLowerCase())) {
        return st;
      }
      final stKey =
      OnDemandProductModel.buildNormalizedKey(st.brand, st.modelNumber);
      if (odProduct.normalizedMatchKey.length >= 4 &&
          stKey.isNotEmpty &&
          stKey == odProduct.normalizedMatchKey) {
        return st;
      }
    }

    for (final st in stockProducts) {
      if (_isStrongNameMatch(odProduct.name, st.name)) {
        return st;
      }
    }
    return null;
  }

  /// قرار الأدمن الذري في حالة التقاطع (لا إخفاء تلقائي بدون موافقة الأدمن)
  static Future<bool> applyOverlapDecision({
    required BuildContext context,
    required String stockDocId,
    required String onDemandDocId,
    required bool preferStock,
  }) async {
    final isArabic = context.isArabicRead;
    try {
      final batch = _firestore.batch();
      final stockRef = _firestore.collection('products').doc(stockDocId);
      final odRef = _firestore.collection('on_demand_products').doc(onDemandDocId);

      batch.update(stockRef, {
        'isActive': preferStock,
        'overlapDecisionAt': FieldValue.serverTimestamp(),
        'overlapPreferredTrack': preferStock ? 'owned_stock' : 'on_demand',
      });
      batch.update(odRef, {
        'isFrozen': preferStock,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();

      if (context.mounted) {
        await OnDemandUI.showStatusDialog(
          context: context,
          title: isArabic ? 'تم تنفيذ قرارك' : 'Decision Applied',
          message: preferStock
              ? (isArabic
              ? 'تم تفعيل عرض منتج المخزون للعملاء وتجميد منتج التوريد مؤقتاً.'
              : 'Owned stock activated and on-demand listing frozen.')
              : (isArabic
              ? 'تم تفعيل عرض منتج التوريد للعملاء وتجميد عرض المخزون مؤقتاً.'
              : 'On-demand listing activated and owned stock hidden.'),
        );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        await OnDemandUI.showStatusDialog(
          context: context,
          title: isArabic ? 'تعذر التنفيذ' : 'Action Failed',
          message: '$e',
          isError: true,
        );
      }
      return false;
    }
  }

  /// شارة صافي الربح الحقيقي بعد التغليف والطباعة والعمولات الخفية
  static Widget buildTrueNetProfitChip({
    required BuildContext context,
    required OnDemandConfigModel config,
    required double sellingPrice,
    required double baseCost,
    double extraFee = 0.0,
  }) {
    final isArabic = context.isArabic;
    if (sellingPrice <= 0) {
      return _statusChip(
        icon: Icons.error_outline_rounded,
        text: isArabic ? 'السعر غير محدد (0 ج)' : 'Price not set',
        color: OnDemandUI.dangerRed,
      );
    }
    if (baseCost <= 0) {
      return _statusChip(
        icon: Icons.help_outline_rounded,
        text: isArabic
            ? 'تكلفة غير مسجّلة (COGS = 0)'
            : 'Missing Cost (COGS = 0)',
        color: Colors.amber.shade800,
      );
    }

    final hidden = config.calculateHiddenOrderCost(
      sellingPrice: sellingPrice,
      extraFee: extraFee,
    );
    final trueNet = config.calculateTrueNetProfit(
      sellingPrice: sellingPrice,
      baseCost: baseCost,
      extraFee: extraFee,
    );
    final isLoss = trueNet <= 0;
    final isLow = !isLoss && trueNet < config.minNetProfitEgp;

    final Color color = isLoss
        ? OnDemandUI.dangerRed
        : (isLow ? Colors.orange.shade800 : Colors.green.shade700);
    final IconData icon = isLoss
        ? Icons.trending_down_rounded
        : (isLow ? Icons.warning_amber_rounded : Icons.savings_rounded);

    final String label = isArabic
        ? 'صافي حقيقي: ${OnDemandUI.formatMoney(context, trueNet)} (تكلفة ${context.fmtNum(baseCost.toStringAsFixed(0))} + خفي ${context.fmtNum(hidden.toStringAsFixed(0))})'
        : 'True Net: ${OnDemandUI.formatMoney(context, trueNet)} (Cost ${baseCost.toStringAsFixed(0)} + Hidden ${hidden.toStringAsFixed(0)})';

    return _statusChip(icon: icon, text: label, color: color);
  }

  static Widget _statusChip({
    required IconData icon,
    required String text,
    required Color color,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 11.2,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// بانر كاشف التقاطع بين المخزون والتوريد بأزرار قرار واضحة للأدمن
  static Widget buildOverlapBanner({
    required BuildContext context,
    required String stockDocId,
    required int stockQty,
    required double stockCost,
    required double stockSellPrice,
    required bool stockIsActive,
    required String onDemandDocId,
    required String supplierName,
    required double supplierWholesale,
    required double onDemandSellPrice,
    required bool onDemandIsFrozen,
  }) {
    final isArabic = context.isArabic;
    final bool supplierCheaper =
        stockCost > 0 && supplierWholesale > 0 && supplierWholesale < stockCost;
    final double diff = (stockCost - supplierWholesale).abs();

    final String comparisonLine = (stockCost > 0 && supplierWholesale > 0)
        ? (supplierCheaper
        ? (isArabic
        ? 'مورد التوريد أرخص بـ ${OnDemandUI.formatMoney(context, diff)}'
        : 'Supplier is cheaper by ${OnDemandUI.formatMoney(context, diff)}')
        : (isArabic
        ? 'مخزونك أرخص بـ ${OnDemandUI.formatMoney(context, diff)}'
        : 'Your stock is cheaper by ${OnDemandUI.formatMoney(context, diff)}'))
        : (isArabic
        ? 'نفس الموديل متكرر بين المخزون والتوريد'
        : 'Duplicate model across Stock & On-Demand');

    final bool bothVisible = stockIsActive && !onDemandIsFrozen;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bothVisible
            ? const Color(0xFFFFF4E5)
            : const Color(0xFFF3F6FB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: bothVisible ? OnDemandUI.brandOrange : OnDemandUI.lightBorder,
          width: bothVisible ? 1.5 : 1.1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                bothVisible
                    ? Icons.warning_amber_rounded
                    : Icons.compare_arrows_rounded,
                size: 17,
                color: bothVisible
                    ? OnDemandUI.brandOrange
                    : OnDemandUI.brandNavy,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  bothVisible
                      ? (isArabic
                      ? 'تقاطع ظاهر للعميل مرتين! • $comparisonLine'
                      : 'Visible twice to customers! • $comparisonLine')
                      : (isArabic
                      ? 'تقاطع مخزون × توريد • $comparisonLine'
                      : 'Stock × On-Demand • $comparisonLine'),
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: OnDemandUI.brandNavy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isArabic
                ? 'المخزون: كمية ${context.fmtNum(stockQty)} • تكلفة ${OnDemandUI.formatMoney(context, stockCost)} • بيع ${OnDemandUI.formatMoney(context, stockSellPrice)}\nالتوريد ($supplierName): جملة ${OnDemandUI.formatMoney(context, supplierWholesale)} • بيع ${OnDemandUI.formatMoney(context, onDemandSellPrice)}'
                : 'Stock: qty $stockQty • cost ${stockCost.toStringAsFixed(0)} • sell ${stockSellPrice.toStringAsFixed(0)}\nOn-Demand ($supplierName): cost ${supplierWholesale.toStringAsFixed(0)} • sell ${onDemandSellPrice.toStringAsFixed(0)}',
            style: const TextStyle(
              fontFamily: OnDemandUI.fontFamily,
              fontSize: 10.8,
              color: Colors.black87,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 32,
                  child: ElevatedButton(
                    onPressed: () => applyOverlapDecision(
                      context: context,
                      stockDocId: stockDocId,
                      onDemandDocId: onDemandDocId,
                      preferStock: true,
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: stockIsActive && onDemandIsFrozen
                          ? Colors.green.shade700
                          : OnDemandUI.brandNavy,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        isArabic
                            ? 'عرض المخزون وإخفاء التوريد'
                            : 'Show Stock Only',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          fontSize: 10.8,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SizedBox(
                  height: 32,
                  child: OutlinedButton(
                    onPressed: () => applyOverlapDecision(
                      context: context,
                      stockDocId: stockDocId,
                      onDemandDocId: onDemandDocId,
                      preferStock: false,
                    ),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: !stockIsActive && !onDemandIsFrozen
                          ? OnDemandUI.brandOrange.withValues(alpha: 0.16)
                          : Colors.white,
                      foregroundColor: OnDemandUI.brandNavy,
                      side: const BorderSide(
                        color: OnDemandUI.brandOrange,
                        width: 1.2,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        isArabic
                            ? 'عرض التوريد وتجميد المخزون'
                            : 'Show On-Demand Only',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          fontSize: 10.8,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// بوابة فحص ما قبل النشر (منع البيع بالخسارة + تنبيه النواقص — القرار دائماً للأدمن)
  static Future<bool> confirmPublishWithGuards({
    required BuildContext context,
    required OnDemandConfigModel config,
    required String productName,
    required double sellingPrice,
    required double baseCost,
    required bool hasImages,
    required bool hasDescription,
    double extraFee = 0.0,
  }) async {
    final isArabic = context.isArabicRead;
    final List<String> warnings = [];
    bool isCriticalLoss = false;

    if (sellingPrice <= 0) {
      isCriticalLoss = true;
      warnings.add(
        isArabic
            ? '• سعر البيع يساوي 0 ج.م — لا يمكن عرض المنتج مجاناً.'
            : '• Selling price is 0 EGP.',
      );
    } else if (baseCost > 0) {
      final trueNet = config.calculateTrueNetProfit(
        sellingPrice: sellingPrice,
        baseCost: baseCost,
        extraFee: extraFee,
      );
      if (config.enforcePrePublishLossGuard && trueNet <= 0) {
        isCriticalLoss = true;
        warnings.add(
          isArabic
              ? '• تحذير خسارة فعلية: صافي الربح بعد التغليف والعمولات = ${OnDemandUI.formatMoney(context, trueNet)}!'
              : '• Loss warning: True net profit after hidden costs = ${OnDemandUI.formatMoney(context, trueNet)}!',
        );
      } else if (trueNet < config.minNetProfitEgp) {
        warnings.add(
          isArabic
              ? '• صافي الربح الحقيقي (${OnDemandUI.formatMoney(context, trueNet)}) أقل من الحد الأدنى المحدد (${OnDemandUI.formatMoney(context, config.minNetProfitEgp)}).'
              : '• True net profit is below your configured floor.',
        );
      }
    } else {
      warnings.add(
        isArabic
            ? '• تكلفة الشراء المسجّلة = 0 ج.م (سيؤثر على دقة تقارير الأرباح).'
            : '• Recorded unit cost is 0 EGP (will skew profit reports).',
      );
    }

    if (!hasImages) {
      warnings.add(
        isArabic
            ? '• المنتج بدون صور — يُفضّل جلب صورة من جوجل قبل عرضه للعملاء.'
            : '• Product has no images.',
      );
    }
    if (!hasDescription) {
      warnings.add(
        isArabic
            ? '• المنتج بدون وصف تسويقي.'
            : '• Product has no description.',
      );
    }

    if (warnings.isEmpty) return true;

    final confirmed = await OnDemandUI.showDarkModal<bool>(
      context: context,
      isLight: true,
      maxHeightFactor: 0.62,
      title: isCriticalLoss
          ? (isArabic ? 'تحذير حارس الربح قبل النشر' : 'Pre-Publish Loss Guard')
          : (isArabic ? 'مراجعة جاهزية المنتج قبل النشر' : 'Pre-Publish Check'),
      builder: (sheetCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              productName,
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: OnDemandUI.brandNavy,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (isCriticalLoss
                    ? OnDemandUI.dangerRed
                    : OnDemandUI.brandOrange)
                    .withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isCriticalLoss
                      ? OnDemandUI.dangerRed
                      : OnDemandUI.brandOrange,
                ),
              ),
              child: Text(
                warnings.join('\n'),
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: OnDemandUI.brandNavy,
                  height: 1.6,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(sheetCtx).pop(false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: OnDemandUI.brandNavy,
                      side: const BorderSide(color: OnDemandUI.lightBorder),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      isArabic ? 'تراجع للتعديل' : 'Go Back',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                if (sellingPrice > 0) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(sheetCtx).pop(true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isCriticalLoss
                            ? OnDemandUI.dangerRed
                            : OnDemandUI.brandOrange,
                        foregroundColor:
                        isCriticalLoss ? Colors.white : OnDemandUI.brandNavy,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          isCriticalLoss
                              ? (isArabic
                              ? 'تأكيد النشر (تصفية/عرض)'
                              : 'Publish as Clearance')
                              : (isArabic ? 'نشر على أي حال' : 'Publish Anyway'),
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        );
      },
    );

    return confirmed == true;
  }

  /// نافذة فحص أسعار السوق والمنافسين (تعمل للمخزون والتوريد مع خيار اعتماد السعر المقترح)
  static Future<double?> showMarketPriceCheckModal({
    required BuildContext context,
    required OnDemandConfigModel config,
    required String productName,
    required double currentSellingPrice,
    required double baseCost,
    String brand = '',
    String modelNumber = '',
    double extraFee = 0.0,
  }) async {
    final isArabic = context.isArabicRead;
    final online = await OnDemandUI.hasInternetConnection();
    if (!online) {
      if (context.mounted) await OnDemandUI.showOfflineDialog(context);
      return null;
    }
    if (!context.mounted) return null;

    final customPriceCtrl = TextEditingController(
      text: currentSellingPrice > 0
          ? currentSellingPrice.toStringAsFixed(0)
          : '',
    );
    bool isLoading = true;
    bool started = false;
    String? errorMessage;
    List<JsonMap> competitors = [];
    double minMarket = 0;
    double avgMarket = 0;
    double maxMarket = 0;
    double suggestedPrice = 0;
    String summaryText = '';

    final chosenPrice = await OnDemandUI.showDarkModal<double>(
      context: context,
      isLight: true,
      maxHeightFactor: 0.86,
      title: isArabic
          ? 'فحص أسعار السوق والمنافسين 🔍'
          : 'Market Competitor Prices 🔍',
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> runMarketCheck() async {
              setModalState(() {
                isLoading = true;
                errorMessage = null;
              });
              try {
                final callable = FirebaseFunctions.instance.httpsCallable(
                  'checkOnDemandMarketPrices',
                  options: HttpsCallableOptions(
                    timeout: const Duration(seconds: 60),
                  ),
                );
                final resp = await callable.call({
                  'productName': productName,
                  'query': [productName, brand, modelNumber]
                      .where((s) => s.trim().isNotEmpty)
                      .join(' '),
                  'brand': brand,
                  'modelNumber': modelNumber,
                  'wholesalePrice': baseCost,
                  'currentSellingPrice': currentSellingPrice,
                });

                final data = resp.data is Map
                    ? Map<String, dynamic>.from(resp.data as Map)
                    : <String, dynamic>{};

                final rawList = data['competitors'] ??
                    data['results'] ??
                    data['offers'] ??
                    data['prices'] ??
                    const [];

                final List<JsonMap> parsed = [];
              if (rawList is List) {
              for (final item in rawList) {
              if (item is Map) {
              parsed.add(Map<String, dynamic>.from(item));
              }
              }
              }

              final pricesOnly = parsed
                  .map((m) => odParseDouble(m['price'] ?? m['amount']))
                  .where((p) => p > 0)
                  .toList()
              ..sort();

              double parsedMin = odParseDouble(data['minPrice']);
              double parsedMax = odParseDouble(data['maxPrice']);
              double parsedAvg = odParseDouble(data['avgPrice']);
              if (parsedMin <= 0 && pricesOnly.isNotEmpty) {
              parsedMin = pricesOnly.first;
              }
              if (parsedMax <= 0 && pricesOnly.isNotEmpty) {
              parsedMax = pricesOnly.last;
              }
              if (parsedAvg <= 0 && pricesOnly.isNotEmpty) {
              final total = pricesOnly.fold<double>(0.0, (acc, v) => acc + v);
              parsedAvg = odRoundMoney(total / pricesOnly.length);
              }

              double parsedSuggested =
              odParseDouble(data['suggestedSellingPrice'] ?? data['suggestedPrice']);
              if (parsedSuggested <= 0 && parsedMin > 0) {
              // اقتراح تنافسي أقل من أقل منافس بـ 10 ج طالما فوق التكلفة الحقيقية
              final candidate = (parsedMin - 10).clamp(baseCost + 25, parsedMin);
              parsedSuggested = ((candidate / 5).ceil() * 5).toDouble();
              }

              if (!ctx.mounted) return;
              setModalState(() {
              competitors = parsed;
              minMarket = parsedMin;
              avgMarket = parsedAvg;
              maxMarket = parsedMax;
              suggestedPrice = parsedSuggested;
              summaryText = (data['summary'] ??
              data['analysis'] ??
              data['recommendation'] ??
              '')
                  .toString()
                  .trim();
              if (parsedSuggested > 0) {
              customPriceCtrl.text = parsedSuggested.toStringAsFixed(0);
              }
              isLoading = false;
              });
              } catch (e) {
              if (!ctx.mounted) return;
              setModalState(() {
              isLoading = false;
              errorMessage = isArabic
              ? 'تعذر جلب أسعار السوق حالياً:\n$e'
                  : 'Failed to fetch market prices:\n$e';
              });
              }
            }

            if (!started) {
              started = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (ctx.mounted) runMarketCheck();
              });
            }

            final previewPrice = odParseDouble(customPriceCtrl.text);

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  productName,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: OnDemandUI.brandNavy,
                  ),
                ),
                const SizedBox(height: 8),
                if (isLoading)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 34),
                    child: Column(
                      children: [
                        const CircularProgressIndicator(
                          color: OnDemandUI.brandOrange,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          isArabic
                              ? 'جاري فحص أمازون ونون وجوميا والمتاجر المصرية...'
                              : 'Checking Amazon, Noon, Jumia & local stores...',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontSize: 12.5,
                            color: OnDemandUI.lightMutedText,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (errorMessage != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: OnDemandUI.dangerRed.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: OnDemandUI.dangerRed.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          errorMessage!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontSize: 12,
                            color: OnDemandUI.brandNavy,
                          ),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: runMarketCheck,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: Text(
                            isArabic ? 'إعادة المحاولة' : 'Retry',
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                    if (minMarket > 0 || avgMarket > 0 || maxMarket > 0)
                      Row(
                        children: [
                          Expanded(
                            child: _metricBox(
                              isArabic ? 'أقل سعر' : 'Min',
                              OnDemandUI.formatMoney(context, minMarket),
                              Colors.green.shade700,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _metricBox(
                              isArabic ? 'المتوسط' : 'Avg',
                              OnDemandUI.formatMoney(context, avgMarket),
                              OnDemandUI.brandNavy,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _metricBox(
                              isArabic ? 'أعلى سعر' : 'Max',
                              OnDemandUI.formatMoney(context, maxMarket),
                              Colors.orange.shade800,
                            ),
                          ),
                        ],
                      ),
                    if (summaryText.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: OnDemandUI.lightBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: OnDemandUI.lightBorder),
                        ),
                        child: Text(
                          summaryText,
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontSize: 12,
                            color: OnDemandUI.brandNavy,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                    if (competitors.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      ...competitors.take(6).map((c) {
                        final store = (c['store'] ??
                            c['source'] ??
                            c['marketplace'] ??
                            c['title'] ??
                            '')
                            .toString()
                            .trim();
                        final title = (c['title'] ?? '').toString().trim();
                        final price = odParseDouble(c['price'] ?? c['amount']);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: OnDemandUI.lightBorder),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      store.isNotEmpty ? store : title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: OnDemandUI.fontFamily,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: OnDemandUI.brandNavy,
                                      ),
                                    ),
                                    if (title.isNotEmpty && title != store)
                                      Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: OnDemandUI.fontFamily,
                                          fontSize: 10.5,
                                          color: OnDemandUI.lightMutedText,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                price > 0
                                    ? OnDemandUI.formatMoney(context, price)
                                    : '-',
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                  color: OnDemandUI.brandOrange,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ] else if (summaryText.isEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          isArabic
                              ? 'لم يتم العثور على أسعار متاجر مطابقة بدقة لهذا الموديل.'
                              : 'No exact competitor listings found for this model.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            fontSize: 12.5,
                            color: OnDemandUI.lightMutedText,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: customPriceCtrl,
                      keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'),
                        ),
                      ],
                      onChanged: (_) => setModalState(() {}),
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                        color: OnDemandUI.brandNavy,
                      ),
                      decoration: OnDemandUI.fieldDecoration(
                        suggestedPrice > 0
                            ? (isArabic
                            ? 'سعر البيع الجديد (المقترح: ${suggestedPrice.toStringAsFixed(0)} ج)'
                            : 'New Selling Price (Suggested: ${suggestedPrice.toStringAsFixed(0)})')
                            : (isArabic
                            ? 'تعديل سعر البيع (ج.م)'
                            : 'Update Selling Price (EGP)'),
                        prefixIcon: Icons.sell_rounded,
                        isLight: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    buildTrueNetProfitChip(
                      context: ctx,
                      config: config,
                      sellingPrice: previewPrice,
                      baseCost: baseCost,
                      extraFee: extraFee,
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(sheetCtx).pop(),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: OnDemandUI.brandNavy,
                              side:
                              const BorderSide(color: OnDemandUI.lightBorder),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              isArabic ? 'إغلاق' : 'Close',
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            onPressed: previewPrice > 0
                                ? () => Navigator.of(sheetCtx).pop(previewPrice)
                                : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: OnDemandUI.brandOrange,
                              foregroundColor: OnDemandUI.brandNavy,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(Icons.check_circle_rounded, size: 18),
                            label: Text(
                              isArabic ? 'اعتماد سعر البيع' : 'Apply New Price',
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
              ],
            );
          },
        );
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      customPriceCtrl.dispose();
    });
    return chosenPrice;
  }

  static Widget _metricBox(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: const TextStyle(
              fontFamily: OnDemandUI.fontFamily,
              fontSize: 10.5,
              color: OnDemandUI.lightMutedText,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}