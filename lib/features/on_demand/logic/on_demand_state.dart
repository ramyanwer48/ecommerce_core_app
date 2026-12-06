import 'package:equatable/equatable.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_config_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_ledger_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_order_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_product_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_runner_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_staging_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_supplier_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/repos/on_demand_orders_ledger_repo.dart';
import 'package:ecommerce_core_app/features/on_demand/services/on_demand_ai_pipeline_service.dart';

class OnDemandState extends Equatable {
  final OnDemandConfigModel config;
  final List<OnDemandSupplierModel> suppliers;
  final List<OnDemandRunnerModel> runners;
  final List<OnDemandProductModel> products;
  final List<OnDemandStagingItemModel> stagingItems;
  final List<OnDemandOrderModel> orders;
  final List<OnDemandLedgerModel> ledgerEntries;

  /// ملخص أرباح التوريد للفترة المختارة (Master P&L)
  final OnDemandProfitSummary profitSummary;
  final DateTime profitStartDate;
  final DateTime profitEndDate;

  /// حالات التحميل والتقدم للعمليات الثقيلة (مثل الرفع الجماعي بالـ AI)
  final bool isInitialLoading;
  final bool isBusy;
  final String busyMessage;
  final int batchCurrent;
  final int batchTotal;

  /// تقرير آخر دفعة رفع (لعرض الصور المكررة المتخطّاة وإمكانية استيراد أي منها يدوياً)
  final CatalogBatchSummary? lastBatchSummary;

  /// رسائل التنبيه اللحظية للـ BlocListener
  final String? successMessage;
  final String? errorMessage;
  final int feedbackNonce;

  const OnDemandState({
    required this.config,
    this.suppliers = const [],
    this.runners = const [],
    this.products = const [],
    this.stagingItems = const [],
    this.orders = const [],
    this.ledgerEntries = const [],
    this.profitSummary = const OnDemandProfitSummary(),
    required this.profitStartDate,
    required this.profitEndDate,
    this.isInitialLoading = true,
    this.isBusy = false,
    this.busyMessage = '',
    this.batchCurrent = 0,
    this.batchTotal = 0,
    this.lastBatchSummary,
    this.successMessage,
    this.errorMessage,
    this.feedbackNonce = 0,
  });

  factory OnDemandState.initial() {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    return OnDemandState(
      config: OnDemandConfigModel.defaults(),
      profitStartDate: monthStart,
      profitEndDate: now,
    );
  }

  // =======================================================
  // عدّادات ومؤشرات حيّة للوحة القيادة والشارات (Badges)
  // =======================================================

  int get activeSuppliersCount =>
      suppliers.where((s) => s.isActive && !s.isArchived).length;

  int get activeRunnersCount =>
      runners.where((r) => r.isActive && !r.isArchived).length;

  int get activeProductsCount =>
      products.where((p) => p.isActive && !p.isArchived && !p.isFrozen).length;

  int get frozenProductsCount =>
      products.where((p) => p.isFrozen && !p.isArchived).length;

  List<OnDemandStagingItemModel> get pendingStagingItems =>
      stagingItems.where((i) => i.status == StagingStatus.pending).toList();

  int get pendingStagingCount => pendingStagingItems.length;

  int get quarantineCount => pendingStagingItems
      .where((i) => i.type == StagingItemType.quarantinePriceAnomaly)
      .length;

  /// إجمالي المطابقات والتكرارات (مورد بديل + تحديث نفس المورد + مكرر داخل الصندوق)
  int get duplicateCandidatesCount => pendingStagingItems
      .where((i) => i.hasDuplicateMatch || i.isInboxDuplicate)
      .length;

  int get backupSupplierCandidatesCount =>
      pendingStagingItems.where((i) => i.isBackupSupplierCandidate).length;

  int get sameSupplierUpdatesCount =>
      pendingStagingItems.where((i) => i.isSameSupplierUpdate).length;

  int get inboxDuplicatesCount =>
      pendingStagingItems.where((i) => i.isInboxDuplicate).length;

  int get awaitingSupplierOrdersCount => orders
      .where(
        (o) =>
    o.status == OnDemandOrderStatus.awaitingSupplier ||
        o.status == OnDemandOrderStatus.escalatedToBackup,
  )
      .length;

  int get expiredSlaOrdersCount =>
      orders.where((o) => o.isSlaExpired).length;

  int get rescueNeededOrdersCount => orders
      .where((o) => o.status == OnDemandOrderStatus.rescueNeeded)
      .length;

