import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:ecommerce_core_app/features/home/data/models/product_model.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_config_model.dart';

enum OnDemandAvailabilityStatus {
  consignmentInstant,
  available,
  needsCheck,
  frozen,
  unavailable;

  String label(bool isArabic) {
    switch (this) {
      case OnDemandAvailabilityStatus.consignmentInstant:
        return isArabic ? 'متاح للشحن الفوري' : 'Ready for Instant Dispatch';
      case OnDemandAvailabilityStatus.available:
        return isArabic ? 'متاح عند الطلب' : 'Available On-Demand';
      case OnDemandAvailabilityStatus.needsCheck:
        return isArabic ? 'تواصل للتأكد من التوفر' : 'Check Availability';
      case OnDemandAvailabilityStatus.frozen:
        return isArabic ? 'مجمد مؤقتاً' : 'Temporarily Frozen';
      case OnDemandAvailabilityStatus.unavailable:
        return isArabic ? 'غير متاح حالياً' : 'Currently Unavailable';
    }
  }
}

class SupplierOfferModel extends Equatable {
  final String supplierId;
  final String supplierName;
  final double wholesalePrice;
  final double previousWholesalePrice;

  /// نسخة محدثة من تقييم التزام المورد (من 0 إلى 100) للترتيب التلقائي
  final double supplierReliabilityScore;

  final bool isAvailable;
  final bool isSupplierActive;
  final DateTime lastSyncedAt;
  final String externalSku;

  /// بيانات بضاعة الأمانة الافتراضية / الحجز المسبق (Consignment)
  final bool isConsignment;
  final int consignmentQty;
  final DateTime? consignmentReceivedAt;
  final String consignmentReceiptPhotoUrl;

  final String notes;

  const SupplierOfferModel({
    required this.supplierId,
    required this.supplierName,
    required this.wholesalePrice,
    this.previousWholesalePrice = 0.0,
    this.supplierReliabilityScore = 85.0,
    this.isAvailable = true,
    this.isSupplierActive = true,
    required this.lastSyncedAt,
    this.externalSku = '',
    this.isConsignment = false,
    this.consignmentQty = 0,
    this.consignmentReceivedAt,
    this.consignmentReceiptPhotoUrl = '',
    this.notes = '',
  });

  /// هل العرض ما زال طازجاً داخل نافذة الصلاحية TTL؟
  bool isTtlFresh(int ttlHours, {DateTime? now}) {
    if (isConsignment && consignmentQty > 0) return true;
    final current = now ?? DateTime.now();
    return current.difference(lastSyncedAt).inHours <= ttlHours;
  }

  /// هل قطعة الأمانة اقتربت من الـ 30 يوم وتحتاج تنبيه مراجعة/إرجاع؟
  bool needsConsignmentReview(int alertDays, {DateTime? now}) {
    if (!isConsignment || consignmentQty <= 0 || consignmentReceivedAt == null) {
      return false;
    }
    final current = now ?? DateTime.now();
    return current.difference(consignmentReceivedAt!).inDays >= alertDays;
  }

  /// عدد الأيام المنقضية منذ استلام قطعة الأمانة
  int consignmentDaysHeld({DateTime? now}) {
    if (!isConsignment || consignmentReceivedAt == null) return 0;
    final current = now ?? DateTime.now();
    return current.difference(consignmentReceivedAt!).inDays;
  }

