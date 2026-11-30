import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../../core/localization/locale_cubit.dart';

typedef _EntryMap = Map<String, dynamic>;

class PartnerLedgerScreen extends StatefulWidget {
  final String partnerId;
  final String partnerName;
  final String partnerType;
  final double currentBalance;

  const PartnerLedgerScreen({
    super.key,
    required this.partnerId,
    required this.partnerName,
    required this.partnerType,
    required this.currentBalance,
  });

  @override
  State<PartnerLedgerScreen> createState() => _PartnerLedgerScreenState();
}

class _PartnerLedgerScreenState extends State<PartnerLedgerScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;

  // تحديد الجدول الصحيح تلقائياً (جدول الموردين أو جدول العملاء)
  String get _targetCollection =>
      widget.partnerType == 'customer' ? 'customers' : 'suppliers';

  // متغيرات الفلتر
  DateTime? _startDate;
  DateTime? _endDate;
  String _filterType = 'all'; // all, purchase, payment

  double _parseSafeDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString()) ?? 0.0;
  }

  // دالة لتنسيق المبالغ وإزالة الأصفار العشرية لو كان الرقم صحيحاً
  String _formatMoney(double amount) {
    return amount.toStringAsFixed(2).replaceAll(RegExp(r'\.00$'), '');
  }

  void _showPaymentSheet(BuildContext context, {DocumentSnapshot? existingDoc}) {
    final bool isArabic = context.isArabicRead;
    final bool isEditing = existingDoc != null;
    final Map<String, dynamic>? data =
    isEditing ? existingDoc.data() as Map<String, dynamic>? : null;

    final TextEditingController amountController = TextEditingController(
      text: isEditing ? (data?['amount'] ?? '').toString() : '',
    );
    final TextEditingController noteController = TextEditingController(
      text: isEditing ? (data?['note'] ?? '') : '',
    );

    bool isSupplier = widget.partnerType == 'supplier';
    String paymentTitle = isEditing
        ? (isArabic ? 'تعديل سند الصرف' : 'Edit Payment Voucher')
        : (isSupplier
        ? (isArabic
        ? 'تسجيل سند صرف (دفع للمورد)'
        : 'Record Payment Voucher (Supplier)')
        : (isArabic
        ? 'تسجيل سند قبض (تحصيل من عميل)'
        : 'Record Receipt Voucher (Customer)'));
    String actionWord = isSupplier ? 'دفعت' : 'حصلت';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            left: 20,
            right: 20,
            top: 20,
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
                    height: 5,
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                Text(
                  paymentTitle,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    color: primaryNavy,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: amountController,
                  keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 24,
                    color: primaryNavy,
                  ),
                  textAlign: TextAlign.center,
                  decoration: InputDecoration(
                    labelText: isArabic
                        ? 'المبلغ ($actionWord كام؟)'
                        : (isSupplier ? 'Amount Paid' : 'Amount Collected'),
                    labelStyle: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 14,
                      color: Colors.grey.shade600,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: brandOrange, width: 2),
                    ),
                    suffixText: isArabic ? 'ج.م' : 'EGP',
                    suffixStyle: TextStyle(
                      fontFamily: 'Cairo',
                      color: brandOrange,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: noteController,
                  style: const TextStyle(fontFamily: 'Cairo'),
                  decoration: InputDecoration(
                    labelText: isArabic ? 'البيان (اختياري)' : 'Note (Optional)',
                    labelStyle: TextStyle(
                      fontFamily: 'Cairo',
                      color: Colors.grey.shade600,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: brandOrange, width: 2),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: brandOrange,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () async {
                    String amountText = amountController.text
                        .trim()
                        .replaceAll('٠', '0')
                        .replaceAll('١', '1')
                        .replaceAll('٢', '2')
                        .replaceAll('٣', '3')
                        .replaceAll('٤', '4')
                        .replaceAll('٥', '5')
                        .replaceAll('٦', '6')
                        .replaceAll('٧', '7')
                        .replaceAll('٨', '8')
                        .replaceAll('٩', '9');

                    if (amountText.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isArabic
                                ? 'الرجاء إدخال المبلغ'
                                : 'Please enter the amount',
                            style: const TextStyle(fontFamily: 'Cairo'),
                          ),
                        ),
                      );
                      return;
                    }

                    double newAmount = double.tryParse(amountText) ?? 0;
                    if (newAmount <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isArabic
                                ? 'المبلغ يجب أن يكون أكبر من صفر'
                                : 'Amount must be greater than zero',
                            style: const TextStyle(fontFamily: 'Cairo'),
                          ),
                        ),
                      );
                      return;
                    }

                    try {
                      WriteBatch batch = _firestore.batch();
                      DocumentReference supplierRef = _firestore
                          .collection(_targetCollection)
                          .doc(widget.partnerId);

                      if (isEditing) {
                        double oldAmount = 0.0;
                        if (data != null && data.containsKey('amount')) {
                          oldAmount = _parseSafeDouble(data['amount']);
                        }

                        double difference = newAmount - oldAmount;

                        DocumentReference ledgerRef = existingDoc.reference;
                        batch.update(ledgerRef, {
                          'amount': newAmount,
                          'note': noteController.text.isEmpty
                              ? 'سند صرف معدل'
                              : noteController.text.trim(),
                          'updatedAt': FieldValue.serverTimestamp(),
                        });

                        if (difference != 0) {
                          batch.update(supplierRef, {
                            'balance': FieldValue.increment(difference),
                          });
                        }
                      } else {
                        DocumentReference ledgerRef =
                        _firestore.collection('ledger_entries').doc();
                        batch.set(ledgerRef, {
                          'partnerId': widget.partnerId,
                          'accountId': widget.partnerId,
                          'partnerName': widget.partnerName,
                          'type': 'payment',
                          'transactionType': 'supplier_payment',
                          'amount': newAmount,
                          'date': FieldValue.serverTimestamp(),
                          'timestamp': FieldValue.serverTimestamp(),
                          'note': noteController.text.isEmpty
                              ? 'سند صرف نقدي'
                              : noteController.text.trim(),
                        });

                        batch.update(supplierRef, {
                          'balance': FieldValue.increment(newAmount),
                        });
                      }

                      await batch.commit();

                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                      }
                      if (mounted) {
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isEditing
                                  ? (isArabic
                                  ? 'تم تعديل السند وتحديث الرصيد بنجاح'
                                  : 'Voucher updated and balance adjusted successfully')
                                  : (isArabic
                                  ? 'تم تسجيل سند الصرف بنجاح وتحديث الرصيد'
                                  : 'Payment voucher recorded and balance updated successfully'),
                              style: const TextStyle(fontFamily: 'Cairo'),
                            ),
                            backgroundColor: Colors.green,
                          ),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isArabic
                                  ? 'خطأ أثناء الحفظ: $e'
                                  : 'Error while saving: $e',
                              style: const TextStyle(fontFamily: 'Cairo'),
                            ),
                            backgroundColor: Colors.red,
                          ),
                        );
                      }
                    }
                  },
                  child: Text(
                    isEditing
                        ? (isArabic ? 'تعديل وحفظ التغيير' : 'Save Changes')
                        : (isArabic
                        ? 'حفظ وتسجيل سند الصرف'
                        : 'Save & Record Voucher'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Colors.white,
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

  Future<void> _deleteLedgerEntry(DocumentSnapshot doc) async {
    final bool isArabic = context.isArabicRead;
    final data = doc.data() as Map<String, dynamic>?;
    if (data == null) return;

    double amount = _parseSafeDouble(data['amount']);

    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            isArabic ? 'حذف الحركة' : 'Delete Transaction',
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            isArabic
                ? 'هل أنت متأكد من حذف هذا السند؟ سيتم عكس أثره من رصيد المورد تلقائياً.'
                : 'Are you sure you want to delete this voucher? Its effect on the balance will be reversed automatically.',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                isArabic ? 'إلغاء' : 'Cancel',
                style: const TextStyle(fontFamily: 'Cairo'),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                isArabic ? 'حذف وعكس الرصيد' : 'Delete & Reverse',
                style: const TextStyle(fontFamily: 'Cairo', color: Colors.red),
              ),
            ),
          ],
        ),
      ),
    );

    if (confirm == true) {
      try {
        WriteBatch batch = _firestore.batch();
        batch.delete(doc.reference);

        DocumentReference supplierRef =
        _firestore.collection(_targetCollection).doc(widget.partnerId);
        batch.update(supplierRef, {
          'balance': FieldValue.increment(-amount),
        });

        await batch.commit();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isArabic
                    ? 'تم حذف السند وعكس الرصيد بنجاح'
                    : 'Voucher deleted and balance reversed successfully',
                style: const TextStyle(fontFamily: 'Cairo'),
              ),
              backgroundColor: Colors.orange,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isArabic ? 'خطأ أثناء الحذف: $e' : 'Error while deleting: $e',
                style: const TextStyle(fontFamily: 'Cairo'),
              ),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  String _formatDate(BuildContext context, Timestamp? timestamp) {
    if (timestamp == null) return '';
    return context.fmtNum(
      DateFormat('dd/MM/yyyy | hh:mm a').format(timestamp.toDate()),
    );
  }

  void _showFilterBottomSheet(BuildContext context) {
    final bool isArabic = context.isArabicRead;
    String tempFilterType = _filterType;
    DateTime? tempStart = _startDate;
    DateTime? tempEnd = _endDate;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetContext, setModalState) {
            return Directionality(
              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                padding: const EdgeInsets.all(20),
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
                        height: 5,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      isArabic ? 'تصفية الحركات' : 'Filter Transactions',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                        color: primaryNavy,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      isArabic ? 'نوع الحركة' : 'Transaction Type',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: primaryNavy,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildModalFilterChip(
                          isArabic ? 'الكل' : 'All',
                          'all',
                          tempFilterType,
                              (val) => setModalState(() => tempFilterType = val),
                        ),
                        _buildModalFilterChip(
                          isArabic ? 'فواتير مشتريات' : 'Purchase Invoices',
                          'purchase',
                          tempFilterType,
                              (val) => setModalState(() => tempFilterType = val),
                        ),
                        _buildModalFilterChip(
                          isArabic ? 'سندات صرف' : 'Payment Vouchers',
                          'payment',
                          tempFilterType,
                              (val) => setModalState(() => tempFilterType = val),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Text(
                      isArabic ? 'الفترة الزمنية' : 'Date Range',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: primaryNavy,
                      ),
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: () async {
                        DateTimeRange? picked = await showDateRangePicker(
                          context: sheetContext,
                          initialDateRange:
                          tempStart != null && tempEnd != null
                              ? DateTimeRange(
                            start: tempStart!,
                            end: tempEnd!,
                          )
                              : null,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                          helpText: isArabic
                              ? 'اختر الفترة (من - إلى)'
                              : 'Select Range (From - To)',
                          cancelText: isArabic ? 'إلغاء' : 'Cancel',
                          confirmText: isArabic ? 'تأكيد' : 'Confirm',
                          builder: (context, child) {
                            return Theme(
                              data: Theme.of(context).copyWith(
                                scaffoldBackgroundColor: Colors.white,
                                colorScheme: ColorScheme.light(
                                  primary: brandOrange,
                                  onPrimary: Colors.white,
                                  surface: Colors.white,
                                  onSurface: primaryNavy,
                                ), dialogTheme: DialogThemeData(backgroundColor: Colors.white),
                              ),
                              child: Directionality(
                                textDirection: isArabic
                                    ? TextDirection.rtl
                                    : TextDirection.ltr,
                                child: child!,
                              ),
                            );
                          },
                        );
                        if (picked != null) {
                          setModalState(() {
                            tempStart = picked.start;
                            tempEnd = picked.end;
                          });
                        }
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade50,
                          border: Border.all(color: Colors.grey.shade300),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                tempStart != null && tempEnd != null
                                    ? (isArabic
                                    ? '${DateFormat('dd/MM/yyyy').format(tempStart!)}  إلى  ${DateFormat('dd/MM/yyyy').format(tempEnd!)}'
                                    : '${DateFormat('dd/MM/yyyy').format(tempStart!)}  to  ${DateFormat('dd/MM/yyyy').format(tempEnd!)}')
                                    : (isArabic
                                    ? 'اختر من الكالندر (من - إلى)'
                                    : 'Pick from calendar (From - To)'),
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 14,
                                  color: tempStart != null
                                      ? primaryNavy
                                      : Colors.grey.shade600,
                                  fontWeight: tempStart != null
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.calendar_month_rounded,
                              color: brandOrange,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: brandOrange,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                            onPressed: () {
                              setState(() {
                                _filterType = tempFilterType;
                                _startDate = tempStart;
                                _endDate = tempEnd;
                              });
                              Navigator.pop(ctx);
                            },
                            child: Text(
                              isArabic ? 'تطبيق الفلتر' : 'Apply Filter',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              side: BorderSide(
                                color: primaryNavy.withValues(alpha: 0.5),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () {
                              setState(() {
                                _filterType = 'all';
                                _startDate = null;
                                _endDate = null;
                              });
                              Navigator.pop(ctx);
                            },
                            child: Text(
                              isArabic ? 'مسح الفلتر' : 'Clear Filter',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: primaryNavy,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: MediaQuery.of(ctx).viewInsets.bottom),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildModalFilterChip(
      String label,
      String value,
      String currentValue,
      Function(String) onSelected,
      ) {
    bool isSelected = currentValue == value;
    return ChoiceChip(
      label: Text(
        label,
        style: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 13,
          fontWeight: FontWeight.bold,
        ),
      ),
      selected: isSelected,
      selectedColor: brandOrange,
      labelStyle: TextStyle(color: isSelected ? Colors.white : primaryNavy),
      backgroundColor: Colors.white,
      showCheckmark: false,
      side: BorderSide(color: isSelected ? brandOrange : Colors.grey.shade300),
      onSelected: (bool selected) {
        if (selected) onSelected(value);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    final String shortCurrency = isArabic ? 'ج' : 'EGP';
    final bool isSupplier = widget.partnerType == 'supplier';
    bool hasFilter = _filterType != 'all' || _startDate != null;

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
              size: 20,
              color: Colors.white,
            ),
            onPressed: () => Navigator.pop(context),
          )
              : null,
          actions: isArabic
              ? [
            IconButton(
              icon: const Icon(
                Icons.arrow_forward_ios,
                size: 20,
                color: Colors.white,
              ),
              onPressed: () => Navigator.pop(context),
            ),
            const SizedBox(width: 8),
          ]
              : null,
          title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                context.tr('كشف حساب', 'Account Statement'),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  widget.partnerName,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: Colors.white70,
                  ),
                ),
              ),
            ],
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
        ),
        body: Column(
          children: [
            // شريط الفلتر
            Padding(
              padding: const EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: 4,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    context.tr('تصفية الحركات', 'Filter Transactions'),
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: primaryNavy,
                    ),
                  ),
                  Row(
                    children: [
                      if (hasFilter) ...[
                        InkWell(
                          onTap: () => setState(() {
                            _filterType = 'all';
                            _startDate = null;
                            _endDate = null;
                          }),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            height: 38,
                            width: 38,
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.red.shade200),
                            ),
                            child: Icon(
                              Icons.close_rounded,
                              color: Colors.red.shade700,
                              size: 20,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      InkWell(
                        onTap: () => _showFilterBottomSheet(context),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          height: 38,
                          width: 38,
                          decoration: BoxDecoration(
                            color: hasFilter ? brandOrange : Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: brandOrange),
                          ),
                          child: Icon(
                            Icons.tune_rounded,
                            color: hasFilter ? Colors.white : brandOrange,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  )
                ],
              ),
            ),

            // بطاقة الرصيد الإجمالي (تقرأ مباشرة من جدول الموردين الجديد)
            StreamBuilder<DocumentSnapshot>(
              stream: _firestore
                  .collection(_targetCollection)
                  .doc(widget.partnerId)
                  .snapshots(),
              builder: (context, snapshot) {
                double liveBalance = widget.currentBalance;
                String phone = '';

                if (snapshot.hasData && snapshot.data!.exists) {
                  var data = snapshot.data!.data() as Map<String, dynamic>;
                  liveBalance = _parseSafeDouble(data['balance']);
                  phone = (data['phone'] ?? '').toString().trim();
                }

                bool isCreditor = liveBalance < 0;

                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 20,
                  ),
                  decoration: BoxDecoration(
                    color: brandOrange.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: brandOrange.withValues(alpha: 0.3),
                      width: 1.5,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // بيانات المورد
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isSupplier ? Icons.store : Icons.person,
                                    size: 14,
                                    color: brandOrange,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isSupplier
                                        ? context.tr('مورد', 'Supplier')
                                        : context.tr('عميل', 'Customer'),
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      color: Colors.black87,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Icon(Icons.phone, size: 14, color: primaryNavy),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    phone.isEmpty
                                        ? context.tr('بدون هاتف', 'No Phone')
                                        : phone,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      color: primaryNavy,
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            )
                          ],
                        ),
                      ),

                      // الرصيد الإجمالي
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              context.tr('الرصيد الإجمالي', 'Total Balance'),
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                color: Colors.grey.shade700,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: primaryNavy,
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: Text(
                                '${context.fmtNum(_formatMoney(liveBalance.abs()))} $currency',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isCreditor
                                    ? Colors.red.shade50
                                    : Colors.green.shade50,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                isCreditor
                                    ? context.tr(
                                  'دائن (له أموال)',
                                  'Creditor (Payable)',
                                )
                                    : context.tr(
                                  'مدين (عليه أموال)',
                                  'Debtor (Receivable)',
                                ),
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  color: isCreditor ? Colors.red : Colors.green,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Center(
                child: Text(
                  context.tr('كشف الحركات', 'Transactions Log'),
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: primaryNavy,
                  ),
                ),
              ),
            ),

            // قائمة الحركات (فواتير + سندات)
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: _firestore
                    .collection('ledger_entries')
                    .where('partnerId', isEqualTo: widget.partnerId)
                    .snapshots(),
                builder: (context, ledgerSnapshot) {
                  return StreamBuilder<QuerySnapshot>(
                    stream: _firestore
                        .collection('purchases')
                        .where('supplierName', isEqualTo: widget.partnerName)
                        .snapshots(),
                    builder: (context, purchasesSnapshot) {
                      if (ledgerSnapshot.connectionState ==
                          ConnectionState.waiting ||
                          purchasesSnapshot.connectionState ==
                              ConnectionState.waiting) {
                        return Center(
                          child: CircularProgressIndicator(color: brandOrange),
                        );
                      }

                      List<_EntryMap> combinedEntries = [];

                      if (ledgerSnapshot.hasData) {
                        for (var doc in ledgerSnapshot.data!.docs) {
                          var data = _EntryMap.from(
                            doc.data() as Map<String, dynamic>,
                          );
                          data['docId'] = doc.id;
                          data['source'] = 'payment';
                          data['displayDate'] =
                              data['date'] ?? data['timestamp'];
                          combinedEntries.add(data);
                        }
                      }

                      if (purchasesSnapshot.hasData) {
                        for (var doc in purchasesSnapshot.data!.docs) {
                          var data = _EntryMap.from(
                            doc.data() as Map<String, dynamic>,
                          );
                          data['docId'] = doc.id;
                          data['source'] = 'purchase';
                          data['displayDate'] =
                              data['date'] ?? data['createdAt'];
                          combinedEntries.add(data);
                        }
                      }

                      if (_filterType != 'all') {
                        combinedEntries = combinedEntries
                            .where((e) => e['source'] == _filterType)
                            .toList();
                      }

                      if (_startDate != null && _endDate != null) {
                        DateTime endOfDay = DateTime(
                          _endDate!.year,
                          _endDate!.month,
                          _endDate!.day,
                          23,
                          59,
                          59,
                        );
                        combinedEntries = combinedEntries.where((e) {
                          Timestamp? t = e['displayDate'] as Timestamp?;
                          if (t == null) return false;
                          DateTime d = t.toDate();
                          return d.isAfter(
                            _startDate!
                                .subtract(const Duration(seconds: 1)),
                          ) &&
                              d.isBefore(
                                endOfDay.add(const Duration(seconds: 1)),
                              );
                        }).toList();
                      }

                      combinedEntries.sort((a, b) {
                        Timestamp? timeA = a['displayDate'] as Timestamp?;
                        Timestamp? timeB = b['displayDate'] as Timestamp?;
                        if (timeA == null || timeB == null) return 0;
                        return timeB.compareTo(timeA);
                      });

                      if (combinedEntries.isEmpty) {
                        return Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.receipt_long,
                                size: 50,
                                color: Colors.grey.shade300,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                context.tr(
                                  'لا توجد حركات تطابق الفلتر.',
                                  'No transactions match the filter.',
                                ),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  color: Colors.grey.shade600,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      return ListView.builder(
                        itemCount: combinedEntries.length,
                        padding: const EdgeInsets.only(
                          left: 16,
                          right: 16,
                          top: 8,
                          bottom: 90,
                        ),
                        itemBuilder: (context, index) {
                          var entryData = combinedEntries[index];

                          bool isPurchase = entryData['source'] == 'purchase';
                          String title = isPurchase
                              ? (isArabic
                              ? 'فاتورة مشتريات #${entryData['invoiceNumber'] ?? ''}'
                              : 'Purchase Invoice #${entryData['invoiceNumber'] ?? ''}')
                              : context.tr(
                            'سند صرف (دفعة نقدية)',
                            'Payment Voucher (Cash)',
                          );
                          double amount = isPurchase
                              ? _parseSafeDouble(entryData['totalAmount'])
                              : _parseSafeDouble(entryData['amount']);
                          String note = isPurchase
                              ? (isArabic
                              ? '${context.fmtNum(entryData['itemCount'] ?? 0)} أصناف'
                              : '${entryData['itemCount'] ?? 0} Items')
                              : (entryData['note'] ?? '').toString();
                          Timestamp? date =
                          entryData['displayDate'] as Timestamp?;

                          IconData actionIcon = isPurchase
                              ? Icons.shopping_cart_outlined
                              : Icons.payments_outlined;
                          Color actionColor =
                          isPurchase ? Colors.blue.shade700 : brandOrange;
                          Color bgColor = isPurchase
                              ? Colors.blue.shade50
                              : brandOrange.withValues(alpha: 0.1);

                          Color amountBgColor =
                          isPurchase ? primaryNavy : brandOrange;

                          return Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(color: Colors.grey.shade200),
                            ),
                            margin: const EdgeInsets.only(bottom: 12),
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              onTap: () {
                                if (!isPurchase) {
                                  var docToEdit = ledgerSnapshot.data!.docs
                                      .firstWhere(
                                        (doc) => doc.id == entryData['docId'],
                                  );
                                  _showPaymentSheet(
                                    context,
                                    existingDoc: docToEdit,
                                  );
                                } else {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        context.tr(
                                          'فواتير المشتريات تُعرض وتُعدل من قسم المشتريات',
                                          'Purchase invoices are viewed and edited from the Purchases section',
                                        ),
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                              },
                              leading: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: bgColor,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  actionIcon,
                                  color: actionColor,
                                  size: 22,
                                ),
                              ),
                              title: Text(
                                title,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: primaryNavy,
                                ),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 4),
                                  Text(
                                    note,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                                  Text(
                                    _formatDate(context, date),
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 10,
                                      color: Colors.grey,
                                    ),
                                  ),
                                ],
                              ),
                              trailing: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: amountBgColor,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      '${context.fmtNum(_formatMoney(amount))} $shortCurrency',
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  if (!isPurchase) ...[
                                    const SizedBox(height: 4),
                                    InkWell(
                                      onTap: () {
                                        var docToDelete = ledgerSnapshot
                                            .data!.docs
                                            .firstWhere(
                                              (doc) =>
                                          doc.id == entryData['docId'],
                                        );
                                        _deleteLedgerEntry(docToDelete);
                                      },
                                      child: Text(
                                        context.tr('حذف السند', 'Delete'),
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 10,
                                          color: Colors.red,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    )
                                  ]
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _showPaymentSheet(context),
          backgroundColor: brandOrange,
          elevation: 2,
          icon: const Icon(Icons.add_card, color: Colors.white, size: 20),
          label: Text(
            isSupplier
                ? context.tr('سند صرف', 'Payment Voucher')
                : context.tr('سند قبض', 'Receipt Voucher'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );
  }
}