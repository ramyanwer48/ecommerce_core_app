import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:equatable/equatable.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:ecommerce_core_app/features/admin/services/google_image_service.dart';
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

/// نتيجة التحليل المباشر لصور منتج داخل نافذة إضافة/تعديل منتج جديد
class DirectProductPhotoExtractionResult {
  final String selectedName;
  final List<String> nameSuggestions;
  final String brand;
  final String modelNumber;
  final String mainCategory;
  final String subCategory;
  final double extractedWholesalePrice;
  final String generatedDescription;
  final List<String> uploadedImageUrls;
  final List<GoogleImageCandidate> googleImageCandidates;

  const DirectProductPhotoExtractionResult({
    required this.selectedName,
    required this.nameSuggestions,
    required this.brand,
    required this.modelNumber,
    required this.mainCategory,
    required this.subCategory,
    required this.extractedWholesalePrice,
    required this.generatedDescription,
    required this.uploadedImageUrls,
    required this.googleImageCandidates,
  });
}

/// سجل تفصيلي لصورة تم تخطّيها كمكررة في تقرير الدفعة
class SkippedDuplicateEntry extends Equatable {
  final String localFilePath;
  final String reason;
  final String matchedItemName;
  final String matchedImageUrl;
  final String matchedLocalFilePath;
  final int? visualDistance;

  const SkippedDuplicateEntry({
    required this.localFilePath,
    required this.reason,
    this.matchedItemName = '',
    this.matchedImageUrl = '',
    this.matchedLocalFilePath = '',
    this.visualDistance,
  });

  @override
  List<Object?> get props => [
    localFilePath,
    reason,
    matchedItemName,
    matchedImageUrl,
    matchedLocalFilePath,
    visualDistance,
  ];
}

/// ملخص دقيق وشامل لنتيجة الرفع الجماعي أو الرفع متعدد الزوايا
class CatalogBatchSummary extends Equatable {
  final String batchId;
  final String supplierId;
  final String supplierName;
  final String rawCaption;
  final bool isMultiAngleMode;
  final DateTime createdAt;
  final int totalReceived;
  final List<OnDemandStagingItemModel> createdItems;
  final List<SkippedDuplicateEntry> skippedDuplicates;
  final int aiFailedCount;
  final int uploadFailedCount;
  final String? firstUploadError;

  const CatalogBatchSummary({
    required this.batchId,
    required this.supplierId,
    required this.supplierName,
    this.rawCaption = '',
    this.isMultiAngleMode = false,
    required this.createdAt,
    required this.totalReceived,
    required this.createdItems,
    this.skippedDuplicates = const [],
    required this.aiFailedCount,
    this.uploadFailedCount = 0,
    this.firstUploadError,
  });

  int get skippedDuplicatesCount => skippedDuplicates.length;

  CatalogBatchSummary withoutSkippedFile(String filePath) {
    final remaining =
    skippedDuplicates.where((e) => e.localFilePath != filePath).toList();
    return CatalogBatchSummary(
      batchId: batchId,
      supplierId: supplierId,
      supplierName: supplierName,
      rawCaption: rawCaption,
      isMultiAngleMode: isMultiAngleMode,
      createdAt: createdAt,
      totalReceived: totalReceived,
      createdItems: createdItems,
      skippedDuplicates: remaining,
      aiFailedCount: aiFailedCount,
      uploadFailedCount: uploadFailedCount,
      firstUploadError: firstUploadError,
    );
  }

  @override
  List<Object?> get props => [
    batchId,
    supplierId,
    supplierName,
    rawCaption,
    isMultiAngleMode,
    createdAt,
    totalReceived,
    createdItems,
    skippedDuplicates,
    aiFailedCount,
    uploadFailedCount,
    firstUploadError,
  ];
}

/// نتيجة عمليات الاعتماد أو الرفض الجماعي
class StagingBatchActionResult {
  final int succeededCount;
  final int skippedCount;
  final String? firstError;

  const StagingBatchActionResult({
    required this.succeededCount,
    required this.skippedCount,
    this.firstError,
  });
}

class _VisualReference {
  String name;
  String imageUrl;
  final String localFilePath;
  final String byteHash;
  final String visualHash;

