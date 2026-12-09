import 'dart:async';
import 'dart:io';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_config_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_ledger_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_order_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_product_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_runner_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_staging_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_supplier_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/repos/on_demand_core_repo.dart';
import 'package:ecommerce_core_app/features/on_demand/data/repos/on_demand_orders_ledger_repo.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_state.dart';
import 'package:ecommerce_core_app/features/on_demand/services/on_demand_ai_pipeline_service.dart';

class BatchOrderResponseDecision {
  final String orderId;
  final bool isAvailable;
  final double? updatedTotalWholesaleCost;

  const BatchOrderResponseDecision({
    required this.orderId,
    required this.isAvailable,
    this.updatedTotalWholesaleCost,
  });
}

class OnDemandCubit extends Cubit<OnDemandState> {
  final OnDemandCoreRepo coreRepo;
  final OnDemandOrdersLedgerRepo ordersRepo;
  final OnDemandAiPipelineService aiService;

  StreamSubscription<OnDemandConfigModel>? _configSub;
  StreamSubscription<List<OnDemandSupplierModel>>? _suppliersSub;
  StreamSubscription<List<OnDemandRunnerModel>>? _runnersSub;
  StreamSubscription<List<OnDemandProductModel>>? _productsSub;
  StreamSubscription<List<OnDemandStagingItemModel>>? _stagingSub;
  StreamSubscription<List<OnDemandOrderModel>>? _ordersSub;
  StreamSubscription<List<OnDemandLedgerModel>>? _ledgerSub;

  bool _started = false;

  OnDemandCubit({
    OnDemandCoreRepo? coreRepo,
    OnDemandOrdersLedgerRepo? ordersRepo,
    OnDemandAiPipelineService? aiService,
  })  : coreRepo = coreRepo ?? OnDemandCoreRepo(),
        ordersRepo = ordersRepo ?? OnDemandOrdersLedgerRepo(),
        aiService = aiService ?? OnDemandAiPipelineService(),
        super(OnDemandState.initial());

  void _safeEmit(OnDemandState nextState) {
    if (!isClosed) emit(nextState);
  }

  String _cleanError(Object error) {
    return error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
  }

  String _normalizeEgyptWhatsAppPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';
    if (digits.startsWith('00')) return digits.substring(2);
    if (digits.startsWith('20')) return digits;
    if (digits.startsWith('0')) return '2$digits';
    return '20$digits';
  }

  void _emitSuccess(
      String message, {
        CatalogBatchSummary? lastBatchSummary,
      }) {
    _safeEmit(
      state.copyWith(
        isBusy: false,
        busyMessage: '',
        batchCurrent: 0,
        batchTotal: 0,
        lastBatchSummary: lastBatchSummary,
        successMessage: message,
        errorMessage: null,
        feedbackNonce: state.feedbackNonce + 1,
      ),
    );
  }

  void _emitError(
      Object error, {
        CatalogBatchSummary? lastBatchSummary,
      }) {
    _safeEmit(
      state.copyWith(
        isBusy: false,
        busyMessage: '',
        batchCurrent: 0,
        batchTotal: 0,
        lastBatchSummary: lastBatchSummary,
        successMessage: null,
        errorMessage: _cleanError(error),
        feedbackNonce: state.feedbackNonce + 1,
      ),
    );
  }

  void _emitIdleSilently() {
    _safeEmit(
      state.copyWith(
        isBusy: false,
        busyMessage: '',
        batchCurrent: 0,
        batchTotal: 0,
      ),
    );
  }

  void clearFeedback() {
    _safeEmit(state.copyWith(clearFeedback: true));
  }

  void clearLastBatchSummary() {
    _safeEmit(state.copyWith(clearLastBatchSummary: true));
  }

  // =======================================================
  // 1. بدء الاستماع اللحظي لكل جداول الموديول
  // =======================================================

  void startWatching() {
    if (_started) return;
    _started = true;

    _configSub = coreRepo.watchConfig().listen(
          (config) {
        _safeEmit(state.copyWith(config: config, isInitialLoading: false));
      },
      onError: (e) => _emitError(e),
    );

    _suppliersSub = coreRepo.watchSuppliers().listen(
          (suppliers) {
        _safeEmit(
          state.copyWith(suppliers: suppliers, isInitialLoading: false),
        );
      },
      onError: (e) => _emitError(e),
    );

    _runnersSub = coreRepo.watchRunners().listen(
          (runners) {
        _safeEmit(state.copyWith(runners: runners, isInitialLoading: false));
      },
      onError: (e) => _emitError(e),
    );

    _productsSub = coreRepo.watchProducts().listen(
          (products) {
        _safeEmit(state.copyWith(products: products, isInitialLoading: false));
      },
      onError: (e) => _emitError(e),
    );

    _stagingSub = aiService
        .watchStagingItems(statusFilter: StagingStatus.pending, limit: 120)
        .listen(
          (stagingItems) {
        _safeEmit(
          state.copyWith(stagingItems: stagingItems, isInitialLoading: false),
        );
      },
      onError: (e) => _emitError(e),
    );

    _ordersSub = ordersRepo.watchOrders().listen(
          (orders) {
        final summary = _computeProfitSummaryInMemory(
          orders: orders,
          startDate: state.profitStartDate,
          endDate: state.profitEndDate,
        );
        _safeEmit(
          state.copyWith(
            orders: orders,
            profitSummary: summary,
            isInitialLoading: false,
          ),
        );
      },
      onError: (e) => _emitError(e),
    );

    _ledgerSub = ordersRepo.watchLedger().listen(
          (ledgerEntries) {
        _safeEmit(
          state.copyWith(ledgerEntries: ledgerEntries, isInitialLoading: false),
        );
      },
      onError: (e) => _emitError(e),
    );
  }

  /// تغيير فترة فلتر الأرباح (لحظي بدون قراءات إضافية من السيرفر)
  void setProfitDateRange(DateTime? startDate, DateTime? endDate) {
    final now = DateTime.now();
    final effectiveStart = startDate ?? DateTime(now.year, now.month, 1);
    final effectiveEnd = endDate ?? now;

    final summary = _computeProfitSummaryInMemory(
      orders: state.orders,
      startDate: effectiveStart,
      endDate: effectiveEnd,
    );

    _safeEmit(
      state.copyWith(
        profitStartDate: effectiveStart,
        profitEndDate: effectiveEnd,
        profitSummary: summary,
      ),
    );
  }

  OnDemandProfitSummary _computeProfitSummaryInMemory({
    required List<OnDemandOrderModel> orders,
    required DateTime startDate,
    required DateTime endDate,
  }) {
    final start = DateTime(startDate.year, startDate.month, startDate.day);
    final end = DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59);

    double totalSales = 0.0;
    double totalWholesale = 0.0;
    double totalRunner = 0.0;
    double totalShipping = 0.0;
    double totalOther = 0.0;
    double netProfit = 0.0;
    int deliveredCount = 0;
    int returnedCount = 0;
    int activeCount = 0;

    for (final order in orders) {
      final refDate = order.deliveredAt ?? order.createdAt;
      if (refDate.isBefore(start) || refDate.isAfter(end)) continue;

      if (order.status == OnDemandOrderStatus.delivered) {
        deliveredCount++;
        totalSales = odRoundMoney(totalSales + order.totalSellingAmount);
        totalWholesale = odRoundMoney(totalWholesale + order.totalWholesaleCost);
        totalRunner = odRoundMoney(totalRunner + order.runnerExpense);
        totalShipping = odRoundMoney(totalShipping + order.shippingExpense);
        totalOther = odRoundMoney(totalOther + order.otherExpenses);
        netProfit = odRoundMoney(netProfit + order.netProfit);
      } else if (order.status == OnDemandOrderStatus.returned) {
        returnedCount++;
      } else if (order.status != OnDemandOrderStatus.cancelled) {
        activeCount++;
      }
    }

    return OnDemandProfitSummary(
      totalSales: totalSales,
      totalWholesaleCost: totalWholesale,
      totalRunnerExpenses: totalRunner,
      totalShippingExpenses: totalShipping,
      totalOtherExpenses: totalOther,
      netProfit: netProfit,
      deliveredOrdersCount: deliveredCount,
      returnedOrdersCount: returnedCount,
      activeOrdersCount: activeCount,
    );
  }

  // =======================================================
  // 2. الإعدادات الديناميكية والأقسام المخصصة (محرك صفر ثوابت)
  // =======================================================

  Future<bool> saveConfig(OnDemandConfigModel config) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري حفظ الإعدادات...'),
    );
    try {
      await coreRepo.saveConfig(config);
      _emitSuccess('تم حفظ ونشر الإعدادات بنجاح');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  /// إضافة قسم رئيسي أو فرعي جديد وحفظه ديناميكياً ليظهر في كل الشاشات
  Future<bool> addCustomCategory({
    required String mainCategory,
    String? subCategory,
  }) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري حفظ القسم الجديد...'),
    );
    try {
      await coreRepo.addCustomCategory(
        mainCategory: mainCategory,
        subCategory: subCategory,
      );
      _emitIdleSilently();
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  // =======================================================
  // 3. إدارة الموردين + مزامنة الشيت + التسوية المقاومة للتكرار
  // =======================================================

  Future<bool> saveSupplier(OnDemandSupplierModel supplier) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري حفظ المورد...'),
    );
    try {
      await coreRepo.upsertSupplier(supplier);
      _emitSuccess('تم حفظ المورد');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<void> toggleSupplierActive({
    required String supplierId,
    required bool isActive,
  }) async {
    try {
      await coreRepo.toggleSupplierActive(
        supplierId: supplierId,
        isActive: isActive,
      );
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> archiveSupplier(String supplierId) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري أرشفة المورد...'),
    );
    try {
      await coreRepo.archiveSupplier(supplierId);
      _emitIdleSilently();
    } catch (e) {
      _emitError(e);
    }
  }

  Future<bool> settleSupplierBalance({
    required String supplierId,
    required double amount,
    required String paymentMethod,
    required String notes,
    bool allowDeductFromPendingIfNeeded = false,
  }) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري تسجيل السداد...'),
    );
    try {
      final settlementId =
          '${supplierId}_${DateTime.now().millisecondsSinceEpoch}';
      await coreRepo.settleSupplierBalance(
        supplierId: supplierId,
        amount: amount,
        paymentMethod: paymentMethod,
        notes: notes,
        settlementId: settlementId,
        allowDeductFromPendingIfNeeded: allowDeductFromPendingIfNeeded,
      );
      _emitSuccess('تم تسجيل السداد');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<void> syncSupplierGoogleSheet(String supplierId) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري مزامنة الشيت...',
      ),
    );
    try {
      final res = await aiService.triggerSupplierSheetSync(supplierId);
      final updated = odParseInt(res['updatedCount']);
      final created = odParseInt(res['stagingCount']);
      final quarantined = odParseInt(res['quarantinedCount']);
      _emitSuccess(
        'تحديث $updated • جديد $created • حجر $quarantined',
      );
    } catch (e) {
      _emitError(e);
    }
  }

  // =======================================================
  // 4. إدارة مناديب التجميع والتغليف + العهدة والأتعاب
  // =======================================================

  Future<bool> saveRunner(OnDemandRunnerModel runner) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري حفظ المندوب...'),
    );
    try {
      await coreRepo.upsertRunner(runner);
      _emitSuccess('تم حفظ المندوب');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<void> toggleRunnerActive({
    required String runnerId,
    required bool isActive,
  }) async {
    try {
      await coreRepo.toggleRunnerActive(runnerId: runnerId, isActive: isActive);
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> archiveRunner(String runnerId) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري أرشفة المندوب...'),
    );
    try {
      await coreRepo.archiveRunner(runnerId);
      _emitIdleSilently();
    } catch (e) {
      _emitError(e);
    }
  }

  Future<bool> recordRunnerCustody({
    required String runnerId,
    required double amount,
    required bool isAdvanceToRunner,
    String paymentMethod = 'Cash',
    String notes = '',
  }) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري تحديث العهدة...'),
    );
    try {
      final movementId =
          '${runnerId}_${DateTime.now().millisecondsSinceEpoch}';
      await coreRepo.recordRunnerCustodyMovement(
        runnerId: runnerId,
        amount: amount,
        isAdvanceToRunner: isAdvanceToRunner,
        movementId: movementId,
        paymentMethod: paymentMethod,
        notes: notes,
      );
      _emitSuccess(isAdvanceToRunner ? 'تم تسليم العهدة' : 'تم استرداد العهدة');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<bool> payoutRunnerFees({
    required String runnerId,
    required double amount,
    String paymentMethod = 'Cash',
    String notes = '',
  }) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري صرف الأتعاب...'),
    );
    try {
      final payoutId = '${runnerId}_${DateTime.now().millisecondsSinceEpoch}';
      await coreRepo.payoutRunnerFees(
        runnerId: runnerId,
        amount: amount,
        payoutId: payoutId,
        paymentMethod: paymentMethod,
        notes: notes,
      );
      _emitSuccess('تم صرف الأتعاب');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  // =======================================================
  // 5. إدارة المنتجات + الأمانة + الأرشيف + الحذف + العمليات الجماعية الصامتة
  // =======================================================

  Stream<List<OnDemandProductModel>> watchArchivedProducts() {
    return coreRepo.watchArchivedProducts();
  }

  Future<bool> saveProduct(
      OnDemandProductModel product, {
        double? supplierCustomPercent,
        double? supplierCustomFloorEgp,
      }) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري حفظ المنتج...'),
    );
    try {
      await coreRepo.upsertProduct(
        product,
        config: state.config,
        supplierCustomPercent: supplierCustomPercent,
        supplierCustomFloorEgp: supplierCustomFloorEgp,
      );
      _emitSuccess('تم حفظ المنتج');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<bool> mergeSupplierOffer({
    required String productId,
    required SupplierOfferModel offer,
  }) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري ربط المورد...'),
    );
    try {
      await coreRepo.mergeSupplierOfferIntoProduct(
        productId: productId,
        offer: offer,
        config: state.config,
      );
      _emitSuccess('تم الربط');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<bool> updateConsignment({
    required String productId,
    required String supplierId,
    required bool isConsignment,
    required int consignmentQty,
    String? receiptPhotoUrl,
  }) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري تحديث الأمانة...'),
    );
    try {
      await coreRepo.updateConsignmentStatus(
        productId: productId,
        supplierId: supplierId,
        isConsignment: isConsignment,
        consignmentQty: consignmentQty,
        receiptPhotoUrl: receiptPhotoUrl,
      );
      _emitSuccess(
        isConsignment ? 'تم تسجيل الأمانة' : 'تم إلغاء الأمانة',
      );
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  /// تجميد / تنشيط منتج واحد فوراً بصمت بدون رسالة منبثقة
  Future<bool> toggleProductFreeze(String productId, bool isFrozen) async {
    try {
      await coreRepo.toggleProductFreeze(productId, isFrozen);
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  /// تجميد / تنشيط مجموعة منتجات محددة دفعة واحدة بصمت
  Future<bool> batchToggleProductFreeze(
      List<String> productIds,
      bool isFrozen,
      ) async {
    if (productIds.isEmpty) return false;
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: isFrozen ? 'جاري التجميد...' : 'جاري التنشيط...',
      ),
    );
    try {
      await coreRepo.batchToggleProductFreeze(productIds, isFrozen);
      _emitIdleSilently();
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  /// أرشفة منتج واحد فوراً بصمت
  Future<bool> archiveProduct(String productId) async {
    try {
      await coreRepo.archiveProduct(productId);
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  /// أرشفة مجموعة منتجات محددة دفعة واحدة بصمت
  Future<bool> batchArchiveProducts(List<String> productIds) async {
    if (productIds.isEmpty) return false;
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري الأرشفة...'),
    );
    try {
      await coreRepo.batchArchiveProducts(productIds);
      _emitIdleSilently();
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  /// استعادة منتج مؤرشف فوراً بصمت
  Future<bool> restoreProduct(String productId) async {
    try {
      await coreRepo.restoreProduct(productId);
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  /// استعادة مجموعة منتجات مؤرشفة دفعة واحدة بصمت
  Future<bool> batchRestoreProducts(List<String> productIds) async {
    if (productIds.isEmpty) return false;
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري الاستعادة...'),
    );
    try {
      await coreRepo.batchRestoreProducts(productIds);
      _emitIdleSilently();
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  /// حذف منتج نهائياً من الكتالوج أو الأرشيف بصمت بعد التأكيد
  Future<bool> deleteProduct(String productId) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري الحذف النهائي...'),
    );
    try {
      await coreRepo.deleteProduct(productId);
      _emitIdleSilently();
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  /// حذف مجموعة منتجات نهائياً دفعة واحدة بصمت بعد التأكيد
  Future<bool> batchDeleteProducts(List<String> productIds) async {
    if (productIds.isEmpty) return false;
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري الحذف النهائي...'),
    );
    try {
      await coreRepo.batchDeleteProducts(productIds);
      _emitIdleSilently();
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<void> runTtlSweep() async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري فحص الصلاحية (TTL)...',
      ),
    );
    try {
      final result = await coreRepo.runTtlSweep(config: state.config);
      _emitSuccess(
        'فحص ${result.scannedProducts} • تجميد ${result.newlyFrozenProducts}',
      );
    } catch (e) {
      _emitError(e);
    }
  }

  // =======================================================
  // 6. خط إنتاج الكتالوجات بالذكاء الاصطناعي (Staging + التحليل المباشر)
  // =======================================================

  /// تحليل صورة أو عدة زوايا مباشرة داخل نافذة إضافة/تعديل منتج جديد
  Future<DirectProductPhotoExtractionResult?> analyzeProductImagesForForm({
    required List<File> imageFiles,
    String supplierName = '',
    bool generateDescription = true,
    bool fetchGoogleImages = true,
  }) async {
    if (imageFiles.isEmpty) return null;

    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري تحليل الصور واستخراج البيانات بالـ AI...',
      ),
    );
    try {
      final result = await aiService.analyzeProductImagesForForm(
        imageFiles: imageFiles,
        supplierName: supplierName,
        generateDescription: generateDescription,
        fetchGoogleImages: fetchGoogleImages,
      );
      _emitIdleSilently();
      return result;
    } catch (e) {
      _emitError(e);
      return null;
    }
  }

  Future<CatalogBatchSummary?> uploadCatalogBatch({
    required List<File> imageFiles,
    required OnDemandSupplierModel supplier,
    String rawCaption = '',
    bool isMultiAngleSingleProduct = false,
  }) async {
    if (imageFiles.isEmpty) return null;

    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: isMultiAngleSingleProduct
            ? 'دمج وتحليل الزوايا بالـ AI...'
            : 'ضغط وفحص الصور بالـ AI...',
        batchCurrent: 0,
        batchTotal: imageFiles.length,
      ),
    );

    try {
      final CatalogBatchSummary summary = isMultiAngleSingleProduct
          ? await aiService.processMultiAngleSingleProduct(
        imageFiles: imageFiles,
        supplier: supplier,
        rawCaption: rawCaption,
        onProgress: (current, total) {
          _safeEmit(
            state.copyWith(
              isBusy: true,
              busyMessage: 'معالجة زاوية $current من $total...',
              batchCurrent: current,
              batchTotal: total,
            ),
          );
        },
      )
          : await aiService.processCatalogImagesBatchDetailed(
        imageFiles: imageFiles,
        supplier: supplier,
        rawCaption: rawCaption,
        onProgress: (current, total) {
          _safeEmit(
            state.copyWith(
              isBusy: true,
              busyMessage: 'تحليل صورة $current من $total...',
              batchCurrent: current,
              batchTotal: total,
            ),
          );
        },
      );

      final received = summary.totalReceived;
      final added = summary.createdItems.length;
      final skipped = summary.skippedDuplicatesCount;
      final aiFailed = summary.aiFailedCount;
      final uploadFailed = summary.uploadFailedCount;

      if (added == 0 && uploadFailed > 0 && skipped == 0) {
        _emitError(
          summary.firstUploadError ?? 'تعذر رفع $uploadFailed من $received',
          lastBatchSummary: summary,
        );
        return summary;
      }

      if (isMultiAngleSingleProduct && added > 0) {
        final created = summary.createdItems.first;
        final parts = <String>[
          'دمج ${created.allSourceImages.length} زوايا: "${created.selectedName}"',
        ];
        if (skipped > 0) parts.add('مكرر: $skipped');
        if (aiFailed > 0) parts.add('فشل AI');
        if (uploadFailed > 0) parts.add('فشل رفع: $uploadFailed');
        _emitSuccess(parts.join(' • '), lastBatchSummary: summary);
        return summary;
      }

      if (added == 0 && skipped > 0 && uploadFailed == 0) {
        _emitSuccess(
          'تم تخطّي $skipped مكرر من $received',
          lastBatchSummary: summary,
        );
        return summary;
      }

      final parts = <String>['أُضيف $added من $received'];
      if (skipped > 0) parts.add('مكرر: $skipped');
      if (aiFailed > 0) parts.add('فشل AI: $aiFailed');
      if (uploadFailed > 0) parts.add('فشل رفع: $uploadFailed');
      _emitSuccess(parts.join(' • '), lastBatchSummary: summary);
      return summary;
    } catch (e) {
      _emitError(e);
      return null;
    }
  }

  Future<bool> forceImportSkippedDuplicate(SkippedDuplicateEntry entry) async {
    final summary = state.lastBatchSummary;
    if (summary == null) {
      _emitError('لا يوجد تقرير دفعة');
      return false;
    }

    final file = File(entry.localFilePath);
    if (!file.existsSync()) {
      _emitError('الملف غير متاح على الجهاز');
      return false;
    }

    final supplier = state.suppliers
        .where((s) => s.id == summary.supplierId)
        .cast<OnDemandSupplierModel?>()
        .firstWhere((_) => true, orElse: () => null);

    if (supplier == null) {
      _emitError('المورد غير موجود');
      return false;
    }

    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري استيراد الصورة...',
      ),
    );

    try {
      final result = await aiService.processCatalogImagesBatchDetailed(
        imageFiles: [file],
        supplier: supplier,
        rawCaption: summary.rawCaption,
        skipDuplicateCheck: true,
      );

      final updatedSummary = summary.withoutSkippedFile(entry.localFilePath);

      if (result.createdItems.isNotEmpty) {
        _emitSuccess(
          'تمت الإضافة: "${result.createdItems.first.selectedName}"',
          lastBatchSummary: updatedSummary,
        );
        return true;
      }

      _emitError(
        result.firstUploadError ?? 'تعذر الاستيراد',
        lastBatchSummary: updatedSummary,
      );
      return false;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<bool> mergeSelectedStagingItemsIntoOne({
    required OnDemandStagingItemModel primaryItem,
    required List<OnDemandStagingItemModel> secondaryItems,
    bool reanalyzeWithAi = false,
  }) async {
    final others = secondaryItems.where((i) => i.id != primaryItem.id).toList();
    if (others.isEmpty) return false;

    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: reanalyzeWithAi
            ? 'دمج وإعادة تحليل الزوايا...'
            : 'دمج الكروت في منتج واحد...',
      ),
    );

    try {
      await aiService.mergeStagingItemsIntoOne(
        primaryItem: primaryItem,
        secondaryItems: others,
        config: state.config,
        reanalyzeWithAi: reanalyzeWithAi,
      );
      _emitSuccess('تم دمج ${others.length + 1} زوايا في منتج واحد');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<bool> retryStagingAiAnalysis(OnDemandStagingItemModel item) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'إعادة التحليل بالـ AI...',
      ),
    );
    try {
      await aiService.retryStagingAiAnalysis(
        item: item,
        config: state.config,
      );
      _emitSuccess('تم التحليل');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<void> updateStagingDraft(OnDemandStagingItemModel item) async {
    try {
      await aiService.updateStagingDraft(item);
      _emitSuccess('تم الحفظ');
    } catch (e) {
      _emitError(e);
    }
  }

  Future<String?> generateAiDescription(String productName) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'توليد الوصف بالـ AI...',
      ),
    );
    try {
      final desc =
      await aiService.generateDescriptionViaExistingFunction(productName);
      _emitIdleSilently();
      return desc;
    } catch (e) {
      _emitError(e);
      return null;
    }
  }

  Future<List<GoogleImageCandidate>> searchGoogleImages(String query) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جلب صور جوجل...',
      ),
    );
    try {
      final images =
      await aiService.searchGoogleImagesViaExistingFunction(query);
      _emitIdleSilently();
      return images;
    } catch (e) {
      _emitError(e);
      return const [];
    }
  }

  Future<bool> approveStagingAsNew(
      OnDemandStagingItemModel item, {
        bool autoGenerateDescription = true,
        bool lockManualPrice = false,
      }) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري النشر...',
      ),
    );
    try {
      await aiService.approveStagingItemAsNewProduct(
        item: item,
        config: state.config,
        autoGenerateDescriptionIfEmpty: autoGenerateDescription,
        lockManualPrice: lockManualPrice,
      );
      _emitSuccess('تم النشر');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<bool> mergeStagingIntoProduct({
    required OnDemandStagingItemModel item,
    required String targetProductId,
  }) async {
    final bool isSameSupplier = item.isSameSupplierUpdate;
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: isSameSupplier ? 'تحديث السعر...' : 'دمج المورد...',
      ),
    );
    try {
      await aiService.mergeStagingItemIntoExistingProduct(
        item: item,
        targetProductId: targetProductId,
        config: state.config,
      );
      _emitSuccess(isSameSupplier ? 'تم تحديث السعر' : 'تم الدمج كمورد بديل');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<void> rejectStagingItem(String stagingId, {String? notes}) async {
    try {
      await aiService.rejectStagingItem(
        stagingId,
        notes: notes,
        deleteStagingImage: true,
      );
      _emitIdleSilently();
    } catch (e) {
      _emitError(e);
    }
  }

  Future<bool> batchApproveStagingItems(
      List<OnDemandStagingItemModel> items, {
        bool autoGenerateDescription = true,
      }) async {
    if (items.isEmpty) return false;

    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'اعتماد ${items.length} عنصر...',
      ),
    );
    try {
      final result = await aiService.batchApproveStagingItems(
        items: items,
        config: state.config,
        autoGenerateDescriptionIfEmpty: autoGenerateDescription,
      );

      if (result.succeededCount == 0) {
        _emitError(
          result.firstError ?? 'لم يتم اعتماد أي عنصر — راجع الاسم وسعر الجملة',
        );
        return false;
      }

      final parts = <String>['تم اعتماد ${result.succeededCount}'];
      if (result.skippedCount > 0) parts.add('تخطّي ${result.skippedCount}');
      _emitSuccess(parts.join(' • '));
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<void> batchRejectStagingItems(
      List<String> stagingIds, {
        String? notes,
      }) async {
    if (stagingIds.isEmpty) return;

    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'حذف ${stagingIds.length} عنصر...',
      ),
    );
    try {
      final count = await aiService.batchRejectStagingItems(
        stagingIds,
        notes: notes,
      );
      _emitSuccess('تم حذف $count عنصر');
    } catch (e) {
      _emitError(e);
    }
  }

  // =======================================================
  // 7. الأوردرات + الدفعات المجمعة + التأكيد المزدوج + التنفيذ الذري
  // =======================================================

  Future<OnDemandOrderModel?> createOrderAndDispatch({
    required String userId,
    required List<OnDemandJsonMap> rawCartItems,
    required OnDemandJsonMap shippingAddress,
    required String paymentMethod,
    double discountAmount = 0.0,
    double shippingExpense = 0.0,
    String parentCartOrderId = '',
    bool combineWithStockShipment = true,
    double extraSplitShippingFee = 0.0,
    bool forceUrgentInquiry = false,
    String notes = '',
  }) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري إنشاء الأوردر...'),
    );
    try {
      final order = await ordersRepo.placeOnDemandOrder(
        userId: userId,
        rawCartItems: rawCartItems,
        shippingAddress: shippingAddress,
        paymentMethod: paymentMethod,
        discountAmount: discountAmount,
        shippingExpense: shippingExpense,
        parentCartOrderId: parentCartOrderId,
        combineWithStockShipment: combineWithStockShipment,
        extraSplitShippingFee: extraSplitShippingFee,
        forceUrgentInquiry: forceUrgentInquiry,
        notes: notes,
      );

      bool botSent = false;
      if (order.status == OnDemandOrderStatus.awaitingSupplier &&
          !order.isConsignmentInstant) {
        botSent = await aiService.dispatchOrderToSupplierBot(order.id);
      }

      final String msg = order.isConsignmentInstant
          ? 'تم تجهيز طلب الأمانة ${order.displayCode}'
          : order.isQueuedForBatch
          ? 'أُضيف ${order.displayCode} لطابور الدفعة القادمة (${order.scheduledBatchSlot})'
          : (botSent
          ? 'تم إرسال ${order.displayCode} العاجل للمورد'
          : 'تم إنشاء ${order.displayCode}');
      _emitSuccess(msg);
      return order;
    } catch (e) {
      _emitError(e);
      return null;
    }
  }

  Future<String?> dispatchSupplierBatch({
    required OnDemandSupplierModel supplier,
    required List<OnDemandOrderModel> queuedOrders,
    String batchSlotLabel = '',
    bool openWhatsAppAfterDispatch = false,
  }) async {
    final ids = queuedOrders.map((o) => o.id).toList();
    if (ids.isEmpty) {
      _emitError('لا توجد طلبات منتظرة لهذا المورد');
      return null;
    }

    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري إرسال دفعة (${ids.length} طلب) للمورد...',
      ),
    );

    try {
      final effectiveSlot = batchSlotLabel.isNotEmpty
          ? batchSlotLabel
          : state.config.getNextBatchSlotLabel(
        customSlots: supplier.batchScheduleSlots,
      );

      final batchId = await ordersRepo.dispatchSupplierBatch(
        supplierId: supplier.id,
        orderIds: ids,
        batchSlotLabel: effectiveSlot,
      );

      int botSentCount = 0;
      if (supplier.supportsTelegramBot && !openWhatsAppAfterDispatch) {
        for (final oid in ids) {
          try {
            final ok = await aiService.dispatchOrderToSupplierBot(oid);
            if (ok) botSentCount++;
          } catch (_) {}
        }
      }

      if (openWhatsAppAfterDispatch ||
          supplier.contactChannel == SupplierContactChannel.whatsappDirect ||
          botSentCount == 0) {
        await launchSupplierBatchWhatsApp(
          supplier: supplier,
          orders: queuedOrders,
          batchSlotLabel: effectiveSlot,
        );
      }

      _emitSuccess(
        'تم إرسال دفعة ${supplier.name} (${ids.length} طلب) وبدء مهلة الرد',
      );
      return batchId;
    } catch (e) {
      _emitError(e);
      return null;
    }
  }

  Future<void> launchSupplierBatchWhatsApp({
    required OnDemandSupplierModel supplier,
    required List<OnDemandOrderModel> orders,
    String batchSlotLabel = '',
  }) async {
    final rawPhone = supplier.whatsappNumber.trim().isNotEmpty
        ? supplier.whatsappNumber
        : supplier.phone;
    final phone = _normalizeEgyptWhatsAppPhone(rawPhone);
    if (phone.isEmpty) {
      _emitError('لا يوجد رقم واتساب مسجل للمورد ${supplier.name}');
      return;
    }

    final Map<String, Map<String, dynamic>> aggregated = {};
    for (final order in orders) {
      for (final item in order.items) {
        final key = '${item.productId}_${item.productName}';
        if (!aggregated.containsKey(key)) {
          aggregated[key] = {
            'name': item.productName,
            'qty': item.quantity,
            'wholesale': item.effectiveUnitWholesale,
          };
        } else {
          aggregated[key]!['qty'] =
              (aggregated[key]!['qty'] as int) + item.quantity;
        }
      }
    }

    int idx = 1;
    final lines = aggregated.values.map((entry) {
      final name = entry['name'];
      final qty = entry['qty'];
      final w = odRoundMoney((entry['wholesale'] as num).toDouble());
      return '${idx++}. $name — الكمية: $qty (جملة استرشادية: ${w.toStringAsFixed(0)} ج)';
    }).join('\n');

    final slot = batchSlotLabel.isNotEmpty
        ? batchSlotLabel
        : state.config.getNextBatchSlotLabel(
      customSlots: supplier.batchScheduleSlots,
    );

    final text = state.config.buildSupplierBatchWhatsApp(
      supplierName: supplier.name,
      batchSlot: slot,
      itemsList: lines,
    );

    final uri = Uri.parse(
      'https://wa.me/$phone?text=${Uri.encodeComponent(text)}',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      _emitError('تعذر فتح واتساب على الجهاز');
    }
  }

  Future<void> confirmOrderBySupplier({
    required String orderId,
    required String supplierId,
    double? updatedTotalWholesaleCost,
    String confirmedBy = 'admin',
  }) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري تسجيل رد المورد...',
      ),
    );
    try {
      await ordersRepo.confirmOrderBySupplier(
        orderId: orderId,
        supplierId: supplierId,
        updatedTotalWholesaleCost: updatedTotalWholesaleCost,
        confirmedBy: confirmedBy,
      );
      _emitSuccess('تم تأكيد توفر المورد — جاهز لتأكيد العميل عبر واتساب');
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> recordBatchResponses({
    required String supplierId,
    required List<BatchOrderResponseDecision> decisions,
  }) async {
    if (decisions.isEmpty) return;

    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري تطبيق ردود الدفعة (${decisions.length})...',
      ),
    );

    int confirmedCount = 0;
    int escalatedCount = 0;

    try {
      for (final d in decisions) {
        if (d.isAvailable) {
          await ordersRepo.confirmOrderBySupplier(
            orderId: d.orderId,
            supplierId: supplierId,
            updatedTotalWholesaleCost: d.updatedTotalWholesaleCost,
            confirmedBy: 'admin_batch',
          );
          confirmedCount++;
        } else {
          await ordersRepo.handleSupplierUnavailableOrTimeout(
            orderId: d.orderId,
            failedSupplierId: supplierId,
            isTimeout: false,
          );
          escalatedCount++;
        }
      }
      _emitSuccess(
        'تم تسجيل الدفعة: متاح $confirmedCount • تحويل/بديل $escalatedCount',
      );
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> openCustomerConfirmWhatsApp(OnDemandOrderModel order) async {
    final phone = _normalizeEgyptWhatsAppPhone(order.customerPhone);
    if (phone.isEmpty) {
      _emitError('رقم هاتف العميل غير مسجل في الطلب');
      return;
    }

    final itemsList = order.items
        .map((i) => '• ${i.productName} × ${i.quantity}')
        .join('\n');

    final msg = state.config.buildCustomerConfirmWhatsApp(
      customerName: order.customerName,
      orderCode: order.displayCode,
      itemsList: itemsList,
      totalAmount: order.totalSellingAmount + order.extraSplitShippingFee,
      depositRequired: order.depositRequiredAmount,
    );

    final uri = Uri.parse(
      'https://wa.me/$phone?text=${Uri.encodeComponent(msg)}',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      _emitError('تعذر فتح واتساب للتواصل مع العميل');
    }
  }

  Future<bool> verifyCustomerDeposit({
    required String orderId,
    required double paidAmount,
    required String reference,
    File? receiptImageFile,
    String paymentChannel = 'InstaPay',
  }) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري توثيق إيصال العربون...',
      ),
    );

    try {
      String receiptUrl = '';
      if (receiptImageFile != null) {
        final fileName =
            'receipts/od_deposit_${orderId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
        final snap = await FirebaseStorage.instance
            .ref(fileName)
            .putFile(receiptImageFile);
        receiptUrl = await snap.ref.getDownloadURL();
      }

      await ordersRepo.verifyCustomerDeposit(
        orderId: orderId,
        paidAmount: paidAmount,
        reference: reference,
        receiptUrl: receiptUrl,
        paymentChannel: paymentChannel,
        verifiedBy: 'admin',
      );
      _emitSuccess('تم توثيق العربون كالتزام بنجاح — الطلب جاهز للتنفيذ');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<bool> executeConfirmedOrder({
    required String orderId,
    bool bypassDepositCheck = false,
  }) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري التنفيذ وإصدار الفاتورة والقيد...',
      ),
    );

    try {
      await ordersRepo.executeConfirmedOrder(
        orderId: orderId,
        executedBy: 'admin',
        bypassDepositCheck: bypassDepositCheck,
      );

      bool runnerNotified = false;
      try {
        runnerNotified = await aiService.dispatchOrderToRunnerBot(orderId);
      } catch (_) {}

      _emitSuccess(
        runnerNotified
            ? 'تم التنفيذ وإصدار الفاتورة وإبلاغ المندوب ✅'
            : 'تم التنفيذ وإصدار فاتورة التوريد والقيد بنجاح ✅',
      );
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<void> updateWaybillOutboxStatus({
    required String orderId,
    required String outboxStatus,
    String? waybillNumber,
    String? shippingCompanyName,
    String? errorNote,
  }) async {
    try {
      await ordersRepo.updateWaybillOutboxStatus(
        orderId: orderId,
        outboxStatus: outboxStatus,
        waybillNumber: waybillNumber,
        shippingCompanyName: shippingCompanyName,
        errorNote: errorNote,
      );
    } catch (e) {
      _emitError(e);
    }
  }

  Future<EscalationOutcome?> escalateOrMarkUnavailable({
    required String orderId,
    required String failedSupplierId,
    bool isTimeout = false,
  }) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري فحص الموردين البدلاء...',
      ),
    );
    try {
      final outcome = await ordersRepo.handleSupplierUnavailableOrTimeout(
        orderId: orderId,
        failedSupplierId: failedSupplierId,
        isTimeout: isTimeout,
      );

      if (outcome.escalatedToBackup) {
        await aiService.dispatchOrderToSupplierBot(orderId);
        _emitSuccess('تم التصعيد للمورد البديل (${outcome.newSupplierName})');
      } else if (outcome.marginGuardrailBlocked) {
        _emitSuccess('أوقف صمام الهامش التحويل — راجع السعر');
      } else {
        _emitSuccess(
          'تم تجهيز ${outcome.smartRescueSuggestions.length} بديل ذكي',
        );
      }
      return outcome;
    } catch (e) {
      _emitError(e);
      return null;
    }
  }

  Future<void> assignRunnerAndNotify({
    required String orderId,
    required OnDemandRunnerModel runner,
    double? customRunnerFee,
  }) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري إسناد المندوب...',
      ),
    );
    try {
      await ordersRepo.assignRunnerToOrder(
        orderId: orderId,
        runner: runner,
        customRunnerFee: customRunnerFee,
      );
      final notified = runner.isTelegramLinked
          ? await aiService.dispatchOrderToRunnerBot(orderId)
          : false;
      _emitSuccess(
        notified ? 'تم إسناد ${runner.name} وإبلاغه' : 'تم إسناد ${runner.name}',
      );
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> markPickedUp({
    required String orderId,
    required bool runnerPaidSupplierCash,
  }) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري توثيق الاستلام...',
      ),
    );
    try {
      await ordersRepo.markPickedUpFromSupplier(
        orderId: orderId,
        runnerPaidSupplierCash: runnerPaidSupplierCash,
        createdBy: 'admin',
      );
      _emitSuccess('تم توثيق الاستلام');
    } catch (e) {
      _emitError(e);
    }
  }

  Future<bool> uploadQcAndShip({
    required String orderId,
    required File qcPhotoFile,
    required String waybillNumber,
    required String shippingCompanyName,
    double shippingExpense = 0.0,
  }) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري رفع صورة QC والشحن...',
      ),
    );
    try {
      final photoUrl = await aiService.uploadQcPhotoFile(
        orderId: orderId,
        photoFile: qcPhotoFile,
      );
      await ordersRepo.submitMandatoryQcPhotoAndShip(
        orderId: orderId,
        qcPhotoUrl: photoUrl,
        waybillNumber: waybillNumber,
        shippingCompanyName: shippingCompanyName,
        shippingExpense: shippingExpense,
        createdBy: 'admin',
      );
      _emitSuccess('تم التوثيق والشحن');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<void> markOrderDelivered(String orderId) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري إتمام التسليم...',
      ),
    );
    try {
      await ordersRepo.markOrderDelivered(orderId: orderId, createdBy: 'admin');
      _emitSuccess('تم التسليم وإثبات الأرباح وعهدة الشحن');
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> cancelOrReturnOrder({
    required String orderId,
    required bool isReturn,
    required String reason,
    bool refundCashToRunnerCustody = false,
    bool refundCustomerDeposit = true,
  }) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: isReturn ? 'جاري تسجيل المرتجع...' : 'جاري الإلغاء...',
      ),
    );
    try {
      await ordersRepo.cancelOrReturnOrder(
        orderId: orderId,
        isReturn: isReturn,
        reason: reason,
        refundCashToRunnerCustody: refundCashToRunnerCustody,
        refundCustomerDeposit: refundCustomerDeposit,
        createdBy: 'admin',
      );
      _emitSuccess(isReturn ? 'تم تسجيل المرتجع بقيود عكسية' : 'تم الإلغاء');
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> sendSupplierBotPing(String orderId) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري الإرسال للمورد...',
      ),
    );
    try {
      final sent = await aiService.dispatchOrderToSupplierBot(orderId);
      if (sent) {
        _emitSuccess('تم الإرسال للمورد');
      } else {
        _emitError('المورد غير مربوط بتيليجرام');
      }
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> sendRunnerBotPing(String orderId) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري الإرسال للمندوب...',
      ),
    );
    try {
      final sent = await aiService.dispatchOrderToRunnerBot(orderId);
      if (sent) {
        _emitSuccess('تم الإرسال للمندوب');
      } else {
        _emitError('المندوب غير مربوط بتيليجرام');
      }
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> openWhatsAppSupplierPing({
    required OnDemandSupplierModel supplier,
    required OnDemandOrderModel order,
  }) async {
    try {
      await aiService.launchWhatsAppSupplierPing(
        supplier: supplier,
        order: order,
        config: state.config,
      );
    } catch (e) {
      _emitError(e);
    }
  }

  @override
  Future<void> close() async {
    await _configSub?.cancel();
    await _suppliersSub?.cancel();
    await _runnersSub?.cancel();
    await _productsSub?.cancel();
    await _stagingSub?.cancel();
    await _ordersSub?.cancel();
    await _ledgerSub?.cancel();
    return super.close();
  }
}