import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_order_model.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_state.dart';
import 'package:ecommerce_core_app/features/on_demand/ui/on_demand_orders_screen.dart';
import 'package:ecommerce_core_app/features/on_demand/ui/on_demand_products_screen.dart';
import 'package:ecommerce_core_app/features/on_demand/ui/on_demand_runners_screen.dart';
import 'package:ecommerce_core_app/features/on_demand/ui/on_demand_settings_screen.dart';
import 'package:ecommerce_core_app/features/on_demand/ui/on_demand_staging_inbox_screen.dart';
import 'package:ecommerce_core_app/features/on_demand/ui/on_demand_suppliers_screen.dart';

class OnDemandHubScreen extends StatefulWidget {
  const OnDemandHubScreen({super.key});

  @override
  State<OnDemandHubScreen> createState() => _OnDemandHubScreenState();
}

class _OnDemandHubScreenState extends State<OnDemandHubScreen> {
  late final OnDemandCubit _cubit;

  @override
  void initState() {
    super.initState();
    _cubit = OnDemandCubit()..startWatching();
  }

  @override
  void dispose() {
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<OnDemandCubit>.value(
      value: _cubit,
      child: const _OnDemandHubView(),
    );
  }
}

class _OnDemandHubView extends StatefulWidget {
  const _OnDemandHubView();

  @override
  State<_OnDemandHubView> createState() => _OnDemandHubViewState();
}

class _OnDemandHubViewState extends State<_OnDemandHubView> {
  int _lastHandledNonce = -1;

  @override
  void initState() {
    super.initState();
    _lastHandledNonce = context.read<OnDemandCubit>().state.feedbackNonce;
  }

