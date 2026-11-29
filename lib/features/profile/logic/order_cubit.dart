import 'dart:async'; // 👈 التعديل: استيراد مكتبة الـ Stream
import 'package:flutter_bloc/flutter_bloc.dart';
import '../data/repos/order_repo.dart';
import '../data/models/order_model.dart';
import 'order_state.dart';

class OrderCubit extends Cubit<OrderState> {
  final OrderRepo _orderRepo;

  // 👈 التعديل: متغير لحفظ اتصال الـ Stream الخاص بالعميل
  StreamSubscription<List<OrderModel>>? _ordersSubscription;

  OrderCubit(this._orderRepo) : super(OrderInitial());

  // 👈 التعديل: دالة جلب الطلبات أصبحت لحظية وتقرأ من الـ Stream
  void fetchOrders() {
    emit(OrderLoading());

    // إغلاق أي اتصال قديم لضمان عدم تكرار البيانات
    _ordersSubscription?.cancel();

    try {
      _ordersSubscription = _orderRepo.getUserOrdersStream().listen(
            (orders) {
          emit(OrderLoaded(orders));
        },
        onError: (error) {
          emit(OrderError(error.toString()));
        },
      );
    } catch (e) {
      emit(OrderError(e.toString()));
    }
  }

  Future<void> cancelOrder(String orderId) async {
    try {
      // تم حذف emit(OrderLoading()) و fetchOrders() من هنا
      // لأن الداتابيز أول ما تتغير، الـ Stream هيحدث الـ UI فوراً
      await _orderRepo.cancelOrder(orderId);
    } catch (e) {
      emit(OrderError(e.toString()));
    }
  }

  Future<void> requestReturn(OrderModel order) async {
    try {
      await _orderRepo.requestReturn(order);
    } catch (e) {
      emit(OrderError(e.toString()));
    }
  }

  Future<void> requestPartialReturn(OrderModel order, Map<String, int> returnQuantities) async {
    try {
      await _orderRepo.requestPartialReturn(order, returnQuantities);
    } catch (e) {
      emit(OrderError(e.toString()));
    }
  }

  // 👈 التعديل: إغلاق الـ Stream عند غلق التطبيق
  @override
  Future<void> close() {
    _ordersSubscription?.cancel();
    return super.close();
  }
}