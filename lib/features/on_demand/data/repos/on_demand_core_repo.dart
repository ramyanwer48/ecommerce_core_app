import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_config_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_ledger_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_product_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_runner_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_supplier_model.dart';

typedef OnDemandJsonMap = Map<String, dynamic>;

class OnDemandCollections {
  static const String settings = 'on_demand_settings';
  static const String mainConfigDoc = 'main_config';
  static const String publicSettingsCol = 'settings';
  static const String publicStoreConfigDoc = 'store_public_config';
  static const String suppliers = 'on_demand_suppliers';
  static const String runners = 'on_demand_runners';
  static const String products = 'on_demand_products';
  static const String staging = 'on_demand_staging';
  static const String orders = 'on_demand_orders';
  static const String ledger = 'on_demand_ledger';
  static const String system = 'system';
  static const String ordersCounterDoc = 'on_demand_orders_counter';
}

class TtlSweepResult {
  final int scannedProducts;
  final int newlyFrozenProducts;
  final int expiredOffersCount;

  const TtlSweepResult({
    required this.scannedProducts,
    required this.newlyFrozenProducts,
    required this.expiredOffersCount,
  });
}

class OnDemandCoreRepo {
  final FirebaseFirestore _firestore;

  OnDemandCoreRepo({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  // =======================================================
  // 1. الإعدادات الديناميكية (محرك صفر ثوابت + مزامنة عامة للزوار)
  // =======================================================

  DocumentReference<OnDemandJsonMap> get _configRef => _firestore
      .collection(OnDemandCollections.settings)
      .doc(OnDemandCollections.mainConfigDoc);

  DocumentReference<OnDemandJsonMap> get _publicConfigRef => _firestore
      .collection(OnDemandCollections.publicSettingsCol)
      .doc(OnDemandCollections.publicStoreConfigDoc);

  Stream<OnDemandConfigModel> watchConfig() {
    return _configRef.snapshots().map((snap) {
      if (!snap.exists || snap.data() == null) {
        return OnDemandConfigModel.defaults();
      }
      final data = snap.data()!;
      if (data.containsKey('customCategories')) {
        OnDemandTaxonomy.syncCustomCategories(data['customCategories']);
      }
      return OnDemandConfigModel.fromJson(data);
    });
  }

  /// قراءة آمنة للزوار والعملاء (تعمل حتى قبل تسجيل الدخول بدون تعديل Firestore Rules)
  Stream<OnDemandConfigModel> watchPublicConfig() {
    return _publicConfigRef.snapshots().map((snap) {
      if (!snap.exists || snap.data() == null) {
        return OnDemandConfigModel.defaults();
      }
      return OnDemandConfigModel.fromJson(snap.data()!);
    });
  }

  Future<OnDemandConfigModel> getPublicConfig() async {
    final snap = await _publicConfigRef.get();
    if (!snap.exists || snap.data() == null) {
      return OnDemandConfigModel.defaults();
    }
    return OnDemandConfigModel.fromJson(snap.data()!);
  }

  Future<OnDemandConfigModel> getConfig() async {
    final snap = await _configRef.get();
    if (!snap.exists || snap.data() == null) {
      return OnDemandConfigModel.defaults();
    }
    final data = snap.data()!;
    if (data.containsKey('customCategories')) {
      OnDemandTaxonomy.syncCustomCategories(data['customCategories']);
    }
    return OnDemandConfigModel.fromJson(data);
  }

  /// حفظ الإعدادات الكاملة + نسخ الإعدادات العامة للواجهة في WriteBatch واحد
  Future<void> saveConfig(OnDemandConfigModel config) async {
    final updated = config.copyWith(updatedAt: DateTime.now());
    final batch = _firestore.batch();
    batch.set(_configRef, updated.toJson(), SetOptions(merge: true));
    batch.set(_publicConfigRef, updated.toPublicJson(), SetOptions(merge: true));
    await batch.commit();
  }

  /// إضافة قسم رئيسي أو فرعي ديناميكياً وحفظه في Firestore ليظهر في كل الشاشات
  Future<void> addCustomCategory({
    required String mainCategory,
    String? subCategory,
  }) async {
    final cleanMain = mainCategory.trim();
    if (cleanMain.isEmpty) {
      throw Exception('برجاء إدخال اسم القسم الرئيسي');
    }
    final cleanSub = (subCategory ?? '').trim();

    OnDemandTaxonomy.registerCustomCategory(
      mainCategory: cleanMain,
      subCategory: cleanSub.isNotEmpty ? cleanSub : null,
    );

    await _configRef.set(
      {
        'customCategories': OnDemandTaxonomy.customCategoriesSnapshot,
        'updatedAt': Timestamp.fromDate(DateTime.now()),
      },
      SetOptions(merge: true),
    );
  }

  // =======================================================
  // 2. إدارة موردين التوريد عند الطلب (مع قابلية الربط بدفتر الموردين الرئيسي)
  // =======================================================

  Stream<List<OnDemandSupplierModel>> watchSuppliers({
    bool includeArchived = false,
  }) {
    return _firestore
        .collection(OnDemandCollections.suppliers)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((d) => OnDemandSupplierModel.fromJson(d.data(), d.id))
          .where((s) => includeArchived || !s.isArchived)
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  Future<OnDemandSupplierModel?> getSupplierById(String supplierId) async {
    if (supplierId.trim().isEmpty) return null;
    final snap = await _firestore
        .collection(OnDemandCollections.suppliers)
        .doc(supplierId)
        .get();
    if (!snap.exists || snap.data() == null) return null;
    return OnDemandSupplierModel.fromJson(snap.data()!, snap.id);
  }

  Future<String> upsertSupplier(OnDemandSupplierModel supplier) async {
    final col = _firestore.collection(OnDemandCollections.suppliers);
    final docRef = supplier.id.trim().isEmpty ? col.doc() : col.doc(supplier.id);
    final now = DateTime.now();

    final toSave = supplier.copyWith(
      id: docRef.id,
      updatedAt: now,
    );
    await docRef.set(toSave.toJson(), SetOptions(merge: true));
    return docRef.id;
  }

  Future<void> linkSupplierToPartner({
    required String supplierId,
    required String linkedPartnerId,
  }) async {
    await _firestore
        .collection(OnDemandCollections.suppliers)
        .doc(supplierId)
        .update({
      'linkedPartnerId': linkedPartnerId.trim(),
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  /// مفتاح الإيقاف الفوري للمورد (Kill Switch) + تحديث جميع عروضه في المنتجات تلقائياً
  Future<void> toggleSupplierActive({
    required String supplierId,
    required bool isActive,
  }) async {
    final now = DateTime.now();
    await _firestore
        .collection(OnDemandCollections.suppliers)
        .doc(supplierId)
        .update({
      'isActive': isActive,
      'updatedAt': Timestamp.fromDate(now),
    });

    await _propagateSupplierStateToProducts(
      supplierId: supplierId,
      isSupplierActive: isActive,
    );
  }

  /// أرشفة آمنة للمورد (Soft Delete) بدون المساس بسجله المحاسبي التاريخي
  Future<void> archiveSupplier(String supplierId) async {
    final now = DateTime.now();
    await _firestore
        .collection(OnDemandCollections.suppliers)
        .doc(supplierId)
        .update({
      'isActive': false,
      'isArchived': true,
      'updatedAt': Timestamp.fromDate(now),
    });

    await _propagateSupplierStateToProducts(
      supplierId: supplierId,
      isSupplierActive: false,
    );
  }

  Future<void> _propagateSupplierStateToProducts({
    required String supplierId,
    required bool isSupplierActive,
  }) async {
    final config = await getConfig();
    final snap =
    await _firestore.collection(OnDemandCollections.products).get();
    if (snap.docs.isEmpty) return;

    WriteBatch batch = _firestore.batch();
    int opsCount = 0;

    for (final doc in snap.docs) {
      final product = OnDemandProductModel.fromJson(doc.data(), doc.id);
      bool touched = false;
      final updatedOffers = product.supplierOffers.map((offer) {
        if (offer.supplierId == supplierId) {
          touched = true;
          return offer.copyWith(isSupplierActive: isSupplierActive);
        }
        return offer;
      }).toList();

      if (!touched) continue;

      final recomputed = _recomputeCachedBestFields(
        product.copyWith(
          supplierOffers: updatedOffers,
          updatedAt: DateTime.now(),
        ),
        config,
      );

      batch.update(doc.reference, {
        'supplierOffers':
        recomputed.supplierOffers.map((o) => o.toJson()).toList(),
        'cachedBestSellingPrice': recomputed.cachedBestSellingPrice,
        'cachedBestWholesalePrice': recomputed.cachedBestWholesalePrice,
        'cachedBestSupplierId': recomputed.cachedBestSupplierId,
        'cachedBestSupplierName': recomputed.cachedBestSupplierName,
        'updatedAt': Timestamp.fromDate(recomputed.updatedAt),
      });

      opsCount++;
      if (opsCount >= 400) {
        await batch.commit();
        batch = _firestore.batch();
        opsCount = 0;
      }
    }

    if (opsCount > 0) {
      await batch.commit();
    }
  }

  /// تسوية / سداد دفعة لمورد بقيد محاسبي ذري ومقاوم للتكرار
  Future<void> settleSupplierBalance({
    required String supplierId,
    required double amount,
    required String paymentMethod,
    required String notes,
    required String settlementId,
    bool allowDeductFromPendingIfNeeded = false,
    String createdBy = 'admin',
  }) async {
    final cleanAmount = odRoundMoney(amount);
    if (cleanAmount <= 0) {
      throw Exception('مبلغ السداد يجب أن يكون أكبر من صفر');
    }

    final supplierRef =
    _firestore.collection(OnDemandCollections.suppliers).doc(supplierId);
    final ledgerRef = _firestore
        .collection(OnDemandCollections.ledger)
        .doc('sup_settle_$settlementId');

    await _firestore.runTransaction((tx) async {
      final supplierSnap = await tx.get(supplierRef);
      final ledgerSnap = await tx.get(ledgerRef);

      if (ledgerSnap.exists) return;
      if (!supplierSnap.exists || supplierSnap.data() == null) {
        throw Exception('المورد غير موجود');
      }

      final supplier = OnDemandSupplierModel.fromJson(
        supplierSnap.data()!,
        supplierSnap.id,
      );

      double newPayable = supplier.payableBalance;
      double newPending = supplier.pendingBalance;

      if (newPayable >= cleanAmount) {
        newPayable = odRoundMoney(newPayable - cleanAmount);
      } else if (allowDeductFromPendingIfNeeded) {
        final remainder = odRoundMoney(cleanAmount - newPayable);
        newPayable = 0.0;
        newPending = odRoundMoney(
          (newPending - remainder).clamp(0.0, double.infinity).toDouble(),
        );
      } else {
        newPayable = odRoundMoney(newPayable - cleanAmount);
      }

      final now = DateTime.now();
      final entry = OnDemandLedgerModel(
        id: ledgerRef.id,
        entityType: OnDemandLedgerEntityType.supplier,
        entityId: supplier.id,
        entityName: supplier.name,
        txType: OnDemandLedgerTxType.supplierSettlementPayment,
        debit: cleanAmount,
        credit: 0.0,
        amount: cleanAmount,
        paymentMethod: paymentMethod,
        notes: notes.trim(),
        createdBy: createdBy,
        timestamp: now,
      );

      tx.update(supplierRef, {
        'payableBalance': newPayable,
        'pendingBalance': newPending,
        'totalPaidHistorically':
        odRoundMoney(supplier.totalPaidHistorically + cleanAmount),
        'updatedAt': Timestamp.fromDate(now),
      });
      tx.set(ledgerRef, entry.toJson());
    });
  }

  // =======================================================
  // 3. إدارة مناديب التجميع والتغليف + العهدة والأتعاب
  // =======================================================

  Stream<List<OnDemandRunnerModel>> watchRunners({
    bool includeArchived = false,
  }) {
    return _firestore
        .collection(OnDemandCollections.runners)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((d) => OnDemandRunnerModel.fromJson(d.data(), d.id))
          .where((r) => includeArchived || !r.isArchived)
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  Future<OnDemandRunnerModel?> getRunnerById(String runnerId) async {
    if (runnerId.trim().isEmpty) return null;
    final snap = await _firestore
        .collection(OnDemandCollections.runners)
        .doc(runnerId)
        .get();
    if (!snap.exists || snap.data() == null) return null;
    return OnDemandRunnerModel.fromJson(snap.data()!, snap.id);
  }

  Future<String> upsertRunner(OnDemandRunnerModel runner) async {
    final col = _firestore.collection(OnDemandCollections.runners);
    final docRef = runner.id.trim().isEmpty ? col.doc() : col.doc(runner.id);
    final toSave = runner.copyWith(id: docRef.id, updatedAt: DateTime.now());
    await docRef.set(toSave.toJson(), SetOptions(merge: true));
    return docRef.id;
  }

  Future<void> toggleRunnerActive({
    required String runnerId,
    required bool isActive,
  }) async {
    await _firestore
        .collection(OnDemandCollections.runners)
        .doc(runnerId)
        .update({
      'isActive': isActive,
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  Future<void> archiveRunner(String runnerId) async {
    await _firestore
        .collection(OnDemandCollections.runners)
        .doc(runnerId)
        .update({
      'isActive': false,
      'isArchived': true,
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  /// تسليم عهدة نقدية للمندوب أو استرداد عهدة منه (ذري ومقاوم للتكرار)
  Future<void> recordRunnerCustodyMovement({
    required String runnerId,
    required double amount,
    required bool isAdvanceToRunner,
    required String movementId,
    String paymentMethod = 'Cash',
    String notes = '',
    String createdBy = 'admin',
  }) async {
    final cleanAmount = odRoundMoney(amount);
    if (cleanAmount <= 0) {
      throw Exception('المبلغ يجب أن يكون أكبر من صفر');
    }

    final runnerRef =
    _firestore.collection(OnDemandCollections.runners).doc(runnerId);
    final ledgerRef = _firestore
        .collection(OnDemandCollections.ledger)
        .doc('run_custody_$movementId');

    await _firestore.runTransaction((tx) async {
      final runnerSnap = await tx.get(runnerRef);
      final ledgerSnap = await tx.get(ledgerRef);

      if (ledgerSnap.exists) return;
      if (!runnerSnap.exists || runnerSnap.data() == null) {
        throw Exception('المندوب غير موجود');
      }

      final runner = OnDemandRunnerModel.fromJson(
        runnerSnap.data()!,
        runnerSnap.id,
      );

      final double delta = isAdvanceToRunner ? cleanAmount : -cleanAmount;
      final double newCustody = odRoundMoney(runner.custodyBalance + delta);
      final now = DateTime.now();

      final entry = OnDemandLedgerModel(
        id: ledgerRef.id,
        entityType: OnDemandLedgerEntityType.runner,
        entityId: runner.id,
        entityName: runner.name,
        txType: isAdvanceToRunner
            ? OnDemandLedgerTxType.runnerCustodyAdvance
            : OnDemandLedgerTxType.runnerCustodyReturn,
        debit: isAdvanceToRunner ? cleanAmount : 0.0,
        credit: isAdvanceToRunner ? 0.0 : cleanAmount,
        amount: cleanAmount,
        paymentMethod: paymentMethod,
        notes: notes.trim(),
        createdBy: createdBy,
        timestamp: now,
      );

      tx.update(runnerRef, {
        'custodyBalance': newCustody,
        'updatedAt': Timestamp.fromDate(now),
      });
      tx.set(ledgerRef, entry.toJson());
    });
  }

  /// صرف أتعاب المشاوير والتغليف للمندوب (منفصلة عن العهدة)
  Future<void> payoutRunnerFees({
    required String runnerId,
    required double amount,
    required String payoutId,
    String paymentMethod = 'Cash',
    String notes = '',
    String createdBy = 'admin',
  }) async {
    final cleanAmount = odRoundMoney(amount);
    if (cleanAmount <= 0) {
      throw Exception('مبلغ الصرف يجب أن يكون أكبر من صفر');
    }

    final runnerRef =
    _firestore.collection(OnDemandCollections.runners).doc(runnerId);
    final ledgerRef = _firestore
        .collection(OnDemandCollections.ledger)
        .doc('run_fee_pay_$payoutId');

    await _firestore.runTransaction((tx) async {
      final runnerSnap = await tx.get(runnerRef);
      final ledgerSnap = await tx.get(ledgerRef);

      if (ledgerSnap.exists) return;
      if (!runnerSnap.exists || runnerSnap.data() == null) {
        throw Exception('المندوب غير موجود');
      }

      final runner = OnDemandRunnerModel.fromJson(
        runnerSnap.data()!,
        runnerSnap.id,
      );
      final now = DateTime.now();

      final entry = OnDemandLedgerModel(
        id: ledgerRef.id,
        entityType: OnDemandLedgerEntityType.runner,
        entityId: runner.id,
        entityName: runner.name,
        txType: OnDemandLedgerTxType.runnerFeePayout,
        debit: cleanAmount,
        credit: 0.0,
        amount: cleanAmount,
        paymentMethod: paymentMethod,
        notes: notes.trim(),
        createdBy: createdBy,
        timestamp: now,
      );

      tx.update(runnerRef, {
        'totalFeesPaid': odRoundMoney(runner.totalFeesPaid + cleanAmount),
        'updatedAt': Timestamp.fromDate(now),
      });
      tx.set(ledgerRef, entry.toJson());
    });
  }

  // =======================================================
  // 4. إدارة منتجات الموردين المتعددين + الأمانة + TTL + 80/20 + الأرشيف والحذف
  // =======================================================

  Stream<List<OnDemandProductModel>> watchProducts({
    bool includeArchived = false,
  }) {
    return _firestore
        .collection(OnDemandCollections.products)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((d) => OnDemandProductModel.fromJson(d.data(), d.id))
          .where((p) => includeArchived || !p.isArchived)
          .toList();
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    });
  }

  /// الاستماع اللحظي للمنتجات المؤرشفة فقط (لاستعادتها أو حذفها من داخل التطبيق)
  Stream<List<OnDemandProductModel>> watchArchivedProducts() {
    return _firestore
        .collection(OnDemandCollections.products)
        .where('isArchived', isEqualTo: true)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((d) => OnDemandProductModel.fromJson(d.data(), d.id))
          .toList();
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    });
  }

  Future<OnDemandProductModel?> getProductById(String productId) async {
    if (productId.trim().isEmpty) return null;
    final snap = await _firestore
        .collection(OnDemandCollections.products)
        .doc(productId)
        .get();
    if (!snap.exists || snap.data() == null) return null;
    return OnDemandProductModel.fromJson(snap.data()!, snap.id);
  }

  /// كاشف التكرار الذكي: يبحث عن منتج مطابق بنفس الماركة والموديل
  Future<OnDemandProductModel?> findDuplicateProduct({
    required String brand,
    required String modelNumber,
  }) async {
    final key = OnDemandProductModel.buildNormalizedKey(brand, modelNumber);
    if (key.isEmpty) return null;

    final snap = await _firestore
        .collection(OnDemandCollections.products)
        .where('normalizedMatchKey', isEqualTo: key)
        .where('isArchived', isEqualTo: false)
        .limit(1)
        .get();

    if (snap.docs.isEmpty) return null;
    return OnDemandProductModel.fromJson(
      snap.docs.first.data(),
      snap.docs.first.id,
    );
  }

  /// حفظ أو تحديث منتج مع إعادة حساب أفضل مورد وسعر البيع تلقائياً
  Future<String> upsertProduct(
      OnDemandProductModel product, {
        OnDemandConfigModel? config,
        double? supplierCustomPercent,
        double? supplierCustomFloorEgp,
      }) async {
    final effectiveConfig = config ?? await getConfig();
    final col = _firestore.collection(OnDemandCollections.products);
    final docRef = product.id.trim().isEmpty ? col.doc() : col.doc(product.id);
    final now = DateTime.now();

    final prepared = _recomputeCachedBestFields(
      product.copyWith(
        id: docRef.id,
        normalizedMatchKey: product.normalizedMatchKey.isNotEmpty
            ? product.normalizedMatchKey
            : OnDemandProductModel.buildNormalizedKey(
          product.brand,
          product.modelNumber,
        ),
        updatedAt: now,
      ),
      effectiveConfig,
      supplierCustomPercent: supplierCustomPercent,
      supplierCustomFloorEgp: supplierCustomFloorEgp,
    );

    await docRef.set(prepared.toJson(), SetOptions(merge: true));
    return docRef.id;
  }

  /// دمج عرض مورد جديد أو تحديث سعره داخل بطاقة منتج قائمة (Multi-Supplier Mapping)
  Future<void> mergeSupplierOfferIntoProduct({
    required String productId,
    required SupplierOfferModel offer,
    OnDemandConfigModel? config,
    double? supplierCustomPercent,
    double? supplierCustomFloorEgp,
  }) async {
    final effectiveConfig = config ?? await getConfig();
    final productRef =
    _firestore.collection(OnDemandCollections.products).doc(productId);

    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(productRef);
      if (!snap.exists || snap.data() == null) {
        throw Exception('المنتج غير موجود للدمج');
      }

      final product = OnDemandProductModel.fromJson(snap.data()!, snap.id);
      final List<SupplierOfferModel> offers = List.from(product.supplierOffers);
      final idx = offers.indexWhere((o) => o.supplierId == offer.supplierId);

      if (idx >= 0) {
        final oldOffer = offers[idx];
        offers[idx] = offer.copyWith(
          previousWholesalePrice: oldOffer.wholesalePrice > 0
              ? oldOffer.wholesalePrice
              : offer.previousWholesalePrice,
          isConsignment: offer.isConsignment || oldOffer.isConsignment,
          consignmentQty: offer.consignmentQty > 0
              ? offer.consignmentQty
              : oldOffer.consignmentQty,
          consignmentReceivedAt:
          offer.consignmentReceivedAt ?? oldOffer.consignmentReceivedAt,
          consignmentReceiptPhotoUrl:
          offer.consignmentReceiptPhotoUrl.isNotEmpty
              ? offer.consignmentReceiptPhotoUrl
              : oldOffer.consignmentReceiptPhotoUrl,
        );
      } else {
        offers.add(offer);
      }

      final now = DateTime.now();
      final updated = _recomputeCachedBestFields(
        product.copyWith(
          supplierOffers: offers,
          isFrozen: false,
          lastSyncedAt: now,
          updatedAt: now,
        ),
        effectiveConfig,
        supplierCustomPercent: supplierCustomPercent,
        supplierCustomFloorEgp: supplierCustomFloorEgp,
      );

      tx.update(productRef, {
        'supplierOffers': updated.supplierOffers.map((o) => o.toJson()).toList(),
        'cachedBestSellingPrice': updated.cachedBestSellingPrice,
        'cachedBestWholesalePrice': updated.cachedBestWholesalePrice,
        'cachedBestSupplierId': updated.cachedBestSupplierId,
        'cachedBestSupplierName': updated.cachedBestSupplierName,
        'isFrozen': false,
        'lastSyncedAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });
    });
  }

  /// تسجيل أو تحديث بضاعة أمانة رقمية (مع صورة الإيصال وتاريخ الاستلام لمؤقت الـ 30 يوم)
  Future<void> updateConsignmentStatus({
    required String productId,
    required String supplierId,
    required bool isConsignment,
    required int consignmentQty,
    String? receiptPhotoUrl,
  }) async {
    final config = await getConfig();
    final productRef =
    _firestore.collection(OnDemandCollections.products).doc(productId);

    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(productRef);
      if (!snap.exists || snap.data() == null) {
        throw Exception('المنتج غير موجود');
      }

      final product = OnDemandProductModel.fromJson(snap.data()!, snap.id);
      final now = DateTime.now();
      final offers = product.supplierOffers.map((o) {
        if (o.supplierId != supplierId) return o;
        return o.copyWith(
          isConsignment: isConsignment,
          consignmentQty: isConsignment ? consignmentQty : 0,
          consignmentReceivedAt:
          isConsignment ? (o.consignmentReceivedAt ?? now) : null,
          consignmentReceiptPhotoUrl:
          (receiptPhotoUrl != null && receiptPhotoUrl.trim().isNotEmpty)
              ? receiptPhotoUrl.trim()
              : o.consignmentReceiptPhotoUrl,
          isAvailable:
          isConsignment && consignmentQty > 0 ? true : o.isAvailable,
          lastSyncedAt: now,
        );
      }).toList();

      final recomputed = _recomputeCachedBestFields(
        product.copyWith(
          supplierOffers: offers,
          isFrozen: false,
          updatedAt: now,
        ),
        config,
      );

      tx.update(productRef, {
        'supplierOffers':
        recomputed.supplierOffers.map((o) => o.toJson()).toList(),
        'cachedBestSellingPrice': recomputed.cachedBestSellingPrice,
        'cachedBestWholesalePrice': recomputed.cachedBestWholesalePrice,
        'cachedBestSupplierId': recomputed.cachedBestSupplierId,
        'cachedBestSupplierName': recomputed.cachedBestSupplierName,
        'isFrozen': false,
        'updatedAt': Timestamp.fromDate(now),
      });
    });
  }

  Future<void> toggleProductFreeze(String productId, bool isFrozen) async {
    await _firestore
        .collection(OnDemandCollections.products)
        .doc(productId)
        .update({
      'isFrozen': isFrozen,
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  Future<void> batchToggleProductFreeze(
      List<String> productIds,
      bool isFrozen,
      ) async {
    final ids = productIds.where((id) => id.trim().isNotEmpty).toSet().toList();
    if (ids.isEmpty) return;
    final nowTs = Timestamp.fromDate(DateTime.now());
    final col = _firestore.collection(OnDemandCollections.products);

    for (int i = 0; i < ids.length; i += 400) {
      final chunk = ids.sublist(i, (i + 400).clamp(0, ids.length));
      final batch = _firestore.batch();
      for (final id in chunk) {
        batch.update(col.doc(id), {
          'isFrozen': isFrozen,
          'updatedAt': nowTs,
        });
      }
      await batch.commit();
    }
  }

  Future<void> archiveProduct(String productId) async {
    await _firestore
        .collection(OnDemandCollections.products)
        .doc(productId)
        .update({
      'isActive': false,
      'isArchived': true,
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  Future<void> batchArchiveProducts(List<String> productIds) async {
    final ids = productIds.where((id) => id.trim().isNotEmpty).toSet().toList();
    if (ids.isEmpty) return;
    final nowTs = Timestamp.fromDate(DateTime.now());
    final col = _firestore.collection(OnDemandCollections.products);

    for (int i = 0; i < ids.length; i += 400) {
      final chunk = ids.sublist(i, (i + 400).clamp(0, ids.length));
      final batch = _firestore.batch();
      for (final id in chunk) {
        batch.update(col.doc(id), {
          'isActive': false,
          'isArchived': true,
          'updatedAt': nowTs,
        });
      }
      await batch.commit();
    }
  }

  /// استعادة منتج مؤرشف وتنشيطه مجدداً
  Future<void> restoreProduct(String productId) async {
    await _firestore
        .collection(OnDemandCollections.products)
        .doc(productId)
        .update({
      'isActive': true,
      'isArchived': false,
      'isFrozen': false,
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  Future<void> batchRestoreProducts(List<String> productIds) async {
    final ids = productIds.where((id) => id.trim().isNotEmpty).toSet().toList();
    if (ids.isEmpty) return;
    final nowTs = Timestamp.fromDate(DateTime.now());
    final col = _firestore.collection(OnDemandCollections.products);

    for (int i = 0; i < ids.length; i += 400) {
      final chunk = ids.sublist(i, (i + 400).clamp(0, ids.length));
      final batch = _firestore.batch();
      for (final id in chunk) {
        batch.update(col.doc(id), {
          'isActive': true,
          'isArchived': false,
          'isFrozen': false,
          'updatedAt': nowTs,
        });
      }
      await batch.commit();
    }
  }

  /// حذف منتج نهائياً من كتالوج التوريد أو الأرشيف
  Future<void> deleteProduct(String productId) async {
    if (productId.trim().isEmpty) return;
    await _firestore
        .collection(OnDemandCollections.products)
        .doc(productId)
        .delete();
  }

  /// حذف مجموعة منتجات نهائياً بضغطة واحدة
  Future<void> batchDeleteProducts(List<String> productIds) async {
    final ids = productIds.where((id) => id.trim().isNotEmpty).toSet().toList();
    if (ids.isEmpty) return;
    final col = _firestore.collection(OnDemandCollections.products);

    for (int i = 0; i < ids.length; i += 400) {
      final chunk = ids.sublist(i, (i + 400).clamp(0, ids.length));
      final batch = _firestore.batch();
      for (final id in chunk) {
        batch.delete(col.doc(id));
      }
      await batch.commit();
    }
  }

  /// فحص الصلاحية المتدرجة حسب القسم (Tiered TTL Sweep)
  Future<TtlSweepResult> runTtlSweep({OnDemandConfigModel? config}) async {
    final effectiveConfig = config ?? await getConfig();
    final snap = await _firestore
        .collection(OnDemandCollections.products)
        .where('isArchived', isEqualTo: false)
        .where('isActive', isEqualTo: true)
        .get();

    final now = DateTime.now();
    int frozenCount = 0;
    int expiredOffers = 0;

    WriteBatch batch = _firestore.batch();
    int ops = 0;

    for (final doc in snap.docs) {
      final product = OnDemandProductModel.fromJson(doc.data(), doc.id);
      if (product.hasInstantConsignment) continue;

      final ttlHours = effectiveConfig.getTtlHoursForCategory(product.category);
      bool hasAnyFresh = false;
      for (final offer in product.supplierOffers) {
        if (!offer.isAvailable || !offer.isSupplierActive) continue;
        if (offer.isTtlFresh(ttlHours, now: now)) {
          hasAnyFresh = true;
        } else {
          expiredOffers++;
        }
      }

      if (!hasAnyFresh &&
          !product.isFrozen &&
          effectiveConfig.autoFreezeDisappearedItems) {
        batch.update(doc.reference, {
          'isFrozen': true,
          'updatedAt': Timestamp.fromDate(now),
        });
        frozenCount++;
        ops++;
        if (ops >= 400) {
          await batch.commit();
          batch = _firestore.batch();
          ops = 0;
        }
      }
    }

    if (ops > 0) await batch.commit();

    return TtlSweepResult(
      scannedProducts: snap.docs.length,
      newlyFrozenProducts: frozenCount,
      expiredOffersCount: expiredOffers,
    );
  }

  /// تنبيهات بضاعة الأمانة التي اقتربت من الـ 30 يوم
  Future<List<OnDemandProductModel>> getConsignmentAlerts({
    OnDemandConfigModel? config,
  }) async {
    final effectiveConfig = config ?? await getConfig();
    final snap = await _firestore
        .collection(OnDemandCollections.products)
        .where('isArchived', isEqualTo: false)
        .get();

    final now = DateTime.now();
    return snap.docs
        .map((d) => OnDemandProductModel.fromJson(d.data(), d.id))
        .where(
          (p) => p.supplierOffers.any(
            (o) => o.needsConsignmentReview(
          effectiveConfig.consignmentAlertDays,
          now: now,
        ),
      ),
    )
        .toList();
  }

  /// مختبر السوق 80/20: المنتجات المؤهلة للتخرج وشرائها كمخزون خاص كاش
  Future<List<OnDemandProductModel>> getMarketLabGraduationCandidates({
    OnDemandConfigModel? config,
  }) async {
    final effectiveConfig = config ?? await getConfig();
    final snap = await _firestore
        .collection(OnDemandCollections.products)
        .where('isArchived', isEqualTo: false)
        .get();

    final candidates = snap.docs
        .map((d) => OnDemandProductModel.fromJson(d.data(), d.id))
        .where((p) => p.meetsGraduationCriteria(effectiveConfig))
        .toList();

    candidates.sort(
          (a, b) => b.totalNetProfitGenerated.compareTo(a.totalNetProfitGenerated),
    );
    return candidates;
  }

  OnDemandProductModel _recomputeCachedBestFields(
      OnDemandProductModel product,
      OnDemandConfigModel config, {
        double? supplierCustomPercent,
        double? supplierCustomFloorEgp,
      }) {
    final best = product.bestOffer(config);
    if (best == null) {
      return product.copyWith(
        cachedBestWholesalePrice: 0.0,
        cachedBestSupplierId: '',
        cachedBestSupplierName: '',
      );
    }

    final selling = product.effectiveSellingPrice(
      config,
      supplierCustomPercent: supplierCustomPercent,
      supplierCustomFloorEgp: supplierCustomFloorEgp,
    );

    return product.copyWith(
      cachedBestSellingPrice: selling,
      cachedBestWholesalePrice: best.wholesalePrice,
      cachedBestSupplierId: best.supplierId,
      cachedBestSupplierName: best.supplierName,
    );
  }
}