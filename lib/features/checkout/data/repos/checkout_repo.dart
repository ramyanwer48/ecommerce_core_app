import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/coupon_model.dart';

typedef JsonMap = Map<String, dynamic>;

class CheckoutRepo {
  final _firestore = FirebaseFirestore.instance;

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

  // 🔍 دالة التحقق من الكوبون (تشمل الصلاحية ونطاق النسبة وحد الاستخدام)
  Future<CouponModel?> validateCoupon(String code) async {
    final cleanCode = code.trim();
    if (cleanCode.isEmpty) return null;

    final snapshot = await _firestore
        .collection('coupons')
        .where('code', isEqualTo: cleanCode)
        .where('isActive', isEqualTo: true)
        .get();

    if (snapshot.docs.isNotEmpty) {
      final coupon = CouponModel.fromJson(
        snapshot.docs.first.data(),
        snapshot.docs.first.id,
      );
      return coupon.isValid ? coupon : null;
    }
    return null;
  }

  // 🛒 دالة إنشاء الطلب بنظام الدفعات (FIFO) + كاش باك الأمانة في معاملة ذرية واحدة
  Future<String> placeOrderWithFIFO({
    required String userId,
    required List<JsonMap> cartItems,
    required double subtotal,
    required double discountAmount,
    required double totalSellingAmount,
    required JsonMap shippingAddress,
    required String paymentMethod,
    required String orderType, // pos أو online
    required String status,    // Delivered أو Pending
    double earnedCashback = 0.0,
    double usedCashback = 0.0,
  }) async {
    final orderRef = _firestore.collection('orders').doc();
    final counterRef = _firestore.collection('system').doc('orders_counter');
    final bool hasRegisteredUser = userId != 'guest' && userId.isNotEmpty;
    final userRef =
    hasRegisteredUser ? _firestore.collection('users').doc(userId) : null;

    await _firestore.runTransaction((transaction) async {
      // 1. كل عمليات القراءة أولاً
      final counterSnap = await transaction.get(counterRef);

      DocumentSnapshot? userSnap;
      if (userRef != null &&
          (usedCashback > 0 || (orderType == 'pos' && earnedCashback > 0))) {
        userSnap = await transaction.get(userRef);
      }

      final Map<String, DocumentSnapshot> productSnapsById = {};
      for (final item in cartItems) {
        final String productId = item['productId']?.toString() ?? '';
        if (productId.isEmpty) {
          throw Exception('بيانات أحد المنتجات في السلة غير مكتملة');
        }
        if (productSnapsById.containsKey(productId)) continue;

        final docRef = _firestore.collection('products').doc(productId);
        final snap = await transaction.get(docRef);
        if (!snap.exists) {
          throw Exception('المنتج ${item['name'] ?? 'المطلوب'} لم يعد متوفراً');
        }
        productSnapsById[productId] = snap;
      }

      // 2. التحقق والحسابات
      int currentNumber = 1000;
      if (counterSnap.exists) {
        final int lastNum = _toInt(counterSnap.data()?['lastNumber']);
        currentNumber = (lastNum > 0 ? lastNum : 1000) + 1;
      }

      double currentCashbackBalance = 0.0;
      if (userSnap != null && userSnap.exists) {
        final userData = Map<String, dynamic>.from(
          (userSnap.data() as Map?) ?? const {},
        );
        currentCashbackBalance = _toDouble(userData['cashbackBalance']);
      }

      if (hasRegisteredUser &&
          usedCashback > 0 &&
          currentCashbackBalance < usedCashback) {
        throw Exception('رصيد الكاش باك المتاح غير كافٍ لإتمام الخصم');
      }

      // حالة عمل مؤقتة لكل منتج لتفادي تضارب الكتابة عند تكرار نفس المنتج في السلة
      final Map<String, List> productBatchesState = {};
      final Map<String, int> productStockState = {};
      final Map<String, JsonMap> productDataById = {};

      for (final entry in productSnapsById.entries) {
        final data = Map<String, dynamic>.from(
          (entry.value.data() as Map?) ?? const {},
        );
        productDataById[entry.key] = data;

        final List<dynamic> batches =
        List<dynamic>.from((data['batches'] as List?) ?? const []);
        batches.sort((a, b) {
          final Timestamp tA = (a is Map && a['dateAdded'] is Timestamp)
              ? a['dateAdded'] as Timestamp
              : Timestamp.now();
          final Timestamp tB = (b is Map && b['dateAdded'] is Timestamp)
              ? b['dateAdded'] as Timestamp
              : Timestamp.now();
          return tA.compareTo(tB);
        });

        productBatchesState[entry.key] = batches;
        productStockState[entry.key] = _toInt(data['stockQuantity']);
      }

      final List<JsonMap> finalOrderItems = [];
      double totalOrderCostPrice = 0.0;

      for (final item in cartItems) {
        final String productId = item['productId']?.toString() ?? '';
        final data = productDataById[productId]!;
        final int quantityToDeduct = _toInt(item['quantity']);
        if (quantityToDeduct <= 0) continue;

        final List batches = productBatchesState[productId]!;
        final List<JsonMap> updatedBatches = [];
        final List<JsonMap> consumedBatches = [];
        double itemTotalCost = 0.0;
        int remainingToDeduct = quantityToDeduct;

        for (final b in batches) {
          if (b is! Map) continue;
          final JsonMap batchData = Map<String, dynamic>.from(b);
          final int batchQty = _toInt(batchData['quantity']);
          final double batchCost = _toDouble(batchData['costPrice']);

          if (remainingToDeduct > 0) {
            if (batchQty > remainingToDeduct) {
              batchData['quantity'] = batchQty - remainingToDeduct;
              itemTotalCost += (remainingToDeduct * batchCost);

              consumedBatches.add({
                'quantity': remainingToDeduct,
                'costPrice': batchCost,
                'batchId': batchData['batchId'] ??
                    'batch_${DateTime.now().millisecondsSinceEpoch}',
                'supplierName': batchData['supplierName'] ??
                    batchData['supplier'] ??
                    'غير معروف',
                'supplierId': batchData['supplierId'] ?? '',
              });

              remainingToDeduct = 0;
              updatedBatches.add(batchData);
            } else {
              itemTotalCost += (batchQty * batchCost);

              consumedBatches.add({
                'quantity': batchQty,
                'costPrice': batchCost,
                'batchId': batchData['batchId'] ??
                    'batch_${DateTime.now().millisecondsSinceEpoch}',
                'supplierName': batchData['supplierName'] ??
                    batchData['supplier'] ??
                    'غير معروف',
                'supplierId': batchData['supplierId'] ?? '',
              });

              remainingToDeduct -= batchQty;
            }
          } else {
            updatedBatches.add(batchData);
          }
        }

        if (remainingToDeduct > 0) {
          throw Exception(
            'الكمية المطلوبة من ${data['name']} أكبر من المتوفر في المخزن حالياً!',
          );
        }

        productBatchesState[productId] = updatedBatches;
        productStockState[productId] =
            productStockState[productId]! - quantityToDeduct;

        finalOrderItems.add({
          'productId': productId,
          'name': data['name'] ?? item['name'] ?? '',
          'quantity': quantityToDeduct,
          'unitPrice': _toDouble(item['price']),
          'totalCost': itemTotalCost,
          'consumedBatches': consumedBatches,
          'imageUrl': data['imageUrl'] ?? '',
        });

        totalOrderCostPrice += itemTotalCost;
      }

      // 3. كل عمليات الكتابة داخل نفس المعاملة
      transaction.set(
        counterRef,
        {'lastNumber': currentNumber},
        SetOptions(merge: true),
      );

      for (final entry in productSnapsById.entries) {
        final String productId = entry.key;
        final int newStockQty = productStockState[productId]!;
        transaction.update(entry.value.reference, {
          'batches': productBatchesState[productId] ?? const [],
          'stockQuantity': newStockQty,
          'inStock': newStockQty > 0,
        });
      }

      String cleanAddress =
      (shippingAddress['address'] ?? 'غير متوفر').toString();
      String customerName =
      (shippingAddress['fullName'] ?? '').toString().trim();
      if (customerName.isEmpty) {
        customerName =
            '${shippingAddress['firstName'] ?? ''} ${shippingAddress['lastName'] ?? ''}'
                .trim();
      }
      if (cleanAddress.contains('(') &&
          customerName.isNotEmpty &&
          cleanAddress.contains(customerName)) {
        cleanAddress = cleanAddress.replaceAll(RegExp(r'\(.*?\)'), '').trim();
      }

      final bool isPosEarned = orderType == 'pos' && earnedCashback > 0;

      transaction.set(orderRef, {
        'id': orderRef.id,
        'orderNumber': currentNumber,
        'userId': userId,
        'orderType': orderType,
        'items': finalOrderItems,
        'subtotal': subtotal,
        'discountAmount': discountAmount,
        'totalPrice': totalSellingAmount,
        'totalAmount': totalSellingAmount,
        'totalCostPrice': totalOrderCostPrice,
        'status': status,
        'phone': shippingAddress['phone'] ?? 'غير متوفر',
        'address': cleanAddress,
        'customerName': customerName.isNotEmpty ? customerName : 'عميل',
        'shippingAddress': shippingAddress,
        'paymentMethod': paymentMethod,
        'earnedCashback': earnedCashback,
        'usedCashback': usedCashback,
        'cashbackCredited': isPosEarned,
        'orderDate': Timestamp.now(),
        'createdAt': Timestamp.now(),
      });

      if (hasRegisteredUser && userRef != null) {
        double balanceDelta = 0.0;
        if (usedCashback > 0) balanceDelta -= usedCashback;
        if (isPosEarned) balanceDelta += earnedCashback;

        if (balanceDelta != 0.0) {
          transaction.set(
            userRef,
            {'cashbackBalance': FieldValue.increment(balanceDelta)},
            SetOptions(merge: true),
          );
        }
      }
    });

    return orderRef.id;
  }

