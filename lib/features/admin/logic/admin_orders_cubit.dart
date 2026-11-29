import 'dart:async'; // 👈 التعديل: ضروري عشان الـ StreamSubscription
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../admin/data/repos/admin_repo.dart';
import '../data/repos/admin_orders_repo.dart';
import 'admin_orders_state.dart';

// استيراد موديل الطلبات
import '../../profile/data/models/order_model.dart';
// استيراد موديل وريبو الفواتير
import '../../invoices/data/models/invoice_model.dart';
import '../../invoices/data/repos/invoice_repo.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class AdminOrdersCubit extends Cubit<AdminOrdersState> {
  final AdminOrdersRepo _ordersRepo;
  final AdminRepo _adminRepo;
  final InvoiceRepo _invoiceRepo;

  // 👈 التعديل: إنشاء متغير لحفظ قناة الاتصال المفتوحة (Stream)
  StreamSubscription<List<OrderModel>>? _ordersSubscription;

  AdminOrdersCubit(
      this._ordersRepo,
      this._adminRepo,
      this._invoiceRepo,
      ) : super(AdminOrdersInitial());

  // 👈 التعديل: تحويل الدالة لتقرأ من الـ Stream لحظياً
  void fetchAllOrders() {
    emit(AdminOrdersLoading());

    // إغلاق أي اتصال قديم قبل فتح اتصال جديد
    _ordersSubscription?.cancel();

    // الاستماع اللحظي للبيانات
    _ordersSubscription = _ordersRepo.getAllOrdersStream().listen(
          (orders) {
        // ترتيب الطلبات بحيث يظهر الأحدث في أعلى القائمة دائماً
        orders.sort((a, b) => b.date.compareTo(a.date));
        emit(AdminOrdersLoaded(orders));
      },
      onError: (error) {
        emit(AdminOrdersError(error.toString()));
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

      // 👈 التعديل: تم حذف fetchAllOrders() اليدوية من هنا
      // لأن الـ Stream هيحس بالتغيير لوحده ويحدث الشاشة فوراً
      emit(AdminOrderStatusUpdated());

    } catch (e) {
      emit(AdminOrdersError(e.toString()));
    }
  }

  Future<void> _generateAndSaveInvoiceForDeliveredOrder(OrderModel order) async {
    try {
      final List<InvoiceItemModel> invoiceItems = order.items.map((item) => InvoiceItemModel(
        productId: item.productId ?? '',
        productName: item.name,
        unitPrice: item.unitPrice,
        quantity: item.quantity,
      )).toList();

      final String datePrefix = '${order.date.year.toString().substring(2)}${order.date.month.toString().padLeft(2, '0')}${order.date.day.toString().padLeft(2, '0')}';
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

      // ⚠ التعديل هنا: تم إيقاف دالة الحفظ القديمة التي تم حذفها
      // سيتم ربط هذا الجزء لاحقاً بخدمة (CheckoutRepo) لتطبيق الـ FIFO في المبيعات!
      // await _invoiceRepo.createInvoiceAndSyncStock(invoice);

      print('تم تجهيز بيانات الفاتورة بنجاح: ${invoice.invoiceNumber} (في انتظار ربطها بخدمة المبيعات الجديدة)');

    } catch (e) {
      print('Error generating auto-invoice: $e');
    }
  }

  // 👈 التعديل: دالة ضرورية جداً لقفل الـ Stream عند الخروج من الشاشة
  @override
  Future<void> close() {
    _ordersSubscription?.cancel();
    return super.close();
  }
}
Future<void> _creditCashbackOnDelivery(String orderId) async {
  try {
    final firestore = FirebaseFirestore.instance;
    final orderRef = firestore.collection('orders').doc(orderId);
    final orderSnap = await orderRef.get();
    if (!orderSnap.exists || orderSnap.data() == null) return;

    final data = orderSnap.data()!;
    final bool alreadyCredited = data['cashbackCredited'] == true;
    final double earnedCashback = double.tryParse((data['earnedCashback'] ?? 0).toString()) ?? 0.0;
    final String userId = (data['userId'] ?? '').toString().trim();

    if (!alreadyCredited && earnedCashback > 0 && userId.isNotEmpty && userId != 'guest') {
      await firestore.runTransaction((tx) async {
        final freshOrder = await tx.get(orderRef);
        if (freshOrder.data()?['cashbackCredited'] == true) return;

        final userRef = firestore.collection('users').doc(userId);
        tx.set(userRef, {
          'cashbackBalance': FieldValue.increment(earnedCashback),
        }, SetOptions(merge: true));

        tx.update(orderRef, {
          'cashbackCredited': true,
          'cashbackCreditedAt': FieldValue.serverTimestamp(),
        });
      });
    }
  } catch (_) {}
}