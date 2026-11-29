import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/order_model.dart';

class OrderRepo {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // 1. الدالة القديمة (Future)
  Future<List<OrderModel>> getUserOrders() async {
    try {
      final userId = _auth.currentUser?.uid;

      if (userId == null) {
        throw Exception('يجب تسجيل الدخول لعرض الطلبات');
      }

      final snapshot = await _firestore
          .collection('orders')
          .where('userId', isEqualTo: userId)
          .get();

      List<OrderModel> orders = snapshot.docs
          .map((doc) => OrderModel.fromJson(doc.data(), doc.id))
          .toList();

      orders.sort((a, b) => b.orderDate.compareTo(a.orderDate));

      return orders;
    } catch (e) {
      throw Exception('فشل جلب طلبات المستخدم: $e');
    }
  }

  // 🌟 2. الدالة الجديدة (Stream) للتحديث اللحظي للعميل
  Stream<List<OrderModel>> getUserOrdersStream() {
    final userId = _auth.currentUser?.uid;
    if (userId == null) {
      throw Exception('يجب تسجيل الدخول لعرض الطلبات');
    }

    return _firestore
        .collection('orders')
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((snapshot) {
      List<OrderModel> orders = snapshot.docs
          .map((doc) => OrderModel.fromJson(doc.data(), doc.id))
          .toList();

      // ترتيب من الأحدث للأقدم
      orders.sort((a, b) => b.orderDate.compareTo(a.orderDate));
      return orders;
    });
  }

  Future<void> cancelOrder(String orderId) async {
    final orderRef = _firestore.collection('orders').doc(orderId);

    await _firestore.runTransaction((transaction) async {
      final orderSnap = await transaction.get(orderRef);
      if (!orderSnap.exists) throw Exception('الطلب غير موجود');

      final orderData = orderSnap.data() as Map<String, dynamic>;
      final String currentStatus = orderData['status'] ?? '';

      if (currentStatus.toLowerCase() != 'pending') {
        throw Exception('عفواً، لا يمكن إلغاء الطلب في هذه المرحلة');
      }

      final List<dynamic> items = orderData['items'] ?? orderData['cartItems'] ?? [];
      Map<String, DocumentSnapshot> productSnaps = {};

      for (var item in items) {
        final String productId = item['productId'] ?? item['id'] ?? '';
        if (productId.isEmpty) continue;
        final productRef = _firestore.collection('products').doc(productId);
        productSnaps[productId] = await transaction.get(productRef);
      }

      for (var item in items) {
        final String productId = item['productId'] ?? item['id'] ?? '';
        final int quantityToRestore = item['quantity'] ?? 0;
        final List<dynamic> consumedBatches = item['consumedBatches'] ?? [];

        if (productId.isEmpty || quantityToRestore <= 0) continue;

        final productRef = _firestore.collection('products').doc(productId);
        final productSnap = productSnaps[productId];

        if (productSnap != null && productSnap.exists) {
          final productData = productSnap.data() as Map<String, dynamic>;
          List<dynamic> batches = productData['batches'] ?? [];

          if (consumedBatches.isNotEmpty) {
            for (var cb in consumedBatches) {
              batches.add({
                'batchId': 'customer_cancel_${cb['batchId'] ?? DateTime.now().millisecondsSinceEpoch}',
                'quantity': cb['quantity'],
                'costPrice': cb['costPrice'],
                'dateAdded': Timestamp.now(),
              });
            }
          } else {
            final double totalCost = (item['totalCost'] ?? 0.0).toDouble();
            final double unitCostPrice = quantityToRestore > 0 ? (totalCost / quantityToRestore) : 0.0;

            batches.add({
              'batchId': 'customer_cancel_fallback_${DateTime.now().millisecondsSinceEpoch}',
              'quantity': quantityToRestore,
              'costPrice': unitCostPrice,
              'dateAdded': Timestamp.now(),
            });
          }

          int currentStockQty = productData['stockQuantity'] ?? 0;
          int newStockQty = currentStockQty + quantityToRestore;

          transaction.update(productRef, {
            'batches': batches,
            'stockQuantity': newStockQty,
            'inStock': newStockQty > 0,
          });
        }
      }

      transaction.update(orderRef, {'status': 'Cancelled'});
    });
  }

  Future<void> requestReturn(OrderModel order) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw Exception('يجب تسجيل الدخول لتقديم طلب المرتجع');

    final orderRef = _firestore.collection('orders').doc(order.id);
    final returnRef = _firestore.collection('return_requests').doc();

    await _firestore.runTransaction((transaction) async {
      final orderSnap = await transaction.get(orderRef);
      if (!orderSnap.exists) throw Exception('الطلب غير موجود');

      final orderData = orderSnap.data() as Map<String, dynamic>;
      final String currentStatus = orderData['status'] ?? '';

      if (currentStatus.toLowerCase() != 'delivered') {
        throw Exception('لا يمكن طلب مرتجع إلا للطلبات التي تم تسليمها');
      }

      final returnData = {
        'returnId': returnRef.id,
        'orderId': order.id,
        'orderNumber': order.orderNumber,
        'userId': userId,
        'requestDate': Timestamp.now(),
        'status': 'Pending Approval',
        'totalRefund': order.totalPrice,
        'originalOrderData': orderData,
      };

      transaction.set(returnRef, returnData);
      transaction.update(orderRef, {'status': 'Return Requested'});
    });
  }

  Future<void> requestPartialReturn(OrderModel order, Map<String, int> returnQuantities) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) throw Exception('يجب تسجيل الدخول');

    double partialTotal = 0.0;
    List returnItems = [];

    for (var item in order.items) {
      final String id = item.productId;
      if (returnQuantities.containsKey(id)) {
        final int qty = returnQuantities[id]!;
        if (qty > 0) {

          partialTotal = partialTotal + (item.unitPrice * qty);

          returnItems.add({
            'productId': id,
            'name': item.name,
            'unitPrice': item.unitPrice,
            'costPrice': item.costPrice,
            'returnQuantity': qty,
          });
        }
      }
    }

    if (returnItems.isEmpty) throw Exception('لم تحدد منتجات للإرجاع');

    final orderRef = _firestore.collection('orders').doc(order.id);
    final returnRef = _firestore.collection('return_requests').doc();

    await _firestore.runTransaction((transaction) async {
      final orderSnap = await transaction.get(orderRef);
      if (!orderSnap.exists) throw Exception('الطلب غير موجود');

      final orderData = orderSnap.data() as Map<String, dynamic>;
      final String currentStatus = orderData['status'] ?? '';

      if (currentStatus.toLowerCase() != 'delivered' && currentStatus.toLowerCase() != 'partial return requested') {
        throw Exception('الطلب ليس في حالة التسليم');
      }

      final returnData = {
        'returnId': returnRef.id,
        'orderId': order.id,
        'orderNumber': order.orderNumber,
        'userId': userId,
        'requestDate': Timestamp.now(),
        'status': 'Pending Approval',
        'totalRefund': partialTotal,
        'isPartial': true,
        'returnedItems': returnItems,
        'originalOrderData': orderData,
      };

      transaction.set(returnRef, returnData);
      transaction.update(orderRef, {'status': 'Partial Return Requested'});
    });
  }
}