  // 🔄 دالة الإلغاء الشاملة (إرجاع المخزون + القيد المحاسبي العكسي)
  Future<void> cancelOrderWithFIFORefund(String orderId) async {
    final orderRef = _firestore.collection('orders').doc(orderId);
    final ledgerRef = _firestore.collection('ledger_entries').doc();

    await _firestore.runTransaction((transaction) async {
      // 1. قراءة بيانات الطلب
      final orderSnap = await transaction.get(orderRef);
      if (!orderSnap.exists) throw Exception('الطلب غير موجود');
      final orderData = Map<String, dynamic>.from(
        orderSnap.data() ?? const {},
      );

      if ((orderData['status'] ?? '').toString() == 'Cancelled') {
        throw Exception('الطلب ملغي بالفعل');
      }

      final List<dynamic> items =
      (orderData['items'] ?? orderData['cartItems'] ?? const []) as List;

      // 2. قراءة مستندات المنتجات المتأثرة أولاً بدون تكرار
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

      // تجميع حالة الدفعات والمخزون لكل منتج قبل الكتابة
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

      // 3. معالجة الإرجاع بنظام FIFO
      for (final rawItem in items) {
        if (rawItem is! Map) continue;
        final item = Map<String, dynamic>.from(rawItem);
        final String productId =
            item['productId']?.toString() ?? item['id']?.toString() ?? '';
        final List<dynamic> consumedBatches =
            (item['consumedBatches'] as List?) ?? const [];
        final int quantityToRestore = _toInt(item['quantity']);

        if (productId.isEmpty || !productStockState.containsKey(productId)) {
          continue;
        }

        final List batches = productBatchesState[productId]!;

        for (final cb in consumedBatches) {
          if (cb is! Map) continue;
          final cbMap = Map<String, dynamic>.from(cb);
          final int cbQty = _toInt(cbMap['quantity']);
          if (cbQty <= 0) continue;

          batches.add({
            'batchId': cbMap['batchId'] ??
                'refund_${DateTime.now().millisecondsSinceEpoch}',
            'quantity': cbQty,
            'costPrice': _toDouble(cbMap['costPrice']),
            'supplierName':
            cbMap['supplierName'] ?? cbMap['supplier'] ?? 'Unknown',
            'supplier':
            cbMap['supplier'] ?? cbMap['supplierName'] ?? 'Unknown',
            'supplierId': cbMap['supplierId'] ?? '',
            'dateAdded': Timestamp.now(),
          });
        }

        productStockState[productId] =
            productStockState[productId]! + quantityToRestore;
      }

      for (final entry in productSnaps.entries) {
        if (!entry.value.exists) continue;
        final String productId = entry.key;
        final int newStock = productStockState[productId]!;
        transaction.update(entry.value.reference, {
          'batches': productBatchesState[productId] ?? const [],
          'stockQuantity': newStock,
          'inStock': newStock > 0,
        });
      }

      // 4. تحديث حالة الطلب
      transaction.update(orderRef, {'status': 'Cancelled'});

      // 5. إنشاء القيد المحاسبي المزدوج العكسي
      final totalSellingAmount = _toDouble(orderData['totalAmount']);
      final totalCostPrice = _toDouble(orderData['totalCostPrice']);
      final discountAmount = _toDouble(orderData['discountAmount']);
      final subtotal = _toDouble(orderData['subtotal']);
      final paymentMethod = (orderData['paymentMethod'] ?? '').toString();

      final String paymentAccount =
      paymentMethod.contains('Card') || paymentMethod.contains('فيزا')
          ? 'بوابة الدفع (Paymob)'
          : 'الخزينة (كاش)';

      transaction.set(ledgerRef, {
        'id': ledgerRef.id,
        'orderId': orderId,
        'orderNumber': orderData['orderNumber'],
        'userId': orderData['userId'],
        'date': Timestamp.now(),
        'type': 'Refund',
        'entries': [
          {
            'account': paymentAccount,
            'debit': 0.0,
            'credit': totalSellingAmount,
          },
          if (discountAmount > 0)
            {
              'account': 'الخصم المسموح به (كوبونات)',
              'debit': 0.0,
              'credit': discountAmount,
            },
          {
            'account': 'مردودات المبيعات',
            'debit': subtotal,
            'credit': 0.0,
          },
          {
            'account': 'تكلفة البضاعة المباعة',
            'debit': 0.0,
            'credit': totalCostPrice,
          },
          {
            'account': 'المخزون',
            'debit': totalCostPrice,
            'credit': 0.0,
          }
        ],
        'totalDebit': subtotal + totalCostPrice,
        'totalCredit': totalSellingAmount + discountAmount + totalCostPrice,
      });
    });
  }
}