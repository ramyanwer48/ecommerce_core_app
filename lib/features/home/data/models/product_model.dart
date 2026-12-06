import 'package:cloud_firestore/cloud_firestore.dart';

double _parseDouble(dynamic value, {double defaultValue = 0.0}) {
  if (value == null) return defaultValue;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().trim()) ?? defaultValue;
}

int _parseInt(dynamic value, {int defaultValue = 0}) {
  if (value == null) return defaultValue;
  if (value is int) return value;
  if (value is num) return value.toInt();
  final String text = value.toString().trim();
  return int.tryParse(text) ?? double.tryParse(text)?.toInt() ?? defaultValue;
}

bool _parseBool(dynamic value, {required bool defaultValue}) {
  if (value == null) return defaultValue;
  if (value is bool) return value;
  if (value is num) return value != 0;
  final String text = value.toString().trim().toLowerCase();
  if (text == 'true' || text == '1') return true;
  if (text == 'false' || text == '0') return false;
  return defaultValue;
}

List<String> _parseStringList(dynamic value) {
  if (value is! List) return <String>[];
  return value
      .where((e) => e != null)
      .map((e) => e.toString().trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

DateTime _parseDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String && value.trim().isNotEmpty) {
    return DateTime.tryParse(value.trim()) ?? DateTime.now();
  }
  return DateTime.now();
}

DateTime? _parseNullableDate(dynamic value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String && value.trim().isNotEmpty) {
    return DateTime.tryParse(value.trim());
  }
  return null;
}

class ProductBatch {
  final String batchId;
  final int quantity;
  final double costPrice;
  final DateTime dateAdded;

  ProductBatch({
    required this.batchId,
    required this.quantity,
    required this.costPrice,
    required this.dateAdded,
  });

  Map<String, dynamic> toJson() => {
    'batchId': batchId,
    'quantity': quantity,
    'costPrice': costPrice,
    'dateAdded': dateAdded.toIso8601String(),
  };

  factory ProductBatch.fromJson(Map<String, dynamic> json) {
    final double resolvedCost = json['costPrice'] != null
        ? _parseDouble(json['costPrice'])
        : _parseDouble(json['sellingPrice']);

    return ProductBatch(
      batchId: json['batchId']?.toString() ?? '',
      quantity: _parseInt(json['quantity']),
      costPrice: resolvedCost,
      dateAdded: _parseDate(json['dateAdded']),
    );
  }
}

class ProductModel {
  final String id;
  final String name;
  final String nameAr;
  final String nameEn;
  final String description;
  final String descriptionAr;
  final String descriptionEn;
  final double price;
  final double oldPrice;
  final int salesCount;
  final double rating;
  final int reviewsCount;
  final String imageUrl;
  final List<String> images;
  final List<String> variations;
  final String category;
  final String subCategory;
  final List<String> barcodes;
  final String unitOfMeasure;
  final String storageLocation;
  final bool inStock;
  final bool isActive;
  final List<ProductBatch> batches;
  final int _dbStockQuantity;

  /// خصائص الربط الديناميكي لمنتجات التوريد والأمانة (صفر ثوابت)
  final bool isOnDemand;
  final bool isConsignment;
  final bool showAvailabilityBadge;
  final String availabilityBadgeAr;
  final String availabilityBadgeEn;
  final String availabilityBadgeColorHex;
  final DateTime? updatedAt;

  int get stockQuantity {
    if (batches.isNotEmpty) {
      return batches.fold(0, (sum, batch) => sum + batch.quantity);
    }
    return _dbStockQuantity;
  }

  String localizedName(bool isArabic) {
    if (isArabic) {
      return nameAr.trim().isNotEmpty ? nameAr : name;
    }
    return nameEn.trim().isNotEmpty ? nameEn : name;
  }

  String localizedDescription(bool isArabic) {
    if (isArabic) {
      return descriptionAr.trim().isNotEmpty ? descriptionAr : description;
    }
    return descriptionEn.trim().isNotEmpty ? descriptionEn : description;
  }

  String localizedAvailabilityBadge(bool isArabic) {
    if (isArabic) return availabilityBadgeAr.trim();
    return availabilityBadgeEn.trim();
  }

  ProductModel({
    required this.id,
    required this.name,
    this.nameAr = '',
    this.nameEn = '',
    required this.description,
    this.descriptionAr = '',
    this.descriptionEn = '',
    required this.price,
    this.oldPrice = 0.0,
    this.salesCount = 0,
    this.rating = 0.0,
    this.reviewsCount = 0,
    required this.imageUrl,
    required this.images,
    required this.variations,
    required this.category,
    this.subCategory = 'Uncategorized',
    this.barcodes = const [],
    this.unitOfMeasure = 'Piece',
    this.storageLocation = 'Main Storage',
    this.inStock = true,
    this.isActive = true,
    required this.batches,
    int dbStockQuantity = 0,
    this.isOnDemand = false,
    this.isConsignment = false,
    this.showAvailabilityBadge = false,
    this.availabilityBadgeAr = '',
    this.availabilityBadgeEn = '',
    this.availabilityBadgeColorHex = '',
    this.updatedAt,
  }) : _dbStockQuantity = dbStockQuantity;

