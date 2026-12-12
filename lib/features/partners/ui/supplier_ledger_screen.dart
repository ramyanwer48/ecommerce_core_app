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
  final String? stockSupplierId;
  final String? onDemandSupplierId;

  const PartnerLedgerScreen({
    super.key,
    required this.partnerId,
    required this.partnerName,
    required this.partnerType,
    required this.currentBalance,
    this.stockSupplierId,
    this.onDemandSupplierId,
  });

  @override
  State<PartnerLedgerScreen> createState() => _PartnerLedgerScreenState();
}

class _PartnerLedgerScreenState extends State<PartnerLedgerScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;

  bool get _isSupplier => widget.partnerType == 'supplier';

  String get _effectiveStockSupplierId {
    if (widget.stockSupplierId != null &&
        widget.stockSupplierId!.trim().isNotEmpty) {
      return widget.stockSupplierId!.trim();
    }
    return _isSupplier ? widget.partnerId : '';
  }

  String get _effectiveOnDemandSupplierId {
    if (widget.onDemandSupplierId != null &&
        widget.onDemandSupplierId!.trim().isNotEmpty) {
      return widget.onDemandSupplierId!.trim();
    }
    return '';
  }

  String get _targetCollection =>
      widget.partnerType == 'customer' ? 'customers' : 'suppliers';

  // متغيرات الفلتر
  DateTime? _startDate;
  DateTime? _endDate;
  String _filterType = 'all'; // all, purchase, payment, return, discount

  double _parseSafeDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString()) ?? 0.0;
  }

  String _formatMoney(double amount) {
    return amount.toStringAsFixed(2).replaceAll(RegExp(r'\.00$'), '');
  }

  String _purchaseSettlementBadge(Map<String, dynamic> data, bool isArabic) {
    final total = _parseSafeDouble(data['totalAmount'] ?? data['amount']);
    final paid = _parseSafeDouble(
      data['paidAmount'] ?? data['amountPaid'] ?? data['cashPaid'] ?? 0,
    );
    final status = (data['paymentStatus'] ?? '').toString().toLowerCase();

    if (status == 'paid' || (total > 0 && paid >= total - 0.01)) {
      return isArabic ? 'فاتورة مخزون — مدفوعة' : 'Stock Invoice — Paid';
    }
    if (paid > 0 && paid < total - 0.01) {
      return isArabic ? 'فاتورة مخزون — سداد جزئي' : 'Stock Invoice — Partial';
    }
    return isArabic ? 'فاتورة مخزون — آجل' : 'Stock Invoice — Credit';
  }

  /// نافذة تسجيل سند صرف / سداد (مخزون أو توريد)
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

    bool isSupplier = _isSupplier;
    String selectedTrack = 'stock'; // 'stock' | 'on_demand'
    String selectedMethod = isArabic ? 'نقدي / كاش' : 'Cash';
    final List<String> paymentMethods = isArabic
        ? ['نقدي / كاش', 'إنستا باي', 'تحويل بنكي', 'محفظة إلكترونية']
        : ['Cash', 'InstaPay', 'Bank Transfer', 'E-Wallet'];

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
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setModalState) {
          return Directionality(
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
                        margin: const EdgeInsets.only(bottom: 18),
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
                    const SizedBox(height: 18),
                    if (!isEditing &&
                        isSupplier &&
                        _effectiveOnDemandSupplierId.isNotEmpty) ...[
                      Text(
                        isArabic ? 'حساب السداد:' : 'Settlement Track:',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: primaryNavy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _buildModalFilterChip(
                              isArabic ? 'حساب المخزون' : 'Stock Account',
                              'stock',
                              selectedTrack,
                                  (v) => setModalState(() => selectedTrack = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildModalFilterChip(
                              isArabic ? 'حساب التوريد' : 'On-Demand',
                              'on_demand',
                              selectedTrack,
                                  (v) => setModalState(() => selectedTrack = v),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (!isEditing && isSupplier) ...[
                      Text(
                        isArabic ? 'طريقة / خزينة السداد:' : 'Payment Channel:',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: primaryNavy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: paymentMethods
                            .map(
                              (m) => _buildModalFilterChip(
                            m,
                            m,
                            selectedMethod,
                                (v) => setModalState(() => selectedMethod = v),
                          ),
                        )
                            .toList(),
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextField(
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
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
                    const SizedBox(height: 14),
                    TextField(
                      controller: noteController,
                      style: const TextStyle(fontFamily: 'Cairo'),
                      decoration: InputDecoration(
                        labelText:
                        isArabic ? 'البيان (اختياري)' : 'Note (Optional)',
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
                    const SizedBox(height: 26),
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
                          final String cleanNote = noteController.text.trim();

                          if (isEditing) {
                            double oldAmount = 0.0;
                            if (data != null && data.containsKey('amount')) {
                              oldAmount = _parseSafeDouble(data['amount']);
                            }
                            double difference = newAmount - oldAmount;

                            DocumentReference ledgerRef = existingDoc.reference;
                            batch.update(ledgerRef, {
                              'amount': newAmount,
                              'note': cleanNote.isEmpty
                                  ? 'سند صرف معدل'
                                  : cleanNote,
                              'updatedAt': FieldValue.serverTimestamp(),
                            });

                            if (difference != 0 &&
                                _effectiveStockSupplierId.isNotEmpty) {
                              DocumentReference supplierRef = _firestore
                                  .collection(_targetCollection)
                                  .doc(_effectiveStockSupplierId);
                              batch.update(supplierRef, {
                                'balance': FieldValue.increment(difference),
                              });
                            }
                          } else if (isSupplier &&
                              selectedTrack == 'on_demand' &&
                              _effectiveOnDemandSupplierId.isNotEmpty) {
                            final odSupRef = _firestore
                                .collection('on_demand_suppliers')
                                .doc(_effectiveOnDemandSupplierId);
                            final odLedgerRef =
                            _firestore.collection('on_demand_ledger').doc();

                            batch.update(odSupRef, {
                              'payableBalance':
                              FieldValue.increment(-newAmount),
                              'totalPaidHistorically':
                              FieldValue.increment(newAmount),
                              'updatedAt': FieldValue.serverTimestamp(),
                            });
                            batch.set(odLedgerRef, {
                              'entityType': 'supplier',
                              'entityId': _effectiveOnDemandSupplierId,
                              'entityName': widget.partnerName,
                              'txType': 'supplierSettlement',
                              'sourceTrack': 'on_demand',
                              'entryKind': 'payment',
                              'amount': -newAmount,
                              'debit': newAmount,
                              'credit': 0.0,
                              'paymentMethod': selectedMethod,
                              'notes': cleanNote.isEmpty
                                  ? 'سداد مستحقات توريد ($selectedMethod)'
                                  : '$cleanNote ($selectedMethod)',
                              'isReversal': false,
                              'timestamp': FieldValue.serverTimestamp(),
                            });
                          } else {
                            final String targetDocId =
                            _effectiveStockSupplierId.isNotEmpty
                                ? _effectiveStockSupplierId
                                : widget.partnerId;
                            DocumentReference supplierRef = _firestore
                                .collection(_targetCollection)
                                .doc(targetDocId);
                            DocumentReference ledgerRef =
                            _firestore.collection('ledger_entries').doc();
                            batch.set(ledgerRef, {
                              'partnerId': targetDocId,
                              'accountId': targetDocId,
                              'partnerName': widget.partnerName,
                              'type': 'payment',
                              'transactionType': 'supplier_payment',
                              'sourceTrack': 'owned_stock',
                              'paymentMethod': selectedMethod,
                              'amount': newAmount,
                              'date': FieldValue.serverTimestamp(),
                              'timestamp': FieldValue.serverTimestamp(),
                              'note': cleanNote.isEmpty
                                  ? 'سند صرف ($selectedMethod)'
                                  : '$cleanNote ($selectedMethod)',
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
                                      ? 'تم تسجيل السند وتحديث الرصيد بنجاح'
                                      : 'Transaction recorded and balance updated successfully'),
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
          );
        },
      ),
    );
  }

  /// نافذة تسجيل مرتجع للمورد أو خصم مكتسب / تسوية
  void _showAdjustmentSheet(
      BuildContext context, {
        required bool isReturnToSupplier,
      }) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController amountCtrl = TextEditingController();
    final TextEditingController reasonCtrl = TextEditingController();
    String selectedTrack =
    _effectiveStockSupplierId.isNotEmpty ? 'stock' : 'on_demand';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setModalState) {
          return Directionality(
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
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    Text(
                      isReturnToSupplier
                          ? (isArabic
                          ? 'تسجيل مرتجع للمورد — ${widget.partnerName}'
                          : 'Return to Supplier — ${widget.partnerName}')
                          : (isArabic
                          ? 'خصم مكتسب / تسوية — ${widget.partnerName}'
                          : 'Earned Discount / Adjustment — ${widget.partnerName}'),
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                        color: primaryNavy,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    if (_effectiveStockSupplierId.isNotEmpty &&
                        _effectiveOnDemandSupplierId.isNotEmpty) ...[
                      Row(
                        children: [
                          Expanded(
                            child: _buildModalFilterChip(
                              isArabic ? 'حساب المخزون' : 'Stock',
                              'stock',
                              selectedTrack,
                                  (v) => setModalState(() => selectedTrack = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildModalFilterChip(
                              isArabic ? 'حساب التوريد' : 'On-Demand',
                              'on_demand',
                              selectedTrack,
                                  (v) => setModalState(() => selectedTrack = v),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 22,
                        color: primaryNavy,
                      ),
                      textAlign: TextAlign.center,
                      decoration: InputDecoration(
                        labelText: isReturnToSupplier
                            ? (isArabic
                            ? 'قيمة المرتجع (ج.م)'
                            : 'Return Value (EGP)')
                            : (isArabic
                            ? 'قيمة الخصم المكتسب / التسوية (ج.م)'
                            : 'Discount / Adjustment (EGP)'),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: brandOrange, width: 2),
                        ),
                        suffixText: isArabic ? 'ج.م' : 'EGP',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: reasonCtrl,
                      style: const TextStyle(fontFamily: 'Cairo'),
                      decoration: InputDecoration(
                        labelText: isArabic
                            ? 'السبب / رقم الفاتورة أو الأوردر'
                            : 'Reason / Invoice or Order Ref',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: brandOrange, width: 2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                        isReturnToSupplier ? Colors.indigo : primaryNavy,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      onPressed: () async {
                        final rawAmt = amountCtrl.text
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
                        final val = double.tryParse(rawAmt) ?? 0.0;
                        if (val <= 0) return;

                        final noteText = reasonCtrl.text.trim().isEmpty
                            ? (isReturnToSupplier
                            ? 'مرتجع بضاعة للمورد'
                            : 'خصم مكتسب / تسوية حساب')
                            : reasonCtrl.text.trim();

                        final batch = _firestore.batch();
                        if (selectedTrack == 'on_demand' &&
                            _effectiveOnDemandSupplierId.isNotEmpty) {
                          final odSupRef = _firestore
                              .collection('on_demand_suppliers')
                              .doc(_effectiveOnDemandSupplierId);
                          final odLedgerRef =
                          _firestore.collection('on_demand_ledger').doc();
                          batch.update(odSupRef, {
                            'payableBalance': FieldValue.increment(-val),
                            'updatedAt': FieldValue.serverTimestamp(),
                          });
                          batch.set(odLedgerRef, {
                            'entityType': 'supplier',
                            'entityId': _effectiveOnDemandSupplierId,
                            'entityName': widget.partnerName,
                            'txType': isReturnToSupplier
                                ? 'supplierReturn'
                                : 'supplierDiscount',
                            'sourceTrack': 'on_demand',
                            'entryKind':
                            isReturnToSupplier ? 'return' : 'discount',
                            'amount': -val,
                            'debit': val,
                            'credit': 0.0,
                            'paymentMethod': 'Account Adjustment',
                            'notes': noteText,
                            'isReversal': false,
                            'timestamp': FieldValue.serverTimestamp(),
                          });
                        } else {
                          final stockId = _effectiveStockSupplierId.isNotEmpty
                              ? _effectiveStockSupplierId
                              : widget.partnerId;
                          final supRef =
                          _firestore.collection('suppliers').doc(stockId);
                          final ledgerRef =
                          _firestore.collection('ledger_entries').doc();
                          batch.update(supRef, {
                            'balance': FieldValue.increment(val),
                          });
                          batch.set(ledgerRef, {
                            'partnerId': stockId,
                            'accountId': stockId,
                            'partnerName': widget.partnerName,
                            'type': isReturnToSupplier
                                ? 'supplier_return'
                                : 'discount_earned',
                            'transactionType': isReturnToSupplier
                                ? 'supplier_return'
                                : 'discount_earned',
                            'sourceTrack': 'owned_stock',
                            'amount': val,
                            'date': FieldValue.serverTimestamp(),
                            'timestamp': FieldValue.serverTimestamp(),
                            'note': noteText,
                          });
                        }

                        await batch.commit();
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isReturnToSupplier
                                    ? (isArabic
                                    ? 'تم تسجيل المرتجع وتعديل رصيد المورد بنجاح'
                                    : 'Supplier return recorded')
                                    : (isArabic
                                    ? 'تم تسجيل الخصم المكتسب وتعديل رصيد المورد بنجاح'
                                    : 'Earned discount recorded'),
                                style: const TextStyle(fontFamily: 'Cairo'),
                              ),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      },
                      child: Text(
                        isArabic ? 'اعتماد وحفظ القيد' : 'Save Entry',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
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

        if (_effectiveStockSupplierId.isNotEmpty) {
          DocumentReference supplierRef = _firestore
              .collection(_targetCollection)
              .doc(_effectiveStockSupplierId);
          batch.update(supplierRef, {
            'balance': FieldValue.increment(-amount),
          });
        }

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
                    const SizedBox(height: 20),
                    Text(
                      isArabic ? 'نوع الحركة' : 'Transaction Type',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: primaryNavy,
                      ),
                    ),
                    const SizedBox(height: 10),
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
                          isArabic ? 'فواتير وتوريد' : 'Invoices & OD',
                          'purchase',
                          tempFilterType,
                              (val) => setModalState(() => tempFilterType = val),
                        ),
                        _buildModalFilterChip(
                          isArabic ? 'سندات سداد' : 'Payments',
                          'payment',
                          tempFilterType,
                              (val) => setModalState(() => tempFilterType = val),
                        ),
                        _buildModalFilterChip(
                          isArabic ? 'مرتجعات' : 'Returns',
                          'return',
                          tempFilterType,
                              (val) => setModalState(() => tempFilterType = val),
                        ),
                        _buildModalFilterChip(
                          isArabic ? 'خصومات وتسويات' : 'Discounts',
                          'discount',
                          tempFilterType,
                              (val) => setModalState(() => tempFilterType = val),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text(
                      isArabic ? 'الفترة الزمنية' : 'Date Range',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: primaryNavy,
                      ),
                    ),
                    const SizedBox(height: 10),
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
                                ),
                                dialogTheme: const DialogThemeData(
                                  backgroundColor: Colors.white,
                                ),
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
                    const SizedBox(height: 28),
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
    final bool isSupplier = _isSupplier;
    final String stockId = _effectiveStockSupplierId;
    final String odId = _effectiveOnDemandSupplierId;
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
                context.tr('كشف حساب شامل', 'Unified Statement'),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 17.5,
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
                    fontSize: 13.5,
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
                top: 14,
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
                  ),
                ],
              ),
            ),

            // بطاقة الأرصدة الموحّدة (المخزون + التوريد + الصافي النهائي)
            StreamBuilder<DocumentSnapshot?>(
              stream: stockId.isNotEmpty
                  ? _firestore
                  .collection(_targetCollection)
                  .doc(stockId)
                  .snapshots()
                  : Stream.value(null),
              builder: (context, stockSnap) {
                return StreamBuilder<DocumentSnapshot?>(
                  stream: odId.isNotEmpty
                      ? _firestore
                      .collection('on_demand_suppliers')
                      .doc(odId)
                      .snapshots()
                      : Stream.value(null),
                  builder: (context, odSnap) {
                    double stockBalance =
                    stockId.isNotEmpty ? widget.currentBalance : 0.0;
                    String phone = '';
                    if (stockSnap.hasData &&
                        stockSnap.data != null &&
                        stockSnap.data!.exists) {
                      final sData =
                      stockSnap.data!.data() as Map<String, dynamic>;
                      stockBalance = _parseSafeDouble(sData['balance']);
                      phone = (sData['phone'] ?? '').toString().trim();
                    }

                    double odPayable = 0.0;
                    double odPending = 0.0;
                    if (odSnap.hasData &&
                        odSnap.data != null &&
                        odSnap.data!.exists) {
                      final oData =
                      odSnap.data!.data() as Map<String, dynamic>;
                      odPayable = _parseSafeDouble(oData['payableBalance']);
                      odPending = _parseSafeDouble(oData['pendingBalance']);
                      if (phone.isEmpty) {
                        phone = (oData['phone'] ?? '').toString().trim();
                      }
                    }

                    final double odTotalDue = odPayable + odPending;
                    final double netCombined = stockBalance - odTotalDue;
                    final bool isCreditor = netCombined < 0;

                    return Container(
                      width: double.infinity,
                      margin: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: brandOrange.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: brandOrange.withValues(alpha: 0.35),
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        children: [
                          Row(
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
                                          ? (stockId.isNotEmpty && odId.isNotEmpty
                                          ? context.tr(
                                        'مورد مخزون + توريد',
                                        'Hybrid Supplier',
                                      )
                                          : context.tr('مورد', 'Supplier'))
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
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  phone.isEmpty
                                      ? context.tr('بدون هاتف', 'No Phone')
                                      : phone,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    color: primaryNavy,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: netCombined.abs() < 0.01
                                      ? Colors.grey.shade100
                                      : (isCreditor
                                      ? Colors.red.shade50
                                      : Colors.green.shade50),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  netCombined.abs() < 0.01
                                      ? context.tr('متوازن (0.00)', 'Settled')
                                      : (isCreditor
                                      ? context.tr(
                                    'دائن (له أموال)',
                                    'Creditor (Payable)',
                                  )
                                      : context.tr(
                                    'مدين (عليه أموال)',
                                    'Debtor (Receivable)',
                                  )),
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    color: netCombined.abs() < 0.01
                                        ? Colors.grey.shade700
                                        : (isCreditor
                                        ? Colors.red
                                        : Colors.green),
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _miniBalanceBox(
                                  label: isArabic ? 'حساب المخزون' : 'Stock',
                                  value:
                                  '${context.fmtNum(_formatMoney(stockBalance.abs()))} $shortCurrency',
                                  color: Colors.blue.shade700,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _miniBalanceBox(
                                  label: isArabic ? 'حساب التوريد' : 'On-Demand',
                                  value:
                                  '${context.fmtNum(_formatMoney(odTotalDue))} $shortCurrency',
                                  color: brandOrange,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _miniBalanceBox(
                                  label: isArabic ? 'الصافي الموحّد' : 'Net Total',
                                  value:
                                  '${context.fmtNum(_formatMoney(netCombined.abs()))} $shortCurrency',
                                  color: primaryNavy,
                                ),
                              ),
                            ],
                          ),
                          if (isSupplier) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _showAdjustmentSheet(
                                      context,
                                      isReturnToSupplier: true,
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: Colors.white,
                                      foregroundColor: Colors.indigo.shade700,
                                      side: BorderSide(
                                        color: Colors.indigo.shade300,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 7,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.assignment_return_outlined,
                                      size: 16,
                                    ),
                                    label: Text(
                                      isArabic ? 'مرتجع لمورد' : 'Return',
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _showAdjustmentSheet(
                                      context,
                                      isReturnToSupplier: false,
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: Colors.white,
                                      foregroundColor: primaryNavy,
                                      side: BorderSide(
                                        color: primaryNavy.withValues(
                                          alpha: 0.4,
                                        ),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 7,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.discount_outlined,
                                      size: 16,
                                    ),
                                    label: Text(
                                      isArabic ? 'خصم / تسوية' : 'Discount',
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                );
              },
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Center(
                child: Text(
                  context.tr('كشف الحركات الشامل', 'Unified Transactions Log'),
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 15.5,
                    color: primaryNavy,
                  ),
                ),
              ),
            ),

            // قائمة الحركات الموحّدة (مخزون + توريد + سداد + مرتجع + خصم)
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: stockId.isNotEmpty
                    ? _firestore
                    .collection('ledger_entries')
                    .where('partnerId', isEqualTo: stockId)
                    .snapshots()
                    : const Stream.empty(),
                initialData: null,
                builder: (context, ledgerSnapshot) {
                  return StreamBuilder<QuerySnapshot>(
                    stream: isSupplier
                        ? _firestore
                        .collection('purchases')
                        .where('supplierName', isEqualTo: widget.partnerName)
                        .snapshots()
                        : const Stream.empty(),
                    initialData: null,
                    builder: (context, purchasesSnapshot) {
                      return StreamBuilder<QuerySnapshot?>(
                        stream: odId.isNotEmpty
                            ? _firestore
                            .collection('on_demand_ledger')
                            .where('entityId', isEqualTo: odId)
                            .snapshots()
                            : Stream.value(null),
                        builder: (context, odLedgerSnapshot) {
                          if ((stockId.isNotEmpty &&
                              ledgerSnapshot.connectionState ==
                                  ConnectionState.waiting) ||
                              (isSupplier &&
                                  purchasesSnapshot.connectionState ==
                                      ConnectionState.waiting)) {
                            return Center(
                              child: CircularProgressIndicator(
                                color: brandOrange,
                              ),
                            );
                          }

                          List<_EntryMap> combinedEntries = [];

                          if (ledgerSnapshot.hasData) {
                            for (var doc in ledgerSnapshot.data!.docs) {
                              var data = _EntryMap.from(
                                doc.data() as Map<String, dynamic>,
                              );
                              final String rawType =
                              (data['type'] ?? data['transactionType'] ?? '')
                                  .toString()
                                  .toLowerCase();
                              String bucket = 'payment';
                              String tagLabel = isArabic
                                  ? 'سند صرف (مخزون)'
                                  : 'Stock Payment';
                              if (rawType.contains('return')) {
                                bucket = 'return';
                                tagLabel = isArabic
                                    ? 'مرتجع للمورد (مخزون)'
                                    : 'Stock Return';
                              } else if (rawType.contains('discount')) {
                                bucket = 'discount';
                                tagLabel = isArabic
                                    ? 'خصم مكتسب (مخزون)'
                                    : 'Stock Discount';
                              }
                              data['docId'] = doc.id;
                              data['source'] = bucket;
                              data['badgeLabel'] = tagLabel;
                              data['canEditLedger'] = true;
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
                              data['badgeLabel'] =
                                  _purchaseSettlementBadge(data, isArabic);
                              data['canEditLedger'] = false;
                              data['displayDate'] =
                                  data['date'] ?? data['createdAt'];
                              combinedEntries.add(data);
                            }
                          }

                          if (odLedgerSnapshot.hasData &&
                              odLedgerSnapshot.data != null) {
                            for (var doc in odLedgerSnapshot.data!.docs) {
                              var data = _EntryMap.from(
                                doc.data() as Map<String, dynamic>,
                              );
                              final String rawTx =
                              (data['txType'] ?? data['entryKind'] ?? '')
                                  .toString()
                                  .toLowerCase();
                              String bucket = 'purchase';
                              String tagLabel = isArabic
                                  ? 'سحب توريد بدون مخزون'
                                  : 'On-Demand Order';
                              if (rawTx.contains('settlement') ||
                                  rawTx.contains('payment')) {
                                bucket = 'payment';
                                tagLabel = isArabic
                                    ? 'سداد توريد'
                                    : 'On-Demand Payment';
                              } else if (rawTx.contains('return')) {
                                bucket = 'return';
                                tagLabel = isArabic
                                    ? 'مرتجع توريد'
                                    : 'On-Demand Return';
                              } else if (rawTx.contains('discount')) {
                                bucket = 'discount';
                                tagLabel = isArabic
                                    ? 'خصم توريد'
                                    : 'On-Demand Discount';
                              }
                              data['docId'] = doc.id;
                              data['source'] = bucket;
                              data['badgeLabel'] = tagLabel;
                              data['canEditLedger'] = false;
                              data['isOdEntry'] = true;
                              data['displayDate'] =
                                  data['timestamp'] ?? data['date'];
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
                                _startDate!.subtract(
                                  const Duration(seconds: 1),
                                ),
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
                              final String source =
                              (entryData['source'] ?? 'payment').toString();
                              final bool isOdEntry =
                                  entryData['isOdEntry'] == true;
                              final bool canEdit =
                                  entryData['canEditLedger'] == true;
                              final String badgeText =
                              (entryData['badgeLabel'] ?? '').toString();

                              String title;
                              double amount;
                              String note;

                              if (isOdEntry) {
                                final orderNum = entryData['orderNumber'];
                                title = orderNum != null
                                    ? (isArabic
                                    ? 'أوردر توريد #OD-$orderNum'
                                    : 'On-Demand #OD-$orderNum')
                                    : (entryData['notes'] ?? badgeText)
                                    .toString();
                                amount = _parseSafeDouble(
                                  entryData['amount'],
                                ).abs();
                                note =
                                    (entryData['notes'] ?? entryData['paymentMethod'] ?? '')
                                        .toString();
                              } else if (source == 'purchase' &&
                                  entryData.containsKey('totalAmount')) {
                                title = isArabic
                                    ? 'فاتورة مشتريات #${entryData['invoiceNumber'] ?? ''}'
                                    : 'Purchase Invoice #${entryData['invoiceNumber'] ?? ''}';
                                amount =
                                    _parseSafeDouble(entryData['totalAmount']);
                                note = isArabic
                                    ? '${context.fmtNum(entryData['itemCount'] ?? 0)} أصناف'
                                    : '${entryData['itemCount'] ?? 0} Items';
                              } else {
                                title = badgeText.isNotEmpty
                                    ? badgeText
                                    : context.tr(
                                  'سند صرف (دفعة نقدية)',
                                  'Payment Voucher (Cash)',
                                );
                                amount =
                                    _parseSafeDouble(entryData['amount']).abs();
                                note = (entryData['note'] ??
                                    entryData['notes'] ??
                                    '')
                                    .toString();
                              }

                              Timestamp? date =
                              entryData['displayDate'] as Timestamp?;

                              IconData actionIcon = source == 'return'
                                  ? Icons.assignment_return_rounded
                                  : (source == 'discount'
                                  ? Icons.discount_outlined
                                  : (source == 'purchase'
                                  ? Icons.shopping_cart_outlined
                                  : Icons.payments_outlined));
                              Color actionColor = source == 'return'
                                  ? Colors.indigo.shade700
                                  : (source == 'discount'
                                  ? Colors.green.shade700
                                  : (source == 'purchase'
                                  ? Colors.blue.shade700
                                  : brandOrange));
                              Color bgColor = actionColor.withValues(alpha: 0.1);
                              Color amountBgColor =
                              source == 'purchase' ? primaryNavy : actionColor;

                              return Card(
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(color: Colors.grey.shade200),
                                ),
                                margin: const EdgeInsets.only(bottom: 12),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  onTap: () {
                                    if (canEdit && ledgerSnapshot.hasData) {
                                      var docToEdit =
                                      ledgerSnapshot.data!.docs.firstWhere(
                                            (doc) => doc.id == entryData['docId'],
                                      );
                                      _showPaymentSheet(
                                        context,
                                        existingDoc: docToEdit,
                                      );
                                    } else {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            context.tr(
                                              'فواتير المشتريات وحركات التوريد تُراجع من قسمها المخصص',
                                              'Invoices and on-demand entries are managed from their sections',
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
                                      size: 21,
                                    ),
                                  ),
                                  title: Text(
                                    title,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.8,
                                      color: primaryNavy,
                                    ),
                                  ),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                    children: [
                                      if (badgeText.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 1.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: actionColor.withValues(
                                              alpha: 0.1,
                                            ),
                                            borderRadius:
                                            BorderRadius.circular(5),
                                          ),
                                          child: Text(
                                            badgeText,
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              color: actionColor,
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (note.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          note,
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 12,
                                            color: Colors.grey.shade600,
                                          ),
                                        ),
                                      ],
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
                                          borderRadius:
                                          BorderRadius.circular(20),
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
                                      if (canEdit &&
                                          ledgerSnapshot.hasData) ...[
                                        const SizedBox(height: 4),
                                        InkWell(
                                          onTap: () {
                                            var docToDelete =
                                            ledgerSnapshot.data!.docs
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
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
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

  Widget _miniBalanceBox({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Colors.grey,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}