  _VisualReference({
    required this.name,
    required this.imageUrl,
    this.localFilePath = '',
    required this.byteHash,
    required this.visualHash,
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

  static String computeBytesHash(String scopeKey, Uint8List bytes) {
    int hash1 = 0x811c9dc5;
    int hash2 = 0x9e3779b1;
    final cleanScope = scopeKey.trim().toLowerCase();

    for (int i = 0; i < cleanScope.length; i++) {
      final code = cleanScope.codeUnitAt(i);
      hash1 ^= code;
      hash1 = (hash1 * 0x01000193) & 0xFFFFFFFF;
      hash2 ^= (code + i);
      hash2 = (hash2 * 0x85ebca6b) & 0xFFFFFFFF;
    }

    for (int i = 0; i < bytes.length; i++) {
      final b = bytes[i];
      hash1 ^= b;
      hash1 = (hash1 * 0x01000193) & 0xFFFFFFFF;
      hash2 ^= (b + i);
      hash2 = (hash2 * 0x85ebca6b) & 0xFFFFFFFF;
    }

    hash1 ^= bytes.length;
    hash1 = (hash1 * 0x01000193) & 0xFFFFFFFF;

    return '${hash1.toRadixString(16).padLeft(8, '0')}${hash2.toRadixString(16).padLeft(8, '0')}';
  }

  Future<void> _deleteStagingStorageImageSafely(String imageUrl) async {
    final url = imageUrl.trim();
    if (url.isEmpty || !url.contains('on_demand_staging')) return;
    try {
      await _storage.refFromURL(url).delete();
    } catch (_) {}
  }

  // =======================================================
  // 1. الاستماع لصندوق الاستيراد الجماعي والحجر الصحي
  // =======================================================

  Stream<List<OnDemandStagingItemModel>> watchStagingItems({
    StagingStatus? statusFilter,
    int limit = 120,
  }) {
    final baseRef = _firestore.collection(OnDemandCollections.staging);
    final filteredQuery = statusFilter != null
        ? baseRef.where('status', isEqualTo: statusFilter.name)
        : baseRef;
    final finalQuery = limit > 0 ? filteredQuery.limit(limit) : filteredQuery;

    return finalQuery.snapshots().map((snap) {
      final list = snap.docs
          .map((d) => OnDemandStagingItemModel.fromJson(d.data(), d.id))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  // =======================================================
  // 2. الرفع الجماعي (كل صورة = منتج مستقل) مع تقرير المكررات
  // =======================================================

  Future<List<OnDemandStagingItemModel>> processCatalogImagesBatch({
    required List<File> imageFiles,
    required OnDemandSupplierModel supplier,
    String rawCaption = '',
    bool skipDuplicateCheck = false,
    void Function(int current, int total)? onProgress,
  }) async {
    final summary = await processCatalogImagesBatchDetailed(
      imageFiles: imageFiles,
      supplier: supplier,
      rawCaption: rawCaption,
      skipDuplicateCheck: skipDuplicateCheck,
      onProgress: onProgress,
    );
    return summary.createdItems;
  }

  Future<CatalogBatchSummary> processCatalogImagesBatchDetailed({
    required List<File> imageFiles,
    required OnDemandSupplierModel supplier,
    String rawCaption = '',
    bool skipDuplicateCheck = false,
    void Function(int current, int total)? onProgress,
  }) async {
    final nowStart = DateTime.now();
    final batchId = 'batch_${nowStart.millisecondsSinceEpoch}';

    if (imageFiles.isEmpty) {
      return CatalogBatchSummary(
        batchId: batchId,
        supplierId: supplier.id,
        supplierName: supplier.name,
        rawCaption: rawCaption.trim(),
        createdAt: nowStart,
        totalReceived: 0,
        createdItems: const [],
        skippedDuplicates: const [],
        aiFailedCount: 0,
      );
    }

    final config = await _coreRepo.getConfig();
    final List<OnDemandStagingItemModel> createdItems = [];
    final List<SkippedDuplicateEntry> skippedDuplicates = [];

    final pendingSnap = await _firestore
        .collection(OnDemandCollections.staging)
        .where('status', isEqualTo: StagingStatus.pending.name)
        .limit(200)
        .get();

    final List<_VisualReference> activeVisualRefs = [];
    final Set<String> activeMatchKeys = {};

    for (final doc in pendingSnap.docs) {
      final d = doc.data();
      if ((d['supplierId'] ?? '').toString().trim() != supplier.id) continue;

      final mh = (d['messageHash'] ?? '').toString().trim();
      final vh = (d['visualHash'] ?? '').toString().trim();
      final mk = (d['normalizedMatchKey'] ?? '').toString().trim();
      final name = (d['selectedName'] ?? 'عنصر معلّق').toString().trim();
      final imgUrl = (d['sourceImageUrl'] ?? '').toString().trim();

      if (mh.isNotEmpty || vh.length == 16) {
        activeVisualRefs.add(
          _VisualReference(
            name: name,
            imageUrl: imgUrl,
            byteHash: mh,
            visualHash: vh,
          ),
        );
      }
      if (mk.isNotEmpty) activeMatchKeys.add(mk);
    }

    int aiFailedCount = 0;
    int uploadFailedCount = 0;
    String? firstUploadError;

    for (int i = 0; i < imageFiles.length; i++) {
      onProgress?.call(i + 1, imageFiles.length);

      try {
        final file = imageFiles[i];
        final rawBytes = await file.readAsBytes();
        if (rawBytes.isEmpty) {
          uploadFailedCount++;
          firstUploadError ??= 'تم تخطّي ملف صورة فارغ';
          continue;
        }

        Uint8List compressedBytes;
        String visualHash = '';
        try {
          final result = await GoogleImageService.compressAndFingerprint(
            rawBytes,
            maxDimension: 1280,
            quality: 82,
            maxOutputBytes: 4 * 1024 * 1024,
          );
          compressedBytes = result.jpegBytes;
          visualHash = result.visualHash;
        } catch (_) {
          compressedBytes = rawBytes;
        }

        final fileHash = computeBytesHash(
          '${supplier.id}|${rawCaption.trim()}',
          compressedBytes,
        );

        if (!skipDuplicateCheck) {
          _VisualReference? matchedRef;
          String dupReason = '';
          int? matchedDist;

          for (final ref in activeVisualRefs) {
            if (ref.byteHash.isNotEmpty && ref.byteHash == fileHash) {
              matchedRef = ref;
              dupReason = 'تطابق تام لنفس ملف الصورة';
              matchedDist = 0;
              break;
            }
            if (visualHash.length == 16 && ref.visualHash.length == 16) {
              final dist = GoogleImageService.visualHashDistance(
                ref.visualHash,
                visualHash,
              );
              if (dist <= 4) {
                matchedRef = ref;
                dupReason = dist == 0
                    ? 'تطابق بصري تام (نفس الصورة)'
                    : 'تطابق بصري مع صورة موجودة بالفعل';
                matchedDist = dist;
                break;
              }
            }
          }

          if (matchedRef != null) {
            skippedDuplicates.add(
              SkippedDuplicateEntry(
                localFilePath: file.path,
                reason: dupReason,
                matchedItemName: matchedRef.name,
                matchedImageUrl: matchedRef.imageUrl,
                matchedLocalFilePath: matchedRef.localFilePath,
                visualDistance: matchedDist,
              ),
            );
            continue;
          }
        }

        final currentRef = _VisualReference(
          name: 'صورة رقم ${i + 1} في نفس الدفعة',
          imageUrl: '',
          localFilePath: file.path,
          byteHash: fileHash,
          visualHash: visualHash,
        );
        activeVisualRefs.add(currentRef);

        final storageRef = _storage.ref().child(
          'on_demand_staging/${supplier.id}/${batchId}_$i.jpg',
        );
        await storageRef.putData(
          compressedBytes,
          SettableMetadata(contentType: 'image/jpeg'),
        );
        final imageUrl = await storageRef.getDownloadURL();
        currentRef.imageUrl = imageUrl;

        if (createdItems.isNotEmpty) {
          await Future.delayed(const Duration(milliseconds: 280));
        }

        final base64Img = base64Encode(compressedBytes);
        OnDemandJsonMap aiData = {};
        bool aiFailed = false;
        String aiErrorMessage = '';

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
          } else {
            aiFailed = true;
            aiFailedCount++;
            aiErrorMessage = 'استجابة غير متوقعة من خادم الذكاء الاصطناعي';
          }
        } catch (e) {
          aiFailed = true;
          aiFailedCount++;
          aiErrorMessage =
              e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
        }

        final stagingItem = await _buildAndSaveStagingItem(
          batchId: batchId,
          supplier: supplier,
          config: config,
          rawCaption: rawCaption,
          fileHash: fileHash,
          visualHash: visualHash,
          sourceImageUrl: imageUrl,
          extraSourceImages: const [],
          aiData: aiData,
          aiFailed: aiFailed,
          aiErrorMessage: aiErrorMessage,
          activeMatchKeys: activeMatchKeys,
        );

        currentRef.name = stagingItem.selectedName;
        createdItems.add(stagingItem);
      } catch (e) {
        uploadFailedCount++;
        firstUploadError ??=
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      }
    }

    return CatalogBatchSummary(
      batchId: batchId,
      supplierId: supplier.id,
      supplierName: supplier.name,
      rawCaption: rawCaption.trim(),
      isMultiAngleMode: false,
      createdAt: nowStart,
      totalReceived: imageFiles.length,
      createdItems: createdItems,
      skippedDuplicates: skippedDuplicates,
      aiFailedCount: aiFailedCount,
      uploadFailedCount: uploadFailedCount,
      firstUploadError: firstUploadError,
    );
  }

  // =======================================================
  // 2B. وضع الزوايا المتعددة: رفع عدة صور لمنتج واحد وتحليلهم في طلب Gemini واحد
  // =======================================================

  Future<CatalogBatchSummary> processMultiAngleSingleProduct({
    required List<File> imageFiles,
    required OnDemandSupplierModel supplier,
    String rawCaption = '',
    void Function(int current, int total)? onProgress,
  }) async {
    final nowStart = DateTime.now();
    final batchId = 'multi_${nowStart.millisecondsSinceEpoch}';

    if (imageFiles.isEmpty) {
      return CatalogBatchSummary(
        batchId: batchId,
        supplierId: supplier.id,
        supplierName: supplier.name,
        rawCaption: rawCaption.trim(),
        isMultiAngleMode: true,
        createdAt: nowStart,
        totalReceived: 0,
        createdItems: const [],
        skippedDuplicates: const [],
        aiFailedCount: 0,
      );
    }

    if (imageFiles.length > 8) {
      throw Exception(
        'الحد الأقصى للزوايا في المنتج الواحد هو 8 صور فقط (اخترت ${imageFiles.length} صورة)',
      );
    }

    final config = await _coreRepo.getConfig();
    final List<SkippedDuplicateEntry> skippedDuplicates = [];
    final List<_VisualReference> intraBatchRefs = [];
    final List<Uint8List> uniqueCompressed = [];
    final List<String> uploadedUrls = [];
    final List<String> visualHashes = [];
    final List<String> byteHashes = [];

    int uploadFailedCount = 0;
    String? firstUploadError;

    for (int i = 0; i < imageFiles.length; i++) {
      onProgress?.call(i + 1, imageFiles.length);

      try {
        final file = imageFiles[i];
        final rawBytes = await file.readAsBytes();
        if (rawBytes.isEmpty) {
          uploadFailedCount++;
          firstUploadError ??= 'تم تخطّي ملف صورة فارغ';
          continue;
        }

        Uint8List compressedBytes;
        String visualHash = '';
        try {
          final result = await GoogleImageService.compressAndFingerprint(
            rawBytes,
            maxDimension: 1200,
            quality: 80,
            maxOutputBytes: 2 * 1024 * 1024,
          );
          compressedBytes = result.jpegBytes;
          visualHash = result.visualHash;
        } catch (_) {
          compressedBytes = rawBytes;
        }

        final fileHash = computeBytesHash(
          '${supplier.id}|multi|${rawCaption.trim()}',
          compressedBytes,
        );

        _VisualReference? intraMatch;
        int? matchedDist;
        for (final ref in intraBatchRefs) {
          if (ref.byteHash == fileHash) {
            intraMatch = ref;
            matchedDist = 0;
            break;
          }
          if (visualHash.length == 16 && ref.visualHash.length == 16) {
            final dist = GoogleImageService.visualHashDistance(
              ref.visualHash,
              visualHash,
            );
            if (dist <= 3) {
              intraMatch = ref;
              matchedDist = dist;
              break;
            }
          }
        }

        if (intraMatch != null) {
          skippedDuplicates.add(
            SkippedDuplicateEntry(
              localFilePath: file.path,
              reason: 'تم اختيار نفس الزاوية مرتين داخل نفس المنتج',
              matchedItemName: intraMatch.name,
              matchedImageUrl: intraMatch.imageUrl,
              matchedLocalFilePath: intraMatch.localFilePath,
              visualDistance: matchedDist,
            ),
          );
          continue;
        }

        final storageRef = _storage.ref().child(
          'on_demand_staging/${supplier.id}/${batchId}_angle_$i.jpg',
        );
        await storageRef.putData(
          compressedBytes,
          SettableMetadata(contentType: 'image/jpeg'),
        );
        final imageUrl = await storageRef.getDownloadURL();

        intraBatchRefs.add(
          _VisualReference(
            name: 'زاوية #${uploadedUrls.length + 1} من المنتج',
            imageUrl: imageUrl,
            localFilePath: file.path,
            byteHash: fileHash,
            visualHash: visualHash,
          ),
        );

        uniqueCompressed.add(compressedBytes);
        uploadedUrls.add(imageUrl);
        visualHashes.add(visualHash);
        byteHashes.add(fileHash);
      } catch (e) {
        uploadFailedCount++;
        firstUploadError ??=
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      }
    }

    if (uploadedUrls.isEmpty) {
      return CatalogBatchSummary(
        batchId: batchId,
        supplierId: supplier.id,
        supplierName: supplier.name,
        rawCaption: rawCaption.trim(),
        isMultiAngleMode: true,
        createdAt: nowStart,
        totalReceived: imageFiles.length,
        createdItems: const [],
        skippedDuplicates: skippedDuplicates,
        aiFailedCount: 0,
        uploadFailedCount: uploadFailedCount,
        firstUploadError: firstUploadError,
      );
    }

    OnDemandJsonMap aiData = {};
    bool aiFailed = false;
    String aiErrorMessage = '';

    try {
      final callable = _functions.httpsCallable('analyzeOnDemandCatalogImage');
      final res = await callable.call({
        'imagesBase64': uniqueCompressed.map(base64Encode).toList(),
        'rawCaption': rawCaption,
        'supplierName': supplier.name,
      });
      if (res.data is Map) {
        aiData = OnDemandJsonMap.from(res.data as Map);
      } else {
        aiFailed = true;
        aiErrorMessage = 'استجابة غير متوقعة من خادم الذكاء الاصطناعي';
      }
    } catch (e) {
      aiFailed = true;
      aiErrorMessage =
          e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
    }

    final pendingSnap = await _firestore
        .collection(OnDemandCollections.staging)
        .where('status', isEqualTo: StagingStatus.pending.name)
        .limit(200)
        .get();
    final Set<String> activeMatchKeys = {};
    for (final doc in pendingSnap.docs) {
      final d = doc.data();
      if ((d['supplierId'] ?? '').toString().trim() != supplier.id) continue;
      final mk = (d['normalizedMatchKey'] ?? '').toString().trim();
      if (mk.isNotEmpty) activeMatchKeys.add(mk);
    }

    final stagingItem = await _buildAndSaveStagingItem(
      batchId: batchId,
      supplier: supplier,
      config: config,
      rawCaption: rawCaption,
      fileHash: byteHashes.first,
      visualHash: visualHashes.first,
      sourceImageUrl: uploadedUrls.first,
      extraSourceImages:
      uploadedUrls.length > 1 ? uploadedUrls.sublist(1) : const [],
      aiData: aiData,
      aiFailed: aiFailed,
      aiErrorMessage: aiErrorMessage,
      activeMatchKeys: activeMatchKeys,
    );

    return CatalogBatchSummary(
      batchId: batchId,
      supplierId: supplier.id,
      supplierName: supplier.name,
      rawCaption: rawCaption.trim(),
      isMultiAngleMode: true,
      createdAt: nowStart,
      totalReceived: imageFiles.length,
      createdItems: [stagingItem],
      skippedDuplicates: skippedDuplicates,
      aiFailedCount: aiFailed ? 1 : 0,
      uploadFailedCount: uploadFailedCount,
      firstUploadError: firstUploadError,
    );
  }

  // =======================================================
  // 2C. التحليل المباشر من صورة داخل نافذة «منتج توريد جديد»
  // (استخراج الاسم + الماركة + الموديل + القسم + الجملة + الوصف + صور جوجل)
  // =======================================================

  Future<DirectProductPhotoExtractionResult> analyzeProductImagesForForm({
    required List<File> imageFiles,
    String supplierName = '',
    bool generateDescription = true,
    bool fetchGoogleImages = true,
  }) async {
    if (imageFiles.isEmpty) {
      throw Exception('برجاء اختيار صورة واحدة على الأقل للتحليل');
    }

    final limitedFiles = imageFiles.take(6).toList();
    final List<String> base64Images = [];
    final List<String> uploadedUrls = [];
    final int batchTs = DateTime.now().millisecondsSinceEpoch;

    for (int i = 0; i < limitedFiles.length; i++) {
      final rawBytes = await limitedFiles[i].readAsBytes();
      if (rawBytes.isEmpty) continue;

      Uint8List compressedBytes;
      try {
        compressedBytes = await GoogleImageService.compressToJpegBytes(
          rawBytes,
          maxDimension: 1200,
          quality: 80,
          maxOutputBytes: 2 * 1024 * 1024,
        );
      } catch (_) {
        compressedBytes = rawBytes;
      }

      base64Images.add(base64Encode(compressedBytes));

      try {
        final ref = _storage.ref().child(
          'on_demand_staging/direct_form/${batchTs}_$i.jpg',
        );
        await ref.putData(
          compressedBytes,
          SettableMetadata(contentType: 'image/jpeg'),
        );
        final url = await ref.getDownloadURL();
        uploadedUrls.add(url);
      } catch (_) {
        // نكمل التحليل حتى لو تعذر رفع صورة معينة
      }
    }

    if (base64Images.isEmpty) {
      throw Exception('الصورة المختارة فارغة أو غير صالحة');
    }

    final callable = _functions.httpsCallable('analyzeOnDemandCatalogImage');
    final res = await callable.call({
      if (base64Images.length > 1) 'imagesBase64': base64Images,
      if (base64Images.length == 1) 'imageBase64': base64Images.first,
      'rawCaption': '',
      'supplierName': supplierName.trim(),
    });

    if (res.data is! Map) {
      throw Exception('استجابة غير متوقعة من خادم الذكاء الاصطناعي');
    }

    final aiData = OnDemandJsonMap.from(res.data as Map);
    final suggestions = odParseStringList(aiData['nameSuggestions']);
    final String selectedName = suggestions.isNotEmpty
        ? suggestions.first
        : (aiData['nameAr'] ?? aiData['nameEn'] ?? '').toString().trim();
    final String brand = (aiData['brand'] ?? '').toString().trim();
    final String modelNumber = (aiData['modelNumber'] ?? '').toString().trim();
    final String mainCategory =
    (aiData['mainCategory'] ?? 'Uncategorized').toString().trim();
    final String subCategory =
    (aiData['subCategory'] ?? 'Uncategorized').toString().trim();
    final double extractedWholesale =
    odParseDouble(aiData['extractedWholesalePrice']);

    // تجهيز جملة بحث دقيقة لتوليد الوصف وجلب صور جوجل بالتوازي
    final queryParts = <String>[
      if (selectedName.isNotEmpty) selectedName,
      if (brand.isNotEmpty &&
          !selectedName.toLowerCase().contains(brand.toLowerCase()))
        brand,
      if (modelNumber.isNotEmpty &&
          !selectedName.toLowerCase().contains(modelNumber.toLowerCase()))
        modelNumber,
    ];
    final String searchQuery = queryParts.join(' ').trim();

    String generatedDesc = '';
    List<GoogleImageCandidate> googleImages = const [];

    if (searchQuery.isNotEmpty) {
      final futures = <Future<void>>[];

      if (generateDescription) {
        futures.add(
          generateDescriptionViaExistingFunction(searchQuery)
              .then((val) => generatedDesc = val)
              .catchError((_) => ''),
        );
      }

      if (fetchGoogleImages) {
        futures.add(
          searchGoogleImagesViaExistingFunction(searchQuery)
              .then((val) => googleImages = val)
              .catchError((_) => const <GoogleImageCandidate>[]),
        );
      }

      if (futures.isNotEmpty) {
        await Future.wait(futures);
      }
    }

    return DirectProductPhotoExtractionResult(
      selectedName: selectedName,
      nameSuggestions: suggestions.isNotEmpty
          ? suggestions
          : (selectedName.isNotEmpty ? [selectedName] : const []),
      brand: brand,
      modelNumber: modelNumber,
      mainCategory: mainCategory.isNotEmpty ? mainCategory : 'Uncategorized',
      subCategory: subCategory.isNotEmpty ? subCategory : 'Uncategorized',
      extractedWholesalePrice: extractedWholesale,
      generatedDescription: generatedDesc,
      uploadedImageUrls: uploadedUrls,
      googleImageCandidates: googleImages,
    );
  }

  /// مساعد موحّد لبناء وحفظ عنصر المسودة بدقة (نفس المورد مقابل مورد بديل مقابل مكرر بالصندوق)
  Future<OnDemandStagingItemModel> _buildAndSaveStagingItem({
    required String batchId,
    required OnDemandSupplierModel supplier,
    required OnDemandConfigModel config,
    required String rawCaption,
    required String fileHash,
    required String visualHash,
    required String sourceImageUrl,
    required List<String> extraSourceImages,
    required OnDemandJsonMap aiData,
    required bool aiFailed,
    required String aiErrorMessage,
    required Set<String> activeMatchKeys,
  }) async {
    final suggestions = odParseStringList(aiData['nameSuggestions']);
    final selectedName = aiFailed
        ? 'فشل تحليل الـ AI — اضغط إعادة المحاولة'
        : (suggestions.isNotEmpty
        ? suggestions.first
        : (aiData['nameAr'] ?? aiData['nameEn'] ?? 'منتج جديد')
        .toString()
        .trim());
    final nameAr =
    aiFailed ? '' : (aiData['nameAr'] ?? selectedName).toString().trim();
    final nameEn =
    aiFailed ? '' : (aiData['nameEn'] ?? selectedName).toString().trim();
    final brand = (aiData['brand'] ?? '').toString().trim();
    final modelNumber = (aiData['modelNumber'] ?? '').toString().trim();
    final normalizedKey =
    OnDemandProductModel.buildNormalizedKey(brand, modelNumber);
    final category =
    (aiData['mainCategory'] ?? 'Uncategorized').toString().trim();
    final subCategory =
    (aiData['subCategory'] ?? 'Uncategorized').toString().trim();
    final extractedWholesale = odParseDouble(aiData['extractedWholesalePrice']);
    final confidence = aiFailed
        ? 0.0
        : odParseDouble(aiData['confidence'], defaultValue: 0.75);

    OnDemandProductModel? duplicate;
    if (!aiFailed && normalizedKey.isNotEmpty) {
      duplicate = await _coreRepo.findDuplicateProduct(
        brand: brand,
        modelNumber: modelNumber,
      );
    }

    double previousWholesale = 0.0;
    bool isSameSupplierMatch = false;
    StagingItemType itemType = StagingItemType.newItem;
    String extraNote = '';

    if (duplicate != null) {
      final matchingOffer = duplicate.supplierOffers
          .where((o) => o.supplierId == supplier.id)
          .cast<SupplierOfferModel?>()
          .firstWhere((_) => true, orElse: () => null);

      if (matchingOffer != null) {
        isSameSupplierMatch = true;
        previousWholesale = matchingOffer.wholesalePrice;
        if (extractedWholesale > 0 &&
            config.isPriceAnomaly(previousWholesale, extractedWholesale)) {
          itemType = StagingItemType.quarantinePriceAnomaly;
        } else {
          itemType = StagingItemType.priceUpdate;
        }
      } else {
        isSameSupplierMatch = false;
        itemType = StagingItemType.duplicateCandidate;
      }
    } else if (!aiFailed &&
        normalizedKey.isNotEmpty &&
        activeMatchKeys.contains(normalizedKey)) {
      itemType = StagingItemType.duplicateCandidate;
      extraNote =
      'تنبيه: يوجد عنصر معلّق بنفس الماركة والموديل داخل صندوق الاستيراد — يمكنك دمجهما كمنتج واحد';
    }

    if (!aiFailed && normalizedKey.isNotEmpty) {
      activeMatchKeys.add(normalizedKey);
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
      messageHash: fileHash,
      visualHash: visualHash,
      sourceImageUrl: sourceImageUrl,
      extraSourceImages: extraSourceImages,
      cleanImages: const [],
      aiNameSuggestions: suggestions.isNotEmpty
          ? suggestions
          : (aiFailed ? const <String>[] : [selectedName]),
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
      isSameSupplierMatch: isSameSupplierMatch,
      notes: aiFailed ? 'فشل تحليل AI: $aiErrorMessage' : extraNote,
      createdAt: now,
      updatedAt: now,
    );

    await docRef.set(stagingItem.toJson());
    return stagingItem;
  }

  /// دمج عدة كروت معلّقة لنفس المنتج (زوايا مختلفة) داخل كارت أساسي واحد
  Future<OnDemandStagingItemModel> mergeStagingItemsIntoOne({
    required OnDemandStagingItemModel primaryItem,
    required List<OnDemandStagingItemModel> secondaryItems,
    required OnDemandConfigModel config,
    bool reanalyzeWithAi = false,
  }) async {
    final others = secondaryItems.where((i) => i.id != primaryItem.id).toList();
    if (others.isEmpty) return primaryItem;

    final List<String> allSources = [...primaryItem.allSourceImages];
    final Set<String> sourceSet = allSources.toSet();
    final List<String> allClean = [...primaryItem.cleanImages];
    final Set<String> cleanSet = allClean.toSet();
    final List<String> allSuggestions = [...primaryItem.aiNameSuggestions];
    final Set<String> sugSet = allSuggestions.map((e) => e.trim()).toSet();

    double wholesale = primaryItem.extractedWholesalePrice;
    String brand = primaryItem.brand.trim();
    String model = primaryItem.modelNumber.trim();
    String category = primaryItem.suggestedCategory;
    String subCategory = primaryItem.suggestedSubCategory;
    String description = primaryItem.aiGeneratedDescription.trim();

    for (final sec in others) {
      for (final u in sec.allSourceImages) {
        if (sourceSet.add(u)) allSources.add(u);
      }
      for (final c in sec.cleanImages) {
        final clean = c.trim();
        if (clean.isNotEmpty && cleanSet.add(clean)) allClean.add(clean);
      }
      for (final s in sec.aiNameSuggestions) {
        final clean = s.trim();
        if (clean.isNotEmpty && sugSet.add(clean) && allSuggestions.length < 5) {
          allSuggestions.add(clean);
        }
      }
      if (wholesale <= 0 && sec.extractedWholesalePrice > 0) {
        wholesale = sec.extractedWholesalePrice;
      }
      if (brand.isEmpty && sec.brand.trim().isNotEmpty) {
        brand = sec.brand.trim();
      }
      if (model.isEmpty && sec.modelNumber.trim().isNotEmpty) {
        model = sec.modelNumber.trim();
      }
      if (category == 'Uncategorized' &&
          sec.suggestedCategory != 'Uncategorized') {
        category = sec.suggestedCategory;
        subCategory = sec.suggestedSubCategory;
      }
      if (description.isEmpty && sec.aiGeneratedDescription.trim().isNotEmpty) {
        description = sec.aiGeneratedDescription.trim();
      }
    }

    final supplier = await _coreRepo.getSupplierById(primaryItem.supplierId);
    double selling = primaryItem.calculatedSellingPrice;
    if (wholesale > 0 && selling <= 0) {
      selling = config.calculateSellingPrice(
        wholesale,
        supplierCustomPercent: supplier?.customProfitPercent,
        supplierCustomFloorEgp: supplier?.customMinProfitFloorEgp,
      );
    }

    final String mainSource = allSources.isNotEmpty ? allSources.first : '';
    final List<String> extraSources =
    allSources.length > 1 ? allSources.sublist(1) : const [];

    final mergedPrimary = primaryItem.copyWith(
      sourceImageUrl: mainSource,
      extraSourceImages: extraSources,
      cleanImages: allClean,
      aiNameSuggestions: allSuggestions,
      brand: brand,
      modelNumber: model,
      normalizedMatchKey: OnDemandProductModel.buildNormalizedKey(brand, model),
      suggestedCategory: category,
      suggestedSubCategory: subCategory,
      aiGeneratedDescription: description,
      extractedWholesalePrice: wholesale,
      calculatedSellingPrice: selling,
      type: primaryItem.isInboxDuplicate
          ? StagingItemType.newItem
          : primaryItem.type,
      notes: primaryItem.isInboxDuplicate ? '' : primaryItem.notes,
      updatedAt: DateTime.now(),
    );

    final batch = _firestore.batch();
    batch.set(
      _firestore.collection(OnDemandCollections.staging).doc(mergedPrimary.id),
      mergedPrimary.toJson(),
      SetOptions(merge: true),
    );

    final nowTs = Timestamp.fromDate(DateTime.now());
    for (final sec in others) {
      batch.update(
        _firestore.collection(OnDemandCollections.staging).doc(sec.id),
        {
          'status': StagingStatus.rejected.name,
          'notes': 'تم دمجه كزاوية إضافية داخل: ${mergedPrimary.selectedName}',
          'updatedAt': nowTs,
        },
      );
    }
    await batch.commit();

    if (reanalyzeWithAi) {
      await retryStagingAiAnalysis(item: mergedPrimary, config: config);
    }

    return mergedPrimary;
  }

  /// إعادة محاولة تحليل الـ AI لصورة أو لجميع زوايا الكارت دون إعادة رفعها
  Future<void> retryStagingAiAnalysis({
    required OnDemandStagingItemModel item,
    required OnDemandConfigModel config,
  }) async {
    final sourceUrls = item.allSourceImages.take(8).toList();
    if (sourceUrls.isEmpty) {
      throw Exception('لا توجد صورة مصدر لإعادة التحليل');
    }

    final List<String> base64List = [];
    for (final rawUrl in sourceUrls) {
      final uri = Uri.tryParse(rawUrl);
      if (uri == null) continue;

      final resp = await http
          .get(uri, headers: GoogleImageService.browserHeaders)
          .timeout(const Duration(seconds: 25));
      if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) continue;

      Uint8List imgBytes;
      try {
        imgBytes = await GoogleImageService.compressToJpegBytes(
          resp.bodyBytes,
          maxDimension: 1200,
          quality: 80,
          maxOutputBytes: 2 * 1024 * 1024,
        );
      } catch (_) {
        imgBytes = resp.bodyBytes;
      }
      base64List.add(base64Encode(imgBytes));
    }

    if (base64List.isEmpty) {
      throw Exception('تعذر تحميل صور المصدر من التخزين');
    }

    final callable = _functions.httpsCallable('analyzeOnDemandCatalogImage');
    final res = await callable.call({
      if (base64List.length > 1) 'imagesBase64': base64List,
      if (base64List.length == 1) 'imageBase64': base64List.first,
      'rawCaption': item.rawCaption,
      'supplierName': item.supplierName,
    });

    if (res.data is! Map) {
      throw Exception('استجابة غير صالحة من خادم الذكاء الاصطناعي');
    }

    final aiData = OnDemandJsonMap.from(res.data as Map);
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
    final extractedWholesale = odParseDouble(aiData['extractedWholesalePrice']);
    final confidence = odParseDouble(aiData['confidence'], defaultValue: 0.75);

    final supplier = await _coreRepo.getSupplierById(item.supplierId);

    OnDemandProductModel? duplicate;
    if (normalizedKey.isNotEmpty) {
      duplicate = await _coreRepo.findDuplicateProduct(
        brand: brand,
        modelNumber: modelNumber,
      );
    }

    double previousWholesale = 0.0;
    bool isSameSupplierMatch = false;
    StagingItemType itemType = StagingItemType.newItem;

    if (duplicate != null) {
      final matchingOffer = duplicate.supplierOffers
          .where((o) => o.supplierId == item.supplierId)
          .cast<SupplierOfferModel?>()
          .firstWhere((_) => true, orElse: () => null);

      if (matchingOffer != null) {
        isSameSupplierMatch = true;
        previousWholesale = matchingOffer.wholesalePrice;
        if (extractedWholesale > 0 &&
            config.isPriceAnomaly(previousWholesale, extractedWholesale)) {
          itemType = StagingItemType.quarantinePriceAnomaly;
        } else {
          itemType = StagingItemType.priceUpdate;
        }
      } else {
        isSameSupplierMatch = false;
        itemType = StagingItemType.duplicateCandidate;
      }
    }

    final calculatedSelling = extractedWholesale > 0
        ? config.calculateSellingPrice(
      extractedWholesale,
      supplierCustomPercent: supplier?.customProfitPercent,
      supplierCustomFloorEgp: supplier?.customMinProfitFloorEgp,
    )
        : 0.0;

    await _firestore
        .collection(OnDemandCollections.staging)
        .doc(item.id)
        .update({
      'type': itemType.name,
      'aiNameSuggestions':
      suggestions.isNotEmpty ? suggestions : [selectedName],
      'selectedName': selectedName,
      'selectedNameAr': nameAr,
      'selectedNameEn': nameEn,
      'brand': brand,
      'modelNumber': modelNumber,
      'normalizedMatchKey': normalizedKey,
      'suggestedCategory': category,
      'suggestedSubCategory': subCategory,
      'extractedWholesalePrice': extractedWholesale,
      'previousWholesalePrice': previousWholesale,
      'calculatedSellingPrice': calculatedSelling,
      'aiConfidenceScore': confidence,
      'matchedExistingProductId': duplicate?.id ?? '',
      'matchedExistingProductName': duplicate?.name ?? '',
      'matchedExistingBestWholesale': duplicate?.cachedBestWholesalePrice ?? 0.0,
      'isSameSupplierMatch': isSameSupplierMatch,
      'notes': '',
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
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
        .map(
          (m) => GoogleImageCandidate(
        link: (m['link'] ?? '').toString().trim(),
        title: (m['title'] ?? '').toString().trim(),
      ),
    )
        .where((c) => c.link.isNotEmpty)
        .toList();
  }

  // =======================================================
  // 4. اعتماد النشر / الدمج كمورد بديل / تحديث نفس المورد / الرفض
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

  Future<String> approveStagingItemAsNewProduct({
    required OnDemandStagingItemModel item,
    required OnDemandConfigModel config,
    bool autoGenerateDescriptionIfEmpty = true,
    bool lockManualPrice = false,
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
        : item.allSourceImages;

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
      manualPriceOverride: (lockManualPrice && item.calculatedSellingPrice > 0)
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

  Future<void> mergeStagingItemIntoExistingProduct({
    required OnDemandStagingItemModel item,
    required String targetProductId,
    required OnDemandConfigModel config,
  }) async {
    if (item.extractedWholesalePrice <= 0) {
      throw Exception('سعر الجملة غير صالح للدمج أو التحديث');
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

  Future<void> rejectStagingItem(
      String stagingId, {
        String? notes,
        bool deleteStagingImage = true,
      }) async {
    final docRef =
    _firestore.collection(OnDemandCollections.staging).doc(stagingId);

    if (deleteStagingImage) {
      final snap = await docRef.get();
      if (snap.exists) {
        final data = snap.data() ?? const {};
        final sourceUrl = (data['sourceImageUrl'] ?? '').toString().trim();
        await _deleteStagingStorageImageSafely(sourceUrl);
        for (final extra in odParseStringList(data['extraSourceImages'])) {
          await _deleteStagingStorageImageSafely(extra);
        }
      }
    }

    await docRef.update({
      'status': StagingStatus.rejected.name,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  Future<StagingBatchActionResult> batchApproveStagingItems({
    required List<OnDemandStagingItemModel> items,
    required OnDemandConfigModel config,
    bool autoGenerateDescriptionIfEmpty = true,
  }) async {
    int succeeded = 0;
    int skipped = 0;
    String? firstError;

    for (final item in items) {
      try {
        if (item.extractedWholesalePrice <= 0 ||
            item.selectedName.trim().isEmpty ||
            item.aiConfidenceScore <= 0.0) {
          skipped++;
          continue;
        }
        if (item.hasDuplicateMatch) {
          await mergeStagingItemIntoExistingProduct(
            item: item,
            targetProductId: item.matchedExistingProductId,
            config: config,
          );
        } else {
          await approveStagingItemAsNewProduct(
            item: item,
            config: config,
            autoGenerateDescriptionIfEmpty: autoGenerateDescriptionIfEmpty,
            lockManualPrice: false,
          );
        }
        succeeded++;
      } catch (e) {
        skipped++;
        firstError ??=
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      }
    }

    return StagingBatchActionResult(
      succeededCount: succeeded,
      skippedCount: skipped,
      firstError: firstError,
    );
  }

  Future<int> batchRejectStagingItems(
      List<String> stagingIds, {
        String? notes,
      }) async {
    int count = 0;
    for (final id in stagingIds) {
      try {
        await rejectStagingItem(id, notes: notes, deleteStagingImage: true);
        count++;
      } catch (_) {}
    }
    return count;
  }

  // =======================================================
  // 5. الربط المباشر بالبوتات (تيليجرام + الرابط السحري + واتساب) + رفع QC مضغوط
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

  Future<String> uploadQcPhotoFile({
    required String orderId,
    required File photoFile,
  }) async {
    final rawBytes = await photoFile.readAsBytes();
    Uint8List uploadBytes;
    try {
      uploadBytes = await GoogleImageService.compressToJpegBytes(
        rawBytes,
        maxDimension: 1280,
        quality: 80,
        maxOutputBytes: 4 * 1024 * 1024,
      );
    } catch (_) {
      uploadBytes = rawBytes;
    }

    final ref = _storage.ref().child(
      'on_demand_qc/$orderId/qc_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
    await ref.putData(
      uploadBytes,
      SettableMetadata(contentType: 'image/jpeg'),
    );
    return ref.getDownloadURL();
  }
}