import '../../../../core/localization/locale_cubit.dart';

class CategoryModel {
  final String id;
  final String name;
  final String nameAr;
  final String nameEn;
  final String imageUrl; // صورة أو أيقونة القسم
  final bool isActive;   // عشان لو حبيت توقف قسم مؤقتاً (زي قسم عروض العيد)
  final int orderIndex;  // عشان ترتب الأقسام بمزاجك (مين يظهر الأول)

  CategoryModel({
    required this.id,
    required this.name,
    this.nameAr = '',
    this.nameEn = '',
    required this.imageUrl,
    this.isActive = true,
    this.orderIndex = 0,
  });

  String localizedName(bool isArabic) {
    if (isArabic) {
      if (nameAr.trim().isNotEmpty) return nameAr;
      return AppLanguageHelper.translateCategory(name, true);
    }
    if (nameEn.trim().isNotEmpty) return nameEn;
    return AppLanguageHelper.translateCategory(name, false);
  }

  // تحويل الداتا اللي جاية من الفايربيز إلى موديل
  factory CategoryModel.fromJson(Map<String, dynamic> json, String documentId) {
    return CategoryModel(
      id: documentId,
      name: json['name'] ?? '',
      nameAr: (json['nameAr'] ?? '').toString(),
      nameEn: (json['nameEn'] ?? '').toString(),
      imageUrl: json['imageUrl'] ?? '',
      isActive: json['isActive'] ?? true,
      orderIndex: json['orderIndex'] ?? 0,
    );
  }

  // تحويل الموديل لـ Map عشان نرفعه للفايربيز
  Map<String, dynamic> toJson() {
    return {
      'name': name,
      if (nameAr.isNotEmpty) 'nameAr': nameAr,
      if (nameEn.isNotEmpty) 'nameEn': nameEn,
      'imageUrl': imageUrl,
      'isActive': isActive,
      'orderIndex': orderIndex,
    };
  }
}