import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:blue_thermal_printer/blue_thermal_printer.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../../core/services/thermal_printer_service.dart';
import '../../checkout/data/repos/checkout_repo.dart';

typedef WaybillJsonMap = Map<String, dynamic>;
typedef WaybillStringMap = Map<String, String>;
typedef WaybillStringList = List<String>;

class WaybillsScreen extends StatefulWidget {
  const WaybillsScreen({super.key});

  @override
  State<WaybillsScreen> createState() => _WaybillsScreenState();
}

class _WaybillsScreenState extends State<WaybillsScreen>
    with SingleTickerProviderStateMixin {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final ThermalPrinterService _printerService = ThermalPrinterService();
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;
  final Color successGreen = const Color(0xFF10B981);

  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim()) ?? 0.0;
  }

  int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim()) ?? 0;
  }

  double _roundMoney(double value) {
    if (!value.isFinite) return 0.0;
    return (value * 100).round() / 100.0;
  }

  DateTime _extractOrderDate(WaybillJsonMap data) {
    final Object? raw = data['orderDate'] ?? data['createdAt'] ?? data['date'];
    if (raw is Timestamp) return raw.toDate();
    if (raw is String && raw.isNotEmpty) {
      return DateTime.tryParse(raw) ?? DateTime.now();
    }
    return DateTime.now();
  }

  String _buildUnifiedOrderNumber(WaybillJsonMap data, String orderId) {
    final Object? rawOrderNumber = data['orderNumber'];
    int orderNumberInt = 0;
    if (rawOrderNumber is int) {
      orderNumberInt = rawOrderNumber;
    } else if (rawOrderNumber is String) {
      orderNumberInt = int.tryParse(rawOrderNumber) ?? 0;
    }

    final DateTime date = _extractOrderDate(data);
    final String datePrefix =
        '${date.year.toString().substring(2)}${date.month.toString().padLeft(2, '0')}${date.day.toString().padLeft(2, '0')}';

    if (orderNumberInt > 0) {
      return 'ORD-$datePrefix-$orderNumberInt';
    }
    final int takeLen = orderId.length > 6 ? 6 : orderId.length;
    return 'ORD-${orderId.substring(0, takeLen).toUpperCase()}';
  }

  /// حساب المبلغ الفعلي المطلوب تحصيله من العميل عند التسليم (بعد خصم العربون المعتمد)
  double _computeCodAmountToCollect(WaybillJsonMap orderData) {
    final String paymentMethod =
    (orderData['paymentMethod'] ?? 'كاش').toString();
    final bool isCod = CheckoutRepo.isCodPaymentMethod(paymentMethod);
    if (!isCod) return 0.0;

    if (orderData.containsKey('remainingCodAmount')) {
      final double explicitRemaining =
      _roundMoney(_toDouble(orderData['remainingCodAmount']));
      if (explicitRemaining >= 0) return explicitRemaining;
    }

    final double total = _roundMoney(
      _toDouble(
        orderData['totalPrice'] ??
            orderData['totalAmount'] ??
            orderData['totalSellingAmount'],
      ),
    );
    final double deposit = _roundMoney(_toDouble(orderData['depositAmount']));
    return _roundMoney((total - deposit).clamp(0.0, double.infinity).toDouble());
  }

  WaybillStringList _extractSerialNumbers(WaybillJsonMap orderData) {
    final Object? raw = orderData['serialNumbers'];
    if (raw is! List) return const [];
    return raw
        .map((e) => e?.toString().trim() ?? '')
        .where((s) => s.isNotEmpty)
        .toList();
  }

  void _handleBackNavigation(BuildContext context) {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacementNamed(context, '/admin');
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: isError ? Colors.red.shade600 : successGreen,
      ),
    );
  }

  /// استخراج اسم العميل الحقيقي وعنوانه بدقة
  WaybillStringMap _extractAndCleanCustomerData(
      WaybillJsonMap data, {
        bool isArabic = true,
      }) {
    String customerName = (data['customerName'] ??
        data['userName'] ??
        data['name'] ??
        data['clientName'] ??
        '')
        .toString()
        .trim();
    String addressStr =
    (data['address'] ?? data['shippingAddressString'] ?? '').toString();

    if (customerName.isEmpty && data['shippingAddress'] is Map) {
      final Map addr = data['shippingAddress'] as Map;
      customerName =
          '${addr['fullName'] ?? addr['firstName'] ?? addr['name'] ?? ''} ${addr['lastName'] ?? ''}'
              .trim();
      if (addressStr.isEmpty) {
        addressStr =
            '${addr['address'] ?? addr['street'] ?? ''}, ${addr['city'] ?? ''}'
                .trim();
      }
    }

    if (customerName.isEmpty && data['customerInfo'] is Map) {
      final Map info = data['customerInfo'] as Map;
      customerName =
          (info['name'] ?? info['fullName'] ?? '').toString().trim();
    }

    if (addressStr.contains('(') && addressStr.contains(')')) {
      final int startIndex = addressStr.indexOf('(') + 1;
      final int endIndex = addressStr.indexOf(')');

      if (startIndex < endIndex) {
        final String insideParentheses =
        addressStr.substring(startIndex, endIndex);

        if (customerName.isEmpty ||
            customerName == 'عميل أونلاين' ||
            customerName == 'عميل') {
          if (insideParentheses.contains('-')) {
            customerName = insideParentheses.split('-')[0].trim();
          } else {
            customerName = insideParentheses.trim();
          }
        }

        addressStr = addressStr.replaceAll(RegExp(r'\s*\(.*?\)'), '').trim();
      }
    }

    if (customerName.isEmpty || customerName == 'عميل') {
      customerName = isArabic ? 'عميل أونلاين' : 'Online Customer';
    }

    return {
      'name': customerName,
      'address': addressStr.isEmpty
          ? (isArabic ? 'العنوان غير متوفر' : 'Address not available')
          : addressStr,
    };
  }

  void _showConnectPrinterSheet() {
    final bool isArabic = context.isArabicRead;
    List<BluetoothDevice> devices = [];
    bool isLoading = true;
    bool fetchTriggered = false;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          if (!fetchTriggered) {
            fetchTriggered = true;
            _printerService.getBondedDevices().then((fetchedDevices) {
              if (sheetContext.mounted) {
                setSheetState(() {
                  devices = fetchedDevices;
                  isLoading = false;
                });
              }
            }).catchError((_) {
              if (sheetContext.mounted) {
                setSheetState(() => isLoading = false);
              }
            });
          }

          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isArabic
                        ? 'الاتصال بطابعة بوالص الشحن'
                        : 'Connect Waybill Printer',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (isLoading)
                    const Center(child: CircularProgressIndicator())
                  else if (devices.isEmpty)
                    Text(
                      isArabic
                          ? 'لم يتم العثور على طابعات بلوتوث مقترنة.'
                          : 'No paired Bluetooth printers found.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    )
                  else
                    ListView.builder(
                      shrinkWrap: true,
                      itemCount: devices.length,
                      itemBuilder: (context, index) {
                        final BluetoothDevice device = devices[index];
                        return ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: Colors.blue,
                            child: Icon(Icons.print, color: Colors.white),
                          ),
                          title: Text(
                            device.name ?? (isArabic ? 'طابعة' : 'Printer'),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(device.address ?? ''),
                          onTap: () async {
                            try {
                              await _printerService.connectToPrinter(device);
                              if (!mounted) return;
                              if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                              _showSnack(
                                isArabic
                                    ? 'تم الاتصال بالطابعة بنجاح 🖨️'
                                    : 'Printer connected successfully 🖨️',
                              );
                            } catch (e) {
                              if (!mounted) return;
                              _showSnack(
                                isArabic
                                    ? 'فشل الاتصال: $e'
                                    : 'Connection failed: $e',
                                isError: true,
                              );
                            }
                          },
                        );
                      },
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showWaybillPreview(
      WaybillJsonMap orderData,
      String orderId,
      String unifiedOrderNumber,
      ) {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    final String shortCurrency = isArabic ? 'ج' : 'EGP';

    final Object? rawItems = orderData['items'];
    final List<dynamic> items = rawItems is List ? rawItems : const [];
    final double total = _roundMoney(
      _toDouble(
        orderData['totalPrice'] ??
            orderData['totalAmount'] ??
            orderData['totalSellingAmount'],
      ),
    );
    final double deposit = _roundMoney(_toDouble(orderData['depositAmount']));
    final double codToCollect = _computeCodAmountToCollect(orderData);
    final WaybillStringList serials = _extractSerialNumbers(orderData);

    final WaybillStringMap cleanData =
    _extractAndCleanCustomerData(orderData, isArabic: isArabic);
    final String correctCustomerName = cleanData['name'] ??
        (isArabic ? 'عميل أونلاين' : 'Online Customer');
    final String cleanAddress = cleanData['address'] ?? '';
    final String customerPhone = (orderData['phone'] ??
        orderData['customerPhone'] ??
        orderData['phoneNumber'] ??
        '')
        .toString();

    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Dialog(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(16),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    isArabic ? 'معاينة بوليصة الشحن' : 'Waybill Preview',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                  const Divider(thickness: 2),
                  Container(
                    padding: const EdgeInsets.all(12),
                    color: Colors.white,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Icon(
                            Icons.qr_code_2,
                            size: 60,
                            color: Colors.grey.shade800,
                          ),
                        ),
                        Center(
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              unifiedOrderNumber,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isArabic ? 'بيانات العميل:' : 'Customer Details:',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            fontFamily: 'Cairo',
                          ),
                        ),
                        Text(
                          isArabic
                              ? 'الاسم: $correctCustomerName'
                              : 'Name: $correctCustomerName',
                          style: const TextStyle(
                            fontSize: 12,
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          isArabic
                              ? 'الهاتف: $customerPhone'
                              : 'Phone: $customerPhone',
                          style: const TextStyle(
                            fontSize: 12,
                            fontFamily: 'Cairo',
                          ),
                        ),
                        Text(
                          isArabic
                              ? 'العنوان: $cleanAddress'
                              : 'Address: $cleanAddress',
                          style: const TextStyle(
                            fontSize: 12,
                            fontFamily: 'Cairo',
                          ),
                        ),
                        const Divider(),
                        Text(
                          isArabic ? 'المنتجات:' : 'Items:',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            fontFamily: 'Cairo',
                          ),
                        ),
                        ...items.map((rawItem) {
                          final Map item = rawItem is Map ? rawItem : const {};
                          return Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '${context.fmtNum(item['quantity'] ?? 1)} x ${item['name'] ?? ''}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontFamily: 'Cairo',
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                '${context.fmtNum(item['unitPrice'] ?? item['price'] ?? 0)} $shortCurrency',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                            ],
                          );
                        }),
                        if (serials.isNotEmpty) ...[
                          const Divider(),
                          Text(
                            isArabic
                                ? 'السيريال نمبر: ${serials.join(' • ')}'
                                : 'Serials: ${serials.join(' • ')}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Cairo',
                              color: Colors.black87,
                            ),
                          ),
                        ],
                        const Divider(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              isArabic ? 'إجمالي الفاتورة:' : 'Invoice Total:',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontFamily: 'Cairo',
                                color: Colors.black54,
                              ),
                            ),
                            Text(
                              '${context.fmtNum(total.toStringAsFixed(0))} $currency',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                fontFamily: 'Cairo',
                              ),
                            ),
                          ],
                        ),
                        if (deposit > 0) ...[
                          const SizedBox(height: 3),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                isArabic
                                    ? 'عربون مدفوع مسبقاً:'
                                    : 'Deposit Paid:',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontFamily: 'Cairo',
                                  color: Colors.teal,
                                ),
                              ),
                              Text(
                                '- ${context.fmtNum(deposit.toStringAsFixed(0))} $currency',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.teal,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              isArabic
                                  ? 'المطلوب تحصيله (COD):'
                                  : 'COD to Collect:',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontFamily: 'Cairo',
                              ),
                            ),
                            Text(
                              codToCollect > 0
                                  ? '${context.fmtNum(codToCollect.toStringAsFixed(0))} $currency'
                                  : (isArabic
                                  ? 'مدفوع بالكامل'
                                  : 'Paid in Full'),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.green,
                                fontFamily: 'Cairo',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(
                            isArabic ? 'إلغاء' : 'Cancel',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              color: Colors.red,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryNavy,
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showAssignCourierSheet(
                              orderData,
                              orderId,
                              unifiedOrderNumber,
                            );
                          },
                          icon: const Icon(
                            Icons.local_shipping_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              isArabic
                                  ? 'اختيار شركة الشحن'
                                  : 'Assign Courier',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showAssignCourierSheet(
      WaybillJsonMap orderData,
      String orderId,
      String unifiedOrderNumber,
      ) {
    final bool isArabic = context.isArabicRead;
    bool printThermalWaybill = true;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Container(
            padding: const EdgeInsets.only(top: 18, bottom: 20),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  isArabic
                      ? 'تسليم الأوردر لشركة الشحن'
                      : 'Assign Order to Shipping Courier',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: brandOrange,
                    title: Text(
                      isArabic
                          ? 'طباعة البوليصة الحرارية أثناء الإسناد'
                          : 'Print thermal waybill on assign',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    value: printThermalWaybill,
                    onChanged: (value) =>
                        setSheetState(() => printThermalWaybill = value),
                  ),
                ),
                const Divider(),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.42,
                  ),
                  child: StreamBuilder<QuerySnapshot>(
                    stream: _firestore.collection('couriers').snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return Center(
                          child: CircularProgressIndicator(color: brandOrange),
                        );
                      }
                      final List<QueryDocumentSnapshot> activeCouriers =
                      (snapshot.data?.docs ?? []).where((doc) {
                        final Object? raw = doc.data();
                        if (raw is! Map) return false;
                        final Object? flag = raw['isActive'];
                        return flag != false &&
                            flag != 'false' &&
                            raw['isArchived'] != true;
                      }).toList();

                      if (activeCouriers.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Text(
                              isArabic
                                  ? 'لا توجد شركات شحن نشطة.'
                                  : 'No active shipping couriers found.',
                              style: const TextStyle(fontFamily: 'Cairo'),
                            ),
                          ),
                        );
                      }
                      return _buildCouriersList(
                        activeCouriers,
                        orderData,
                        orderId,
                        unifiedOrderNumber,
                        ctx,
                        isArabic,
                        printThermalWaybill,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCouriersList(
      List<QueryDocumentSnapshot> docs,
      WaybillJsonMap orderData,
      String orderId,
      String unifiedOrderNumber,
      BuildContext ctx,
      bool isArabic,
      bool printThermalWaybill,
      ) {
    return ListView.builder(
      shrinkWrap: true,
      itemCount: docs.length,
      itemBuilder: (context, index) {
        final QueryDocumentSnapshot courier = docs[index];
        final Object? raw = courier.data();
        final String courierName = raw is Map
            ? (raw['name'] ?? (isArabic ? 'غير معروف' : 'Unknown')).toString()
            : (isArabic ? 'غير معروف' : 'Unknown');
        final double custodyBalance =
        raw is Map ? _toDouble(raw['custodyBalance']) : 0.0;

        return ListTile(
          leading: CircleAvatar(
            backgroundColor: brandOrange.withValues(alpha: 0.12),
            child: Icon(Icons.local_shipping, color: brandOrange),
          ),
          title: Text(
            courierName,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
            ),
          ),
          subtitle: custodyBalance > 0
              ? Text(
            isArabic
                ? 'عهدة حالية: ${context.fmtNum(custodyBalance.toStringAsFixed(0))} ج.م'
                : 'Current custody: ${custodyBalance.toStringAsFixed(0)} EGP',
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11.5,
              color: Colors.teal,
              fontWeight: FontWeight.w600,
            ),
          )
              : null,
          trailing: Icon(
            printThermalWaybill ? Icons.print_rounded : Icons.send_rounded,
            color: primaryNavy,
          ),
          onTap: () {
            Navigator.pop(ctx);
            _assignAndPrint(
              orderData: orderData,
              orderId: orderId,
              unifiedOrderNumber: unifiedOrderNumber,
              courierId: courier.id,
              courierName: courierName,
              printThermalWaybill: printThermalWaybill,
            );
          },
        );
      },
    );
  }

  Future<void> _assignAndPrint({
    required WaybillJsonMap orderData,
    required String orderId,
    required String unifiedOrderNumber,
    required String courierId,
    required String courierName,
    required bool printThermalWaybill,
  }) async {
    final bool isArabic = context.isArabicRead;
    final double codToCollect = _computeCodAmountToCollect(orderData);

    bool loadingOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) =>
          Center(child: CircularProgressIndicator(color: brandOrange)),
    );

    try {
      if (printThermalWaybill) {
        final List<WaybillJsonMap> productsList = [];
        final Object? rawItems = orderData['items'];
        if (rawItems is List) {
          for (final rawItem in rawItems) {
            if (rawItem is! Map) continue;
            productsList.add({
              'name': (rawItem['name'] ?? 'منتج غير معروف').toString(),
              'quantity': _toInt(rawItem['quantity']),
              'unitPrice': _toDouble(rawItem['unitPrice'] ?? rawItem['price']),
            });
          }
        }

        final WaybillStringMap cleanData =
        _extractAndCleanCustomerData(orderData, isArabic: true);
        final String customerPhone = (orderData['phone'] ??
            orderData['customerPhone'] ??
            orderData['phoneNumber'] ??
            '')
            .toString();

        await _printerService.printWaybill(
          orderNumber: unifiedOrderNumber,
          customerName: cleanData['name'] ?? 'عميل',
          phone: customerPhone,
          address: cleanData['address'] ?? '',
          totalAmount: codToCollect,
          paymentMethod:
          codToCollect > 0 ? 'Cash' : (orderData['paymentMethod'] ?? 'Paid').toString(),
          courierName: courierName,
          products: productsList,
        );
      }

      await _firestore.collection('orders').doc(orderId).update({
        'status': 'Shipped',
        'courierId': courierId,
        'courierName': courierName,
        'waybillNumber': unifiedOrderNumber,
        'codAmountToCollect': codToCollect,
        'courierCustodyStatus': 'in_transit',
        'courierCustodyRecorded': false,
        'courierSettled': false,
        'shippedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (loadingOpen && mounted) {
        loadingOpen = false;
        Navigator.of(context).pop();
      }
      if (mounted) {
        _showSnack(
          printThermalWaybill
              ? (isArabic
              ? 'تم إسناد البوليصة لـ "$courierName" وطباعتها بنجاح 🚀'
              : 'Waybill assigned to "$courierName" and printed 🚀')
              : (isArabic
              ? 'تم إسناد البوليصة لـ "$courierName" بنجاح 🚀'
              : 'Waybill assigned to "$courierName" 🚀'),
        );
      }
    } catch (e) {
      if (loadingOpen && mounted) {
        loadingOpen = false;
        Navigator.of(context).pop();
      }
      if (mounted) {
        _showSnack(
          printThermalWaybill
              ? (isArabic
              ? 'تأكد من الاتصال بالطابعة أولاً (أو أوقف خيار الطباعة): $e'
              : 'Make sure the printer is connected (or turn off printing): $e')
              : (isArabic ? 'حدث خطأ: $e' : 'Error: $e'),
          isError: true,
        );
      }
    }
  }

  /// تأكيد تسليم البوليصة للعميل وربط التحصيل بعهدة شركة الشحن (وليس درج الكاشير)
  Future<void> _confirmDeliverToCourierCustody({
    required String orderId,
    required WaybillJsonMap orderData,
    required String unifiedOrderNumber,
  }) async {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    final String courierName =
    (orderData['courierName'] ?? (isArabic ? 'شركة الشحن' : 'Courier'))
        .toString();
    final double codAmount = _computeCodAmountToCollect(orderData);
    final double depositAmount =
    _roundMoney(_toDouble(orderData['depositAmount']));

    final bool? confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(
                    Icons.account_balance_wallet_rounded,
                    color: brandOrange,
                    size: 26,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'تأكيد تسليم البوليصة لعهدة الشحن'
                          : 'Confirm Delivery to Courier Custody',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15.5,
                        color: primaryNavy,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 18),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F7FB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isArabic
                          ? 'البوليصة: $unifiedOrderNumber • الشركة: $courierName'
                          : 'Waybill: $unifiedOrderNumber • Courier: $courierName',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                        color: primaryNavy,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      codAmount > 0
                          ? (isArabic
                          ? 'سيتم ترحيل مبلغ ${context.fmtNum(codAmount.toStringAsFixed(2))} $currency إلى «عهدة شركة الشحن» (وليس درج الكاشير) حتى إتمام التسوية البنكية في شاشة شركات الشحن.'
                          : '${codAmount.toStringAsFixed(2)} $currency will be posted to Courier Custody (NOT cash drawer) until bank settlement.')
                          : (isArabic
                          ? 'هذا الطلب مدفوع مسبقاً (COD = 0) — سيتم تأكيد التسليم وإغلاق البوليصة بدون إضافة عهدة نقدية.'
                          : 'Prepaid order (COD = 0) — will mark delivered with no cash custody.'),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        height: 1.45,
                        color: Colors.black87,
                      ),
                    ),
                    if (depositAmount > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        isArabic
                            ? '• سيتم تسوية العربون (${context.fmtNum(depositAmount.toStringAsFixed(0))} $currency) من التزام تحت التسوية إلى إيراد مبيعات.'
                            : '• Deposit (${depositAmount.toStringAsFixed(0)} $currency) will be settled from liability to revenue.',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.teal.shade700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        isArabic ? 'إلغاء' : 'Cancel',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: successGreen,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.task_alt_rounded),
                      label: Text(
                        isArabic
                            ? 'تأكيد التسليم للعهدة'
                            : 'Confirm to Custody',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    bool loadingOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) =>
          Center(child: CircularProgressIndicator(color: brandOrange)),
    );

    try {
      await _recordWaybillDeliveryToCourierCustody(
        orderId: orderId,
        unifiedOrderNumber: unifiedOrderNumber,
      );

      if (loadingOpen && mounted) {
        loadingOpen = false;
        Navigator.of(context).pop();
      }
      if (mounted) {
        _showSnack(
          isArabic
              ? 'تم تأكيد التسليم وترحيل التحصيل لعهدة شركة الشحن بنجاح ✅'
              : 'Delivery confirmed and COD posted to courier custody ✅',
        );
      }
    } catch (e) {
      if (loadingOpen && mounted) {
        loadingOpen = false;
        Navigator.of(context).pop();
      }
      if (mounted) {
        final String cleanErr =
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
        _showSnack(
          cleanErr.isNotEmpty
              ? cleanErr
              : (isArabic ? 'حدث خطأ أثناء التسليم' : 'Delivery error'),
          isError: true,
        );
      }
    }
  }

  /// معاملة ذرية لتأكيد تسليم البوليصة وترحيل الـ COD لعهدة شركة الشحن + تسوية العربون + كاش باك العميل
  Future<void> _recordWaybillDeliveryToCourierCustody({
    required String orderId,
    required String unifiedOrderNumber,
  }) async {
    final DocumentReference orderRef =
    _firestore.collection('orders').doc(orderId);
    final DocumentReference custodyLedgerRef =
    _firestore.collection('ledger_entries').doc('courier_custody_$orderId');
    final DocumentReference depositSettleRef =
    _firestore.collection('ledger_entries').doc('settle_deposit_$orderId');

    await _firestore.runTransaction((tx) async {
      // 1. جميع القراءات أولاً
      final DocumentSnapshot orderSnap = await tx.get(orderRef);
      final DocumentSnapshot custodyLedgerSnap = await tx.get(custodyLedgerRef);
      final DocumentSnapshot depositSettleSnap = await tx.get(depositSettleRef);

      if (!orderSnap.exists || orderSnap.data() is! Map) {
        throw Exception('الطلب غير موجود');
      }
      final WaybillJsonMap orderData =
      WaybillJsonMap.from(orderSnap.data() as Map);

      if (orderData['status'] == 'Delivered' ||
          orderData['courierCustodyRecorded'] == true) {
        throw Exception('تم تأكيد تسليم هذه البوليصة مسبقاً');
      }

      final String courierId = (orderData['courierId'] ?? '').toString().trim();
      final String courierName =
      (orderData['courierName'] ?? 'شركة الشحن').toString().trim();
      DocumentReference? courierRef;
      DocumentSnapshot? courierSnap;
      if (courierId.isNotEmpty) {
        courierRef = _firestore.collection('couriers').doc(courierId);
        courierSnap = await tx.get(courierRef);
      }

      final double codAmount = _computeCodAmountToCollect(orderData);
      final double depositAmount =
      _roundMoney(_toDouble(orderData['depositAmount']));
      final double earnedCashback =
      _roundMoney(_toDouble(orderData['earnedCashback']));
      final bool cashbackCredited = orderData['cashbackCredited'] == true;
      final String userId = (orderData['userId'] ?? '').toString().trim();
      final String sourceTrack =
      (orderData['sourceTrack'] ?? 'owned_stock').toString();
      final Timestamp nowTs = Timestamp.now();

      // 2. تحديث حالة الطلب وربطه بعهدة شركة الشحن
      tx.update(orderRef, {
        'status': 'Delivered',
        'deliveredAt': nowTs,
        'courierCustodyRecorded': true,
        'courierCodCollected': codAmount,
        'courierCustodyStatus': codAmount > 0 ? 'pending_settlement' : 'no_cod',
        'courierSettled': codAmount <= 0,
        'treasuryAccount': codAmount > 0 ? 'courier_custody' : (orderData['treasuryAccount'] ?? 'bank_instapay'),
        if (!cashbackCredited && earnedCashback > 0) 'cashbackCredited': true,
        'updatedAt': nowTs,
      });

      // 3. زيادة عهدة شركة الشحن (بدلاً من الدرج مباشرة)
      if (courierRef != null && courierSnap != null && courierSnap.exists) {
        tx.update(courierRef, {
          if (codAmount > 0) 'custodyBalance': FieldValue.increment(codAmount),
          if (codAmount > 0) 'pendingSettlementOrders': FieldValue.increment(1),
          'totalDeliveredOrders': FieldValue.increment(1),
          'updatedAt': nowTs,
        });
      }

      // 4. قيد عهدة شركة الشحن في ledger_entries (معرّف ثابت ضد التكرار)
      if (codAmount > 0 && !custodyLedgerSnap.exists) {
        tx.set(custodyLedgerRef, {
          'id': custodyLedgerRef.id,
          'orderId': orderId,
          'orderNumber': orderData['orderNumber'] ?? unifiedOrderNumber,
          'waybillNumber': unifiedOrderNumber,
          'courierId': courierId,
          'courierName': courierName,
          'partnerId': courierId,
          'partnerName': courierName,
          'date': nowTs,
          'timestamp': nowTs,
          'type': 'courier_custody_cod',
          'transactionType': 'courier_custody_cod',
          'sourceTrack': sourceTrack,
          'treasuryAccount': 'courier_custody',
          'settled': false,
          'amount': codAmount,
          'totalDebit': codAmount,
          'totalCredit': codAmount,
          'description':
          'تحصيل COD في عهدة شركة الشحن ($courierName) — بوليصة $unifiedOrderNumber',
          'entries': [
            {
              'account': 'عهدة شركة الشحن: $courierName',
              'debit': codAmount,
              'credit': 0.0,
            },
            {
              'account': 'إيرادات المبيعات (تحصيل شحن)',
              'debit': 0.0,
              'credit': codAmount,
            },
          ],
        });
      }

      // 5. تسوية العربون عند التسليم (من التزام تحت التسوية إلى إيرادات المبيعات)
      if (depositAmount > 0 && !depositSettleSnap.exists) {
        tx.set(depositSettleRef, {
          'id': depositSettleRef.id,
          'orderId': orderId,
          'orderNumber': orderData['orderNumber'] ?? unifiedOrderNumber,
          'date': nowTs,
          'timestamp': nowTs,
          'type': 'deposit_settled',
          'transactionType': 'deposit_settled',
          'sourceTrack': sourceTrack,
          'amount': depositAmount,
          'totalDebit': depositAmount,
          'totalCredit': depositAmount,
          'description':
          'تسوية عربون الطلب #$unifiedOrderNumber بعد إتمام التسليم',
          'entries': [
            {
              'account': 'عربون عملاء تحت التسوية (التزام)',
              'debit': depositAmount,
              'credit': 0.0,
            },
            {
              'account': 'إيرادات المبيعات (تسوية عربون)',
              'debit': 0.0,
              'credit': depositAmount,
            },
          ],
        });
      }

      // 6. إضافة كاش باك الأمانة لمحفظة العميل فور تأكيد التسليم
      if (!cashbackCredited &&
          earnedCashback > 0 &&
          userId.isNotEmpty &&
          userId != 'guest') {
        tx.set(
          _firestore.collection('users').doc(userId),
          {'cashbackBalance': FieldValue.increment(earnedCashback)},
          SetOptions(merge: true),
        );
      }
    });
  }

  Widget _buildReadyForWaybillTab(bool isArabic, String currency) {
    return StreamBuilder<QuerySnapshot>(
      stream: _firestore
          .collection('orders')
          .where('status', whereIn: const ['Processing', 'Waybill'])
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator(color: brandOrange));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 60,
                  color: Colors.green.shade300,
                ),
                const SizedBox(height: 12),
                Text(
                  context.tr(
                    'لا توجد طلبات معتمدة بانتظار إصدار بوليصة.',
                    'No approved orders awaiting waybill.',
                  ),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    color: Colors.grey,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          );
        }

        final List<QueryDocumentSnapshot> orders = snapshot.data!.docs;

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: orders.length,
          itemBuilder: (context, index) {
            final QueryDocumentSnapshot orderDoc = orders[index];
            final Object? raw = orderDoc.data();
            final WaybillJsonMap data =
            raw is Map ? WaybillJsonMap.from(raw) : WaybillJsonMap();

            final String unifiedOrderNumber =
            _buildUnifiedOrderNumber(data, orderDoc.id);
            final WaybillStringMap cleanData =
            _extractAndCleanCustomerData(data, isArabic: isArabic);
            final double codToCollect = _computeCodAmountToCollect(data);
            final double deposit = _roundMoney(_toDouble(data['depositAmount']));

            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: brandOrange.withValues(alpha: 0.4)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: brandOrange.withValues(alpha: 0.12),
                      child: Icon(Icons.qr_code_scanner, color: brandOrange),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              unifiedOrderNumber,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: primaryNavy,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isArabic
                                ? 'العميل: ${cleanData['name']}'
                                : 'Customer: ${cleanData['name']}',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.black87,
                            ),
                          ),
                          Text(
                            codToCollect > 0
                                ? (isArabic
                                ? 'التحصيل (COD): ${context.fmtNum(codToCollect.toStringAsFixed(0))} $currency${deposit > 0 ? ' (بعد خصم عربون ${context.fmtNum(deposit.toStringAsFixed(0))})' : ''}'
                                : 'COD: ${codToCollect.toStringAsFixed(0)} $currency')
                                : (isArabic
                                ? 'مدفوع إلكترونياً (COD = 0)'
                                : 'Prepaid (COD = 0)'),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: codToCollect > 0
                                  ? Colors.teal.shade700
                                  : Colors.green.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryNavy,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => _showWaybillPreview(
                        data,
                        orderDoc.id,
                        unifiedOrderNumber,
                      ),
                      child: Text(
                        context.tr('معاينة وإسناد', 'Preview'),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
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

  Widget _buildInCourierCustodyTab(bool isArabic, String currency) {
    return StreamBuilder<QuerySnapshot>(
      stream: _firestore
          .collection('orders')
          .where('status', isEqualTo: 'Shipped')
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator(color: brandOrange));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.local_shipping_outlined,
                  size: 60,
                  color: Colors.grey.shade400,
                ),
                const SizedBox(height: 12),
                Text(
                  context.tr(
                    'لا توجد بوالص قيد التوصيل لدى شركات الشحن حالياً.',
                    'No shipments currently in transit with couriers.',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    color: Colors.grey,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          );
        }

        final List<QueryDocumentSnapshot> shippedDocs = snapshot.data!.docs;

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: shippedDocs.length,
          itemBuilder: (context, index) {
            final QueryDocumentSnapshot orderDoc = shippedDocs[index];
            final Object? raw = orderDoc.data();
            final WaybillJsonMap data =
            raw is Map ? WaybillJsonMap.from(raw) : WaybillJsonMap();

            final String unifiedOrderNumber = (data['waybillNumber'] ?? '')
                .toString()
                .trim()
                .isNotEmpty
                ? data['waybillNumber'].toString().trim()
                : _buildUnifiedOrderNumber(data, orderDoc.id);
            final WaybillStringMap cleanData =
            _extractAndCleanCustomerData(data, isArabic: isArabic);
            final String courierName = (data['courierName'] ??
                (isArabic ? 'شركة شحن غير محددة' : 'Unspecified Courier'))
                .toString();
            final double codToCollect = _computeCodAmountToCollect(data);

            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: primaryNavy.withValues(alpha: 0.25)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            unifiedOrderNumber,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 14.5,
                              color: primaryNavy,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.deepPurple.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            courierName,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: Colors.deepPurple.shade700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isArabic
                          ? 'العميل: ${cleanData['name']} • ${cleanData['address']}'
                          : 'Customer: ${cleanData['name']} • ${cleanData['address']}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      codToCollect > 0
                          ? (isArabic
                          ? 'تحصيل COD (يُرحَّل لعهدة الشحن): ${context.fmtNum(codToCollect.toStringAsFixed(0))} $currency'
                          : 'COD (to Courier Custody): ${codToCollect.toStringAsFixed(0)} $currency')
                          : (isArabic
                          ? 'طلب مدفوع مسبقاً (بدون COD)'
                          : 'Prepaid Order (No COD)'),
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: codToCollect > 0
                            ? brandOrange
                            : Colors.green.shade700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      onPressed: () => _confirmDeliverToCourierCustody(
                        orderId: orderDoc.id,
                        orderData: data,
                        unifiedOrderNumber: unifiedOrderNumber,
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: successGreen,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.task_alt_rounded, size: 18),
                      label: Text(
                        isArabic
                            ? 'تأكيد التسليم (ترحيل لعهدة شركة الشحن)'
                            : 'Confirm Delivery (Post to Courier Custody)',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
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

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';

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
            onPressed: () => _handleBackNavigation(context),
          )
              : null,
          title: Text(
            context.tr('بوالص الشحن وعهدة المناديب', 'Waybills & Custody'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontSize: 17,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          actions: [
            IconButton(
              icon: const Icon(Icons.print_rounded, color: Colors.white),
              onPressed: _showConnectPrinterSheet,
            ),
            if (isArabic) ...[
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                onPressed: () => _handleBackNavigation(context),
              ),
            ],
            const SizedBox(width: 8),
          ],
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
            tabs: [
              Tab(
                text: context.tr('إصدار البوالص', 'Issue Waybills'),
              ),
              Tab(
                text: context.tr('في عهدة الشحن', 'In Courier Custody'),
              ),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildReadyForWaybillTab(isArabic, currency),
            _buildInCourierCustodyTab(isArabic, currency),
          ],
        ),
      ),
    );
  }
}