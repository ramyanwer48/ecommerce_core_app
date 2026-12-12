import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../../core/localization/locale_cubit.dart';

class TreasuryScreen extends StatefulWidget {
  const TreasuryScreen({super.key});

  @override
  State<TreasuryScreen> createState() => _TreasuryScreenState();
}

class _TreasuryScreenState extends State<TreasuryScreen> with SingleTickerProviderStateMixin {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;

  late TabController _tabController;
  DateTimeRange? _selectedDateRange;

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
    return double.tryParse(val.toString()) ?? 0.0;
  }

  void _showCustomSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(isError ? Icons.error_outline : Icons.check_circle_outline, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14),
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
          colorScheme: ColorScheme.light(primary: brandOrange, onPrimary: Colors.white, onSurface: primaryNavy),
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
    DateTime dt = timestamp.toDate();
    DateTime justDt = DateTime(dt.year, dt.month, dt.day);
    DateTime start = DateTime(_selectedDateRange!.start.year, _selectedDateRange!.start.month, _selectedDateRange!.start.day);
    DateTime end = DateTime(_selectedDateRange!.end.year, _selectedDateRange!.end.month, _selectedDateRange!.end.day);
    return !(justDt.isBefore(start) || justDt.isAfter(end));
  }

  void _showAddExpenseSheet() {
    final bool isArabic = context.isArabicRead;
    TextEditingController amountCtrl = TextEditingController();
    TextEditingController noteCtrl = TextEditingController();
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Container(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 20, right: 20, top: 20),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(color: Colors.red.shade50, shape: BoxShape.circle),
                              child: const Icon(Icons.money_off_rounded, color: Colors.red, size: 20),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              isArabic ? 'تسجيل مصروف جديد' : 'Record New Expense',
                              style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, color: primaryNavy, fontSize: 16),
                            ),
                          ],
                        ),
                        IconButton(icon: const Icon(Icons.close, color: Colors.grey), onPressed: () => Navigator.pop(ctx)),
                      ],
                    ),
                    const Divider(),
                    const SizedBox(height: 10),

                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.red),
                      textAlign: TextAlign.center,
                      decoration: InputDecoration(
                        labelText: isArabic ? 'المبلغ (ج.م)' : 'Amount (EGP)',
                        labelStyle: const TextStyle(fontFamily: 'Cairo', fontSize: 13),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.red, width: 2)),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        prefixIcon: const Icon(Icons.attach_money),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: noteCtrl,
                      style: const TextStyle(fontFamily: 'Cairo'),
                      decoration: InputDecoration(
                        labelText: isArabic ? 'بند المصروف والبيان' : 'Expense Category & Note',
                        hintText: isArabic ? 'مثال: كهرباء، بوفيه، رواتب...' : 'e.g., Electricity, Utilities, Salaries...',
                        labelStyle: const TextStyle(fontFamily: 'Cairo', fontSize: 13),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.red, width: 2)),
                        prefixIcon: const Icon(Icons.notes),
                      ),
                    ),
                    const SizedBox(height: 24),

                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red.shade600,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: isSaving
                          ? null
                          : () async {
                        double amount = double.tryParse(amountCtrl.text) ?? 0.0;
                        String note = noteCtrl.text.trim();

                        if (amount <= 0 || note.isEmpty) {
                          _showCustomSnackBar(
                            isArabic ? 'يرجى إدخال المبلغ والبيان' : 'Please enter amount and note',
                            isError: true,
                          );
                          return;
                        }

                        setSheetState(() => isSaving = true);
                        try {
                          WriteBatch batch = _firestore.batch();
                          DocumentReference ledgerRef = _firestore.collection('ledger_entries').doc();
                          DocumentReference expenseRef = _firestore.collection('expenses').doc(ledgerRef.id);

                          Map<String, dynamic> expenseData = {
                            'id': ledgerRef.id,
                            'type': 'expense',
                            'transactionType': 'expense',
                            'amount': amount,
                            'date': FieldValue.serverTimestamp(),
                            'timestamp': FieldValue.serverTimestamp(),
                            'note': note,
                            'description': note,
                            'partnerName': 'مصروفات تشغيلية',
                          };

                          batch.set(ledgerRef, expenseData);
                          batch.set(expenseRef, expenseData);
                          await batch.commit();

                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            _showCustomSnackBar(
                              isArabic
                                  ? 'تم تسجيل المصروف وخصمه من الخزينة بنجاح'
                                  : 'Expense recorded and deducted from treasury successfully',
                            );
                          }
                        } catch (e) {
                          setSheetState(() => isSaving = false);
                          _showCustomSnackBar(
                            isArabic ? 'حدث خطأ أثناء الحفظ' : 'Error while saving',
                            isError: true,
                          );
                        }
                      },
                      child: isSaving
                          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : Text(
                        isArabic ? 'حفظ وخصم من الخزينة' : 'Save & Deduct from Treasury',
                        style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
          );
        },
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
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
            onPressed: () => _handleBackNavigation(context),
          )
              : null,
          title: Text(
            context.tr('المركز المالي والخزينة', 'Financial Center & Treasury'),
            style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, color: Colors.white, fontSize: 18),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
          actions: [
            Stack(
              alignment: Alignment.center,
              children: [
                IconButton(
                  icon: Icon(Icons.filter_list_rounded, color: _selectedDateRange != null ? brandOrange : Colors.white, size: 26),
                  onPressed: _pickDateRange,
                  tooltip: context.tr('تصفية حسب الفترة', 'Filter by period'),
                ),
                if (_selectedDateRange != null)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(width: 8, height: 8, decoration: BoxDecoration(color: brandOrange, shape: BoxShape.circle)),
                  )
              ],
            ),
            if (_selectedDateRange != null)
              IconButton(
                icon: const Icon(Icons.close, color: Colors.redAccent, size: 20),
                onPressed: () => setState(() => _selectedDateRange = null),
                tooltip: context.tr('إلغاء الفلتر', 'Clear filter'),
              ),
            if (isArabic) ...[
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 20),
                onPressed: () => _handleBackNavigation(context),
              ),
            ],
            const SizedBox(width: 8),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: Colors.red.shade600,
          onPressed: _showAddExpenseSheet,
          icon: const Icon(Icons.remove_circle_outline, color: Colors.white),
          label: Text(
            context.tr('تسجيل مصروف', 'Add Expense'),
            style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, color: Colors.white),
          ),
        ),
        body: StreamBuilder<QuerySnapshot>(
          stream: _firestore.collection('orders').where('status', isNotEqualTo: 'Cancelled').snapshots(),
          builder: (context, ordersSnap) {
            return StreamBuilder<QuerySnapshot>(
              stream: _firestore.collection('ledger_entries').snapshots(),
              builder: (context, ledgerSnap) {
                return StreamBuilder<QuerySnapshot>(
                  stream: _firestore.collection('products').snapshots(),
                  builder: (context, productsSnap) {
                    if (ordersSnap.connectionState == ConnectionState.waiting ||
                        ledgerSnap.connectionState == ConnectionState.waiting ||
                        productsSnap.connectionState == ConnectionState.waiting) {
                      return Center(child: CircularProgressIndicator(color: brandOrange));
                    }

                    double totalRevenues = 0;
                    double totalCOGS = 0;
                    double totalReturns = 0;

                    double totalCashIn = 0;
                    double totalCashOut = 0;
                    double totalExpenses = 0;

                    List<QueryDocumentSnapshot> allMovements = [];
                    List<QueryDocumentSnapshot> expenseMovements = [];

                    var ledgerDocs = ledgerSnap.data?.docs.toList() ?? [];
                    ledgerDocs.sort((a, b) {
                      var dA = a.data() as Map<String, dynamic>;
                      var dB = b.data() as Map<String, dynamic>;
                      Timestamp? tA = (dA['date'] ?? dA['timestamp'] ?? dA['createdAt']) as Timestamp?;
                      Timestamp? tB = (dB['date'] ?? dB['timestamp'] ?? dB['createdAt']) as Timestamp?;
                      if (tA == null && tB == null) return 0;
                      if (tA == null) return 1;
                      if (tB == null) return -1;
                      return tB.compareTo(tA);
                    });

                    for (var doc in ledgerDocs) {
                      var data = doc.data() as Map<String, dynamic>;
                      Timestamp? docDate = (data['date'] ?? data['timestamp'] ?? data['createdAt']) as Timestamp?;

                      if (_isWithinDateRange(docDate)) {
                        String type = (data['type'] ?? '').toString().toLowerCase();

                        if (data.containsKey('entries')) {
                          List entries = data['entries'] as List;
                          bool isCashAffected = false;
                          double movementAmount = 0.0;
                          String movementType = type;

                          for (var entry in entries) {
                            Map entryData = entry as Map;
                            String account = entryData['account'].toString();
                            double debit = _parseSafeDouble(entryData['debit']);
                            double credit = _parseSafeDouble(entryData['credit']);

                            if (account == 'إيرادات المبيعات') {
                              totalRevenues += credit;
                            } else if (account == 'مردودات المبيعات') {
                              totalReturns += debit;
                            } else if (account == 'تكلفة البضاعة المباعة') {
                              if (debit > 0) totalCOGS += debit;
                              if (credit > 0) totalCOGS -= credit;
                            }

                            if (account == 'الخزينة (كاش)' || account == 'بوابة الدفع (Paymob)' || account == 'درج الكاشير') {
                              if (debit > 0) {
                                totalCashIn += debit;
                                isCashAffected = true;
                                movementAmount = debit;
                                movementType = 'income';
                              }
                              if (credit > 0) {
                                totalCashOut += credit;
                                isCashAffected = true;
                                movementAmount = credit;
                                movementType = 'refund';
                              }
                            }
                          }

                          if (isCashAffected) {
                            Map<String, dynamic> fakeDoc = Map.from(data);
                            fakeDoc['amount'] = movementAmount;
                            fakeDoc['type'] = movementType;
                            fakeDoc['note'] = movementType == 'income' ? 'متحصلات مبيعات' : 'مردودات مبيعات';

                            allMovements.add(doc);
                          }
                        } else {
                          double amount = _parseSafeDouble(data['amount']);
                          bool isCashMovement = type == 'receipt' ||
                              type == 'income' ||
                              type == 'expense' ||
                              type == 'payment' ||
                              type == 'refund' ||
                              type == 'purchase';
                          if (type == 'purchase' && amount > 0) {
                            totalCashOut += amount;
                          }
                          if (isCashMovement && amount > 0) {
                            allMovements.add(doc);
                          }
                          if (type == 'expense') {
                            expenseMovements.add(doc);
                            totalExpenses += amount;
                            totalCashOut += amount;
                          } else if (type == 'payment') {
                            totalCashOut += amount;
                          }
                          if (type == 'receipt' || type == 'income') {
                            totalCashIn += amount;
                          }
                          if (type == 'refund' && !data.containsKey('entries')) {
                            totalCashOut += amount;
                          }
                        }
                      }
                    }

                    double totalWastage = 0;
                    for (var doc in productsSnap.data?.docs ?? []) {
                      var data = doc.data() as Map<String, dynamic>;
                      double damagedQty = _parseSafeDouble(data['damagedQuantity']);
                      double costPrice = _parseSafeDouble(data['costPrice']);
                      if (damagedQty > 0) {
                        totalWastage += (damagedQty * costPrice);
                      }
                    }

                    double netRevenues = totalRevenues - totalReturns;
                    double grossProfit = netRevenues - totalCOGS;
                    double netProfit = grossProfit - totalExpenses - totalWastage;
                    double currentLiquidity = totalCashIn - totalCashOut;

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
                                    style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ),
                              ),
                              Tab(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    context.tr('السيولة النقدية', 'Cash Flow'),
                                    style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ),
                              ),
                              Tab(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    context.tr('سجل المصروفات', 'Expenses Log'),
                                    style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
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
                              _buildProfitAndLossTab(context, totalRevenues, totalCOGS, grossProfit, totalExpenses, totalWastage, netProfit),
                              _buildCashFlowTab(context, totalCashIn, totalCashOut, currentLiquidity, allMovements, totalExpenses),
                              _buildExpensesTab(context, expenseMovements, totalExpenses),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildProfitAndLossTab(BuildContext context, double rev, double cogs, double gross, double exp, double wastage, double net) {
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
                colors: net >= 0
                    ? [Colors.green.shade700, Colors.green.shade500]
                    : [Colors.red.shade800, Colors.red.shade600],
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 10, offset: const Offset(0, 5))],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(net >= 0 ? Icons.emoji_events : Icons.warning_amber_rounded, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      net >= 0
                          ? context.tr('صافي الربح الفعلي', 'Net Profit')
                          : context.tr('صافي الخسارة', 'Net Loss'),
                      style: const TextStyle(fontFamily: 'Cairo', color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${context.fmtNum(net.abs().toStringAsFixed(2))} $currency',
                  style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, color: Colors.white, fontSize: 30),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          _buildFinancialCard(
            context,
            context.tr('إجمالي إيرادات المبيعات', 'Total Sales Revenue'),
            rev,
            Icons.trending_up,
            Colors.blue.shade700,
            context.tr('قيمة البضاعة المباعة (كاش وآجل)', 'Value of goods sold (cash & credit)'),
          ),
          const SizedBox(height: 12),
          _buildFinancialCard(
            context,
            context.tr('تكلفة البضاعة المباعة', 'Cost of Goods Sold (COGS)'),
            cogs,
            Icons.inventory_2_outlined,
            Colors.brown.shade600,
            context.tr('سعر الشراء الأصلي للبضاعة المباعة', 'Original purchase cost of goods sold'),
            isMinus: true,
          ),
          const SizedBox(height: 12),
          _buildFinancialCard(
            context,
            context.tr('مجمل الربح (التجاري)', 'Gross Profit'),
            gross,
            Icons.pie_chart_outline,
            Colors.purple.shade600,
            context.tr('الربح قبل خصم المصروفات', 'Profit before deducting expenses'),
          ),
          const SizedBox(height: 12),
          _buildFinancialCard(
            context,
            context.tr('المصروفات التشغيلية', 'Operating Expenses'),
            exp,
            Icons.money_off,
            Colors.red.shade600,
            context.tr('رواتب، كهرباء، إيجارات، إلخ', 'Salaries, utilities, rent, etc.'),
            isMinus: true,
          ),
          const SizedBox(height: 12),
          _buildFinancialCard(
            context,
            context.tr('تكلفة الهالك (التوالف)', 'Damaged Stock Cost'),
            wastage,
            Icons.remove_shopping_cart_outlined,
            Colors.orange.shade700,
            context.tr('إجمالي تكلفة البضاعة التالفة من المخزن', 'Total cost of damaged inventory'),
            isMinus: true,
          ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _buildCashFlowTab(BuildContext context, double cashIn, double cashOut, double net, List<QueryDocumentSnapshot> movements, double totalExpenses) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          color: Colors.white,
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF1B3B4B), Color(0xFF1D3557)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 10, offset: const Offset(0, 5))],
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.account_balance_wallet, color: Colors.orangeAccent, size: 22),
                        const SizedBox(width: 8),
                        Text(
                          context.tr('رصيد الخزينة الحالي (السيولة)', 'Current Treasury Balance'),
                          style: const TextStyle(fontFamily: 'Cairo', color: Colors.white70, fontSize: 14, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${context.fmtNum(net.toStringAsFixed(2))} $currency',
                      style: const TextStyle(fontFamily: 'Cairo', color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  Expanded(child: _buildMiniCard(context, context.tr('النقدية الداخلة (+)', 'Cash In (+)'), cashIn, Colors.green)),
                  const SizedBox(width: 12),
                  Expanded(child: _buildMiniCard(context, context.tr('المدفوعات (-)', 'Cash Out (-)'), cashOut, Colors.red)),
                ],
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          width: double.infinity,
          color: const Color(0xFFF5F7FA),
          child: Text(
            context.tr('سجل حركات الخزينة', 'Treasury Transactions Log'),
            style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, color: Colors.grey),
          ),
        ),
        Expanded(
          child: movements.isEmpty
              ? Center(
            child: Text(
              context.tr('لا توجد حركات نقدية', 'No cash movements found'),
              style: const TextStyle(fontFamily: 'Cairo', color: Colors.grey),
            ),
          )
              : ListView.builder(
            padding: const EdgeInsets.only(left: 16, right: 16, top: 8, bottom: 100),
            itemCount: movements.length,
            itemBuilder: (context, index) {
              final data = movements[index].data() as Map<String, dynamic>;
              String type = data['type'] ?? '';

              double amount = 0.0;
              if (data.containsKey('entries')) {
                List entries = data['entries'] as List;
                for (var entry in entries) {
                  Map entryData = entry as Map;
                  String account = entryData['account'].toString();
                  if (account == 'الخزينة (كاش)' || account == 'بوابة الدفع (Paymob)' || account == 'درج الكاشير') {
                    double debit = _parseSafeDouble(entryData['debit']);
                    double credit = _parseSafeDouble(entryData['credit']);
                    if (debit > 0) amount = debit;
                    if (credit > 0) amount = credit;
                  }
                }
              } else {
                amount = _parseSafeDouble(data['amount']);
              }

              String note = data['note'] ??
                  data['description'] ??
                  (data['type'] == 'Sales'
                      ? (isArabic ? 'فاتورة مبيعات ${data['orderNumber'] ?? ''}' : 'Sales Invoice ${data['orderNumber'] ?? ''}')
                      : data['type'] == 'Refund'
                      ? (isArabic ? 'مرتجع مبيعات ${data['orderNumber'] ?? ''}' : 'Sales Refund ${data['orderNumber'] ?? ''}')
                      : context.tr('حركة مالية', 'Financial Transaction'));
              String partner = (data['partnerName'] ?? '').toString();
              if (!isArabic && partner == 'مصروفات تشغيلية') {
                partner = 'Operating Expenses';
              }
              bool isIncome = (type.toString().toLowerCase() == 'receipt' ||
                  type.toString().toLowerCase() == 'income' ||
                  type.toString().toLowerCase() == 'sales');

              DateTime date = DateTime.now();
              Timestamp? ts = (data['date'] ?? data['timestamp'] ?? data['createdAt']) as Timestamp?;
              if (ts != null) date = ts.toDate();
              String dateStr = context.fmtNum(DateFormat('dd/MM/yyyy | hh:mm a').format(date));

              return Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: Colors.grey.shade200),
                ),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: isIncome ? Colors.green.shade50 : Colors.red.shade50,
                    child: Icon(
                      isIncome ? Icons.arrow_downward : Icons.arrow_upward,
                      color: isIncome ? Colors.green : Colors.red,
                      size: 20,
                    ),
                  ),
                  title: Text(note, style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13)),
                  subtitle: Text(
                    partner.isNotEmpty ? '$partner\n$dateStr' : dateStr,
                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 10, color: Colors.grey),
                  ),
                  trailing: Text(
                    '${isIncome ? '+' : '-'}${context.fmtNum(amount.toStringAsFixed(2))}',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      color: isIncome ? Colors.green : Colors.red,
                      fontSize: 14,
                    ),
                  ),
                ),
              );
            },
          ),
        )
      ],
    );
  }

  Widget _buildExpensesTab(BuildContext context, List<QueryDocumentSnapshot> expenses, double totalExpenses) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    final String shortCurrency = isArabic ? 'ج' : 'EGP';

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          margin: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.red.shade50,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.red.shade200, width: 1.5),
            boxShadow: [BoxShadow(color: Colors.red.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 4))],
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.money_off, color: Colors.red.shade700, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    context.tr('إجمالي المصروفات التشغيلية', 'Total Operating Expenses'),
                    style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14, color: Colors.red.shade900),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${context.fmtNum(totalExpenses.toStringAsFixed(2))} $currency',
                style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 28, color: Colors.red.shade700),
              ),
            ],
          ),
        ),
        Expanded(
          child: expenses.isEmpty
              ? Center(
            child: Text(
              context.tr('لا توجد مصروفات في هذه الفترة', 'No expenses in this period'),
              style: const TextStyle(fontFamily: 'Cairo', color: Colors.grey),
            ),
          )
              : ListView.builder(
            padding: const EdgeInsets.only(left: 16, right: 16, bottom: 100),
            itemCount: expenses.length,
            itemBuilder: (context, index) {
              var doc = expenses[index];
              var data = doc.data() as Map<String, dynamic>;
              double amount = _parseSafeDouble(data['amount']);
              String note = data['note'] ?? data['description'] ?? context.tr('مصروف غير محدد', 'Unspecified Expense');
              Timestamp? dateTs = (data['date'] ?? data['timestamp']) as Timestamp?;
              String dateStr = dateTs != null
                  ? context.fmtNum(DateFormat('dd/MM/yyyy | hh:mm a').format(dateTs.toDate()))
                  : '';

              return Card(
                elevation: 1,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: Colors.red.shade100),
                ),
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Colors.red.shade50,
                    child: Icon(Icons.receipt_long, color: Colors.red.shade700),
                  ),
                  title: Text(note, style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text(dateStr, style: const TextStyle(fontFamily: 'Cairo', fontSize: 11, color: Colors.grey)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${context.fmtNum(amount.toStringAsFixed(2))} $shortCurrency',
                        style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, color: Colors.red.shade700, fontSize: 15),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                        onPressed: () {
                          final bool ar = context.isArabicRead;
                          showDialog(
                            context: context,
                            builder: (ctx) => Directionality(
                              textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
                              child: AlertDialog(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                title: Text(
                                  ar ? 'إلغاء المصروف' : 'Delete Expense',
                                  style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
                                ),
                                content: Text(
                                  ar
                                      ? 'هل أنت متأكد من حذف هذا المصروف؟\nسيتم إعادة المبلغ لعهدة الخزينة.'
                                      : 'Are you sure you want to delete this expense?\nThe amount will be returned to the treasury.',
                                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 14),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: Text(ar ? 'رجوع' : 'Cancel', style: const TextStyle(fontFamily: 'Cairo')),
                                  ),
                                  TextButton(
                                    onPressed: () async {
                                      WriteBatch batch = _firestore.batch();
                                      batch.delete(_firestore.collection('ledger_entries').doc(doc.id));
                                      batch.delete(_firestore.collection('expenses').doc(doc.id));
                                      await batch.commit();
                                      if (ctx.mounted) Navigator.pop(ctx);
                                      _showCustomSnackBar(
                                        ar
                                            ? 'تم حذف المصروف ورد المبلغ للخزينة بنجاح'
                                            : 'Expense deleted and refunded to treasury',
                                      );
                                    },
                                    child: Text(
                                      ar ? 'حذف واسترداد' : 'Delete & Refund',
                                      style: const TextStyle(color: Colors.red, fontFamily: 'Cairo', fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      )
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFinancialCard(BuildContext context, String title, double amount, IconData icon, Color color, String subtitle, {bool isMinus = false}) {
    final String shortCurrency = context.isArabic ? 'ج' : 'EGP';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 8, offset: const Offset(0, 4))],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: color, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14, color: primaryNavy)),
                Text(subtitle, style: const TextStyle(fontFamily: 'Cairo', fontSize: 10, color: Colors.grey)),
              ],
            ),
          ),
          Text(
            '${isMinus && amount > 0 ? '-' : ''}${context.fmtNum(amount.toStringAsFixed(2))} $shortCurrency',
            style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 16, color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniCard(BuildContext context, String title, double amount, Color color) {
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
          Text(title, style: TextStyle(fontFamily: 'Cairo', color: Colors.grey.shade700, fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
            context.fmtNum(amount.toStringAsFixed(2)),
            style: TextStyle(fontFamily: 'Cairo', color: color, fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}