  factory SupplierOfferModel.fromJson(Map<String, dynamic> json) {
    return SupplierOfferModel(
      supplierId: (json['supplierId'] ?? '').toString().trim(),
      supplierName: (json['supplierName'] ?? '').toString().trim(),
      wholesalePrice: odParseDouble(json['wholesalePrice']),
      previousWholesalePrice: odParseDouble(json['previousWholesalePrice']),
      supplierReliabilityScore: odParseDouble(
        json['supplierReliabilityScore'],
        defaultValue: 85.0,
      ),
      isAvailable: odParseBool(json['isAvailable'], defaultValue: true),
      isSupplierActive:
      odParseBool(json['isSupplierActive'], defaultValue: true),
      lastSyncedAt: odParseDate(json['lastSyncedAt']),
      externalSku: (json['externalSku'] ?? '').toString().trim(),
      isConsignment: odParseBool(json['isConsignment'], defaultValue: false),
      consignmentQty: odParseInt(json['consignmentQty']),
      consignmentReceivedAt: odParseNullableDate(json['consignmentReceivedAt']),
      consignmentReceiptPhotoUrl:
      (json['consignmentReceiptPhotoUrl'] ?? '').toString().trim(),
      notes: (json['notes'] ?? '').toString().trim(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'supplierId': supplierId,
      'supplierName': supplierName,
      'wholesalePrice': odRoundMoney(wholesalePrice),
      'previousWholesalePrice': odRoundMoney(previousWholesalePrice),
      'supplierReliabilityScore': odRoundMoney(supplierReliabilityScore),
      'isAvailable': isAvailable,
      'isSupplierActive': isSupplierActive,
      'lastSyncedAt': Timestamp.fromDate(lastSyncedAt),
      'externalSku': externalSku,
      'isConsignment': isConsignment,
      'consignmentQty': consignmentQty,
      'consignmentReceivedAt': consignmentReceivedAt == null
          ? null
          : Timestamp.fromDate(consignmentReceivedAt!),
      'consignmentReceiptPhotoUrl': consignmentReceiptPhotoUrl,
      'notes': notes,
    };
  }

  SupplierOfferModel copyWith({
    String? supplierId,
    String? supplierName,
    double? wholesalePrice,
    double? previousWholesalePrice,
    double? supplierReliabilityScore,
    bool? isAvailable,
    bool? isSupplierActive,
    DateTime? lastSyncedAt,
    String? externalSku,
    bool? isConsignment,
    int? consignmentQty,
    DateTime? consignmentReceivedAt,
    String? consignmentReceiptPhotoUrl,
    String? notes,
  }) {
    return SupplierOfferModel(
      supplierId: supplierId ?? this.supplierId,
      supplierName: supplierName ?? this.supplierName,
      wholesalePrice: wholesalePrice ?? this.wholesalePrice,
      previousWholesalePrice:
      previousWholesalePrice ?? this.previousWholesalePrice,
      supplierReliabilityScore:
      supplierReliabilityScore ?? this.supplierReliabilityScore,
      isAvailable: isAvailable ?? this.isAvailable,
      isSupplierActive: isSupplierActive ?? this.isSupplierActive,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      externalSku: externalSku ?? this.externalSku,
      isConsignment: isConsignment ?? this.isConsignment,
      consignmentQty: consignmentQty ?? this.consignmentQty,
      consignmentReceivedAt:
      consignmentReceivedAt ?? this.consignmentReceivedAt,
      consignmentReceiptPhotoUrl:
      consignmentReceiptPhotoUrl ?? this.consignmentReceiptPhotoUrl,
      notes: notes ?? this.notes,
    );
  }

  @override
  List<Object?> get props => [
    supplierId,
    supplierName,
    wholesalePrice,
    previousWholesalePrice,
    supplierReliabilityScore,
    isAvailable,
    isSupplierActive,
    lastSyncedAt,
    externalSku,
    isConsignment,
    consignmentQty,
    consignmentReceivedAt,
    consignmentReceiptPhotoUrl,
    notes,
  ];
}

class OnDemandProductModel extends Equatable {
  final String id;
  final String name;
  final String nameAr;
  final String nameEn;
  final String description;
  final String descriptionAr;
  final String descriptionEn;

  /// مفتاح كشف التكرار وربط الموردين المتعددين بنفس بطاقة المنتج
  final String brand;
  final String modelNumber;
  final String normalizedMatchKey;

  final String category;
  final String subCategory;
  final String imageUrl;
  final List<String> images;
  final List<String> variations;
  final List<String> barcodes;

