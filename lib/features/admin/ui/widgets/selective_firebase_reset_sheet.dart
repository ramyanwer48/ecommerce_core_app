import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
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
  static const Color _safeGreen = Color(0xFF10B981);
  static const String _superAdminEmail = 'ramyanwer48@gmail.com';

  // --- 1. التنظيف الدوري الآمن (أثناء التشغيل الحقيقي — صفر تأثير على الجرد والمحاسبة) ---
  bool _cleanOrphanProductImages = true;
  bool _cleanUnusedQrImages = false;
  bool _clearOdStaging = true;
  bool _cleanOldAuditImages = false;

  // --- 2. تصفير بيئة الاختبار (قبل الإطلاق فقط — يتطلب كتابة كلمة "تأكيد") ---
  bool _clearLegacyOrders = false;
  bool _clearLegacyReturns = false;
  bool _clearLegacyLedgerAndFinance = false;
  bool _resetCouriersCustodyOnly = false;
  bool _restoreStockFromPurchases = false;
  bool _clearLegacyPurchases = false;
  bool _clearLegacyProducts = false;
  bool _clearLegacyCoupons = false;
  bool _resetLegacyPartyBalances = false;

  // --- 3. تصفير بيانات التوريد عند الطلب (On-Demand) ---
  bool _clearOdOrders = false;
  bool _clearOdLedger = false;
  bool _clearOdProducts = false;
  bool _resetOdSuppliersRunnersBalancesOnly = false;
  bool _deleteOdSuppliersAndRunnersAll = false;
  bool _resetTelegramSession = false;

  bool _isRunning = false;
  String _progressText = '';

  bool get _isSuperAdmin =>
      (FirebaseAuth.instance.currentUser?.email ?? '').trim().toLowerCase() ==
          _superAdminEmail;

  bool get _hasDestructiveSelection =>
      _clearLegacyOrders ||
          _clearLegacyReturns ||
          _clearLegacyLedgerAndFinance ||
          _resetCouriersCustodyOnly ||
          _restoreStockFromPurchases ||
          _clearLegacyPurchases ||
          _clearLegacyProducts ||
          _clearLegacyCoupons ||
          _resetLegacyPartyBalances ||
          _clearOdOrders ||
          _clearOdLedger ||
          _clearOdProducts ||
          _resetOdSuppliersRunnersBalancesOnly ||
          _deleteOdSuppliersAndRunnersAll ||
          _resetTelegramSession;

  bool get _hasAnySelection =>
      _cleanOrphanProductImages ||
          _cleanUnusedQrImages ||
          _clearOdStaging ||
          _cleanOldAuditImages ||
          _hasDestructiveSelection;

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

  Future<List<Reference>> _listAllStorageItems(Reference dirRef) async {
    final items = <Reference>[];
    try {
      final ListResult result = await dirRef.listAll();
      items.addAll(result.items);
      for (final Reference prefix in result.prefixes) {
        items.addAll(await _listAllStorageItems(prefix));
      }
    } catch (_) {}
    return items;
  }

  /// تنظيف الصور اليتيمة في products_images/ (لا يمس أي صورة مربوطة بمنتج حي)
  Future<int> _cleanOrphanProductImagesInStorage(FirebaseFirestore db) async {
    final activeDecodedUrls = <String>{};

    void collectUrl(dynamic raw) {
      if (raw is String && raw.trim().isNotEmpty) {
        activeDecodedUrls.add(Uri.decodeFull(raw.trim()));
      } else if (raw is List) {
        for (final item in raw) {
          if (item is String && item.trim().isNotEmpty) {
            activeDecodedUrls.add(Uri.decodeFull(item.trim()));
          }
        }
      }
    }

    final productsSnap = await db.collection('products').get();
    for (final doc in productsSnap.docs) {
      final data = doc.data();
      collectUrl(data['imageUrl']);
      collectUrl(data['images']);
      collectUrl(data['imageUrls']);
    }

    final odProductsSnap = await db.collection('on_demand_products').get();
    for (final doc in odProductsSnap.docs) {
      final data = doc.data();
      collectUrl(data['imageUrl']);
      collectUrl(data['images']);
      collectUrl(data['imageUrls']);
    }

    final storageItems = await _listAllStorageItems(
      FirebaseStorage.instance.ref('products_images'),
    );

    int deleted = 0;
    for (final item in storageItems) {
      final bool isReferenced = activeDecodedUrls.any(
            (u) => u.contains(item.fullPath) || u.contains(item.name),
      );
      if (!isReferenced) {
        try {
          await item.delete();
          deleted++;
        } catch (_) {}
      }
    }
    return deleted;
  }

  /// تنظيف صور QR غير المربوطة حالياً بـ settings/payment_methods
  Future<int> _cleanUnusedQrsInStorage(FirebaseFirestore db) async {
    final activeDecodedUrls = <String>{};
    final doc = await db.collection('settings').doc('payment_methods').get();
    if (doc.exists && doc.data() != null) {
      for (final value in doc.data()!.values) {
        if (value is String && value.trim().isNotEmpty) {
          activeDecodedUrls.add(Uri.decodeFull(value.trim()));
        }
      }
    }

    final storageItems = await _listAllStorageItems(
      FirebaseStorage.instance.ref('qrs'),
    );

    int deleted = 0;
    for (final item in storageItems) {
      final bool isReferenced = activeDecodedUrls.any(
            (u) => u.contains(item.fullPath) || u.contains(item.name),
      );
      if (!isReferenced) {
        try {
          await item.delete();
          deleted++;
        } catch (_) {}
      }
    }
    return deleted;
  }

  Future<int> _clearStorageFolderCompletely(String folderPath) async {
    final storageItems = await _listAllStorageItems(
      FirebaseStorage.instance.ref(folderPath),
    );
    int deleted = 0;
    for (final item in storageItems) {
      try {
        await item.delete();
        deleted++;
      } catch (_) {}
    }
    return deleted;
  }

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

  Future<bool> _showBrandConfirmDialog({
    required bool isArabic,
    required bool requireTypedConfirmation,
  }) async {
    final TextEditingController confirmCtrl = TextEditingController();
    final String expectedWord = isArabic ? 'تأكيد' : 'CONFIRM';

    final res = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          final bool canSubmit = !requireTypedConfirmation ||
              confirmCtrl.text.trim().toUpperCase() ==
                  expectedWord.toUpperCase();

          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Dialog(
              backgroundColor: _navy,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 20,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: requireTypedConfirmation ? Colors.redAccent : _orange,
                  width: 1.6,
                ),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: (requireTypedConfirmation
                            ? Colors.redAccent
                            : _orange)
                            .withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: requireTypedConfirmation
                              ? Colors.redAccent
                              : _orange,
                          width: 1.2,
                        ),
                      ),
                      child: Icon(
                        requireTypedConfirmation
                            ? Icons.warning_amber_rounded
                            : Icons.cleaning_services_rounded,
                        color: requireTypedConfirmation
                            ? Colors.redAccent
                            : _orange,
                        size: 28,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      requireTypedConfirmation
                          ? (isArabic
                          ? 'تأكيد تصفير بيانات قاعدة البيانات'
                          : 'Confirm Database Reset')
                          : (isArabic
                          ? 'تأكيد التنظيف الدوري الآمن'
                          : 'Confirm Safe Cleanup'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      requireTypedConfirmation
                          ? (isArabic
                          ? 'أنت على وشك مسح/تصفير سجلات اختبارية.\nالإعدادات والصلاحيات والهوية محمية.\nاكتب كلمة «$expectedWord» للمتابعة:'
                          : 'You selected database reset items.\nSettings & roles remain protected.\nType "$expectedWord" to continue:')
                          : (isArabic
                          ? 'سيتم تنظيف الملفات والصور غير المستخدمة فقط دون أي تأثير على الجرد أو الحسابات.'
                          : 'Only orphaned/temporary files will be removed with zero impact on inventory or accounting.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        color: Colors.white70,
                        height: 1.5,
                      ),
                    ),
                    if (requireTypedConfirmation) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: confirmCtrl,
                        textAlign: TextAlign.center,
                        onChanged: (_) => setDialogState(() {}),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: InputDecoration(
                          hintText: expectedWord,
                          hintStyle: const TextStyle(
                            fontFamily: 'Cairo',
                            color: Colors.white38,
                          ),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.08),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: Colors.redAccent.withValues(alpha: 0.6),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: Colors.redAccent.withValues(alpha: 0.5),
                            ),
                          ),
                        ),
                      ),
                    ],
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
                            onPressed:
                            canSubmit ? () => Navigator.pop(ctx, true) : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: requireTypedConfirmation
                                  ? Colors.redAccent
                                  : _orange,
                              foregroundColor: requireTypedConfirmation
                                  ? Colors.white
                                  : _navy,
                              disabledBackgroundColor: Colors.white12,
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
          );
        },
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        confirmCtrl.dispose();
      } catch (_) {}
    });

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
                    constraints: const BoxConstraints(maxHeight: 230),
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
    if (!_isSuperAdmin) return;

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
    final confirmed = await _showBrandConfirmDialog(
      isArabic: isArabic,
      requireTypedConfirmation: _hasDestructiveSelection,
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _isRunning = true;
      _progressText = isArabic ? 'جاري التنفيذ...' : 'Running...';
    });

    final db = FirebaseFirestore.instance;
    final reportLines = <String>[];

    try {
      // ================================================================
      // القسم 2 و 3 أولاً لو فيه مسح منتجات عشان الصور اليتيمة تتحذف بعدها صح
      // ================================================================
      if (_clearLegacyOrders) {
        setState(() => _progressText = 'مسح الطلبات وتصفير العداد...');
        final c = await _deleteCollectionInChunks(db, 'orders');
        await db
            .collection('system')
            .doc('orders_counter')
            .delete()
            .catchError((_) {});
        reportLines.add('• طلبات المتجر: $c (وتم تصفير العداد)');
      }

      if (_clearLegacyReturns) {
        setState(() => _progressText = 'مسح المرتجعات...');
        final c = await _deleteCollectionInChunks(db, 'return_requests');
        reportLines.add('• المرتجعات: $c');
      }

      if (_clearLegacyLedgerAndFinance) {
        setState(() => _progressText = 'مسح القيود والفواتير والمصروفات...');
        final l = await _deleteCollectionInChunks(db, 'ledger_entries');
        final inv = await _deleteCollectionInChunks(db, 'invoices');
        final exp = await _deleteCollectionInChunks(db, 'expenses');
        reportLines.add('• قيود اليومية: $l • الفواتير: $inv • المصروفات: $exp');
      }

      if (_resetCouriersCustodyOnly) {
        setState(() => _progressText = 'تصفير عهد شركات الشحن...');
        final couriersSnap = await db.collection('couriers').get();
        if (couriersSnap.docs.isNotEmpty) {
          final batch = db.batch();
          final nowTs = Timestamp.now();
          for (final doc in couriersSnap.docs) {
            batch.update(doc.reference, {
              'custodyBalance': 0.0,
              'pendingSettlementOrders': 0,
              'totalDeliveredOrders': 0,
              'totalSettledAmount': 0.0,
              'totalNetTransferred': 0.0,
              'totalShippingPaid': 0.0,
              'totalCodCommissions': 0.0,
              'totalRtsLosses': 0.0,
              'updatedAt': nowTs,
            });
          }
          await batch.commit();
        }
        reportLines.add(
          '• تصفير عهد شركات الشحن: ${couriersSnap.docs.length} شركة (مع حفظ الأسعار والتقييمات)',
        );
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

      if (_clearLegacyCoupons) {
        setState(() => _progressText = 'مسح الكوبونات التجريبية...');
        final c = await _deleteCollectionInChunks(db, 'coupons');
        reportLines.add('• كوبونات الخصم: $c');
      }

      if (_resetLegacyPartyBalances) {
        setState(() => _progressText = 'تصفير أرصدة العملاء والموردين...');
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
        reportLines.add('• تصفير أرصدة العملاء/الموردين: $updatedParties');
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
        setState(() => _progressText = 'حذف موردي ومناديب التوريد...');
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
          '• تصفير أرصدة التوريد: ${supSnap.docs.length} مورد • ${runSnap.docs.length} مندوب',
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

      // ================================================================
      // القسم 1: التنظيف الدوري الآمن في Firebase Storage (صفر تأثير محاسبي)
      // ================================================================
      if (_clearOdStaging) {
        setState(() => _progressText = 'تنظيف مسودات AI وصورها...');
        final docsDel = await _deleteCollectionInChunks(db, 'on_demand_staging');
        final filesDel = await _clearStorageFolderCompletely('on_demand_staging');
        reportLines.add('• مسودات AI: $docsDel سجل • $filesDel صورة مؤقتة');
      }

      if (_cleanOrphanProductImages) {
        setState(() => _progressText = 'فحص وتنظيف صور المنتجات اليتيمة...');
        final deletedOrphans = await _cleanOrphanProductImagesInStorage(db);
        reportLines.add('• صور منتجات يتيمة محذوفة (Storage): $deletedOrphans');
      }

      if (_cleanUnusedQrImages) {
        setState(() => _progressText = 'تنظيف صور QR غير المستخدمة...');
        final deletedQrs = await _cleanUnusedQrsInStorage(db);
        reportLines.add('• صور QR غير مستخدمة محذوفة: $deletedQrs');
      }

      if (_cleanOldAuditImages) {
        setState(() => _progressText = 'تنظيف صور الجرد القديمة (Storage)...');
        final deletedAudits = await _clearStorageFolderCompletely('audits');
        reportLines.add('• صور الجرد المؤقتة (audits): $deletedAudits');
      }

      if (!mounted) return;
      setState(() => _isRunning = false);

      await _showBrandResultDialog(
        title: isArabic ? 'تمت الصيانة والتنظيف بنجاح' : 'Maintenance Completed',
        items: reportLines,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isRunning = false);
      await _showBrandResultDialog(
        title: isArabic ? 'تعذر إتمام العملية' : 'Maintenance Failed',
        items: [e.toString()],
        isError: true,
      );
    }
  }

  Widget _buildSectionHeader(
      String title,
      IconData icon, {
        Color badgeColor = _orange,
      }) {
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
            child: Icon(icon, color: badgeColor, size: 17),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: _navy,
              ),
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
    bool safeMode = false,
  }) {
    final Color activeBorder =
    danger ? Colors.red.shade400 : (safeMode ? _safeGreen : _orange);
    final Color activeBg = danger
        ? Colors.red.withValues(alpha: 0.06)
        : (safeMode
        ? _safeGreen.withValues(alpha: 0.08)
        : _orange.withValues(alpha: 0.09));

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
        activeColor:
        danger ? Colors.red.shade700 : (safeMode ? _safeGreen : _navy),
        checkColor: (danger || safeMode) ? Colors.white : _orange,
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

    if (!_isSuperAdmin) {
      return Directionality(
        textDirection: context.appDirection,
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_rounded, color: Colors.redAccent, size: 48),
              const SizedBox(height: 12),
              Text(
                isArabic
                    ? 'صلاحية المدير العام فقط'
                    : 'Super Admin Access Only',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: _navy,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isArabic
                    ? 'مركز الصيانة وتنظيف قاعدة البيانات محصور على حساب المالك الرئيسي فقط.'
                    : 'Database maintenance is restricted strictly to the primary owner account.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12.5,
                  color: Colors.grey.shade700,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _navy,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    isArabic ? 'إغلاق' : 'Close',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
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
                        ? 'مركز الصيانة والتنظيف (السوبر أدمن)'
                        : 'Super Admin Maintenance Center',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 15,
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
                          ? 'محمي دائماً: الإعدادات، الصلاحيات، المستخدمون، branding، وbanners.'
                          : 'Always protected: Settings, roles, users, branding & banners.',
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
                      '1. التنظيف الدوري الآمن (أثناء التشغيل — صفر تأثير على الجرد)',
                      Icons.verified_user_rounded,
                      badgeColor: _safeGreen,
                    ),
                    _buildCheckTile(
                      title: 'تنظيف صور المنتجات اليتيمة (Storage)',
                      subtitle:
                      'يحذف من products_images الصور غير المرتبطة بأي منتج حي فقط',
                      value: _cleanOrphanProductImages,
                      safeMode: true,
                      onChanged: (v) =>
                          setState(() => _cleanOrphanProductImages = v),
                    ),
                    _buildCheckTile(
                      title: 'مسودات استيراد AI وصورها المؤقتة',
                      subtitle:
                      'تفريغ on_demand_staging وحذف الصور المؤقتة بعد النشر',
                      value: _clearOdStaging,
                      safeMode: true,
                      onChanged: (v) => setState(() => _clearOdStaging = v),
                    ),
                    _buildCheckTile(
                      title: 'تنظيف صور QR غير المستخدمة (Storage)',
                      subtitle:
                      'يحذف من qrs الصور غير المرتبطة حالياً بطرق الدفع النشطة',
                      value: _cleanUnusedQrImages,
                      safeMode: true,
                      onChanged: (v) =>
                          setState(() => _cleanUnusedQrImages = v),
                    ),
                    _buildCheckTile(
                      title: 'تنظيف صور الجرد القديمة (Storage: audits/)',
                      subtitle:
                      'يوفّر مساحة التخزين مع الإبقاء التام على سجلات الجرد والقيود',
                      value: _cleanOldAuditImages,
                      safeMode: true,
                      onChanged: (v) =>
                          setState(() => _cleanOldAuditImages = v),
                    ),
                    _buildSectionHeader(
                      '2. تصفير بيئة الاختبار — المخزون والماليات (يتطلب كتابة «تأكيد»)',
                      Icons.inventory_2_rounded,
                    ),
                    _buildCheckTile(
                      title: 'طلبات المتجر + تصفير عدّاد الطلبات',
                      subtitle: 'مسح orders وتصفير system/orders_counter',
                      value: _clearLegacyOrders,
                      onChanged: (v) => setState(() => _clearLegacyOrders = v),
                    ),
                    _buildCheckTile(
                      title: 'المرتجعات (return_requests)',
                      subtitle: 'مسح طلبات الاسترجاع والاستبدال التجريبية',
                      value: _clearLegacyReturns,
                      onChanged: (v) =>
                          setState(() => _clearLegacyReturns = v),
                    ),
                    _buildCheckTile(
                      title: 'القيود والفواتير والمصروفات',
                      subtitle:
                      'تصفير ledger_entries وinvoices وexpenses (للاختبار فقط)',
                      value: _clearLegacyLedgerAndFinance,
                      danger: true,
                      onChanged: (v) =>
                          setState(() => _clearLegacyLedgerAndFinance = v),
                    ),
                    _buildCheckTile(
                      title: 'تصفير عهد شركات الشحن فقط (couriers)',
                      subtitle:
                      'يصفّر العهدة ويحتفظ بالشركات وأسعار الـ 9 مناطق والتقييمات',
                      value: _resetCouriersCustodyOnly,
                      onChanged: (v) =>
                          setState(() => _resetCouriersCustodyOnly = v),
                    ),
                    _buildCheckTile(
                      title: 'تصفير أرصدة العملاء والموردين فقط',
                      subtitle: 'تصفير الرصيد مع الإبقاء على الأسماء',
                      value: _resetLegacyPartyBalances,
                      onChanged: (v) =>
                          setState(() => _resetLegacyPartyBalances = v),
                    ),
                    _buildCheckTile(
                      title: 'مسح الكوبونات التجريبية (coupons)',
                      subtitle: 'حذف كوبونات الخصم الحالية',
                      value: _clearLegacyCoupons,
                      onChanged: (v) =>
                          setState(() => _clearLegacyCoupons = v),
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
                      subtitle: 'حذف كتالوج المخزون والمستندات المائلة نهائياً',
                      value: _clearLegacyProducts,
                      danger: true,
                      onChanged: (v) => setState(() {
                        _clearLegacyProducts = v;
                        if (v) _restoreStockFromPurchases = false;
                      }),
                    ),
                    _buildSectionHeader(
                      '3. تصفير بيانات التوريد والأمانة (On-Demand)',
                      Icons.hub_rounded,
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
                      ? 'تنفيذ المحدد الآن'
                      : 'Run Selected Maintenance'),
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