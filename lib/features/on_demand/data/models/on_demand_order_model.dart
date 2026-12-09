import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';

enum OnDemandOrderStatus {
  pending, // في طابور دفعة المورد القادمة (مسموح بها في firestore.rules)
  awaitingSupplier,
  supplierConfirmed,
  escalatedToBackup,
  rescueNeeded,
  runnerAssigned,
  pickedUpFromSupplier,
  qcVerified,
  shipped,
  delivered,
  cancelled,
  returned;

  static OnDemandOrderStatus fromString(String? raw) {
    switch ((raw ?? '').trim()) {
      case 'pending':
        return OnDemandOrderStatus.pending;
      case 'supplierConfirmed':
        return OnDemandOrderStatus.supplierConfirmed;
      case 'escalatedToBackup':
        return OnDemandOrderStatus.escalatedToBackup;
      case 'rescueNeeded':
        return OnDemandOrderStatus.rescueNeeded;
      case 'runnerAssigned':
        return OnDemandOrderStatus.runnerAssigned;
      case 'pickedUpFromSupplier':
        return OnDemandOrderStatus.pickedUpFromSupplier;
      case 'qcVerified':
        return OnDemandOrderStatus.qcVerified;
      case 'shipped':
        return OnDemandOrderStatus.shipped;
      case 'delivered':
        return OnDemandOrderStatus.delivered;
      case 'cancelled':
        return OnDemandOrderStatus.cancelled;
      case 'returned':
        return OnDemandOrderStatus.returned;
      default:
        return OnDemandOrderStatus.awaitingSupplier;
    }
  }

  /// نص الحالة الداخلي للأدمن والمناديب
  String adminLabel(bool isArabic) {
    switch (this) {
      case OnDemandOrderStatus.pending:
        return isArabic
            ? 'في طابور دفعة المورد'
            : 'Queued for Supplier Batch';
      case OnDemandOrderStatus.awaitingSupplier:
        return isArabic ? 'بانتظار رد المورد' : 'Awaiting Supplier';
      case OnDemandOrderStatus.supplierConfirmed:
        return isArabic
            ? 'أكد المورد — بانتظار تأكيد العميل'
            : 'Supplier Confirmed — Awaiting Client';
      case OnDemandOrderStatus.escalatedToBackup:
        return isArabic ? 'تم التصعيد لمورد بديل' : 'Escalated to Backup';
      case OnDemandOrderStatus.rescueNeeded:
        return isArabic ? 'يحتاج قرار / بديل ذكي' : 'Smart Rescue Needed';
      case OnDemandOrderStatus.runnerAssigned:
        return isArabic ? 'مؤكد — مُسنَد لمندوب التجميع' : 'Runner Assigned';
      case OnDemandOrderStatus.pickedUpFromSupplier:
        return isArabic ? 'تم الاستلام من المورد' : 'Picked Up';
      case OnDemandOrderStatus.qcVerified:
        return isArabic ? 'تم التغليف وتوثيق الجودة' : 'QC Verified';
      case OnDemandOrderStatus.shipped:
        return isArabic ? 'مع شركة الشحن' : 'Shipped';
      case OnDemandOrderStatus.delivered:
        return isArabic ? 'تم التسليم للعميل' : 'Delivered';
      case OnDemandOrderStatus.cancelled:
        return isArabic ? 'ملغي' : 'Cancelled';
      case OnDemandOrderStatus.returned:
        return isArabic ? 'مرتجع' : 'Returned';
    }
  }

