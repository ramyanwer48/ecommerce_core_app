import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../profile/data/models/order_model.dart';

class AdminOrdersRepo {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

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

  int _compareOrdersNewestFirst(OrderModel a, OrderModel b) {
    final int dateComparison = b.orderDate.compareTo(a.orderDate);
    if (dateComparison != 0) return dateComparison;
    return b.id.compareTo(a.id);
  }

  // 1. جلب كل الطلبات في المتجر (بدون orderBy مسبق لمنع مشاكل الـ Indexes)
  Future<List<OrderModel>> getAllOrders() async {
    try {
      final snapshot = await _firestore.collection('orders').get();

      final List<OrderModel> orders = [];
      for (final doc in snapshot.docs) {
        final data = doc.data();

        // استبعاد طلبات الكاشير (POS) لعرض الأونلاين والطلبات القديمة فقط
        if (data['orderType'] == 'pos') continue;

        orders.add(OrderModel.fromJson(data, doc.id));
      }

      // ترتيب الطلبات زمنياً من الأحدث للأقدم
      orders.sort(_compareOrdersNewestFirst);

      return orders;
    } catch (e) {
      throw Exception('فشل جلب الطلبات: $e');
    }
  }

  // 2. تحديث حالة الطلب وإرجاع المخزون في حالة الإلغاء بدقة محاسبية وتسجيل الخزنة عند التسليم
  Future<void> updateOrderStatus(String orderId, String newStatus) async {
    final orderRef = _firestore.collection('orders').doc(orderId);

    await _firestore.runTransaction((transaction) async {
      // ==========================================
      // 1. مرحلة القراءات أولاً (Reads First)
      // ==========================================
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

      final Map<String, DocumentSnapshot> productSnaps = {};

      if (isCancelling && !alreadyCancelledOrReturned) {
        for (final rawItem in items) {
          if (rawItem is! Map) continue;
          final String productId =
              rawItem['productId']?.toString() ?? rawItem['id']?.toString() ?? '';
          if (productId.isEmpty || productSnaps.containsKey(productId)) {
            continue;
          }

          final productRef = _firestore.collection('products').doc(productId);
          productSnaps[productId] = await transaction.get(productRef);
        }
      }

      // ==========================================
      // 2. مرحلة الكتابة والتحديثات ثانياً (Writes Second)
      // ==========================================

      // أ. معالجة الإلغاء (إرجاع المخزون ودفعات FIFO الأصلية)
      if (isCancelling && !alreadyCancelledOrReturned) {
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

          int restoredFromBatches = 0;

          if (consumedBatches.isNotEmpty) {
            for (final cb in consumedBatches) {
              if (cb is! Map) continue;
              final cbMap = Map<String, dynamic>.from(cb);
              final int cbQty = _toInt(cbMap['quantity']);
              if (cbQty <= 0) continue;

              batches.add({
                'batchId':
                'return_${cbMap['batchId'] ?? DateTime.now().millisecondsSinceEpoch}',
                'quantity': cbQty,
                'costPrice': _toDouble(cbMap['costPrice']),
                'supplierName':
                cbMap['supplierName'] ?? cbMap['supplier'] ?? 'غير معروف',
                'supplier':
                cbMap['supplier'] ?? cbMap['supplierName'] ?? 'غير معروف',
                'supplierId': cbMap['supplierId'] ?? '',
                'dateAdded': Timestamp.now(),
              });

              restoredFromBatches += cbQty;
            }
          }

          if (restoredFromBatches > 0) {
            productStockState[productId] =
                productStockState[productId]! + restoredFromBatches;
          } else {
            // مسار بديل للطلبات القديمة التي تمت قبل حفظ consumedBatches
            final double totalCost = _toDouble(item['totalCost']);
            final double unitCostPrice =
            orderedQty > 0 ? (totalCost / orderedQty) : 0.0;

            batches.add({
              'batchId':
              'return_batch_${DateTime.now().millisecondsSinceEpoch}',
              'quantity': quantityToRestore,
              'costPrice': unitCostPrice,
              'supplierName': 'غير معروف',
              'supplier': 'Unknown',
              'supplierId': '',
              'dateAdded': Timestamp.now(),
            });

            productStockState[productId] =
                productStockState[productId]! + quantityToRestore;
          }
        }

        for (final productId in productStockState.keys) {
          final int newStockQty = productStockState[productId]!;
          transaction.update(_firestore.collection('products').doc(productId), {
            'batches': productBatchesState[productId] ?? const [],
            'stockQuantity': newStockQty,
            'inStock': newStockQty > 0,
          });
        }
      }

      // ب. معالجة التسليم (تسجيل القيد في الخزنة والأرباح)
      if (normalizedNew == 'delivered' && normalizedOld != 'delivered') {
        final ledgerRef = _firestore.collection('ledger_entries').doc();

        final double totalSellingAmount = _toDouble(
          orderData['totalAmount'] ?? orderData['totalPrice'],
        );
        final double subtotal = orderData['subtotal'] != null
            ? _toDouble(orderData['subtotal'])
            : totalSellingAmount;
        final double discountAmount = _toDouble(orderData['discountAmount']);
        final double totalOrderCostPrice =
        _toDouble(orderData['totalCostPrice']);
        final String paymentMethod = (orderData['paymentMethod'] ?? '').toString();

        final String debitAccount =
        paymentMethod.toLowerCase().contains('card') ||
            paymentMethod.contains('فيزا')
            ? 'بوابة الدفع (Paymob)'
            : 'الخزينة (كاش)';

        transaction.set(ledgerRef, {
          'id': ledgerRef.id,
          'orderId': orderId,
          'orderNumber': orderData['orderNumber'] ?? '',
          'userId': orderData['userId'] ?? '',
          'date': Timestamp.now(),
          'type': 'Sales',
          'entries': [
            {
              'account': debitAccount,
              'debit': totalSellingAmount,
              'credit': 0.0,
            },
            if (discountAmount > 0)
              {
                'account': 'الخصم المسموح به (كوبونات)',
                'debit': discountAmount,
                'credit': 0.0,
              },
            {
              'account': 'إيرادات المبيعات',
              'debit': 0.0,
              'credit': subtotal,
            },
            {
              'account': 'تكلفة البضاعة المباعة',
              'debit': totalOrderCostPrice,
              'credit': 0.0,
            },
            {
              'account': 'المخزون',
              'debit': 0.0,
              'credit': totalOrderCostPrice,
            },
          ],
          'totalDebit':
          totalSellingAmount + discountAmount + totalOrderCostPrice,
          'totalCredit': subtotal + totalOrderCostPrice,
        });
      }

      // تحديث حالة الطلب النهائية
      transaction.update(orderRef, {
        'status': newStatus,
      });
    });
  }

  // 3. 🌟 دالة الـ Stream لجلب الطلبات لحظياً (Real-time)
  Stream<List<OrderModel>> getAllOrdersStream() {
    return _firestore.collection('orders').snapshots().map((snapshot) {
      final List<OrderModel> orders = [];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        if (data['orderType'] == 'pos') continue;
        orders.add(OrderModel.fromJson(data, doc.id));
      }
      orders.sort(_compareOrdersNewestFirst);
      return orders;
    });
  }
}