  /// مصفوفة الموردين لنفس المنتج
  final List<SupplierOfferModel> supplierOffers;

  /// سعر بيع يدوي اختياري (لو ترك null يُحسب أوتوماتيك من أفضل مورد)
  final double? manualPriceOverride;

  /// قيم مخزنة للبحث والترتيب السريع في Firestore
  final double cachedBestSellingPrice;
  final double cachedBestWholesalePrice;
  final String cachedBestSupplierId;
  final String cachedBestSupplierName;

  /// حالات التحكم والأمان (التجميد المؤقت + Kill Switch + Soft Delete)
  final bool isFrozen;
  final bool isActive;
  final bool isArchived;

  /// بيانات مختبر السوق 80/20 (تعدد العملاء + المرتجعات + إجمالي الربح)
  final int totalSoldUnits;
  final int totalReturnedUnits;
  final List<String> uniqueBuyerIds;
  final double totalNetProfitGenerated;

  final DateTime lastSyncedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  const OnDemandProductModel({
    required this.id,
    required this.name,
    this.nameAr = '',
    this.nameEn = '',
    this.description = '',
    this.descriptionAr = '',
    this.descriptionEn = '',
    this.brand = '',
    this.modelNumber = '',
    this.normalizedMatchKey = '',
    this.category = 'Uncategorized',
    this.subCategory = 'Uncategorized',
    this.imageUrl = '',
    this.images = const [],
    this.variations = const [],
    this.barcodes = const [],
    this.supplierOffers = const [],
    this.manualPriceOverride,
    this.cachedBestSellingPrice = 0.0,
    this.cachedBestWholesalePrice = 0.0,
    this.cachedBestSupplierId = '',
    this.cachedBestSupplierName = '',
    this.isFrozen = false,
    this.isActive = true,
    this.isArchived = false,
    this.totalSoldUnits = 0,
    this.totalReturnedUnits = 0,
    this.uniqueBuyerIds = const [],
    this.totalNetProfitGenerated = 0.0,
    required this.lastSyncedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  /// توليد مفتاح موحد لكشف التكرار من الماركة والموديل
  static String buildNormalizedKey(String brand, String modelNumber) {
    final cleanBrand = brand
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\u0621-\u064A]'), '')
        .trim();
    final cleanModel = modelNumber
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\u0621-\u064A]'), '')
        .trim();
    if (cleanBrand.isEmpty && cleanModel.isEmpty) return '';
    return '${cleanBrand}_$cleanModel';
  }

  String localizedName(bool isArabic) {
    if (isArabic) return nameAr.trim().isNotEmpty ? nameAr : name;
    return nameEn.trim().isNotEmpty ? nameEn : name;
  }

  String localizedDescription(bool isArabic) {
    if (isArabic) {
      return descriptionAr.trim().isNotEmpty ? descriptionAr : description;
    }
    return descriptionEn.trim().isNotEmpty ? descriptionEn : description;
  }

  /// ترتيب عروض الموردين المتاحة حسب: الأمانة أولاً ثم معادلة (السعر + التزام المورد)
  List<SupplierOfferModel> rankedAvailableOffers(
      OnDemandConfigModel config, {
        bool requireFreshTtl = true,
      }) {
    final ttlHours = config.getTtlHoursForCategory(category);
    final now = DateTime.now();

    final eligible = supplierOffers.where((offer) {
      if (!offer.isAvailable || !offer.isSupplierActive) return false;
      if (offer.wholesalePrice <= 0) return false;
      if (requireFreshTtl && !offer.isTtlFresh(ttlHours, now: now)) {
        return false;
      }
      return true;
    }).toList();

    eligible.sort((a, b) {
      // 1. بضاعة الأمانة الجاهزة لها الأولوية القصوى
      final aConsign = a.isConsignment && a.consignmentQty > 0;
      final bConsign = b.isConsignment && b.consignmentQty > 0;
      if (aConsign && !bConsign) return -1;
      if (!aConsign && bConsign) return 1;

      // 2. معادلة ذكية توازن السعر مع التزام المورد (كل 10% ضعف التزام = عقوبة 3% سعر)
      final aPenalty = ((100.0 - a.supplierReliabilityScore) / 100.0) * 0.30;
      final bPenalty = ((100.0 - b.supplierReliabilityScore) / 100.0) * 0.30;
      final aEffectiveScore = a.wholesalePrice * (1.0 + aPenalty);
      final bEffectiveScore = b.wholesalePrice * (1.0 + bPenalty);

      return aEffectiveScore.compareTo(bEffectiveScore);
    });

    return eligible;
  }

