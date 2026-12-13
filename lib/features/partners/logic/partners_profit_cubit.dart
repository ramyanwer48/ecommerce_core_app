import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/models/erp_models.dart';
import 'partners_profit_state.dart';

typedef PartnerAmountMap = Map<String, double>;

class PartnersProfitCubit extends Cubit<PartnersProfitState> {
  PartnersProfitCubit() : super(PartnersProfitInitial());

  void _safeEmit(PartnersProfitState nextState) {
    if (!isClosed) emit(nextState);
  }

  double _roundMoney(double value) {
    if (!value.isFinite) return 0.0;
    return (value * 100).round() / 100.0;
  }

  /// الدالة الرئيسية لحساب أرباح الشركاء (مخزون + توريد حسب الإعدادات + خصم جاري وهدايا كل شريك)
  void calculateProfitsForPeriod({
    required DateTime startDate,
    required DateTime endDate,
    required double totalSales,
    required double totalExpenses,
    required List<PartnerModel> partners,
    required List<LedgerEntryModel> capitalLedgers,
    double? stockNetProfitOverride,
    double onDemandRawProfit = 0.0,
    bool shareOnDemandProfitsWithPartners = true,
    double onDemandPartnerProfitSharePercent = 100.0,
    PartnerAmountMap partnerPersonalGifts = const {},
    PartnerAmountMap partnerCashDrawings = const {},
  }) {
    _safeEmit(PartnersProfitLoading());
    try {
      final double safeStockNet = _roundMoney(
        stockNetProfitOverride ?? (totalSales - totalExpenses),
      );
      final double safeSharePercent =
      onDemandPartnerProfitSharePercent.clamp(0.0, 100.0).toDouble();
      final double includedOnDemandProfit = shareOnDemandProfitsWithPartners
          ? _roundMoney(onDemandRawProfit * (safeSharePercent / 100.0))
          : 0.0;

      // صافي الربح القابل للتوزيع (لا يوزع أرباحاً في حالة الخسارة الصافية)
      final double rawCombinedProfit =
      _roundMoney(safeStockNet + includedOnDemandProfit);
      final double distributableProfit =
      rawCombinedProfit > 0 ? rawCombinedProfit : 0.0;

      double totalManagementProfit = 0.0;
      double totalOperationProfit = 0.0;
      double totalWeightedCapital = 0.0;

      final List<PartnerCalculationResult> tempResults = [];

      // 1. حساب أرباح الإدارة والتشغيل ووزن رأس المال بالأيام لكل شريك
      for (final partner in partners) {
        final double mngProfit = _roundMoney(
          distributableProfit * (partner.managementRatio / 100.0),
        );
        final double opProfit = _roundMoney(
          distributableProfit * (partner.operationRatio / 100.0),
        );

        totalManagementProfit = _roundMoney(totalManagementProfit + mngProfit);
        totalOperationProfit = _roundMoney(totalOperationProfit + opProfit);

        final double partnerWeightedCapital = _calculateWeightedCapital(
          partnerId: partner.id,
          start: startDate,
          end: endDate,
          ledgers: capitalLedgers,
        );

        totalWeightedCapital += partnerWeightedCapital;

        tempResults.add(
          PartnerCalculationResult(
            partner: partner,
            managementProfit: mngProfit,
            operationProfit: opProfit,
            capitalProfit: 0.0,
            totalProfit: 0.0,
            timeWeightedCapital: partnerWeightedCapital,
          ),
        );
      }

      // 2. الربح المتبقي للتوزيع على رؤوس الأموال
      final double remainingProfitForCapital = _roundMoney(
        (distributableProfit - totalManagementProfit - totalOperationProfit)
            .clamp(0.0, double.infinity)
            .toDouble(),
      );

      // 3. توزيع ربح رأس المال + خصم الهدايا الشخصية ومسحوبات جاري كل شريك على حدة
      final List<PartnerCalculationResult> finalResults = [];

      for (final res in tempResults) {
        final double capitalProfitRatio = totalWeightedCapital > 0
            ? (res.timeWeightedCapital / totalWeightedCapital)
            : 0.0;

        final double capProfit =
        _roundMoney(remainingProfitForCapital * capitalProfitRatio);
        final double grossPartnerProfit = _roundMoney(
          res.managementProfit + res.operationProfit + capProfit,
        );

        final double personalGifts = _roundMoney(
          (partnerPersonalGifts[res.partner.id] ?? 0.0)
              .clamp(0.0, double.infinity)
              .toDouble(),
        );
        final double cashDrawings = _roundMoney(
          (partnerCashDrawings[res.partner.id] ?? 0.0)
              .clamp(0.0, double.infinity)
              .toDouble(),
        );
        final double netPayable = _roundMoney(
          grossPartnerProfit - personalGifts - cashDrawings,
        );

        finalResults.add(
          PartnerCalculationResult(
            partner: res.partner,
            managementProfit: res.managementProfit,
            operationProfit: res.operationProfit,
            capitalProfit: capProfit,
            totalProfit: grossPartnerProfit,
            timeWeightedCapital: res.timeWeightedCapital,
            personalGiftsDeduction: personalGifts,
            cashDrawingsDeduction: cashDrawings,
            netPayableProfit: netPayable,
          ),
        );
      }

      _safeEmit(
        PartnersProfitLoaded(
          calculatedResults: finalResults,
          totalSales: _roundMoney(totalSales),
          totalExpenses: _roundMoney(totalExpenses),
          netOperatingProfit: rawCombinedProfit,
          stockNetProfit: safeStockNet,
          onDemandRawProfit: _roundMoney(onDemandRawProfit),
          includedOnDemandProfit: includedOnDemandProfit,
          isOnDemandShared: shareOnDemandProfitsWithPartners,
          onDemandSharePercent: safeSharePercent,
          startDate: startDate,
          endDate: endDate,
        ),
      );
    } catch (e) {
      _safeEmit(PartnersProfitError(message: e.toString()));
    }
  }

