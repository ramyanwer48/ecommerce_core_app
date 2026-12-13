import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../../core/localization/locale_cubit.dart';

typedef TreasuryJsonMap = Map<String, dynamic>;
typedef TreasuryDocList = List<QueryDocumentSnapshot>;

class _TreasuryAccountMeta {
  final String key;
  final String labelAr;
  final String labelEn;
  final String ledgerAccountName;
  final IconData icon;
  final Color color;
  final bool isLiquidCash;

  const _TreasuryAccountMeta({
    required this.key,
    required this.labelAr,
    required this.labelEn,
    required this.ledgerAccountName,
    required this.icon,
    required this.color,
    required this.isLiquidCash,
  });
}

class _ExpenseCategoryMeta {
  final String key;
  final String labelAr;
  final String labelEn;
  final IconData icon;
  final Color color;

  const _ExpenseCategoryMeta({
    required this.key,
    required this.labelAr,
    required this.labelEn,
    required this.icon,
    required this.color,
  });
}

class _TreasuryMovementRow {
  final String id;
  final String note;
  final String partner;
  final String treasuryKey;
  final String type;
  final double amount;
  final bool isIncome;
  final bool isInternalTransfer;
  final DateTime date;

  const _TreasuryMovementRow({
    required this.id,
    required this.note,
    required this.partner,
    required this.treasuryKey,
    required this.type,
    required this.amount,
    required this.isIncome,
    required this.isInternalTransfer,
    required this.date,
  });
}

class TreasuryScreen extends StatefulWidget {
  const TreasuryScreen({super.key});

  @override
  State<TreasuryScreen> createState() => _TreasuryScreenState();
}

