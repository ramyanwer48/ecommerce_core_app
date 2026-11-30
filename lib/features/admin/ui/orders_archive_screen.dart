import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/localization/locale_cubit.dart';

class OrdersArchiveScreen extends StatefulWidget {
  const OrdersArchiveScreen({super.key});

  @override
  State<OrdersArchiveScreen> createState() => _OrdersArchiveScreenState();
}

class _OrdersArchiveScreenState extends State<OrdersArchiveScreen> {
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;
  String _searchQuery = '';

  double _parseSafeDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0.0;
  }

  Future<void> _restoreOrderToActive(String orderId) async {
    final bool isArabic = context.isArabicRead;
    try {
      await FirebaseFirestore.instance.collection('orders').doc(orderId).update({
        'status': 'Processing',
      });

      if (!mounted) return;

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
                const Icon(
                  Icons.check_circle_rounded,
                  color: Colors.green,
                  size: 28,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isArabic ? 'تم الاسترجاع بنجاح' : 'Restored Successfully',
                    style: TextStyle(
                      color: primaryNavy,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                      fontSize: 18,
                    ),
                  ),
                ),
              ],
            ),
            content: Text(
              isArabic
                  ? 'تم إرجاع الطلب إلى قائمة الطلبات الجارية بنجاح.'
                  : 'The order has been restored to active orders successfully.',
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
                    Navigator.pop(context);
                  }
                },
                child: Text(
                  isArabic ? 'حسناً' : 'OK',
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
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'حدث خطأ أثناء الاسترجاع: $e'
                : 'Error while restoring: $e',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Map<String, dynamic> _getStatusConfig(String status, bool isArabic) {
    final String lower = status.toLowerCase();
    if (lower.contains('deliver')) {
      return {
        'text': isArabic ? 'تم التوصيل (مؤرشف)' : 'Delivered (Archived)',
        'color': Colors.green,
      };
    } else if (lower.contains('cancel')) {
      return {
        'text': isArabic ? 'ملغي (مؤرشف)' : 'Cancelled (Archived)',
        'color': Colors.red,
      };
    }
    return {'text': status, 'color': Colors.grey};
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
            onPressed: () => Navigator.pop(context),
          )
              : null,
          actions: isArabic
              ? [
            IconButton(
              icon: const Icon(
                Icons.arrow_forward_ios_rounded,
                color: Colors.white,
                size: 20,
              ),
              onPressed: () => Navigator.pop(context),
            ),
            const SizedBox(width: 8),
          ]
              : null,
          title: Text(
            context.tr('أرشيف الطلبات المكتملة والملغية', 'Orders Archive'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontFamily: 'Cairo',
              fontSize: 16,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
        ),
        body: Column(
          children: [
            Container(
              color: primaryNavy,
              padding: const EdgeInsets.only(
                left: 16,
                right: 16,
                bottom: 16,
                top: 8,
              ),
              child: TextField(
                onChanged: (val) =>
                    setState(() => _searchQuery = val.trim().toLowerCase()),
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 14),
                decoration: InputDecoration(
                  hintText: context.tr(
                    'ابحث في الأرشيف (رقم الأوردر أو الهاتف)...',
                    'Search archive (Order ID or phone)...',
                  ),
                  prefixIcon: const Icon(Icons.search, color: Colors.grey),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(vertical: 0),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('orders')
                    .snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return Center(
                      child: CircularProgressIndicator(color: brandOrange),
                    );
                  }
                  if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                    return Center(
                      child: Text(
                        context.tr(
                          'الأرشيف فارغ تماماً',
                          'Archive is completely empty',
                        ),
                        style: const TextStyle(
                          fontSize: 16,
                          color: Colors.grey,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                    );
                  }

                  var docs = snapshot.data!.docs.where((doc) {
                    final data = Map<String, dynamic>.from(
                      (doc.data() as Map?) ?? const {},
                    );
                    final String status =
                    (data['status'] ?? '').toString().toLowerCase();
                    return status.contains('deliver') ||
                        status.contains('cancel');
                  }).toList();

                  if (_searchQuery.isNotEmpty) {
                    docs = docs.where((doc) {
                      final data = Map<String, dynamic>.from(
                        (doc.data() as Map?) ?? const {},
                      );
                      final String phone =
                      (data['phone'] ?? '').toString().toLowerCase();
                      final String orderNumber =
                      (data['orderNumber'] ?? '').toString().toLowerCase();
                      final String id = doc.id.toLowerCase();
                      return phone.contains(_searchQuery) ||
                          orderNumber.contains(_searchQuery) ||
                          id.contains(_searchQuery);
                    }).toList();
                  }

                  if (docs.isEmpty) {
                    return Center(
                      child: Text(
                        context.tr(
                          'لا توجد طلبات في الأرشيف حتى الآن',
                          'No archived orders yet',
                        ),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          color: Colors.grey,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    );
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: docs.length,
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final data = Map<String, dynamic>.from(
                        (doc.data() as Map?) ?? const {},
                      );

                      final String status =
                      (data['status'] ?? 'Pending').toString();
                      final statusConfig = _getStatusConfig(status, isArabic);
                      final Color statusColor = statusConfig['color'] as Color;
                      final String statusText = statusConfig['text'] as String;

                      final double totalPrice = _parseSafeDouble(
                        data['totalPrice'] ?? data['totalSellingAmount'],
                      );
                      final String phone = (data['phone'] ?? '').toString();
                      final String address = (data['address'] ?? '').toString();
                      final String shortId = doc.id
                          .substring(0, doc.id.length > 6 ? 6 : doc.id.length)
                          .toUpperCase();

                      return Card(
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: statusColor.withValues(alpha: 0.5),
                            width: 1.5,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                                children: [
                                  Flexible(
                                    child: Text(
                                      isArabic
                                          ? 'أوردر رقم: #$shortId'
                                          : 'Order #$shortId',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: primaryNavy,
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
                                      color: statusColor.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      statusText,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: statusColor,
                                        fontFamily: 'Cairo',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(height: 16),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.phone_iphone_rounded,
                                    size: 16,
                                    color: Colors.grey,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    phone,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    Icons.location_on_outlined,
                                    size: 16,
                                    color: Colors.grey,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      address,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: Colors.black54,
                                        fontFamily: 'Cairo',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(height: 20),
                              Row(
                                mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                                children: [
                                  Flexible(
                                    child: Text(
                                      isArabic
                                          ? 'الإجمالي: ${context.fmtNum(totalPrice.toStringAsFixed(2))} ج.م'
                                          : 'Total: ${totalPrice.toStringAsFixed(2)} EGP',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: brandOrange,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        fontFamily: 'Cairo',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: primaryNavy,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.restore,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                    label: Text(
                                      context.tr(
                                        'إعادة للطلبات الجارية',
                                        'Restore to Active',
                                      ),
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11,
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    onPressed: () =>
                                        _restoreOrderToActive(doc.id),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}