  /// نص الحالة الاحترافي الذي يراه العميل (لغة المصداقية والشفافية)
  String customerLabel(bool isArabic) {
    switch (this) {
      case OnDemandOrderStatus.pending:
        return isArabic
            ? 'تم استلام طلبك — في انتظار أقرب جولة تأكيد يومية'
            : 'Order received — queued for next daily check';
      case OnDemandOrderStatus.awaitingSupplier:
      case OnDemandOrderStatus.escalatedToBackup:
      case OnDemandOrderStatus.rescueNeeded:
        return isArabic
            ? 'جاري تأكيد التوفر والسعر النهائي — سنتواصل معك عبر واتساب'
            : 'Verifying availability & final price — WhatsApp confirmation soon';
      case OnDemandOrderStatus.supplierConfirmed:
        return isArabic
            ? 'تم تأكيد التوفر — بانتظار موافقتك النهائية عبر واتساب'
            : 'Availability confirmed — awaiting your WhatsApp confirmation';
      case OnDemandOrderStatus.runnerAssigned:
      case OnDemandOrderStatus.pickedUpFromSupplier:
      case OnDemandOrderStatus.qcVerified:
        return isArabic
            ? 'تم تأكيد طلبك وجاري الفحص والتغليف للشحن'
            : 'Order confirmed — quality check & packaging';
      case OnDemandOrderStatus.shipped:
        return isArabic
            ? 'تم تسليم طلبك لشركة الشحن وفي الطريق إليك'
            : 'Shipped and on the way';
      case OnDemandOrderStatus.delivered:
        return isArabic ? 'تم التسليم بنجاح' : 'Delivered';
      case OnDemandOrderStatus.cancelled:
        return isArabic ? 'تم إلغاء الطلب' : 'Cancelled';
      case OnDemandOrderStatus.returned:
        return isArabic ? 'تم استرجاع الطلب' : 'Returned';
    }
  }
}

class OnDemandOrderItemModel extends Equatable {
  final String productId;
  final String productName;
  final String imageUrl;
  final String category;
  final int quantity;

  /// لقطة الأسعار اللحظية وقت الطلب
  final double unitSellingPrice;
  final double unitWholesaleCost;

  /// السعر الفعلي لو عدله المورد وقت التأكيد
  final double? actualUnitWholesaleCost;

  final String supplierId;
  final String supplierName;
  final bool isConsignment;

  /// قائمة الموردين الذين تم سؤالهم بالفعل لتفادي التكرار عند التصعيد
  final List<String> attemptedSupplierIds;

  /// pending | confirmed | priceChanged | unavailable | timedOut
  final String supplierItemStatus;
  final DateTime? confirmedAt;

  const OnDemandOrderItemModel({
    required this.productId,
    required this.productName,
    this.imageUrl = '',
    this.category = 'Uncategorized',
    required this.quantity,
    required this.unitSellingPrice,
    required this.unitWholesaleCost,
    this.actualUnitWholesaleCost,
    required this.supplierId,
    required this.supplierName,
    this.isConsignment = false,
    this.attemptedSupplierIds = const [],
    this.supplierItemStatus = 'pending',
    this.confirmedAt,
  });

  double get effectiveUnitWholesale =>
      odRoundMoney(actualUnitWholesaleCost ?? unitWholesaleCost);

  double get lineSellingTotal => odRoundMoney(unitSellingPrice * quantity);

  double get lineWholesaleTotal =>
      odRoundMoney(effectiveUnitWholesale * quantity);

  double get lineGrossMargin =>
      odRoundMoney(lineSellingTotal - lineWholesaleTotal);

