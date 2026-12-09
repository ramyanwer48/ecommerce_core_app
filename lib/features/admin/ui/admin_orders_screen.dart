import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../profile/data/models/order_model.dart';
import '../logic/admin_orders_cubit.dart';
import '../logic/admin_orders_state.dart';
import 'orders_archive_screen.dart';
import 'package:ecommerce_core_app/features/on_demand/logic/on_demand_cubit.dart';
import 'package:ecommerce_core_app/features/on_demand/ui/on_demand_orders_screen.dart';

class AdminOrdersScreen extends StatefulWidget {
  const AdminOrdersScreen({super.key});

  @override
  State<AdminOrdersScreen> createState() => _AdminOrdersScreenState();
}

class _AdminOrdersScreenState extends State<AdminOrdersScreen> {
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;

  @override
  void initState() {
    super.initState();
    context.read<AdminOrdersCubit>().fetchAllOrders();
  }

  String _localizePaymentMethod(String rawMethod, bool isArabic) {
    final normalized = rawMethod.trim().toLowerCase();
    if (normalized.isEmpty) {
      return isArabic ? 'غير محدد' : 'Unspecified';
    }
    if (normalized == 'cash' ||
        normalized == 'cod' ||
        normalized == 'cash on delivery' ||
        rawMethod.trim() == 'كاش' ||
        rawMethod.trim() == 'الدفع عند الاستلام') {
      return isArabic ? 'الدفع عند الاستلام' : 'Cash on Delivery';
    }
    if (normalized == 'online' ||
        normalized == 'card' ||
        normalized == 'paymob' ||
        rawMethod.trim() == 'أونلاين' ||
        rawMethod.trim() == 'دفع إلكتروني') {
      return isArabic ? 'دفع إلكتروني' : 'Online Payment';
    }
    if (normalized == 'wallet' || rawMethod.trim() == 'محفظة إلكترونية') {
      return isArabic ? 'محفظة إلكترونية' : 'E-Wallet';
    }
    if (normalized == 'instapay' || rawMethod.trim() == 'إنستا باي') {
      return isArabic ? 'إنستا باي' : 'InstaPay';
    }
    return rawMethod;
  }