  /// حساب الوزن النسبي لرأس مال الشريك بالأيام (يشمل الإيداع ورسملة الأرباح وسحب رأس المال)
  double _calculateWeightedCapital({
    required String partnerId,
    required DateTime start,
    required DateTime end,
    required List<LedgerEntryModel> ledgers,
  }) {
    final DateTime startDay = DateTime(start.year, start.month, start.day);
    final DateTime endDay =
    DateTime(end.year, end.month, end.day, 23, 59, 59, 999);

    final List<LedgerEntryModel> partnerLedgers = ledgers.where((ledger) {
      return ledger.accountId == partnerId &&
          (ledger.transactionType == 'capital_deposit' ||
              ledger.transactionType == 'profit_capitalization' ||
              ledger.transactionType == 'capital_withdrawal') &&
          !ledger.timestamp.isAfter(endDay);
    }).toList();

    double totalWeight = 0.0;
    final int totalDaysInFilter =
        DateTime(end.year, end.month, end.day).difference(startDay).inDays + 1;

    for (final ledger in partnerLedgers) {
      final DateTime txDay = DateTime(
        ledger.timestamp.year,
        ledger.timestamp.month,
        ledger.timestamp.day,
      );

      final int activeDays = txDay.isBefore(startDay)
          ? totalDaysInFilter
          : (DateTime(end.year, end.month, end.day).difference(txDay).inDays +
          1);

      final double amount = ledger.credit - ledger.debit;
      totalWeight += (amount * activeDays);
    }

    return totalWeight > 0 ? totalWeight : 0.0;
  }

  void addCapitalToPartner({
    required String partnerId,
    required double additionalAmount,
  }) {
    _safeEmit(PartnersProfitLoading());
    try {
      _safeEmit(
        PartnersProfitActionSuccess(message: 'تم إضافة رأس المال بنجاح'),
      );
    } catch (e) {
      _safeEmit(PartnersProfitError(message: e.toString()));
    }
  }
}