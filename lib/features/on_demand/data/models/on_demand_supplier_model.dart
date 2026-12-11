import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';

enum CatalogSourceType {
  telegramChannel,
  telegramForward,
  googleSheet,
  manualBatch;

  static CatalogSourceType fromString(String? raw) {
    switch ((raw ?? '').trim()) {
      case 'telegramChannel':
        return CatalogSourceType.telegramChannel;
      case 'telegramForward':
      case 'telegramBot':
      case 'whatsappBot':
        return CatalogSourceType.telegramForward;
      case 'googleSheet':
        return CatalogSourceType.googleSheet;
      default:
        return CatalogSourceType.manualBatch;
    }
  }

  String label(bool isArabic) {
    switch (this) {
      case CatalogSourceType.telegramChannel:
        return isArabic
            ? 'قناة تيليجرام (سحب تلقائي)'
            : 'Telegram Channel (Auto Sync)';
      case CatalogSourceType.telegramForward:
        return isArabic
            ? 'توجيه رسائل لبوت التليجرام'
            : 'Telegram Bot Forward';
      case CatalogSourceType.googleSheet:
        return isArabic
            ? 'ملف Google Sheet (مزامنة حية)'
            : 'Google Sheet (Live Sync)';
      case CatalogSourceType.manualBatch:
        return isArabic
            ? 'رفع جماعي بالذكاء الاصطناعي'
            : 'Manual AI Batch Upload';
    }
  }
}

enum SupplierContactChannel {
  telegramBot,
  whatsappMagicLink,
  whatsappDirect,
  both;

  static SupplierContactChannel fromString(String? raw) {
    switch ((raw ?? '').trim()) {
      case 'telegramBot':
        return SupplierContactChannel.telegramBot;
      case 'whatsappDirect':
        return SupplierContactChannel.whatsappDirect;
      case 'both':
        return SupplierContactChannel.both;
      default:
        return SupplierContactChannel.whatsappMagicLink;
    }
  }

  String label(bool isArabic) {
    switch (this) {
      case SupplierContactChannel.telegramBot:
        return isArabic
            ? 'بوت تيليجرام تفاعلي (تلقائي 100%)'
            : 'Telegram Interactive Bot (100% Auto)';
      case SupplierContactChannel.whatsappMagicLink:
        return isArabic
            ? 'واتساب + رابط سحري'
            : 'WhatsApp + Magic Link';
      case SupplierContactChannel.whatsappDirect:
        return isArabic
            ? 'واتساب / اتصال مباشر (رد يدوي سريع)'
            : 'Direct WhatsApp / Call (Manual Entry)';
      case SupplierContactChannel.both:
        return isArabic
            ? 'تيليجرام أولاً + واتساب احتياطي'
            : 'Telegram Primary + WhatsApp Fallback';
    }
  }
}

class OnDemandSupplierModel extends Equatable {
  final String id;
  final String name;
  final String phone;
  final String whatsappNumber;
  final String address;
  final String pickupArea;
  final String notes;

  /// ربط حساب المورد بدفتر الموردين الرئيسي (suppliers / partners) لتوحيد الذمة المالية
  final String linkedPartnerId;

  /// إعدادات الدفعات المجمّعة للمورد (حتى لا نزعجه مع كل طلب فردي)
  final bool useBatchInquiry;
  final List<String> batchScheduleSlots; // إن كانت فارغة يرث المواعيد العامة من الإعدادات
  final double? urgentThresholdEgp; // إن كانت null يرث الحد العام للاستعلام الفوري

  /// إعدادات الأتمتة والربط بالبوتات
  final CatalogSourceType catalogSourceType;
  final SupplierContactChannel contactChannel;
  final String telegramChatId;
  final String telegramSourceChannelId;
  final String googleSheetUrl;
  final bool autoSyncEnabled;
  final DateTime? lastSyncAt;
  final String lastMessageHash;

  /// المندوب المسؤول عن التجميع والتغليف من هذا المورد
  final String assignedRunnerId;
  final String assignedRunnerName;

  /// قواعد تسعير اختيارية خاصة بهذا المورد فقط (تتجاوز القواعد العامة)
  final double? customProfitPercent;
  final double? customMinProfitFloorEgp;

