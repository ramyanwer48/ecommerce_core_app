import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/order_model.dart';

typedef _JsonMap = Map<String, dynamic>;

class OrderRepo {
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

  /// تحويل حالة طلب التوريد لحالة عميل آمنة متوافقة مع شاشة سجل الطلبات
  String _mapOnDemandStatusForCustomer(String rawStatus, bool executionLocked) {
    switch (rawStatus.trim()) {
      case 'pending':
      case 'awaitingSupplier':
      case 'escalatedToBackup':
      case 'rescueNeeded':
        return 'Pending';
      case 'supplierConfirmed':
        return executionLocked ? 'Processing' : 'Pending';
      case 'runnerAssigned':
      case 'pickedUpFromSupplier':
      case 'qcVerified':
        return 'Processing';
      case 'shipped':
        return 'Shipped';
      case 'delivered':
        return 'Delivered';
      case 'cancelled':
        return 'Cancelled';
      case 'returned':
        return 'Returned';
      default:
        return 'Pending';
    }
  }

  /// تحويل مستند من on_demand_orders إلى OrderModel نظيف بدون أي بيانات داخلية
  OrderModel _mapOnDemandDocToOrderModel(String docId, _JsonMap data) {
    final List<dynamic> rawItems = (data['items'] as List?) ?? const [];
    final List<_JsonMap> safeItems = [];

    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final m = _JsonMap.from(raw);
      safeItems.add({
        'productId': (m['productId'] ?? '').toString(),
        'name': (m['productName'] ?? m['name'] ?? '').toString(),
        'quantity': _toInt(m['quantity']),
        'unitPrice': _toDouble(m['unitSellingPrice'] ?? m['unitPrice']),
        'imageUrl': (m['imageUrl'] ?? '').toString(),
        'returnedQuantity': _toInt(m['returnedQuantity']),
      });
    }

    final double totalSelling = _toDouble(data['totalSellingAmount']);
    final double extraSplit = _toDouble(data['extraSplitShippingFee']);
    final double finalTotal = totalSelling + extraSplit;

    final String mappedStatus = data['returnRequested'] == true
        ? (data['isPartialReturnRequested'] == true
        ? 'Partial Return Requested'
        : 'Return Requested')
        : _mapOnDemandStatusForCustomer(
      (data['status'] ?? '').toString(),
      data['executionLocked'] == true,
    );

    final _JsonMap sanitized = {
      'id': docId,
      'orderNumber': _toInt(data['orderNumber']),
      'userId': (data['userId'] ?? '').toString(),
      'items': safeItems,
      'subtotal': _toDouble(data['subtotalSelling']),
      'discountAmount': _toDouble(data['discountAmount']),
      'totalPrice': finalTotal,
      'totalAmount': finalTotal,
      'status': mappedStatus,
      'phone': (data['customerPhone'] ?? '').toString(),
      'address': (data['customerAddress'] ?? '').toString(),
      'customerName': (data['customerName'] ?? '').toString(),
      'paymentMethod': (data['paymentMethod'] ?? 'Cash').toString(),
      'orderDate': data['createdAt'] ?? Timestamp.now(),
      'createdAt': data['createdAt'] ?? Timestamp.now(),
    };