  factory OnDemandOrderItemModel.fromJson(Map<String, dynamic> json) {
    return OnDemandOrderItemModel(
      productId: (json['productId'] ?? '').toString().trim(),
      productName: (json['productName'] ?? json['name'] ?? '').toString().trim(),
      imageUrl: (json['imageUrl'] ?? '').toString().trim(),
      category: (json['category'] ?? 'Uncategorized').toString().trim(),
      quantity: odParseInt(json['quantity'], defaultValue: 1),
      unitSellingPrice: odParseDouble(json['unitSellingPrice']),
      unitWholesaleCost: odParseDouble(json['unitWholesaleCost']),
      actualUnitWholesaleCost: json['actualUnitWholesaleCost'] == null
          ? null
          : odParseDouble(json['actualUnitWholesaleCost']),
      supplierId: (json['supplierId'] ?? '').toString().trim(),
      supplierName: (json['supplierName'] ?? '').toString().trim(),
      isConsignment: odParseBool(json['isConsignment'], defaultValue: false),
      attemptedSupplierIds: odParseStringList(json['attemptedSupplierIds']),
      supplierItemStatus:
      (json['supplierItemStatus'] ?? 'pending').toString().trim(),
      confirmedAt: odParseNullableDate(json['confirmedAt']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'productId': productId,
      'productName': productName,
      'imageUrl': imageUrl,
      'category': category,
      'quantity': quantity,
      'unitSellingPrice': odRoundMoney(unitSellingPrice),
      'unitWholesaleCost': odRoundMoney(unitWholesaleCost),
      'actualUnitWholesaleCost': actualUnitWholesaleCost == null
          ? null
          : odRoundMoney(actualUnitWholesaleCost!),
      'supplierId': supplierId,
      'supplierName': supplierName,
      'isConsignment': isConsignment,
      'attemptedSupplierIds': attemptedSupplierIds,
      'supplierItemStatus': supplierItemStatus,
      'confirmedAt':
      confirmedAt == null ? null : Timestamp.fromDate(confirmedAt!),
    };
  }

  OnDemandOrderItemModel copyWith({
    String? productId,
    String? productName,
    String? imageUrl,
    String? category,
    int? quantity,
    double? unitSellingPrice,
    double? unitWholesaleCost,
    double? actualUnitWholesaleCost,
    String? supplierId,
    String? supplierName,
    bool? isConsignment,
    List<String>? attemptedSupplierIds,
    String? supplierItemStatus,
    DateTime? confirmedAt,
  }) {
    return OnDemandOrderItemModel(
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      imageUrl: imageUrl ?? this.imageUrl,
      category: category ?? this.category,
      quantity: quantity ?? this.quantity,
      unitSellingPrice: unitSellingPrice ?? this.unitSellingPrice,
      unitWholesaleCost: unitWholesaleCost ?? this.unitWholesaleCost,
      actualUnitWholesaleCost:
      actualUnitWholesaleCost ?? this.actualUnitWholesaleCost,
      supplierId: supplierId ?? this.supplierId,
      supplierName: supplierName ?? this.supplierName,
      isConsignment: isConsignment ?? this.isConsignment,
      attemptedSupplierIds: attemptedSupplierIds ?? this.attemptedSupplierIds,
      supplierItemStatus: supplierItemStatus ?? this.supplierItemStatus,
      confirmedAt: confirmedAt ?? this.confirmedAt,
    );
  }

  @override
  List<Object?> get props => [
    productId,
    productName,
    imageUrl,
    category,
    quantity,
    unitSellingPrice,
    unitWholesaleCost,
    actualUnitWholesaleCost,
    supplierId,
    supplierName,
    isConsignment,
    attemptedSupplierIds,
    supplierItemStatus,
    confirmedAt,
  ];
}

class OnDemandOrderModel extends Equatable {
  final String id;
  final int orderNumber;

  /// رقم الأوردر الأصلي لو نتج عن تقسيم سلة مختلطة (مخزون + موردين)
  final String parentCartOrderId;

  final String userId;
  final String customerName;
  final String customerPhone;
  final String customerAddress;
  final Map<String, dynamic> shippingAddress;
  final String paymentMethod;

  final List<OnDemandOrderItemModel> items;
  final OnDemandOrderStatus status;
  final bool isConsignmentInstant;

  /// نظام الدفعات المجمعة للموردين (batch | urgent | consignment)
  final String inquiryMode;
  final String batchId;
  final String scheduledBatchSlot;

  /// خيار تجميع أو فصل الشحن في السلة المختلطة
  final bool combineWithStockShipment;
  final double extraSplitShippingFee;

  /// الحساب المالي المقفول للأوردر (دقة 100%)
  final double subtotalSelling;
  final double discountAmount;
  final double totalSellingAmount;
  final double totalWholesaleCost;
  final double runnerExpense;
  final double shippingExpense;
  final double otherExpenses;

  /// تأكيد العميل والعربون الذكي (مبالغ مقدمة — التزام حتى التنفيذ)
  final bool customerConfirmed;
  final DateTime? customerConfirmedAt;
  final double depositRequiredAmount;
  final double depositPaidAmount;
  final String depositReceiptUrl;
  final String depositReference;
  final bool depositVerified;

  /// بيانات المورد النشط والرابط السحري ومؤقت التصعيد SLA
  final String activeSupplierId;
  final String activeSupplierName;
  final String magicLinkToken;
  final DateTime? slaExpiresAt;
  final int escalationCount;
  final String supplierChangeReason;

