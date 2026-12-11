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

class _AdminOrdersScreenState extends State<AdminOrdersScreen>
    with SingleTickerProviderStateMixin {
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = const Color(0xFFFF8C24);

  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    context.read<AdminOrdersCubit>().fetchAllOrders();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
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

  DateTime? _parseDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is String && raw.isNotEmpty) return DateTime.tryParse(raw);
    return null;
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
                  color: brandOrange.withValues(alpha: 0.14),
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
              Icon(Icons.archive_rounded, color: primaryNavy, size: 17),
              const SizedBox(width: 4),
              Text(
                context.tr('الأرشيف', 'Archive'),
                style: TextStyle(
                  color: primaryNavy,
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
      child: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('on_demand_orders')
            .snapshots(),
        builder: (context, onDemandSnap) {
          final activeOnDemandDocs = (onDemandSnap.data?.docs ?? []).where((d) {
            final data = (d.data() as Map<String, dynamic>?) ?? const {};
            final st = (data['status'] ?? '').toString().toLowerCase();
            return data['isArchived'] != true &&
                st != 'delivered' &&
                st != 'cancelled' &&
                st != 'returned';
          }).toList()
            ..sort((a, b) {
              final ta =
                  _parseDate((a.data() as Map<String, dynamic>)['createdAt'])
                      ?.millisecondsSinceEpoch ??
                      0;
              final tb =
                  _parseDate((b.data() as Map<String, dynamic>)['createdAt'])
                      ?.millisecondsSinceEpoch ??
                      0;
              return tb.compareTo(ta);
            });

          return BlocConsumer<AdminOrdersCubit, AdminOrdersState>(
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
              final int stockActiveCount = state is AdminOrdersLoaded
                  ? state.orders
                  .where(
                    (o) =>
                o.status != 'Delivered' && o.status != 'Cancelled',
              )
                  .length
                  : 0;

              return Scaffold(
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
                    context.tr('طلبات المتجر والأونلاين', 'Store Orders'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      fontFamily: 'Cairo',
                      fontSize: 17,
                    ),
                  ),
                  centerTitle: true,
                  backgroundColor: primaryNavy,
                  bottom: TabBar(
                    controller: _tabController,
                    indicatorColor: brandOrange,
                    indicatorWeight: 3,
                    labelColor: brandOrange,
                    unselectedLabelColor: Colors.white70,
                    labelStyle: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                    unselectedLabelStyle: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                    tabs: [
                      Tab(
                        text: isArabic
                            ? 'طلبات المخزون (${context.fmtNum(stockActiveCount)})'
                            : 'Stock Orders ($stockActiveCount)',
                      ),
                      Tab(
                        text: isArabic
                            ? 'أوردرات التوريد (${context.fmtNum(activeOnDemandDocs.length)})'
                            : 'On-Demand (${activeOnDemandDocs.length})',
                      ),
                    ],
                  ),
                ),
                body: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildStockOrdersTab(state, isArabic),
                    _buildOnDemandOrdersTab(
                      activeOnDemandDocs,
                      onDemandSnap.connectionState == ConnectionState.waiting &&
                          !onDemandSnap.hasData,
                      isArabic,
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildStockOrdersTab(AdminOrdersState state, bool isArabic) {
    if (state is AdminOrdersLoading || state is AdminOrdersInitial) {
      return Center(child: CircularProgressIndicator(color: brandOrange));
    }

    if (state is! AdminOrdersLoaded) {
      return const SizedBox.shrink();
    }

    final orders = state.orders.where((order) {
      return order.status != 'Delivered' && order.status != 'Cancelled';
    }).toList();

    if (orders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.inventory_2_outlined,
                size: 48,
                color: Colors.grey.shade400,
              ),
              const SizedBox(height: 10),
              Text(
                context.tr(
                  'لا توجد طلبات مخزون جارية حالياً',
                  'No active stock orders right now',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  color: Colors.grey,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Cairo',
                ),
              ),
            ],
          ),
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
        final currentStatus =
        validStatuses.contains(order.status) ? order.status : 'Pending';

        final String datePrefix =
            '${order.date.year.toString().substring(2)}-${order.date.month.toString().padLeft(2, '0')}-${order.date.day.toString().padLeft(2, '0')}';

        final String displayOrderNumber = order.orderNumber > 0
            ? 'ORD-[$datePrefix]-${order.orderNumber}'
            : 'ORD-${order.id.substring(0, order.id.length > 6 ? 6 : order.id.length).toUpperCase()}';

        final String formattedDate = context.fmtNum(
          '${order.date.day}/${order.date.month}/${order.date.year}',
        );
        final currentStatusConfig = _getStatusConfig(currentStatus, isArabic);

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

        String cleanAddress =
        rawAddress.replaceAll(regExp, '').replaceAll('-', '').trim();
        if (cleanAddress.isEmpty) {
          cleanAddress = rawAddress;
        }

        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: brandOrange, width: 1.5),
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
                        color: brandOrange.withValues(alpha: 0.12),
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
                      companionCode = (data['linkedOnDemandOrderCode'] ?? '')
                          .toString()
                          .trim();
                      combineShip =
                          data['combineWithOnDemandShipment'] != false;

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
                      customerName =
                      isArabic ? 'عميل أونلاين' : 'Online Customer';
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
                                        : 'Mixed cart with $companionCode (${combineShip ? 'Combined' : 'Split'})',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: primaryNavy,
                                      fontFamily: 'Cairo',
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: () => _tabController.animateTo(1),
                                  child: Text(
                                    isArabic ? 'عرض' : 'View',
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
                          crossAxisAlignment: CrossAxisAlignment.start,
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
                        context.tr('المنتجات المطلوبة:', 'Ordered Items:'),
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
                            crossAxisAlignment: CrossAxisAlignment.start,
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
                        onTap: () =>
                            _showStatusModal(context, order, currentStatus),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: (currentStatusConfig['color'] as Color)
                                  .withValues(alpha: 0.5),
                            ),
                            borderRadius: BorderRadius.circular(10),
                            color: (currentStatusConfig['color'] as Color)
                                .withValues(alpha: 0.1),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  currentStatusConfig['text'] as String,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color:
                                    currentStatusConfig['color'] as Color,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.keyboard_arrow_down,
                                color: currentStatusConfig['color'] as Color,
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

  Map<String, dynamic> _getOnDemandStatusConfig(String status, bool isArabic) {
    switch (status) {
      case 'pending':
        return {
          'text': isArabic ? 'طابور الدفعة' : 'Batch Queue',
          'color': const Color(0xFFD97706),
        };
      case 'awaitingSupplier':
        return {
          'text': isArabic ? 'بانتظار رد المورد' : 'Awaiting Supplier',
          'color': Colors.blue.shade700,
        };
      case 'escalatedToBackup':
        return {
          'text': isArabic ? 'تصعيد لمورد بديل' : 'Escalated',
          'color': Colors.deepPurple,
        };
      case 'rescueNeeded':
        return {
          'text': isArabic ? 'يحتاج تدخل / بديل' : 'Rescue Needed',
          'color': Colors.red.shade700,
        };
      case 'supplierConfirmed':
        return {
          'text': isArabic ? 'أكد المورد — بانتظار العميل' : 'Supplier Confirmed',
          'color': Colors.teal.shade700,
        };
      case 'runnerAssigned':
        return {
          'text': isArabic ? 'تم تعيين مندوب' : 'Runner Assigned',
          'color': Colors.indigo,
        };
      case 'pickedUpFromSupplier':
        return {
          'text': isArabic ? 'تم الاستلام من المورد' : 'Picked Up',
          'color': Colors.cyan.shade700,
        };
      case 'qcPassed':
        return {
          'text': isArabic ? 'جاهز للشحن (QC)' : 'QC Passed',
          'color': Colors.green.shade700,
        };
      case 'shipped':
        return {
          'text': isArabic ? 'قيد الشحن' : 'Shipped',
          'color': Colors.deepPurple.shade600,
        };
      default:
        return {
          'text': status.isEmpty
              ? (isArabic ? 'قيد المتابعة' : 'Active')
              : status,
          'color': Colors.blueGrey,
        };
    }
  }

  Widget _buildOnDemandOrdersTab(
      List<QueryDocumentSnapshot> docs,
      bool isLoading,
      bool isArabic,
      ) {
    if (isLoading) {
      return Center(child: CircularProgressIndicator(color: brandOrange));
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              onPressed: _openOnDemandOrdersHub,
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryNavy,
                foregroundColor: brandOrange,
                elevation: 0,
                side: BorderSide(color: brandOrange, width: 1.4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.schedule_send_rounded, size: 19),
              label: Text(
                context.tr(
                  'إدارة الدفعات والتنفيذ (المورد / المندوب / QC)',
                  'Manage Batches, Suppliers, Runners & QC',
                ),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: docs.isEmpty
              ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.schedule_send_outlined,
                    size: 48,
                    color: Colors.grey.shade400,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    context.tr(
                      'لا توجد أوردرات توريد جارية حالياً',
                      'No active on-demand orders right now',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      color: Colors.grey,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                    ),
                  ),
                ],
              ),
            ),
          )
              : ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final doc = docs[index];
              final data =
                  (doc.data() as Map<String, dynamic>?) ?? const {};
              final int orderNum = (data['orderNumber'] as num?)?.toInt() ?? 0;
              final String code = orderNum > 0
                  ? 'OD-$orderNum'
                  : 'OD-${doc.id.substring(0, doc.id.length > 6 ? 6 : doc.id.length).toUpperCase()}';
              final String status = (data['status'] ?? 'pending').toString();
              final statusCfg = _getOnDemandStatusConfig(status, isArabic);
              final Color statusColor = statusCfg['color'] as Color;
              final String customerName = (data['customerName'] ??
                  data['clientName'] ??
                  (isArabic ? 'عميل أونلاين' : 'Online Customer'))
                  .toString()
                  .trim();
              final String phone = (data['customerPhone'] ??
                  data['phone'] ??
                  '')
                  .toString()
                  .trim();
              final String supplierName =
              (data['activeSupplierName'] ?? '').toString().trim();
              final double totalSell =
              ((data['totalSellingAmount'] ?? data['totalAmount'] ?? 0)
              as num)
                  .toDouble();
              final List items = (data['items'] is List)
                  ? data['items'] as List
                  : const [];
              final DateTime? createdAt = _parseDate(data['createdAt']);
              final String dateStr = createdAt != null
                  ? context.fmtNum(
                '${createdAt.day}/${createdAt.month}/${createdAt.year}',
              )
                  : '';

              return Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: brandOrange, width: 1.4),
                ),
                child: InkWell(
                  onTap: _openOnDemandOrdersHub,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment:
                          MainAxisAlignment.spaceBetween,
                          children: [
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                code,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15.5,
                                  color: primaryNavy,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color:
                                  statusColor.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Text(
                                statusCfg['text'] as String,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: statusColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 16),
                        Row(
                          children: [
                            Icon(
                              Icons.person_outline_rounded,
                              size: 17,
                              color: primaryNavy,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                phone.isNotEmpty
                                    ? '$customerName • $phone'
                                    : customerName,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: primaryNavy,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (supplierName.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              Icon(
                                Icons.storefront_rounded,
                                size: 16,
                                color: brandOrange,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  isArabic
                                      ? 'المورد: $supplierName'
                                      : 'Supplier: $supplierName',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.black87,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (items.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF4F7FB),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              crossAxisAlignment:
                              CrossAxisAlignment.start,
                              children: items.take(3).map((rawItem) {
                                final m = rawItem is Map
                                    ? rawItem
                                    : const {};
                                final qty =
                                    (m['quantity'] as num?)?.toInt() ?? 1;
                                final name = (m['productName'] ??
                                    m['name'] ??
                                    '')
                                    .toString();
                                return Padding(
                                  padding:
                                  const EdgeInsets.only(bottom: 3),
                                  child: Text(
                                    '${context.fmtNum(qty)}x $name',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.black87,
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment:
                          MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              isArabic
                                  ? 'الإجمالي: ${context.fmtNum(totalSell.toStringAsFixed(0))} ج.م'
                                  : 'Total: ${totalSell.toStringAsFixed(0)} EGP',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: brandOrange,
                              ),
                            ),
                            Row(
                              children: [
                                if (dateStr.isNotEmpty)
                                  Directionality(
                                    textDirection: TextDirection.rtl,
                                    child: Text(
                                      dateStr,
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: primaryNavy,
                                      ),
                                    ),
                                  ),
                                const SizedBox(width: 6),
                                Icon(
                                  isArabic
                                      ? Icons.chevron_left_rounded
                                      : Icons.chevron_right_rounded,
                                  textDirection: TextDirection.ltr,
                                  color: brandOrange,
                                  size: 20,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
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