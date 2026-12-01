import 'dart:async';
import 'dart:io';
import 'package:flutter_bloc/flutter_bloc.dart';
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

  void _emitSuccess(String message) {
    _safeEmit(
      state.copyWith(
        isBusy: false,
        busyMessage: '',
        batchCurrent: 0,
        batchTotal: 0,
        successMessage: message,
        errorMessage: null,
        feedbackNonce: state.feedbackNonce + 1,
      ),
    );
  }

  void _emitError(Object error) {
    _safeEmit(
      state.copyWith(
        isBusy: false,
        busyMessage: '',
        batchCurrent: 0,
        batchTotal: 0,
        successMessage: null,
        errorMessage: _cleanError(error),
        feedbackNonce: state.feedbackNonce + 1,
      ),
    );
  }

  void clearFeedback() {
    _safeEmit(state.copyWith(clearFeedback: true));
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

    _stagingSub = aiService.watchStagingItems().listen(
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
  // 2. الإعدادات الديناميكية (محرك صفر ثوابت)
  // =======================================================

  Future<bool> saveConfig(OnDemandConfigModel config) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري حفظ الإعدادات...'),
    );
    try {
      await coreRepo.saveConfig(config);
      _emitSuccess('تم حفظ إعدادات التوريد والأتمتة بنجاح');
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
      state.copyWith(isBusy: true, busyMessage: 'جاري حفظ بيانات المورد...'),
    );
    try {
      await coreRepo.upsertSupplier(supplier);
      _emitSuccess('تم حفظ بيانات المورد بنجاح');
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
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: isActive
            ? 'جاري تفعيل المورد وتحديث المنتجات...'
            : 'جاري إيقاف المورد فوراً وتحديث البدائل...',
      ),
    );
    try {
      await coreRepo.toggleSupplierActive(
        supplierId: supplierId,
        isActive: isActive,
      );
      _emitSuccess(
        isActive
            ? 'تم تفعيل المورد وتحديث عروضه بنجاح'
            : 'تم إيقاف المورد فوراً (Kill Switch) وتحويل المنتجات للبدائل',
      );
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> archiveSupplier(String supplierId) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري أرشفة المورد بأمان...'),
    );
    try {
      await coreRepo.archiveSupplier(supplierId);
      _emitSuccess('تمت أرشفة المورد مع الحفاظ على تاريخه المحاسبي');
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
      state.copyWith(isBusy: true, busyMessage: 'جاري تسجيل السداد للمورد...'),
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
      _emitSuccess('تم تسجيل دفعة السداد وتحديث حساب المورد بنجاح');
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
        busyMessage: 'جاري مزامنة كتالوج المورد من Google Sheet...',
      ),
    );
    try {
      final res = await aiService.triggerSupplierSheetSync(supplierId);
      final updated = odParseInt(res['updatedCount']);
      final created = odParseInt(res['stagingCount']);
      final quarantined = odParseInt(res['quarantinedCount']);
      _emitSuccess(
        'تمت المزامنة: تحديث $updated | جديد للمراجعة $created | حجر صحي $quarantined',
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
      state.copyWith(isBusy: true, busyMessage: 'جاري حفظ بيانات المندوب...'),
    );
    try {
      await coreRepo.upsertRunner(runner);
      _emitSuccess('تم حفظ بيانات المندوب بنجاح');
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
      _emitSuccess(isActive ? 'تم تفعيل المندوب' : 'تم إيقاف المندوب مؤقتاً');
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
      _emitSuccess('تمت أرشفة المندوب بأمان مع حفظ سجل العهدة');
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
      state.copyWith(isBusy: true, busyMessage: 'جاري تحديث عهدة المندوب...'),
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
      _emitSuccess(
        isAdvanceToRunner
            ? 'تم تسليم العهدة النقدية للمندوب بنجاح'
            : 'تم استرداد مبلغ العهدة من المندوب بنجاح',
      );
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
      state.copyWith(isBusy: true, busyMessage: 'جاري صرف أتعاب المندوب...'),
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
      _emitSuccess('تم صرف أتعاب المندوب وتوثيق القيد بنجاح');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  // =======================================================
  // 5. إدارة المنتجات + الأمانة + فحص الصلاحية المتدرجة TTL
  // =======================================================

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
      _emitSuccess('تم حفظ المنتج وتحديث أفضل سعر ومورد تلقائياً');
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
      state.copyWith(isBusy: true, busyMessage: 'جاري ربط المورد بالمنتج...'),
    );
    try {
      await coreRepo.mergeSupplierOfferIntoProduct(
        productId: productId,
        offer: offer,
        config: state.config,
      );
      _emitSuccess('تمت إضافة / تحديث عرض المورد داخل بطاقة المنتج بنجاح');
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
      state.copyWith(isBusy: true, busyMessage: 'جاري تحديث حالة الأمانة...'),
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
        isConsignment
            ? 'تم تسجيل بضاعة الأمانة وتفعيل الشحن الفوري بنجاح'
            : 'تم إلغاء وضع الأمانة وإعادة المنتج للطلب من المورد',
      );
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<void> toggleProductFreeze(String productId, bool isFrozen) async {
    try {
      await coreRepo.toggleProductFreeze(productId, isFrozen);
      _emitSuccess(
        isFrozen ? 'تم تجميد المنتج مؤقتاً' : 'تم إعادة تنشيط المنتج في المتجر',
      );
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> archiveProduct(String productId) async {
    try {
      await coreRepo.archiveProduct(productId);
      _emitSuccess('تمت أرشفة المنتج بنجاح');
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> runTtlSweep() async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري فحص صلاحية الكتالوجات المتدرجة (TTL)...',
      ),
    );
    try {
      final result = await coreRepo.runTtlSweep(config: state.config);
      _emitSuccess(
        'تم فحص ${result.scannedProducts} منتج — تجميد ${result.newlyFrozenProducts} منتج منتهي الصلاحية',
      );
    } catch (e) {
      _emitError(e);
    }
  }

  // =======================================================
  // 6. خط إنتاج الكتالوجات بالذكاء الاصطناعي (Staging Inbox)
  // =======================================================

  Future<void> uploadCatalogBatch({
    required List<File> imageFiles,
    required OnDemandSupplierModel supplier,
    String rawCaption = '',
  }) async {
    if (imageFiles.isEmpty) return;

    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري استخراج الأسماء والأسعار بالذكاء الاصطناعي...',
        batchCurrent: 0,
        batchTotal: imageFiles.length,
      ),
    );

    try {
      final created = await aiService.processCatalogImagesBatch(
        imageFiles: imageFiles,
        supplier: supplier,
        rawCaption: rawCaption,
        onProgress: (current, total) {
          _safeEmit(
            state.copyWith(
              isBusy: true,
              busyMessage:
              'جاري تحليل صورة $current من $total بالذكاء الاصطناعي...',
              batchCurrent: current,
              batchTotal: total,
            ),
          );
        },
      );
      _emitSuccess(
        'تم تحليل وإضافة ${created.length} منتج لصندوق المراجعة السريعة',
      );
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> updateStagingDraft(OnDemandStagingItemModel item) async {
    try {
      await aiService.updateStagingDraft(item);
    } catch (e) {
      _emitError(e);
    }
  }

  Future<String?> generateAiDescription(String productName) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري كتابة الوصف بالذكاء الاصطناعي...'),
    );
    try {
      final desc =
      await aiService.generateDescriptionViaExistingFunction(productName);
      _safeEmit(state.copyWith(isBusy: false, busyMessage: ''));
      return desc;
    } catch (e) {
      _emitError(e);
      return null;
    }
  }

  Future<List<GoogleImageCandidate>> searchGoogleImages(String query) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري جلب الصور النظيفة من جوجل...'),
    );
    try {
      final images =
      await aiService.searchGoogleImagesViaExistingFunction(query);
      _safeEmit(state.copyWith(isBusy: false, busyMessage: ''));
      return images;
    } catch (e) {
      _emitError(e);
      return const [];
    }
  }

  Future<bool> approveStagingAsNew(
      OnDemandStagingItemModel item, {
        bool autoGenerateDescription = true,
      }) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري اعتماد ونشر المنتج في المتجر...',
      ),
    );
    try {
      await aiService.approveStagingItemAsNewProduct(
        item: item,
        config: state.config,
        autoGenerateDescriptionIfEmpty: autoGenerateDescription,
      );
      _emitSuccess('تم نشر المنتج "${item.selectedName}" في المتجر بنجاح');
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
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: 'جاري دمج المورد داخل بطاقة المنتج...',
      ),
    );
    try {
      await aiService.mergeStagingItemIntoExistingProduct(
        item: item,
        targetProductId: targetProductId,
        config: state.config,
      );
      _emitSuccess('تم دمج العرض كمورد بديل وتحديث أفضل سعر تلقائياً');
      return true;
    } catch (e) {
      _emitError(e);
      return false;
    }
  }

  Future<void> rejectStagingItem(String stagingId, {String? notes}) async {
    try {
      await aiService.rejectStagingItem(stagingId, notes: notes);
      _emitSuccess('تم رفض وحذف العنصر من طابور المراجعة');
    } catch (e) {
      _emitError(e);
    }
  }

  // =======================================================
  // 7. الأوردرات + أتمتة بوت التليجرام للمورد والمندوب + بوابة QC
  // =======================================================

  Future<OnDemandOrderModel?> createOrderAndDispatch({
    required String userId,
    required List<OnDemandJsonMap> rawCartItems,
    required OnDemandJsonMap shippingAddress,
    required String paymentMethod,
    double discountAmount = 0.0,
    double shippingExpense = 0.0,
    String parentCartOrderId = '',
    String notes = '',
  }) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري إنشاء أوردر التوريد...'),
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
        notes: notes,
      );

      // إرسال تلقائي لبوت تيليجرام المورد لو ليس أمانة فورية
      bool botSent = false;
      if (!order.isConsignmentInstant) {
        botSent = await aiService.dispatchOrderToSupplierBot(order.id);
      }

      _emitSuccess(
        order.isConsignmentInstant
            ? 'تم تأكيد أوردر الأمانة ${order.displayCode} فوراً للتجهيز'
            : (botSent
            ? 'تم إنشاء ${order.displayCode} وإرساله تلقائياً لبوت المورد'
            : 'تم إنشاء ${order.displayCode} — جاهز للإرسال للمورد'),
      );
      return order;
    } catch (e) {
      _emitError(e);
      return null;
    }
  }

  Future<void> confirmOrderBySupplier({
    required String orderId,
    required String supplierId,
    double? updatedTotalWholesaleCost,
    String confirmedBy = 'admin',
  }) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري تأكيد الحجز وإسناد المندوب...'),
    );
    try {
      await ordersRepo.confirmOrderBySupplier(
        orderId: orderId,
        supplierId: supplierId,
        updatedTotalWholesaleCost: updatedTotalWholesaleCost,
        confirmedBy: confirmedBy,
      );

      // إشعار تلقائي لبوت المندوب لو مُسند للأوردر
      final runnerNotified = await aiService.dispatchOrderToRunnerBot(orderId);
      _emitSuccess(
        runnerNotified
            ? 'تم تأكيد الحجز وإرسال مهمة الاستلام لبوت المندوب تلقائياً'
            : 'تم تأكيد الحجز وتسجيل المستحق المعلق للمورد بنجاح',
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
        busyMessage: 'جاري فحص الموردين البدلاء وصمام أمان الهامش...',
      ),
    );
    try {
      final outcome = await ordersRepo.handleSupplierUnavailableOrTimeout(
        orderId: orderId,
        failedSupplierId: failedSupplierId,
        isTimeout: isTimeout,
      );

      if (outcome.escalatedToBackup) {
        final botSent = await aiService.dispatchOrderToSupplierBot(orderId);
        _emitSuccess(
          botSent
              ? 'تم التصعيد تلقائياً للمورد البديل (${outcome.newSupplierName}) وإبلاغه عبر البوت'
              : 'تم التصعيد تلقائياً للمورد البديل (${outcome.newSupplierName})',
        );
      } else if (outcome.marginGuardrailBlocked) {
        _emitSuccess(
          'أوقف صمام أمان الهامش التحويل التلقائي لأن سعر البديل يقلل الربح عن الحد الأدنى — يرجى المراجعة',
        );
      } else {
        _emitSuccess(
          'نفد المنتج لدى الموردين — تم تجهيز ${outcome.smartRescueSuggestions.length} بديل ذكي لعرضه على العميل',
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
      state.copyWith(isBusy: true, busyMessage: 'جاري إسناد المندوب وإرسال المهمة...'),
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
        notified
            ? 'تم إسناد ${runner.name} وإرسال المهمة له على تيليجرام تلقائياً'
            : 'تم إسناد ${runner.name} للأوردر بنجاح',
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
      state.copyWith(isBusy: true, busyMessage: 'جاري توثيق الاستلام وتسوية العهدة...'),
    );
    try {
      await ordersRepo.markPickedUpFromSupplier(
        orderId: orderId,
        runnerPaidSupplierCash: runnerPaidSupplierCash,
        createdBy: 'admin',
      );
      _emitSuccess(
        runnerPaidSupplierCash
            ? 'تم الاستلام وخصم الجملة من عهدة المندوب وتصفية مستحق المورد'
            : 'تم تأكيد استلام المنتج من المورد — جاهز لصورة التوثيق والتغليف',
      );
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
        busyMessage: 'جاري رفع صورة توثيق الجودة (QC) وتأكيد الشحن...',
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
      _emitSuccess('تم توثيق صورة التغليف وشحن الأوردر وإثبات أتعاب المندوب');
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
        busyMessage: 'جاري إتمام التسليم وإثبات صافي الربح...',
      ),
    );
    try {
      await ordersRepo.markOrderDelivered(orderId: orderId, createdBy: 'admin');
      _emitSuccess(
        'تم التسليم بنجاح — تم تحويل مستحق المورد وإثبات الربح وتحديث مختبر 80/20',
      );
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> cancelOrReturnOrder({
    required String orderId,
    required bool isReturn,
    required String reason,
    bool refundCashToRunnerCustody = false,
  }) async {
    _safeEmit(
      state.copyWith(
        isBusy: true,
        busyMessage: isReturn
            ? 'جاري تسجيل المرتجع والقيود العكسية...'
            : 'جاري إلغاء الأوردر والقيود العكسية...',
      ),
    );
    try {
      await ordersRepo.cancelOrReturnOrder(
        orderId: orderId,
        isReturn: isReturn,
        reason: reason,
        refundCashToRunnerCustody: refundCashToRunnerCustody,
        createdBy: 'admin',
      );
      _emitSuccess(
        isReturn
            ? 'تم تسجيل المرتجع وعكس جميع القيود المحاسبية بدقة'
            : 'تم إلغاء الأوردر وعكس القيود المعلقة بنجاح',
      );
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> sendSupplierBotPing(String orderId) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري إرسال التنبيه لبوت المورد...'),
    );
    try {
      final sent = await aiService.dispatchOrderToSupplierBot(orderId);
      if (sent) {
        _emitSuccess('تم إرسال طلب الحجز لبوت المورد على تيليجرام بنجاح');
      } else {
        _emitError('المورد غير مربوط بتيليجرام — استخدم زر واتساب والرابط السحري');
      }
    } catch (e) {
      _emitError(e);
    }
  }

  Future<void> sendRunnerBotPing(String orderId) async {
    _safeEmit(
      state.copyWith(isBusy: true, busyMessage: 'جاري إرسال المهمة لبوت المندوب...'),
    );
    try {
      final sent = await aiService.dispatchOrderToRunnerBot(orderId);
      if (sent) {
        _emitSuccess('تم إرسال مهمة الاستلام والتغليف لبوت المندوب بنجاح');
      } else {
        _emitError('المندوب غير مربوط بتيليجرام حالياً');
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