  void _openOnDemandOrdersHub() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BlocProvider<OnDemandCubit>(
          create: (_) => OnDemandCubit()..startWatching(),
          child: const OnDemandOrdersScreen(),
        ),
      ),
    );
  }

  void _showArchiveConfirmationDialog(String actionType) {
    if (!mounted) return;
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
                  color: brandOrange.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.archive_rounded,
                  color: brandOrange,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  actionType == 'Delivered'
                      ? (isArabic
                      ? 'تم توصيل الطلب بنجاح'
                      : 'Order Delivered Successfully')
                      : (isArabic ? 'تم إلغاء الطلب' : 'Order Cancelled'),
                  style: TextStyle(
                    color: primaryNavy,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            actionType == 'Delivered'
                ? (isArabic
                ? 'تم تسجيل الأوردر كـ (تم التوصيل) ونقله تلقائياً إلى أرشيف الطلبات المكتملة.'
                : 'The order has been marked as Delivered and automatically moved to the completed orders archive.')
                : (isArabic
                ? 'تم إلغاء الأوردر ونقله تلقائياً إلى أرشيف الطلبات الملغية.'
                : 'The order has been cancelled and automatically moved to the cancelled orders archive.'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 14,
              color: Colors.black87,
            ),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryNavy,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () {
                Navigator.pop(dialogContext);
                if (mounted) {
                  context.read<AdminOrdersCubit>().fetchAllOrders();
                }
              },
              child: Text(
                isArabic ? 'حسناً، فهمت' : 'OK, Got it',
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _handleBackNavigation() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacementNamed(context, '/admin');
    }
  }

  Widget _buildOnDemandBatchesButton() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _openOnDemandOrdersHub,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFF1B263B),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: brandOrange, width: 1.2),
          ),
          child: Row(
            children: [
              Icon(Icons.schedule_send_rounded, color: brandOrange, size: 17),
              const SizedBox(width: 4),
              Text(
                context.tr('دفعات التوريد', 'Batches'),
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildArchiveButton() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (routeContext) => const OrdersArchiveScreen(),
            ),
          );
          if (!mounted) return;
          context.read<AdminOrdersCubit>().fetchAllOrders();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: brandOrange,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              const Icon(Icons.archive_rounded, color: Colors.white, size: 18),
              const SizedBox(width: 4),
              Text(
                context.tr('الأرشيف', 'Archive'),
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: !isArabic
              ? IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              color: Colors.white,
              size: 20,
            ),
            onPressed: _handleBackNavigation,
          )
              : null,
          actions: [
            _buildOnDemandBatchesButton(),
            _buildArchiveButton(),
            if (isArabic) ...[
              const SizedBox(width: 2),
              IconButton(
                icon: const Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                onPressed: _handleBackNavigation,
              ),
            ],
            const SizedBox(width: 6),
          ],
          title: Text(
            context.tr('إدارة طلبات الأونلاين', 'Online Orders'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontFamily: 'Cairo',
              fontSize: 17,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
        ),
        body: BlocConsumer<AdminOrdersCubit, AdminOrdersState>(
          listener: (context, state) {
            if (state is AdminOrdersError) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    state.error,
                    style: const TextStyle(fontFamily: 'Cairo'),
                  ),
                  backgroundColor: Colors.red,
                ),
              );
            }
          },
          builder: (context, state) {
            if (state is AdminOrdersLoading || state is AdminOrdersInitial) {
              return Center(
                child: CircularProgressIndicator(color: brandOrange),
              );
            }

            if (state is AdminOrdersLoaded) {
              final orders = state.orders.where((order) {
                return order.status != 'Delivered' &&
                    order.status != 'Cancelled';
              }).toList();

              if (orders.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        context.tr(
                          'لا توجد طلبات جارية جديدة اليوم',
                          'No active orders today',
                        ),
                        style: const TextStyle(
                          fontSize: 18,
                          color: Colors.grey,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryNavy,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _openOnDemandOrdersHub,
                        icon: Icon(Icons.schedule_send_rounded,
                            color: brandOrange),
                        label: Text(
                          context.tr(
                            'فتح دفعات وأوردرات التوريد',
                            'Open On-Demand Batches & Orders',
                          ),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: orders.length,
                itemBuilder: (context, index) {
                  final order = orders[index];

                  final List<String> validStatuses = [
                    'Pending',
                    'Processing',
                    'Waybill',
                    'Shipped',
                    'Delivered',
                    'Cancelled',
                  ];
                  final currentStatus = validStatuses.contains(order.status)
                      ? order.status
                      : 'Pending';

                  final String datePrefix =
                      '${order.date.year.toString().substring(2)}-${order.date.month.toString().padLeft(2, '0')}-${order.date.day.toString().padLeft(2, '0')}';

                  final String displayOrderNumber = order.orderNumber > 0
                      ? 'ORD-[$datePrefix]-${order.orderNumber}'
                      : 'ORD-${order.id.substring(0, order.id.length > 6 ? 6 : order.id.length).toUpperCase()}';

                  final String formattedDate = context.fmtNum(
                    '${order.date.day}/${order.date.month}/${order.date.year}',
                  );
                  final currentStatusConfig = _getStatusConfig(
                    currentStatus,
                    isArabic,
                  );

                  final String displayPaymentMethod = _localizePaymentMethod(
                    order.paymentMethod,
                    isArabic,
                  );

                  final String rawAddress = order.address;
                  String extractedName = '';

                  final RegExp regExp = RegExp(r'\(([^)]+)\)');
                  final match = regExp.firstMatch(rawAddress);
                  if (match != null && match.groupCount >= 1) {
                    final String insideBracket = match.group(1)!;
                    if (insideBracket.contains('-')) {
                      extractedName = insideBracket.split('-')[0].trim();
                    } else {
                      extractedName = insideBracket.trim();
                    }
                  }

                  String cleanAddress = rawAddress
                      .replaceAll(regExp, '')
                      .replaceAll('-', '')
                      .trim();
                  if (cleanAddress.isEmpty) {
                    cleanAddress = rawAddress;
                  }

                  return Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: brandOrange,
                        width: 1.5,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Directionality(
                                  textDirection: TextDirection.ltr,
                                  child: Text(
                                    displayOrderNumber,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: primaryNavy,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: brandOrange.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  displayPaymentMethod,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.orange.shade800,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 20),

                          FutureBuilder<DocumentSnapshot>(
                            future: FirebaseFirestore.instance
                                .collection('orders')
                                .doc(order.id)
                                .get(),
                            builder: (context, snapshot) {
                              String customerName = extractedName;
                              String companionCode = '';
                              bool combineShip = true;

                              if (snapshot.hasData && snapshot.data!.exists) {
                                final data = Map<String, dynamic>.from(
                                  (snapshot.data!.data() as Map?) ?? const {},
                                );
                                companionCode =
                                    (data['linkedOnDemandOrderCode'] ?? '')
                                        .toString()
                                        .trim();
                                combineShip =
                                    data['combineWithOnDemandShipment'] !=
                                        false;

                                if (customerName.isEmpty &&
                                    data['shippingAddress'] is Map) {
                                  final addr = data['shippingAddress'] as Map;
                                  customerName =
                                      '${addr['fullName'] ?? addr['firstName'] ?? ''} ${addr['lastName'] ?? ''}'
                                          .trim();
                                }
                                if (customerName.isEmpty) {
                                  customerName = (data['userName'] ??
                                      data['customerName'] ??
                                      data['name'] ??
                                      '')
                                      .toString()
                                      .trim();
                                }
                              }
                              if (customerName.isEmpty) {
                                customerName = isArabic
                                    ? 'عميل أونلاين'
                                    : 'Online Customer';
                              }

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (companionCode.isNotEmpty) ...[
                                    Container(
                                      margin: const EdgeInsets.only(bottom: 10),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFF7ED),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: brandOrange,
                                          width: 1.1,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.hub_rounded,
                                            size: 17,
                                            color: brandOrange,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              isArabic
                                                  ? 'سلة مختلطة مع توريد $companionCode (${combineShip ? 'شحنة مجمّعة' : 'شحنة منفصلة'})'
                                                  : 'Split cart with $companionCode (${combineShip ? 'Combined' : 'Split'})',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.bold,
                                                color: primaryNavy,
                                                fontFamily: 'Cairo',
                                              ),
                                            ),
                                          ),
                                          InkWell(
                                            onTap: _openOnDemandOrdersHub,
                                            child: Text(
                                              isArabic ? 'فتح' : 'Open',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.orange.shade800,
                                                fontFamily: 'Cairo',
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.person_outline_rounded,
                                        size: 18,
                                        color: primaryNavy,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          customerName,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                            color: primaryNavy,
                                            fontFamily: 'Cairo',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.phone_iphone_rounded,
                                        size: 18,
                                        color: primaryNavy,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          order.phone,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.black87,
                                            fontFamily: 'Cairo',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        Icons.location_on_outlined,
                                        size: 18,
                                        color: primaryNavy,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          cleanAddress,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.black87,
                                            height: 1.3,
                                            fontFamily: 'Cairo',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),

                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF4F7FB),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.grey.shade200),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.tr(
                                    'المنتجات المطلوبة:',
                                    'Ordered Items:',
                                  ),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: primaryNavy,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                                const SizedBox(height: 8),
                                ...order.items.map(
                                      (item) => Padding(
                                    padding: const EdgeInsets.only(bottom: 6.0),
                                    child: Row(
                                      crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${context.fmtNum(item.quantity)}x ',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: brandOrange,
                                            fontSize: 13,
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            item.name,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.black87,
                                              fontFamily: 'Cairo',
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '${context.fmtNum(item.unitPrice)} ${isArabic ? 'ج' : 'EGP'}',
                                          style: const TextStyle(
                                            fontSize: 13,
                                            color: Colors.black87,
                                            fontWeight: FontWeight.bold,
                                            fontFamily: 'Cairo',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 12),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              children: [
                                Text(
                                  isArabic
                                      ? 'الإجمالي: ${context.fmtNum(order.totalPrice.toStringAsFixed(2))} ج.م'
                                      : 'Total: ${order.totalPrice.toStringAsFixed(2)} EGP',
                                  style: TextStyle(
                                    color: brandOrange,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Directionality(
                                  textDirection: TextDirection.rtl,
                                  child: Text(
                                    formattedDate,
                                    style: TextStyle(
                                      color: primaryNavy,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                      fontFamily: 'Cairo',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 24),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                context.tr('تغيير الحالة:', 'Change Status:'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                              Flexible(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => _showStatusModal(
                                    context,
                                    order,
                                    currentStatus,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: (currentStatusConfig['color']
                                        as Color)
                                            .withValues(alpha: 0.5),
                                      ),
                                      borderRadius: BorderRadius.circular(10),
                                      color: (currentStatusConfig['color']
                                      as Color)
                                          .withValues(alpha: 0.1),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            currentStatusConfig['text']
                                            as String,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: currentStatusConfig['color']
                                              as Color,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13,
                                              fontFamily: 'Cairo',
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Icon(
                                          Icons.keyboard_arrow_down,
                                          color: currentStatusConfig['color']
                                          as Color,
                                          size: 18,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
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

  Map<String, dynamic> _getStatusConfig(String status, bool isArabic) {
    switch (status) {
      case 'Pending':
        return {
          'text': isArabic ? 'قيد الانتظار' : 'Pending',
          'color': Colors.orange,
        };
      case 'Processing':
        return {
          'text': isArabic ? 'جاري التجهيز' : 'Processing',
          'color': Colors.blue,
        };
      case 'Waybill':
        return {
          'text': isArabic ? 'بوليصة' : 'Waybill',
          'color': Colors.cyan,
        };
      case 'Shipped':
        return {
          'text': isArabic ? 'تم الشحن' : 'Shipped',
          'color': Colors.deepPurple,
        };
      case 'Delivered':
        return {
          'text': isArabic ? 'تم التوصيل' : 'Delivered',
          'color': Colors.green,
        };
      case 'Cancelled':
        return {
          'text': isArabic ? 'ملغي' : 'Cancelled',
          'color': Colors.red,
        };
      default:
        return {
          'text': isArabic ? 'قيد الانتظار' : 'Pending',
          'color': Colors.orange,
        };
    }
  }

  void _showStatusModal(
      BuildContext context,
      OrderModel order,
      String currentStatus,
      ) {
    final bool isArabic = context.isArabicRead;
    final List<String> statuses = [
      'Pending',
      'Processing',
      'Waybill',
      'Shipped',
      'Delivered',
      'Cancelled',
    ];
    final adminOrdersCubit = context.read<AdminOrdersCubit>();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (bottomSheetContext) {
        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(bottomSheetContext).viewInsets.bottom + 20,
              left: 16,
              right: 16,
              top: 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isArabic ? 'تحديث حالة الطلب' : 'Update Order Status',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                    ),
                  ),
                  const SizedBox(height: 16),
                  ...statuses.map((status) {
                    final config = _getStatusConfig(status, isArabic);
                    final Color statusColor = config['color'] as Color;
                    final isSelected = currentStatus == status;

                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      tileColor: isSelected
                          ? statusColor.withValues(alpha: 0.1)
                          : Colors.transparent,
                      leading: Icon(
                        isSelected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: statusColor,
                      ),
                      title: Text(
                        config['text'] as String,
                        style: TextStyle(
                          color: statusColor,
                          fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.normal,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(bottomSheetContext);
                        if (!isSelected) {
                          adminOrdersCubit.updateStatus(order, status);

                          if (status == 'Delivered' || status == 'Cancelled') {
                            _showArchiveConfirmationDialog(status);
                          }
                        }
                      },
                    );
                  }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}