import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ecommerce_core_app/features/on_demand/core/on_demand_ui.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_config_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_order_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_product_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_staging_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_supplier_model.dart';
import 'package:ecommerce_core_app/features/on_demand/data/repos/on_demand_core_repo.dart';

class GoogleImageCandidate {
  final String link;
  final String title;

  const GoogleImageCandidate({
    required this.link,
    required this.title,
  });
}

class OnDemandAiPipelineService {
  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;
  final FirebaseStorage _storage;
  final OnDemandCoreRepo _coreRepo;

  OnDemandAiPipelineService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
    FirebaseStorage? storage,
    OnDemandCoreRepo? coreRepo,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ?? FirebaseFunctions.instance,
        _storage = storage ?? FirebaseStorage.instance,
        _coreRepo = coreRepo ?? OnDemandCoreRepo(firestore: firestore);

  /// بصمة نصية حتمية بـ Dart صافي (بدون باكدجات إضافية) لتوفير 80% من تكلفة الـ AI
  static String computeMessageHash(String rawInput) {
    final normalized =
    rawInput.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    int hash1 = 0x811c9dc5;
    int hash2 = 0x9e3779b1;
    for (int i = 0; i < normalized.length; i++) {
      final code = normalized.codeUnitAt(i);
      hash1 ^= code;
      hash1 = (hash1 * 0x01000193) & 0xFFFFFFFF;
      hash2 ^= (code + i);
      hash2 = (hash2 * 0x85ebca6b) & 0xFFFFFFFF;
    }
    return '${hash1.toRadixString(16).padLeft(8, '0')}${hash2.toRadixString(16).padLeft(8, '0')}';
  }

  // =======================================================
  // 1. الاستماع لصندوق الاستيراد الجماعي والحجر الصحي (Staging Inbox)
  // =======================================================