  /// بيانات مندوب التجميع والتغليف وبوابة التوثيق الإجبارية QC
  final String assignedRunnerId;
  final String assignedRunnerName;
  final bool runnerPaidSupplierCash;
  final String qcPhotoUrl;
  final DateTime? qcPhotoCapturedAt;

  /// بيانات شركة الشحن وحالة Outbox للبوليصة
  final String waybillNumber;
  final String shippingCompanyName;
  final String waybillOutboxStatus; // none | pending | processing | success | failed

  /// أعلام منع التكرار المحاسبي (Idempotency Guards) + لقطة مالية مقفولة
  final String executionIdempotencyKey;
  final bool executionLocked;
  final Map<String, dynamic> financialSnapshot;
  final bool supplierPendingPosted;
  final bool supplierPayableReleased;
  final bool runnerFeePosted;
  final bool profitPostedToLedger;

  /// مقترحات بروتوكول البديل الذكي عند نفاد كل الموردين
  final List<String> rescueSuggestedProductIds;

  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deliveredAt;

  const OnDemandOrderModel({
    required this.id,
    required this.orderNumber,
    this.parentCartOrderId = '',
    required this.userId,
    required this.customerName,
    this.customerPhone = '',
    this.customerAddress = '',
    this.shippingAddress = const {},
    this.paymentMethod = 'Cash on Delivery',
    required this.items,
    this.status = OnDemandOrderStatus.pending,
    this.isConsignmentInstant = false,
    this.inquiryMode = 'batch',
    this.batchId = '',
    this.scheduledBatchSlot = '',
    this.combineWithStockShipment = true,
    this.extraSplitShippingFee = 0.0,
    required this.subtotalSelling,
    this.discountAmount = 0.0,
    required this.totalSellingAmount,
    required this.totalWholesaleCost,
    this.runnerExpense = 0.0,
    this.shippingExpense = 0.0,
    this.otherExpenses = 0.0,
    this.customerConfirmed = false,
    this.customerConfirmedAt,
    this.depositRequiredAmount = 0.0,
    this.depositPaidAmount = 0.0,
    this.depositReceiptUrl = '',
    this.depositReference = '',
    this.depositVerified = false,
    this.activeSupplierId = '',
    this.activeSupplierName = '',
    this.magicLinkToken = '',
    this.slaExpiresAt,
    this.escalationCount = 0,
    this.supplierChangeReason = '',
    this.assignedRunnerId = '',
    this.assignedRunnerName = '',
    this.runnerPaidSupplierCash = false,
    this.qcPhotoUrl = '',
    this.qcPhotoCapturedAt,
    this.waybillNumber = '',
    this.shippingCompanyName = '',
    this.waybillOutboxStatus = 'none',
    this.executionIdempotencyKey = '',
    this.executionLocked = false,
    this.financialSnapshot = const {},
    this.supplierPendingPosted = false,
    this.supplierPayableReleased = false,
    this.runnerFeePosted = false,
    this.profitPostedToLedger = false,
    this.rescueSuggestedProductIds = const [],
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
    this.deliveredAt,
  });

  /// صافي الربح الحقيقي للأوردر بعد خصم الجملة والمندوب والشحن وأي مصاريف
  double get netProfit => odRoundMoney(
    totalSellingAmount -
        totalWholesaleCost -
        runnerExpense -
        shippingExpense -
        otherExpenses,
  );

  /// المتبقي للتحصيل عند الاستلام بعد خصم العربون المدفوع والموثق
  double get remainingCodAmount => odRoundMoney(
    (totalSellingAmount - (depositVerified ? depositPaidAmount : 0.0))
        .clamp(0.0, double.infinity)
        .toDouble(),
  );

  /// كود الأوردر المنسق (OD-1001)
  String get displayCode => 'OD-$orderNumber';

  /// هل الأوردر منتظر في طابور دفعة المورد القادمة؟
  bool get isQueuedForBatch => status == OnDemandOrderStatus.pending;

  /// هل أكد المورد وما زال الأوردر بانتظار موافقة العميل قبل التنفيذ المالي؟
  bool get isWaitingCustomerConfirmation =>
      status == OnDemandOrderStatus.supplierConfirmed && !customerConfirmed;

