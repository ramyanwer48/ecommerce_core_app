import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';
import 'package:ecommerce_core_app/features/admin/data/repos/admin_returns_repo.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_order_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_product_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_runner_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_supplier_model.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_state.dart';

typedef OdOrderJsonMap = Map<String, dynamic>;
typedef OdOrderList = List<OnDemandOrderModel>;

class OnDemandOrdersScreen extends StatefulWidget {
  const OnDemandOrdersScreen({super.key});

  @override
  State<OnDemandOrdersScreen> createState() => _OnDemandOrdersScreenState();
}

class _OnDemandOrdersScreenState extends State<OnDemandOrdersScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _searchController = TextEditingController();

  String _searchQuery = '';
  String _statusFilter =
      'all'; // all | queued_batch | pending_supplier | client_confirm | rescue | runner_flow | delivered | closed
  int _lastHandledNonce = -1;

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  @override
  void initState() {
    super.initState();
    _lastHandledNonce = context.read<OnDemandCubit>().state.feedbackNonce;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _cleanNum(double value) {
    return odRoundMoney(value)
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'\.00$'), '');
  }

  double _readRunnerCustodyFromDoc(OdOrderJsonMap data) {
    return odParseDouble(
      data['custodyBalance'] ??
          data['cashCustodyBalance'] ??
          data['currentCustody'] ??
          0.0,
    );
  }

  void _disposeControllersSafe(List<TextEditingController> controllers) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in controllers) {
        try {
          controller.dispose();
        } catch (_) {}
      }
    });
  }

  /// Modal قرار الأدمن عند تغيّر سعر المورد أثناء التنفيذ
  Future<void> _openSupplierPriceChangeModal(
      OnDemandOrderModel order, {
        double? prefilledNewWholesale,
      }) async {
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();
    final double minGuardrail = cubit.state.config.minMarginGuardrailEgp;

    final TextEditingController newWholesaleCtrl = TextEditingController(
      text: _cleanNum(prefilledNewWholesale ?? order.totalWholesaleCost),
    );
    final TextEditingController newSellingCtrl = TextEditingController(
      text: _cleanNum(order.totalSellingAmount),
    );
    final TextEditingController noteCtrl = TextEditingController();

    // absorb_margin | pass_to_customer | escalate_backup
    String decision = 'absorb_margin';
    bool isSaving = false;

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic
          ? 'قرار تغيّر سعر المورد — ${order.displayCode}'
          : 'Supplier Price Change — ${order.displayCode}',
      maxHeightFactor: 0.90,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final double enteredWholesale =
            odParseDouble(newWholesaleCtrl.text);
            final double effectiveWholesale = enteredWholesale > 0
                ? enteredWholesale
                : order.totalWholesaleCost;
            final double diffWholesale =
            odRoundMoney(effectiveWholesale - order.totalWholesaleCost);

            final double enteredSelling = odParseDouble(newSellingCtrl.text);
            final double effectiveSelling = decision == 'pass_to_customer' &&
                enteredSelling > 0
                ? enteredSelling
                : order.totalSellingAmount;

            final double projectedNetProfit = odRoundMoney(
              effectiveSelling -
                  effectiveWholesale -
                  order.runnerExpense -
                  order.shippingExpense,
            );
            final bool isMarginDanger = projectedNetProfit < minGuardrail;
            final bool isLoss = projectedNetProfit <= 0;

            Widget decisionTile({
              required String value,
              required String titleAr,
              required String titleEn,
              required String subAr,
              required String subEn,
              required IconData icon,
            }) {
              final bool active = decision == value;
              return InkWell(
                onTap: isSaving
                    ? null
                    : () => setModalState(() => decision = value),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: active
                        ? OnDemandUI.brandOrange.withValues(alpha: 0.16)
                        : OnDemandUI.cardPetrol,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: active
                          ? OnDemandUI.brandOrange
                          : OnDemandUI.borderPetrol,
                      width: active ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        icon,
                        color: active
                            ? OnDemandUI.brandOrange
                            : Colors.white70,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isArabic ? titleAr : titleEn,
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              isArabic ? subAr : subEn,
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white60,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        active
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: active
                            ? OnDemandUI.brandOrange
                            : Colors.white54,
                        size: 19,
                      ),
                    ],
                  ),
                ),
              );
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: OnDemandUI.navyBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: OnDemandUI.borderPetrol),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isArabic
                            ? 'المورد: ${order.activeSupplierName}'
                            : 'Supplier: ${order.activeSupplierName}',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isArabic
                            ? 'الجملة الأصلية: ${OnDemandUI.formatMoney(context, order.totalWholesaleCost)} • البيع الحالي: ${OnDemandUI.formatMoney(context, order.totalSellingAmount)}'
                            : 'Original Cost: ${OnDemandUI.formatMoney(context, order.totalWholesaleCost)} • Sell: ${OnDemandUI.formatMoney(context, order.totalSellingAmount)}',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white70,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newWholesaleCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [_decimalFormatter],
                  onChanged: (_) => setModalState(() {}),
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandOrange,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic
                        ? 'سعر الجملة الجديد للمورد (ج.م) *'
                        : 'New Supplier Wholesale Total (EGP) *',
                    prefixIcon: Icons.price_change_rounded,
                  ),
                ),
                const SizedBox(height: 8),

                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (isLoss
                        ? OnDemandUI.dangerRed
                        : (isMarginDanger
                        ? OnDemandUI.warningAmber
                        : OnDemandUI.successGreen))
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: isLoss
                          ? OnDemandUI.dangerRed
                          : (isMarginDanger
                          ? OnDemandUI.warningAmber
                          : OnDemandUI.successGreen),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isArabic
                            ? 'فرق الجملة: ${diffWholesale >= 0 ? '+' : ''}${OnDemandUI.formatMoney(context, diffWholesale)} • صافي الربح المتوقع: ${OnDemandUI.formatMoney(context, projectedNetProfit)}'
                            : 'Cost Diff: ${diffWholesale >= 0 ? '+' : ''}${OnDemandUI.formatMoney(context, diffWholesale)} • Projected Net: ${OnDemandUI.formatMoney(context, projectedNetProfit)}',
                        style: TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: isLoss
                              ? OnDemandUI.dangerRed
                              : (isMarginDanger
                              ? OnDemandUI.warningAmber
                              : OnDemandUI.successGreen),
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (isMarginDanger) ...[
                        const SizedBox(height: 3),
                        Text(
                          isArabic
                              ? 'تحذير: صافي الربح أقل من صمام الأمان (${OnDemandUI.formatMoney(context, minGuardrail)}).'
                              : 'Warning: Net profit is below margin guardrail (${OnDemandUI.formatMoney(context, minGuardrail)}).',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: Colors.white,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                decisionTile(
                  value: 'absorb_margin',
                  titleAr: '1) امتصاص الفرق وتثبيت سعر العميل',
                  titleEn: '1) Absorb Difference & Keep Client Price',
                  subAr: 'تحديث الجملة والربح الصافي بدون إزعاج العميل',
                  subEn: 'Update cost & net profit while keeping client price',
                  icon: Icons.shield_outlined,
                ),
                decisionTile(
                  value: 'pass_to_customer',
                  titleAr: '2) تعديل سعر البيع وإبلاغ العميل عبر واتساب',
                  titleEn: '2) Update Client Price & Notify on WhatsApp',
                  subAr: 'تحديث سعر البيع النهائي والتواصل مع العميل للموافقة',
                  subEn: 'Adjust final selling price and confirm with client',
                  icon: Icons.chat_rounded,
                ),
                decisionTile(
                  value: 'escalate_backup',
                  titleAr: '3) رفض السعر والتحويل لمورد بديل',
                  titleEn: '3) Reject Price & Escalate to Backup Supplier',
                  subAr: 'رفض زيادة المورد الحالي والبحث عن مورد بديل',
                  subEn: 'Reject current supplier hike and escalate',
                  icon: Icons.alt_route_rounded,
                ),

                if (decision == 'pass_to_customer') ...[
                  const SizedBox(height: 6),
                  TextField(
                    controller: newSellingCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [_decimalFormatter],
                    onChanged: (_) => setModalState(() {}),
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: OnDemandUI.successGreen,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: OnDemandUI.fieldDecoration(
                      isArabic
                          ? 'سعر البيع الجديد للعميل (ج.م) *'
                          : 'New Customer Selling Price (EGP) *',
                      prefixIcon: Icons.sell_rounded,
                    ),
                  ),
                ],

                const SizedBox(height: 8),
                TextField(
                  controller: noteCtrl,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                    fontSize: 12.5,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic
                        ? 'ملاحظة سبب تغيّر السعر (اختياري)'
                        : 'Price change reason (optional)',
                    prefixIcon: Icons.note_alt_outlined,
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: isSaving
                        ? null
                        : () async {
                      if (decision == 'escalate_backup') {
                        setModalState(() => isSaving = true);
                        await cubit.escalateOrMarkUnavailable(
                          orderId: order.id,
                          failedSupplierId: order.activeSupplierId,
                        );
                        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                        return;
                      }

                      if (enteredWholesale <= 0) {
                        await OnDemandUI.showStatusDialog(
                          context: sheetCtx,
                          title: isArabic ? 'تنبيه' : 'Notice',
                          message: isArabic
                              ? 'أدخل سعر الجملة الجديد بشكل صحيح'
                              : 'Enter a valid new wholesale total',
                          isError: true,
                        );
                        return;
                      }

                      if (decision == 'pass_to_customer' &&
                          enteredSelling <= 0) {
                        await OnDemandUI.showStatusDialog(
                          context: sheetCtx,
                          title: isArabic ? 'تنبيه' : 'Notice',
                          message: isArabic
                              ? 'أدخل سعر البيع الجديد للعميل'
                              : 'Enter a valid new selling price',
                          isError: true,
                        );
                        return;
                      }

                      setModalState(() => isSaving = true);
                      try {
                        final Timestamp nowTs = Timestamp.now();
                        final WriteBatch batch = _firestore.batch();
                        final DocumentReference orderRef = _firestore
                            .collection('on_demand_orders')
                            .doc(order.id);

                        batch.update(orderRef, {
                          'previousWholesaleCost':
                          order.totalWholesaleCost,
                          'totalWholesaleCost':
                          odRoundMoney(effectiveWholesale),
                          'totalSellingAmount':
                          odRoundMoney(effectiveSelling),
                          'netProfit': projectedNetProfit,
                          'supplierPriceChangedDuringExecution': true,
                          'supplierPriceChangeDecision': decision,
                          'supplierPriceChangeDiff': diffWholesale,
                          'supplierPriceChangeNote': noteCtrl.text.trim(),
                          'supplierPriceChangedBy':
                          _auth.currentUser?.email ?? 'admin',
                          'supplierPriceChangedAt': nowTs,
                          if (decision == 'pass_to_customer')
                            'executionLocked': false,
                          'updatedAt': nowTs,
                        });

                        final DocumentReference odLedgerRef = _firestore
                            .collection('on_demand_ledger')
                            .doc();
                        batch.set(odLedgerRef, {
                          'id': odLedgerRef.id,
                          'orderId': order.id,
                          'orderCode': order.displayCode,
                          'supplierId': order.activeSupplierId,
                          'supplierName': order.activeSupplierName,
                          'type': 'supplier_price_adjustment',
                          'decision': decision,
                          'oldWholesaleCost': order.totalWholesaleCost,
                          'newWholesaleCost':
                          odRoundMoney(effectiveWholesale),
                          'oldSellingAmount': order.totalSellingAmount,
                          'newSellingAmount':
                          odRoundMoney(effectiveSelling),
                          'amount': diffWholesale,
                          'note': noteCtrl.text.trim(),
                          'createdAt': nowTs,
                        });

                        await batch.commit();

                        if (sheetCtx.mounted) {
                          Navigator.of(sheetCtx).pop();
                        }

                        if (decision == 'pass_to_customer' && mounted) {
                          await cubit.openCustomerConfirmWhatsApp(order);
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          setModalState(() => isSaving = false);
                          await OnDemandUI.showStatusDialog(
                            context: ctx,
                            title: isArabic ? 'خطأ' : 'Error',
                            message: e.toString(),
                            isError: true,
                          );
                        }
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: isSaving
                        ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: OnDemandUI.navyBg,
                      ),
                    )
                        : const Icon(Icons.gavel_rounded),
                    label: Text(
                      isArabic
                          ? 'اعتماد قرار تغيّر السعر'
                          : 'Apply Price Decision',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    _disposeControllersSafe([newWholesaleCtrl, newSellingCtrl, noteCtrl]);
  }

  /// Modal تتبع وصرف وتسوية عهدة المناديب في أوردرات التوريد
  Future<void> _openRunnersCustodyModal(OnDemandState state) async {
    final bool isArabic = context.isArabicRead;
    final List<OnDemandRunnerModel> activeRunners =
    state.runners.where((r) => !r.isArchived).toList();

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic
          ? 'تتبع عهدة المناديب (التوريد)'
          : 'Runners Custody Tracker',
      maxHeightFactor: 0.86,
      builder: (modalCtx) {
        if (activeRunners.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              isArabic
                  ? 'لا يوجد مناديب مسجلون حالياً'
                  : 'No runners registered yet',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                color: Colors.white70,
              ),
            ),
          );
        }

        return StreamBuilder<QuerySnapshot>(
          stream: _firestore.collection('on_demand_runners').snapshots(),
          builder: (context, runnerSnap) {
            final Map<String, double> custodyByRunnerId = {};
            if (runnerSnap.hasData) {
              for (final doc in runnerSnap.data!.docs) {
                final Object? raw = doc.data();
                if (raw is Map) {
                  custodyByRunnerId[doc.id] =
                      _readRunnerCustodyFromDoc(OdOrderJsonMap.from(raw));
                }
              }
            }

            double totalCustodyAllRunners = 0.0;
            for (final runner in activeRunners) {
              totalCustodyAllRunners = odRoundMoney(
                totalCustodyAllRunners + (custodyByRunnerId[runner.id] ?? 0.0),
              );
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: OnDemandUI.navyBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: OnDemandUI.brandOrange,
                      width: 1.3,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isArabic
                            ? 'إجمالي عهد المناديب الحالية:'
                            : 'Total Runners Custody:',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white70,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        OnDemandUI.formatMoney(context, totalCustodyAllRunners),
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandOrange,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ...activeRunners.map((runner) {
                  final double liveCustody = custodyByRunnerId[runner.id] ?? 0.0;
                  final OdOrderList runnerActiveOrders = state.orders
                      .where(
                        (o) =>
                    o.assignedRunnerId == runner.id &&
                        o.status != OnDemandOrderStatus.delivered &&
                        o.status != OnDemandOrderStatus.cancelled &&
                        o.status != OnDemandOrderStatus.returned,
                  )
                      .toList();

                  final double cashPaidInActive = runnerActiveOrders.fold<double>(
                    0.0,
                        (sum, o) => o.runnerPaidSupplierCash
                        ? odRoundMoney(sum + o.totalWholesaleCost)
                        : sum,
                  );
                  final double pendingFees = runnerActiveOrders.fold<double>(
                    0.0,
                        (sum, o) => odRoundMoney(sum + o.runnerExpense),
                  );

                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: OnDemandUI.cardPetrol,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: OnDemandUI.borderPetrol),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                runner.name,
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            Text(
                              OnDemandUI.formatMoney(context, liveCustody),
                              style: TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: liveCustody >= 0
                                    ? OnDemandUI.brandOrange
                                    : OnDemandUI.dangerRed,
                                fontSize: 14.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isArabic
                              ? 'أوردرات جارية: ${context.fmtNum(runnerActiveOrders.length)} • دفع كاش للموردين: ${OnDemandUI.formatMoney(context, cashPaidInActive)} • أتعاب مشاوير: ${OnDemandUI.formatMoney(context, pendingFees)}'
                              : 'Active: ${runnerActiveOrders.length} • Cash paid: ${OnDemandUI.formatMoney(context, cashPaidInActive)} • Fees: ${OnDemandUI.formatMoney(context, pendingFees)}',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: Colors.white70,
                            fontSize: 11.5,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () => _openRunnerCustodyActionModal(
                                  hostContext: modalCtx,
                                  runner: runner,
                                  isIssueAdvance: true,
                                  currentCustody: liveCustody,
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: OnDemandUI.brandOrange,
                                  foregroundColor: OnDemandUI.navyBg,
                                  padding:
                                  const EdgeInsets.symmetric(vertical: 8),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: const Icon(Icons.add_card_rounded, size: 16),
                                label: Text(
                                  isArabic ? 'صرف عهدة' : 'Issue Cash',
                                  style: const TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: liveCustody <= 0
                                    ? null
                                    : () => _openRunnerCustodyActionModal(
                                  hostContext: modalCtx,
                                  runner: runner,
                                  isIssueAdvance: false,
                                  currentCustody: liveCustody,
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: OnDemandUI.successGreen,
                                  side: const BorderSide(
                                    color: OnDemandUI.borderPetrol,
                                  ),
                                  padding:
                                  const EdgeInsets.symmetric(vertical: 8),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.assignment_returned_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  isArabic ? 'تسوية / توريد' : 'Settle Back',
                                  style: const TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
              ],
            );
          },
        );
      },
    );
  }

  /// Modal صرف عهدة نقدية لمندوب أو توريدها راجع للخزينة (قيد مزدوج متوازن)
  Future<void> _openRunnerCustodyActionModal({
    required BuildContext hostContext,
    required OnDemandRunnerModel runner,
    required bool isIssueAdvance,
    required double currentCustody,
  }) async {
    final bool isArabic = context.isArabicRead;
    final TextEditingController amountCtrl = TextEditingController(
      text: !isIssueAdvance && currentCustody > 0
          ? _cleanNum(currentCustody)
          : '',
    );
    final TextEditingController noteCtrl = TextEditingController();
    String treasuryKey = 'cash_drawer';
    bool isSaving = false;

    await OnDemandUI.showDarkModal<void>(
      context: hostContext,
      title: isIssueAdvance
          ? (isArabic
          ? 'صرف عهدة للمندوب — ${runner.name}'
          : 'Issue Custody — ${runner.name}')
          : (isArabic
          ? 'تسوية وتوريد عهدة — ${runner.name}'
          : 'Settle Custody — ${runner.name}'),
      maxHeightFactor: 0.72,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final String treasuryLabel = treasuryKey == 'bank_instapay'
                ? 'حساب إنستا باي / البنك'
                : (treasuryKey == 'e_wallet'
                ? 'المحفظة الإلكترونية'
                : 'الخزينة (كاش)');

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [_decimalFormatter],
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandOrange,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'المبلغ (ج.م) *' : 'Amount (EGP) *',
                    prefixIcon: Icons.payments_rounded,
                  ),
                ),
                const SizedBox(height: 10),
                OnDemandUI.buildModalSelectorField(
                  label: isIssueAdvance
                      ? (isArabic ? 'الصرف من خزينة' : 'Source Treasury')
                      : (isArabic ? 'التوريد إلى خزينة' : 'Target Treasury'),
                  valueText: treasuryLabel,
                  icon: Icons.account_balance_wallet_rounded,
                  onTap: () async {
                    final String? picked =
                    await OnDemandUI.showOptionPickerModal<String>(
                      context: sheetCtx,
                      title: isArabic ? 'اختر الخزينة' : 'Select Treasury',
                      selectedValue: treasuryKey,
                      options: [
                        OnDemandPickerOption(
                          value: 'cash_drawer',
                          label: isArabic ? 'كاش الدرج' : 'Cash Drawer',
                          icon: Icons.payments_outlined,
                        ),
                        OnDemandPickerOption(
                          value: 'bank_instapay',
                          label: isArabic ? 'بنك / إنستا باي' : 'Bank/InstaPay',
                          icon: Icons.account_balance_rounded,
                        ),
                        OnDemandPickerOption(
                          value: 'e_wallet',
                          label: isArabic ? 'محفظة إلكترونية' : 'E-Wallet',
                          icon: Icons.account_balance_wallet_outlined,
                        ),
                      ],
                    );
                    if (picked != null && ctx.mounted) {
                      setModalState(() => treasuryKey = picked);
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'ملاحظة (اختياري)' : 'Note (optional)',
                    prefixIcon: Icons.note_outlined,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: isSaving
                        ? null
                        : () async {
                      final double amount =
                      odRoundMoney(odParseDouble(amountCtrl.text));
                      if (amount <= 0) return;

                      setModalState(() => isSaving = true);
                      try {
                        final Timestamp nowTs = Timestamp.now();
                        final DocumentReference runnerRef = _firestore
                            .collection('on_demand_runners')
                            .doc(runner.id);

                        await _firestore.runTransaction((tx) async {
                          final DocumentSnapshot rSnap =
                          await tx.get(runnerRef);
                          final double delta =
                          isIssueAdvance ? amount : -amount;

                          if (rSnap.exists) {
                            tx.update(runnerRef, {
                              'custodyBalance':
                              FieldValue.increment(delta),
                              'updatedAt': nowTs,
                            });
                          } else {
                            tx.set(
                              runnerRef,
                              {
                                'custodyBalance': delta,
                                'updatedAt': nowTs,
                              },
                              SetOptions(merge: true),
                            );
                          }

                          final DocumentReference ledgerRef = _firestore
                              .collection('ledger_entries')
                              .doc();
                          final String desc = isIssueAdvance
                              ? 'صرف عهدة نقدية للمندوب (${runner.name})${noteCtrl.text.trim().isNotEmpty ? ' — ${noteCtrl.text.trim()}' : ''}'
                              : 'تسوية وتوريد عهدة من المندوب (${runner.name}) إلى $treasuryLabel${noteCtrl.text.trim().isNotEmpty ? ' — ${noteCtrl.text.trim()}' : ''}';

                          tx.set(ledgerRef, {
                            'id': ledgerRef.id,
                            'date': nowTs,
                            'timestamp': nowTs,
                            'type': isIssueAdvance
                                ? 'runner_custody_advance'
                                : 'runner_custody_settlement',
                            'transactionType': isIssueAdvance
                                ? 'runner_custody_advance'
                                : 'runner_custody_settlement',
                            'sourceTrack': 'on_demand',
                            'treasuryAccount': treasuryKey,
                            'counterpartyTreasury': 'runner_custody',
                            'runnerId': runner.id,
                            'runnerName': runner.name,
                            'amount': amount,
                            'totalDebit': amount,
                            'totalCredit': amount,
                            'description': desc,
                            'entries': isIssueAdvance
                                ? [
                              {
                                'account': 'عهدة المندوب: ${runner.name}',
                                'debit': amount,
                                'credit': 0.0,
                              },
                              {
                                'account': treasuryLabel,
                                'debit': 0.0,
                                'credit': amount,
                              },
                            ]
                                : [
                              {
                                'account': treasuryLabel,
                                'debit': amount,
                                'credit': 0.0,
                              },
                              {
                                'account': 'عهدة المندوب: ${runner.name}',
                                'debit': 0.0,
                                'credit': amount,
                              },
                            ],
                          });

                          final DocumentReference odLedgerRef = _firestore
                              .collection('on_demand_ledger')
                              .doc();
                          tx.set(odLedgerRef, {
                            'id': odLedgerRef.id,
                            'runnerId': runner.id,
                            'runnerName': runner.name,
                            'type': isIssueAdvance
                                ? 'runner_custody_advance'
                                : 'runner_custody_settlement',
                            'amount': amount,
                            'treasuryAccount': treasuryKey,
                            'description': desc,
                            'createdAt': nowTs,
                          });
                        });

                        if (sheetCtx.mounted) {
                          Navigator.of(sheetCtx).pop();
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          setModalState(() => isSaving = false);
                          await OnDemandUI.showStatusDialog(
                            context: ctx,
                            title: isArabic ? 'خطأ' : 'Error',
                            message: e.toString(),
                            isError: true,
                          );
                        }
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isIssueAdvance
                          ? OnDemandUI.brandOrange
                          : OnDemandUI.successGreen,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.check_circle_rounded),
                    label: Text(
                      isIssueAdvance
                          ? (isArabic ? 'تأكيد صرف العهدة' : 'Confirm Issue')
                          : (isArabic ? 'تأكيد التوريد للخزينة' : 'Confirm Settle'),
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    _disposeControllersSafe([amountCtrl, noteCtrl]);
  }

  /// نافذة إنشاء أوردر توريد سريع (لاختبار الدورة الكاملة أو الحجز المباشر)
  Future<void> _openCreateOrderModal() async {
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();
    final List<OnDemandProductModel> orderableProducts = cubit.state.products
        .where((p) => !p.isArchived && p.isOrderable(cubit.state.config))
        .toList();

    if (orderableProducts.isEmpty) {
      await OnDemandUI.showStatusDialog(
        context: context,
        title: isArabic ? 'تنبيه' : 'Notice',
        message: isArabic
            ? 'لا توجد منتجات متاحة للطلب حالياً في كتالوج التوريد'
            : 'No orderable on-demand products available right now',
        isError: true,
      );
      return;
    }

    OnDemandProductModel selectedProduct = orderableProducts.first;
    final TextEditingController qtyCtrl = TextEditingController(text: '1');
    final TextEditingController customerNameCtrl = TextEditingController();
    final TextEditingController customerPhoneCtrl = TextEditingController();
    final TextEditingController customerAddressCtrl = TextEditingController();
    final TextEditingController shippingExpCtrl =
    TextEditingController(text: '0');
    String paymentMethod =
    isArabic ? 'الدفع عند الاستلام' : 'Cash on Delivery';
    bool forceUrgent = false;

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic ? 'إنشاء أوردر توريد جديد' : 'Create On-Demand Order',
      maxHeightFactor: 0.92,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final best = selectedProduct.bestOffer(cubit.state.config);
            final double unitSell =
            selectedProduct.effectiveSellingPrice(cubit.state.config);

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OnDemandUI.buildModalSelectorField(
                  label: isArabic ? 'اختر المنتج' : 'Select Product',
                  valueText: selectedProduct.name,
                  subtitle: best != null
                      ? (isArabic
                      ? 'البيع: ${OnDemandUI.formatMoney(context, unitSell)} • المورد: ${best.supplierName}'
                      : 'Sell: $unitSell EGP • Supplier: ${best.supplierName}')
                      : null,
                  icon: Icons.inventory_2_outlined,
                  onTap: () async {
                    final OnDemandProductModel? picked = await OnDemandUI
                        .showOptionPickerModal<OnDemandProductModel>(
                      context: sheetCtx,
                      title: isArabic ? 'اختر المنتج' : 'Select Product',
                      selectedValue: selectedProduct,
                      options: orderableProducts
                          .map(
                            (p) => OnDemandPickerOption(
                          value: p,
                          label: p.name,
                          subtitle: OnDemandUI.formatMoney(
                            context,
                            p.effectiveSellingPrice(cubit.state.config),
                          ),
                          icon: Icons.devices_other_rounded,
                        ),
                      )
                          .toList(),
                    );
                    if (picked != null) {
                      setModalState(() => selectedProduct = picked);
                    }
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: qtyCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandOrange,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'الكمية *' : 'Qty *',
                          prefixIcon: Icons.numbers_rounded,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: shippingExpCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [_decimalFormatter],
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'تكلفة شحن (اختياري)' : 'Shipping (opt)',
                          prefixIcon: Icons.local_shipping_outlined,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: customerNameCtrl,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'اسم العميل *' : 'Customer Name *',
                    prefixIcon: Icons.person_outline_rounded,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: customerPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'رقم هاتف العميل' : 'Customer Phone',
                    prefixIcon: Icons.phone_rounded,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: customerAddressCtrl,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'عنوان التوصيل' : 'Delivery Address',
                    prefixIcon: Icons.location_on_outlined,
                  ),
                ),
                const SizedBox(height: 10),
                OnDemandUI.buildModalSelectorField(
                  label: isArabic ? 'طريقة الدفع' : 'Payment Method',
                  valueText: paymentMethod,
                  icon: Icons.payments_rounded,
                  onTap: () async {
                    final List<String> methods = isArabic
                        ? [
                      'الدفع عند الاستلام',
                      'إنستا باي',
                      'محفظة إلكترونية',
                      'تحويل بنكي',
                    ]
                        : [
                      'Cash on Delivery',
                      'InstaPay',
                      'E-Wallet',
                      'Bank Transfer',
                    ];
                    final String? picked =
                    await OnDemandUI.showOptionPickerModal<String>(
                      context: sheetCtx,
                      title: isArabic ? 'طريقة الدفع' : 'Payment Method',
                      selectedValue: paymentMethod,
                      options: methods
                          .map(
                            (m) => OnDemandPickerOption(
                          value: m,
                          label: m,
                          icon: Icons.check_circle_outline_rounded,
                        ),
                      )
                          .toList(),
                    );
                    if (picked != null) {
                      setModalState(() => paymentMethod = picked);
                    }
                  },
                ),
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: OnDemandUI.cardPetrol,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: OnDemandUI.borderPetrol),
                  ),
                  child: SwitchListTile(
                    dense: true,
                    title: Text(
                      isArabic
                          ? 'استعلام فوري عاجل (تجاوز طابور الدفعة)'
                          : 'Urgent Instant Inquiry (Bypass Batch)',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    value: forceUrgent,
                    activeThumbColor: OnDemandUI.brandOrange,
                    activeTrackColor:
                    OnDemandUI.brandOrange.withValues(alpha: 0.35),
                    onChanged: (v) => setModalState(() => forceUrgent = v),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final int qty = odParseInt(qtyCtrl.text, defaultValue: 1)
                          .clamp(1, 999);
                      final String cName =
                      customerNameCtrl.text.trim().isNotEmpty
                          ? customerNameCtrl.text.trim()
                          : (isArabic ? 'عميل مباشر' : 'Walk-in Customer');
                      final double lineTotal = odRoundMoney(unitSell * qty);

                      final created = await cubit.createOrderAndDispatch(
                        userId: 'admin_direct',
                        rawCartItems: [
                          {
                            'productId': selectedProduct.id,
                            'name': selectedProduct.name,
                            'quantity': qty,
                            'price': unitSell,
                          },
                        ],
                        shippingAddress: {
                          'fullName': cName,
                          'phone': customerPhoneCtrl.text.trim(),
                          'address': customerAddressCtrl.text.trim(),
                        },
                        paymentMethod: paymentMethod,
                        discountAmount: 0.0,
                        shippingExpense: odParseDouble(shippingExpCtrl.text),
                        forceUrgentInquiry: forceUrgent,
                        notes: isArabic
                            ? 'إجمالي متوقع: $lineTotal ج.م'
                            : 'Expected total: $lineTotal EGP',
                      );

                      if (created != null && sheetCtx.mounted) {
                        Navigator.of(sheetCtx).pop();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.send_rounded),
                    label: Text(
                      isArabic
                          ? 'إنشاء الطلب (طابور الدفعة / عاجل)'
                          : 'Create Order (Batch / Urgent)',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    _disposeControllersSafe([
      qtyCtrl,
      customerNameCtrl,
      customerPhoneCtrl,
      customerAddressCtrl,
      shippingExpCtrl,
    ]);
  }

  /// نافذة الرد السريع على دفعة كاملة لمورد واحد (Bulk Batch Response)
  Future<void> _openBatchQuickResponseModal({
    required OnDemandSupplierModel? supplier,
    required String supplierId,
    required String supplierName,
    required OdOrderList batchOrders,
  }) async {
    if (batchOrders.isEmpty) return;
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();

    final Map<String, bool> availabilityByOrder = {
      for (final o in batchOrders) o.id: true,
    };
    final Map<String, TextEditingController> costControllers = {
      for (final o in batchOrders)
        o.id: TextEditingController(text: _cleanNum(o.totalWholesaleCost)),
    };

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic
          ? 'تسجيل ردود الدفعة — $supplierName'
          : 'Batch Response — $supplierName',
      maxHeightFactor: 0.88,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isArabic
                      ? 'حدّد المتاح أو غير المتاح لكل طلب في الدفعة وعدّل الجملة إن تغيرت — ثم اعتمد الكل بضغطة واحدة.'
                      : 'Mark available/unavailable per order and apply all responses at once.',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white60,
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 12),
                ...batchOrders.map((ord) {
                  final bool isAvail = availabilityByOrder[ord.id] ?? true;
                  final String itemsText = ord.items
                      .map((i) => '${i.productName} ×${i.quantity}')
                      .join(' • ');
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: OnDemandUI.cardPetrol,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isAvail
                            ? OnDemandUI.successGreen.withValues(alpha: 0.65)
                            : OnDemandUI.dangerRed.withValues(alpha: 0.65),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${ord.displayCode} • ${ord.customerName}',
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            InkWell(
                              onTap: () => setModalState(
                                    () => availabilityByOrder[ord.id] = !isAvail,
                              ),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: (isAvail
                                      ? OnDemandUI.successGreen
                                      : OnDemandUI.dangerRed)
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  isAvail
                                      ? (isArabic ? 'متاح ✅' : 'Available ✅')
                                      : (isArabic
                                      ? 'غير متاح / بديل ❌'
                                      : 'Unavailable ❌'),
                                  style: TextStyle(
                                    fontFamily: OnDemandUI.fontFamily,
                                    color: isAvail
                                        ? OnDemandUI.successGreen
                                        : OnDemandUI.dangerRed,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          itemsText,
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: Colors.white70,
                            fontSize: 11.5,
                          ),
                        ),
                        if (isAvail) ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: costControllers[ord.id],
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [_decimalFormatter],
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: OnDemandUI.brandOrange,
                              fontWeight: FontWeight.bold,
                            ),
                            decoration: OnDemandUI.fieldDecoration(
                              isArabic
                                  ? 'إجمالي الجملة الفعلي (ج.م)'
                                  : 'Actual Wholesale Total (EGP)',
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 12),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final List<BatchOrderResponseDecision> decisions =
                      batchOrders.map((ord) {
                        final bool ok = availabilityByOrder[ord.id] ?? true;
                        final double rawCost =
                        odParseDouble(costControllers[ord.id]?.text ?? '');
                        return BatchOrderResponseDecision(
                          orderId: ord.id,
                          isAvailable: ok,
                          updatedTotalWholesaleCost:
                          ok && rawCost > 0 ? rawCost : null,
                        );
                      }).toList();

                      await cubit.recordBatchResponses(
                        supplierId: supplierId,
                        decisions: decisions,
                      );
                      if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.done_all_rounded),
                    label: Text(
                      isArabic
                          ? 'اعتماد ردود الدفعة (${batchOrders.length})'
                          : 'Apply Batch Responses (${batchOrders.length})',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    _disposeControllersSafe(costControllers.values.toList());
  }

  /// نافذة تسجيل رد المورد على طلب واحد (مع كشف تغيّر السعر وفتح قرار الأدمن تلقائياً إن زاد السعر)
  Future<void> _openConfirmSupplierModal(OnDemandOrderModel order) async {
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();
    final TextEditingController wholesaleCtrl = TextEditingController(
      text: _cleanNum(order.totalWholesaleCost),
    );
    double? escalatedNewCost;

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic
          ? 'تسجيل رد المورد — ${order.displayCode}'
          : 'Record Supplier Reply — ${order.displayCode}',
      maxHeightFactor: 0.68,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final double entered = odParseDouble(wholesaleCtrl.text);
            final bool priceIncreased = entered > 0 &&
                (entered - order.totalWholesaleCost) > 0.5;

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isArabic
                      ? 'المورد: ${order.activeSupplierName}\nسيُثبّت التوفر والسعر هنا، ثم نرسل للعميل عبر واتساب ليؤكد قبل التنفيذ وصرف المندوب.'
                      : 'Supplier: ${order.activeSupplierName}\nRecords availability & price before customer WhatsApp confirmation.',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white70,
                    fontSize: 12.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: wholesaleCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [_decimalFormatter],
                  onChanged: (_) => setModalState(() {}),
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandOrange,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic
                        ? 'إجمالي سعر الجملة المعتمد (ج.م)'
                        : 'Confirmed Wholesale Total (EGP)',
                    prefixIcon: Icons.price_check_rounded,
                  ),
                ),
                if (priceIncreased) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: OnDemandUI.warningAmber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: OnDemandUI.warningAmber),
                    ),
                    child: Text(
                      isArabic
                          ? 'تنبيه: سعر المورد زاد بمقدار ${OnDemandUI.formatMoney(context, entered - order.totalWholesaleCost)} — يمكنك فتح نافذة قرار تغيّر السعر لتعديل سعر العميل أو التحويل لمورد بديل.'
                          : 'Alert: Supplier cost increased by ${OnDemandUI.formatMoney(context, entered - order.totalWholesaleCost)}.',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.warningAmber,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (priceIncreased) ...[
                  SizedBox(
                    height: 44,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        escalatedNewCost = entered;
                        Navigator.of(sheetCtx).pop();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: OnDemandUI.brandOrange,
                        side: const BorderSide(color: OnDemandUI.brandOrange),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.gavel_rounded, size: 18),
                      label: Text(
                        isArabic
                            ? 'فتح قرار تغيّر سعر المورد'
                            : 'Open Price Change Decision',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final double val = odParseDouble(wholesaleCtrl.text);
                      await cubit.confirmOrderBySupplier(
                        orderId: order.id,
                        supplierId: order.activeSupplierId,
                        updatedTotalWholesaleCost: val > 0 ? val : null,
                        confirmedBy: 'admin',
                      );
                      if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.successGreen,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.check_circle_rounded),
                    label: Text(
                      isArabic
                          ? 'تأكيد التوفر وإرسال للعميل'
                          : 'Confirm & Queue Client Ping',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    _disposeControllersSafe([wholesaleCtrl]);

    if (escalatedNewCost != null && mounted) {
      await _openSupplierPriceChangeModal(
        order,
        prefilledNewWholesale: escalatedNewCost,
      );
    }
  }

  /// نافذة توثيق عربون جدية العميل (مع صورة الإيصال والرقم المرجعي)
  Future<void> _openVerifyDepositModal(OnDemandOrderModel order) async {
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();

    final TextEditingController amountCtrl = TextEditingController(
      text: order.depositRequiredAmount > 0
          ? _cleanNum(order.depositRequiredAmount)
          : '',
    );
    final TextEditingController refCtrl =
    TextEditingController(text: order.depositReference);
    String channel = 'InstaPay';
    File? receiptFile;

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic
          ? 'توثيق العربون — ${order.displayCode}'
          : 'Verify Deposit — ${order.displayCode}',
      maxHeightFactor: 0.85,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isArabic
                      ? 'العربون المطلوب: ${OnDemandUI.formatMoney(context, order.depositRequiredAmount)} — يُسجّل كالتزام (مبالغ مقدمة) ويُخصم من إجمالي الفاتورة.'
                      : 'Required deposit: ${OnDemandUI.formatMoney(context, order.depositRequiredAmount)} — Recorded as liability.',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white70,
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [_decimalFormatter],
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandOrange,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic
                        ? 'مبلغ العربون المحوّل (ج.م)'
                        : 'Paid Deposit (EGP)',
                    prefixIcon: Icons.payments_rounded,
                  ),
                ),
                const SizedBox(height: 10),
                OnDemandUI.buildModalSelectorField(
                  label: isArabic ? 'وسيلة التحويل' : 'Transfer Channel',
                  valueText: channel,
                  icon: Icons.account_balance_wallet_rounded,
                  onTap: () async {
                    final List<String> channels = [
                      'InstaPay',
                      isArabic ? 'فودافون كاش' : 'Vodafone Cash',
                      isArabic ? 'أورنج كاش' : 'Orange Cash',
                      isArabic ? 'تحويل بنكي' : 'Bank Transfer',
                    ];
                    final String? picked =
                    await OnDemandUI.showOptionPickerModal<String>(
                      context: sheetCtx,
                      title: isArabic ? 'اختر وسيلة التحويل' : 'Channel',
                      selectedValue: channel,
                      options: channels
                          .map(
                            (c) => OnDemandPickerOption(
                          value: c,
                          label: c,
                          icon: Icons.check_circle_outline_rounded,
                        ),
                      )
                          .toList(),
                    );
                    if (picked != null) {
                      setModalState(() => channel = picked);
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: refCtrl,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic
                        ? 'رقم مرجع التحويل / آخر 4 أرقام'
                        : 'Transfer Ref / Last 4 digits',
                    prefixIcon: Icons.receipt_long_rounded,
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final XFile? picked = await _picker.pickImage(
                      source: ImageSource.gallery,
                      imageQuality: 80,
                    );
                    if (picked != null) {
                      setModalState(() => receiptFile = File(picked.path));
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: receiptFile != null
                        ? OnDemandUI.successGreen
                        : OnDemandUI.infoCyan,
                    side: BorderSide(
                      color: receiptFile != null
                          ? OnDemandUI.successGreen
                          : OnDemandUI.borderPetrol,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: Icon(
                    receiptFile != null
                        ? Icons.check_circle_rounded
                        : Icons.upload_rounded,
                    size: 18,
                  ),
                  label: Text(
                    receiptFile != null
                        ? (isArabic
                        ? 'تم اختيار صورة الإيصال ✅'
                        : 'Receipt selected ✅')
                        : (isArabic
                        ? 'إرفاق صورة إيصال التحويل (اختياري)'
                        : 'Attach Receipt Image (Optional)'),
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final double amt = odParseDouble(amountCtrl.text);
                      if (amt <= 0) {
                        await OnDemandUI.showStatusDialog(
                          context: sheetCtx,
                          title: isArabic ? 'تنبيه' : 'Notice',
                          message: isArabic
                              ? 'برجاء إدخال مبلغ العربون أولاً'
                              : 'Enter deposit amount first',
                          isError: true,
                        );
                        return;
                      }
                      final bool ok = await cubit.verifyCustomerDeposit(
                        orderId: order.id,
                        paidAmount: amt,
                        reference: refCtrl.text.trim(),
                        receiptImageFile: receiptFile,
                        paymentChannel: channel,
                      );
                      if (ok && sheetCtx.mounted) {
                        Navigator.of(sheetCtx).pop();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.successGreen,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.verified_rounded),
                    label: Text(
                      isArabic
                          ? 'توثيق العربون وتفعيل التنفيذ'
                          : 'Verify Deposit & Unlock',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    _disposeControllersSafe([amountCtrl, refCtrl]);
  }

  /// نافذة إسناد مندوب التجميع والتغليف
  Future<void> _openAssignRunnerModal(OnDemandOrderModel order) async {
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();
    final List<OnDemandRunnerModel> runners = cubit.state.runners
        .where((r) => r.isActive && !r.isArchived)
        .toList();

    if (runners.isEmpty) {
      await OnDemandUI.showStatusDialog(
        context: context,
        title: isArabic ? 'تنبيه' : 'Notice',
        message: isArabic
            ? 'برجاء إضافة مندوب نشط أولاً من شاشة المناديب'
            : 'Please add an active runner first',
        isError: true,
      );
      return;
    }

    OnDemandRunnerModel selectedRunner = runners.firstWhere(
          (r) => r.id == order.assignedRunnerId,
      orElse: () => runners.first,
    );
    final TextEditingController feeCtrl = TextEditingController(
      text: order.runnerExpense > 0
          ? _cleanNum(order.runnerExpense)
          : _cleanNum(selectedRunner.defaultTaskFeeEgp),
    );

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic
          ? 'إسناد مندوب — ${order.displayCode}'
          : 'Assign Runner — ${order.displayCode}',
      maxHeightFactor: 0.68,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OnDemandUI.buildModalSelectorField(
                  label: isArabic ? 'اختر المندوب' : 'Select Runner',
                  valueText: selectedRunner.name,
                  subtitle: selectedRunner.isTelegramLinked
                      ? (isArabic
                      ? 'مربوط بتيليجرام — سيتم إرسال المهمة تلقائياً'
                      : 'Telegram linked — auto task alert')
                      : null,
                  icon: Icons.delivery_dining_rounded,
                  onTap: () async {
                    final OnDemandRunnerModel? picked = await OnDemandUI
                        .showOptionPickerModal<OnDemandRunnerModel>(
                      context: sheetCtx,
                      title: isArabic ? 'اختر المندوب' : 'Select Runner',
                      selectedValue: selectedRunner,
                      options: runners
                          .map(
                            (r) => OnDemandPickerOption(
                          value: r,
                          label: r.name,
                          subtitle: isArabic
                              ? 'أجر المشوار: ${OnDemandUI.formatMoney(context, r.defaultTaskFeeEgp)}'
                              : 'Fee: ${r.defaultTaskFeeEgp} EGP',
                          icon: Icons.person_pin_circle_rounded,
                        ),
                      )
                          .toList(),
                    );
                    if (picked != null) {
                      setModalState(() {
                        selectedRunner = picked;
                        feeCtrl.text = _cleanNum(picked.defaultTaskFeeEgp);
                      });
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: feeCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [_decimalFormatter],
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.brandOrange,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'أجر التجميع والتغليف (ج.م)' : 'Task Fee (EGP)',
                    prefixIcon: Icons.payments_outlined,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final double fee = odParseDouble(feeCtrl.text);
                      await cubit.assignRunnerAndNotify(
                        orderId: order.id,
                        runner: selectedRunner,
                        customRunnerFee: fee > 0 ? fee : null,
                      );
                      if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.send_rounded),
                    label: Text(
                      isArabic ? 'إسناد وإرسال المهمة' : 'Assign & Notify',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    _disposeControllersSafe([feeCtrl]);
  }

  /// نافذة تأكيد استلام المندوب من المورد + عرض رصيد عهدة المندوب الفعلي قبل الخصم
  Future<void> _openPickupModal(OnDemandOrderModel order) async {
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();
    bool payCashFromCustody = order.assignedRunnerId.isNotEmpty;

    double runnerCurrentCustody = 0.0;
    if (order.assignedRunnerId.isNotEmpty) {
      try {
        final DocumentSnapshot rSnap = await _firestore
            .collection('on_demand_runners')
            .doc(order.assignedRunnerId)
            .get();
        if (rSnap.exists && rSnap.data() is Map) {
          runnerCurrentCustody =
              _readRunnerCustodyFromDoc(OdOrderJsonMap.from(rSnap.data() as Map));
        }
      } catch (_) {}
    }

    if (!mounted) return;

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic
          ? 'تأكيد الاستلام — ${order.displayCode}'
          : 'Confirm Pickup — ${order.displayCode}',
      maxHeightFactor: 0.70,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final double projectedCustodyAfter =
            odRoundMoney(runnerCurrentCustody - order.totalWholesaleCost);
            final bool custodyInsufficient =
                payCashFromCustody && projectedCustodyAfter < 0;

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isArabic
                      ? 'المورد: ${order.activeSupplierName} • قيمة الجملة: ${OnDemandUI.formatMoney(context, order.totalWholesaleCost)}'
                      : 'Supplier: ${order.activeSupplierName} • Cost: ${OnDemandUI.formatMoney(context, order.totalWholesaleCost)}',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (order.assignedRunnerId.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: OnDemandUI.navyBg,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: custodyInsufficient
                            ? OnDemandUI.dangerRed
                            : OnDemandUI.infoCyan,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isArabic
                              ? 'عهدة المندوب (${order.assignedRunnerName}): ${OnDemandUI.formatMoney(context, runnerCurrentCustody)}'
                              : 'Runner Custody (${order.assignedRunnerName}): ${OnDemandUI.formatMoney(context, runnerCurrentCustody)}',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: OnDemandUI.infoCyan,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (payCashFromCustody) ...[
                          const SizedBox(height: 3),
                          Text(
                            isArabic
                                ? 'المتبقي في العهدة بعد الدفع: ${OnDemandUI.formatMoney(context, projectedCustodyAfter)}'
                                : 'Projected Custody After Payment: ${OnDemandUI.formatMoney(context, projectedCustodyAfter)}',
                            style: TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              color: custodyInsufficient
                                  ? OnDemandUI.dangerRed
                                  : OnDemandUI.successGreen,
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: OnDemandUI.cardPetrol,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: OnDemandUI.borderPetrol),
                  ),
                  child: SwitchListTile(
                    dense: true,
                    title: Text(
                      isArabic
                          ? 'المندوب دفع قيمة الجملة كاش من عهدته للمورد'
                          : 'Runner paid supplier cash from custody',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      isArabic
                          ? 'يخصم تلقائياً من عهدة المندوب ويقفل مستحق المورد'
                          : 'Deducts from runner custody & settles supplier',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white60,
                        fontSize: 11,
                      ),
                    ),
                    value: payCashFromCustody,
                    activeThumbColor: OnDemandUI.brandOrange,
                    activeTrackColor:
                    OnDemandUI.brandOrange.withValues(alpha: 0.35),
                    onChanged: (v) =>
                        setModalState(() => payCashFromCustody = v),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      await cubit.markPickedUp(
                        orderId: order.id,
                        runnerPaidSupplierCash: payCashFromCustody,
                      );
                      if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.brandOrange,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.inventory_2_rounded),
                    label: Text(
                      isArabic ? 'تأكيد الاستلام' : 'Confirm Pickup',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// بوابة التوثيق الإجبارية قبل التغليف والشحن (Mandatory QC Photo Gate)
  Future<void> _openMandatoryQcShipModal(OnDemandOrderModel order) async {
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();

    File? capturedPhoto;
    final TextEditingController waybillCtrl =
    TextEditingController(text: order.waybillNumber);
    final TextEditingController companyCtrl = TextEditingController(
      text: order.shippingCompanyName.isNotEmpty
          ? order.shippingCompanyName
          : (isArabic ? 'بوسطة (Bosta)' : 'Bosta'),
    );
    final TextEditingController shippingExpCtrl = TextEditingController(
      text: order.shippingExpense > 0 ? _cleanNum(order.shippingExpense) : '0',
    );

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isArabic
          ? 'بوابة التوثيق الإجبارية (QC) — ${order.displayCode}'
          : 'Mandatory QC Gate — ${order.displayCode}',
      maxHeightFactor: 0.88,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isArabic
                      ? 'إجباري: التقط أو ارفع صورة واضحة للمنتج والتغليف وبوليصة الشحن قبل تأكيد الشحن.'
                      : 'Required: Capture or pick a QC photo of product, packaging & waybill before shipping.',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.warningAmber,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () async {
                    final XFile? shot = await _picker.pickImage(
                      source: ImageSource.camera,
                      imageQuality: 85,
                    );
                    if (shot != null) {
                      setModalState(() => capturedPhoto = File(shot.path));
                    }
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    height: 150,
                    decoration: BoxDecoration(
                      color: OnDemandUI.cardPetrol,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: capturedPhoto != null
                            ? OnDemandUI.successGreen
                            : OnDemandUI.brandOrange,
                        width: 1.4,
                      ),
                    ),
                    child: capturedPhoto != null
                        ? ClipRRect(
                      borderRadius: BorderRadius.circular(13),
                      child: Image.file(
                        capturedPhoto!,
                        fit: BoxFit.cover,
                        width: double.infinity,
                      ),
                    )
                        : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.camera_enhance_rounded,
                          color: OnDemandUI.brandOrange,
                          size: 36,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          isArabic
                              ? 'اضغط لتصوير المنتج والتغليف الآن'
                              : 'Tap to capture QC photo',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: waybillCtrl,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'رقم البوليصة' : 'Waybill #',
                          prefixIcon: Icons.qr_code_rounded,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: companyCtrl,
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                        ),
                        decoration: OnDemandUI.fieldDecoration(
                          isArabic ? 'شركة الشحن' : 'Courier',
                          prefixIcon: Icons.local_shipping_outlined,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: shippingExpCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [_decimalFormatter],
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic ? 'تكلفة الشحن (ج.م)' : 'Shipping Cost (EGP)',
                    prefixIcon: Icons.payments_outlined,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      if (capturedPhoto == null) {
                        await OnDemandUI.showStatusDialog(
                          context: sheetCtx,
                          title:
                          isArabic ? 'بوابة الجودة مغلقة' : 'QC Required',
                          message: isArabic
                              ? 'لا يمكن تأكيد الشحن بدون التقاط صورة التوثيق الإجبارية أولاً'
                              : 'You must capture the QC photo before shipping',
                          isError: true,
                        );
                        return;
                      }

                      final bool ok = await cubit.uploadQcAndShip(
                        orderId: order.id,
                        qcPhotoFile: capturedPhoto!,
                        waybillNumber: waybillCtrl.text.trim(),
                        shippingCompanyName: companyCtrl.text.trim(),
                        shippingExpense: odParseDouble(shippingExpCtrl.text),
                      );
                      if (ok && sheetCtx.mounted) {
                        Navigator.of(sheetCtx).pop();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.successGreen,
                      foregroundColor: OnDemandUI.navyBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.verified_rounded),
                    label: Text(
                      isArabic
                          ? 'اعتماد الصورة وتأكيد الشحن'
                          : 'Verify QC & Ship',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    _disposeControllersSafe([waybillCtrl, companyCtrl, shippingExpCtrl]);
  }

  /// نافذة إلغاء الأوردر أو تسجيل المرتجع (مع خيار تحويل مرتجع التوريد لدفعة مخزون FIFO لو رفضه المورد)
  Future<void> _openCancelOrReturnModal(
      OnDemandOrderModel order, {
        required bool isReturn,
      }) async {
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();
    final TextEditingController reasonCtrl = TextEditingController();
    bool refundCustody = order.runnerPaidSupplierCash;
    bool refundDeposit = order.depositVerified && order.depositPaidAmount > 0;
    bool supplierRejectedConvertToStock = false;

    await OnDemandUI.showDarkModal<void>(
      context: context,
      title: isReturn
          ? (isArabic
          ? 'تسجيل مرتجع — ${order.displayCode}'
          : 'Record Return — ${order.displayCode}')
          : (isArabic
          ? 'إلغاء أوردر — ${order.displayCode}'
          : 'Cancel Order — ${order.displayCode}'),
      maxHeightFactor: 0.78,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: reasonCtrl,
                  maxLines: 2,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                  ),
                  decoration: OnDemandUI.fieldDecoration(
                    isArabic
                        ? 'سبب الإلغاء أو المرتجع'
                        : 'Cancellation / Return reason',
                    prefixIcon: Icons.comment_bank_outlined,
                  ),
                ),
                if (isReturn) ...[
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: OnDemandUI.cardPetrol,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: supplierRejectedConvertToStock
                            ? OnDemandUI.brandOrange
                            : OnDemandUI.borderPetrol,
                      ),
                    ),
                    child: SwitchListTile(
                      dense: true,
                      title: Text(
                        isArabic
                            ? 'المورد رفض المرتجع — تحويله رسمياً لدفعة مخزون FIFO'
                            : 'Supplier Rejected — Convert to Owned FIFO Batch',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        isArabic
                            ? 'يُضاف لمخزونك بتكلفته الفعلية (${OnDemandUI.formatMoney(context, order.totalWholesaleCost)})'
                            : 'Adds to your owned stock at actual cost',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white60,
                          fontSize: 11,
                        ),
                      ),
                      value: supplierRejectedConvertToStock,
                      activeThumbColor: OnDemandUI.brandOrange,
                      activeTrackColor:
                      OnDemandUI.brandOrange.withValues(alpha: 0.35),
                      onChanged: (v) => setModalState(() {
                        supplierRejectedConvertToStock = v;
                        if (v) refundCustody = false;
                      }),
                    ),
                  ),
                ],
                if (order.depositVerified && order.depositPaidAmount > 0) ...[
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: OnDemandUI.cardPetrol,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: OnDemandUI.borderPetrol),
                    ),
                    child: SwitchListTile(
                      dense: true,
                      title: Text(
                        isArabic
                            ? 'عكس قيد العربون المحصّل (${OnDemandUI.formatMoney(context, order.depositPaidAmount)})'
                            : 'Reverse verified deposit (${OnDemandUI.formatMoney(context, order.depositPaidAmount)})',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      value: refundDeposit,
                      activeThumbColor: OnDemandUI.brandOrange,
                      activeTrackColor:
                      OnDemandUI.brandOrange.withValues(alpha: 0.35),
                      onChanged: (v) => setModalState(() => refundDeposit = v),
                    ),
                  ),
                ],
                if (order.runnerPaidSupplierCash &&
                    !supplierRejectedConvertToStock) ...[
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: OnDemandUI.cardPetrol,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: OnDemandUI.borderPetrol),
                    ),
                    child: SwitchListTile(
                      dense: true,
                      title: Text(
                        isArabic
                            ? 'رد قيمة الجملة لعهدة المندوب'
                            : 'Refund wholesale cash to runner custody',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      value: refundCustody,
                      activeThumbColor: OnDemandUI.brandOrange,
                      activeTrackColor:
                      OnDemandUI.brandOrange.withValues(alpha: 0.35),
                      onChanged: (v) => setModalState(() => refundCustody = v),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      await cubit.cancelOrReturnOrder(
                        orderId: order.id,
                        isReturn: isReturn,
                        reason: reasonCtrl.text.trim().isNotEmpty
                            ? reasonCtrl.text.trim()
                            : (isReturn ? 'مرتجع عميل' : 'إلغاء الطلب'),
                        refundCashToRunnerCustody: refundCustody,
                        refundCustomerDeposit: refundDeposit,
                      );

                      if (isReturn && supplierRejectedConvertToStock) {
                        final int totalQty = order.items.fold<int>(
                          0,
                              (sum, item) => sum + (item.quantity > 0 ? item.quantity : 1),
                        );
                        final int safeQty = totalQty > 0 ? totalQty : 1;
                        final double unitCost =
                        odRoundMoney(order.totalWholesaleCost / safeQty);
                        final double unitSell =
                        odRoundMoney(order.totalSellingAmount / safeQty);
                        final String prodName = order.items.isNotEmpty
                            ? order.items.first.productName
                            : 'منتج محوّل من ${order.displayCode}';

                        await AdminReturnsRepo().convertOnDemandReturnToOwnedStock(
                          onDemandOrderId: order.id,
                          productName: prodName,
                          quantity: safeQty,
                          actualUnitCost: unitCost,
                          sellingPrice: unitSell,
                          supplierId: order.activeSupplierId,
                          supplierName: order.activeSupplierName,
                        );
                      }

                      if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OnDemandUI.dangerRed,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.undo_rounded),
                    label: Text(
                      isReturn
                          ? (isArabic ? 'تأكيد المرتجع' : 'Confirm Return')
                          : (isArabic ? 'تأكيد الإلغاء' : 'Confirm Cancel'),
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    _disposeControllersSafe([reasonCtrl]);
  }

  /// كروت دفعات الموردين المجمّعة (طابور الانتظار + الرد السريع بعد الإرسال)
  Widget _buildSupplierBatchQueueSection(
      BuildContext context,
      OnDemandState state,
      bool isArabic,
      ) {
    final OnDemandCubit cubit = context.read<OnDemandCubit>();

    final Map<String, OdOrderList> queuedBySupplier = {};
    for (final order in state.orders) {
      if (order.status == OnDemandOrderStatus.pending &&
          order.activeSupplierId.isNotEmpty) {
        queuedBySupplier.putIfAbsent(order.activeSupplierId, () => []).add(order);
      }
    }

    final Map<String, OdOrderList> sentBySupplier = {};
    for (final order in state.orders) {
      if ((order.status == OnDemandOrderStatus.awaitingSupplier ||
          order.status == OnDemandOrderStatus.escalatedToBackup) &&
          order.activeSupplierId.isNotEmpty) {
        sentBySupplier.putIfAbsent(order.activeSupplierId, () => []).add(order);
      }
    }

    if (queuedBySupplier.isEmpty && sentBySupplier.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: OnDemandUI.petrolMid,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: OnDemandUI.brandOrange.withValues(alpha: 0.6),
          width: 1.3,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.schedule_send_rounded,
                color: OnDemandUI.brandOrange,
                size: 19,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isArabic
                      ? 'دفعات استعلام الموردين (بدون إزعاج مع كل أوردر)'
                      : 'Supplier Inquiry Batches',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...queuedBySupplier.entries.map((entry) {
            final String supId = entry.key;
            final OdOrderList groupOrders = entry.value;
            final OnDemandSupplierModel? sup = state.suppliers
                .where((s) => s.id == supId)
                .cast<OnDemandSupplierModel?>()
                .firstWhere((_) => true, orElse: () => null);
            final String supName =
                sup?.name ?? groupOrders.first.activeSupplierName;
            final double totalCost = groupOrders.fold<double>(
              0.0,
                  (sum, o) => odRoundMoney(sum + o.totalWholesaleCost),
            );
            final String slotText =
            groupOrders.first.scheduledBatchSlot.isNotEmpty
                ? groupOrders.first.scheduledBatchSlot
                : state.config.getNextBatchSlotLabel(
              customSlots: sup?.batchScheduleSlots,
              isArabic: isArabic,
            );

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: OnDemandUI.navyBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: OnDemandUI.borderPetrol),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '$supName • ${isArabic ? '${context.fmtNum(groupOrders.length)} طلبات' : '${groupOrders.length} orders'}',
                          style: const TextStyle(
                            fontFamily: OnDemandUI.fontFamily,
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Text(
                        OnDemandUI.formatMoney(context, totalCost),
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          color: OnDemandUI.brandOrange,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    isArabic
                        ? 'ميعاد الجولة: $slotText'
                        : 'Batch slot: $slotText',
                    style: const TextStyle(
                      fontFamily: OnDemandUI.fontFamily,
                      color: OnDemandUI.infoCyan,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: state.isBusy
                              ? null
                              : () async {
                            final OnDemandSupplierModel targetSup = sup ??
                                OnDemandSupplierModel(
                                  id: supId,
                                  name: supName,
                                  createdAt: DateTime.now(),
                                  updatedAt: DateTime.now(),
                                );
                            await cubit.dispatchSupplierBatch(
                              supplier: targetSup,
                              queuedOrders: groupOrders,
                              batchSlotLabel: slotText,
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: OnDemandUI.brandOrange,
                            foregroundColor: OnDemandUI.navyBg,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(Icons.send_rounded, size: 16),
                          label: Text(
                            isArabic ? 'إرسال الدفعة' : 'Send Batch',
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: state.isBusy
                              ? null
                              : () async {
                            final OnDemandSupplierModel targetSup = sup ??
                                OnDemandSupplierModel(
                                  id: supId,
                                  name: supName,
                                  createdAt: DateTime.now(),
                                  updatedAt: DateTime.now(),
                                );
                            await cubit.dispatchSupplierBatch(
                              supplier: targetSup,
                              queuedOrders: groupOrders,
                              batchSlotLabel: slotText,
                              openWhatsAppAfterDispatch: true,
                            );
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: OnDemandUI.successGreen,
                            side: const BorderSide(
                              color: OnDemandUI.borderPetrol,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(Icons.chat_rounded, size: 16),
                          label: Text(
                            isArabic ? 'واتساب دفعة' : 'WA Batch',
                            style: const TextStyle(
                              fontFamily: OnDemandUI.fontFamily,
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
          ...sentBySupplier.entries.map((entry) {
            final String supId = entry.key;
            final OdOrderList sentOrders = entry.value;
            final OnDemandSupplierModel? sup = state.suppliers
                .where((s) => s.id == supId)
                .cast<OnDemandSupplierModel?>()
                .firstWhere((_) => true, orElse: () => null);
            final String supName =
                sup?.name ?? sentOrders.first.activeSupplierName;

            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: OnDemandUI.cardPetrol,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: OnDemandUI.warningAmber.withValues(alpha: 0.55),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.mark_chat_read_rounded,
                    color: OnDemandUI.warningAmber,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? '$supName • بانتظار الرد (${context.fmtNum(sentOrders.length)} طلب)'
                          : '$supName • Awaiting reply (${sentOrders.length})',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: state.isBusy
                        ? null
                        : () => _openBatchQuickResponseModal(
                      supplier: sup,
                      supplierId: supId,
                      supplierName: supName,
                      batchOrders: sentOrders,
                    ),
                    icon: const Icon(
                      Icons.playlist_add_check_rounded,
                      color: OnDemandUI.successGreen,
                      size: 18,
                    ),
                    label: Text(
                      isArabic ? 'تسجيل الردود' : 'Record Reply',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        color: OnDemandUI.successGreen,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: BlocConsumer<OnDemandCubit, OnDemandState>(
        listener: (context, state) async {
          if (state.feedbackNonce != _lastHandledNonce) {
            _lastHandledNonce = state.feedbackNonce;
            final OnDemandCubit cubit = context.read<OnDemandCubit>();
            final bool useArabic = context.isArabicRead;

            if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
              final String msg = state.errorMessage!;
              cubit.clearFeedback();
              await OnDemandUI.showStatusDialog(
                context: context,
                title: useArabic ? 'تنبيه' : 'Notice',
                message: msg,
                isError: true,
              );
            } else if (state.successMessage != null &&
                state.successMessage!.isNotEmpty) {
              final String msg = state.successMessage!;
              cubit.clearFeedback();
              await OnDemandUI.showStatusDialog(
                context: context,
                title: useArabic ? 'تم بنجاح' : 'Success',
                message: msg,
              );
            }
          }
        },
        builder: (context, state) {
          final int queuedCount = state.orders
              .where((o) => o.status == OnDemandOrderStatus.pending)
              .length;
          final int clientConfirmCount = state.orders
              .where(
                (o) =>
            o.status == OnDemandOrderStatus.supplierConfirmed &&
                !o.executionLocked,
          )
              .length;

          final OdOrderList filtered = state.orders.where((o) {
            if (_statusFilter == 'queued_batch') {
              if (o.status != OnDemandOrderStatus.pending) return false;
            } else if (_statusFilter == 'pending_supplier') {
              if (o.status != OnDemandOrderStatus.awaitingSupplier &&
                  o.status != OnDemandOrderStatus.escalatedToBackup) {
                return false;
              }
            } else if (_statusFilter == 'client_confirm') {
              if (o.status != OnDemandOrderStatus.supplierConfirmed ||
                  o.executionLocked) {
                return false;
              }
            } else if (_statusFilter == 'rescue') {
              if (o.status != OnDemandOrderStatus.rescueNeeded) return false;
            } else if (_statusFilter == 'runner_flow') {
              if (o.status != OnDemandOrderStatus.runnerAssigned &&
                  o.status != OnDemandOrderStatus.pickedUpFromSupplier &&
                  o.status != OnDemandOrderStatus.qcVerified &&
                  o.status != OnDemandOrderStatus.shipped &&
                  !(o.status == OnDemandOrderStatus.supplierConfirmed &&
                      o.executionLocked)) {
                return false;
              }
            } else if (_statusFilter == 'delivered') {
              if (o.status != OnDemandOrderStatus.delivered) return false;
            } else if (_statusFilter == 'closed') {
              if (o.status != OnDemandOrderStatus.cancelled &&
                  o.status != OnDemandOrderStatus.returned) {
                return false;
              }
            }

            if (_searchQuery.trim().isNotEmpty) {
              final String q = _searchQuery.trim().toLowerCase();
              return o.displayCode.toLowerCase().contains(q) ||
                  o.customerName.toLowerCase().contains(q) ||
                  o.customerPhone.toLowerCase().contains(q) ||
                  o.activeSupplierName.toLowerCase().contains(q);
            }
            return true;
          }).toList();

          return Scaffold(
            backgroundColor: OnDemandUI.navyBg,
            appBar: OnDemandUI.buildAppBar(
              context,
              title: context.tr(
                'أوردرات التوريد والدفعات وQC',
                'On-Demand Orders, Batches & QC',
              ),
            ),
            body: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  decoration: const BoxDecoration(
                    color: OnDemandUI.cardPetrol,
                    border: Border(
                      bottom: BorderSide(color: OnDemandUI.borderPetrol),
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              onChanged: (v) =>
                                  setState(() => _searchQuery = v),
                              style: const TextStyle(
                                fontFamily: OnDemandUI.fontFamily,
                                color: Colors.white,
                                fontSize: 13.5,
                              ),
                              decoration: OnDemandUI.fieldDecoration(
                                context.tr(
                                  'ابحث بكود OD أو العميل أو المورد...',
                                  'Search OD code, client, or supplier...',
                                ),
                                prefixIcon: Icons.search_rounded,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 46,
                            child: ElevatedButton.icon(
                              onPressed: () => _openRunnersCustodyModal(state),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: OnDemandUI.navyBg,
                                foregroundColor: OnDemandUI.brandOrange,
                                elevation: 0,
                                side: const BorderSide(
                                  color: OnDemandUI.brandOrange,
                                  width: 1.3,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(
                                Icons.account_balance_wallet_rounded,
                                size: 17,
                              ),
                              label: Text(
                                isArabic ? 'عهد المناديب' : 'Custody',
                                style: const TextStyle(
                                  fontFamily: OnDemandUI.fontFamily,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _filterPill(
                              id: 'all',
                              label: isArabic ? 'الكل' : 'All',
                              color: OnDemandUI.brandOrange,
                            ),
                            const SizedBox(width: 8),
                            _filterPill(
                              id: 'queued_batch',
                              label: isArabic
                                  ? 'طابور الدفعة (${context.fmtNum(queuedCount)})'
                                  : 'Batch Queue ($queuedCount)',
                              color: OnDemandUI.brandOrange,
                            ),
                            const SizedBox(width: 8),
                            _filterPill(
                              id: 'pending_supplier',
                              label: isArabic
                                  ? 'بانتظار المورد (${context.fmtNum(state.awaitingSupplierOrdersCount)})'
                                  : 'Awaiting (${state.awaitingSupplierOrdersCount})',
                              color: OnDemandUI.warningAmber,
                            ),
                            const SizedBox(width: 8),
                            _filterPill(
                              id: 'client_confirm',
                              label: isArabic
                                  ? 'تأكيد العميل (${context.fmtNum(clientConfirmCount)})'
                                  : 'Client Confirm ($clientConfirmCount)',
                              color: OnDemandUI.successGreen,
                            ),
                            const SizedBox(width: 8),
                            _filterPill(
                              id: 'rescue',
                              label: isArabic
                                  ? 'بديل ذكي (${context.fmtNum(state.rescueNeededOrdersCount)})'
                                  : 'Rescue (${state.rescueNeededOrdersCount})',
                              color: OnDemandUI.dangerRed,
                            ),
                            const SizedBox(width: 8),
                            _filterPill(
                              id: 'runner_flow',
                              label: isArabic
                                  ? 'التجميع والشحن'
                                  : 'Pickup & Ship',
                              color: OnDemandUI.infoCyan,
                            ),
                            const SizedBox(width: 8),
                            _filterPill(
                              id: 'delivered',
                              label: isArabic ? 'مُسلم' : 'Delivered',
                              color: OnDemandUI.successGreen,
                            ),
                            const SizedBox(width: 8),
                            _filterPill(
                              id: 'closed',
                              label: isArabic ? 'ملغي / مرتجع' : 'Closed',
                              color: Colors.white60,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
                    itemCount: filtered.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return _buildSupplierBatchQueueSection(
                          context,
                          state,
                          isArabic,
                        );
                      }
                      final OnDemandOrderModel order = filtered[index - 1];
                      return _buildOrderCard(context, order, state);
                    },
                  ),
                ),
              ],
            ),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: state.isBusy ? null : _openCreateOrderModal,
              backgroundColor: OnDemandUI.brandOrange,
              foregroundColor: OnDemandUI.navyBg,
              icon: const Icon(Icons.add_shopping_cart_rounded),
              label: Text(
                context.tr('أوردر توريد', 'New Order'),
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _filterPill({
    required String id,
    required String label,
    required Color color,
  }) {
    final bool selected = _statusFilter == id;
    return InkWell(
      onTap: () => setState(() => _statusFilter = id),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.2) : OnDemandUI.navyBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? color : OnDemandUI.borderPetrol,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: OnDemandUI.fontFamily,
            color: selected ? color : Colors.white70,
            fontSize: 11.5,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildOrderCard(
      BuildContext context,
      OnDemandOrderModel order,
      OnDemandState state,
      ) {
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();

    Color statusColor = OnDemandUI.brandOrange;
    if (order.status == OnDemandOrderStatus.delivered) {
      statusColor = OnDemandUI.successGreen;
    } else if (order.status == OnDemandOrderStatus.rescueNeeded ||
        order.status == OnDemandOrderStatus.cancelled ||
        order.status == OnDemandOrderStatus.returned) {
      statusColor = OnDemandUI.dangerRed;
    } else if (order.status == OnDemandOrderStatus.awaitingSupplier ||
        order.status == OnDemandOrderStatus.escalatedToBackup ||
        order.status == OnDemandOrderStatus.pending) {
      statusColor = OnDemandUI.warningAmber;
    } else {
      statusColor = OnDemandUI.infoCyan;
    }

    final OnDemandSupplierModel? supplierModel = state.suppliers
        .where((s) => s.id == order.activeSupplierId)
        .cast<OnDemandSupplierModel?>()
        .firstWhere((_) => true, orElse: () => null);

    final String itemsSummary = order.items
        .map((i) => '${i.productName} ×${context.fmtNum(i.quantity)}')
        .join(' • ');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OnDemandUI.cardPetrol,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: order.isSlaExpired
              ? OnDemandUI.dangerRed
              : OnDemandUI.borderPetrol,
          width: order.isSlaExpired ? 1.5 : 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                order.displayCode,
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  color: OnDemandUI.brandOrange,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  order.customerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                OnDemandUI.formatDate(context, order.createdAt),
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  color: Colors.white60,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _badge(order.status.adminLabel(isArabic), statusColor),
              if (order.scheduledBatchSlot.isNotEmpty)
                _badge(
                  isArabic
                      ? 'دفعة: ${order.scheduledBatchSlot}'
                      : 'Batch: ${order.scheduledBatchSlot}',
                  OnDemandUI.brandOrange,
                ),
              if (order.parentCartOrderId.isNotEmpty)
                _badge(
                  order.combineWithStockShipment
                      ? (isArabic ? 'مختلط (شحنة مجمّعة)' : 'Mixed (Combined)')
                      : (isArabic ? 'مختلط (شحنة منفصلة)' : 'Mixed (Split)'),
                  OnDemandUI.infoCyan,
                ),
              if (order.activeSupplierName.isNotEmpty)
                _badge(
                  isArabic
                      ? 'المورد: ${order.activeSupplierName}'
                      : 'Supplier: ${order.activeSupplierName}',
                  Colors.white70,
                ),
              if (order.assignedRunnerName.isNotEmpty)
                _badge(
                  isArabic
                      ? 'المندوب: ${order.assignedRunnerName}${order.runnerPaidSupplierCash ? ' (دفع من العهدة)' : ''}'
                      : 'Runner: ${order.assignedRunnerName}${order.runnerPaidSupplierCash ? ' (Paid Custody)' : ''}',
                  order.runnerPaidSupplierCash
                      ? OnDemandUI.successGreen
                      : OnDemandUI.infoCyan,
                ),
              if (order.depositRequiredAmount > 0)
                _badge(
                  order.depositVerified
                      ? (isArabic
                      ? 'عربون موثّق: ${OnDemandUI.formatMoney(context, order.depositPaidAmount)}'
                      : 'Deposit Verified')
                      : (isArabic
                      ? 'عربون مطلوب: ${OnDemandUI.formatMoney(context, order.depositRequiredAmount)}'
                      : 'Deposit Due'),
                  order.depositVerified
                      ? OnDemandUI.successGreen
                      : OnDemandUI.warningAmber,
                ),
              if (order.isSlaExpired)
                _badge(
                  isArabic ? 'انتهت مهلة الرد SLA' : 'SLA Expired',
                  OnDemandUI.dangerRed,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            itemsSummary,
            style: const TextStyle(
              fontFamily: OnDemandUI.fontFamily,
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: OnDemandUI.navyBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: OnDemandUI.borderPetrol),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isArabic
                      ? 'البيع: ${OnDemandUI.formatMoney(context, order.totalSellingAmount)}'
                      : 'Sell: ${OnDemandUI.formatMoney(context, order.totalSellingAmount)}',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  isArabic
                      ? 'الجملة: ${OnDemandUI.formatMoney(context, order.totalWholesaleCost)}'
                      : 'Cost: ${OnDemandUI.formatMoney(context, order.totalWholesaleCost)}',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: OnDemandUI.warningAmber,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  isArabic
                      ? 'الصافي: ${OnDemandUI.formatMoney(context, order.netProfit)}'
                      : 'Net: ${OnDemandUI.formatMoney(context, order.netProfit)}',
                  style: TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    color: order.netProfit >= 0
                        ? OnDemandUI.successGreen
                        : OnDemandUI.dangerRed,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),

          if (order.status == OnDemandOrderStatus.awaitingSupplier ||
              order.status == OnDemandOrderStatus.escalatedToBackup) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: state.isBusy
                        ? null
                        : () => cubit.sendSupplierBotPing(order.id),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: OnDemandUI.infoCyan,
                      side: const BorderSide(color: OnDemandUI.borderPetrol),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.telegram, size: 17),
                    label: Text(
                      isArabic ? 'بوت المورد' : 'Supplier Bot',
                      style: const TextStyle(
                        fontFamily: OnDemandUI.fontFamily,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (supplierModel != null)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => cubit.openWhatsAppSupplierPing(
                        supplier: supplierModel,
                        order: order,
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: OnDemandUI.successGreen,
                        side: const BorderSide(color: OnDemandUI.borderPetrol),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.chat_rounded, size: 17),
                      label: Text(
                        isArabic ? 'واتساب / رابط' : 'WA Link',
                        style: const TextStyle(
                          fontFamily: OnDemandUI.fontFamily,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 10),
          _buildWorkflowActionRow(context, order, state.isBusy),
        ],
      ),
    );
  }

  Widget _buildWorkflowActionRow(
      BuildContext context,
      OnDemandOrderModel order,
      bool isBusy,
      ) {
    final bool isArabic = context.isArabicRead;
    final OnDemandCubit cubit = context.read<OnDemandCubit>();

    if (order.status == OnDemandOrderStatus.delivered ||
        order.status == OnDemandOrderStatus.cancelled ||
        order.status == OnDemandOrderStatus.returned) {
      return Row(
        children: [
          if (order.status == OnDemandOrderStatus.delivered)
            Expanded(
              child: OutlinedButton.icon(
                onPressed: isBusy
                    ? null
                    : () => _openCancelOrReturnModal(order, isReturn: true),
                style: OutlinedButton.styleFrom(
                  foregroundColor: OnDemandUI.dangerRed,
                  side: BorderSide(
                    color: OnDemandUI.dangerRed.withValues(alpha: 0.6),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.assignment_return_rounded, size: 17),
                label: Text(
                  isArabic ? 'تسجيل مرتجع' : 'Record Return',
                  style: const TextStyle(
                    fontFamily: OnDemandUI.fontFamily,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        ],
      );
    }

    final bool canTriggerPriceChangeDecision =
        order.status == OnDemandOrderStatus.awaitingSupplier ||
            order.status == OnDemandOrderStatus.escalatedToBackup ||
            order.status == OnDemandOrderStatus.supplierConfirmed ||
            order.status == OnDemandOrderStatus.runnerAssigned ||
            order.status == OnDemandOrderStatus.pickedUpFromSupplier;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (order.status == OnDemandOrderStatus.pending) ...[
          ElevatedButton.icon(
            onPressed: isBusy
                ? null
                : () {
              final OnDemandState currentState =
                  context.read<OnDemandCubit>().state;
              final OnDemandSupplierModel targetSup = currentState
                  .suppliers
                  .where((s) => s.id == order.activeSupplierId)
                  .cast<OnDemandSupplierModel?>()
                  .firstWhere((_) => true, orElse: () => null) ??
                  OnDemandSupplierModel(
                    id: order.activeSupplierId,
                    name: order.activeSupplierName,
                    createdAt: DateTime.now(),
                    updatedAt: DateTime.now(),
                  );
              cubit.dispatchSupplierBatch(
                supplier: targetSup,
                queuedOrders: [order],
                batchSlotLabel: isArabic ? 'فوري' : 'Urgent',
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: OnDemandUI.brandOrange,
              foregroundColor: OnDemandUI.navyBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.flash_on_rounded, size: 17),
            label: Text(
              isArabic ? 'إرسال فوراً الآن' : 'Send Now',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],

        if (order.status == OnDemandOrderStatus.awaitingSupplier ||
            order.status == OnDemandOrderStatus.escalatedToBackup) ...[
          ElevatedButton.icon(
            onPressed: isBusy ? null : () => _openConfirmSupplierModal(order),
            style: ElevatedButton.styleFrom(
              backgroundColor: OnDemandUI.successGreen,
              foregroundColor: OnDemandUI.navyBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.check_rounded, size: 17),
            label: Text(
              isArabic ? 'تأكيد المورد' : 'Confirm',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          OutlinedButton.icon(
            onPressed: isBusy
                ? null
                : () => cubit.escalateOrMarkUnavailable(
              orderId: order.id,
              failedSupplierId: order.activeSupplierId,
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: OnDemandUI.warningAmber,
              side: const BorderSide(color: OnDemandUI.borderPetrol),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.alt_route_rounded, size: 17),
            label: Text(
              isArabic ? 'غير متاح / بديل' : 'Escalation',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],

        if (order.status == OnDemandOrderStatus.supplierConfirmed &&
            !order.executionLocked) ...[
          OutlinedButton.icon(
            onPressed: isBusy
                ? null
                : () => cubit.openCustomerConfirmWhatsApp(order),
            style: OutlinedButton.styleFrom(
              foregroundColor: OnDemandUI.successGreen,
              side: const BorderSide(color: OnDemandUI.borderPetrol),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.chat_rounded, size: 17),
            label: Text(
              isArabic ? 'واتساب العميل' : 'Client WA',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (order.depositRequiredAmount > 0 && !order.depositVerified)
            OutlinedButton.icon(
              onPressed: isBusy ? null : () => _openVerifyDepositModal(order),
              style: OutlinedButton.styleFrom(
                foregroundColor: OnDemandUI.warningAmber,
                side: const BorderSide(color: OnDemandUI.borderPetrol),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.account_balance_wallet_rounded, size: 17),
              label: Text(
                isArabic ? 'توثيق العربون' : 'Verify Deposit',
                style: const TextStyle(
                  fontFamily: OnDemandUI.fontFamily,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ElevatedButton.icon(
            onPressed: isBusy
                ? null
                : () => cubit.executeConfirmedOrder(orderId: order.id),
            style: ElevatedButton.styleFrom(
              backgroundColor: OnDemandUI.brandOrange,
              foregroundColor: OnDemandUI.navyBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.bolt_rounded, size: 17),
            label: Text(
              isArabic ? 'العميل أكد — تنفيذ' : 'Client Confirmed — Execute',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],

        if ((order.status == OnDemandOrderStatus.supplierConfirmed &&
            order.executionLocked) ||
            order.status == OnDemandOrderStatus.runnerAssigned) ...[
          ElevatedButton.icon(
            onPressed: isBusy ? null : () => _openAssignRunnerModal(order),
            style: ElevatedButton.styleFrom(
              backgroundColor: OnDemandUI.brandOrange,
              foregroundColor: OnDemandUI.navyBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.delivery_dining_rounded, size: 17),
            label: Text(
              order.assignedRunnerId.isEmpty
                  ? (isArabic ? 'إسناد مندوب' : 'Assign Runner')
                  : (isArabic ? 'تغيير المندوب' : 'Change Runner'),
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          ElevatedButton.icon(
            onPressed: isBusy ? null : () => _openPickupModal(order),
            style: ElevatedButton.styleFrom(
              backgroundColor: OnDemandUI.infoCyan,
              foregroundColor: OnDemandUI.navyBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.inventory_2_rounded, size: 17),
            label: Text(
              isArabic ? 'تم الاستلام' : 'Picked Up',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],

        if (order.status == OnDemandOrderStatus.pickedUpFromSupplier ||
            order.status == OnDemandOrderStatus.qcVerified) ...[
          ElevatedButton.icon(
            onPressed: isBusy ? null : () => _openMandatoryQcShipModal(order),
            style: ElevatedButton.styleFrom(
              backgroundColor: OnDemandUI.brandOrange,
              foregroundColor: OnDemandUI.navyBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.camera_enhance_rounded, size: 17),
            label: Text(
              isArabic ? 'صورة QC وشحن' : 'QC & Ship',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],

        if (order.status == OnDemandOrderStatus.shipped) ...[
          ElevatedButton.icon(
            onPressed:
            isBusy ? null : () => cubit.markOrderDelivered(order.id),
            style: ElevatedButton.styleFrom(
              backgroundColor: OnDemandUI.successGreen,
              foregroundColor: OnDemandUI.navyBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.task_alt_rounded, size: 17),
            label: Text(
              isArabic ? 'تم التسليم للعميل' : 'Mark Delivered',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],

        if (canTriggerPriceChangeDecision)
          OutlinedButton.icon(
            onPressed:
            isBusy ? null : () => _openSupplierPriceChangeModal(order),
            style: OutlinedButton.styleFrom(
              foregroundColor: OnDemandUI.warningAmber,
              side: BorderSide(
                color: OnDemandUI.warningAmber.withValues(alpha: 0.6),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.price_change_outlined, size: 16),
            label: Text(
              isArabic ? 'تغيّر سعر المورد' : 'Price Change',
              style: const TextStyle(
                fontFamily: OnDemandUI.fontFamily,
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),

        OutlinedButton.icon(
          onPressed: isBusy
              ? null
              : () => _openCancelOrReturnModal(order, isReturn: false),
          style: OutlinedButton.styleFrom(
            foregroundColor: OnDemandUI.dangerRed,
            side: BorderSide(
              color: OnDemandUI.dangerRed.withValues(alpha: 0.55),
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          icon: const Icon(Icons.cancel_outlined, size: 16),
          label: Text(
            isArabic ? 'إلغاء' : 'Cancel',
            style: const TextStyle(
              fontFamily: OnDemandUI.fontFamily,
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: OnDemandUI.fontFamily,
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}