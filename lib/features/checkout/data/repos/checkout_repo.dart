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

  double _roundMoney(double value) {
    if (!value.isFinite) return 0.0;
    return (value * 100).round() / 100.0;
  }

  // التحقق من الكوبون (تشمل الصلاحية ونطاق النسبة وحد الاستخدام)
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

  // إنشاء الطلب بنظام الدفعات (FIFO) + كاش باك الأمانة + دعم السلة المختلطة واللقطة المالية
  Future<String> placeOrderWithFIFO({
    required String userId,
    required List<JsonMap> cartItems,
    required double subtotal,
    required double discountAmount,
    required double totalSellingAmount,
    required JsonMap shippingAddress,
    required String paymentMethod,
    required String orderType, // pos أو online
    required String status, // Delivered أو Pending
    double earnedCashback = 0.0,
    double usedCashback = 0.0,
    bool hasOnDemandCompanion = false,
    bool combineWithOnDemandShipment = true,
    double extraSplitShippingFee = 0.0,
    String idempotencyKey = '',
  }) async {
    final orderRef = _firestore.collection('orders').doc();
    final counterRef = _firestore.collection('system').doc('orders_counter');
    final bool hasRegisteredUser = userId != 'guest' && userId.isNotEmpty;
    final userRef =
    hasRegisteredUser ? _firestore.collection('users').doc(userId) : null;

    final cleanSubtotal = _roundMoney(subtotal);
    final cleanDiscount = _roundMoney(discountAmount.clamp(0.0, double.infinity));
    final cleanTotalSelling = _roundMoney(totalSellingAmount);
    final cleanEarnedCashback = _roundMoney(earnedCashback);
    final cleanUsedCashback = _roundMoney(usedCashback);
    final cleanExtraSplitFee = _roundMoney(extraSplitShippingFee);

    await _firestore.runTransaction((transaction) async {
      // 1. جميع عمليات القراءة أولاً
      final counterSnap = await transaction.get(counterRef);

      DocumentSnapshot? userSnap;
      if (userRef != null &&
          (cleanUsedCashback > 0 ||
              (orderType == 'pos' && cleanEarnedCashback > 0))) {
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
          cleanUsedCashback > 0 &&
          currentCashbackBalance + 0.01 < cleanUsedCashback) {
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
          final double batchCost = _roundMoney(_toDouble(batchData['costPrice']));

          if (remainingToDeduct > 0) {
            if (batchQty > remainingToDeduct) {
              batchData['quantity'] = batchQty - remainingToDeduct;
              itemTotalCost =
                  _roundMoney(itemTotalCost + (remainingToDeduct * batchCost));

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
              itemTotalCost =
                  _roundMoney(itemTotalCost + (batchQty * batchCost));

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
          'unitPrice': _roundMoney(_toDouble(item['price'])),
          'totalCost': itemTotalCost,
          'consumedBatches': consumedBatches,
          'imageUrl': data['imageUrl'] ?? '',
        });

        totalOrderCostPrice = _roundMoney(totalOrderCostPrice + itemTotalCost);
      }

      // 3. جميع عمليات الكتابة داخل نفس المعاملة الذرية
      final nowTs = Timestamp.now();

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

      final bool isPosEarned = orderType == 'pos' && cleanEarnedCashback > 0;
      final double grossProfit =
      _roundMoney(cleanTotalSelling - totalOrderCostPrice);

      transaction.set(orderRef, {
        'id': orderRef.id,
        'orderNumber': currentNumber,
        'userId': userId,
        'orderType': orderType,
        'orderSource': 'stock',
        'items': finalOrderItems,
        'subtotal': cleanSubtotal,
        'discountAmount': cleanDiscount,
        'totalPrice': cleanTotalSelling,
        'totalAmount': cleanTotalSelling,
        'totalCostPrice': totalOrderCostPrice,
        'status': status,
        'phone': shippingAddress['phone'] ?? 'غير متوفر',
        'address': cleanAddress,
        'customerName': customerName.isNotEmpty ? customerName : 'عميل',
        'shippingAddress': shippingAddress,
        'paymentMethod': paymentMethod,
        'earnedCashback': cleanEarnedCashback,
        'usedCashback': cleanUsedCashback,
        'cashbackCredited': isPosEarned,
        'hasOnDemandCompanion': hasOnDemandCompanion,
        'combineWithOnDemandShipment': combineWithOnDemandShipment,
        'extraSplitShippingFee': cleanExtraSplitFee,
        'linkedOnDemandOrderId': '',
        'linkedOnDemandOrderCode': '',
        'idempotencyKey': idempotencyKey.trim(),
        'cancellationReversed': false,
        'financialSnapshot': {
          'subtotal': cleanSubtotal,
          'discountAmount': cleanDiscount,
          'totalSellingAmount': cleanTotalSelling,
          'totalCostPrice': totalOrderCostPrice,
          'grossProfit': grossProfit,
          'earnedCashback': cleanEarnedCashback,
          'usedCashback': cleanUsedCashback,
          'lockedAt': nowTs,
        },
        'orderDate': nowTs,
        'createdAt': nowTs,
      });

      if (hasRegisteredUser && userRef != null) {
        double balanceDelta = 0.0;
        if (cleanUsedCashback > 0) balanceDelta -= cleanUsedCashback;
        if (isPosEarned) balanceDelta += cleanEarnedCashback;

        if (balanceDelta != 0.0) {
          transaction.set(
            userRef,
            {'cashbackBalance': FieldValue.increment(_roundMoney(balanceDelta))},
            SetOptions(merge: true),
          );
        }
      }
    });

    return orderRef.id;
  }

  /// ربط طلب المخزون بطلب التوريد المرافق في حالة السلة المختلطة (طلب واحد مرجعي للعميل)
  Future<void> linkOnDemandCompanionOrder({
    required String stockOrderId,
    required String onDemandOrderId,
    required String onDemandOrderCode,
    required bool combineWithOnDemandShipment,
  }) async {
    if (stockOrderId.trim().isEmpty || onDemandOrderId.trim().isEmpty) return;
    await _firestore.collection('orders').doc(stockOrderId).update({
      'hasOnDemandCompanion': true,
      'linkedOnDemandOrderId': onDemandOrderId.trim(),
      'linkedOnDemandOrderCode': onDemandOrderCode.trim(),
      'combineWithOnDemandShipment': combineWithOnDemandShipment,
      'updatedAt': Timestamp.now(),
    });
  }

  // الإلغاء الشامل (إرجاع المخزون FIFO + القيد العكسي المقاوم للتكرار + تسوية الكاش باك)
  Future<void> cancelOrderWithFIFORefund(String orderId) async {
    final orderRef = _firestore.collection('orders').doc(orderId);
    // معرّف ثابت يمنع تكرار القيد العكسي نهائياً (Idempotency)
    final ledgerRef =
    _firestore.collection('ledger_entries').doc('cancel_order_$orderId');

    await _firestore.runTransaction((transaction) async {
      // 1. قراءة بيانات الطلب
      final orderSnap = await transaction.get(orderRef);
      if (!orderSnap.exists) throw Exception('الطلب غير موجود');
      final orderData = Map<String, dynamic>.from(
        orderSnap.data() ?? const {},
      );

      final String currentStatus =
      (orderData['status'] ?? '').toString().trim().toLowerCase();
      if (currentStatus == 'cancelled' ||
          currentStatus == 'ملغي' ||
          orderData['cancellationReversed'] == true) {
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

      final String userId = (orderData['userId'] ?? '').toString().trim();
      final double usedCashback = _roundMoney(_toDouble(orderData['usedCashback']));
      final double earnedCashback =
      _roundMoney(_toDouble(orderData['earnedCashback']));
      final bool cashbackCredited = orderData['cashbackCredited'] == true;
      final bool hasRegisteredUser = userId.isNotEmpty && userId != 'guest';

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

      final nowTs = Timestamp.now();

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
            'costPrice': _roundMoney(_toDouble(cbMap['costPrice'])),
            'supplierName':
            cbMap['supplierName'] ?? cbMap['supplier'] ?? 'Unknown',
            'supplier':
            cbMap['supplier'] ?? cbMap['supplierName'] ?? 'Unknown',
            'supplierId': cbMap['supplierId'] ?? '',
            'dateAdded': nowTs,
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

      // 4. تحديث حالة الطلب مع قفل الإلغاء العكسي
      transaction.update(orderRef, {
        'status': 'Cancelled',
        'cancellationReversed': true,
        'cancelledAt': nowTs,
      });

      // 5. تسوية محفظة الكاش باك للعميل عند الإلغاء
      if (hasRegisteredUser) {
        double cashbackDelta = 0.0;
        if (usedCashback > 0) cashbackDelta += usedCashback;
        if (cashbackCredited && earnedCashback > 0) {
          cashbackDelta -= earnedCashback;
        }
        if (cashbackDelta != 0.0) {
          transaction.set(
            _firestore.collection('users').doc(userId),
            {'cashbackBalance': FieldValue.increment(_roundMoney(cashbackDelta))},
            SetOptions(merge: true),
          );
        }
      }

      // 6. إنشاء القيد المحاسبي المزدوج العكسي
      final totalSellingAmount =
      _roundMoney(_toDouble(orderData['totalAmount'] ?? orderData['totalPrice']));
      final totalCostPrice = _roundMoney(_toDouble(orderData['totalCostPrice']));
      final discountAmount = _roundMoney(_toDouble(orderData['discountAmount']));
      final subtotal = _roundMoney(_toDouble(orderData['subtotal']));
      final paymentMethod = (orderData['paymentMethod'] ?? '').toString();

      String paymentAccount = 'الخزينة (كاش)';
      if (paymentMethod.contains('InstaPay') || paymentMethod.contains('إنستا')) {
        paymentAccount = 'حساب إنستا باي (InstaPay)';
      } else if (paymentMethod.contains('المحفظة') ||
          paymentMethod.toLowerCase().contains('wallet')) {
        paymentAccount = 'المحفظة الإلكترونية';
      } else if (paymentMethod.contains('Card') ||
          paymentMethod.contains('فيزا') ||
          paymentMethod.contains('Paymob')) {
        paymentAccount = 'بوابة الدفع (Paymob)';
      }

      transaction.set(ledgerRef, {
        'id': ledgerRef.id,
        'orderId': orderId,
        'orderNumber': orderData['orderNumber'],
        'userId': orderData['userId'],
        'date': nowTs,
        'type': 'Refund',
        'isReversal': true,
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
          },
        ],
        'totalDebit': _roundMoney(subtotal + totalCostPrice),
        'totalCredit':
        _roundMoney(totalSellingAmount + discountAmount + totalCostPrice),
      });
    });
  }
}