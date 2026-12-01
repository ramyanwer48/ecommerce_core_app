import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';

enum OnDemandLedgerEntityType {
  supplier,
  runner,
  profit;

  static OnDemandLedgerEntityType fromString(String? raw) {
    switch ((raw ?? '').trim()) {
      case 'runner':
        return OnDemandLedgerEntityType.runner;
      case 'profit':
        return OnDemandLedgerEntityType.profit;
      default:
        return OnDemandLedgerEntityType.supplier;
    }
  }
}

enum OnDemandLedgerTxType {
  supplierPendingAccrual,
  supplierPayableRelease,
  supplierDirectCashByRunner,
  supplierSettlementPayment,
  supplierReturnReversal,
  runnerCustodyAdvance,
  runnerCustodyReturn,
  runnerSupplierCashOut,
  runnerFeeAccrual,
  runnerFeePayout,
  orderProfitRecognition,
  orderProfitReversal;

  static OnDemandLedgerTxType fromString(String? raw) {
    for (final value in OnDemandLedgerTxType.values) {
      if (value.name == (raw ?? '').trim()) return value;
    }
    return OnDemandLedgerTxType.supplierPendingAccrual;
  }

  String label(bool isArabic) {
    switch (this) {
      case OnDemandLedgerTxType.supplierPendingAccrual:
        return isArabic
            ? 'مستحق معلق للمورد (أوردر مؤكد)'
            : 'Supplier Pending Accrual';
      case OnDemandLedgerTxType.supplierPayableRelease:
        return isArabic
            ? 'تحويل لواجب السداد (تم تسليم العميل)'
            : 'Released to Payable';
      case OnDemandLedgerTxType.supplierDirectCashByRunner:
        return isArabic
            ? 'سداد فوري للمورد عبر المندوب'
            : 'Paid Cash by Runner';
      case OnDemandLedgerTxType.supplierSettlementPayment:
        return isArabic ? 'تسوية / دفعة سداد للمورد' : 'Supplier Settlement';
      case OnDemandLedgerTxType.supplierReturnReversal:
        return isArabic
            ? 'قيد عكسي لمرتجع / إلغاء'
            : 'Supplier Return Reversal';
      case OnDemandLedgerTxType.runnerCustodyAdvance:
        return isArabic ? 'تسليم عهدة نقدية للمندوب' : 'Runner Custody Advance';
      case OnDemandLedgerTxType.runnerCustodyReturn:
        return isArabic ? 'استرداد عهدة من المندوب' : 'Runner Custody Return';
      case OnDemandLedgerTxType.runnerSupplierCashOut:
        return isArabic
            ? 'خصم من العهدة (سداد كاش لمورد)'
            : 'Custody Paid to Supplier';
      case OnDemandLedgerTxType.runnerFeeAccrual:
        return isArabic ? 'إثبات أتعاب تجميع وتغليف' : 'Runner Task Fee Earned';
      case OnDemandLedgerTxType.runnerFeePayout:
        return isArabic ? 'صرف أتعاب للمندوب' : 'Runner Fee Payout';
      case OnDemandLedgerTxType.orderProfitRecognition:
        return isArabic
            ? 'إثبات صافي ربح أوردر توريد'
            : 'On-Demand Order Net Profit';
      case OnDemandLedgerTxType.orderProfitReversal:
        return isArabic
            ? 'قيد عكسي لربح أوردر مرتجع'
            : 'Order Profit Reversal';
    }
  }
}

class OnDemandLedgerModel extends Equatable {
  /// معرف حتمي فريد لمنع تكرار القيود تماماً (Idempotency Key)
  final String id;
  final OnDemandLedgerEntityType entityType;
  final String entityId;
  final String entityName;
  final OnDemandLedgerTxType txType;

  final String orderId;
  final int? orderNumber;

  /// مدين ودائن وصافي المبلغ الموجب
  final double debit;
  final double credit;
  final double amount;

  /// ربط القيود العكسية بالقيد الأصلي لمراجعة محاسبية كاملة
  final bool isReversal;
  final String reversesEntryId;

  final String paymentMethod;
  final String notes;
  final String createdBy;
  final DateTime timestamp;

  const OnDemandLedgerModel({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.entityName,
    required this.txType,
    this.orderId = '',
    this.orderNumber,
    this.debit = 0.0,
    this.credit = 0.0,
    required this.amount,
    this.isReversal = false,
    this.reversesEntryId = '',
    this.paymentMethod = 'Cash',
    this.notes = '',
    this.createdBy = 'system',
    required this.timestamp,
  });

  // =======================================================
  // مولدات المعرفات الحتمية (تمنع تكرار القيد حتى مع ضعف الإنترنت)
  // =======================================================

  static String supplierPendingId(String orderId, String supplierId) =>
      'sup_pending_${orderId}_$supplierId';

  static String supplierPayableReleaseId(String orderId, String supplierId) =>
      'sup_payable_${orderId}_$supplierId';

  static String supplierRunnerCashId(String orderId, String supplierId) =>
      'sup_runcash_${orderId}_$supplierId';

  static String runnerCashOutId(String orderId, String runnerId) =>
      'run_cashout_${orderId}_$runnerId';

  static String runnerFeeId(String orderId, String runnerId) =>
      'run_fee_${orderId}_$runnerId';

  static String orderProfitId(String orderId) => 'od_profit_$orderId';

  static String reversalId(String originalEntryId) => 'rev_$originalEntryId';

  factory OnDemandLedgerModel.fromJson(
      Map<String, dynamic> json,
      String documentId,
      ) {
    return OnDemandLedgerModel(
      id: documentId.isNotEmpty ? documentId : (json['id'] ?? '').toString(),
      entityType: OnDemandLedgerEntityType.fromString(
        json['entityType']?.toString(),
      ),
      entityId: (json['entityId'] ?? '').toString().trim(),
      entityName: (json['entityName'] ?? '').toString().trim(),
      txType: OnDemandLedgerTxType.fromString(json['txType']?.toString()),
      orderId: (json['orderId'] ?? '').toString().trim(),
      orderNumber: json['orderNumber'] == null
          ? null
          : odParseInt(json['orderNumber']),
      debit: odParseDouble(json['debit']),
      credit: odParseDouble(json['credit']),
      amount: odParseDouble(json['amount']),
      isReversal: odParseBool(json['isReversal'], defaultValue: false),
      reversesEntryId: (json['reversesEntryId'] ?? '').toString().trim(),
      paymentMethod: (json['paymentMethod'] ?? 'Cash').toString().trim(),
      notes: (json['notes'] ?? '').toString().trim(),
      createdBy: (json['createdBy'] ?? 'system').toString().trim(),
      timestamp: odParseDate(json['timestamp']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'entityType': entityType.name,
      'entityId': entityId,
      'entityName': entityName,
      'txType': txType.name,
      'orderId': orderId,
      'orderNumber': orderNumber,
      'debit': odRoundMoney(debit),
      'credit': odRoundMoney(credit),
      'amount': odRoundMoney(amount),
      'isReversal': isReversal,
      'reversesEntryId': reversesEntryId,
      'paymentMethod': paymentMethod,
      'notes': notes,
      'createdBy': createdBy,
      'timestamp': Timestamp.fromDate(timestamp),
    };
  }

  @override
  List<Object?> get props => [
    id,
    entityType,
    entityId,
    entityName,
    txType,
    orderId,
    orderNumber,
    debit,
    credit,
    amount,
    isReversal,
    reversesEntryId,
    paymentMethod,
    notes,
    createdBy,
    timestamp,
  ];
}