  factory ProductModel.fromJson(Map<String, dynamic> json, String documentId) {
    List<String> parsedImages = _parseStringList(json['imageUrls']);
    if (parsedImages.isEmpty) {
      parsedImages = _parseStringList(json['images']);
    }

    String resolvedImageUrl = json['imageUrl']?.toString().trim() ?? '';
    if (parsedImages.isEmpty && resolvedImageUrl.isNotEmpty) {
      parsedImages = [resolvedImageUrl];
    } else if (resolvedImageUrl.isEmpty && parsedImages.isNotEmpty) {
      resolvedImageUrl = parsedImages.first;
    }

    final List<String> parsedVariations = _parseStringList(json['variations']);

    List<String> parsedBarcodes = _parseStringList(json['barcodes']);
    if (parsedBarcodes.isEmpty) {
      final String singleBarcode = json['barcode']?.toString().trim() ?? '';
      if (singleBarcode.isNotEmpty) {
        parsedBarcodes = [singleBarcode];
      }
    }

    final List<ProductBatch> parsedBatches = [];
    final dynamic rawBatches = json['batches'];
    if (rawBatches is List) {
      for (final b in rawBatches) {
        if (b is Map) {
          parsedBatches.add(
            ProductBatch.fromJson(Map<String, dynamic>.from(b)),
          );
        }
      }
      parsedBatches.sort((a, b) => a.dateAdded.compareTo(b.dateAdded));
    }

    final double resolvedPrice = _parseDouble(json['price']);
    final double resolvedOldPrice = _parseDouble(json['oldPrice']);
    final int resolvedSalesCount = _parseInt(json['salesCount']);
    final double resolvedRating = _parseDouble(json['rating']);
    final int resolvedReviewsCount = _parseInt(json['reviewsCount']);
    final int resolvedStockQty = _parseInt(json['stockQuantity']);

    final int calculatedStock = parsedBatches.isNotEmpty
        ? parsedBatches.fold(0, (sum, b) => sum + b.quantity)
        : resolvedStockQty;
    final bool resolvedInStock =
        _parseBool(json['inStock'], defaultValue: false) || calculatedStock > 0;

    final String resolvedId =
    documentId.isNotEmpty ? documentId : (json['id']?.toString() ?? '');
    final String resolvedName =
    (json['name'] ?? json['title'] ?? '').toString();
    final String resolvedStorageLocation =
    (json['storageLocation'] ?? 'Main Storage').toString();

    return ProductModel(
      id: resolvedId,
      name: resolvedName,
      nameAr: (json['nameAr'] ?? '').toString(),
      nameEn: (json['nameEn'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      descriptionAr: (json['descriptionAr'] ?? '').toString(),
      descriptionEn: (json['descriptionEn'] ?? '').toString(),
      price: resolvedPrice,
      oldPrice: resolvedOldPrice,
      salesCount: resolvedSalesCount,
      rating: resolvedRating,
      reviewsCount: resolvedReviewsCount,
      imageUrl: resolvedImageUrl,
      images: parsedImages,
      variations: parsedVariations,
      category: (json['category'] ?? 'General').toString(),
      subCategory: (json['subCategory'] ?? 'Uncategorized').toString(),
      barcodes: parsedBarcodes,
      unitOfMeasure: (json['unitOfMeasure'] ?? 'Piece').toString(),
      storageLocation: resolvedStorageLocation,
      inStock: resolvedInStock,
      isActive: _parseBool(json['isActive'], defaultValue: true),
      batches: parsedBatches,
      dbStockQuantity: resolvedStockQty,
      isOnDemand: _parseBool(
        json['isOnDemand'],
        defaultValue: resolvedStorageLocation.startsWith('ON_DEMAND_'),
      ),
      isConsignment: _parseBool(
        json['isConsignment'],
        defaultValue: resolvedStorageLocation == 'ON_DEMAND_CONSIGNMENT',
      ),
      showAvailabilityBadge: _parseBool(
        json['showAvailabilityBadge'],
        defaultValue: false,
      ),
      availabilityBadgeAr: (json['availabilityBadgeAr'] ?? '').toString(),
      availabilityBadgeEn: (json['availabilityBadgeEn'] ?? '').toString(),
      availabilityBadgeColorHex:
      (json['availabilityBadgeColorHex'] ?? '').toString(),
      updatedAt:
      _parseNullableDate(json['updatedAt']) ?? _parseNullableDate(json['createdAt']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      if (nameAr.isNotEmpty) 'nameAr': nameAr,
      if (nameEn.isNotEmpty) 'nameEn': nameEn,
      'description': description,
      if (descriptionAr.isNotEmpty) 'descriptionAr': descriptionAr,
      if (descriptionEn.isNotEmpty) 'descriptionEn': descriptionEn,
      'price': price,
      'oldPrice': oldPrice,
      'salesCount': salesCount,
      'rating': rating,
      'reviewsCount': reviewsCount,
      'imageUrl': imageUrl,
      'imageUrls': images,
      'images': images,
      'variations': variations,
      'category': category,
      'subCategory': subCategory,
      'barcodes': barcodes,
      'unitOfMeasure': unitOfMeasure,
      'storageLocation': storageLocation,
      'inStock': inStock,
      'isActive': isActive,
      'stockQuantity': stockQuantity,
      'batches': batches.map((b) => b.toJson()).toList(),
    };
  }
}