  /// تقييم التزام المورد (يُستخدم لترتيب الموردين تلقائياً)
  final int totalOrdersAssigned;
  final int totalOrdersConfirmed;
  final int totalOrdersRejected;
  final int totalOrdersTimedOut;

  /// المحاسبة ذات الخانتين (مستحق معلق + واجب السداد)
  final double pendingBalance;
  final double payableBalance;
  final double totalPaidHistorically;

  /// مفتاح الإيقاف الفوري والأرشفة الآمنة
  final bool isActive;
  final bool isArchived;
  final DateTime createdAt;
  final DateTime updatedAt;

  const OnDemandSupplierModel({
    required this.id,
    required this.name,
    this.phone = '',
    this.whatsappNumber = '',
    this.address = '',
    this.pickupArea = '',
    this.notes = '',
    this.linkedPartnerId = '',
    this.useBatchInquiry = true,
    this.batchScheduleSlots = const [],
    this.urgentThresholdEgp,
    this.catalogSourceType = CatalogSourceType.telegramForward,
    this.contactChannel = SupplierContactChannel.both,
    this.telegramChatId = '',
    this.telegramSourceChannelId = '',
    this.googleSheetUrl = '',
    this.autoSyncEnabled = true,
    this.lastSyncAt,
    this.lastMessageHash = '',
    this.assignedRunnerId = '',
    this.assignedRunnerName = '',
    this.customProfitPercent,
    this.customMinProfitFloorEgp,
    this.totalOrdersAssigned = 0,
    this.totalOrdersConfirmed = 0,
    this.totalOrdersRejected = 0,
    this.totalOrdersTimedOut = 0,
    this.pendingBalance = 0.0,
    this.payableBalance = 0.0,
    this.totalPaidHistorically = 0.0,
    this.isActive = true,
    this.isArchived = false,
    required this.createdAt,
    required this.updatedAt,
  });

  /// نسبة التزام المورد (من 0 إلى 100) — تبدأ 85 للمورد الجديد كرصيد ثقة مبدئي
  double get reliabilityScore {
    if (totalOrdersAssigned <= 0) return 85.0;
    final double confirmedRatio =
        (totalOrdersConfirmed / totalOrdersAssigned) * 100.0;
    final double timeoutPenalty =
        (totalOrdersTimedOut / totalOrdersAssigned) * 15.0;
    final double score = (confirmedRatio - timeoutPenalty).clamp(0.0, 100.0);
    return odRoundMoney(score);
  }

  /// إجمالي المستحق للمورد (المعلق + واجب السداد)
  double get totalBalance => odRoundMoney(pendingBalance + payableBalance);

  /// هل المورد جاهز للتأكيد التلقائي عبر بوت التليجرام؟
  bool get supportsTelegramBot =>
      telegramChatId.trim().isNotEmpty &&
          (contactChannel == SupplierContactChannel.telegramBot ||
              contactChannel == SupplierContactChannel.both);

  /// المواعيد الفعلية لدفعات الاستعلام (الخاصة بالمورد أو الموروثة من الإعدادات العامة)
  List<String> effectiveBatchSlots(List<String> globalDefaultSlots) {
    return batchScheduleSlots.isNotEmpty
        ? batchScheduleSlots
        : globalDefaultSlots;
  }

  /// الحد الفعلي للاستعلام الفوري العاجل
  double effectiveUrgentThreshold(double globalDefaultThreshold) {
    return (urgentThresholdEgp != null && urgentThresholdEgp! > 0)
        ? urgentThresholdEgp!
        : globalDefaultThreshold;
  }