class _TreasuryScreenState extends State<TreasuryScreen>
    with SingleTickerProviderStateMixin {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;
  final Color successGreen = const Color(0xFF10B981);

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  static const List<_TreasuryAccountMeta> _treasuryAccounts = [
    _TreasuryAccountMeta(
      key: 'cash_drawer',
      labelAr: 'كاش الدرج',
      labelEn: 'Cash Drawer',
      ledgerAccountName: 'الخزينة (كاش)',
      icon: Icons.payments_rounded,
      color: Color(0xFF10B981),
      isLiquidCash: true,
    ),
    _TreasuryAccountMeta(
      key: 'bank_instapay',
      labelAr: 'بنك / إنستا باي',
      labelEn: 'Bank / InstaPay',
      ledgerAccountName: 'حساب إنستا باي / البنك',
      icon: Icons.account_balance_rounded,
      color: Color(0xFF1D4ED8),
      isLiquidCash: true,
    ),
    _TreasuryAccountMeta(
      key: 'e_wallet',
      labelAr: 'المحفظة الإلكترونية',
      labelEn: 'E-Wallet',
      ledgerAccountName: 'المحفظة الإلكترونية',
      icon: Icons.account_balance_wallet_rounded,
      color: Color(0xFFD97706),
      isLiquidCash: true,
    ),
    _TreasuryAccountMeta(
      key: 'courier_custody',
      labelAr: 'عهد شركات الشحن',
      labelEn: 'Couriers Custody',
      ledgerAccountName: 'عهد شركات الشحن',
      icon: Icons.local_shipping_rounded,
      color: Color(0xFF7C3AED),
      isLiquidCash: false,
    ),
    _TreasuryAccountMeta(
      key: 'runner_custody',
      labelAr: 'عهد المناديب',
      labelEn: 'Runners Custody',
      ledgerAccountName: 'عهد المناديب',
      icon: Icons.delivery_dining_rounded,
      color: Color(0xFF0891B2),
      isLiquidCash: false,
    ),
  ];

  static const List<_ExpenseCategoryMeta> _expenseCategories = [
    _ExpenseCategoryMeta(
      key: 'marketing_ads',
      labelAr: 'إعلانات وتسويق ممول',
      labelEn: 'Paid Ads & Marketing',
      icon: Icons.campaign_rounded,
      color: Color(0xFF2563EB),
    ),
    _ExpenseCategoryMeta(
      key: 'packaging_supplies',
      labelAr: 'تغليف ومطبوعات',
      labelEn: 'Packaging & Printing',
      icon: Icons.inventory_2_outlined,
      color: Color(0xFFD97706),
    ),
    _ExpenseCategoryMeta(
      key: 'shipping_rts',
      labelAr: 'شحن ومرتجعات RTS',
      labelEn: 'Shipping & RTS',
      icon: Icons.local_shipping_outlined,
      color: Color(0xFFDC2626),
    ),
    _ExpenseCategoryMeta(
      key: 'payment_fees',
      labelAr: 'عمولات دفع وتحصيل',
      labelEn: 'Payment & COD Fees',
      icon: Icons.percent_rounded,
      color: Color(0xFF7C3AED),
    ),
    _ExpenseCategoryMeta(
      key: 'marketing_gifts',
      labelAr: 'هدايا عملاء وعينات',
      labelEn: 'Client Gifts & Samples',
      icon: Icons.card_giftcard_rounded,
      color: Color(0xFF0D9488),
    ),
    _ExpenseCategoryMeta(
      key: 'admin_operations',
      labelAr: 'تشغيل وإدارة ومرافق',
      labelEn: 'Admin & Operations',
      icon: Icons.business_center_outlined,
      color: Color(0xFF475569),
    ),
  ];

  late TabController _tabController;
  DateTimeRange? _selectedDateRange;
  String _selectedTreasuryFilter = 'all';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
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

  void _handleBackNavigation(BuildContext context) {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacementNamed(context, '/admin');
    }
  }

  double _parseSafeDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString().trim()) ?? 0.0;
  }

  double _roundMoney(double value) {
    if (!value.isFinite) return 0.0;
    return (value * 100).round() / 100.0;
  }

  _TreasuryAccountMeta _getTreasuryMeta(String key) {
    return _treasuryAccounts.firstWhere(
          (acc) => acc.key == key,
      orElse: () => _treasuryAccounts.first,
    );
  }

  _ExpenseCategoryMeta _getExpenseCategoryMeta(String key) {
    return _expenseCategories.firstWhere(
          (cat) => cat.key == key,
      orElse: () => _expenseCategories.last,
    );
  }

  /// تصنيف اسم الحساب في القيد المزدوج إلى إحدى الخزائن الـ 5 (إن كان حساب خزينة/عهدة)
  String? _classifyTreasuryAccountName(String accountName) {
    final String lower = accountName.trim().toLowerCase();
    if (lower.isEmpty) return null;

    if (lower.contains('بانتظار مراجعة')) return null;

    if (lower.contains('عهدة شركة الشحن') ||
        lower.contains('عهد شركات الشحن') ||
        lower.contains('courier_custody')) {
      return 'courier_custody';
    }
    if (lower.contains('عهدة المندوب') ||
        lower.contains('عهد المناديب') ||
        lower.contains('runner_custody')) {
      return 'runner_custody';
    }
    if (lower.contains('إنستا باي') ||
        lower.contains('انستا باي') ||
        lower.contains('instapay') ||
        lower.contains('البنك') ||
        lower.contains('بنك') ||
        lower.contains('بوابة الدفع') ||
        lower.contains('paymob')) {
      return 'bank_instapay';
    }
    if (lower.contains('المحفظة الإلكترونية') ||
        lower.contains('محفظة إلكترونية') ||
        lower.contains('e_wallet') ||
        lower.contains('wallet')) {
      return 'e_wallet';
    }
    if (lower.contains('الخزينة') ||
        lower.contains('درج الكاشير') ||
        lower.contains('كاش الدرج') ||
        lower.contains('cash_drawer')) {
      return 'cash_drawer';
    }
    return null;
  }

  /// استنتاج مفتاح بند المصروف من الحقول أو نص الحساب
  String _resolveExpenseCategoryKey(TreasuryJsonMap data, [String account = '']) {
    final String explicit =
    (data['expenseCategory'] ?? '').toString().trim().toLowerCase();
    for (final cat in _expenseCategories) {
      if (cat.key == explicit) return cat.key;
    }

    final String text =
    '${data['category'] ?? ''} ${data['note'] ?? ''} ${data['description'] ?? ''} $account'
        .toLowerCase();
    if (text.contains('إعلان') ||
        text.contains('اعلان') ||
        text.contains('فيسبوك') ||
        text.contains('ممول') ||
        text.contains('ads')) {
      return 'marketing_ads';
    }
    if (text.contains('تغليف') ||
        text.contains('فلاير') ||
        text.contains('استيكر') ||
        text.contains('ستيكر') ||
        text.contains('مطبوع') ||
        text.contains('packaging')) {
      return 'packaging_supplies';
    }
    if (text.contains('شحن') ||
        text.contains('نولون') ||
        text.contains('rts') ||
        text.contains('فرق وزن') ||
        text.contains('مرتجعات شحن')) {
      return 'shipping_rts';
    }
    if (text.contains('عمول') ||
        text.contains('تحصيل') ||
        text.contains('cod') ||
        text.contains('بوابة دفع') ||
        text.contains('commission')) {
      return 'payment_fees';
    }
    if (text.contains('هدي') ||
        text.contains('هدايا') ||
        text.contains('عين') ||
        text.contains('gift')) {
      return 'marketing_gifts';
    }
    return 'admin_operations';
  }

  void _showCustomSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isError ? Icons.error_outline : Icons.check_circle_outline,
              color: Colors.white,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: isError ? Colors.red.shade800 : Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.only(bottom: 20, left: 20, right: 20),
        duration: const Duration(seconds: 3),
        elevation: 6,
      ),
    );
  }

  Future<void> _pickDateRange() async {
    final bool isArabic = context.isArabicRead;
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      initialDateRange: _selectedDateRange,
      firstDate: DateTime(2023),
      lastDate: DateTime.now(),
      builder: (context, child) => Theme(
        data: ThemeData.light().copyWith(
          colorScheme: ColorScheme.light(
            primary: brandOrange,
            onPrimary: Colors.white,
            onSurface: primaryNavy,
          ),
        ),
        child: Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: child!,
        ),
      ),
    );
    if (picked != null) {
      setState(() => _selectedDateRange = picked);
    }
  }

  bool _isWithinDateRange(Timestamp? timestamp) {
    if (_selectedDateRange == null || timestamp == null) return true;
    final DateTime dt = timestamp.toDate();
    final DateTime justDt = DateTime(dt.year, dt.month, dt.day);
    final DateTime start = DateTime(
      _selectedDateRange!.start.year,
      _selectedDateRange!.start.month,
      _selectedDateRange!.start.day,
    );
    final DateTime end = DateTime(
      _selectedDateRange!.end.year,
      _selectedDateRange!.end.month,
      _selectedDateRange!.end.day,
    );
    return !(justDt.isBefore(start) || justDt.isAfter(end));
  }

  /// نافذة التحويل الداخلي بين الخزائن الـ 5 (Modal — قيد مزدوج متوازن بلا تأثير على الأرباح)
  void _showInternalTransferSheet() {
    final bool isArabic = context.isArabicRead;
    final TextEditingController amountCtrl = TextEditingController();
    final TextEditingController noteCtrl = TextEditingController();
    String fromKey = 'cash_drawer';
    String toKey = 'bank_instapay';
    bool isSaving = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          Widget buildAccountSelector({
            required String title,
            required String selectedKey,
            required ValueChanged<String> onSelected,
          }) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                    color: primaryNavy,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _treasuryAccounts.map((acc) {
                    final bool active = acc.key == selectedKey;
                    return InkWell(
                      onTap: isSaving ? null : () => onSelected(acc.key),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: active
                              ? acc.color.withValues(alpha: 0.14)
                              : const Color(0xFFF5F7FA),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: active ? acc.color : Colors.grey.shade300,
                            width: active ? 1.5 : 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(acc.icon, size: 15, color: acc.color),
                            const SizedBox(width: 5),
                            Text(
                              isArabic ? acc.labelAr : acc.labelEn,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: active ? acc.color : primaryNavy,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            );
          }

          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.88,
              ),
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
                left: 20,
                right: 20,
                top: 16,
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
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: primaryNavy.withValues(alpha: 0.08),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.swap_horiz_rounded,
                                color: brandOrange,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              isArabic
                                  ? 'تحويل داخلي بين الخزائن'
                                  : 'Internal Treasury Transfer',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                color: primaryNavy,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.grey),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const Divider(),
                    const SizedBox(height: 6),
                    buildAccountSelector(
                      title: isArabic ? 'من خزينة / عهدة:' : 'From Account:',
                      selectedKey: fromKey,
                      onSelected: (k) => setSheetState(() => fromKey = k),
                    ),
                    const SizedBox(height: 14),
                    buildAccountSelector(
                      title: isArabic ? 'إلى خزينة / عهدة:' : 'To Account:',
                      selectedKey: toKey,
                      onSelected: (k) => setSheetState(() => toKey = k),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: amountCtrl,
                      keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [_decimalFormatter],
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: primaryNavy,
                      ),
                      decoration: InputDecoration(
                        labelText: isArabic
                            ? 'المبلغ المحوّل (ج.م)'
                            : 'Transfer Amount (EGP)',
                        labelStyle: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                        ),
                        prefixIcon: const Icon(Icons.payments_outlined),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: brandOrange, width: 2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      style: const TextStyle(fontFamily: 'Cairo', fontSize: 13),
                      decoration: InputDecoration(
                        labelText: isArabic
                            ? 'بيان التحويل / المرجع (اختياري)'
                            : 'Transfer Note / Reference (Optional)',
                        labelStyle: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12.5,
                        ),
                        prefixIcon: const Icon(Icons.notes_rounded),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryNavy,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: isSaving
                          ? null
                          : () async {
                        final double amount = _roundMoney(
                          _parseSafeDouble(amountCtrl.text),
                        );
                        if (amount <= 0) {
                          _showCustomSnackBar(
                            isArabic
                                ? 'أدخل مبلغ التحويل بشكل صحيح'
                                : 'Enter a valid transfer amount',
                            isError: true,
                          );
                          return;
                        }
                        if (fromKey == toKey) {
                          _showCustomSnackBar(
                            isArabic
                                ? 'لا يمكن التحويل لنفس الخزينة، اختر خزينة مختلفة'
                                : 'Source and target accounts must differ',
                            isError: true,
                          );
                          return;
                        }

                        setSheetState(() => isSaving = true);
                        try {
                          final _TreasuryAccountMeta fromMeta =
                          _getTreasuryMeta(fromKey);
                          final _TreasuryAccountMeta toMeta =
                          _getTreasuryMeta(toKey);
                          final Timestamp nowTs = Timestamp.now();
                          final String userNote = noteCtrl.text.trim();
                          final String desc =
                              'تحويل داخلي من ${fromMeta.labelAr} إلى ${toMeta.labelAr}${userNote.isNotEmpty ? ' ($userNote)' : ''}';

                          final DocumentReference ledgerRef =
                          _firestore.collection('ledger_entries').doc();
                          await ledgerRef.set({
                            'id': ledgerRef.id,
                            'date': nowTs,
                            'timestamp': nowTs,
                            'type': 'internal_transfer',
                            'transactionType': 'treasury_transfer',
                            'sourceTrack': 'shared_treasury',
                            'fromTreasury': fromKey,
                            'toTreasury': toKey,
                            'treasuryAccount': toKey,
                            'amount': amount,
                            'totalDebit': amount,
                            'totalCredit': amount,
                            'note': desc,
                            'description': desc,
                            'partnerName':
                            '${fromMeta.labelAr} ← ${toMeta.labelAr}',
                            'performedBy':
                            _auth.currentUser?.email ?? 'admin',
                            'entries': [
                              {
                                'account': toMeta.ledgerAccountName,
                                'debit': amount,
                                'credit': 0.0,
                              },
                              {
                                'account': fromMeta.ledgerAccountName,
                                'debit': 0.0,
                                'credit': amount,
                              },
                            ],
                          });

                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            _showCustomSnackBar(
                              isArabic
                                  ? 'تم تنفيذ التحويل الداخلي وتحديث الخزائن بنجاح ✅'
                                  : 'Internal transfer completed ✅',
                            );
                          }
                        } catch (e) {
                          if (sheetCtx.mounted) {
                            setSheetState(() => isSaving = false);
                          }
                          _showCustomSnackBar(
                            isArabic
                                ? 'حدث خطأ أثناء التحويل'
                                : 'Transfer failed',
                            isError: true,
                          );
                        }
                      },
                      icon: isSaving
                          ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                          : Icon(Icons.swap_horiz_rounded, color: brandOrange),
                      label: Text(
                        isArabic
                            ? 'تأكيد التحويل الداخلي'
                            : 'Confirm Internal Transfer',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(() => _disposeControllersSafely([amountCtrl, noteCtrl]));
  }

  /// نافذة تسجيل مصروف جديد بالبنود الـ 6 القياسية واختيار الخزينة المستقطَع منها
  void _showAddExpenseSheet() {
    final bool isArabic = context.isArabicRead;
    final TextEditingController amountCtrl = TextEditingController();
    final TextEditingController noteCtrl = TextEditingController();
    String selectedCategoryKey = 'admin_operations';
    String selectedTreasuryKey = 'cash_drawer';
    bool isSaving = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final List<_TreasuryAccountMeta> liquidAccounts = _treasuryAccounts
              .where((acc) => acc.isLiquidCash)
              .toList();

          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.90,
              ),
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
                left: 20,
                right: 20,
                top: 16,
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
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.red.shade50,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.money_off_rounded,
                                color: Colors.red,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              isArabic
                                  ? 'تسجيل مصروف تشغيلي (6 بنود)'
                                  : 'Record Expense (6 Categories)',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                color: primaryNavy,
                                fontSize: 15.5,
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.grey),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const Divider(),
                    const SizedBox(height: 8),

                    // اختيار بند المصروف من البنود الـ 6
                    Text(
                      isArabic ? 'بند المصروف القياسي:' : 'Expense Category:',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                        color: primaryNavy,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _expenseCategories.map((cat) {
                        final bool active = cat.key == selectedCategoryKey;
                        return InkWell(
                          onTap: isSaving
                              ? null
                              : () => setSheetState(
                                () => selectedCategoryKey = cat.key,
                          ),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? cat.color.withValues(alpha: 0.14)
                                  : const Color(0xFFF5F7FA),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color:
                                active ? cat.color : Colors.grey.shade300,
                                width: active ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(cat.icon, size: 15, color: cat.color),
                                const SizedBox(width: 5),
                                Text(
                                  isArabic ? cat.labelAr : cat.labelEn,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                    color: active ? cat.color : primaryNavy,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),

                    // اختيار الخزينة التي يُصرف منها المصروف
                    Text(
                      isArabic ? 'الخزينة المصروف منها:' : 'Paid From Treasury:',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                        color: primaryNavy,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: liquidAccounts.map((acc) {
                        final bool active = acc.key == selectedTreasuryKey;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: InkWell(
                              onTap: isSaving
                                  ? null
                                  : () => setSheetState(
                                    () => selectedTreasuryKey = acc.key,
                              ),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                  horizontal: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: active
                                      ? primaryNavy
                                      : const Color(0xFFF5F7FA),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: active
                                        ? brandOrange
                                        : Colors.grey.shade300,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Icon(
                                      acc.icon,
                                      size: 16,
                                      color: active ? brandOrange : acc.color,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      isArabic ? acc.labelAr : acc.labelEn,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                        color: active
                                            ? Colors.white
                                            : primaryNavy,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),

                    TextField(
                      controller: amountCtrl,
                      keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [_decimalFormatter],
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: Colors.red,
                      ),
                      textAlign: TextAlign.center,
                      decoration: InputDecoration(
                        labelText: isArabic ? 'المبلغ (ج.م)' : 'Amount (EGP)',
                        labelStyle: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                          const BorderSide(color: Colors.red, width: 2),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        prefixIcon: const Icon(Icons.attach_money),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      style: const TextStyle(fontFamily: 'Cairo'),
                      decoration: InputDecoration(
                        labelText: isArabic
                            ? 'تفاصيل المصروف والبيان *'
                            : 'Expense Details & Note *',
                        hintText: isArabic
                            ? 'مثال: حملة فيسبوك، بابل رول، كهرباء...'
                            : 'e.g., Facebook Ads, Bubble wrap, Electricity...',
                        labelStyle: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                          const BorderSide(color: Colors.red, width: 2),
                        ),
                        prefixIcon: const Icon(Icons.notes),
                      ),
                    ),
                    const SizedBox(height: 20),

                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red.shade600,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: isSaving
                          ? null
                          : () async {
                        final double amount = _roundMoney(
                          _parseSafeDouble(amountCtrl.text),
                        );
                        final String note = noteCtrl.text.trim();

                        if (amount <= 0 || note.isEmpty) {
                          _showCustomSnackBar(
                            isArabic
                                ? 'يرجى إدخال المبلغ والبيان'
                                : 'Please enter amount and note',
                            isError: true,
                          );
                          return;
                        }

                        setSheetState(() => isSaving = true);
                        try {
                          final _ExpenseCategoryMeta catMeta =
                          _getExpenseCategoryMeta(
                            selectedCategoryKey,
                          );
                          final _TreasuryAccountMeta treasuryMeta =
                          _getTreasuryMeta(selectedTreasuryKey);
                          final Timestamp nowTs = Timestamp.now();

                          final WriteBatch batch = _firestore.batch();
                          final DocumentReference ledgerRef = _firestore
                              .collection('ledger_entries')
                              .doc();
                          final DocumentReference expenseRef = _firestore
                              .collection('expenses')
                              .doc(ledgerRef.id);

                          final TreasuryJsonMap expenseData = {
                            'id': ledgerRef.id,
                            'type': 'expense',
                            'transactionType': 'expense',
                            'sourceTrack': 'shared_operations',
                            'expenseCategory': catMeta.key,
                            'category': catMeta.labelAr,
                            'treasuryAccount': treasuryMeta.key,
                            'amount': amount,
                            'totalDebit': amount,
                            'totalCredit': amount,
                            'date': nowTs,
                            'timestamp': nowTs,
                            'note': note,
                            'description':
                            '${catMeta.labelAr}: $note (${treasuryMeta.labelAr})',
                            'partnerName': catMeta.labelAr,
                            'performedBy':
                            _auth.currentUser?.email ?? 'admin',
                            'isReversed': false,
                            'entries': [
                              {
                                'account': 'مصروف: ${catMeta.labelAr}',
                                'debit': amount,
                                'credit': 0.0,
                              },
                              {
                                'account': treasuryMeta.ledgerAccountName,
                                'debit': 0.0,
                                'credit': amount,
                              },
                            ],
                          };

                          batch.set(ledgerRef, expenseData);
                          batch.set(expenseRef, expenseData);
                          await batch.commit();

                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            _showCustomSnackBar(
                              isArabic
                                  ? 'تم تسجيل المصروف (${catMeta.labelAr}) وخصمه من ${treasuryMeta.labelAr} ✅'
                                  : 'Expense recorded & deducted from ${treasuryMeta.labelEn} ✅',
                            );
                          }
                        } catch (_) {
                          if (sheetContext.mounted) {
                            setSheetState(() => isSaving = false);
                          }
                          _showCustomSnackBar(
                            isArabic
                                ? 'حدث خطأ أثناء الحفظ'
                                : 'Error while saving',
                            isError: true,
                          );
                        }
                      },
                      child: isSaving
                          ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                          : Text(
                        isArabic
                            ? 'حفظ وخصم من الخزينة المختارة'
                            : 'Save & Deduct from Treasury',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 15.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(() => _disposeControllersSafely([amountCtrl, noteCtrl]));
  }

  /// عكس مصروف مسجل بقيد عكسي رسمي بدون حذف السجل التاريخي
  Future<void> _reverseExpenseEntry(
      String docId,
      TreasuryJsonMap expenseData,
      ) async {
    final bool isArabic = context.isArabicRead;
    final double amount = _roundMoney(_parseSafeDouble(expenseData['amount']));
    if (amount <= 0) return;

    final String catKey = _resolveExpenseCategoryKey(expenseData);
    final _ExpenseCategoryMeta catMeta = _getExpenseCategoryMeta(catKey);
    final String treasuryKey =
    (expenseData['treasuryAccount'] ?? 'cash_drawer').toString();
    final _TreasuryAccountMeta treasuryMeta = _getTreasuryMeta(treasuryKey);
    final bool isNonCash = expenseData['isNonCashStockIssue'] == true;
    final Timestamp nowTs = Timestamp.now();

    try {
      final DocumentReference origLedgerRef =
      _firestore.collection('ledger_entries').doc(docId);
      final DocumentReference origExpenseRef =
      _firestore.collection('expenses').doc(docId);
      final DocumentReference revLedgerRef =
      _firestore.collection('ledger_entries').doc('rev_exp_$docId');

      await _firestore.runTransaction((tx) async {
        final DocumentSnapshot origSnap = await tx.get(origLedgerRef);
        final DocumentSnapshot origExpSnap = await tx.get(origExpenseRef);
        final DocumentSnapshot revSnap = await tx.get(revLedgerRef);

        if (revSnap.exists) {
          throw Exception('تم عكس هذا المصروف مسبقاً');
        }
        if (origSnap.exists && origSnap.data() is Map) {
          final TreasuryJsonMap data =
          TreasuryJsonMap.from(origSnap.data() as Map);
          if (data['isReversed'] == true) {
            throw Exception('تم عكس هذا المصروف مسبقاً');
          }
          tx.update(origLedgerRef, {
            'isReversed': true,
            'reversedAt': nowTs,
            'reversedBy': _auth.currentUser?.email ?? 'admin',
          });
        }
        if (origExpSnap.exists) {
          tx.update(origExpenseRef, {
            'isReversed': true,
            'reversedAt': nowTs,
          });
        }

        final String note =
        (expenseData['note'] ?? expenseData['description'] ?? '')
            .toString();
        tx.set(revLedgerRef, {
          'id': revLedgerRef.id,
          'reversesEntryId': docId,
          'isReversal': true,
          'type': 'expense_reversal',
          'transactionType': 'expense_reversal',
          'expenseCategory': catMeta.key,
          'treasuryAccount': treasuryMeta.key,
          'isNonCashStockIssue': isNonCash,
          'amount': amount,
          'totalDebit': amount,
          'totalCredit': amount,
          'date': nowTs,
          'timestamp': nowTs,
          'note': 'قيد عكسي لإلغاء مصروف: $note',
          'description': 'قيد عكسي لإلغاء مصروف (${catMeta.labelAr}): $note',
          'partnerName': 'قيد عكسي مصروفات',
          'performedBy': _auth.currentUser?.email ?? 'admin',
          'entries': [
            {
              'account': isNonCash
                  ? 'المخزون'
                  : treasuryMeta.ledgerAccountName,
              'debit': amount,
              'credit': 0.0,
            },
            {
              'account': 'مصروف: ${catMeta.labelAr}',
              'debit': 0.0,
              'credit': amount,
            },
          ],
        });
      });

      if (mounted) {
        _showCustomSnackBar(
          isArabic
              ? 'تم إنشاء قيد عكسي ورد المبلغ للخزينة مع حفظ السجل المحاسبي ✅'
              : 'Reversal entry posted & balance restored ✅',
        );
      }
    } catch (e) {
      if (mounted) {
        final String cleanErr =
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
        _showCustomSnackBar(
          cleanErr.isNotEmpty
              ? cleanErr
              : (isArabic ? 'تعذر عكس المصروف' : 'Failed to reverse expense'),
          isError: true,
        );
      }
    }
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
            onPressed: () => _handleBackNavigation(context),
          )
              : null,
          title: Text(
            context.tr('المركز المالي والخزائن (5)', 'Financial Center (5 Vaults)'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontSize: 17,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
          actions: [
            IconButton(
              icon: Icon(
                Icons.swap_horiz_rounded,
                color: brandOrange,
                size: 25,
              ),
              onPressed: _showInternalTransferSheet,
              tooltip: context.tr(
                'تحويل داخلي بين الخزائن',
                'Internal Treasury Transfer',
              ),
            ),
            Stack(
              alignment: Alignment.center,
              children: [
                IconButton(
                  icon: Icon(
                    Icons.filter_list_rounded,
                    color: _selectedDateRange != null
                        ? brandOrange
                        : Colors.white,
                    size: 25,
                  ),
                  onPressed: _pickDateRange,
                  tooltip: context.tr('تصفية حسب الفترة', 'Filter by period'),
                ),
                if (_selectedDateRange != null)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: brandOrange,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
            if (_selectedDateRange != null)
              IconButton(
                icon: const Icon(Icons.close, color: Colors.redAccent, size: 20),
                onPressed: () => setState(() => _selectedDateRange = null),
                tooltip: context.tr('إلغاء الفلتر', 'Clear filter'),
              ),
            if (isArabic) ...[
              const SizedBox(width: 2),
              IconButton(
                icon: const Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                onPressed: () => _handleBackNavigation(context),
              ),
            ],
            const SizedBox(width: 6),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: Colors.red.shade600,
          onPressed: _showAddExpenseSheet,
          icon: const Icon(Icons.remove_circle_outline, color: Colors.white),
          label: Text(
            context.tr('تسجيل مصروف', 'Add Expense'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
        body: StreamBuilder<QuerySnapshot>(
          stream: _firestore.collection('ledger_entries').snapshots(),
          builder: (context, ledgerSnap) {
            return StreamBuilder<QuerySnapshot>(
              stream: _firestore.collection('products').snapshots(),
              builder: (context, productsSnap) {
                if (ledgerSnap.connectionState == ConnectionState.waiting ||
                    productsSnap.connectionState == ConnectionState.waiting) {
                  return Center(
                    child: CircularProgressIndicator(color: brandOrange),
                  );
                }

                // 1. أرصدة الخزائن الـ 5 (تُحسب بدقة من القيود المزدوجة)
                final Map<String, double> treasuryBalances = {
                  for (final acc in _treasuryAccounts) acc.key: 0.0,
                };
                final Map<String, double> expensesByCategory = {
                  for (final cat in _expenseCategories) cat.key: 0.0,
                };

                double totalRevenues = 0.0;
                double totalReturns = 0.0;
                double totalCOGS = 0.0;
                double totalExpenses = 0.0;
                double totalAuditSpoilageFromLedger = 0.0;

                double totalCashIn = 0.0;
                double totalCashOut = 0.0;

                final List<_TreasuryMovementRow> allMovements = [];
                final TreasuryDocList expenseDocs = [];

                final TreasuryDocList ledgerDocs =
                    ledgerSnap.data?.docs.toList() ?? [];
                ledgerDocs.sort((a, b) {
                  final Object? rawA = a.data();
                  final Object? rawB = b.data();
                  final Timestamp? tA = rawA is Map
                      ? (rawA['date'] ?? rawA['timestamp'] ?? rawA['createdAt'])
                  as Timestamp?
                      : null;
                  final Timestamp? tB = rawB is Map
                      ? (rawB['date'] ?? rawB['timestamp'] ?? rawB['createdAt'])
                  as Timestamp?
                      : null;
                  if (tA == null && tB == null) return 0;
                  if (tA == null) return 1;
                  if (tB == null) return -1;
                  return tB.compareTo(tA);
                });

                for (final doc in ledgerDocs) {
                  final Object? raw = doc.data();
                  if (raw is! Map) continue;
                  final TreasuryJsonMap data = TreasuryJsonMap.from(raw);
                  final Timestamp? docTs =
                  (data['date'] ?? data['timestamp'] ?? data['createdAt'])
                  as Timestamp?;

                  if (!_isWithinDateRange(docTs)) continue;

                  final DateTime docDate = docTs?.toDate() ?? DateTime.now();
                  final String type =
                  (data['type'] ?? '').toString().toLowerCase();
                  final bool isInternalTransfer =
                      type == 'internal_transfer' ||
                          data['transactionType'] == 'treasury_transfer';
                  final String note = (data['note'] ??
                      data['description'] ??
                      context.tr('حركة مالية', 'Financial Transaction'))
                      .toString();
                  final String partner = (data['partnerName'] ?? '').toString();

                  if ((type == 'expense' ||
                      type == 'internal_issue_marketing') &&
                      data['isReversed'] != true) {
                    expenseDocs.add(doc);
                  }

                  final Object? rawEntries = data['entries'];
                  if (rawEntries is List && rawEntries.isNotEmpty) {
                    for (final rawEntry in rawEntries) {
                      if (rawEntry is! Map) continue;
                      final String account =
                      (rawEntry['account'] ?? '').toString();
                      final double debit = _roundMoney(
                        _parseSafeDouble(rawEntry['debit']),
                      );
                      final double credit = _roundMoney(
                        _parseSafeDouble(rawEntry['credit']),
                      );

                      // أ) قائمة الدخل (الأرباح والخسائر)
                      if (account.contains('إيرادات المبيعات') ||
                          account.contains('إيرادات فروق الاستبدال') ||
                          account.contains('إيراد مصادرة عربون') ||
                          account.contains('فائض جرد') ||
                          account.contains('خصم مكتسب')) {
                        totalRevenues = _roundMoney(totalRevenues + credit - debit);
                      } else if (account.contains('مردودات المبيعات') ||
                          account.contains('مردودات مبيعات') ||
                          account.contains('مردودات فروق الاستبدال')) {
                        totalReturns = _roundMoney(totalReturns + debit - credit);
                      } else if (account.contains('تكلفة البضاعة المباعة') ||
                          account.contains('تكلفة بضاعة التوريد')) {
                        totalCOGS = _roundMoney(totalCOGS + debit - credit);
                      } else if (account.contains('مصروف توالف') ||
                          account.contains('عجز جرد')) {
                        totalAuditSpoilageFromLedger = _roundMoney(
                          totalAuditSpoilageFromLedger + debit - credit,
                        );
                      } else if (account.contains('مصروف') ||
                          account.contains('مصاريف شحن') ||
                          account.contains('فرق وزن') ||
                          account.contains('عمولات دفع') ||
                          account.contains('خسائر شحن') ||
                          account.contains('خسائر مرتجعات')) {
                        final double netExpDelta = _roundMoney(debit - credit);
                        totalExpenses = _roundMoney(totalExpenses + netExpDelta);
                        final String catKey =
                        _resolveExpenseCategoryKey(data, account);
                        expensesByCategory[catKey] = _roundMoney(
                          (expensesByCategory[catKey] ?? 0.0) + netExpDelta,
                        );
                      }

                      // ب) حركة الخزائن الـ 5
                      final String? tKey =
                      _classifyTreasuryAccountName(account);
                      if (tKey != null) {
                        if (debit > 0) {
                          treasuryBalances[tKey] = _roundMoney(
                            (treasuryBalances[tKey] ?? 0.0) + debit,
                          );
                          if (!isInternalTransfer) {
                            totalCashIn = _roundMoney(totalCashIn + debit);
                          }
                          allMovements.add(
                            _TreasuryMovementRow(
                              id: '${doc.id}_${tKey}_in',
                              note: note,
                              partner: partner,
                              treasuryKey: tKey,
                              type: type,
                              amount: debit,
                              isIncome: true,
                              isInternalTransfer: isInternalTransfer,
                              date: docDate,
                            ),
                          );
                        }
                        if (credit > 0) {
                          treasuryBalances[tKey] = _roundMoney(
                            (treasuryBalances[tKey] ?? 0.0) - credit,
                          );
                          if (!isInternalTransfer) {
                            totalCashOut = _roundMoney(totalCashOut + credit);
                          }
                          allMovements.add(
                            _TreasuryMovementRow(
                              id: '${doc.id}_${tKey}_out',
                              note: note,
                              partner: partner,
                              treasuryKey: tKey,
                              type: type,
                              amount: credit,
                              isIncome: false,
                              isInternalTransfer: isInternalTransfer,
                              date: docDate,
                            ),
                          );
                        }
                      }
                    }
                  } else {
                    // دعم القيود القديمة (Single-entry legacy) بدون كسر التوافق
                    final double amount =
                    _roundMoney(_parseSafeDouble(data['amount']));
                    if (amount <= 0) continue;

                    final String explicitTreasury =
                    (data['treasuryAccount'] ?? 'cash_drawer')
                        .toString()
                        .trim();
                    final String safeTreasury =
                    treasuryBalances.containsKey(explicitTreasury)
                        ? explicitTreasury
                        : 'cash_drawer';
                    final bool isNonCash =
                        data['isNonCashStockIssue'] == true;

                    if (type == 'expense') {
                      totalExpenses = _roundMoney(totalExpenses + amount);
                      final String catKey = _resolveExpenseCategoryKey(data);
                      expensesByCategory[catKey] = _roundMoney(
                        (expensesByCategory[catKey] ?? 0.0) + amount,
                      );
                      if (!isNonCash) {
                        treasuryBalances[safeTreasury] = _roundMoney(
                          (treasuryBalances[safeTreasury] ?? 0.0) - amount,
                        );
                        totalCashOut = _roundMoney(totalCashOut + amount);
                        allMovements.add(
                          _TreasuryMovementRow(
                            id: doc.id,
                            note: note,
                            partner: partner,
                            treasuryKey: safeTreasury,
                            type: type,
                            amount: amount,
                            isIncome: false,
                            isInternalTransfer: false,
                            date: docDate,
                          ),
                        );
                      }
                    } else if (type == 'payment' ||
                        type == 'refund' ||
                        type == 'purchase') {
                      treasuryBalances[safeTreasury] = _roundMoney(
                        (treasuryBalances[safeTreasury] ?? 0.0) - amount,
                      );
                      totalCashOut = _roundMoney(totalCashOut + amount);
                      allMovements.add(
                        _TreasuryMovementRow(
                          id: doc.id,
                          note: note,
                          partner: partner,
                          treasuryKey: safeTreasury,
                          type: type,
                          amount: amount,
                          isIncome: false,
                          isInternalTransfer: false,
                          date: docDate,
                        ),
                      );
                    } else if (type == 'receipt' || type == 'income') {
                      treasuryBalances[safeTreasury] = _roundMoney(
                        (treasuryBalances[safeTreasury] ?? 0.0) + amount,
                      );
                      totalCashIn = _roundMoney(totalCashIn + amount);
                      allMovements.add(
                        _TreasuryMovementRow(
                          id: doc.id,
                          note: note,
                          partner: partner,
                          treasuryKey: safeTreasury,
                          type: type,
                          amount: amount,
                          isIncome: true,
                          isInternalTransfer: false,
                          date: docDate,
                        ),
                      );
                    }
                  }
                }

                // تكلفة الهالك (الأولوية لقيود الجرد والتوالف المتوازنة، وإلا الاحتياطي من المنتجات)
                double legacyProductsWastage = 0.0;
                for (final doc in productsSnap.data?.docs ?? []) {
                  final Object? raw = doc.data();
                  if (raw is! Map) continue;
                  final double damagedQty = _parseSafeDouble(
                    raw['damagedQuantity'] ?? raw['damagedStockQuantity'],
                  );
                  final double costPrice = _parseSafeDouble(raw['costPrice']);
                  if (damagedQty > 0 && costPrice > 0) {
                    legacyProductsWastage = _roundMoney(
                      legacyProductsWastage + (damagedQty * costPrice),
                    );
                  }
                }
                final double effectiveWastage = totalAuditSpoilageFromLedger > 0
                    ? totalAuditSpoilageFromLedger
                    : (_selectedDateRange == null ? legacyProductsWastage : 0.0);

                final double netRevenues =
                _roundMoney(totalRevenues - totalReturns);
                final double grossProfit = _roundMoney(netRevenues - totalCOGS);
                final double netProfit = _roundMoney(
                  grossProfit - totalExpenses - effectiveWastage,
                );

                final double liquidTotal = _roundMoney(
                  (treasuryBalances['cash_drawer'] ?? 0.0) +
                      (treasuryBalances['bank_instapay'] ?? 0.0) +
                      (treasuryBalances['e_wallet'] ?? 0.0),
                );
                final double custodyTotal = _roundMoney(
                  (treasuryBalances['courier_custody'] ?? 0.0) +
                      (treasuryBalances['runner_custody'] ?? 0.0),
                );

                return Column(
                  children: [
                    Container(
                      color: Colors.white,
                      child: TabBar(
                        controller: _tabController,
                        labelColor: brandOrange,
                        unselectedLabelColor: Colors.grey.shade600,
                        indicatorColor: brandOrange,
                        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                        tabs: [
                          Tab(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                context.tr('الأرباح والخسائر', 'Profit & Loss'),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                          Tab(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                context.tr('الخزائن الـ 5', '5 Vaults & Cash'),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                          Tab(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                context.tr('المصروفات (6)', 'Expenses (6)'),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        children: [
                          _buildProfitAndLossTab(
                            context: context,
                            grossRevenues: totalRevenues,
                            returnsAmount: totalReturns,
                            cogs: totalCOGS,
                            grossProfit: grossProfit,
                            expenses: totalExpenses,
                            wastage: effectiveWastage,
                            netProfit: netProfit,
                          ),
                          _buildCashFlowTab(
                            context: context,
                            treasuryBalances: treasuryBalances,
                            liquidTotal: liquidTotal,
                            custodyTotal: custodyTotal,
                            cashIn: totalCashIn,
                            cashOut: totalCashOut,
                            movements: allMovements,
                          ),
                          _buildExpensesTab(
                            context: context,
                            expensesByCategory: expensesByCategory,
                            expenseDocs: expenseDocs,
                            totalExpenses: totalExpenses,
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildProfitAndLossTab({
    required BuildContext context,
    required double grossRevenues,
    required double returnsAmount,
    required double cogs,
    required double grossProfit,
    required double expenses,
    required double wastage,
    required double netProfit,
  }) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: netProfit >= 0
                    ? [Colors.green.shade700, Colors.green.shade500]
                    : [Colors.red.shade800, Colors.red.shade600],
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.15),
                  blurRadius: 10,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      netProfit >= 0
                          ? Icons.emoji_events
                          : Icons.warning_amber_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      netProfit >= 0
                          ? context.tr('صافي الربح الفعلي', 'Net Profit')
                          : context.tr('صافي الخسارة', 'Net Loss'),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${context.fmtNum(netProfit.abs().toStringAsFixed(2))} $currency',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    fontSize: 30,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          _buildFinancialCard(
            context,
            context.tr('إجمالي إيرادات المبيعات', 'Gross Sales Revenue'),
            grossRevenues,
            Icons.trending_up,
            Colors.blue.shade700,
            context.tr(
              'قيمة البضاعة المباعة والفوائض والإيرادات',
              'Value of goods sold and other revenues',
            ),
          ),
          if (returnsAmount > 0) ...[
            const SizedBox(height: 12),
            _buildFinancialCard(
              context,
              context.tr('مردودات المبيعات', 'Sales Returns'),
              returnsAmount,
              Icons.assignment_return_outlined,
              Colors.deepOrange.shade600,
              context.tr(
                'إجمالي المرتجعات المعتمدة خلال الفترة',
                'Total approved returns in period',
              ),
              isMinus: true,
            ),
          ],
          const SizedBox(height: 12),
          _buildFinancialCard(
            context,
            context.tr('تكلفة البضاعة المباعة (FIFO)', 'Cost of Goods Sold'),
            cogs,
            Icons.inventory_2_outlined,
            Colors.brown.shade600,
            context.tr(
              'التكلفة الفعلية لدفعات الـ FIFO المباعة',
              'Actual FIFO batch cost of sold items',
            ),
            isMinus: true,
          ),
          const SizedBox(height: 12),
          _buildFinancialCard(
            context,
            context.tr('مجمل الربح (التجاري)', 'Gross Profit'),
            grossProfit,
            Icons.pie_chart_outline,
            Colors.purple.shade600,
            context.tr(
              'الربح قبل خصم المصروفات والهالك',
              'Profit before operating expenses & spoilage',
            ),
          ),
          const SizedBox(height: 12),
          _buildFinancialCard(
            context,
            context.tr('المصروفات التشغيلية (6 بنود)', 'Operating Expenses'),
            expenses,
            Icons.money_off,
            Colors.red.shade600,
            context.tr(
              'إعلانات، تغليف، شحن RTS، عمولات، هدايا، إدارة',
              'Ads, packaging, RTS, fees, gifts, admin',
            ),
            isMinus: true,
          ),
          const SizedBox(height: 12),
          _buildFinancialCard(
            context,
            context.tr('تكلفة الهالك والعجز (FIFO)', 'Spoilage & Shortage'),
            wastage,
            Icons.remove_shopping_cart_outlined,
            Colors.orange.shade700,
            context.tr(
              'تكلفة البضاعة التالفة وعجز الجرد الفعلي',
              'Cost of damaged stock & inventory shortage',
            ),
            isMinus: true,
          ),
          const SizedBox(height: 90),
        ],
      ),
    );
  }

  Widget _buildCashFlowTab({
    required BuildContext context,
    required Map<String, double> treasuryBalances,
    required double liquidTotal,
    required double custodyTotal,
    required double cashIn,
    required double cashOut,
    required List<_TreasuryMovementRow> movements,
  }) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';

    final List<_TreasuryMovementRow> filteredMovements =
    _selectedTreasuryFilter == 'all'
        ? movements
        : movements
        .where((m) => m.treasuryKey == _selectedTreasuryFilter)
        .toList();

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Container(
            padding: const EdgeInsets.all(16),
            color: Colors.white,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // بطاقة السيولة المتاحة مقابل العهد المعلّقة
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0D1B2A), Color(0xFF1D3557)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Text(
                        context.tr(
                          'إجمالي السيولة المتاحة الآن (كاش + بنك + محفظة)',
                          'Available Liquid Cash (Drawer + Bank + Wallet)',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          color: Colors.white70,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${context.fmtNum(liquidTotal.toStringAsFixed(2))} $currency',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          color: brandOrange,
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const Divider(color: Colors.white24, height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            context.tr(
                              'إجمالي العهد المعلّقة (شحن + مناديب):',
                              'Pending Custody (Couriers + Runners):',
                            ),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              color: Colors.white70,
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '${context.fmtNum(custodyTotal.toStringAsFixed(2))} $currency',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              color: Colors.cyanAccent,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // شبكة الخزائن الـ 5 (اضغط على أي خزينة لتصفية حركاتها)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _treasuryAccounts.map((acc) {
                    final double balance = treasuryBalances[acc.key] ?? 0.0;
                    final bool isSelected =
                        _selectedTreasuryFilter == acc.key;
                    return InkWell(
                      onTap: () => setState(() {
                        _selectedTreasuryFilter =
                        isSelected ? 'all' : acc.key;
                      }),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: (MediaQuery.of(context).size.width - 42) / 2,
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? acc.color.withValues(alpha: 0.14)
                              : const Color(0xFFF5F7FA),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected
                                ? acc.color
                                : acc.color.withValues(alpha: 0.3),
                            width: isSelected ? 1.8 : 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(acc.icon, size: 17, color: acc.color),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    isArabic ? acc.labelAr : acc.labelEn,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: primaryNavy,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${context.fmtNum(balance.toStringAsFixed(2))} $currency',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 14.5,
                                fontWeight: FontWeight.w900,
                                color: balance < 0 ? Colors.red : acc.color,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),

                // زر التحويل الداخلي بين الخزائن
                SizedBox(
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: _showInternalTransferSheet,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primaryNavy,
                      side: BorderSide(color: brandOrange, width: 1.4),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: Icon(Icons.swap_horiz_rounded, color: brandOrange),
                    label: Text(
                      context.tr(
                        'تحويل داخلي بين الخزائن (كاش / بنك / محفظة / عهد)',
                        'Internal Transfer Between 5 Vaults',
                      ),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: _buildMiniCard(
                        context,
                        context.tr('المقبوضات (+)', 'Inflow (+)'),
                        cashIn,
                        Colors.green,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildMiniCard(
                        context,
                        context.tr('المدفوعات (-)', 'Outflow (-)'),
                        cashOut,
                        Colors.red,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _selectedTreasuryFilter == 'all'
                      ? context.tr('سجل حركات الخزائن الـ 5', 'All Vaults Log')
                      : (isArabic
                      ? 'حركات: ${_getTreasuryMeta(_selectedTreasuryFilter).labelAr}'
                      : 'Log: ${_getTreasuryMeta(_selectedTreasuryFilter).labelEn}'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    color: Colors.grey,
                  ),
                ),
                if (_selectedTreasuryFilter != 'all')
                  InkWell(
                    onTap: () =>
                        setState(() => _selectedTreasuryFilter = 'all'),
                    child: Text(
                      context.tr('عرض الكل', 'Show All'),
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: brandOrange,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (filteredMovements.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  context.tr('لا توجد حركات نقدية', 'No cash movements found'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    color: Colors.grey,
                  ),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                    (context, index) {
                  final _TreasuryMovementRow item = filteredMovements[index];
                  final _TreasuryAccountMeta accMeta =
                  _getTreasuryMeta(item.treasuryKey);
                  final String dateStr = context.fmtNum(
                    DateFormat('dd/MM/yyyy | hh:mm a').format(item.date),
                  );

                  return Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: Colors.grey.shade200),
                    ),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: item.isInternalTransfer
                            ? Colors.blue.shade50
                            : (item.isIncome
                            ? Colors.green.shade50
                            : Colors.red.shade50),
                        child: Icon(
                          item.isInternalTransfer
                              ? Icons.swap_horiz_rounded
                              : (item.isIncome
                              ? Icons.arrow_downward
                              : Icons.arrow_upward),
                          color: item.isInternalTransfer
                              ? Colors.blue.shade700
                              : (item.isIncome ? Colors.green : Colors.red),
                          size: 20,
                        ),
                      ),
                      title: Text(
                        item.note,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                        ),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 2),
                          Text(
                            '${isArabic ? accMeta.labelAr : accMeta.labelEn}${item.partner.isNotEmpty ? ' • ${item.partner}' : ''}',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                              color: accMeta.color,
                            ),
                          ),
                          Text(
                            dateStr,
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 10,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                      trailing: Text(
                        '${item.isIncome ? '+' : '-'}${context.fmtNum(item.amount.toStringAsFixed(2))}',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          color: item.isIncome ? Colors.green : Colors.red,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  );
                },
                childCount: filteredMovements.length,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildExpensesTab({
    required BuildContext context,
    required Map<String, double> expensesByCategory,
    required TreasuryDocList expenseDocs,
    required double totalExpenses,
  }) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    final String shortCurrency = isArabic ? 'ج' : 'EGP';

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.red.shade200, width: 1.5),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.money_off,
                            color: Colors.red.shade700,
                            size: 22,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            context.tr(
                              'إجمالي المصروفات (6 بنود قياسية)',
                              'Total Expenses (6 Categories)',
                            ),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: Colors.red.shade900,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${context.fmtNum(totalExpenses.toStringAsFixed(2))} $currency',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 28,
                          color: Colors.red.shade700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // تفصيل المصروفات حسب الـ 6 بنود القياسية
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _expenseCategories.map((cat) {
                    final double val = expensesByCategory[cat.key] ?? 0.0;
                    return Container(
                      width: (MediaQuery.of(context).size.width - 40) / 2,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: cat.color.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(cat.icon, size: 15, color: cat.color),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  isArabic ? cat.labelAr : cat.labelEn,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: primaryNavy,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${context.fmtNum(val.toStringAsFixed(0))} $currency',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: cat.color,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        if (expenseDocs.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(
                context.tr(
                  'لا توجد مصروفات مسجلة في هذه الفترة',
                  'No expenses in this period',
                ),
                style: const TextStyle(fontFamily: 'Cairo', color: Colors.grey),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                    (context, index) {
                  final QueryDocumentSnapshot doc = expenseDocs[index];
                  final Object? raw = doc.data();
                  final TreasuryJsonMap data =
                  raw is Map ? TreasuryJsonMap.from(raw) : TreasuryJsonMap();
                  final double amount = _parseSafeDouble(data['amount']);
                  final String note = (data['note'] ??
                      data['description'] ??
                      context.tr('مصروف غير محدد', 'Unspecified Expense'))
                      .toString();
                  final String catKey = _resolveExpenseCategoryKey(data);
                  final _ExpenseCategoryMeta catMeta =
                  _getExpenseCategoryMeta(catKey);
                  final String tKey =
                  (data['treasuryAccount'] ?? 'cash_drawer').toString();
                  final _TreasuryAccountMeta tMeta = _getTreasuryMeta(tKey);
                  final bool isNonCash = data['isNonCashStockIssue'] == true;
                  final Timestamp? dateTs =
                  (data['date'] ?? data['timestamp']) as Timestamp?;
                  final String dateStr = dateTs != null
                      ? context.fmtNum(
                    DateFormat('dd/MM/yyyy | hh:mm a')
                        .format(dateTs.toDate()),
                  )
                      : '';

                  return Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: catMeta.color.withValues(alpha: 0.35),
                      ),
                    ),
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: catMeta.color.withValues(alpha: 0.12),
                        child: Icon(catMeta.icon, color: catMeta.color, size: 20),
                      ),
                      title: Text(
                        note,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: Text(
                        '${isArabic ? catMeta.labelAr : catMeta.labelEn} • ${isNonCash ? (isArabic ? 'صرف مخزني FIFO' : 'FIFO Stock Issue') : (isArabic ? tMeta.labelAr : tMeta.labelEn)}\n$dateStr',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 10.5,
                          color: Colors.grey,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${context.fmtNum(amount.toStringAsFixed(2))} $shortCurrency',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              color: Colors.red.shade700,
                              fontSize: 14,
                            ),
                          ),
                          if (!isNonCash)
                            IconButton(
                              tooltip: context.tr(
                                'عكس المصروف بقيد عكسي',
                                'Reverse Expense',
                              ),
                              icon: const Icon(
                                Icons.undo_rounded,
                                color: Colors.red,
                                size: 20,
                              ),
                              onPressed: () {
                                final bool ar = context.isArabicRead;
                                showDialog<void>(
                                  context: context,
                                  builder: (ctx) => Directionality(
                                    textDirection: ar
                                        ? TextDirection.rtl
                                        : TextDirection.ltr,
                                    child: AlertDialog(
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      title: Text(
                                        ar
                                            ? 'عكس المصروف بقيد عكسي'
                                            : 'Reverse Expense',
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      content: Text(
                                        ar
                                            ? 'سيتم إنشاء قيد عكسي ورد المبلغ إلى (${tMeta.labelAr}) بدون حذف السجل التاريخي للمراجعة.'
                                            : 'A reversal entry will be posted to refund (${tMeta.labelEn}) while keeping audit trail intact.',
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: Text(
                                            ar ? 'رجوع' : 'Cancel',
                                            style: const TextStyle(
                                              fontFamily: 'Cairo',
                                            ),
                                          ),
                                        ),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.red.shade600,
                                          ),
                                          onPressed: () {
                                            Navigator.pop(ctx);
                                            _reverseExpenseEntry(doc.id, data);
                                          },
                                          child: Text(
                                            ar
                                                ? 'اعتماد القيد العكسي'
                                                : 'Confirm Reversal',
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
                              },
                            ),
                        ],
                      ),
                    ),
                  );
                },
                childCount: expenseDocs.length,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildFinancialCard(
      BuildContext context,
      String title,
      double amount,
      IconData icon,
      Color color,
      String subtitle, {
        bool isMinus = false,
      }) {
    final String shortCurrency = context.isArabic ? 'ج' : 'EGP';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: primaryNavy,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 10,
                    color: Colors.grey,
                  ),
                ),
              ],
            ),
          ),
          Text(
            '${isMinus && amount > 0 ? '-' : ''}${context.fmtNum(amount.toStringAsFixed(2))} $shortCurrency',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniCard(
      BuildContext context,
      String title,
      double amount,
      Color color,
      ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontFamily: 'Cairo',
              color: Colors.grey.shade700,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.fmtNum(amount.toStringAsFixed(2)),
            style: TextStyle(
              fontFamily: 'Cairo',
              color: color,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}