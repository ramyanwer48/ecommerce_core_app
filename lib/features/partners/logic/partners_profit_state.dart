import '../../../../core/models/erp_models.dart';

abstract class PartnersProfitState {}

class PartnersProfitInitial extends PartnersProfitState {}

class PartnersProfitLoading extends PartnersProfitState {}

/// نتيجة حساب أرباح وتسوية جاري كل شريك للفترة المحددة
class PartnerCalculationResult {
  final PartnerModel partner;
  final double managementProfit; // ربح الإدارة
  final double operationProfit; // ربح التشغيل
  final double capitalProfit; // ربح رأس المال (بناءً على الأيام)
  final double totalProfit; // إجمالي نصيب الشريك قبل خصم جاريه
  final double timeWeightedCapital; // وزن رأس ماله (المبلغ × الأيام)
  final double personalGiftsDeduction; // هدايا شخصية من المخزون FIFO على الشريك
  final double cashDrawingsDeduction; // مسحوبات أرباح / جاري نقدي خلال الفترة
  final double netPayableProfit; // صافي المستحق للصرف أو الرسملة بعد خصم الجاري

  PartnerCalculationResult({
    required this.partner,
    required this.managementProfit,
    required this.operationProfit,
    required this.capitalProfit,
    required this.totalProfit,
    required this.timeWeightedCapital,
    this.personalGiftsDeduction = 0.0,
    this.cashDrawingsDeduction = 0.0,
    double? netPayableProfit,
  }) : netPayableProfit = netPayableProfit ??
      (totalProfit - personalGiftsDeduction - cashDrawingsDeduction);

  double get totalCurrentAccountDeductions =>
      personalGiftsDeduction + cashDrawingsDeduction;
}

class PartnersProfitLoaded extends PartnersProfitState {
  final List<PartnerCalculationResult> calculatedResults;
  final double totalSales;
  final double totalExpenses;
  final double netOperatingProfit;
  final double stockNetProfit;
  final double onDemandRawProfit;
  final double includedOnDemandProfit;
  final bool isOnDemandShared;
  final double onDemandSharePercent;
  final DateTime startDate;
  final DateTime endDate;

  PartnersProfitLoaded({
    required this.calculatedResults,
    required this.totalSales,
    required this.totalExpenses,
    required this.netOperatingProfit,
    required this.startDate,
    required this.endDate,
    this.stockNetProfit = 0.0,
    this.onDemandRawProfit = 0.0,
    this.includedOnDemandProfit = 0.0,
    this.isOnDemandShared = true,
    this.onDemandSharePercent = 100.0,
  });
}

class PartnersProfitError extends PartnersProfitState {
  final String message;
  PartnersProfitError({required this.message});
}

class PartnersProfitActionSuccess extends PartnersProfitState {
  final String message;
  PartnersProfitActionSuccess({required this.message});
}