  factory OnDemandSupplierModel.fromJson(
      Map<String, dynamic> json,
      String documentId,
      ) {
    final List<String> parsedSlots = [];
    if (json['batchScheduleSlots'] is List) {
      for (final s in (json['batchScheduleSlots'] as List)) {
        final str = s.toString().trim();
        if (RegExp(r'^\d{2}:\d{2}$').hasMatch(str)) {
          parsedSlots.add(str);
        }
      }
    }

    return OnDemandSupplierModel(
      id: documentId.isNotEmpty ? documentId : (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString().trim(),
      phone: (json['phone'] ?? '').toString().trim(),
      whatsappNumber:
      (json['whatsappNumber'] ?? json['phone'] ?? '').toString().trim(),
      address: (json['address'] ?? '').toString().trim(),
      pickupArea: (json['pickupArea'] ?? '').toString().trim(),
      notes: (json['notes'] ?? '').toString().trim(),
      linkedPartnerId: (json['linkedPartnerId'] ?? '').toString().trim(),
      useBatchInquiry: odParseBool(json['useBatchInquiry'], defaultValue: true),
      batchScheduleSlots: parsedSlots,
      urgentThresholdEgp: json['urgentThresholdEgp'] == null
          ? null
          : odParseDouble(json['urgentThresholdEgp']),
      catalogSourceType:
      CatalogSourceType.fromString(json['catalogSourceType']?.toString()),
      contactChannel:
      SupplierContactChannel.fromString(json['contactChannel']?.toString()),
      telegramChatId: (json['telegramChatId'] ?? '').toString().trim(),
      telegramSourceChannelId:
      (json['telegramSourceChannelId'] ?? '').toString().trim(),
      googleSheetUrl: (json['googleSheetUrl'] ?? '').toString().trim(),
      autoSyncEnabled: odParseBool(json['autoSyncEnabled'], defaultValue: true),
      lastSyncAt: odParseNullableDate(json['lastSyncAt']),
      lastMessageHash: (json['lastMessageHash'] ?? '').toString().trim(),
      assignedRunnerId: (json['assignedRunnerId'] ?? '').toString().trim(),
      assignedRunnerName: (json['assignedRunnerName'] ?? '').toString().trim(),
      customProfitPercent: json['customProfitPercent'] == null
          ? null
          : odParseDouble(json['customProfitPercent']),
      customMinProfitFloorEgp: json['customMinProfitFloorEgp'] == null
          ? null
          : odParseDouble(json['customMinProfitFloorEgp']),
      totalOrdersAssigned: odParseInt(json['totalOrdersAssigned']),
      totalOrdersConfirmed: odParseInt(json['totalOrdersConfirmed']),
      totalOrdersRejected: odParseInt(json['totalOrdersRejected']),
      totalOrdersTimedOut: odParseInt(json['totalOrdersTimedOut']),
      pendingBalance: odParseDouble(json['pendingBalance']),
      payableBalance: odParseDouble(json['payableBalance']),
      totalPaidHistorically: odParseDouble(json['totalPaidHistorically']),
      isActive: odParseBool(json['isActive'], defaultValue: true),
      isArchived: odParseBool(json['isArchived'], defaultValue: false),
      createdAt: odParseDate(json['createdAt']),
      updatedAt: odParseDate(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'whatsappNumber': whatsappNumber,
      'address': address,
      'pickupArea': pickupArea,
      'notes': notes,
      'linkedPartnerId': linkedPartnerId,
      'useBatchInquiry': useBatchInquiry,
      'batchScheduleSlots': batchScheduleSlots,
      'urgentThresholdEgp': urgentThresholdEgp == null
          ? null
          : odRoundMoney(urgentThresholdEgp!),
      'catalogSourceType': catalogSourceType.name,
      'contactChannel': contactChannel.name,
      'telegramChatId': telegramChatId,
      'telegramSourceChannelId': telegramSourceChannelId,
      'googleSheetUrl': googleSheetUrl,
      'autoSyncEnabled': autoSyncEnabled,
      'lastSyncAt':
      lastSyncAt == null ? null : Timestamp.fromDate(lastSyncAt!),
      'lastMessageHash': lastMessageHash,
      'assignedRunnerId': assignedRunnerId,
      'assignedRunnerName': assignedRunnerName,
      'customProfitPercent': customProfitPercent == null
          ? null
          : odRoundMoney(customProfitPercent!),
      'customMinProfitFloorEgp': customMinProfitFloorEgp == null
          ? null
          : odRoundMoney(customMinProfitFloorEgp!),
      'totalOrdersAssigned': totalOrdersAssigned,
      'totalOrdersConfirmed': totalOrdersConfirmed,
      'totalOrdersRejected': totalOrdersRejected,
      'totalOrdersTimedOut': totalOrdersTimedOut,
      'pendingBalance': odRoundMoney(pendingBalance),
      'payableBalance': odRoundMoney(payableBalance),
      'totalPaidHistorically': odRoundMoney(totalPaidHistorically),
      'isActive': isActive,
      'isArchived': isArchived,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  OnDemandSupplierModel copyWith({
    String? id,
    String? name,
    String? phone,
    String? whatsappNumber,
    String? address,
    String? pickupArea,
    String? notes,
    String? linkedPartnerId,
    bool? useBatchInquiry,
    List<String>? batchScheduleSlots,
    double? urgentThresholdEgp,
    bool clearUrgentThresholdEgp = false,
    CatalogSourceType? catalogSourceType,
    SupplierContactChannel? contactChannel,
    String? telegramChatId,
    String? telegramSourceChannelId,
    String? googleSheetUrl,
    bool? autoSyncEnabled,
    DateTime? lastSyncAt,
    String? lastMessageHash,
    String? assignedRunnerId,
    String? assignedRunnerName,
    double? customProfitPercent,
    bool clearCustomProfitPercent = false,
    double? customMinProfitFloorEgp,
    bool clearCustomMinProfitFloorEgp = false,
    int? totalOrdersAssigned,
    int? totalOrdersConfirmed,
    int? totalOrdersRejected,
    int? totalOrdersTimedOut,
    double? pendingBalance,
    double? payableBalance,
    double? totalPaidHistorically,
    bool? isActive,
    bool? isArchived,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return OnDemandSupplierModel(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      whatsappNumber: whatsappNumber ?? this.whatsappNumber,
      address: address ?? this.address,
      pickupArea: pickupArea ?? this.pickupArea,
      notes: notes ?? this.notes,
      linkedPartnerId: linkedPartnerId ?? this.linkedPartnerId,
      useBatchInquiry: useBatchInquiry ?? this.useBatchInquiry,
      batchScheduleSlots: batchScheduleSlots ?? this.batchScheduleSlots,
      urgentThresholdEgp: clearUrgentThresholdEgp
          ? null
          : (urgentThresholdEgp ?? this.urgentThresholdEgp),
      catalogSourceType: catalogSourceType ?? this.catalogSourceType,
      contactChannel: contactChannel ?? this.contactChannel,
      telegramChatId: telegramChatId ?? this.telegramChatId,
      telegramSourceChannelId:
      telegramSourceChannelId ?? this.telegramSourceChannelId,
      googleSheetUrl: googleSheetUrl ?? this.googleSheetUrl,
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      lastMessageHash: lastMessageHash ?? this.lastMessageHash,
      assignedRunnerId: assignedRunnerId ?? this.assignedRunnerId,
      assignedRunnerName: assignedRunnerName ?? this.assignedRunnerName,
      customProfitPercent: clearCustomProfitPercent
          ? null
          : (customProfitPercent ?? this.customProfitPercent),
      customMinProfitFloorEgp: clearCustomMinProfitFloorEgp
          ? null
          : (customMinProfitFloorEgp ?? this.customMinProfitFloorEgp),
      totalOrdersAssigned: totalOrdersAssigned ?? this.totalOrdersAssigned,
      totalOrdersConfirmed: totalOrdersConfirmed ?? this.totalOrdersConfirmed,
      totalOrdersRejected: totalOrdersRejected ?? this.totalOrdersRejected,
      totalOrdersTimedOut: totalOrdersTimedOut ?? this.totalOrdersTimedOut,
      pendingBalance: pendingBalance ?? this.pendingBalance,
      payableBalance: payableBalance ?? this.payableBalance,
      totalPaidHistorically:
      totalPaidHistorically ?? this.totalPaidHistorically,
      isActive: isActive ?? this.isActive,
      isArchived: isArchived ?? this.isArchived,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    phone,
    whatsappNumber,
    address,
    pickupArea,
    notes,
    linkedPartnerId,
    useBatchInquiry,
    batchScheduleSlots,
    urgentThresholdEgp,
    catalogSourceType,
    contactChannel,
    telegramChatId,
    telegramSourceChannelId,
    googleSheetUrl,
    autoSyncEnabled,
    lastSyncAt,
    lastMessageHash,
    assignedRunnerId,
    assignedRunnerName,
    customProfitPercent,
    customMinProfitFloorEgp,
    totalOrdersAssigned,
    totalOrdersConfirmed,
    totalOrdersRejected,
    totalOrdersTimedOut,
    pendingBalance,
    payableBalance,
    totalPaidHistorically,
    isActive,
    isArchived,
    createdAt,
    updatedAt,
  ];
}