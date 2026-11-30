import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../admin/data/repos/admin_repo.dart';
import '../../invoices/data/models/invoice_model.dart';
import '../../invoices/data/repos/invoice_repo.dart';
import '../../profile/data/models/order_model.dart';
import '../data/repos/admin_orders_repo.dart';
import 'admin_orders_state.dart';

typedef OrderList = List<OrderModel>;

class AdminOrdersCubit extends Cubit<AdminOrdersState> {
  final AdminOrdersRepo _ordersRepo;
  final AdminRepo _adminRepo;

  StreamSubscription<OrderList>? _ordersSubscription;

  AdminOrdersCubit(
      this._ordersRepo,
      this._adminRepo, [
        InvoiceRepo? invoiceRepo,
      ]) : super(AdminOrdersInitial());

  // جلب الطلبات لحظياً عبر Stream
  void fetchAllOrders() {
    if (!isClosed) emit(AdminOrdersLoading());

    _ordersSubscription?.cancel();

    _ordersSubscription = _ordersRepo.getAllOrdersStream().listen(
          (orders) {
        final OrderList sortedOrders = List<OrderModel>.from(orders)
          ..sort((a, b) => b.date.compareTo(a.date));
        if (!isClosed) emit(AdminOrdersLoaded(sortedOrders));
      },
      onError: (error) {
        if (!isClosed) emit(AdminOrdersError(error.toString()));
      },
    );
  }

  Future<void> updateStatus(OrderModel order, String newStatus) async {
    try {
      if (newStatus.toLowerCase() == 'cancelled') {
        await _adminRepo.updateOrderStatusAndRestoreStock(
          orderId: order.id,
          newStatus: newStatus,
        );
      } else {
        await _ordersRepo.updateOrderStatus(order.id, newStatus);

        if (newStatus == 'Delivered') {
          await _generateAndSaveInvoiceForDeliveredOrder(order);
          await _creditCashbackOnDelivery(order.id);
        }
      }

      if (!isClosed) emit(AdminOrderStatusUpdated());
    } catch (e) {
      if (!isClosed) emit(AdminOrdersError(e.toString()));
    }
  }

  Future<void> _generateAndSaveInvoiceForDeliveredOrder(OrderModel order) async {
    try {
      final List<InvoiceItemModel> invoiceItems = order.items
          .map(
            (item) => InvoiceItemModel(
          productId: item.productId,
          productName: item.name,
          unitPrice: item.unitPrice,
          quantity: item.quantity,
        ),
      )
          .toList();

      final String datePrefix =
          '${order.date.year.toString().substring(2)}'
          '${order.date.month.toString().padLeft(2, '0')}'
          '${order.date.day.toString().padLeft(2, '0')}';
      final String displayOrderNumber = order.orderNumber > 0
          ? 'ORD-$datePrefix-${order.orderNumber}'
          : 'ORD-${order.id.substring(0, order.id.length > 6 ? 6 : order.id.length).toUpperCase()}';

      final invoice = InvoiceModel(
        id: 'INV-${order.id}',
        invoiceNumber: displayOrderNumber,
        orderId: order.id,
        partnerId: order.userId,
        partnerName: order.phone,
        type: 'sale',
        items: invoiceItems,
        subtotal: order.subtotal,
        discountAmount: order.discountAmount,
        totalAmount: order.totalPrice,
        date: DateTime.now(),
        status: 'paid',
      );

      debugPrint(
        'تم تجهيز بيانات الفاتورة بنجاح: ${invoice.invoiceNumber} (في انتظار ربطها بخدمة المبيعات الجديدة)',
      );
    } catch (e) {
      debugPrint('Error generating auto-invoice: $e');
    }
  }

  Future<void> _creditCashbackOnDelivery(String orderId) async {
    try {
      final firestore = FirebaseFirestore.instance;
      final orderRef = firestore.collection('orders').doc(orderId);

      await firestore.runTransaction((tx) async {
        final freshOrder = await tx.get(orderRef);
        final data = freshOrder.data();
        if (!freshOrder.exists || data == null) return;

        final bool alreadyCredited = data['cashbackCredited'] == true;
        final double earnedCashback =
            double.tryParse((data['earnedCashback'] ?? 0).toString()) ?? 0.0;
        final String userId = (data['userId'] ?? '').toString().trim();

        if (alreadyCredited ||
            earnedCashback <= 0 ||
            userId.isEmpty ||
            userId == 'guest') {
          return;
        }

        final userRef = firestore.collection('users').doc(userId);
        tx.set(
          userRef,
          {'cashbackBalance': FieldValue.increment(earnedCashback)},
          SetOptions(merge: true),
        );

        tx.update(orderRef, {
          'cashbackCredited': true,
          'cashbackCreditedAt': FieldValue.serverTimestamp(),
        });
      });
    } catch (e) {
      debugPrint('Error crediting cashback on delivery: $e');
    }
  }

  @override
  Future<void> close() {
    _ordersSubscription?.cancel();
    return super.close();
  }
}