  /// أفضل مورد متاح حالياً
  SupplierOfferModel? bestOffer(OnDemandConfigModel config) {
    final fresh = rankedAvailableOffers(config, requireFreshTtl: true);
    if (fresh.isNotEmpty) return fresh.first;
    final anyAvailable = rankedAvailableOffers(config, requireFreshTtl: false);
    return anyAvailable.isNotEmpty ? anyAvailable.first : null;
  }

  /// الموردون البدلاء الذين يجتازون صمام أمان الهامش (Margin Guardrail)
  List<SupplierOfferModel> safeBackupOffers(
      OnDemandConfigModel config, {
        required List<String> excludeSupplierIds,
        required double customerSellingPrice,
        double runnerFee = 0.0,
      }) {
    return rankedAvailableOffers(config, requireFreshTtl: false).where((offer) {
      if (excludeSupplierIds.contains(offer.supplierId)) return false;
      return config.isMarginSafeForBackup(
        customerSellingPrice: customerSellingPrice,
        backupWholesalePrice: offer.wholesalePrice,
        runnerFee: runnerFee,
      );
    }).toList();
  }

  /// هل يوجد رصيد أمانة فوري لهذا المنتج؟
  bool get hasInstantConsignment =>
      supplierOffers.any((o) => o.isConsignment && o.consignmentQty > 0);

  /// حساب حالة التوفر بناءً على التجميد والأمانة والصلاحية المتدرجة TTL
  OnDemandAvailabilityStatus availabilityStatus(OnDemandConfigModel config) {
    if (!isActive || isArchived) return OnDemandAvailabilityStatus.unavailable;
    if (isFrozen) return OnDemandAvailabilityStatus.frozen;
    if (hasInstantConsignment) {
      return OnDemandAvailabilityStatus.consignmentInstant;
    }

    final freshOffers = rankedAvailableOffers(config, requireFreshTtl: true);
    if (freshOffers.isNotEmpty) return OnDemandAvailabilityStatus.available;

    final staleOffers = rankedAvailableOffers(config, requireFreshTtl: false);
    if (staleOffers.isNotEmpty) return OnDemandAvailabilityStatus.needsCheck;

    return OnDemandAvailabilityStatus.unavailable;
  }

  /// هل يمكن للعميل طلبه من المتجر الآن؟
  bool isOrderable(OnDemandConfigModel config) {
    final status = availabilityStatus(config);
    return status == OnDemandAvailabilityStatus.consignmentInstant ||
        status == OnDemandAvailabilityStatus.available;
  }

  /// سعر البيع النهائي للعميل
  double effectiveSellingPrice(
      OnDemandConfigModel config, {
        double? supplierCustomPercent,
        double? supplierCustomFloorEgp,
      }) {
    if (manualPriceOverride != null && manualPriceOverride! > 0) {
      return odRoundMoney(manualPriceOverride!);
    }
    final offer = bestOffer(config);
    if (offer != null) {
      return config.calculateSellingPrice(
        offer.wholesalePrice,
        supplierCustomPercent: supplierCustomPercent,
        supplierCustomFloorEgp: supplierCustomFloorEgp,
      );
    }
    return odRoundMoney(cachedBestSellingPrice);
  }

  /// نسبة المرتجعات في مختبر السوق (%)
  double get returnRatePercent {
    if (totalSoldUnits <= 0) return 0.0;
    return odRoundMoney((totalReturnedUnits / totalSoldUnits) * 100.0);
  }

