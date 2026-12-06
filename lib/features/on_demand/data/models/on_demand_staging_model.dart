import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_supplier_model.dart';

enum StagingItemType {
  newItem,
  priceUpdate,
  quarantinePriceAnomaly,
  disappearedItem,
  duplicateCandidate;

  static StagingItemType fromString(String? raw) {
    switch ((raw ?? '').trim()) {
      case 'priceUpdate':
        return StagingItemType.priceUpdate;
      case 'quarantinePriceAnomaly':
        return StagingItemType.quarantinePriceAnomaly;
      case 'disappearedItem':
        return StagingItemType.disappearedItem;
      case 'duplicateCandidate':
        return StagingItemType.duplicateCandidate;
      default:
        return StagingItemType.newItem;
    }
  }

  String label(bool isArabic) {
    switch (this) {
      case StagingItemType.newItem:
        return isArabic ? 'منتج جديد' : 'New Product';
      case StagingItemType.priceUpdate:
        return isArabic ? 'تحديث سعر' : 'Price Update';
      case StagingItemType.quarantinePriceAnomaly:
        return isArabic ? 'حجر صحي (سعر شاذ)' : 'Quarantine (Price Anomaly)';
      case StagingItemType.disappearedItem:
        return isArabic ? 'اختفى من كتالوج اليوم' : 'Disappeared from Catalog';
      case StagingItemType.duplicateCandidate:
        return isArabic ? 'مرشح للدمج مع منتج قائم' : 'Duplicate Merge Match';
    }
  }
}

enum StagingStatus {
  pending,
  approved,
  merged,
  rejected,
  autoApplied;

  static StagingStatus fromString(String? raw) {
    switch ((raw ?? '').trim()) {
      case 'approved':
        return StagingStatus.approved;
      case 'merged':
        return StagingStatus.merged;
      case 'rejected':
        return StagingStatus.rejected;
      case 'autoApplied':
        return StagingStatus.autoApplied;
      default:
        return StagingStatus.pending;
    }
  }

  String label(bool isArabic) {
    switch (this) {
      case StagingStatus.pending:
        return isArabic ? 'بانتظار الاعتماد' : 'Pending Review';
      case StagingStatus.approved:
        return isArabic ? 'تم النشر' : 'Published';
      case StagingStatus.merged:
        return isArabic ? 'تم الدمج / التحديث' : 'Merged / Updated';
      case StagingStatus.rejected:
        return isArabic ? 'مرفوض' : 'Rejected';
      case StagingStatus.autoApplied:
        return isArabic ? 'طُبّق تلقائياً' : 'Auto Applied';
    }
  }
}

class OnDemandStagingItemModel extends Equatable {
  final String id;
  final String batchId;
  final StagingItemType type;
  final StagingStatus status;

  final String supplierId;
  final String supplierName;
  final CatalogSourceType sourceType;

  /// النص الأصلي وبصمة الملف والبصمة البصرية لمنع تكرار المعالجة
  final String rawCaption;
  final String messageHash;
  final String visualHash;

  /// الصورة الأصلية + صور الزوايا الإضافية من كتالوج المورد + الصور النظيفة المعتمدة للمتجر
  final String sourceImageUrl;
  final List<String> extraSourceImages;
  final List<String> cleanImages;

  /// الـ 3 اقتراحات الذكية لاسم المنتج من الصورة
  final List<String> aiNameSuggestions;
  final String selectedName;
  final String selectedNameAr;
  final String selectedNameEn;

  /// الماركة والموديل والمفتاح الموحد لكشف التكرار
  final String brand;
  final String modelNumber;
  final String normalizedMatchKey;

  final String suggestedCategory;
  final String suggestedSubCategory;
  final String aiGeneratedDescription;

  /// بيانات التسعير والتغير السعري
  final double extractedWholesalePrice;
  final double previousWholesalePrice;
  final double calculatedSellingPrice;

  /// مؤشر ثقة الـ AI (0.0 إلى 1.0)
  final double aiConfidenceScore;

