import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class AdminReturnsRepo {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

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

  Future<dynamic> getPendingReturns() async {
    try {
      final snap = await _firestore
          .collection('return_requests')
          .where('status', isEqualTo: 'Pending Approval')
          .orderBy('requestDate', descending: true)
          .get();

      return snap.docs.map((doc) {
        final Map<String, dynamic> data = Map<String, dynamic>.from(doc.data());
        data['id'] = doc.id;
        return data;
      }).toList();
    } catch (e) {
      throw Exception('فشل جلب المرتجعات: $e');
    }
  }

  Future<dynamic> getCompletedReturnsLog() async {
    try {
      final snap = await _firestore
          .collection('return_requests')
          .where('status', whereIn: ['Approved', 'Rejected'])
          .orderBy('requestDate', descending: true)
          .get();

      return snap.docs.map((doc) {
        final Map<String, dynamic> data = Map<String, dynamic>.from(doc.data());
        data['id'] = doc.id;
        return data;
      }).toList();
    } catch (e) {
      throw Exception('فشل جلب سجل المرتجعات: $e');
    }
  }

  // 🚀 اعتماد المرتجع (الكلي أو الجزئي) بشكل ذري وآمن للمخزون والـ FIFO والقيد المحاسبي
  Future<void> approveReturn(String returnId, Map returnData) async {
    final returnRef = _firestore.collection('return_requests').doc(returnId);

    await _firestore.runTransaction((transaction) async {
      // 1. قراءة طلب الإرجاع الفعلي من السيرفر لمنع الاعتماد المكرر
      final returnSnap = await transaction.get(returnRef);
      if (!returnSnap.exists) {
        throw Exception('طلب الإرجاع غير موجود');
      }

      final Map<String, dynamic> dbReturnData =
      Map<String, dynamic>.from((returnSnap.data() as Map?) ?? const {});
      final Map<String, dynamic> effectiveReturnData = {
        ...Map<String, dynamic>.from(returnData),
        ...dbReturnData,
      };

      if (effectiveReturnData['status'] != 'Pending Approval') {
        throw Exception('تمت معالجة طلب الإرجاع هذا مسبقاً');
      }

      final String orderId = effectiveReturnData['orderId']?.toString() ?? '';
      if (orderId.isEmpty) {
        throw Exception('بيانات الطلب المرتبط بالمرتجع غير مكتملة');
      }

      final orderRef = _firestore.collection('orders').doc(orderId);
      final orderSnap = await transaction.get(orderRef);
      if (!orderSnap.exists) {
        throw Exception('الطلب الأصلي غير موجود');
      }

      final Map<String, dynamic> orderData =
      Map<String, dynamic>.from((orderSnap.data() as Map?) ?? const {});
      final String itemsFieldKey =
      orderData.containsKey('items') ? 'items' : 'cartItems';
      final List<dynamic> rawOrderItems =
          (orderData[itemsFieldKey] as List?) ?? const [];

      final List<dynamic> updatedOrderItems = rawOrderItems
          .whereType()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final bool isPartial = effectiveReturnData['isPartial'] == true;
      final List<dynamic> rawReturnedItems = isPartial
          ? ((effectiveReturnData['returnedItems'] as List?) ?? const [])
          : const [];

      // خريطة الكميات المطلوب إرجاعها لكل منتج (productId -> quantityToRestore)
      final Map<String, int> requestedQtyByProduct = {};

      if (isPartial) {
        if (rawReturnedItems.isEmpty) {
          throw Exception('لا توجد منتجات محددة في طلب الإرجاع الجزئي');
        }
        for (final rawItem in rawReturnedItems) {
          if (rawItem is! Map) continue;
          final itemMap = Map<String, dynamic>.from(rawItem);
          final String productId = itemMap['productId']?.toString() ??
              itemMap['id']?.toString() ??
              '';
          final int qty = _toInt(
            itemMap['returnQuantity'] ?? itemMap['quantity'],
          );
          if (productId.isNotEmpty && qty > 0) {
            requestedQtyByProduct[productId] =
                (requestedQtyByProduct[productId] ?? 0) + qty;
          }
        }
      } else {
        for (final rawItem in updatedOrderItems) {
          final itemMap = rawItem as Map;
          final String productId = itemMap['productId']?.toString() ??
              itemMap['id']?.toString() ??
              '';
          final int orderedQty = _toInt(itemMap['quantity']);
          final int alreadyReturned = _toInt(itemMap['returnedQuantity']);
          final int remainingQty = orderedQty - alreadyReturned;
          if (productId.isNotEmpty && remainingQty > 0) {
            requestedQtyByProduct[productId] =
                (requestedQtyByProduct[productId] ?? 0) + remainingQty;
          }
        }
      }

      if (requestedQtyByProduct.isEmpty) {
        throw Exception('لا توجد كميات متبقية قابلة للإرجاع في هذا الطلب');
      }

      // 2. قراءة مستندات المنتجات المتأثرة فقط قبل أي عملية كتابة
      final Map<String, DocumentSnapshot> productSnaps = {};
      for (final productId in requestedQtyByProduct.keys) {
        productSnaps[productId] = await transaction.get(
          _firestore.collection('products').doc(productId),
        );
      }

      // حالة عمل مؤقتة لكل منتج لتفادي الكتابة المتكررة على نفس المستند
      final Map<String, List> productBatchesState = {};
      final Map<String, int> productStockState = {};
      for (final entry in productSnaps.entries) {
        if (entry.value.exists) {
          final pData = Map<String, dynamic>.from(
            (entry.value.data() as Map?) ?? const {},
          );
          productBatchesState[entry.key] =
          List<dynamic>.from((pData['batches'] as List?) ?? const []);
          productStockState[entry.key] = _toInt(pData['stockQuantity']);
        }
      }

      // 3. معالجة استرجاع الكميات وتكلفة الـ FIFO بدقة لكل صنف
      double totalCostPriceForRefund = 0.0;
      double returnedItemsGrossSubtotal = 0.0;
      final Map<String, int> remainingRequestByProduct =
      Map<String, int>.from(requestedQtyByProduct);

      for (int i = 0; i < updatedOrderItems.length; i++) {
        final itemMap =
        Map<String, dynamic>.from(updatedOrderItems[i] as Map);
        final String productId = itemMap['productId']?.toString() ??
            itemMap['id']?.toString() ??
            '';
        if (productId.isEmpty) continue;

        final int wantedForProduct = remainingRequestByProduct[productId] ?? 0;
        if (wantedForProduct <= 0) continue;

        final int orderedQty = _toInt(itemMap['quantity']);
        final int alreadyReturned = _toInt(itemMap['returnedQuantity']);
        final int remainingOrderItemQty = orderedQty - alreadyReturned;

        if (remainingOrderItemQty <= 0) continue;

        final int quantityToRestore = wantedForProduct <= remainingOrderItemQty
            ? wantedForProduct
            : remainingOrderItemQty;

        remainingRequestByProduct[productId] =
            wantedForProduct - quantityToRestore;

        final double unitPrice = _toDouble(
          itemMap['unitPrice'] ?? itemMap['price'],
        );
        returnedItemsGrossSubtotal += (unitPrice * quantityToRestore);

        // استرجاع دفعات الـ FIFO للكمية المرتجعة فقط وتحديث المتبقي منها في الطلب
        final List<dynamic> rawConsumedBatches =
            (itemMap['consumedBatches'] as List?) ?? const [];
        final List<dynamic> remainingConsumedBatches = [];
        int remainingUnitsToCost = quantityToRestore;
        double itemRestoredCost = 0.0;

        final List? productBatches = productBatchesState[productId];

        for (final cb in rawConsumedBatches) {
          if (cb is! Map) continue;
          final Map<String, dynamic> cbMap = Map<String, dynamic>.from(cb);
          final int cbQty = _toInt(cbMap['quantity']);
          final double cbCost = _toDouble(cbMap['costPrice']);

          if (cbQty <= 0) continue;

          if (remainingUnitsToCost > 0) {
            final int restoreFromBatch =
            cbQty <= remainingUnitsToCost ? cbQty : remainingUnitsToCost;
            itemRestoredCost += (cbCost * restoreFromBatch);

            productBatches?.add({
              'batchId': cbMap['batchId'] ??
                  'return_${DateTime.now().millisecondsSinceEpoch}',
              'quantity': restoreFromBatch,
              'costPrice': cbCost,
              'supplierName':
              cbMap['supplierName'] ?? cbMap['supplier'] ?? 'Unknown',
              'supplier':
              cbMap['supplier'] ?? cbMap['supplierName'] ?? 'Unknown',
              'supplierId': cbMap['supplierId'] ?? '',
              'dateAdded': Timestamp.now(),
            });

            remainingUnitsToCost -= restoreFromBatch;

            final int leftoverInBatch = cbQty - restoreFromBatch;
            if (leftoverInBatch > 0) {
              cbMap['quantity'] = leftoverInBatch;
              remainingConsumedBatches.add(cbMap);
            }
          } else {
            remainingConsumedBatches.add(cbMap);
          }
        }

        // احتياطي في حال عدم وجود consumedBatches كافية في بيانات الطلب القديمة
        if (remainingUnitsToCost > 0) {
          final double totalItemCost = _toDouble(itemMap['totalCost']);
          final double fallbackUnitCost =
          orderedQty > 0 ? (totalItemCost / orderedQty) : 0.0;
          itemRestoredCost += (fallbackUnitCost * remainingUnitsToCost);

          productBatches?.add({
            'batchId':
            'return_fallback_${DateTime.now().millisecondsSinceEpoch}',
            'quantity': remainingUnitsToCost,
            'costPrice': fallbackUnitCost,
            'supplierName': 'Unknown',
            'supplier': 'Unknown',
            'supplierId': '',
            'dateAdded': Timestamp.now(),
          });
        }

        totalCostPriceForRefund += itemRestoredCost;

        if (productStockState.containsKey(productId)) {
          productStockState[productId] =
              productStockState[productId]! + quantityToRestore;
        }

        // تحديث بيانات الصنف داخل الطلب الأصلي
        itemMap['returnedQuantity'] = alreadyReturned + quantityToRestore;
        itemMap['consumedBatches'] = remainingConsumedBatches;
        updatedOrderItems[i] = itemMap;
      }

      // التحقق ألا يكون طلب الإرجاع الجزئي قد طلب كمية أكبر من المتبقي فعلياً
      for (final entry in remainingRequestByProduct.entries) {
        if (entry.value > 0) {
          throw Exception(
            'الكمية المطلوبة للإرجاع تتجاوز الكمية المتبقية في الطلب',
          );
        }
      }

      final bool isFullyReturned = updatedOrderItems.every((rawItem) {
        final item = rawItem as Map;
        final int orderedQty = _toInt(item['quantity']);
        final int returnedQty = _toInt(item['returnedQuantity']);
        return returnedQty >= orderedQty;
      });

      // 4. حساب القيد المحاسبي بدقة (نسبي للجزئي وكامل للكلي مع توازن المدين والدائن)
      final double orderSubtotal = _toDouble(orderData['subtotal']);
      final double orderDiscount = _toDouble(orderData['discountAmount']);
      final double orderTotalSelling = _toDouble(
        orderData['totalAmount'] ?? orderData['totalPrice'],
      );
      double totalRefund = _toDouble(effectiveReturnData['totalRefund']);

      double subtotalForRefund;
      double discountForRefund;

      if (!isPartial &&
          isFullyReturned &&
          totalRefund == orderTotalSelling &&
          orderSubtotal > 0) {
        subtotalForRefund = orderSubtotal;
        discountForRefund = orderDiscount;
      } else {
        if (totalRefund <= 0) {
          final double ratio = orderSubtotal > 0
              ? (returnedItemsGrossSubtotal / orderSubtotal).clamp(0.0, 1.0)
              : 0.0;
          discountForRefund = orderDiscount * ratio;
          totalRefund = (returnedItemsGrossSubtotal - discountForRefund)
              .clamp(0.0, double.infinity);
          subtotalForRefund = totalRefund + discountForRefund;
        } else if (returnedItemsGrossSubtotal >= totalRefund) {
          subtotalForRefund = returnedItemsGrossSubtotal;
          discountForRefund = returnedItemsGrossSubtotal - totalRefund;
        } else {
          subtotalForRefund = totalRefund;
          discountForRefund = 0.0;
        }
      }

      // 5. تنفيذ جميع عمليات الكتابة داخل نفس المعاملة الذرية
      for (final productId in productStockState.keys) {
        final int newStock = productStockState[productId]!;
        transaction.update(_firestore.collection('products').doc(productId), {
          'batches': productBatchesState[productId] ?? const [],
          'stockQuantity': newStock,
          'inStock': newStock > 0,
        });
      }

      final String paymentMethod = (orderData['paymentMethod'] ?? '').toString();
      final String paymentAccount =
      paymentMethod.contains('Card') || paymentMethod.contains('فيزا')
          ? 'بوابة الدفع (Paymob)'
          : 'الخزينة (كاش)';

      final ledgerRef = _firestore.collection('ledger_entries').doc();
      transaction.set(ledgerRef, {
        'id': ledgerRef.id,
        'orderId': orderId,
        'orderNumber': orderData['orderNumber'] ?? '',
        'userId': orderData['userId'] ?? '',
        'date': Timestamp.now(),
        'type': isPartial ? 'Partial Refund' : 'Refund',
        'isPartial': isPartial,
        'entries': [
          {
            'account': paymentAccount,
            'debit': 0.0,
            'credit': totalRefund,
          },
          if (discountForRefund > 0)
            {
              'account': 'الخصم المسموح به (كوبونات)',
              'debit': 0.0,
              'credit': discountForRefund,
            },
          {
            'account': 'مردودات المبيعات',
            'debit': subtotalForRefund,
            'credit': 0.0,
          },
          {
            'account': 'تكلفة البضاعة المباعة',
            'debit': 0.0,
            'credit': totalCostPriceForRefund,
          },
          {
            'account': 'المخزون',
            'debit': totalCostPriceForRefund,
            'credit': 0.0,
          },
        ],
        'totalDebit': subtotalForRefund + totalCostPriceForRefund,
        'totalCredit': totalRefund + discountForRefund + totalCostPriceForRefund,
      });

      transaction.update(orderRef, {
        itemsFieldKey: updatedOrderItems,
        'status': isFullyReturned ? 'Returned' : 'Partially Returned',
      });

      transaction.update(returnRef, {
        'status': 'Approved',
        'approvedAt': Timestamp.now(),
        'approvedBy': _auth.currentUser?.email,
      });
    });
  }

  Future<void> rejectReturn(String returnId, String orderId) async {
    await _firestore.runTransaction((transaction) async {
      final returnRef = _firestore.collection('return_requests').doc(returnId);
      final orderRef = _firestore.collection('orders').doc(orderId);

      final returnSnap = await transaction.get(returnRef);
      if (!returnSnap.exists) {
        throw Exception('طلب الإرجاع غير موجود');
      }
      final returnData =
      Map<String, dynamic>.from((returnSnap.data() as Map?) ?? const {});
      if ((returnData['status'] ?? '') != 'Pending Approval') {
        throw Exception('تمت معالجة طلب الإرجاع هذا مسبقاً');
      }

      final orderSnap = await transaction.get(orderRef);
      String restoredStatus = 'Delivered';
      if (orderSnap.exists) {
        final orderData =
        Map<String, dynamic>.from((orderSnap.data() as Map?) ?? const {});
        final List<dynamic> items =
        (orderData['items'] ?? orderData['cartItems'] ?? const []) as List;
        final bool hasPreviousReturns = items.any((item) {
          if (item is! Map) return false;
          return _toInt(item['returnedQuantity']) > 0;
        });
        if (hasPreviousReturns) {
          restoredStatus = 'Partially Returned';
        }
      }

      transaction.update(returnRef, {
        'status': 'Rejected',
        'rejectedAt': Timestamp.now(),
        'rejectedBy': _auth.currentUser?.email,
      });

      if (orderSnap.exists) {
        transaction.update(orderRef, {'status': restoredStatus});
      }
    });
  }
}