  /// هل يستحق المنتج "التخرج" وشراءه كمخزون خاص في مختبر الـ 80/20؟
  bool meetsGraduationCriteria(OnDemandConfigModel config) {
    return uniqueBuyerIds.length >= config.graduationMinUniqueBuyers &&
        totalSoldUnits >= config.graduationMinTotalSold &&
        returnRatePercent <= config.graduationMaxReturnRatePercent;
  }

  /// تحويل المنتج لشكل ProductModel ليعرض في واجهة المتجر بدون لمس المخزون
  /// تحويل المنتج لشكل ProductModel ليعرض في واجهة المتجر بدون لمس المخزون
  ProductModel toStoreProductModel(OnDemandConfigModel config) {
    final status = availabilityStatus(config);
    final bool availableToBuy =
        status == OnDemandAvailabilityStatus.consignmentInstant ||
            status == OnDemandAvailabilityStatus.available;
    final double resolvedPrice = effectiveSellingPrice(config);

    int resolvedStockQty = 0;
    if (availableToBuy) {
      if (hasInstantConsignment) {
        final int totalConsign = supplierOffers
            .where((o) => o.isConsignment && o.consignmentQty > 0)
            .fold<int>(0, (sum, o) => sum + o.consignmentQty);
        resolvedStockQty = totalConsign > 0 ? totalConsign : 1;
      } else {
        resolvedStockQty = config.defaultOnDemandOrderLimit > 0
            ? config.defaultOnDemandOrderLimit
            : 5;
      }
    }

    return ProductModel(
      id: id,
      name: name,
      nameAr: nameAr,
      nameEn: nameEn,
      description: description,
      descriptionAr: descriptionAr,
      descriptionEn: descriptionEn,
      price: resolvedPrice,
      oldPrice: 0.0,
      salesCount: totalSoldUnits,
      rating: 0.0,
      reviewsCount: 0,
      imageUrl: imageUrl.isNotEmpty
          ? imageUrl
          : (images.isNotEmpty ? images.first : ''),
      images: images.isNotEmpty
          ? images
          : (imageUrl.isNotEmpty ? [imageUrl] : const []),
      variations: variations,
      category: category,
      subCategory: subCategory,
      barcodes: barcodes,
      unitOfMeasure: 'Piece',
      // وسم واضح يفرّق هذا المنتج داخل السلة ليعمل محرك تقسيم السلة التلقائي
      storageLocation: hasInstantConsignment
          ? 'ON_DEMAND_CONSIGNMENT'
          : 'ON_DEMAND_SUPPLIER',
      inStock: availableToBuy,
      isActive: isActive && !isArchived && !isFrozen,
      batches: const [],
      dbStockQuantity: resolvedStockQty,
      isOnDemand: true,
      isConsignment: hasInstantConsignment,
      showAvailabilityBadge: config.showOnDemandBadgeOnHomeCard,
      availabilityBadgeAr: hasInstantConsignment
          ? config.consignmentBadgeAr
          : config.onDemandBadgeAr,
      availabilityBadgeEn: hasInstantConsignment
          ? config.consignmentBadgeEn
          : config.onDemandBadgeEn,
      availabilityBadgeColorHex: hasInstantConsignment
          ? config.consignmentBadgeColorHex
          : config.onDemandBadgeColorHex,
      updatedAt: updatedAt,
    );
  }

