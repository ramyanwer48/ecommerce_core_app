import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';

typedef _ResetJsonMap = Map<String, dynamic>;
typedef _ResetBatchList = List<_ResetJsonMap>;

class SelectiveFirebaseResetSheet extends StatefulWidget {
  const SelectiveFirebaseResetSheet({super.key});

  @override
  State<SelectiveFirebaseResetSheet> createState() =>
      _SelectiveFirebaseResetSheetState();
}

class _SelectiveFirebaseResetSheetState
    extends State<SelectiveFirebaseResetSheet> {
  static const Color _navy = Color(0xFF0D1B2A);
  static const Color _orange = Color(0xFFFF8C24);

  // --- 1. قسم المخزون والعمليات التقليدية ---
  bool _clearLegacyOrders = true;
  bool _clearLegacyReturns = true;
  bool _clearLegacyLedger = true;
  bool _restoreStockFromPurchases = false;
  bool _clearLegacyPurchases = false;
  bool _clearLegacyProducts = false;
  bool _resetLegacyPartyBalances = false;

  // --- 2. قسم التوريد عند الطلب والأمانة (On-Demand) ---
  bool _clearOdStaging = true;
  bool _clearOdOrders = true;
  bool _clearOdLedger = true;
  bool _clearOdProducts = false;
  bool _resetOdSuppliersRunnersBalancesOnly = true;
  bool _deleteOdSuppliersAndRunnersAll = false;
  bool _resetTelegramSession = true;

  bool _isRunning = false;
  String _progressText = '';

  bool get _hasAnySelection =>
      _clearLegacyOrders ||
          _clearLegacyReturns ||
          _clearLegacyLedger ||
          _restoreStockFromPurchases ||
          _clearLegacyPurchases ||
          _clearLegacyProducts ||
          _resetLegacyPartyBalances ||
          _clearOdStaging ||
          _clearOdOrders ||
          _clearOdLedger ||
          _clearOdProducts ||
          _resetOdSuppliersRunnersBalancesOnly ||
          _deleteOdSuppliersAndRunnersAll ||
          _resetTelegramSession;

  Future<int> _deleteDocsInChunks(
      FirebaseFirestore db,
      List<DocumentReference> refs,
      ) async {
    if (refs.isEmpty) return 0;
    int deleted = 0;
    for (int i = 0; i < refs.length; i += 400) {
      final chunk = refs.sublist(i, (i + 400).clamp(0, refs.length));
      final batch = db.batch();
      for (final ref in chunk) {
        batch.delete(ref);
      }
      await batch.commit();
      deleted += chunk.length;
    }
    return deleted;
  }

  Future<int> _deleteCollectionInChunks(
      FirebaseFirestore db,
      String collectionName,
      ) async {
    final snap = await db.collection(collectionName).get();
    if (snap.docs.isEmpty) return 0;
    final refs = snap.docs.map((d) => d.reference).toList();
    return _deleteDocsInChunks(db, refs);
  }

  /// مسح منتجات المخزون مع مسح تقييماتها (reviews) بما فيها المنتجات الفارغة سابقاً
  Future<List<int>> _deleteLegacyProductsAndReviews(
      FirebaseFirestore db,
      ) async {
    final productsSnap = await db.collection('products').get();
    int deletedReviews = 0;

    for (final prodDoc in productsSnap.docs) {
      final revSnap = await prodDoc.reference.collection('reviews').get();
      if (revSnap.docs.isNotEmpty) {
        deletedReviews += await _deleteDocsInChunks(
          db,
          revSnap.docs.map((d) => d.reference).toList(),
        );
      }
    }

    // مسح أي تقييمات يتيمة متبقية من منتجات محذوفة سابقاً (تزيل المستندات المائلة)
    try {
      final orphanReviews = await db.collectionGroup('reviews').get();
      if (orphanReviews.docs.isNotEmpty) {
        deletedReviews += await _deleteDocsInChunks(
          db,
          orphanReviews.docs.map((d) => d.reference).toList(),
        );
      }
    } catch (_) {}

    final deletedProducts = await _deleteDocsInChunks(
      db,
      productsSnap.docs.map((d) => d.reference).toList(),
    );

    return [deletedProducts, deletedReviews];
  }

  Future<void> _deleteStorageUrlSafely(String rawUrl) async {
    final url = rawUrl.trim();
    if (url.isEmpty || !url.contains('on_demand_staging')) return;
    try {
      await FirebaseStorage.instance.refFromURL(url).delete();
    } catch (_) {}
  }

  Future<bool> _showBrandConfirmDialog(bool isArabic) async {
    final res = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          backgroundColor: _navy,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: _orange, width: 1.6),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _orange.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                    border: Border.all(color: _orange, width: 1.2),
                  ),
                  child: const Icon(
                    Icons.cleaning_services_rounded,
                    color: _orange,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isArabic ? 'تأكيد التنظيف الانتقائي' : 'Confirm Reset',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  isArabic
                      ? 'سيتم تنظيف البنود المحددة فقط.\nالثوابت والإعدادات محمية ولن تُمس.'
                      : 'Only selected items will be cleared.\nSettings & constants are protected.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12.5,
                    color: Colors.white70,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white70,
                          side: const BorderSide(color: Colors.white24),
                          padding: const EdgeInsets.symmetric(vertical: 11),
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
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _orange,
                          foregroundColor: _navy,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          isArabic ? 'تنفيذ الآن' : 'Execute',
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
      ),
    );
    return res == true;
  }

  Future<void> _showBrandResultDialog({
    required String title,
    required List<String> items,
    bool isError = false,
  }) async {
    if (!mounted) return;
    final bool isArabic = context.isArabicRead;
    final Color accent = isError ? Colors.redAccent : _orange;

    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          backgroundColor: _navy,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: accent, width: 1.6),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(color: accent, width: 1.2),
                    ),
                    child: Icon(
                      isError
                          ? Icons.error_outline_rounded
                          : Icons.check_circle_rounded,
                      color: accent,
                      size: 30,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                if (items.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 220),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.35),
                      ),
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: items
                            .map(
                              (line) => Padding(
                            padding: const EdgeInsets.only(bottom: 5),
                            child: Text(
                              line,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12.5,
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                              ),
                            ),
                          ),
                        )
                            .toList(),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: isError ? Colors.white : _navy,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      isArabic ? 'حسناً' : 'Done',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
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

  Future<void> _executeSelectiveReset() async {
    final bool isArabic = context.isArabicRead;
    if (!_hasAnySelection) {
      await _showBrandResultDialog(
        title: isArabic ? 'تنبيه' : 'Notice',
        items: [
          isArabic
              ? 'اختر بنداً واحداً على الأقل.'
              : 'Select at least one option.',
        ],
        isError: true,
      );
      return;
    }

    HapticFeedback.heavyImpact();
    final confirmed = await _showBrandConfirmDialog(isArabic);
    if (!confirmed || !mounted) return;

    setState(() {
      _isRunning = true;
      _progressText = isArabic ? 'جاري التنظيف...' : 'Cleaning...';
    });

    final db = FirebaseFirestore.instance;
    final List<String> reportLines = [];

    try {
      // 1. المخزون والعمليات التقليدية
      if (_clearLegacyOrders) {
        setState(() => _progressText = 'مسح الطلبات...');
        final c = await _deleteCollectionInChunks(db, 'orders');
        reportLines.add('• طلبات المخزون: $c');
      }

      if (_clearLegacyReturns) {
        setState(() => _progressText = 'مسح المرتجعات...');
        final c = await _deleteCollectionInChunks(db, 'return_requests');
        reportLines.add('• المرتجعات: $c');
      }

      if (_clearLegacyLedger) {
        setState(() => _progressText = 'مسح قيود الخزينة...');
        final c = await _deleteCollectionInChunks(db, 'ledger_entries');
        reportLines.add('• قيود الخزينة: $c');
      }

      if (_clearLegacyProducts) {
        setState(() => _progressText = 'مسح المنتجات والتقييمات...');
        final counts = await _deleteLegacyProductsAndReviews(db);
        reportLines.add('• المنتجات: ${counts[0]} (التقييمات: ${counts[1]})');
      } else if (_restoreStockFromPurchases && !_clearLegacyPurchases) {
        setState(() => _progressText = 'استعادة أرصدة المخزون...');
        final productsSnap = await db.collection('products').get();
        final purchasesSnap = await db.collection('purchases').get();

        final Map<String, int> productTotalQty = {};
        final Map<String, _ResetBatchList> productBatches = {};

        for (final invoice in purchasesSnap.docs) {
          final data = invoice.data();
          final List items = (data['items'] ?? []) as List;
          final String supplierName =
          (data['supplierName'] ?? 'مورد غير محدد').toString();
          final dynamic invoiceDate =
              data['date'] ?? data['invoiceDate'] ?? Timestamp.now();

          for (final item in items) {
            if (item is! Map) continue;
            final String productName =
            (item['productName'] ?? '').toString().trim();
            final int qty = (item['quantity'] ?? 0).toInt();
            final double costPrice = (item['costPerPiece'] ??
                item['unitPrice'] ??
                item['costPrice'] ??
                0.0)
                .toDouble();
            if (productName.isEmpty || qty <= 0) continue;

            final String lowerName = productName.toLowerCase();
            productTotalQty[lowerName] =
                (productTotalQty[lowerName] ?? 0) + qty;
            productBatches.putIfAbsent(lowerName, () => []).add({
              'batchId':
              'reset_inv_${invoice.id}_${DateTime.now().millisecondsSinceEpoch}',
              'quantity': qty,
              'costPrice': costPrice,
              'supplierName': supplierName,
              'dateAdded': invoiceDate,
            });
          }
        }

        for (int i = 0; i < productsSnap.docs.length; i += 400) {
          final chunk = productsSnap.docs.sublist(
            i,
            (i + 400).clamp(0, productsSnap.docs.length),
          );
          final batch = db.batch();
          for (final prodDoc in chunk) {
            final String prodName =
            (prodDoc.data()['name'] ?? '').toString().trim().toLowerCase();
            if (productTotalQty.containsKey(prodName)) {
              final int exactQty = productTotalQty[prodName] ?? 0;
              batch.update(prodDoc.reference, {
                'stockQuantity': exactQty,
                'batches': productBatches[prodName] ?? [],
                'inStock': exactQty > 0,
              });
            } else {
              batch.update(prodDoc.reference, {
                'stockQuantity': 0,
                'batches': [],
                'inStock': false,
              });
            }
          }
          await batch.commit();
        }
        reportLines.add('• استعادة المخزون: ${productsSnap.docs.length} منتج');
      }

      if (_clearLegacyPurchases) {
        setState(() => _progressText = 'مسح فواتير المشتريات...');
        final c = await _deleteCollectionInChunks(db, 'purchases');
        reportLines.add('• فواتير المشتريات: $c');
      }

      if (_resetLegacyPartyBalances) {
        setState(() => _progressText = 'تصفير أرصدة الأطراف...');
        int updatedParties = 0;
        for (final col in ['customers', 'suppliers']) {
          final snap = await db.collection(col).get();
          for (int i = 0; i < snap.docs.length; i += 400) {
            final chunk = snap.docs.sublist(
              i,
              (i + 400).clamp(0, snap.docs.length),
            );
            final batch = db.batch();
            for (final doc in chunk) {
              batch.update(doc.reference, {'balance': 0.0});
            }
            await batch.commit();
            updatedParties += chunk.length;
          }
        }
        reportLines.add('• أرصدة العملاء/الموردين: $updatedParties');
      }

      // 2. منظومة التوريد والأمانة (On-Demand)
      if (_clearOdStaging) {
        setState(() => _progressText = 'تنظيف صندوق AI...');
        final stgSnap = await db.collection('on_demand_staging').get();
        for (final doc in stgSnap.docs) {
          final data = doc.data();
          await _deleteStorageUrlSafely(
            (data['sourceImageUrl'] ?? '').toString(),
          );
          if (data['extraSourceImages'] is List) {
            for (final u in (data['extraSourceImages'] as List)) {
              await _deleteStorageUrlSafely(u.toString());
            }
          }
        }
        final c = await _deleteCollectionInChunks(db, 'on_demand_staging');
        reportLines.add('• صندوق الاستيراد AI: $c');
      }

      if (_clearOdOrders) {
        setState(() => _progressText = 'مسح أوردرات التوريد...');
        final c = await _deleteCollectionInChunks(db, 'on_demand_orders');
        await db
            .collection('system')
            .doc('on_demand_orders_counter')
            .delete()
            .catchError((_) {});
        reportLines.add('• أوردرات التوريد: $c');
      }

      if (_clearOdLedger) {
        setState(() => _progressText = 'مسح دفتر التوريد...');
        final c = await _deleteCollectionInChunks(db, 'on_demand_ledger');
        reportLines.add('• دفتر قيود التوريد: $c');
      }

      if (_clearOdProducts) {
        setState(() => _progressText = 'مسح كتالوج التوريد...');
        final c = await _deleteCollectionInChunks(db, 'on_demand_products');
        reportLines.add('• كتالوج التوريد والأمانة: $c');
      }

      if (_deleteOdSuppliersAndRunnersAll) {
        setState(() => _progressText = 'حذف الموردين والمناديب...');
        final s = await _deleteCollectionInChunks(db, 'on_demand_suppliers');
        final r = await _deleteCollectionInChunks(db, 'on_demand_runners');
        reportLines.add('• حذف: $s مورد • $r مندوب');
      } else if (_resetOdSuppliersRunnersBalancesOnly) {
        setState(() => _progressText = 'تصفير أرصدة التوريد...');
        final nowTs = Timestamp.now();
        final supSnap = await db.collection('on_demand_suppliers').get();
        if (supSnap.docs.isNotEmpty) {
          final batch = db.batch();
          for (final doc in supSnap.docs) {
            batch.update(doc.reference, {
              'pendingBalance': 0.0,
              'payableBalance': 0.0,
              'totalPaidHistorically': 0.0,
              'totalOrdersAssigned': 0,
              'totalOrdersConfirmed': 0,
              'totalOrdersRejected': 0,
              'totalOrdersTimedOut': 0,
              'updatedAt': nowTs,
            });
          }
          await batch.commit();
        }
        final runSnap = await db.collection('on_demand_runners').get();
        if (runSnap.docs.isNotEmpty) {
          final batch = db.batch();
          for (final doc in runSnap.docs) {
            batch.update(doc.reference, {
              'custodyBalance': 0.0,
              'totalFeesEarned': 0.0,
              'totalFeesPaid': 0.0,
              'completedTasksCount': 0,
              'updatedAt': nowTs,
            });
          }
          await batch.commit();
        }
        reportLines.add(
          '• تصفير أرصدة: ${supSnap.docs.length} مورد • ${runSnap.docs.length} مندوب',
        );
      }

      if (_resetTelegramSession) {
        setState(() => _progressText = 'تصفير جلسة البوت...');
        await db
            .collection('on_demand_settings')
            .doc('telegram_admin_session')
            .delete()
            .catchError((_) {});
        reportLines.add('• جلسة بوت التليجرام: تم التصفير');
      }

      if (!mounted) return;
      setState(() => _isRunning = false);

      await _showBrandResultDialog(
        title: isArabic ? 'تم التنظيف بنجاح' : 'Reset Completed',
        items: reportLines,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isRunning = false);
      await _showBrandResultDialog(
        title: isArabic ? 'تعذر إتمام التنظيف' : 'Reset Failed',
        items: [e.toString()],
        isError: true,
      );
    }
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: _navy,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: _orange, size: 17),
          ),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
              color: _navy,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCheckTile({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool danger = false,
  }) {
    final Color activeBorder = danger ? Colors.red.shade400 : _orange;
    final Color activeBg = danger
        ? Colors.red.withValues(alpha: 0.06)
        : _orange.withValues(alpha: 0.09);

    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      decoration: BoxDecoration(
        color: value ? activeBg : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: value ? activeBorder : Colors.grey.shade300,
          width: value ? 1.4 : 1,
        ),
      ),
      child: CheckboxListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        value: value,
        activeColor: danger ? Colors.red.shade700 : _navy,
        checkColor: danger ? Colors.white : _orange,
        onChanged: _isRunning ? null : (v) => onChanged(v == true),
        title: Text(
          title,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 12.5,
            fontWeight: FontWeight.bold,
            color: danger && value ? Colors.red.shade800 : _navy,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            color: Colors.grey.shade700,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.90,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4.5,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _navy,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _orange, width: 1.2),
                  ),
                  child: const Icon(
                    Icons.cleaning_services_rounded,
                    color: _orange,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isArabic
                        ? 'التنظيف الانتقائي لقاعدة البيانات'
                        : 'Selective Firebase Reset',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 15.5,
                      fontWeight: FontWeight.bold,
                      color: _navy,
                    ),
                  ),
                ),
                InkWell(
                  onTap: _isRunning ? null : () => Navigator.pop(context),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: _navy,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: _orange, width: 1.3),
                    ),
                    child: const Icon(Icons.close, color: _orange, size: 19),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _navy,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: _orange.withValues(alpha: 0.7)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.shield_rounded, color: _orange, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'محمي دائماً: الإعدادات، التسعير، الأقسام، الصلاحيات، والمستخدمون.'
                          : 'Always protected: Settings, pricing, roles & users.',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildSectionHeader(
                      '1. المخزون والعمليات التقليدية',
                      Icons.inventory_2_rounded,
                    ),
                    _buildCheckTile(
                      title: 'طلبات العملاء (orders)',
                      subtitle: 'مسح أوردرات المخزون والأونلاين',
                      value: _clearLegacyOrders,
                      onChanged: (v) => setState(() => _clearLegacyOrders = v),
                    ),
                    _buildCheckTile(
                      title: 'المرتجعات (return_requests)',
                      subtitle: 'مسح طلبات الاسترجاع والاستبدال',
                      value: _clearLegacyReturns,
                      onChanged: (v) => setState(() => _clearLegacyReturns = v),
                    ),
                    _buildCheckTile(
                      title: 'قيود الخزينة (ledger_entries)',
                      subtitle: 'تصفير حركات النقدية والمصروفات',
                      value: _clearLegacyLedger,
                      onChanged: (v) => setState(() => _clearLegacyLedger = v),
                    ),
                    _buildCheckTile(
                      title: 'استعادة المخزون من فواتير المشتريات',
                      subtitle: 'إرجاع كميات المنتجات لكمية فواتير الشراء',
                      value: _restoreStockFromPurchases,
                      onChanged: (v) => setState(() {
                        _restoreStockFromPurchases = v;
                        if (v) {
                          _clearLegacyProducts = false;
                          _clearLegacyPurchases = false;
                        }
                      }),
                    ),
                    _buildCheckTile(
                      title: 'تصفير أرصدة العملاء والموردين فقط',
                      subtitle: 'تصفير الرصيد مع الإبقاء على الأسماء',
                      value: _resetLegacyPartyBalances,
                      onChanged: (v) =>
                          setState(() => _resetLegacyPartyBalances = v),
                    ),
                    _buildCheckTile(
                      title: 'مسح فواتير المشتريات (purchases)',
                      subtitle: 'حذف جميع فواتير شراء المخزون نهائياً',
                      value: _clearLegacyPurchases,
                      danger: true,
                      onChanged: (v) => setState(() {
                        _clearLegacyPurchases = v;
                        if (v) _restoreStockFromPurchases = false;
                      }),
                    ),
                    _buildCheckTile(
                      title: 'مسح منتجات المخزون وتقييماتها (products + reviews)',
                      subtitle: 'حذف كتالوج المخزون بالكامل مع تقييماته',
                      value: _clearLegacyProducts,
                      danger: true,
                      onChanged: (v) => setState(() {
                        _clearLegacyProducts = v;
                        if (v) _restoreStockFromPurchases = false;
                      }),
                    ),
                    _buildSectionHeader(
                      '2. التوريد عند الطلب والأمانة (On-Demand)',
                      Icons.hub_rounded,
                    ),
                    _buildCheckTile(
                      title: 'صندوق استيراد الـ AI وصوره المؤقتة',
                      subtitle: 'تفريغ on_demand_staging وحذف صوره',
                      value: _clearOdStaging,
                      onChanged: (v) => setState(() => _clearOdStaging = v),
                    ),
                    _buildCheckTile(
                      title: 'أوردرات التوريد + تصفير العداد',
                      subtitle: 'تفريغ on_demand_orders وإعادة الترقيم',
                      value: _clearOdOrders,
                      onChanged: (v) => setState(() => _clearOdOrders = v),
                    ),
                    _buildCheckTile(
                      title: 'دفتر قيود التوريد (on_demand_ledger)',
                      subtitle: 'تصفير قيود وحسابات التوريد',
                      value: _clearOdLedger,
                      onChanged: (v) => setState(() => _clearOdLedger = v),
                    ),
                    _buildCheckTile(
                      title: 'تصفير أرصدة الموردين والمناديب فقط',
                      subtitle: 'يحتفظ بالبيانات وربط التليجرام ويصفّر الأرصدة',
                      value: _resetOdSuppliersRunnersBalancesOnly,
                      onChanged: (v) => setState(() {
                        _resetOdSuppliersRunnersBalancesOnly = v;
                        if (v) _deleteOdSuppliersAndRunnersAll = false;
                      }),
                    ),
                    _buildCheckTile(
                      title: 'تصفير جلسة بوت التليجرام',
                      subtitle: 'مسح المورد النشط والعداد المؤقت للبوت',
                      value: _resetTelegramSession,
                      onChanged: (v) =>
                          setState(() => _resetTelegramSession = v),
                    ),
                    _buildCheckTile(
                      title: 'مسح كتالوج التوريد والأمانة',
                      subtitle: 'حذف جميع منتجات on_demand_products نهائياً',
                      value: _clearOdProducts,
                      danger: true,
                      onChanged: (v) => setState(() => _clearOdProducts = v),
                    ),
                    _buildCheckTile(
                      title: 'حذف موردي ومناديب التوريد بالكامل',
                      subtitle: 'حذف السجلات وربط التليجرام نهائياً',
                      value: _deleteOdSuppliersAndRunnersAll,
                      danger: true,
                      onChanged: (v) => setState(() {
                        _deleteOdSuppliersAndRunnersAll = v;
                        if (v) _resetOdSuppliersRunnersBalancesOnly = false;
                      }),
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
            ),
            const Divider(height: 14),
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _isRunning ? null : _executeSelectiveReset,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: _orange,
                  elevation: 0,
                  side: const BorderSide(color: _orange, width: 1.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: _isRunning
                    ? const SizedBox(
                  width: 19,
                  height: 19,
                  child: CircularProgressIndicator(
                    color: _orange,
                    strokeWidth: 2.2,
                  ),
                )
                    : const Icon(Icons.cleaning_services_rounded, size: 20),
                label: Text(
                  _isRunning
                      ? _progressText
                      : (isArabic
                      ? 'تنفيذ التنظيف للمحدد فقط'
                      : 'Run Selective Reset'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}