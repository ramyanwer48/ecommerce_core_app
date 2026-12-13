import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../checkout/data/repos/checkout_repo.dart';
import '../../profile/data/models/order_model.dart';
import '../logic/admin_orders_cubit.dart';
import '../logic/admin_orders_state.dart';
import 'orders_archive_screen.dart';
import 'package:ecommerce_core_app/features/on_demand/data/models/on_demand_config_model.dart';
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
  final Color successGreen = const Color(0xFF10B981);

  final CheckoutRepo _checkoutRepo = CheckoutRepo();
  late final TabController _tabController;

  double _serialRequiredThresholdEgp =
      OnDemandConfigModel.defaults().serialRequiredThresholdEgp;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    context.read<AdminOrdersCubit>().fetchAllOrders();
    _loadSerialThresholdConfig();
  }

  Future<void> _loadSerialThresholdConfig() async {
    try {
      final DocumentSnapshot doc = await FirebaseFirestore.instance
          .collection('on_demand_settings')
          .doc('main_config')
          .get();
      if (!mounted || !doc.exists || doc.data() is! Map) return;
      final OnDemandConfigModel config = OnDemandConfigModel.fromJson(
        JsonMap.from(doc.data() as Map),
      );
      setState(() {
        _serialRequiredThresholdEgp = config.serialRequiredThresholdEgp;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _disposeControllersSafely(List<TextEditingController> controllers) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in controllers) {
        try {
          controller.dispose();
        } catch (_) {}
      }
    });
  }

  double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim()) ?? 0.0;
  }

  CheckoutStringList _parseSerialNumbers(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .map((e) => e?.toString().trim() ?? '')
        .where((s) => s.isNotEmpty)
        .toList();
  }

  bool _orderRequiresSerial(OrderModel order) {
    if (_serialRequiredThresholdEgp <= 0) return false;
    return order.items
        .any((item) => item.unitPrice >= _serialRequiredThresholdEgp);
  }

  int _requiredSerialCount(OrderModel order) {
    if (_serialRequiredThresholdEgp <= 0) return 0;
    int count = 0;
    for (final item in order.items) {
      if (item.unitPrice >= _serialRequiredThresholdEgp) {
        count += item.quantity > 0 ? item.quantity : 1;
      }
    }
    return count;
  }

  String _localizePaymentMethod(String rawMethod, bool isArabic) {
    final String normalized = rawMethod.trim().toLowerCase();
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

  /// Modal اعتماد التحويل البنكي / إنستا باي / المحفظة أو العربون المعلّق
  Future<bool> _openVerifyTransferModal({
    required OrderModel order,
    required JsonMap orderDocData,
  }) async {
    final bool isArabic = context.isArabicRead;
    final double depositAmount = _toDouble(orderDocData['depositAmount']);
    final double amountToVerify =
    depositAmount > 0 ? depositAmount : order.totalPrice;
    final String reference =
    (orderDocData['depositReference'] ?? '').toString().trim();
    final String paymentLower = order.paymentMethod.toLowerCase();

    String selectedAccount = 'bank_instapay';
    if (paymentLower.contains('wallet') ||
        paymentLower.contains('محفظ') ||
        paymentLower.contains('فودافون') ||
        paymentLower.contains('vodafone')) {
      selectedAccount = 'e_wallet';
    } else if (!CheckoutRepo.isElectronicTransferMethod(order.paymentMethod)) {
      selectedAccount = 'cash_drawer';
    }

    final TextEditingController noteController = TextEditingController();
    bool isSubmitting = false;

    final bool? verified = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Widget accountOption({
              required String key,
              required String titleAr,
              required String titleEn,
              required IconData icon,
            }) {
              final bool active = selectedAccount == key;
              return InkWell(
                onTap: isSubmitting
                    ? null
                    : () => setModalState(() => selectedAccount = key),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: active
                        ? brandOrange.withValues(alpha: 0.12)
                        : const Color(0xFFF5F7FA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: active ? brandOrange : Colors.grey.shade300,
                      width: active ? 1.6 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        icon,
                        color: active ? brandOrange : primaryNavy,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isArabic ? titleAr : titleEn,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: primaryNavy,
                          ),
                        ),
                      ),
                      Icon(
                        active
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: active ? brandOrange : Colors.grey,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              );
            }

            return Directionality(
              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.of(ctx).viewInsets.bottom + 20,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SingleChildScrollView(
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
                            Icons.verified_user_rounded,
                            color: brandOrange,
                            size: 26,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isArabic
                                  ? 'اعتماد التحويل / العربون'
                                  : 'Verify Transfer / Deposit',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: primaryNavy,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 20),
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
                                  ? 'المبلغ المطلوب اعتماده: ${context.fmtNum(amountToVerify.toStringAsFixed(2))} ج.م'
                                  : 'Amount to verify: ${amountToVerify.toStringAsFixed(2)} EGP',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: primaryNavy,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isArabic
                                  ? 'وسيلة الدفع: ${order.paymentMethod}'
                                  : 'Method: ${order.paymentMethod}',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                color: Colors.black87,
                              ),
                            ),
                            if (reference.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                isArabic
                                    ? 'مرجع التحويل: $reference'
                                    : 'Reference: $reference',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.teal.shade700,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        isArabic
                            ? 'اختر الخزينة التي استقبلت المبلغ:'
                            : 'Select receiving treasury account:',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: primaryNavy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      accountOption(
                        key: 'bank_instapay',
                        titleAr: 'بنك / إنستا باي (InstaPay)',
                        titleEn: 'Bank / InstaPay',
                        icon: Icons.account_balance_rounded,
                      ),
                      accountOption(
                        key: 'e_wallet',
                        titleAr: 'المحفظة الإلكترونية (فودافون / أورنج / اتصالات)',
                        titleEn: 'E-Wallet',
                        icon: Icons.account_balance_wallet_rounded,
                      ),
                      accountOption(
                        key: 'cash_drawer',
                        titleAr: 'كاش الدرج (الخزينة النقدية)',
                        titleEn: 'Cash Drawer',
                        icon: Icons.payments_rounded,
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: noteController,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                        ),
                        decoration: InputDecoration(
                          labelText: isArabic
                              ? 'ملاحظة المراجعة (اختياري)'
                              : 'Verification note (optional)',
                          labelStyle: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF5F7FA),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: isSubmitting
                                  ? null
                                  : () => Navigator.pop(ctx, false),
                              style: OutlinedButton.styleFrom(
                                padding:
                                const EdgeInsets.symmetric(vertical: 12),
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
                              onPressed: isSubmitting
                                  ? null
                                  : () async {
                                setModalState(() => isSubmitting = true);
                                try {
                                  final String adminEmail = FirebaseAuth
                                      .instance.currentUser?.email ??
                                      'admin';
                                  await _checkoutRepo
                                      .verifyOrderTransferOrDeposit(
                                    orderId: order.id,
                                    verifiedBy: adminEmail,
                                    treasuryAccount: selectedAccount,
                                    verificationNote:
                                    noteController.text.trim(),
                                  );
                                  if (ctx.mounted) {
                                    Navigator.pop(ctx, true);
                                  }
                                } catch (e) {
                                  if (ctx.mounted) {
                                    setModalState(
                                          () => isSubmitting = false,
                                    );
                                    _showSnack(
                                      e.toString().replaceFirst(
                                        RegExp(r'^Exception:\s*'),
                                        '',
                                      ),
                                      isError: true,
                                    );
                                  }
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: successGreen,
                                foregroundColor: Colors.white,
                                padding:
                                const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: isSubmitting
                                  ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                                  : const Icon(Icons.check_circle_rounded),
                              label: Text(
                                isArabic
                                    ? 'اعتماد وترحيل للخزينة'
                                    : 'Approve & Post',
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
          },
        );
      },
    );

    _disposeControllersSafely([noteController]);

    if (verified == true && mounted) {
      _showSnack(
        isArabic
            ? 'تم اعتماد التحويل وترحيله للخزينة بنجاح ✅'
            : 'Transfer verified and posted to treasury ✅',
      );
      context.read<AdminOrdersCubit>().fetchAllOrders();
      return true;
    }
    return false;
  }

  /// Modal تسجيل السيريال نمبر للأصناف فوق السقف وقت التجهيز
  Future<bool> _openSerialNumbersModal({
    required OrderModel order,
    required CheckoutStringList existingSerials,
    bool isMandatoryGate = false,
  }) async {
    final bool isArabic = context.isArabicRead;
    final CheckoutStringList slotLabels = [];

    for (final item in order.items) {
      final bool aboveThreshold = _serialRequiredThresholdEgp <= 0 ||
          item.unitPrice >= _serialRequiredThresholdEgp;
      if (!aboveThreshold && _orderRequiresSerial(order)) continue;

      final int units = item.quantity > 0 ? item.quantity : 1;
      for (int i = 0; i < units && slotLabels.length < 20; i++) {
        slotLabels.add(
          units > 1 ? '${item.name} (#${i + 1})' : item.name,
        );
      }
    }

    if (slotLabels.isEmpty) {
      slotLabels.add(
        isArabic ? 'السيريال نمبر للطلب' : 'Order Serial Number',
      );
    }

    final List<TextEditingController> controllers = [];
    for (int i = 0; i < slotLabels.length; i++) {
      final String prefill = i < existingSerials.length
          ? existingSerials[i]
          : '';
      controllers.add(TextEditingController(text: prefill));
    }

    bool isSaving = false;
    String? inlineError;

    final bool? saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Directionality(
              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.82,
                ),
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.of(ctx).viewInsets.bottom + 20,
                ),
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
                          Icons.qr_code_scanner_rounded,
                          color: brandOrange,
                          size: 26,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isArabic
                                ? 'تسجيل السيريال نمبر (وقت التجهيز)'
                                : 'Record Serial Numbers (Packing)',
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
                    const SizedBox(height: 6),
                    Text(
                      _serialRequiredThresholdEgp > 0
                          ? (isArabic
                          ? 'إلزامي للأصناف بسعر ${context.fmtNum(_serialRequiredThresholdEgp.toStringAsFixed(0))} ج.م فأكثر لحماية الضمان والمرتجعات.'
                          : 'Required for items priced at ${_serialRequiredThresholdEgp.toStringAsFixed(0)} EGP or above.')
                          : (isArabic
                          ? 'سجّل السيريال نمبر لحفظه على الفاتورة ومطابقته عند المرتجع.'
                          : 'Save serial numbers on the order for return verification.'),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                    const Divider(height: 18),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          children: List.generate(slotLabels.length, (idx) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: TextField(
                                controller: controllers[idx],
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                ),
                                decoration: InputDecoration(
                                  labelText: slotLabels[idx],
                                  hintText: isArabic
                                      ? 'أدخل السيريال نمبر S/N...'
                                      : 'Enter Serial Number S/N...',
                                  labelStyle: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                  ),
                                  prefixIcon: Icon(
                                    Icons.confirmation_number_outlined,
                                    color: brandOrange,
                                    size: 19,
                                  ),
                                  filled: true,
                                  fillColor: const Color(0xFFF5F7FA),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                    ),
                    if (inlineError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        inlineError!,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.red.shade700,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: isSaving
                                ? null
                                : () => Navigator.pop(ctx, false),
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
                            onPressed: isSaving
                                ? null
                                : () async {
                              final CheckoutStringList entered =
                              controllers
                                  .map((c) => c.text.trim())
                                  .where((s) => s.isNotEmpty)
                                  .toList();

                              if (isMandatoryGate &&
                                  entered.length < slotLabels.length) {
                                setModalState(() {
                                  inlineError = isArabic
                                      ? 'برجاء إدخال السيريال نمبر لجميع القطع المطلوبة (${context.fmtNum(slotLabels.length)}) قبل المتابعة.'
                                      : 'Please enter serial numbers for all ${slotLabels.length} required items.';
                                });
                                return;
                              }

                              setModalState(() {
                                isSaving = true;
                                inlineError = null;
                              });
                              try {
                                await _checkoutRepo
                                    .updateOrderSerialNumbers(
                                  orderId: order.id,
                                  serialNumbers: entered,
                                );
                                if (ctx.mounted) {
                                  Navigator.pop(ctx, true);
                                }
                              } catch (e) {
                                if (ctx.mounted) {
                                  setModalState(() {
                                    isSaving = false;
                                    inlineError = e
                                        .toString()
                                        .replaceFirst(
                                      RegExp(r'^Exception:\s*'),
                                      '',
                                    );
                                  });
                                }
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: brandOrange,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: isSaving
                                ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                                : const Icon(Icons.save_rounded),
                            label: Text(
                              isArabic ? 'حفظ السيريال' : 'Save Serials',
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
            );
          },
        );
      },
    );

    _disposeControllersSafely(controllers);

    if (saved == true && mounted) {
      _showSnack(
        isArabic
            ? 'تم حفظ السيريال نمبر على الطلب بنجاح ✅'
            : 'Serial numbers saved successfully ✅',
      );
      return true;
    }
    return false;
  }

  void _showArchiveConfirmationDialog(String actionType) {
    if (!mounted) return;
    final bool isArabic = context.isArabicRead;
    showDialog<void>(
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
          final List<QueryDocumentSnapshot> activeOnDemandDocs =
          (onDemandSnap.data?.docs ?? []).where((doc) {
            final Object? raw = doc.data();
            final JsonMap data =
            raw is Map ? JsonMap.from(raw) : const <String, dynamic>{};
            final String st = (data['status'] ?? '').toString().toLowerCase();
            return data['isArchived'] != true &&
                st != 'delivered' &&
                st != 'cancelled' &&
                st != 'returned';
          }).toList()
            ..sort((a, b) {
              final Object? rawA = a.data();
              final Object? rawB = b.data();
              final int timeA = rawA is Map
                  ? (_parseDate(rawA['createdAt'])
                  ?.millisecondsSinceEpoch ??
                  0)
                  : 0;
              final int timeB = rawB is Map
                  ? (_parseDate(rawB['createdAt'])
                  ?.millisecondsSinceEpoch ??
                  0)
                  : 0;
              return timeB.compareTo(timeA);
            });

          return BlocConsumer<AdminOrdersCubit, AdminOrdersState>(
            listener: (context, state) {
              if (state is AdminOrdersError) {
                _showSnack(state.error, isError: true);
              }
            },
            builder: (context, state) {
              final int stockActiveCount = state is AdminOrdersLoaded
                  ? state.orders
                  .where(
                    (order) =>
                order.status != 'Delivered' &&
                    order.status != 'Cancelled',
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

    final List<OrderModel> orders = state.orders.where((order) {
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
        final OrderModel order = orders[index];
        return _buildStockOrderCard(order, isArabic);
      },
    );
  }

  Widget _buildStockOrderCard(OrderModel order, bool isArabic) {
    final String datePrefix =
        '${order.date.year.toString().substring(2)}-${order.date.month.toString().padLeft(2, '0')}-${order.date.day.toString().padLeft(2, '0')}';

    final String displayOrderNumber = order.orderNumber > 0
        ? 'ORD-[$datePrefix]-${order.orderNumber}'
        : 'ORD-${order.id.substring(0, order.id.length > 6 ? 6 : order.id.length).toUpperCase()}';

    final String formattedDate = context.fmtNum(
      '${order.date.day}/${order.date.month}/${order.date.year}',
    );

    final String displayPaymentMethod = _localizePaymentMethod(
      order.paymentMethod,
      isArabic,
    );

    final String rawAddress = order.address;
    String extractedName = '';
    final RegExp regExp = RegExp(r'\(([^)]+)\)');
    final RegExpMatch? match = regExp.firstMatch(rawAddress);
    if (match != null && match.groupCount >= 1) {
      final String insideBracket = match.group(1)!;
      extractedName = insideBracket.contains('-')
          ? insideBracket.split('-')[0].trim()
          : insideBracket.trim();
    }

    String cleanAddress =
    rawAddress.replaceAll(regExp, '').replaceAll('-', '').trim();
    if (cleanAddress.isEmpty) {
      cleanAddress = rawAddress;
    }

    final bool serialRequired = _orderRequiresSerial(order);
    final int requiredSerialsCount = _requiredSerialCount(order);

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('orders')
          .doc(order.id)
          .snapshots(),
      builder: (context, snapshot) {
        final Object? rawDoc = snapshot.data?.data();
        final JsonMap orderDocData =
        rawDoc is Map ? JsonMap.from(rawDoc) : <String, dynamic>{};

        final String liveStatus =
        (orderDocData['status'] ?? order.status).toString();
        const CheckoutStringList validStatuses = [
          'Pending Transfer Review',
          'Pending',
          'Processing',
          'Waybill',
          'Shipped',
          'Delivered',
          'Cancelled',
        ];
        final String currentStatus =
        validStatuses.contains(liveStatus) ? liveStatus : 'Pending';
        final JsonMap currentStatusConfig =
        _getStatusConfig(currentStatus, isArabic);

        final String companionCode =
        (orderDocData['linkedOnDemandOrderCode'] ?? '').toString().trim();
        final bool combineShip =
            orderDocData['combineWithOnDemandShipment'] != false;

        final double depositAmount = _toDouble(orderDocData['depositAmount']);
        final double shippingCharged =
        _toDouble(orderDocData['shippingFeeCharged']);
        final double remainingCod =
        _toDouble(orderDocData['remainingCodAmount']);
        final String depositRef =
        (orderDocData['depositReference'] ?? '').toString().trim();

        final bool isElectronic =
        CheckoutRepo.isElectronicTransferMethod(order.paymentMethod);
        final bool hasExplicitVerifyField =
        orderDocData.containsKey('transferVerified');
        final bool isTransferVerified = hasExplicitVerifyField
            ? orderDocData['transferVerified'] == true
            : (!isElectronic && depositAmount <= 0);
        final bool needsTransferApproval =
            (isElectronic || depositAmount > 0) && !isTransferVerified;

        final CheckoutStringList savedSerials =
        _parseSerialNumbers(orderDocData['serialNumbers']);
        final bool isMissingRequiredSerials =
            serialRequired && savedSerials.length < requiredSerialsCount;

        String customerName = extractedName;
        if (customerName.isEmpty && orderDocData['shippingAddress'] is Map) {
          final Map addr = orderDocData['shippingAddress'] as Map;
          customerName =
              '${addr['fullName'] ?? addr['firstName'] ?? ''} ${addr['lastName'] ?? ''}'
                  .trim();
        }
        if (customerName.isEmpty) {
          customerName = (orderDocData['userName'] ??
              orderDocData['customerName'] ??
              orderDocData['name'] ??
              '')
              .toString()
              .trim();
        }
        if (customerName.isEmpty) {
          customerName = isArabic ? 'عميل أونلاين' : 'Online Customer';
        }

        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: needsTransferApproval ? Colors.deepOrange : brandOrange,
              width: needsTransferApproval ? 2.0 : 1.5,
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
                        color: brandOrange.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        displayPaymentMethod,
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
                const Divider(height: 18),

                // بانر اعتماد التحويل البنكي / إنستا باي / المحفظة أو العربون
                if (needsTransferApproval) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: Colors.deepOrange.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.deepOrange.shade400,
                        width: 1.3,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.pending_actions_rounded,
                              color: Colors.deepOrange.shade700,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                isArabic
                                    ? 'تحويل/عربون بانتظار مراجعة واعتماد الأدمن${depositRef.isNotEmpty ? ' (مرجع: $depositRef)' : ''}'
                                    : 'Transfer/Deposit pending admin verification${depositRef.isNotEmpty ? ' (Ref: $depositRef)' : ''}',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: Colors.deepOrange.shade900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 38,
                          child: ElevatedButton.icon(
                            onPressed: () => _openVerifyTransferModal(
                              order: order,
                              orderDocData: orderDocData,
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.deepOrange.shade700,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(
                              Icons.verified_rounded,
                              size: 17,
                            ),
                            label: Text(
                              isArabic
                                  ? 'اعتماد التحويل وترحيله للخزينة'
                                  : 'Verify Transfer & Post to Treasury',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else if (isElectronic || depositAmount > 0) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.green.shade400),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.verified_rounded,
                          size: 17,
                          color: Colors.green.shade700,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            depositAmount > 0
                                ? (isArabic
                                ? 'عربون معتمد: ${context.fmtNum(depositAmount.toStringAsFixed(0))} ج • المتبقي COD: ${context.fmtNum(remainingCod.toStringAsFixed(0))} ج'
                                : 'Verified Deposit: ${depositAmount.toStringAsFixed(0)} EGP • Remaining COD: ${remainingCod.toStringAsFixed(0)} EGP')
                                : (isArabic
                                ? 'تم اعتماد التحويل الإلكتروني وترحيله للخزينة ✅'
                                : 'Electronic transfer verified & posted ✅'),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: Colors.green.shade800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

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
                      border: Border.all(color: brandOrange, width: 1.1),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.hub_rounded, size: 17, color: brandOrange),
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

                // شريط السيريال نمبر (عند التجهيز للأصناف فوق السقف أو التوثيق الاختياري)
                const SizedBox(height: 10),
                InkWell(
                  onTap: () => _openSerialNumbersModal(
                    order: order,
                    existingSerials: savedSerials,
                    isMandatoryGate: false,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isMissingRequiredSerials
                          ? Colors.amber.shade50
                          : (savedSerials.isNotEmpty
                          ? Colors.green.shade50
                          : const Color(0xFFF4F7FB)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isMissingRequiredSerials
                            ? brandOrange
                            : (savedSerials.isNotEmpty
                            ? Colors.green.shade400
                            : Colors.grey.shade300),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.qr_code_2_rounded,
                          size: 18,
                          color: isMissingRequiredSerials
                              ? Colors.orange.shade800
                              : (savedSerials.isNotEmpty
                              ? Colors.green.shade700
                              : primaryNavy),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            savedSerials.isNotEmpty
                                ? (isArabic
                                ? 'السيريال المسجل (${context.fmtNum(savedSerials.length)}): ${savedSerials.join(' • ')}'
                                : 'Serials (${savedSerials.length}): ${savedSerials.join(' • ')}')
                                : (isMissingRequiredSerials
                                ? (isArabic
                                ? 'مطلوب تسجيل السيريال نمبر (${context.fmtNum(requiredSerialsCount)} قطعة فوق السقف) وقت التجهيز'
                                : 'Serial required ($requiredSerialsCount items above threshold)')
                                : (isArabic
                                ? 'تسجيل السيريال نمبر (اختياري)'
                                : 'Record Serial Numbers (Optional)')),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: isMissingRequiredSerials
                                  ? Colors.orange.shade900
                                  : (savedSerials.isNotEmpty
                                  ? Colors.green.shade800
                                  : primaryNavy),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isArabic ? 'تعديل' : 'Edit',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: brandOrange,
                          ),
                        ),
                      ],
                    ),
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
                      if (shippingCharged > 0) ...[
                        const SizedBox(width: 10),
                        Text(
                          isArabic
                              ? '(شامل شحن ${context.fmtNum(shippingCharged.toStringAsFixed(0))} ج)'
                              : '(incl. ${shippingCharged.toStringAsFixed(0)} shipping)',
                          style: const TextStyle(
                            color: Colors.black54,
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ],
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
                          context: context,
                          order: order,
                          currentStatus: currentStatus,
                          orderDocData: orderDocData,
                          needsTransferApproval: needsTransferApproval,
                          savedSerials: savedSerials,
                          isMissingRequiredSerials: isMissingRequiredSerials,
                        ),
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

  JsonMap _getOnDemandStatusConfig(String status, bool isArabic) {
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
          'text':
          isArabic ? 'أكد المورد — بانتظار العميل' : 'Supplier Confirmed',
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
              final QueryDocumentSnapshot doc = docs[index];
              final Object? raw = doc.data();
              final JsonMap data = raw is Map
                  ? JsonMap.from(raw)
                  : const <String, dynamic>{};
              final int orderNum =
                  (data['orderNumber'] as num?)?.toInt() ?? 0;
              final String code = orderNum > 0
                  ? 'OD-$orderNum'
                  : 'OD-${doc.id.substring(0, doc.id.length > 6 ? 6 : doc.id.length).toUpperCase()}';
              final String status =
              (data['status'] ?? 'pending').toString();
              final JsonMap statusConfig =
              _getOnDemandStatusConfig(status, isArabic);
              final Color statusColor = statusConfig['color'] as Color;
              final String customerName = (data['customerName'] ??
                  data['clientName'] ??
                  (isArabic ? 'عميل أونلاين' : 'Online Customer'))
                  .toString()
                  .trim();
              final String phone =
              (data['customerPhone'] ?? data['phone'] ?? '')
                  .toString()
                  .trim();
              final String supplierName =
              (data['activeSupplierName'] ?? '').toString().trim();
              final double totalSell = _toDouble(
                data['totalSellingAmount'] ?? data['totalAmount'],
              );
              final List<dynamic> items = (data['items'] is List)
                  ? data['items'] as List<dynamic>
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
                                color:
                                statusColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color:
                                  statusColor.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Text(
                                statusConfig['text'] as String,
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
                                final Map m =
                                rawItem is Map ? rawItem : const {};
                                final int qty =
                                    (m['quantity'] as num?)?.toInt() ?? 1;
                                final String name = (m['productName'] ??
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

  JsonMap _getStatusConfig(String status, bool isArabic) {
    switch (status) {
      case 'Pending Transfer Review':
        return {
          'text':
          isArabic ? 'بانتظار مراجعة التحويل' : 'Pending Transfer Review',
          'color': Colors.deepOrange,
        };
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

  void _showStatusModal({
    required BuildContext context,
    required OrderModel order,
    required String currentStatus,
    required JsonMap orderDocData,
    required bool needsTransferApproval,
    required CheckoutStringList savedSerials,
    required bool isMissingRequiredSerials,
  }) {
    final bool isArabic = context.isArabicRead;
    const CheckoutStringList statuses = [
      'Pending Transfer Review',
      'Pending',
      'Processing',
      'Waybill',
      'Shipped',
      'Delivered',
      'Cancelled',
    ];
    final AdminOrdersCubit adminOrdersCubit = context.read<AdminOrdersCubit>();

    showModalBottomSheet<void>(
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
                    final JsonMap config = _getStatusConfig(status, isArabic);
                    final Color statusColor = config['color'] as Color;
                    final bool isSelected = currentStatus == status;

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
                      onTap: () async {
                        Navigator.pop(bottomSheetContext);
                        if (isSelected) return;

                        final bool isForwardPackingStatus =
                            status == 'Processing' ||
                                status == 'Waybill' ||
                                status == 'Shipped' ||
                                status == 'Delivered';

                        // بوابة 1: منع التجهيز/الشحن قبل اعتماد التحويل البنكي أو العربون
                        if (needsTransferApproval && isForwardPackingStatus) {
                          final bool verifiedNow =
                          await _openVerifyTransferModal(
                            order: order,
                            orderDocData: orderDocData,
                          );
                          if (!verifiedNow || !mounted) return;
                        }

                        // بوابة 2: تسجيل السيريال نمبر الإجباري عند التجهيز للأصناف فوق السقف
                        if (isMissingRequiredSerials &&
                            isForwardPackingStatus) {
                          final bool serialsSaved =
                          await _openSerialNumbersModal(
                            order: order,
                            existingSerials: savedSerials,
                            isMandatoryGate: true,
                          );
                          if (!serialsSaved || !mounted) return;
                        }

                        if (!mounted) return;
                        adminOrdersCubit.updateStatus(order, status);

                        if (status == 'Delivered' || status == 'Cancelled') {
                          _showArchiveConfirmationDialog(status);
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