    return OrderModel.fromJson(sanitized, docId);
  }

  // 1. جلب طلبات المستخدم (مخزون + توريد مستقل بدون تكرار السلة المختلطة)
  Future<List<OrderModel>> getUserOrders() async {
    try {
      final userId = _auth.currentUser?.uid;
      if (userId == null) {
        throw Exception('يجب تسجيل الدخول لعرض الطلبات');
      }

      final stockSnap = await _firestore
          .collection('orders')
          .where('userId', isEqualTo: userId)
          .get();

      final List<OrderModel> orders = stockSnap.docs
          .map((doc) => OrderModel.fromJson(doc.data(), doc.id))
          .toList();
      final Set<String> stockOrderIds = stockSnap.docs.map((d) => d.id).toSet();

      try {
        final odSnap = await _firestore
            .collection('on_demand_orders')
            .where('userId', isEqualTo: userId)
            .get();

        for (final doc in odSnap.docs) {
          final data = doc.data();
          final parentId = (data['parentCartOrderId'] ?? '').toString().trim();
          if (parentId.isNotEmpty && stockOrderIds.contains(parentId)) {
            continue;
          }
          orders.add(_mapOnDemandDocToOrderModel(doc.id, data));
        }
      } catch (_) {}

      orders.sort((a, b) => b.orderDate.compareTo(a.orderDate));
      return orders;
    } catch (e) {
      throw Exception('فشل جلب طلبات المستخدم: $e');
    }
  }

  // 2. الاستماع اللحظي لطلبات المستخدم (مخزون + توريد مستقل)
  Stream<List<OrderModel>> getUserOrdersStream() {
    final userId = _auth.currentUser?.uid;
    if (userId == null) {
      throw Exception('يجب تسجيل الدخول لعرض الطلبات');
    }

    late StreamController<List<OrderModel>> controller;
    StreamSubscription<QuerySnapshot>? stockSub;
    StreamSubscription<QuerySnapshot>? odSub;

    List<OrderModel> stockOrders = [];
    Set<String> stockOrderIds = {};
    List<QueryDocumentSnapshot> rawOdDocs = [];
    bool stockLoaded = false;

    void emitCombined() {
      if (controller.isClosed || !stockLoaded) return;

      final List<OrderModel> combined = List<OrderModel>.from(stockOrders);
      for (final doc in rawOdDocs) {
        final data = _JsonMap.from((doc.data() as Map?) ?? const {});
        final parentId = (data['parentCartOrderId'] ?? '').toString().trim();
        if (parentId.isNotEmpty && stockOrderIds.contains(parentId)) {
          continue;
        }
        combined.add(_mapOnDemandDocToOrderModel(doc.id, data));
      }

      combined.sort((a, b) => b.orderDate.compareTo(a.orderDate));
      controller.add(combined);
    }

    controller = StreamController<List<OrderModel>>(
      onListen: () {
        stockSub = _firestore
            .collection('orders')
            .where('userId', isEqualTo: userId)
            .snapshots()
            .listen(
              (snapshot) {
            stockOrders = snapshot.docs
                .map((doc) => OrderModel.fromJson(doc.data(), doc.id))
                .toList();
            stockOrderIds = snapshot.docs.map((d) => d.id).toSet();
            stockLoaded = true;
            emitCombined();
          },
          onError: (Object err, StackTrace st) {
            if (!controller.isClosed) controller.addError(err, st);
          },
        );

        odSub = _firestore
            .collection('on_demand_orders')
            .where('userId', isEqualTo: userId)
            .snapshots()
            .listen(
              (snapshot) {
            rawOdDocs = snapshot.docs;
            emitCombined();
          },
          onError: (_) {
            rawOdDocs = [];
            emitCombined();
          },
        );
      },
      onCancel: () async {
        await stockSub?.cancel();
        await odSub?.cancel();
      },
    );

    return controller.stream;
  }

  Future<void> cancelOrder(String orderId) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) {
      throw Exception('يجب تسجيل الدخول لإلغاء الطلب');
    }

    final orderRef = _firestore.collection('orders').doc(orderId);
    final odRef = _firestore.collection('on_demand_orders').doc(orderId);

    await _firestore.runTransaction((transaction) async {
      final orderSnap = await transaction.get(orderRef);

      // حالة إلغاء طلب توريد مستقل قبل بدء التنفيذ
      if (!orderSnap.exists) {
        final odSnap = await transaction.get(odRef);
        if (!odSnap.exists || odSnap.data() == null) {
          throw Exception('الطلب غير موجود');
        }

        final odData = _JsonMap.from(odSnap.data()!);
        if (odData['userId']?.toString() != userId) {
          throw Exception('لا تملك صلاحية تعديل هذا الطلب');
        }

        if (odData['executionLocked'] == true) {
          throw Exception('عفواً، تم بدء تنفيذ الطلب ولا يمكن إلغاؤه الآن');
        }

        final String odStatus = (odData['status'] ?? '').toString().trim();
        const cancellableStatuses = [
          'pending',
          'awaitingSupplier',
          'escalatedToBackup',
          'rescueNeeded',
          'supplierConfirmed',
        ];
        if (!cancellableStatuses.contains(odStatus)) {
          throw Exception('عفواً، لا يمكن إلغاء الطلب في هذه المرحلة');
        }

        transaction.update(odRef, {
          'status': 'cancelled',
          'slaExpiresAt': null,
          'updatedAt': Timestamp.now(),
        });
        return;
      }

      final orderData = _JsonMap.from(
        (orderSnap.data() as Map?) ?? const {},
      );

      if (orderData['userId']?.toString() != userId) {
        throw Exception('لا تملك صلاحية تعديل هذا الطلب');
      }

      final String currentStatus = (orderData['status'] ?? '').toString();
      if (currentStatus.toLowerCase() != 'pending') {
        throw Exception('عفواً، لا يمكن إلغاء الطلب في هذه المرحلة');
      }

      final List<dynamic> items =
      (orderData['items'] ?? orderData['cartItems'] ?? const []) as List;
      final Map<String, DocumentSnapshot> productSnaps = {};

      for (final rawItem in items) {
        if (rawItem is! Map) continue;
        final String productId =
            rawItem['productId']?.toString() ?? rawItem['id']?.toString() ?? '';
        if (productId.isEmpty || productSnaps.containsKey(productId)) continue;
        final productRef = _firestore.collection('products').doc(productId);
        productSnaps[productId] = await transaction.get(productRef);
      }

      final Map<String, List> productBatchesState = {};
      final Map<String, int> productStockState = {};
      for (final entry in productSnaps.entries) {
        if (entry.value.exists) {
          final productData = _JsonMap.from(
            (entry.value.data() as Map?) ?? const {},
          );
          productBatchesState[entry.key] =
          List<dynamic>.from((productData['batches'] as List?) ?? const []);
          productStockState[entry.key] = _toInt(productData['stockQuantity']);
        }
      }

      for (final rawItem in items) {
        if (rawItem is! Map) continue;
        final item = _JsonMap.from(rawItem);
        final String productId =
            item['productId']?.toString() ?? item['id']?.toString() ?? '';
        final int quantityToRestore = _toInt(item['quantity']);
        final List<dynamic> consumedBatches =
            (item['consumedBatches'] as List?) ?? const [];

        if (productId.isEmpty || quantityToRestore <= 0) continue;
        if (!productStockState.containsKey(productId)) continue;

        final List batches = productBatchesState[productId]!;

        if (consumedBatches.isNotEmpty) {
          for (final cb in consumedBatches) {
            if (cb is! Map) continue;
            final cbMap = _JsonMap.from(cb);
            final int cbQty = _toInt(cbMap['quantity']);
            if (cbQty <= 0) continue;

            batches.add({
              'batchId':
              'customer_cancel_${cbMap['batchId'] ?? DateTime.now().millisecondsSinceEpoch}',
              'quantity': cbQty,
              'costPrice': _toDouble(cbMap['costPrice']),
              'supplierName':
              cbMap['supplierName'] ?? cbMap['supplier'] ?? 'غير معروف',
              'supplier':
              cbMap['supplier'] ?? cbMap['supplierName'] ?? 'غير معروف',
              'supplierId': cbMap['supplierId'] ?? '',
              'dateAdded': Timestamp.now(),
            });
          }
        } else {
          final double totalCost = _toDouble(item['totalCost']);
          final double unitCostPrice =
          quantityToRestore > 0 ? (totalCost / quantityToRestore) : 0.0;

          batches.add({
            'batchId':
            'customer_cancel_fallback_${DateTime.now().millisecondsSinceEpoch}',
            'quantity': quantityToRestore,
            'costPrice': unitCostPrice,
            'supplierName': 'غير معروف',
            'supplier': 'غير معروف',
            'supplierId': '',
            'dateAdded': Timestamp.now(),
          });
        }

        productStockState[productId] =
            productStockState[productId]! + quantityToRestore;
      }

      for (final productId in productStockState.keys) {
        final int newStockQty = productStockState[productId]!;
        transaction.update(_firestore.collection('products').doc(productId), {
          'batches': productBatchesState[productId] ?? const [],
          'stockQuantity': newStockQty,
          'inStock': newStockQty > 0,
        });
      }

      transaction.update(orderRef, {'status': 'Cancelled'});
    });
  }

  Future<void> requestReturn(OrderModel order) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw Exception('يجب تسجيل الدخول لتقديم طلب المرتجع');

    final orderRef = _firestore.collection('orders').doc(order.id);
    final odRef = _firestore.collection('on_demand_orders').doc(order.id);
    final returnRef = _firestore.collection('return_requests').doc();

    await _firestore.runTransaction((transaction) async {
      DocumentSnapshot orderSnap = await transaction.get(orderRef);
      bool isOnDemandOrder = false;

      if (!orderSnap.exists) {
        orderSnap = await transaction.get(odRef);
        if (!orderSnap.exists) throw Exception('الطلب غير موجود');
        isOnDemandOrder = true;
      }

      final orderData = _JsonMap.from(
        (orderSnap.data() as Map?) ?? const {},
      );

      if (orderData['userId']?.toString() != userId) {
        throw Exception('لا تملك صلاحية تعديل هذا الطلب');
      }

      final String currentStatus = (orderData['status'] ?? '').toString();
      if (currentStatus.toLowerCase() != 'delivered') {
        throw Exception('لا يمكن طلب مرتجع إلا للطلبات التي تم تسليمها');
      }

      final double serverTotalRefund = isOnDemandOrder
          ? (_toDouble(orderData['totalSellingAmount']) +
          _toDouble(orderData['extraSplitShippingFee']))
          : _toDouble(
        orderData['totalPrice'] ??
            orderData['totalAmount'] ??
            order.totalPrice,
      );

      final returnData = {
        'returnId': returnRef.id,
        'orderId': order.id,
        'orderNumber': orderData['orderNumber'] ?? order.orderNumber,
        'orderSource': isOnDemandOrder ? 'on_demand' : 'stock',
        'userId': userId,
        'requestDate': Timestamp.now(),
        'status': 'Pending Approval',
        'totalRefund': serverTotalRefund,
        'isPartial': false,
        'originalOrderData': orderData,
      };

      transaction.set(returnRef, returnData);
      if (isOnDemandOrder) {
        transaction.update(odRef, {
          'returnRequested': true,
          'isPartialReturnRequested': false,
          'updatedAt': Timestamp.now(),
        });
      } else {
        transaction.update(orderRef, {'status': 'Return Requested'});
      }
    });
  }

  Future<void> requestPartialReturn(
      OrderModel order,
      Map<String, int> returnQuantities,
      ) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw Exception('يجب تسجيل الدخول');

    final Map<String, int> requestedQtyMap = {};
    for (final entry in returnQuantities.entries) {
      if (entry.value < 0) {
        throw Exception('الكمية المطلوبة للإرجاع غير صالحة');
      }
      if (entry.value > 0) {
        requestedQtyMap[entry.key] = entry.value;
      }
    }

    if (requestedQtyMap.isEmpty) {
      throw Exception('لم تحدد منتجات للإرجاع');
    }

    final Map<String, dynamic> localItemsById = {};
    for (final item in order.items) {
      localItemsById[item.productId] = item;
    }

    final orderRef = _firestore.collection('orders').doc(order.id);
    final odRef = _firestore.collection('on_demand_orders').doc(order.id);
    final returnRef = _firestore.collection('return_requests').doc();

    await _firestore.runTransaction((transaction) async {
      DocumentSnapshot orderSnap = await transaction.get(orderRef);
      bool isOnDemandOrder = false;

      if (!orderSnap.exists) {
        orderSnap = await transaction.get(odRef);
        if (!orderSnap.exists) throw Exception('الطلب غير موجود');
        isOnDemandOrder = true;
      }

      final orderData = _JsonMap.from(
        (orderSnap.data() as Map?) ?? const {},
      );

      if (orderData['userId']?.toString() != userId) {
        throw Exception('لا تملك صلاحية تعديل هذا الطلب');
      }

      final String currentStatus =
      (orderData['status'] ?? '').toString().toLowerCase();
      if (currentStatus != 'delivered' &&
          currentStatus != 'partially returned') {
        throw Exception('الطلب ليس في حالة تسمح بتقديم طلب مرتجع جزئي');
      }

      final List<dynamic> rawOrderItems =
      (orderData['items'] ?? orderData['cartItems'] ?? const []) as List;

      final Map<String, int> remainingByProduct = {};
      final Map<String, Map> itemMetaByProduct = {};

      for (final rawItem in rawOrderItems) {
        if (rawItem is! Map) continue;
        final itemMap = _JsonMap.from(rawItem);
        final String productId =
            itemMap['productId']?.toString() ?? itemMap['id']?.toString() ?? '';
        if (productId.isEmpty) continue;

        final int orderedQty = _toInt(itemMap['quantity']);
        final int alreadyReturned = _toInt(itemMap['returnedQuantity']);
        final int remaining = orderedQty - alreadyReturned;

        remainingByProduct[productId] = (remainingByProduct[productId] ?? 0) +
            (remaining > 0 ? remaining : 0);

        itemMetaByProduct.putIfAbsent(productId, () {
          final double unitPrice = _toDouble(
            itemMap['unitSellingPrice'] ??
                itemMap['unitPrice'] ??
                itemMap['price'],
          );
          double unitCost = _toDouble(
            itemMap['unitWholesaleCost'] ?? itemMap['costPrice'],
          );
          if (unitCost == 0.0 && orderedQty > 0) {
            unitCost = _toDouble(itemMap['totalCost']) / orderedQty;
          }
          return {
            'name': (itemMap['productName'] ?? itemMap['name'] ?? '').toString(),
            'unitPrice': unitPrice,
            'costPrice': unitCost,
          };
        });
      }

      double partialTotal = 0.0;
      final List<dynamic> returnItems = [];

      for (final entry in requestedQtyMap.entries) {
        final String productId = entry.key;
        final int qty = entry.value;

        if (!remainingByProduct.containsKey(productId)) {
          throw Exception('أحد المنتجات المحددة غير موجود في هذا الطلب');
        }

        final int remaining = remainingByProduct[productId] ?? 0;
        if (qty > remaining) {
          throw Exception('الكمية المطلوبة تتجاوز الكمية المتبقية للإرجاع');
        }

        final Map? serverMeta = itemMetaByProduct[productId];
        final dynamic localItem = localItemsById[productId];

        final double unitPrice = serverMeta != null
            ? _toDouble(serverMeta['unitPrice'])
            : (localItem != null ? _toDouble(localItem.unitPrice) : 0.0);
        final double costPrice =
        serverMeta != null && _toDouble(serverMeta['costPrice']) > 0
            ? _toDouble(serverMeta['costPrice'])
            : (localItem != null ? _toDouble(localItem.costPrice) : 0.0);
        final String name = (serverMeta?['name']?.toString().isNotEmpty == true)
            ? serverMeta!['name'].toString()
            : (localItem?.name?.toString() ?? '');

        partialTotal += (unitPrice * qty);

        returnItems.add({
          'productId': productId,
          'name': name,
          'unitPrice': unitPrice,
          'costPrice': costPrice,
          'returnQuantity': qty,
        });
      }

      if (returnItems.isEmpty) {
        throw Exception('لم تحدد منتجات للإرجاع');
      }

      final returnData = {
        'returnId': returnRef.id,
        'orderId': order.id,
        'orderNumber': orderData['orderNumber'] ?? order.orderNumber,
        'orderSource': isOnDemandOrder ? 'on_demand' : 'stock',
        'userId': userId,
        'requestDate': Timestamp.now(),
        'status': 'Pending Approval',
        'totalRefund': partialTotal,
        'isPartial': true,
        'returnedItems': returnItems,
        'originalOrderData': orderData,
      };

      transaction.set(returnRef, returnData);
      if (isOnDemandOrder) {
        transaction.update(odRef, {
          'returnRequested': true,
          'isPartialReturnRequested': true,
          'updatedAt': Timestamp.now(),
        });
      } else {
        transaction.update(orderRef, {'status': 'Partial Return Requested'});
      }
    });
  }
}