  /// هل يتطلب عربوناً لم يُوثّق بعد قبل التنفيذ؟
  bool get needsDepositBeforeExecution =>
      depositRequiredAmount > 0 && !depositVerified;

  /// هل الأوردر جاهز لضغطة «العميل أكد — تنفيذ»؟
  bool get isReadyForExecution =>
      status == OnDemandOrderStatus.supplierConfirmed &&
          !needsDepositBeforeExecution &&
          !executionLocked;

  /// هل انتهت مهلة رد المورد SLA ويستحق التصعيد التلقائي؟
  bool get isSlaExpired {
    if (slaExpiresAt == null) return false;
    if (status != OnDemandOrderStatus.awaitingSupplier &&
        status != OnDemandOrderStatus.escalatedToBackup) {
      return false;
    }
    return DateTime.now().isAfter(slaExpiresAt!);
  }

  /// هل تم استيفاء بوابة توثيق الجودة الإجبارية قبل الشحن؟
  bool get hasQcPhoto => qcPhotoUrl.trim().isNotEmpty;

  factory OnDemandOrderModel.fromJson(
      Map<String, dynamic> json,
      String documentId,
      ) {
    final List<OnDemandOrderItemModel> parsedItems = [];
    if (json['items'] is List) {
      for (final raw in (json['items'] as List)) {
        if (raw is Map) {
          parsedItems.add(
            OnDemandOrderItemModel.fromJson(Map<String, dynamic>.from(raw)),
          );
        }
      }
    }

    final Map<String, dynamic> parsedShipping = json['shippingAddress'] is Map
        ? Map<String, dynamic>.from(json['shippingAddress'] as Map)
        : const {};

    final Map<String, dynamic> parsedSnapshot = json['financialSnapshot'] is Map
        ? Map<String, dynamic>.from(json['financialSnapshot'] as Map)
        : const {};

    return OnDemandOrderModel(
      id: documentId.isNotEmpty ? documentId : (json['id'] ?? '').toString(),
      orderNumber: odParseInt(json['orderNumber'], defaultValue: 1000),
      parentCartOrderId: (json['parentCartOrderId'] ?? '').toString().trim(),
      userId: (json['userId'] ?? 'guest').toString().trim(),
      customerName: (json['customerName'] ?? 'عميل').toString().trim(),
      customerPhone: (json['customerPhone'] ?? '').toString().trim(),
      customerAddress: (json['customerAddress'] ?? '').toString().trim(),
      shippingAddress: parsedShipping,
      paymentMethod:
      (json['paymentMethod'] ?? 'Cash on Delivery').toString().trim(),
      items: parsedItems,
      status: OnDemandOrderStatus.fromString(json['status']?.toString()),
      isConsignmentInstant:
      odParseBool(json['isConsignmentInstant'], defaultValue: false),
      inquiryMode: (json['inquiryMode'] ?? 'batch').toString().trim(),
      batchId: (json['batchId'] ?? '').toString().trim(),
      scheduledBatchSlot:
      (json['scheduledBatchSlot'] ?? '').toString().trim(),
      combineWithStockShipment:
      odParseBool(json['combineWithStockShipment'], defaultValue: true),
      extraSplitShippingFee: odParseDouble(json['extraSplitShippingFee']),
      subtotalSelling: odParseDouble(json['subtotalSelling']),
      discountAmount: odParseDouble(json['discountAmount']),
      totalSellingAmount: odParseDouble(json['totalSellingAmount']),
      totalWholesaleCost: odParseDouble(json['totalWholesaleCost']),
      runnerExpense: odParseDouble(json['runnerExpense']),
      shippingExpense: odParseDouble(json['shippingExpense']),
      otherExpenses: odParseDouble(json['otherExpenses']),
      customerConfirmed:
      odParseBool(json['customerConfirmed'], defaultValue: false),
      customerConfirmedAt: odParseNullableDate(json['customerConfirmedAt']),
      depositRequiredAmount: odParseDouble(json['depositRequiredAmount']),
      depositPaidAmount: odParseDouble(json['depositPaidAmount']),
      depositReceiptUrl: (json['depositReceiptUrl'] ?? '').toString().trim(),
      depositReference: (json['depositReference'] ?? '').toString().trim(),
      depositVerified:
      odParseBool(json['depositVerified'], defaultValue: false),
      activeSupplierId: (json['activeSupplierId'] ?? '').toString().trim(),
      activeSupplierName: (json['activeSupplierName'] ?? '').toString().trim(),
      magicLinkToken: (json['magicLinkToken'] ?? '').toString().trim(),
      slaExpiresAt: odParseNullableDate(json['slaExpiresAt']),
      escalationCount: odParseInt(json['escalationCount']),
      supplierChangeReason:
      (json['supplierChangeReason'] ?? '').toString().trim(),
      assignedRunnerId: (json['assignedRunnerId'] ?? '').toString().trim(),
      assignedRunnerName: (json['assignedRunnerName'] ?? '').toString().trim(),
      runnerPaidSupplierCash:
      odParseBool(json['runnerPaidSupplierCash'], defaultValue: false),
      qcPhotoUrl: (json['qcPhotoUrl'] ?? '').toString().trim(),
      qcPhotoCapturedAt: odParseNullableDate(json['qcPhotoCapturedAt']),
      waybillNumber: (json['waybillNumber'] ?? '').toString().trim(),
      shippingCompanyName:
      (json['shippingCompanyName'] ?? '').toString().trim(),
      waybillOutboxStatus:
      (json['waybillOutboxStatus'] ?? 'none').toString().trim(),
      executionIdempotencyKey:
      (json['executionIdempotencyKey'] ?? '').toString().trim(),
      executionLocked:
      odParseBool(json['executionLocked'], defaultValue: false),
      financialSnapshot: parsedSnapshot,
      supplierPendingPosted:
      odParseBool(json['supplierPendingPosted'], defaultValue: false),
      supplierPayableReleased:
      odParseBool(json['supplierPayableReleased'], defaultValue: false),
      runnerFeePosted:
      odParseBool(json['runnerFeePosted'], defaultValue: false),
      profitPostedToLedger:
      odParseBool(json['profitPostedToLedger'], defaultValue: false),
      rescueSuggestedProductIds:
      odParseStringList(json['rescueSuggestedProductIds']),
      notes: (json['notes'] ?? '').toString().trim(),
      createdAt: odParseDate(json['createdAt']),
      updatedAt: odParseDate(json['updatedAt']),
      deliveredAt: odParseNullableDate(json['deliveredAt']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'orderNumber': orderNumber,
      'parentCartOrderId': parentCartOrderId,
      'userId': userId,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'customerAddress': customerAddress,
      'shippingAddress': shippingAddress,
      'paymentMethod': paymentMethod,
      'items': items.map((i) => i.toJson()).toList(),
      'status': status.name,
      'isConsignmentInstant': isConsignmentInstant,
      'inquiryMode': inquiryMode,
      'batchId': batchId,
      'scheduledBatchSlot': scheduledBatchSlot,
      'combineWithStockShipment': combineWithStockShipment,
      'extraSplitShippingFee': odRoundMoney(extraSplitShippingFee),
      'subtotalSelling': odRoundMoney(subtotalSelling),
      'discountAmount': odRoundMoney(discountAmount),
      'totalSellingAmount': odRoundMoney(totalSellingAmount),
      'totalWholesaleCost': odRoundMoney(totalWholesaleCost),
      'runnerExpense': odRoundMoney(runnerExpense),
      'shippingExpense': odRoundMoney(shippingExpense),
      'otherExpenses': odRoundMoney(otherExpenses),
      'netProfit': netProfit,
      'customerConfirmed': customerConfirmed,
      'customerConfirmedAt': customerConfirmedAt == null
          ? null
          : Timestamp.fromDate(customerConfirmedAt!),
      'depositRequiredAmount': odRoundMoney(depositRequiredAmount),
      'depositPaidAmount': odRoundMoney(depositPaidAmount),
      'depositReceiptUrl': depositReceiptUrl,
      'depositReference': depositReference,
      'depositVerified': depositVerified,
      'activeSupplierId': activeSupplierId,
      'activeSupplierName': activeSupplierName,
      'magicLinkToken': magicLinkToken,
      'slaExpiresAt':
      slaExpiresAt == null ? null : Timestamp.fromDate(slaExpiresAt!),
      'escalationCount': escalationCount,
      'supplierChangeReason': supplierChangeReason,
      'assignedRunnerId': assignedRunnerId,
      'assignedRunnerName': assignedRunnerName,
      'runnerPaidSupplierCash': runnerPaidSupplierCash,
      'qcPhotoUrl': qcPhotoUrl,
      'qcPhotoCapturedAt': qcPhotoCapturedAt == null
          ? null
          : Timestamp.fromDate(qcPhotoCapturedAt!),
      'waybillNumber': waybillNumber,
      'shippingCompanyName': shippingCompanyName,
      'waybillOutboxStatus': waybillOutboxStatus,
      'executionIdempotencyKey': executionIdempotencyKey,
      'executionLocked': executionLocked,
      'financialSnapshot': financialSnapshot,
      'supplierPendingPosted': supplierPendingPosted,
      'supplierPayableReleased': supplierPayableReleased,
      'runnerFeePosted': runnerFeePosted,
      'profitPostedToLedger': profitPostedToLedger,
      'rescueSuggestedProductIds': rescueSuggestedProductIds,
      'notes': notes,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
      'deliveredAt':
      deliveredAt == null ? null : Timestamp.fromDate(deliveredAt!),
    };
  }

  OnDemandOrderModel copyWith({
    String? id,
    int? orderNumber,
    String? parentCartOrderId,
    String? userId,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
    Map<String, dynamic>? shippingAddress,
    String? paymentMethod,
    List<OnDemandOrderItemModel>? items,
    OnDemandOrderStatus? status,
    bool? isConsignmentInstant,
    String? inquiryMode,
    String? batchId,
    String? scheduledBatchSlot,
    bool? combineWithStockShipment,
    double? extraSplitShippingFee,
    double? subtotalSelling,
    double? discountAmount,
    double? totalSellingAmount,
    double? totalWholesaleCost,
    double? runnerExpense,
    double? shippingExpense,
    double? otherExpenses,
    bool? customerConfirmed,
    DateTime? customerConfirmedAt,
    double? depositRequiredAmount,
    double? depositPaidAmount,
    String? depositReceiptUrl,
    String? depositReference,
    bool? depositVerified,
    String? activeSupplierId,
    String? activeSupplierName,
    String? magicLinkToken,
    DateTime? slaExpiresAt,
    int? escalationCount,
    String? supplierChangeReason,
    String? assignedRunnerId,
    String? assignedRunnerName,
    bool? runnerPaidSupplierCash,
    String? qcPhotoUrl,
    DateTime? qcPhotoCapturedAt,
    String? waybillNumber,
    String? shippingCompanyName,
    String? waybillOutboxStatus,
    String? executionIdempotencyKey,
    bool? executionLocked,
    Map<String, dynamic>? financialSnapshot,
    bool? supplierPendingPosted,
    bool? supplierPayableReleased,
    bool? runnerFeePosted,
    bool? profitPostedToLedger,
    List<String>? rescueSuggestedProductIds,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deliveredAt,
  }) {
    return OnDemandOrderModel(
      id: id ?? this.id,
      orderNumber: orderNumber ?? this.orderNumber,
      parentCartOrderId: parentCartOrderId ?? this.parentCartOrderId,
      userId: userId ?? this.userId,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      customerAddress: customerAddress ?? this.customerAddress,
      shippingAddress: shippingAddress ?? this.shippingAddress,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      items: items ?? this.items,
      status: status ?? this.status,
      isConsignmentInstant: isConsignmentInstant ?? this.isConsignmentInstant,
      inquiryMode: inquiryMode ?? this.inquiryMode,
      batchId: batchId ?? this.batchId,
      scheduledBatchSlot: scheduledBatchSlot ?? this.scheduledBatchSlot,
      combineWithStockShipment:
      combineWithStockShipment ?? this.combineWithStockShipment,
      extraSplitShippingFee:
      extraSplitShippingFee ?? this.extraSplitShippingFee,
      subtotalSelling: subtotalSelling ?? this.subtotalSelling,
      discountAmount: discountAmount ?? this.discountAmount,
      totalSellingAmount: totalSellingAmount ?? this.totalSellingAmount,
      totalWholesaleCost: totalWholesaleCost ?? this.totalWholesaleCost,
      runnerExpense: runnerExpense ?? this.runnerExpense,
      shippingExpense: shippingExpense ?? this.shippingExpense,
      otherExpenses: otherExpenses ?? this.otherExpenses,
      customerConfirmed: customerConfirmed ?? this.customerConfirmed,
      customerConfirmedAt: customerConfirmedAt ?? this.customerConfirmedAt,
      depositRequiredAmount:
      depositRequiredAmount ?? this.depositRequiredAmount,
      depositPaidAmount: depositPaidAmount ?? this.depositPaidAmount,
      depositReceiptUrl: depositReceiptUrl ?? this.depositReceiptUrl,
      depositReference: depositReference ?? this.depositReference,
      depositVerified: depositVerified ?? this.depositVerified,
      activeSupplierId: activeSupplierId ?? this.activeSupplierId,
      activeSupplierName: activeSupplierName ?? this.activeSupplierName,
      magicLinkToken: magicLinkToken ?? this.magicLinkToken,
      slaExpiresAt: slaExpiresAt ?? this.slaExpiresAt,
      escalationCount: escalationCount ?? this.escalationCount,
      supplierChangeReason: supplierChangeReason ?? this.supplierChangeReason,
      assignedRunnerId: assignedRunnerId ?? this.assignedRunnerId,
      assignedRunnerName: assignedRunnerName ?? this.assignedRunnerName,
      runnerPaidSupplierCash:
      runnerPaidSupplierCash ?? this.runnerPaidSupplierCash,
      qcPhotoUrl: qcPhotoUrl ?? this.qcPhotoUrl,
      qcPhotoCapturedAt: qcPhotoCapturedAt ?? this.qcPhotoCapturedAt,
      waybillNumber: waybillNumber ?? this.waybillNumber,
      shippingCompanyName: shippingCompanyName ?? this.shippingCompanyName,
      waybillOutboxStatus: waybillOutboxStatus ?? this.waybillOutboxStatus,
      executionIdempotencyKey:
      executionIdempotencyKey ?? this.executionIdempotencyKey,
      executionLocked: executionLocked ?? this.executionLocked,
      financialSnapshot: financialSnapshot ?? this.financialSnapshot,
      supplierPendingPosted:
      supplierPendingPosted ?? this.supplierPendingPosted,
      supplierPayableReleased:
      supplierPayableReleased ?? this.supplierPayableReleased,
      runnerFeePosted: runnerFeePosted ?? this.runnerFeePosted,
      profitPostedToLedger: profitPostedToLedger ?? this.profitPostedToLedger,
      rescueSuggestedProductIds:
      rescueSuggestedProductIds ?? this.rescueSuggestedProductIds,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deliveredAt: deliveredAt ?? this.deliveredAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    orderNumber,
    parentCartOrderId,
    userId,
    customerName,
    customerPhone,
    customerAddress,
    shippingAddress,
    paymentMethod,
    items,
    status,
    isConsignmentInstant,
    inquiryMode,
    batchId,
    scheduledBatchSlot,
    combineWithStockShipment,
    extraSplitShippingFee,
    subtotalSelling,
    discountAmount,
    totalSellingAmount,
    totalWholesaleCost,
    runnerExpense,
    shippingExpense,
    otherExpenses,
    customerConfirmed,
    customerConfirmedAt,
    depositRequiredAmount,
    depositPaidAmount,
    depositReceiptUrl,
    depositReference,
    depositVerified,
    activeSupplierId,
    activeSupplierName,
    magicLinkToken,
    slaExpiresAt,
    escalationCount,
    supplierChangeReason,
    assignedRunnerId,
    assignedRunnerName,
    runnerPaidSupplierCash,
    qcPhotoUrl,
    qcPhotoCapturedAt,
    waybillNumber,
    shippingCompanyName,
    waybillOutboxStatus,
    executionIdempotencyKey,
    executionLocked,
    financialSnapshot,
    supplierPendingPosted,
    supplierPayableReleased,
    runnerFeePosted,
    profitPostedToLedger,
    rescueSuggestedProductIds,
    notes,
    createdAt,
    updatedAt,
    deliveredAt,
  ];
}