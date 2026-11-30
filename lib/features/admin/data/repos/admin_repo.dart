import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:path/path.dart';

class AdminRepo {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;

  double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0.0;
  }

  int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString()) ?? 0;
  }

  // دالة لرفع الصورة لفايربيز وجلب الرابط السحابي الخاص بها
  Future<String> uploadProductImage(File imageFile) async {
    try {
      String fileName =
          '${DateTime.now().millisecondsSinceEpoch}_${basename(imageFile.path)}';
      Reference ref = _storage.ref().child('products_images/$fileName');
      UploadTask uploadTask = ref.putFile(imageFile);
      TaskSnapshot snapshot = await uploadTask;
      String downloadUrl = await snapshot.ref.getDownloadURL();
      return downloadUrl;
    } catch (e) {
      throw Exception('فشل رفع الصورة: $e');
    }
  }

  // 🌟 دالة إضافة المنتج ودعم نظام الدفعات (FIFO Batches)
  Future<void> addProduct({
    required String name,
    required double price,
    required String barcode,
    required double costPrice,
    required String category,
    required String subCategory,
    required String description,
    required String imageUrl,
    required List<String> images,
    required List<String> variations,
    required bool inStock,
    required int stockQuantity,
    String warranty = '',
  }) async {
    final initialBatch = {
      'batchId': 'batch_${DateTime.now().millisecondsSinceEpoch}',
      'quantity': stockQuantity,
      'costPrice': costPrice,
      'dateAdded': Timestamp.now(),
    };

    await _firestore.collection('products').add({
      'name': name,
      'price': price,
      'barcode': barcode,
      'category': category,
      'subCategory': subCategory,
      'description': description,
      'warranty': warranty,
      'imageUrl': imageUrl,
      'images': images,
      'variations': variations,
      'inStock': stockQuantity > 0,
      'isActive': true,
      'stockQuantity': stockQuantity,
      'batches': [initialBatch],
      'createdAt': Timestamp.now(),
    });
  }

  // 1. إخفاء منتج (Soft Delete)
  Future<void> deleteProduct(String productId) async {
    await _firestore.collection('products').doc(productId).update({
      'isActive': false,
    });
  }

  // 🌟 تحديث سعر البيع الموحد للمنتج (في المستند الرئيسي فقط)
  Future<void> updateProductPrice(String productId, double newPrice) async {
    await _firestore.collection('products').doc(productId).update({
      'price': newPrice,
    });
  }

  // 🌟 دالة تحديث حالة الطلب وإرجاع المخزون (في حال الإلغاء) بنظام الدفعات الأصلي (FIFO Reversal)
  Future<void> updateOrderStatusAndRestoreStock({
    required String orderId,
    required String newStatus,
  }) async {
    final orderRef = _firestore.collection('orders').doc(orderId);

    await _firestore.runTransaction((transaction) async {
      // 1. قراءة بيانات الطلب
      final orderSnap = await transaction.get(orderRef);
      if (!orderSnap.exists) throw Exception('الطلب غير موجود');

      final orderData = Map<String, dynamic>.from(
        (orderSnap.data() as Map?) ?? const {},
      );
      final String oldStatus = (orderData['status'] ?? '').toString();
      final List<dynamic> items =
      (orderData['items'] ?? orderData['cartItems'] ?? const []) as List;

      final String normalizedNew = newStatus.trim().toLowerCase();
      final String normalizedOld = oldStatus.trim().toLowerCase();

      final bool isCancelling =
          normalizedNew == 'cancelled' || normalizedNew == 'ملغي';
      final bool alreadyCancelledOrReturned =
          normalizedOld == 'cancelled' ||
              normalizedOld == 'ملغي' ||
              normalizedOld == 'returned';

      // 2. إرجاع المخزون ودفعات FIFO الأصلية عند الإلغاء لأول مرة
      if (isCancelling && !alreadyCancelledOrReturned) {
        // أ) تنفيذ جميع عمليات القراءة أولاً قبل أي كتابة
        final Map<String, DocumentSnapshot> productSnaps = {};
        for (final rawItem in items) {
          if (rawItem is! Map) continue;
          final String productId =
              rawItem['productId']?.toString() ?? rawItem['id']?.toString() ?? '';
          if (productId.isEmpty || productSnaps.containsKey(productId)) continue;
          productSnaps[productId] = await transaction.get(
            _firestore.collection('products').doc(productId),
          );
        }

        // ب) تجميع حالة الدفعات والمخزون لكل منتج في الذاكرة
        final Map<String, List> productBatchesState = {};
        final Map<String, int> productStockState = {};
        for (final entry in productSnaps.entries) {
          if (entry.value.exists) {
            final productData = Map<String, dynamic>.from(
              (entry.value.data() as Map?) ?? const {},
            );
            productBatchesState[entry.key] = List<dynamic>.from(
              (productData['batches'] as List?) ?? const [],
            );
            productStockState[entry.key] = _toInt(productData['stockQuantity']);
          }
        }

        // ج) استعادة الدفعات المستهلكة فردياً بتكلفتها الأصلية وموردها
        for (final rawItem in items) {
          if (rawItem is! Map) continue;
          final item = Map<String, dynamic>.from(rawItem);
          final String productId =
              item['productId']?.toString() ?? item['id']?.toString() ?? '';
          final int orderedQty = _toInt(item['quantity']);
          final int alreadyReturned = _toInt(item['returnedQuantity']);
          final int quantityToRestore = orderedQty - alreadyReturned;

          if (productId.isEmpty || quantityToRestore <= 0) continue;
          if (!productStockState.containsKey(productId)) continue;

          final List batches = productBatchesState[productId]!;
          final List<dynamic> consumedBatches =
              (item['consumedBatches'] as List?) ?? const [];

          int restoredQtyFromBatches = 0;

          if (consumedBatches.isNotEmpty) {
            for (final cb in consumedBatches) {
              if (cb is! Map) continue;
              final cbMap = Map<String, dynamic>.from(cb);
              final int cbQty = _toInt(cbMap['quantity']);
              if (cbQty <= 0) continue;

              batches.add({
                'batchId': cbMap['batchId'] ??
                    'return_batch_${DateTime.now().millisecondsSinceEpoch}',
                'quantity': cbQty,
                'costPrice': _toDouble(cbMap['costPrice']),
                'supplierName':
                cbMap['supplierName'] ?? cbMap['supplier'] ?? 'غير معروف',
                'supplier':
                cbMap['supplier'] ?? cbMap['supplierName'] ?? 'غير معروف',
                'supplierId': cbMap['supplierId'] ?? '',
                'dateAdded': Timestamp.now(),
              });

              restoredQtyFromBatches += cbQty;
            }
          }

          if (restoredQtyFromBatches > 0) {
            productStockState[productId] =
                productStockState[productId]! + restoredQtyFromBatches;
          } else {
            // مسار احتياطي للطلبات القديمة التي لا تحتوي على consumedBatches
            final double totalCost = _toDouble(item['totalCost']);
            final double unitCostPrice =
            orderedQty > 0 ? (totalCost / orderedQty) : 0.0;

            batches.add({
              'batchId':
              'return_fallback_${DateTime.now().millisecondsSinceEpoch}',
              'quantity': quantityToRestore,
              'costPrice': unitCostPrice,
              'supplierName': 'غير معروف',
              'supplier': 'غير معروف',
              'supplierId': '',
              'dateAdded': Timestamp.now(),
            });

            productStockState[productId] =
                productStockState[productId]! + quantityToRestore;
          }
        }

        // د) تنفيذ عمليات الكتابة للمنتجات بعد الانتهاء من كل القراءات
        for (final productId in productStockState.keys) {
          final int newStockQty = productStockState[productId]!;
          transaction.update(_firestore.collection('products').doc(productId), {
            'batches': productBatchesState[productId] ?? const [],
            'stockQuantity': newStockQty,
            'inStock': newStockQty > 0,
          });
        }
      }

      // 3. تحديث حالة الطلب في النهاية
      transaction.update(orderRef, {
        'status': newStatus,
      });
    });
  }
}