  factory OnDemandProductModel.fromJson(
      Map<String, dynamic> json,
      String documentId,
      ) {
    final List<SupplierOfferModel> parsedOffers = [];
    if (json['supplierOffers'] is List) {
      for (final raw in (json['supplierOffers'] as List)) {
        if (raw is Map) {
          parsedOffers.add(
            SupplierOfferModel.fromJson(Map<String, dynamic>.from(raw)),
          );
        }
      }
    }

    final parsedImages = odParseStringList(json['images']);
    final rawImageUrl = (json['imageUrl'] ?? '').toString().trim();
    final resolvedImageUrl = rawImageUrl.isNotEmpty
        ? rawImageUrl
        : (parsedImages.isNotEmpty ? parsedImages.first : '');

    final brand = (json['brand'] ?? '').toString().trim();
    final modelNumber = (json['modelNumber'] ?? '').toString().trim();
    final storedKey = (json['normalizedMatchKey'] ?? '').toString().trim();

    return OnDemandProductModel(
      id: documentId.isNotEmpty ? documentId : (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString().trim(),
      nameAr: (json['nameAr'] ?? '').toString().trim(),
      nameEn: (json['nameEn'] ?? '').toString().trim(),
      description: (json['description'] ?? '').toString().trim(),
      descriptionAr: (json['descriptionAr'] ?? '').toString().trim(),
      descriptionEn: (json['descriptionEn'] ?? '').toString().trim(),
      brand: brand,
      modelNumber: modelNumber,
      normalizedMatchKey: storedKey.isNotEmpty
          ? storedKey
          : buildNormalizedKey(brand, modelNumber),
      category: (json['category'] ?? 'Uncategorized').toString().trim(),
      subCategory: (json['subCategory'] ?? 'Uncategorized').toString().trim(),
      imageUrl: resolvedImageUrl,
      images: parsedImages.isNotEmpty
          ? parsedImages
          : (resolvedImageUrl.isNotEmpty ? [resolvedImageUrl] : const []),
      variations: odParseStringList(json['variations']),
      barcodes: odParseStringList(json['barcodes']),
      supplierOffers: parsedOffers,
      manualPriceOverride: json['manualPriceOverride'] == null
          ? null
          : odParseDouble(json['manualPriceOverride']),
      cachedBestSellingPrice: odParseDouble(json['cachedBestSellingPrice']),
      cachedBestWholesalePrice:
      odParseDouble(json['cachedBestWholesalePrice']),
      cachedBestSupplierId:
      (json['cachedBestSupplierId'] ?? '').toString().trim(),
      cachedBestSupplierName:
      (json['cachedBestSupplierName'] ?? '').toString().trim(),
      isFrozen: odParseBool(json['isFrozen'], defaultValue: false),
      isActive: odParseBool(json['isActive'], defaultValue: true),
      isArchived: odParseBool(json['isArchived'], defaultValue: false),
      totalSoldUnits: odParseInt(json['totalSoldUnits']),
      totalReturnedUnits: odParseInt(json['totalReturnedUnits']),
      uniqueBuyerIds: odParseStringList(json['uniqueBuyerIds']),
      totalNetProfitGenerated: odParseDouble(json['totalNetProfitGenerated']),
      lastSyncedAt: odParseDate(json['lastSyncedAt']),
      createdAt: odParseDate(json['createdAt']),
      updatedAt: odParseDate(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'nameAr': nameAr,
      'nameEn': nameEn,
      'description': description,
      'descriptionAr': descriptionAr,
      'descriptionEn': descriptionEn,
      'brand': brand,
      'modelNumber': modelNumber,
      'normalizedMatchKey': normalizedMatchKey.isNotEmpty
          ? normalizedMatchKey
          : buildNormalizedKey(brand, modelNumber),
      'category': category,
      'subCategory': subCategory,
      'imageUrl': imageUrl,
      'images': images,
      'variations': variations,
      'barcodes': barcodes,
      'supplierOffers': supplierOffers.map((o) => o.toJson()).toList(),
      'manualPriceOverride': manualPriceOverride == null
          ? null
          : odRoundMoney(manualPriceOverride!),
      'cachedBestSellingPrice': odRoundMoney(cachedBestSellingPrice),
      'cachedBestWholesalePrice': odRoundMoney(cachedBestWholesalePrice),
      'cachedBestSupplierId': cachedBestSupplierId,
      'cachedBestSupplierName': cachedBestSupplierName,
      'isFrozen': isFrozen,
      'isActive': isActive,
      'isArchived': isArchived,
      'totalSoldUnits': totalSoldUnits,
      'totalReturnedUnits': totalReturnedUnits,
      'uniqueBuyerIds': uniqueBuyerIds,
      'totalNetProfitGenerated': odRoundMoney(totalNetProfitGenerated),
      'lastSyncedAt': Timestamp.fromDate(lastSyncedAt),
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  OnDemandProductModel copyWith({
    String? id,
    String? name,
    String? nameAr,
    String? nameEn,
    String? description,
    String? descriptionAr,
    String? descriptionEn,
    String? brand,
    String? modelNumber,
    String? normalizedMatchKey,
    String? category,
    String? subCategory,
    String? imageUrl,
    List<String>? images,
    List<String>? variations,
    List<String>? barcodes,
    List<SupplierOfferModel>? supplierOffers,
    double? manualPriceOverride,
    bool clearManualPriceOverride = false,
    double? cachedBestSellingPrice,
    double? cachedBestWholesalePrice,
    String? cachedBestSupplierId,
    String? cachedBestSupplierName,
    bool? isFrozen,
    bool? isActive,
    bool? isArchived,
    int? totalSoldUnits,
    int? totalReturnedUnits,
    List<String>? uniqueBuyerIds,
    double? totalNetProfitGenerated,
    DateTime? lastSyncedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return OnDemandProductModel(
      id: id ?? this.id,
      name: name ?? this.name,
      nameAr: nameAr ?? this.nameAr,
      nameEn: nameEn ?? this.nameEn,
      description: description ?? this.description,
      descriptionAr: descriptionAr ?? this.descriptionAr,
      descriptionEn: descriptionEn ?? this.descriptionEn,
      brand: brand ?? this.brand,
      modelNumber: modelNumber ?? this.modelNumber,
      normalizedMatchKey: normalizedMatchKey ?? this.normalizedMatchKey,
      category: category ?? this.category,
      subCategory: subCategory ?? this.subCategory,
      imageUrl: imageUrl ?? this.imageUrl,
      images: images ?? this.images,
      variations: variations ?? this.variations,
      barcodes: barcodes ?? this.barcodes,
      supplierOffers: supplierOffers ?? this.supplierOffers,
      manualPriceOverride: clearManualPriceOverride
          ? null
          : (manualPriceOverride ?? this.manualPriceOverride),
      cachedBestSellingPrice:
      cachedBestSellingPrice ?? this.cachedBestSellingPrice,
      cachedBestWholesalePrice:
      cachedBestWholesalePrice ?? this.cachedBestWholesalePrice,
      cachedBestSupplierId: cachedBestSupplierId ?? this.cachedBestSupplierId,
      cachedBestSupplierName:
      cachedBestSupplierName ?? this.cachedBestSupplierName,
      isFrozen: isFrozen ?? this.isFrozen,
      isActive: isActive ?? this.isActive,
      isArchived: isArchived ?? this.isArchived,
      totalSoldUnits: totalSoldUnits ?? this.totalSoldUnits,
      totalReturnedUnits: totalReturnedUnits ?? this.totalReturnedUnits,
      uniqueBuyerIds: uniqueBuyerIds ?? this.uniqueBuyerIds,
      totalNetProfitGenerated:
      totalNetProfitGenerated ?? this.totalNetProfitGenerated,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    nameAr,
    nameEn,
    description,
    descriptionAr,
    descriptionEn,
    brand,
    modelNumber,
    normalizedMatchKey,
    category,
    subCategory,
    imageUrl,
    images,
    variations,
    barcodes,
    supplierOffers,
    manualPriceOverride,
    cachedBestSellingPrice,
    cachedBestWholesalePrice,
    cachedBestSupplierId,
    cachedBestSupplierName,
    isFrozen,
    isActive,
    isArchived,
    totalSoldUnits,
    totalReturnedUnits,
    uniqueBuyerIds,
    totalNetProfitGenerated,
    lastSyncedAt,
    createdAt,
    updatedAt,
  ];
}