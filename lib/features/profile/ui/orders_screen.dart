import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/localization/locale_cubit.dart';
import '../logic/order_cubit.dart';
import '../logic/order_state.dart';
import '../data/models/order_model.dart';

class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key});

  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = const Color(0xFFFF9F0A);

  String _safeOnDemandCustomerMessage(String rawStatus, bool isArabic) {
    final s = rawStatus.trim();
    if (s == 'supplierConfirmed' ||
        s == 'runnerAssigned' ||
        s == 'pickedUpFromSupplier' ||
        s == 'qcVerified') {
      return isArabic
          ? 'تم تأكيد طلب التوريد وجاري الفحص والتغليف'
          : 'On-demand order confirmed — quality check & packaging';
    }
    if (s == 'shipped') {
      return isArabic
          ? 'تم تسليم طلب التوريد لشركة الشحن وفي الطريق إليك'
          : 'On-demand order shipped and on the way';
    }
    if (s == 'delivered') {
      return isArabic
          ? 'تم تسليم طلب التوريد بنجاح'
          : 'On-demand order delivered';
    }
    return isArabic
        ? 'تم استلام طلب التوريد — جاري المراجعة والتأكيد من المستودع'
        : 'Order received — verifying warehouse availability';
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          title: Text(
            context.tr('سجل الطلبات', 'Order History'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontFamily: 'Cairo',
              fontSize: 18,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
          automaticallyImplyLeading: false,
          actions: const [],
        ),
        body: BlocConsumer<OrderCubit, OrderState>(
          listener: (context, state) {
            if (state is OrderError) {
              final bool ar = context.isArabicRead;
              showDialog(
                context: context,
                builder: (context) => Directionality(
                  textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
                  child: AlertDialog(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    title: Row(
                      children: [
                        const Icon(Icons.error_outline, color: Colors.redAccent),
                        const SizedBox(width: 8),
                        Text(
                          ar ? 'تنبيه' : 'Alert',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                          ),
                        ),
                      ],
                    ),
                    content: Text(
                      state.error,
                      style: const TextStyle(fontFamily: 'Cairo', height: 1.5),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(
                          ar ? 'حسناً' : 'OK',
                          style: TextStyle(
                            color: primaryNavy,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }
          },
          builder: (context, state) {
            if (state is OrderLoading) {
              return Center(
                child: CircularProgressIndicator(color: brandOrange),
              );
            }

            if (state is OrderLoaded) {
              final orders = state.orders;
              if (orders.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.inbox_rounded,
                        size: 80,
                        color: Colors.grey.shade300,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        context.tr('لا توجد طلبات حتى الآن', 'No orders yet'),
                        style: TextStyle(
                          fontSize: 18,
                          color: Colors.grey.shade600,
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                );
              }

              return ListView.builder(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: orders.length,
                itemBuilder: (context, index) {
                  final order = orders[index];

                  final String datePrefix =
                      '${order.date.year.toString().substring(2)}${order.date.month.toString().padLeft(2, '0')}${order.date.day.toString().padLeft(2, '0')}';
                  final String displayOrderNumber = order.orderNumber > 0
                      ? 'ORD-[$datePrefix]-${order.orderNumber}'
                      : 'ORD-${order.id.substring(0, 6).toUpperCase()}';

                  String productsSummary = '';
                  if (order.items.isNotEmpty) {
                    if (order.items.length == 1) {
                      productsSummary = order.items.first.name;
                    } else {
                      final int othersCount = order.items.length - 1;
                      productsSummary = isArabic
                          ? '${order.items.first.name} + ${context.fmtNum(othersCount)} منتج آخر'
                          : '${order.items.first.name} + $othersCount more ${othersCount == 1 ? 'item' : 'items'}';
                    }
                  } else {
                    productsSummary = context.tr(
                      'منتجات غير محددة',
                      'Unspecified items',
                    );
                  }

                  final int remainingReturnDays =
                  _getRemainingReturnDays(order.date, maxDays: 14);
                  final String formattedDate =
                      '${order.date.day.toString().padLeft(2, '0')}/${order.date.month.toString().padLeft(2, '0')}/${order.date.year}';

                  return Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: brandOrange, width: 1.2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _buildStatusBadge(order.status, isArabic),
                              Text(
                                displayOrderNumber,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                  color: primaryNavy,
                                  fontFamily: 'Cairo',
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ],
                          ),

                          FutureBuilder<DocumentSnapshot>(
                            future: FirebaseFirestore.instance
                                .collection('orders')
                                .doc(order.id)
                                .get(),
                            builder: (context, snap) {
                              if (!snap.hasData ||
                                  !snap.data!.exists ||
                                  snap.data!.data() == null) {
                                return const SizedBox.shrink();
                              }
                              final data = Map<String, dynamic>.from(
                                snap.data!.data() as Map,
                              );
                              final String companionCode =
                              (data['linkedOnDemandOrderCode'] ?? '')
                                  .toString()
                                  .trim();
                              final String companionId =
                              (data['linkedOnDemandOrderId'] ?? '')
                                  .toString()
                                  .trim();
                              final bool combineShip =
                                  data['combineWithOnDemandShipment'] != false;

                              if (companionCode.isEmpty &&
                                  companionId.isEmpty) {
                                return const SizedBox.shrink();
                              }

                              return FutureBuilder<DocumentSnapshot>(
                                future: companionId.isNotEmpty
                                    ? FirebaseFirestore.instance
                                    .collection('on_demand_orders')
                                    .doc(companionId)
                                    .get()
                                    : null,
                                builder: (context, odSnap) {
                                  Map<String, dynamic>? odData;
                                  if (odSnap.hasData &&
                                      odSnap.data!.exists &&
                                      odSnap.data!.data() != null) {
                                    odData = Map<String, dynamic>.from(
                                      odSnap.data!.data() as Map,
                                    );
                                  }
                                  final String odStatus =
                                  (odData?['status'] ?? '').toString();
                                  final String batchSlot =
                                  (odData?['scheduledBatchSlot'] ?? '')
                                      .toString()
                                      .trim();

                                  return Container(
                                    margin: const EdgeInsets.only(top: 12),
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFF8EE),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color:
                                        brandOrange.withValues(alpha: 0.55),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Icon(
                                              Icons.schedule_send_rounded,
                                              size: 16,
                                              color: brandOrange,
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                isArabic
                                                    ? 'طلب توريد مرافق ($companionCode) • ${combineShip ? 'شحنة مجمّعة' : 'شحنة مستقلة'}'
                                                    : 'Companion order ($companionCode) • ${combineShip ? 'Combined' : 'Separate'}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                  color: primaryNavy,
                                                  fontFamily: 'Cairo',
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          _safeOnDemandCustomerMessage(
                                            odStatus,
                                            isArabic,
                                          ),
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: Colors.black87,
                                            fontFamily: 'Cairo',
                                          ),
                                        ),
                                        if (batchSlot.isNotEmpty &&
                                            odStatus == 'pending') ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            isArabic
                                                ? 'أقرب جولة تأكيد: $batchSlot'
                                                : 'Next confirmation round: $batchSlot',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.orange.shade800,
                                              fontFamily: 'Cairo',
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                },
                              );
                            },
                          ),

                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Divider(
                              height: 1,
                              thickness: 1,
                              color: Color(0xFFEEEEEE),
                            ),
                          ),

                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8F9FA),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.tr(
                                    'المنتجات المطلوبة:',
                                    'Ordered Items:',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: Colors.black54,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.shopping_bag_outlined,
                                      size: 18,
                                      color: brandOrange,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        productsSummary,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          color: Colors.black87,
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Divider(
                              height: 1,
                              thickness: 1,
                              color: Color(0xFFEEEEEE),
                            ),
                          ),

                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              RichText(
                                text: TextSpan(
                                  style: const TextStyle(fontFamily: 'Cairo'),
                                  children: [
                                    TextSpan(
                                      text: context.tr('الإجمالي: ', 'Total: '),
                                      style: const TextStyle(
                                        color: Colors.black54,
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    TextSpan(
                                      text:
                                      '${context.fmtNum(order.totalPrice.toStringAsFixed(2))} ${context.currency}',
                                      style: TextStyle(
                                        color: brandOrange,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Directionality(
                                textDirection: TextDirection.rtl,
                                child: Text(
                                  context.fmtNum(formattedDate),
                                  style: const TextStyle(
                                    color: Colors.black87,
                                    fontSize: 14,
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 24),

                          _buildOrderTracker(order.status, isArabic),

                          if (order.status.toLowerCase() == 'pending') ...[
                            const SizedBox(height: 20),
                            SizedBox(
                              width: double.infinity,
                              child: TextButton.icon(
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  _showCancelConfirmation(context, order.id);
                                },
                                icon: const Icon(
                                  Icons.cancel_outlined,
                                  color: Colors.redAccent,
                                  size: 20,
                                ),
                                label: Text(
                                  context.tr('إلغاء الطلب', 'Cancel Order'),
                                  style: const TextStyle(
                                    color: Colors.redAccent,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'Cairo',
                                    fontSize: 14,
                                  ),
                                ),
                                style: TextButton.styleFrom(
                                  padding:
                                  const EdgeInsets.symmetric(vertical: 10),
                                  backgroundColor:
                                  Colors.red.withValues(alpha: 0.05),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                            ),
                          ],

                          if ((order.status.toLowerCase() == 'delivered' ||
                              order.status.toLowerCase() ==
                                  'partial return requested') &&
                              remainingReturnDays >= 0) ...[
                            const SizedBox(height: 20),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  _showPartialReturnBottomSheet(context, order);
                                },
                                icon: const Icon(
                                  Icons.assignment_return_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                                label: Text(
                                  remainingReturnDays == 0
                                      ? context.tr(
                                    'طلب إرجاع منتجات (اليوم الأخير)',
                                    'Request Return (Last Day)',
                                  )
                                      : (isArabic
                                      ? 'طلب إرجاع منتجات (متبقي ${context.fmtNum(remainingReturnDays)} يوم)'
                                      : 'Request Return ($remainingReturnDays ${remainingReturnDays == 1 ? 'day' : 'days'} left)'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'Cairo',
                                    fontSize: 14,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  padding:
                                  const EdgeInsets.symmetric(vertical: 10),
                                  backgroundColor: brandOrange,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              );
            }
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String status, bool isArabic) {
    Color bgColor;
    Color textColor;
    String text;

    switch (status.toLowerCase()) {
      case 'pending':
        bgColor = brandOrange.withValues(alpha: 0.15);
        textColor = brandOrange;
        text = isArabic ? 'قيد الانتظار' : 'Pending';
        break;
      case 'processing':
        bgColor = Colors.blue.withValues(alpha: 0.15);
        textColor = Colors.blue;
        text = isArabic ? 'جاري التجهيز' : 'Processing';
        break;
      case 'waybill':
        bgColor = Colors.indigo.withValues(alpha: 0.15);
        textColor = Colors.indigo;
        text = isArabic ? 'بوليصة الشحن' : 'Waybill';
        break;
      case 'shipped':
        bgColor = Colors.purple.withValues(alpha: 0.15);
        textColor = Colors.purple;
        text = isArabic ? 'في الطريق' : 'Shipped';
        break;
      case 'delivered':
        bgColor = Colors.green.withValues(alpha: 0.15);
        textColor = Colors.green;
        text = isArabic ? 'تم التسليم' : 'Delivered';
        break;
      case 'cancelled':
        bgColor = Colors.red.withValues(alpha: 0.15);
        textColor = Colors.red;
        text = isArabic ? 'ملغي' : 'Cancelled';
        break;
      case 'return requested':
        bgColor = Colors.orangeAccent.withValues(alpha: 0.15);
        textColor = Colors.orange.shade800;
        text = isArabic ? 'جاري الإرجاع' : 'Return Requested';
        break;
      case 'partial return requested':
        bgColor = Colors.orangeAccent.withValues(alpha: 0.15);
        textColor = Colors.orange.shade800;
        text = isArabic ? 'مرتجع جزئي' : 'Partial Return';
        break;
      case 'returned':
        bgColor = Colors.grey.withValues(alpha: 0.15);
        textColor = Colors.grey.shade800;
        text = isArabic ? 'تم الإرجاع' : 'Returned';
        break;
      default:
        bgColor = Colors.grey.withValues(alpha: 0.15);
        textColor = Colors.grey.shade700;
        text = status;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: textColor,
          fontWeight: FontWeight.bold,
          fontSize: 12,
          fontFamily: 'Cairo',
        ),
      ),
    );
  }

  void _showCancelConfirmation(BuildContext context, String orderId) {
    final bool isArabic = context.isArabicRead;

    showDialog(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.orange,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                isArabic ? 'تأكيد الإلغاء' : 'Confirm Cancellation',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Cairo',
                  fontSize: 18,
                ),
              ),
            ],
          ),
          content: Text(
            isArabic
                ? 'هل أنت متأكد من رغبتك في إلغاء هذا الطلب؟\nلا يمكن التراجع عن هذه الخطوة.'
                : 'Are you sure you want to cancel this order?\nThis action cannot be undone.',
            style: const TextStyle(fontFamily: 'Cairo', fontSize: 14, height: 1.5),
          ),
          actionsPadding: const EdgeInsets.only(
            bottom: 16,
            left: 16,
            right: 16,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                isArabic ? 'تراجع' : 'Back',
                style: const TextStyle(
                  color: Colors.grey,
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                HapticFeedback.heavyImpact();
                Navigator.pop(dialogContext);
                context.read<OrderCubit>().cancelOrder(orderId);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
              ),
              child: Text(
                isArabic ? 'نعم، إلغاء الطلب' : 'Yes, Cancel Order',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showPartialReturnBottomSheet(
      BuildContext parentContext,
      OrderModel order,
      ) {
    final bool isArabic = parentContext.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    final Map<String, int> selectedReturnQuantities = {};

    for (final item in order.items) {
      selectedReturnQuantities[item.productId] = 0;
    }

    showModalBottomSheet(
      context: parentContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (bottomSheetContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            double totalRefundEstimation = 0.0;
            int totalSelectedItems = 0;

            for (final item in order.items) {
              final qty = selectedReturnQuantities[item.productId] ?? 0;
              totalRefundEstimation =
                  totalRefundEstimation + (item.unitPrice * qty);
              totalSelectedItems = totalSelectedItems + qty;
            }

            return Directionality(
              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(24),
                    topRight: Radius.circular(24),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 12),
                    Container(
                      width: 50,
                      height: 5,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.assignment_return_rounded,
                            color: Color(0xFFFF9F0A),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            isArabic
                                ? 'تحديد منتجات للإرجاع'
                                : 'Select Items to Return',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                              color: Color(0xFF0D1B2A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: Color(0xFFEEEEEE),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(context).size.height * 0.5,
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 16,
                        ),
                        itemCount: order.items.length,
                        separatorBuilder: (context, index) => const Divider(
                          color: Color(0xFFEEEEEE),
                          height: 24,
                        ),
                        itemBuilder: (context, index) {
                          final item = order.items[index];
                          final int maxReturnable =
                              item.quantity - item.returnedQuantity;
                          final int currentSelection =
                              selectedReturnQuantities[item.productId] ?? 0;

                          return Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.name,
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${AppLanguageHelper.formatNumbers(item.unitPrice.toStringAsFixed(2), isArabic)} $currency',
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        color: Color(0xFFFF9F0A),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                    if (item.returnedQuantity > 0)
                                      Text(
                                        isArabic
                                            ? '(تم إرجاع ${AppLanguageHelper.formatNumbers(item.returnedQuantity.toString(), true)} مسبقاً)'
                                            : '(Previously returned: ${item.returnedQuantity})',
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          color: Colors.grey.shade600,
                                          fontSize: 11,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (maxReturnable > 0)
                                Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8F9FA),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: Colors.grey.shade300,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      InkWell(
                                        onTap: currentSelection < maxReturnable
                                            ? () {
                                          HapticFeedback.selectionClick();
                                          setState(
                                                () => selectedReturnQuantities[
                                            item.productId] =
                                                currentSelection + 1,
                                          );
                                        }
                                            : null,
                                        child: Padding(
                                          padding: const EdgeInsets.all(8.0),
                                          child: Icon(
                                            Icons.add,
                                            size: 20,
                                            color:
                                            currentSelection < maxReturnable
                                                ? brandOrange
                                                : Colors.grey,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        AppLanguageHelper.formatNumbers(
                                          '$currentSelection',
                                          isArabic,
                                        ),
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                        ),
                                      ),
                                      InkWell(
                                        onTap: currentSelection > 0
                                            ? () {
                                          HapticFeedback.selectionClick();
                                          setState(
                                                () => selectedReturnQuantities[
                                            item.productId] =
                                                currentSelection - 1,
                                          );
                                        }
                                            : null,
                                        child: Padding(
                                          padding: const EdgeInsets.all(8.0),
                                          child: Icon(
                                            Icons.remove,
                                            size: 20,
                                            color: currentSelection > 0
                                                ? primaryNavy
                                                : Colors.grey,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                Text(
                                  isArabic
                                      ? 'غير متاح للإرجاع'
                                      : 'Not eligible',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    color: Colors.redAccent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: Color(0xFFEEEEEE),
                    ),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            offset: const Offset(0, -4),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                isArabic
                                    ? 'إجمالي المرتجع التقريبي:'
                                    : 'Estimated Refund:',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  color: Colors.black54,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                '${AppLanguageHelper.formatNumbers(totalRefundEstimation.toStringAsFixed(2), isArabic)} $currency',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  color: Color(0xFF0D1B2A),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: totalSelectedItems > 0
                                  ? () {
                                HapticFeedback.heavyImpact();
                                Navigator.pop(bottomSheetContext);
                                parentContext
                                    .read<OrderCubit>()
                                    .requestPartialReturn(
                                  order,
                                  selectedReturnQuantities,
                                );
                                _showSuccessReturnDialog(parentContext);
                              }
                                  : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: totalSelectedItems > 0
                                    ? brandOrange
                                    : Colors.grey.shade300,
                                foregroundColor: Colors.white,
                                padding:
                                const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                elevation: 0,
                              ),
                              child: Text(
                                isArabic
                                    ? 'تأكيد طلب الإرجاع (${AppLanguageHelper.formatNumbers('$totalSelectedItems', true)})'
                                    : 'Confirm Return Request ($totalSelectedItems)',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showSuccessReturnDialog(BuildContext context) {
    final bool isArabic = context.isArabicRead;

    showDialog(
      context: context,
      builder: (successContext) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: brandOrange.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_circle_rounded,
                    color: brandOrange,
                    size: 48,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isArabic ? 'تم إرسال الطلب' : 'Request Sent',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    fontSize: 20,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  isArabic
                      ? 'تم إرسال طلب المرتجع للإدارة بنجاح، سيتم مراجعته والتواصل معك قريباً.'
                      : 'Your return request has been submitted successfully. Our team will review it and contact you soon.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    color: Colors.black87,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(successContext),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryNavy,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: Text(
                      isArabic ? 'حسناً' : 'OK',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOrderTracker(String status, bool isArabic) {
    int currentStep = 0;
    switch (status.toLowerCase()) {
      case 'pending':
        currentStep = 0;
        break;
      case 'processing':
        currentStep = 1;
        break;
      case 'waybill':
        currentStep = 2;
        break;
      case 'shipped':
        currentStep = 3;
        break;
      case 'delivered':
        currentStep = 4;
        break;
      case 'return requested':
        currentStep = 4;
        break;
      case 'partial return requested':
        currentStep = 4;
        break;
      case 'returned':
        currentStep = 4;
        break;
      case 'cancelled':
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.red.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.cancel, color: Colors.redAccent, size: 20),
              const SizedBox(width: 8),
              Text(
                isArabic ? 'تم إلغاء الطلب' : 'Order Cancelled',
                style: const TextStyle(
                  color: Colors.redAccent,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  fontFamily: 'Cairo',
                ),
              ),
            ],
          ),
        );
      default:
        currentStep = 0;
    }

    final steps = [
      {
        'title': isArabic ? 'الطلب' : 'Ordered',
        'icon': Icons.receipt_long_rounded,
      },
      {
        'title': isArabic ? 'التجهيز' : 'Preparing',
        'icon': Icons.inventory_2_rounded,
      },
      {
        'title': isArabic ? 'البوليصة' : 'Waybill',
        'icon': Icons.print_rounded,
      },
      {
        'title': isArabic ? 'الشحن' : 'Shipped',
        'icon': Icons.local_shipping_rounded,
      },
      {
        'title': isArabic ? 'التوصيل' : 'Delivered',
        'icon': Icons.check_circle_rounded,
      },
    ];

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(steps.length, (index) {
        final isActive = index <= currentStep;

        return Expanded(
          child: Row(
            children: [
              Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: isActive ? brandOrange : Colors.grey.shade100,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isActive ? brandOrange : Colors.grey.shade300,
                        width: 1.5,
                      ),
                      boxShadow: isActive
                          ? [
                        BoxShadow(
                          color: brandOrange.withValues(alpha: 0.3),
                          blurRadius: 6,
                          offset: const Offset(0, 3),
                        ),
                      ]
                          : [],
                    ),
                    child: Icon(
                      steps[index]['icon'] as IconData,
                      size: 14,
                      color: isActive ? Colors.white : Colors.grey.shade400,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    steps[index]['title'] as String,
                    style: TextStyle(
                      fontSize: 10,
                      fontFamily: 'Cairo',
                      fontWeight: isActive ? FontWeight.bold : FontWeight.w600,
                      color: isActive ? primaryNavy : Colors.grey.shade500,
                    ),
                  ),
                ],
              ),
              if (index < steps.length - 1)
                Expanded(
                  child: Container(
                    height: 2.5,
                    margin: const EdgeInsets.only(bottom: 24, left: 4, right: 4),
                    decoration: BoxDecoration(
                      color: index < currentStep
                          ? brandOrange
                          : Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
        );
      }),
    );
  }

  int _getRemainingReturnDays(DateTime date, {int maxDays = 14}) {
    final now = DateTime.now();
    final difference = now.difference(date).inDays;
    return maxDays - difference;
  }
}