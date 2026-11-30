import 'package:cloud_firestore/cloud_firestore.dart';

class CouponModel {
  final String id;
  final String code;
  final double discountPercentage; // نسبة الخصم (مثلاً 10 يعني 10%)
  final bool isActive;
  final DateTime? expiresAt;
  final int? usageLimit;
  final int usedCount;
  final double? minimumOrder;

  CouponModel({
    required this.id,
    required this.code,
    required this.discountPercentage,
    required this.isActive,
    this.expiresAt,
    this.usageLimit,
    this.usedCount = 0,
    this.minimumOrder,
  });

  static double _parseDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim()) ?? 0.0;
  }

  static double? _parseNullableDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim());
  }

  static int? _parseNullableInt(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim());
  }

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String && value.trim().isNotEmpty) {
      return DateTime.tryParse(value.trim());
    }
    return null;
  }

  bool get hasValidPercentage =>
      discountPercentage > 0 && discountPercentage <= 100;

  bool get isExpired =>
      expiresAt != null && DateTime.now().isAfter(expiresAt!);

  bool get hasReachedUsageLimit =>
      usageLimit != null && usageLimit! > 0 && usedCount >= usageLimit!;

  bool get isValid =>
      isActive &&
          code.isNotEmpty &&
          hasValidPercentage &&
          !isExpired &&
          !hasReachedUsageLimit;

  bool isValidForOrder(double orderTotal) {
    if (!isValid) return false;
    if (minimumOrder != null && orderTotal < minimumOrder!) {
      return false;
    }
    return true;
  }

  factory CouponModel.fromJson(Map<String, dynamic> json, String id) {
    final double parsedPercentage = _parseDouble(json['discountPercentage']);

    return CouponModel(
      id: id,
      code: json['code']?.toString().trim() ?? '',
      discountPercentage: parsedPercentage,
      isActive: json['isActive'] == true,
      expiresAt: _parseDate(
        json['expiresAt'] ?? json['expiryDate'] ?? json['validUntil'],
      ),
      usageLimit: _parseNullableInt(json['usageLimit'] ?? json['maxUses']),
      usedCount: _parseNullableInt(json['usedCount'] ?? json['usageCount']) ?? 0,
      minimumOrder: _parseNullableDouble(
        json['minimumOrder'] ?? json['minOrderAmount'],
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'code': code,
      'discountPercentage': discountPercentage,
      'isActive': isActive,
      if (expiresAt != null) 'expiresAt': Timestamp.fromDate(expiresAt!),
      if (usageLimit != null) 'usageLimit': usageLimit,
      'usedCount': usedCount,
      if (minimumOrder != null) 'minimumOrder': minimumOrder,
    };
  }
}