  /// نتيجة كاشف التكرار الذكي + التمييز بين نفس المورد ومورد بديل
  final String matchedExistingProductId;
  final String matchedExistingProductName;
  final double matchedExistingBestWholesale;
  final bool isSameSupplierMatch;

  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  const OnDemandStagingItemModel({
    required this.id,
    this.batchId = '',
    this.type = StagingItemType.newItem,
    this.status = StagingStatus.pending,
    required this.supplierId,
    required this.supplierName,
    this.sourceType = CatalogSourceType.manualBatch,
    this.rawCaption = '',
    this.messageHash = '',
    this.visualHash = '',
    this.sourceImageUrl = '',
    this.extraSourceImages = const [],
    this.cleanImages = const [],
    this.aiNameSuggestions = const [],
    this.selectedName = '',
    this.selectedNameAr = '',
    this.selectedNameEn = '',
    this.brand = '',
    this.modelNumber = '',
    this.normalizedMatchKey = '',
    this.suggestedCategory = 'Uncategorized',
    this.suggestedSubCategory = 'Uncategorized',
    this.aiGeneratedDescription = '',
    this.extractedWholesalePrice = 0.0,
    this.previousWholesalePrice = 0.0,
    this.calculatedSellingPrice = 0.0,
    this.aiConfidenceScore = 0.9,
    this.matchedExistingProductId = '',
    this.matchedExistingProductName = '',
    this.matchedExistingBestWholesale = 0.0,
    this.isSameSupplierMatch = false,
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
  });

  /// نسبة التغير في السعر مقارنة بالسعر السابق (%)
  double get priceChangePercent {
    if (previousWholesalePrice <= 0 || extractedWholesalePrice <= 0) return 0.0;
    return odRoundMoney(
      ((extractedWholesalePrice - previousWholesalePrice) /
          previousWholesalePrice) *
          100.0,
    );
  }

  /// صافي الهامش المتوقع قبل مصاريف المندوب
  double get expectedGrossMargin =>
      odRoundMoney(calculatedSellingPrice - extractedWholesalePrice);

  /// جميع صور المورد المرتبطة بهذا الكارت (الصورة الأساسية + الزوايا الإضافية بدون تكرار)
  List<String> get allSourceImages {
    final result = <String>[];
    final seen = <String>{};
    void addIfValid(String url) {
      final clean = url.trim();
      if (clean.isNotEmpty && seen.add(clean)) {
        result.add(clean);
      }
    }

    addIfValid(sourceImageUrl);
    for (final u in extraSourceImages) {
      addIfValid(u);
    }
    return result;
  }

  /// هل يطابق منتجاً منشوراً بالفعل في الكتالوج؟
  bool get hasDuplicateMatch => matchedExistingProductId.trim().isNotEmpty;

  /// هل المطابقة مع نفس المورد الحالي (تحديث عرض/سعر وليس مورداً بديلاً)؟
  bool get isSameSupplierUpdate =>
      hasDuplicateMatch &&
          (isSameSupplierMatch ||
              type == StagingItemType.priceUpdate ||
              type == StagingItemType.quarantinePriceAnomaly ||
              previousWholesalePrice > 0);

  /// هل المطابقة مع منتج منشور عند مورد آخر (مورد بديل فعلاً)؟
  bool get isBackupSupplierCandidate =>
      hasDuplicateMatch && !isSameSupplierUpdate;

  /// هل هو تكرار مع عنصر آخر معلّق داخل صندوق الاستيراد نفسه؟
  bool get isInboxDuplicate =>
      !hasDuplicateMatch && type == StagingItemType.duplicateCandidate;

  /// شارة ذكية دقيقة حسب نوع المطابقة الفعلي
  String contextualBadgeLabel(bool isArabic) {
    if (type == StagingItemType.quarantinePriceAnomaly) {
      return isArabic ? 'حجر صحي (سعر شاذ)' : 'Quarantine (Price Anomaly)';
    }
    if (isSameSupplierUpdate) {
      return isArabic ? 'تحديث لنفس المورد' : 'Same Supplier Update';
    }
    if (isBackupSupplierCandidate) {
      return isArabic ? 'مورد بديل لمنتج قائم' : 'Backup Supplier Match';
    }
    if (isInboxDuplicate) {
      return isArabic ? 'مكرر داخل الصندوق' : 'Inbox Duplicate';
    }
    return type.label(isArabic);
  }

  /// هل يحتاج انتباه إضافي (شارة صفراء أو حمراء) قبل الاعتماد؟
  bool requiresAttention(double confidenceThreshold) {
    return type == StagingItemType.quarantinePriceAnomaly ||
        aiConfidenceScore < confidenceThreshold ||
        extractedWholesalePrice <= 0;
  }

