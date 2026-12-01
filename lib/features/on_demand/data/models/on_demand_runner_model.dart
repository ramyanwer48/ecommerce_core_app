import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';

class OnDemandRunnerModel extends Equatable {
  final String id;
  final String name;
  final String phone;

  /// معرف تيليجرام المندوب لاستلام مهام التجميع وإرسال صورة التغليف للبوت
  final String telegramChatId;

  /// المناطق التي يغطيها المندوب
  final List<String> assignedAreas;

  /// أجر المشوار / التغليف الافتراضي لهذا المندوب
  final double defaultTaskFeeEgp;

  /// رصيد العهدة النقدية الحالية مع المندوب:
  /// موجب = فلوس عهدة في يد المندوب | سالب = المندوب دفع من جيبه وله فلوس عند المتجر
  final double custodyBalance;

  /// مستحقات أتعاب المندوب (منفصلة عن العهدة)
  final double totalFeesEarned;
  final double totalFeesPaid;

  /// إحصائيات الأداء وتوثيق الجودة
  final int completedTasksCount;
  final int qcPhotosVerifiedCount;

  final bool isActive;
  final bool isArchived;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  const OnDemandRunnerModel({
    required this.id,
    required this.name,
    this.phone = '',
    this.telegramChatId = '',
    this.assignedAreas = const [],
    this.defaultTaskFeeEgp = 35.0,
    this.custodyBalance = 0.0,
    this.totalFeesEarned = 0.0,
    this.totalFeesPaid = 0.0,
    this.completedTasksCount = 0,
    this.qcPhotosVerifiedCount = 0,
    this.isActive = true,
    this.isArchived = false,
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
  });

  /// صافي الأتعاب المستحقة للمندوب ولم تُصرف له بعد
  double get unpaidFeesBalance =>
      odRoundMoney(totalFeesEarned - totalFeesPaid);

  /// هل المندوب مربوط ببوت التليجرام للاستلام الأوتوماتيك؟
  bool get isTelegramLinked => telegramChatId.trim().isNotEmpty;

  factory OnDemandRunnerModel.fromJson(
      Map<String, dynamic> json,
      String documentId,
      ) {
    return OnDemandRunnerModel(
      id: documentId.isNotEmpty ? documentId : (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString().trim(),
      phone: (json['phone'] ?? '').toString().trim(),
      telegramChatId: (json['telegramChatId'] ?? '').toString().trim(),
      assignedAreas: odParseStringList(json['assignedAreas']),
      defaultTaskFeeEgp:
      odParseDouble(json['defaultTaskFeeEgp'], defaultValue: 35.0),
      custodyBalance: odParseDouble(json['custodyBalance']),
      totalFeesEarned: odParseDouble(json['totalFeesEarned']),
      totalFeesPaid: odParseDouble(json['totalFeesPaid']),
      completedTasksCount: odParseInt(json['completedTasksCount']),
      qcPhotosVerifiedCount: odParseInt(json['qcPhotosVerifiedCount']),
      isActive: odParseBool(json['isActive'], defaultValue: true),
      isArchived: odParseBool(json['isArchived'], defaultValue: false),
      notes: (json['notes'] ?? '').toString().trim(),
      createdAt: odParseDate(json['createdAt']),
      updatedAt: odParseDate(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'telegramChatId': telegramChatId,
      'assignedAreas': assignedAreas,
      'defaultTaskFeeEgp': odRoundMoney(defaultTaskFeeEgp),
      'custodyBalance': odRoundMoney(custodyBalance),
      'totalFeesEarned': odRoundMoney(totalFeesEarned),
      'totalFeesPaid': odRoundMoney(totalFeesPaid),
      'completedTasksCount': completedTasksCount,
      'qcPhotosVerifiedCount': qcPhotosVerifiedCount,
      'isActive': isActive,
      'isArchived': isArchived,
      'notes': notes,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  OnDemandRunnerModel copyWith({
    String? id,
    String? name,
    String? phone,
    String? telegramChatId,
    List<String>? assignedAreas,
    double? defaultTaskFeeEgp,
    double? custodyBalance,
    double? totalFeesEarned,
    double? totalFeesPaid,
    int? completedTasksCount,
    int? qcPhotosVerifiedCount,
    bool? isActive,
    bool? isArchived,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return OnDemandRunnerModel(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      telegramChatId: telegramChatId ?? this.telegramChatId,
      assignedAreas: assignedAreas ?? this.assignedAreas,
      defaultTaskFeeEgp: defaultTaskFeeEgp ?? this.defaultTaskFeeEgp,
      custodyBalance: custodyBalance ?? this.custodyBalance,
      totalFeesEarned: totalFeesEarned ?? this.totalFeesEarned,
      totalFeesPaid: totalFeesPaid ?? this.totalFeesPaid,
      completedTasksCount: completedTasksCount ?? this.completedTasksCount,
      qcPhotosVerifiedCount:
      qcPhotosVerifiedCount ?? this.qcPhotosVerifiedCount,
      isActive: isActive ?? this.isActive,
      isArchived: isArchived ?? this.isArchived,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    phone,
    telegramChatId,
    assignedAreas,
    defaultTaskFeeEgp,
    custodyBalance,
    totalFeesEarned,
    totalFeesPaid,
    completedTasksCount,
    qcPhotosVerifiedCount,
    isActive,
    isArchived,
    notes,
    createdAt,
    updatedAt,
  ];
}