  Stream<List<OnDemandStagingItemModel>> watchStagingItems({
    StagingStatus? statusFilter,
  }) {
    return _firestore
        .collection(OnDemandCollections.staging)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((d) => OnDemandStagingItemModel.fromJson(d.data(), d.id))
          .where((item) => statusFilter == null || item.status == statusFilter)
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  // =======================================================
  // 2. الرفع الجماعي وتحليل الصور بالـ Vision AI (JSON مهيكل)
  // =======================================================

  Future<List<OnDemandStagingItemModel>> processCatalogImagesBatch({
    required List<File> imageFiles,
    required OnDemandSupplierModel supplier,
    String rawCaption = '',
    void Function(int current, int total)? onProgress,
  }) async {
    if (imageFiles.isEmpty) return const [];

    final config = await _coreRepo.getConfig();
    final batchId = 'batch_${DateTime.now().millisecondsSinceEpoch}';
    final List<OnDemandStagingItemModel> createdItems = [];

    for (int i = 0; i < imageFiles.length; i++) {
      onProgress?.call(i + 1, imageFiles.length);
      final file = imageFiles[i];
      final bytes = await file.readAsBytes();
      final base64Img = base64Encode(bytes);

      // 1. رفع الصورة الأصلية إلى Storage
      final storageRef = _storage.ref().child(
        'on_demand_staging/${supplier.id}/${batchId}_$i.jpg',
      );
      await storageRef.putData(
        bytes,
        SettableMetadata(contentType: 'image/jpeg'),
      );
      final imageUrl = await storageRef.getDownloadURL();

      // 2. استخراج البيانات المهيكلة من الصورة عبر Cloud Function
      OnDemandJsonMap aiData = {};
      try {
        final callable =
        _functions.httpsCallable('analyzeOnDemandCatalogImage');
        final res = await callable.call({
          'imageBase64': base64Img,
          'rawCaption': rawCaption,
          'supplierName': supplier.name,
        });
        if (res.data is Map) {
          aiData = OnDemandJsonMap.from(res.data as Map);
        }
      } catch (_) {
        aiData = {
          'nameSuggestions': ['منتج جديد — يرجى التسمية'],
          'confidence': 0.3,
        };
      }

      final suggestions = odParseStringList(aiData['nameSuggestions']);
      final selectedName = suggestions.isNotEmpty
          ? suggestions.first
          : (aiData['nameAr'] ?? aiData['nameEn'] ?? 'منتج جديد')
          .toString()
          .trim();
      final nameAr = (aiData['nameAr'] ?? selectedName).toString().trim();
      final nameEn = (aiData['nameEn'] ?? selectedName).toString().trim();
      final brand = (aiData['brand'] ?? '').toString().trim();
      final modelNumber = (aiData['modelNumber'] ?? '').toString().trim();
      final normalizedKey =
      OnDemandProductModel.buildNormalizedKey(brand, modelNumber);
      final category =
      (aiData['mainCategory'] ?? 'Uncategorized').toString().trim();
      final subCategory =
      (aiData['subCategory'] ?? 'Uncategorized').toString().trim();
      final extractedWholesale =
      odParseDouble(aiData['extractedWholesalePrice']);
      final confidence =
      odParseDouble(aiData['confidence'], defaultValue: 0.75);

      // 3. كاشف التكرار الذكي + حارس الكوارث (الحجر الصحي)
      OnDemandProductModel? duplicate;
      if (normalizedKey.isNotEmpty) {
        duplicate = await _coreRepo.findDuplicateProduct(
          brand: brand,
          modelNumber: modelNumber,
        );
      }

      double previousWholesale = 0.0;
      StagingItemType itemType = StagingItemType.newItem;

      if (duplicate != null) {
        itemType = StagingItemType.duplicateCandidate;
        for (final offer in duplicate.supplierOffers) {
          if (offer.supplierId == supplier.id) {
            previousWholesale = offer.wholesalePrice;
            if (extractedWholesale > 0 &&
                config.isPriceAnomaly(previousWholesale, extractedWholesale)) {
              itemType = StagingItemType.quarantinePriceAnomaly;
            } else {
              itemType = StagingItemType.priceUpdate;
            }
            break;
          }
        }
      }

      final calculatedSelling = extractedWholesale > 0
          ? config.calculateSellingPrice(
        extractedWholesale,
        supplierCustomPercent: supplier.customProfitPercent,
        supplierCustomFloorEgp: supplier.customMinProfitFloorEgp,
      )
          : 0.0;

      final docRef = _firestore.collection(OnDemandCollections.staging).doc();
      final now = DateTime.now();

      final stagingItem = OnDemandStagingItemModel(
        id: docRef.id,
        batchId: batchId,
        type: itemType,
        status: StagingStatus.pending,
        supplierId: supplier.id,
        supplierName: supplier.name,
        sourceType: CatalogSourceType.manualBatch,
        rawCaption: rawCaption.trim(),
        messageHash: computeMessageHash(
          '${supplier.id}|$selectedName|$extractedWholesale|${bytes.length}',
        ),
        sourceImageUrl: imageUrl,
        cleanImages: [imageUrl],
        aiNameSuggestions:
        suggestions.isNotEmpty ? suggestions : [selectedName],
        selectedName: selectedName,
        selectedNameAr: nameAr,
        selectedNameEn: nameEn,
        brand: brand,
        modelNumber: modelNumber,
        normalizedMatchKey: normalizedKey,
        suggestedCategory: category,
        suggestedSubCategory: subCategory,
        extractedWholesalePrice: extractedWholesale,
        previousWholesalePrice: previousWholesale,
        calculatedSellingPrice: calculatedSelling,
        aiConfidenceScore: confidence,
        matchedExistingProductId: duplicate?.id ?? '',
        matchedExistingProductName: duplicate?.name ?? '',
        matchedExistingBestWholesale: duplicate?.cachedBestWholesalePrice ?? 0.0,
        createdAt: now,
        updatedAt: now,
      );

      await docRef.set(stagingItem.toJson());
      createdItems.add(stagingItem);
    }

    return createdItems;
  }

  // =======================================================
  // 3. إعادة استخدام دوالك الحالية للوصف وجلب صور جوجل
  // =======================================================

  Future<String> generateDescriptionViaExistingFunction(
      String productName,
      ) async {
    final callable = _functions.httpsCallable('generateProductDescription');
    final res = await callable.call({'productName': productName.trim()});
    final OnDemandJsonMap data =
    res.data is Map ? OnDemandJsonMap.from(res.data as Map) : {};
    return (data['description'] ?? '').toString().trim();
  }

  Future<List<GoogleImageCandidate>> searchGoogleImagesViaExistingFunction(
      String query,
      ) async {
    final callable = _functions.httpsCallable('searchGoogleImages');
    final res = await callable.call({'query': query.trim()});
    final OnDemandJsonMap data =
    res.data is Map ? OnDemandJsonMap.from(res.data as Map) : {};
    final rawList =
    (data['images'] is List) ? (data['images'] as List) : const [];

    return rawList
        .whereType()
        .map((m) => GoogleImageCandidate(
      link: (m['link'] ?? '').toString().trim(),
      title: (m['title'] ?? '').toString().trim(),
    ))
        .where((c) => c.link.isNotEmpty)
        .toList();
  }

  // =======================================================
  // 4. اعتماد النشر / الدمج كمورد بديل / الرفض من طابور المراجعة
  // =======================================================

  Future<void> updateStagingDraft(OnDemandStagingItemModel item) async {
    await _firestore
        .collection(OnDemandCollections.staging)
        .doc(item.id)
        .set(
      item.copyWith(updatedAt: DateTime.now()).toJson(),
      SetOptions(merge: true),
    );
  }

  /// اعتماد عنصر الاستيراد ونشره كمنتج جديد (مع توليد الوصف التلقائي لو فارغ)
  Future<String> approveStagingItemAsNewProduct({
    required OnDemandStagingItemModel item,
    required OnDemandConfigModel config,
    bool autoGenerateDescriptionIfEmpty = true,
  }) async {
    if (item.selectedName.trim().isEmpty) {
      throw Exception('يجب اختيار أو كتابة اسم المنتج قبل النشر');
    }
    if (item.extractedWholesalePrice <= 0) {
      throw Exception('يجب إدخال سعر الجملة قبل النشر');
    }

    String description = item.aiGeneratedDescription.trim();
    if (description.isEmpty && autoGenerateDescriptionIfEmpty) {
      try {
        description =
        await generateDescriptionViaExistingFunction(item.selectedName);
      } catch (_) {
        description = '';
      }
    }

    final supplier = await _coreRepo.getSupplierById(item.supplierId);
    final now = DateTime.now();

    final images = item.cleanImages.isNotEmpty
        ? item.cleanImages
        : (item.sourceImageUrl.isNotEmpty
        ? [item.sourceImageUrl]
        : <String>[]);

    final offer = SupplierOfferModel(
      supplierId: item.supplierId,
      supplierName: supplier?.name ?? item.supplierName,
      wholesalePrice: item.extractedWholesalePrice,
      supplierReliabilityScore: supplier?.reliabilityScore ?? 85.0,
      isAvailable: true,
      isSupplierActive: supplier?.isActive ?? true,
      lastSyncedAt: now,
    );

    final newProduct = OnDemandProductModel(
      id: '',
      name: item.selectedName.trim(),
      nameAr: item.selectedNameAr.isNotEmpty
          ? item.selectedNameAr.trim()
          : item.selectedName.trim(),
      nameEn: item.selectedNameEn.isNotEmpty
          ? item.selectedNameEn.trim()
          : item.selectedName.trim(),
      description: description,
      descriptionAr: description,
      brand: item.brand.trim(),
      modelNumber: item.modelNumber.trim(),
      normalizedMatchKey: item.normalizedMatchKey.isNotEmpty
          ? item.normalizedMatchKey
          : OnDemandProductModel.buildNormalizedKey(
        item.brand,
        item.modelNumber,
      ),
      category: item.suggestedCategory,
      subCategory: item.suggestedSubCategory,
      imageUrl: images.isNotEmpty ? images.first : '',
      images: images,
      supplierOffers: [offer],
      manualPriceOverride: item.calculatedSellingPrice > 0
          ? item.calculatedSellingPrice
          : null,
      lastSyncedAt: now,
      createdAt: now,
      updatedAt: now,
    );

    final productId = await _coreRepo.upsertProduct(
      newProduct,
      config: config,
      supplierCustomPercent: supplier?.customProfitPercent,
      supplierCustomFloorEgp: supplier?.customMinProfitFloorEgp,
    );

    await _firestore
        .collection(OnDemandCollections.staging)
        .doc(item.id)
        .update({
      'status': StagingStatus.approved.name,
      'aiGeneratedDescription': description,
      'matchedExistingProductId': productId,
      'updatedAt': Timestamp.fromDate(now),
    });

    return productId;
  }

  /// دمج عنصر الاستيراد كمورد بديل أو تحديث سعره داخل منتج قائم (بلمسة واحدة)
  Future<void> mergeStagingItemIntoExistingProduct({
    required OnDemandStagingItemModel item,
    required String targetProductId,
    required OnDemandConfigModel config,
  }) async {
    if (item.extractedWholesalePrice <= 0) {
      throw Exception('سعر الجملة غير صالح للدمج');
    }

    final supplier = await _coreRepo.getSupplierById(item.supplierId);
    final now = DateTime.now();

    final offer = SupplierOfferModel(
      supplierId: item.supplierId,
      supplierName: supplier?.name ?? item.supplierName,
      wholesalePrice: item.extractedWholesalePrice,
      previousWholesalePrice: item.previousWholesalePrice,
      supplierReliabilityScore: supplier?.reliabilityScore ?? 85.0,
      isAvailable: true,
      isSupplierActive: supplier?.isActive ?? true,
      lastSyncedAt: now,
    );

    await _coreRepo.mergeSupplierOfferIntoProduct(
      productId: targetProductId,
      offer: offer,
      config: config,
      supplierCustomPercent: supplier?.customProfitPercent,
      supplierCustomFloorEgp: supplier?.customMinProfitFloorEgp,
    );

    await _firestore
        .collection(OnDemandCollections.staging)
        .doc(item.id)
        .update({
      'status': StagingStatus.merged.name,
      'matchedExistingProductId': targetProductId,
      'updatedAt': Timestamp.fromDate(now),
    });
  }

  Future<void> rejectStagingItem(String stagingId, {String? notes}) async {
    await _firestore
        .collection(OnDemandCollections.staging)
        .doc(stagingId)
        .update({
      'status': StagingStatus.rejected.name,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  // =======================================================
  // 5. الربط المباشر بالبوتات (تيليجرام + الرابط السحري + واتساب) + رفع QC
  // =======================================================

  Future<bool> dispatchOrderToSupplierBot(String orderId) async {
    try {
      final callable = _functions.httpsCallable('dispatchOnDemandSupplierBot');
      final res = await callable.call({'orderId': orderId});
      final OnDemandJsonMap data =
      res.data is Map ? OnDemandJsonMap.from(res.data as Map) : {};
      return data['sent'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> dispatchOrderToRunnerBot(String orderId) async {
    try {
      final callable = _functions.httpsCallable('dispatchOnDemandRunnerBot');
      final res = await callable.call({'orderId': orderId});
      final OnDemandJsonMap data =
      res.data is Map ? OnDemandJsonMap.from(res.data as Map) : {};
      return data['sent'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<OnDemandJsonMap> triggerSupplierSheetSync(String supplierId) async {
    final callable = _functions.httpsCallable('syncOnDemandSupplierSheet');
    final res = await callable.call({'supplierId': supplierId});
    return res.data is Map ? OnDemandJsonMap.from(res.data as Map) : {};
  }

  String buildMagicLinkUrl({
    required OnDemandConfigModel config,
    required OnDemandOrderModel order,
  }) {
    final base = config.magicLinkBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty || order.magicLinkToken.isEmpty) return '';
    return '$base?orderId=${order.id}&token=${order.magicLinkToken}';
  }

  Future<void> launchWhatsAppSupplierPing({
    required OnDemandSupplierModel supplier,
    required OnDemandOrderModel order,
    required OnDemandConfigModel config,
  }) async {
    String cleanPhone = (supplier.whatsappNumber.isNotEmpty
        ? supplier.whatsappNumber
        : supplier.phone)
        .replaceAll(RegExp(r'[^0-9]'), '');

    if (cleanPhone.startsWith('0') && cleanPhone.length == 11) {
      cleanPhone = '2$cleanPhone';
    }
    if (cleanPhone.isEmpty) {
      throw Exception('لا يوجد رقم واتساب مسجل لهذا المورد');
    }

    final itemsText = order.items
        .map(
          (i) =>
      '• ${i.productName} | الكمية: ${i.quantity} | الجملة: ${i.effectiveUnitWholesale} ج.م',
    )
        .join('\n');

    final magicUrl = buildMagicLinkUrl(config: config, order: order);

    final buffer = StringBuffer()
      ..writeln('السلام عليكم أستاذ ${supplier.name} 👋')
      ..writeln('طلب حجز فوري من *RAMY STORE* — كود: *${order.displayCode}*')
      ..writeln('التاريخ: ${OnDemandUI.formatDateRaw(order.createdAt)}')
      ..writeln('------------------')
      ..writeln(itemsText)
      ..writeln('------------------');

    if (magicUrl.isNotEmpty) {
      buffer.writeln('للتأكيد بلمسة واحدة (متاح / غير متاح / تعديل السعر):');
      buffer.writeln(magicUrl);
    } else {
      buffer.writeln('برجاء الرد بـ (1) لو متاح ومحجوز، أو (2) لو غير متاح.');
    }

    final uri = Uri.parse(
      'https://wa.me/$cleanPhone?text=${Uri.encodeComponent(buffer.toString())}',
    );

    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw Exception('تعذر فتح تطبيق واتساب على الجهاز');
    }
  }

  /// رفع صورة التوثيق الإجبارية قبل التغليف (QC Photo)
  Future<String> uploadQcPhotoFile({
    required String orderId,
    required File photoFile,
  }) async {
    final bytes = await photoFile.readAsBytes();
    final ref = _storage.ref().child(
      'on_demand_qc/$orderId/qc_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
    await ref.putData(bytes, SettableMetadata(contentType: 'image/jpeg'));
    return ref.getDownloadURL();
  }
}