  Future<void> _pickProfitRange(
      BuildContext context,
      OnDemandState state,
      ) async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime(2035, 12, 31),
      initialDateRange: DateTimeRange(
        start: state.profitStartDate,
        end: state.profitEndDate,
      ),
    );
    if (picked != null && context.mounted) {
      context
          .read<OnDemandCubit>()
          .setProfitDateRange(picked.start, picked.end);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: BlocConsumer<OnDemandCubit, OnDemandState>(
        listener: (context, state) {
          if (state.feedbackNonce != _lastHandledNonce) {
            _lastHandledNonce = state.feedbackNonce;
            if (ModalRoute.of(context)?.isCurrent != true) return;

            final cubit = context.read<OnDemandCubit>();
            final String? err = state.errorMessage;
            final String? okMsg = state.successMessage;

            if (err != null && err.isNotEmpty) {
              cubit.clearFeedback();
              OnDemandUI.showStatusDialog(
                context: context,
                title: isArabic ? 'تنبيه' : 'Notice',
                message: err,
                isError: true,
              );
            } else if (okMsg != null && okMsg.isNotEmpty) {
              cubit.clearFeedback();
              OnDemandUI.showStatusDialog(
                context: context,
                title: isArabic ? 'تم بنجاح' : 'Success',
                message: okMsg,
              );
            }
          }
        },
        builder: (context, state) {
          final cubit = context.read<OnDemandCubit>();
          final p = state.profitSummary;
          final periodLabel =
              '${OnDemandUI.formatDate(context, state.profitStartDate)} - ${OnDemandUI.formatDate(context, state.profitEndDate)}';

          final queuedBatchCount = state.orders
              .where((o) => o.status == OnDemandOrderStatus.pending)
              .length;
          final clientConfirmCount = state.orders
              .where((o) =>
          o.status == OnDemandOrderStatus.supplierConfirmed &&
              !o.executionLocked)
              .length;

          return Scaffold(
            backgroundColor: OnDemandUI.navyBg,
            appBar: OnDemandUI.buildAppBar(
              context,
              title: context.tr(
                'إدارة التوريد عند الطلب (On-Demand)',
                'On-Demand Operations Hub',
              ),
              extraActions: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: InkWell(
                    onTap: () => OnDemandUI.pushSlideUp(
                      context,
                      BlocProvider.value(
                        value: cubit,
                        child: const OnDemandSettingsScreen(),
                      ),
                    ),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: OnDemandUI.cardPetrol,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: OnDemandUI.brandOrange.withValues(alpha: 0.6),
                        ),
                      ),
                      child: const Icon(
                        Icons.settings_rounded,
                        color: OnDemandUI.brandOrange,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            body: state.isInitialLoading &&
                state.orders.isEmpty &&
                state.suppliers.isEmpty
                ? const Center(
              child: CircularProgressIndicator(
                color: OnDemandUI.brandOrange,
              ),
            )
                : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!state.config.isModuleEnabled) ...[
                    _buildPausedBanner(context),
                    const SizedBox(height: 14),
                  ],

                  // 1. بطاقة ملخص أرباح التوريد (Master P&L) مع فلتر التاريخ
                  _buildProfitPnlCard(
                    context: context,
                    periodLabel: periodLabel,
                    state: state,
                    onPickRange: () => _pickProfitRange(context, state),
                  ),
                  const SizedBox(height: 16),

                  // 2. تنبيهات الحجر الصحي والأمانة والـ SLA وتأكيد العميل
                  if (state.quarantineCount > 0 ||
                      state.rescueNeededOrdersCount > 0 ||
                      clientConfirmCount > 0 ||
                      state.consignmentAlertProducts.isNotEmpty) ...[
                    _buildUrgentAlertsCard(
                      context,
                      state,
                      clientConfirmCount,
                    ),
                    const SizedBox(height: 16),
                  ],

                  // 3. بطاقات التشغيل السريع للموديول
                  _buildModuleGrid(
                    context,
                    cubit,
                    state,
                    queuedBatchCount,
                    clientConfirmCount,
                  ),
                  const SizedBox(height: 16),

                  // 4. ملخص أرصدة الموردين والمناديب
                  _buildFinancialBalancesCard(context, state),
                  const SizedBox(height: 14),

                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: () => OnDemandUI.pushSlideUp(
                        context,
                        BlocProvider.value(
                          value: cubit,
                          child: const OnDemandSettingsScreen(),
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: OnDemandUI.brandOrange,
                        side: BorderSide(
                          color: OnDemandUI.brandOrange
                              .withValues(alpha: 0.7),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.tune_rounded),
                      label: Text(
                        context.tr(
                          'إعدادات التسعير والـ TTL والبوتات (صفر ثوابت)',
                          'Pricing, TTL & Bot Settings',
                        ),
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    context.tr(
                      'المبيعات المُسلمة: ${OnDemandUI.formatMoney(context, p.totalSales)} • الجملة: ${OnDemandUI.formatMoney(context, p.totalWholesaleCost)} • مصاريف: ${OnDemandUI.formatMoney(context, odRoundMoney(p.totalRunnerExpenses + p.totalShippingExpenses + p.totalOtherExpenses))}',
                      'Delivered Sales: ${OnDemandUI.formatMoney(context, p.totalSales)} • Cost: ${OnDemandUI.formatMoney(context, p.totalWholesaleCost)}',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: Colors.white54,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPausedBanner(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: OnDemandUI.dangerRed.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: OnDemandUI.dangerRed),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.pause_circle_filled_rounded,
            color: OnDemandUI.dangerRed,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.tr(
                'مفتاح الإيقاف العام مفعل حالياً — قسم التوريد متوقف مؤقتاً عن استقبال أوردرات جديدة',
                'Kill Switch is ON — new on-demand orders are paused',
              ),
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfitPnlCard({
    required BuildContext context,
    required String periodLabel,
    required OnDemandState state,
    required VoidCallback onPickRange,
  }) {
    final bool isArabic = context.isArabicRead;
    final p = state.profitSummary;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [OnDemandUI.petrolLight, OnDemandUI.cardPetrol],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: OnDemandUI.brandOrange.withValues(alpha: 0.7),
          width: 1.4,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isArabic
                      ? 'صافي أرباح التوريد (Master P&L)'
                      : 'On-Demand Net Profit',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              InkWell(
                onTap: onPickRange,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: OnDemandUI.navyBg.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: OnDemandUI.brandOrange.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.date_range_rounded,
                        color: OnDemandUI.brandOrange,
                        size: 16,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        periodLabel,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            OnDemandUI.formatMoney(context, p.netProfit),
            style: TextStyle(
              fontFamily: OnDemandUI.fontFamily,
              color: p.netProfit >= 0
                  ? OnDemandUI.successGreen
                  : OnDemandUI.dangerRed,
              fontSize: 26,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _miniMetric(
                  label: isArabic ? 'أوردرات مُسلمة' : 'Delivered',
                  value: context.fmtNum(p.deliveredOrdersCount),
                  color: OnDemandUI.successGreen,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _miniMetric(
                  label: isArabic ? 'قيد التنفيذ' : 'Active',
                  value: context.fmtNum(p.activeOrdersCount),
                  color: OnDemandUI.brandOrange,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _miniMetric(
                  label: isArabic ? 'مرتجعات' : 'Returns',
                  value: context.fmtNum(p.returnedOrdersCount),
                  color: OnDemandUI.dangerRed,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniMetric({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: OnDemandUI.navyBg.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: OnDemandUI.borderPetrol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: OnDemandUI.fontFamily,
              color: Colors.white60,
              fontSize: 10.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontFamily: OnDemandUI.fontFamily,
              color: color,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUrgentAlertsCard(
      BuildContext context,
      OnDemandState state,
      int clientConfirmCount,
      ) {
    final bool isArabic = context.isArabicRead;
    final alertLines = <String>[];
    if (clientConfirmCount > 0) {
      alertLines.add(
        isArabic
            ? '• ${context.fmtNum(clientConfirmCount)} أوردر أكده المورد وبانتظار موافقة العميل والتنفيذ'
            : '• $clientConfirmCount supplier-confirmed orders awaiting client confirmation',
      );
    }
    if (state.quarantineCount > 0) {
      alertLines.add(
        isArabic
            ? '• ${context.fmtNum(state.quarantineCount)} عنصر محجوز في الحجر الصحي بسبب تغير سعر شاذ'
            : '• ${state.quarantineCount} items in price-anomaly quarantine',
      );
    }
    if (state.rescueNeededOrdersCount > 0) {
      alertLines.add(
        isArabic
            ? '• ${context.fmtNum(state.rescueNeededOrdersCount)} أوردر يحتاج بديل ذكي أو مراجعة مورد'
            : '• ${state.rescueNeededOrdersCount} orders need smart rescue',
      );
    }
    if (state.consignmentAlertProducts.isNotEmpty) {
      alertLines.add(
        isArabic
            ? '• ${context.fmtNum(state.consignmentAlertProducts.length)} منتج أمانة اقترب من حد الـ 30 يوم للمراجعة'
            : '• ${state.consignmentAlertProducts.length} consignment items nearing 30-day review',
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OnDemandUI.cardPetrol,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: OnDemandUI.warningAmber.withValues(alpha: 0.75),
          width: 1.3,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.notification_important_rounded,
                color: OnDemandUI.warningAmber,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                isArabic ? 'تنبيهات تشغيلية تحتاج انتباهك' : 'Operational Alerts',
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  color: OnDemandUI.warningAmber,
                  fontSize: 13.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final line in alertLines) ...[
            Text(
              line,
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white,
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildModuleGrid(
      BuildContext context,
      OnDemandCubit cubit,
      OnDemandState state,
      int queuedBatchCount,
      int clientConfirmCount,
      ) {
    final bool isArabic = context.isArabicRead;
    final badgeVal = state.rescueNeededOrdersCount > 0
        ? state.rescueNeededOrdersCount
        : clientConfirmCount;

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      childAspectRatio: 1.28,
      children: [
        _hubTile(
          context: context,
          title: isArabic ? 'أوردرات التوريد' : 'Orders & QC',
          subtitle: isArabic
              ? 'دفعات: ${context.fmtNum(queuedBatchCount)} • انتظار: ${context.fmtNum(state.awaitingSupplierOrdersCount)}'
              : 'Batches: $queuedBatchCount • Pending: ${state.awaitingSupplierOrdersCount}',
          icon: Icons.local_shipping_rounded,
          accent: OnDemandUI.brandOrange,
          badgeText: badgeVal > 0 ? context.fmtNum(badgeVal) : null,
          onTap: () => OnDemandUI.pushSlideUp(
            context,
            BlocProvider.value(
              value: cubit,
              child: const OnDemandOrdersScreen(),
            ),
          ),
        ),
        _hubTile(
          context: context,
          title: isArabic ? 'الاستيراد بالـ AI' : 'AI Staging',
          subtitle: isArabic
              ? 'للمراجعة: ${context.fmtNum(state.pendingStagingCount)}'
              : 'Pending: ${state.pendingStagingCount}',
          icon: Icons.auto_awesome_motion_rounded,
          accent: OnDemandUI.infoCyan,
          badgeText: state.quarantineCount > 0
              ? context.fmtNum(state.quarantineCount)
              : null,
          onTap: () => OnDemandUI.pushSlideUp(
            context,
            BlocProvider.value(
              value: cubit,
              child: const OnDemandStagingInboxScreen(),
            ),
          ),
        ),
        _hubTile(
          context: context,
          title: isArabic ? 'كتالوج وأمانة' : 'Catalog & Lab',
          subtitle: isArabic
              ? 'نشط: ${context.fmtNum(state.activeProductsCount)} • مجمد: ${context.fmtNum(state.frozenProductsCount)}'
              : 'Active: ${state.activeProductsCount}',
          icon: Icons.inventory_2_rounded,
          accent: OnDemandUI.successGreen,
          badgeText: state.graduationCandidateProducts.isNotEmpty
              ? context.fmtNum(state.graduationCandidateProducts.length)
              : null,
          onTap: () => OnDemandUI.pushSlideUp(
            context,
            BlocProvider.value(
              value: cubit,
              child: const OnDemandProductsScreen(),
            ),
          ),
        ),
        _hubTile(
          context: context,
          title: isArabic ? 'الموردون والمناديب' : 'Suppliers & Runners',
          subtitle: isArabic
              ? 'موردين: ${context.fmtNum(state.activeSuppliersCount)} • مناديب: ${context.fmtNum(state.activeRunnersCount)}'
              : 'Sup: ${state.activeSuppliersCount} • Run: ${state.activeRunnersCount}',
          icon: Icons.hub_rounded,
          accent: OnDemandUI.warningAmber,
          onTap: () async {
            final choice = await OnDemandUI.showOptionPickerModal<String>(
              context: context,
              title: isArabic ? 'اختر القسم' : 'Select Section',
              options: [
                OnDemandPickerOption(
                  value: 'suppliers',
                  label: isArabic
                      ? 'موردو التوريد وكشف الحساب'
                      : 'On-Demand Suppliers',
                  icon: Icons.storefront_rounded,
                ),
                OnDemandPickerOption(
                  value: 'runners',
                  label: isArabic
                      ? 'مناديب التجميع والعهدة والأتعاب'
                      : 'Pickup & QC Runners',
                  icon: Icons.delivery_dining_rounded,
                ),
              ],
            );
            if (choice == 'suppliers' && context.mounted) {
              OnDemandUI.pushSlideUp(
                context,
                BlocProvider.value(
                  value: cubit,
                  child: const OnDemandSuppliersScreen(),
                ),
              );
            } else if (choice == 'runners' && context.mounted) {
              OnDemandUI.pushSlideUp(
                context,
                BlocProvider.value(
                  value: cubit,
                  child: const OnDemandRunnersScreen(),
                ),
              );
            }
          },
        ),
      ],
    );
  }

  Widget _hubTile({
    required BuildContext context,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accent,
    required VoidCallback onTap,
    String? badgeText,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: OnDemandUI.cardPetrol,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: OnDemandUI.borderPetrol, width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: accent, size: 22),
                ),
                if (badgeText != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: OnDemandUI.dangerRed,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badgeText,
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white60,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFinancialBalancesCard(
      BuildContext context,
      OnDemandState state,
      ) {
    final bool isArabic = context.isArabicRead;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OnDemandUI.cardPetrol,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: OnDemandUI.borderPetrol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isArabic
                ? 'أرصدة الموردين والمناديب الحالية'
                : 'Suppliers & Runners Balances',
            style: const TextStyle(
              fontFamily: OnDemandUI.fontFamily,
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _miniMetric(
                  label: isArabic ? 'موردين معلق' : 'Sup Pending',
                  value: OnDemandUI.formatMoney(
                    context,
                    state.totalSuppliersPendingBalance,
                  ),
                  color: OnDemandUI.warningAmber,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _miniMetric(
                  label: isArabic ? 'موردين واجب السداد' : 'Sup Payable',
                  value: OnDemandUI.formatMoney(
                    context,
                    state.totalSuppliersPayableBalance,
                  ),
                  color: OnDemandUI.brandOrange,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _miniMetric(
                  label: isArabic ? 'عهد المناديب' : 'Run Custody',
                  value: OnDemandUI.formatMoney(
                    context,
                    state.totalRunnersCustodyBalance,
                  ),
                  color: OnDemandUI.infoCyan,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _miniMetric(
                  label: isArabic ? 'أتعاب مناديب' : 'Run Fees',
                  value: OnDemandUI.formatMoney(
                    context,
                    state.totalRunnersUnpaidFees,
                  ),
                  color: OnDemandUI.successGreen,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}