  int get activeRunnerOrdersCount => orders
      .where(
        (o) =>
    o.status == OnDemandOrderStatus.supplierConfirmed ||
        o.status == OnDemandOrderStatus.runnerAssigned ||
        o.status == OnDemandOrderStatus.pickedUpFromSupplier ||
        o.status == OnDemandOrderStatus.qcVerified,
  )
      .length;

  // =======================================================
  // الإجماليات المالية الدقيقة (موردين + مناديب)
  // =======================================================

  double get totalSuppliersPendingBalance => odRoundMoney(
    suppliers.fold(0.0, (sum, s) => sum + s.pendingBalance),
  );

  double get totalSuppliersPayableBalance => odRoundMoney(
    suppliers.fold(0.0, (sum, s) => sum + s.payableBalance),
  );

  double get totalRunnersCustodyBalance => odRoundMoney(
    runners.fold(0.0, (sum, r) => sum + r.custodyBalance),
  );

  double get totalRunnersUnpaidFees => odRoundMoney(
    runners.fold(0.0, (sum, r) => sum + r.unpaidFeesBalance),
  );

  // =======================================================
  // تنبيهات بضاعة الأمانة + مرشحي مختبر السوق 80/20
  // =======================================================

  List<OnDemandProductModel> get consignmentAlertProducts {
    final now = DateTime.now();
    return products
        .where(
          (p) =>
      !p.isArchived &&
          p.supplierOffers.any(
                (o) => o.needsConsignmentReview(
              config.consignmentAlertDays,
              now: now,
            ),
          ),
    )
        .toList();
  }

  List<OnDemandProductModel> get graduationCandidateProducts {
    final list = products
        .where((p) => !p.isArchived && p.meetsGraduationCriteria(config))
        .toList();
    list.sort(
          (a, b) => b.totalNetProfitGenerated.compareTo(a.totalNetProfitGenerated),
    );
    return list;
  }

  OnDemandState copyWith({
    OnDemandConfigModel? config,
    List<OnDemandSupplierModel>? suppliers,
    List<OnDemandRunnerModel>? runners,
    List<OnDemandProductModel>? products,
    List<OnDemandStagingItemModel>? stagingItems,
    List<OnDemandOrderModel>? orders,
    List<OnDemandLedgerModel>? ledgerEntries,
    OnDemandProfitSummary? profitSummary,
    DateTime? profitStartDate,
    DateTime? profitEndDate,
    bool? isInitialLoading,
    bool? isBusy,
    String? busyMessage,
    int? batchCurrent,
    int? batchTotal,
    CatalogBatchSummary? lastBatchSummary,
    bool clearLastBatchSummary = false,
    String? successMessage,
    String? errorMessage,
    bool clearFeedback = false,
    int? feedbackNonce,
  }) {
    return OnDemandState(
      config: config ?? this.config,
      suppliers: suppliers ?? this.suppliers,
      runners: runners ?? this.runners,
      products: products ?? this.products,
      stagingItems: stagingItems ?? this.stagingItems,
      orders: orders ?? this.orders,
      ledgerEntries: ledgerEntries ?? this.ledgerEntries,
      profitSummary: profitSummary ?? this.profitSummary,
      profitStartDate: profitStartDate ?? this.profitStartDate,
      profitEndDate: profitEndDate ?? this.profitEndDate,
      isInitialLoading: isInitialLoading ?? this.isInitialLoading,
      isBusy: isBusy ?? this.isBusy,
      busyMessage: busyMessage ?? this.busyMessage,
      batchCurrent: batchCurrent ?? this.batchCurrent,
      batchTotal: batchTotal ?? this.batchTotal,
      lastBatchSummary: clearLastBatchSummary
          ? null
          : (lastBatchSummary ?? this.lastBatchSummary),
      successMessage:
      clearFeedback ? null : (successMessage ?? this.successMessage),
      errorMessage: clearFeedback ? null : (errorMessage ?? this.errorMessage),
      feedbackNonce: feedbackNonce ?? this.feedbackNonce,
    );
  }

  @override
  List<Object?> get props => [
    config,
    suppliers,
    runners,
    products,
    stagingItems,
    orders,
    ledgerEntries,
    profitSummary,
    profitStartDate,
    profitEndDate,
    isInitialLoading,
    isBusy,
    busyMessage,
    batchCurrent,
    batchTotal,
    lastBatchSummary,
    successMessage,
    errorMessage,
    feedbackNonce,
  ];
}