  factory OnDemandStagingItemModel.fromJson(
      Map<String, dynamic> json,
      String documentId,
      ) {
    final suggestions = odParseStringList(json['aiNameSuggestions']);
    final rawSelected = (json['selectedName'] ?? '').toString().trim();
    final parsedType = StagingItemType.fromString(json['type']?.toString());
    final matchedId = (json['matchedExistingProductId'] ?? '').toString().trim();
    final prevWholesale = odParseDouble(json['previousWholesalePrice']);

    final bool inferredSameSup = matchedId.isNotEmpty &&
        (parsedType == StagingItemType.priceUpdate ||
            parsedType == StagingItemType.quarantinePriceAnomaly ||
            prevWholesale > 0);
    final bool isSameSup = json['isSameSupplierMatch'] is bool
        ? json['isSameSupplierMatch'] as bool
        : inferredSameSup;

    return OnDemandStagingItemModel(
      id: documentId.isNotEmpty ? documentId : (json['id'] ?? '').toString(),
      batchId: (json['batchId'] ?? '').toString().trim(),
      type: parsedType,
      status: StagingStatus.fromString(json['status']?.toString()),
      supplierId: (json['supplierId'] ?? '').toString().trim(),
      supplierName: (json['supplierName'] ?? '').toString().trim(),
      sourceType: CatalogSourceType.fromString(json['sourceType']?.toString()),
      rawCaption: (json['rawCaption'] ?? '').toString().trim(),
      messageHash: (json['messageHash'] ?? '').toString().trim(),
      visualHash: (json['visualHash'] ?? '').toString().trim(),
      sourceImageUrl: (json['sourceImageUrl'] ?? '').toString().trim(),
      extraSourceImages: odParseStringList(json['extraSourceImages']),
      cleanImages: odParseStringList(json['cleanImages']),
      aiNameSuggestions: suggestions,
      selectedName: rawSelected.isNotEmpty
          ? rawSelected
          : (suggestions.isNotEmpty ? suggestions.first : ''),
      selectedNameAr: (json['selectedNameAr'] ?? '').toString().trim(),
      selectedNameEn: (json['selectedNameEn'] ?? '').toString().trim(),
      brand: (json['brand'] ?? '').toString().trim(),
      modelNumber: (json['modelNumber'] ?? '').toString().trim(),
      normalizedMatchKey: (json['normalizedMatchKey'] ?? '').toString().trim(),
      suggestedCategory:
      (json['suggestedCategory'] ?? 'Uncategorized').toString().trim(),
      suggestedSubCategory:
      (json['suggestedSubCategory'] ?? 'Uncategorized').toString().trim(),
      aiGeneratedDescription:
      (json['aiGeneratedDescription'] ?? '').toString().trim(),
      extractedWholesalePrice: odParseDouble(json['extractedWholesalePrice']),
      previousWholesalePrice: prevWholesale,
      calculatedSellingPrice: odParseDouble(json['calculatedSellingPrice']),
      aiConfidenceScore: odParseDouble(
        json['aiConfidenceScore'],
        defaultValue: 0.9,
      ),
      matchedExistingProductId: matchedId,
      matchedExistingProductName:
      (json['matchedExistingProductName'] ?? '').toString().trim(),
      matchedExistingBestWholesale:
      odParseDouble(json['matchedExistingBestWholesale']),
      isSameSupplierMatch: isSameSup,
      notes: (json['notes'] ?? '').toString().trim(),
      createdAt: odParseDate(json['createdAt']),
      updatedAt: odParseDate(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'batchId': batchId,
      'type': type.name,
      'status': status.name,
      'supplierId': supplierId,
      'supplierName': supplierName,
      'sourceType': sourceType.name,
      'rawCaption': rawCaption,
      'messageHash': messageHash,
      'visualHash': visualHash,
      'sourceImageUrl': sourceImageUrl,
      'extraSourceImages': extraSourceImages,
      'cleanImages': cleanImages,
      'aiNameSuggestions': aiNameSuggestions,
      'selectedName': selectedName,
      'selectedNameAr': selectedNameAr,
      'selectedNameEn': selectedNameEn,
      'brand': brand,
      'modelNumber': modelNumber,
      'normalizedMatchKey': normalizedMatchKey,
      'suggestedCategory': suggestedCategory,
      'suggestedSubCategory': suggestedSubCategory,
      'aiGeneratedDescription': aiGeneratedDescription,
      'extractedWholesalePrice': odRoundMoney(extractedWholesalePrice),
      'previousWholesalePrice': odRoundMoney(previousWholesalePrice),
      'calculatedSellingPrice': odRoundMoney(calculatedSellingPrice),
      'aiConfidenceScore': aiConfidenceScore,
      'matchedExistingProductId': matchedExistingProductId,
      'matchedExistingProductName': matchedExistingProductName,
      'matchedExistingBestWholesale':
      odRoundMoney(matchedExistingBestWholesale),
      'isSameSupplierMatch': isSameSupplierMatch,
      'notes': notes,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  OnDemandStagingItemModel copyWith({
    String? id,
    String? batchId,
    StagingItemType? type,
    StagingStatus? status,
    String? supplierId,
    String? supplierName,
    CatalogSourceType? sourceType,
    String? rawCaption,
    String? messageHash,
    String? visualHash,
    String? sourceImageUrl,
    List<String>? extraSourceImages,
    List<String>? cleanImages,
    List<String>? aiNameSuggestions,
    String? selectedName,
    String? selectedNameAr,
    String? selectedNameEn,
    String? brand,
    String? modelNumber,
    String? normalizedMatchKey,
    String? suggestedCategory,
    String? suggestedSubCategory,
    String? aiGeneratedDescription,
    double? extractedWholesalePrice,
    double? previousWholesalePrice,
    double? calculatedSellingPrice,
    double? aiConfidenceScore,
    String? matchedExistingProductId,
    String? matchedExistingProductName,
    double? matchedExistingBestWholesale,
    bool? isSameSupplierMatch,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return OnDemandStagingItemModel(
      id: id ?? this.id,
      batchId: batchId ?? this.batchId,
      type: type ?? this.type,
      status: status ?? this.status,
      supplierId: supplierId ?? this.supplierId,
      supplierName: supplierName ?? this.supplierName,
      sourceType: sourceType ?? this.sourceType,
      rawCaption: rawCaption ?? this.rawCaption,
      messageHash: messageHash ?? this.messageHash,
      visualHash: visualHash ?? this.visualHash,
      sourceImageUrl: sourceImageUrl ?? this.sourceImageUrl,
      extraSourceImages: extraSourceImages ?? this.extraSourceImages,
      cleanImages: cleanImages ?? this.cleanImages,
      aiNameSuggestions: aiNameSuggestions ?? this.aiNameSuggestions,
      selectedName: selectedName ?? this.selectedName,
      selectedNameAr: selectedNameAr ?? this.selectedNameAr,
      selectedNameEn: selectedNameEn ?? this.selectedNameEn,
      brand: brand ?? this.brand,
      modelNumber: modelNumber ?? this.modelNumber,
      normalizedMatchKey: normalizedMatchKey ?? this.normalizedMatchKey,
      suggestedCategory: suggestedCategory ?? this.suggestedCategory,
      suggestedSubCategory: suggestedSubCategory ?? this.suggestedSubCategory,
      aiGeneratedDescription:
      aiGeneratedDescription ?? this.aiGeneratedDescription,
      extractedWholesalePrice:
      extractedWholesalePrice ?? this.extractedWholesalePrice,
      previousWholesalePrice:
      previousWholesalePrice ?? this.previousWholesalePrice,
      calculatedSellingPrice:
      calculatedSellingPrice ?? this.calculatedSellingPrice,
      aiConfidenceScore: aiConfidenceScore ?? this.aiConfidenceScore,
      matchedExistingProductId:
      matchedExistingProductId ?? this.matchedExistingProductId,
      matchedExistingProductName:
      matchedExistingProductName ?? this.matchedExistingProductName,
      matchedExistingBestWholesale:
      matchedExistingBestWholesale ?? this.matchedExistingBestWholesale,
      isSameSupplierMatch: isSameSupplierMatch ?? this.isSameSupplierMatch,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    batchId,
    type,
    status,
    supplierId,
    supplierName,
    sourceType,
    rawCaption,
    messageHash,
    visualHash,
    sourceImageUrl,
    extraSourceImages,
    cleanImages,
    aiNameSuggestions,
    selectedName,
    selectedNameAr,
    selectedNameEn,
    brand,
    modelNumber,
    normalizedMatchKey,
    suggestedCategory,
    suggestedSubCategory,
    aiGeneratedDescription,
    extractedWholesalePrice,
    previousWholesalePrice,
    calculatedSellingPrice,
    aiConfidenceScore,
    matchedExistingProductId,
    matchedExistingProductName,
    matchedExistingBestWholesale,
    isSameSupplierMatch,
    notes,
    createdAt,
    updatedAt,
  ];
}