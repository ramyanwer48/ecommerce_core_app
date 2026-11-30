import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/localization/locale_cubit.dart';
import 'customer_ledger_screen.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen>
    with SingleTickerProviderStateMixin {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const String _customersCollection = 'customers';

  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;

  late TabController _tabController;
  late TextEditingController _searchController;
  late FocusNode _searchFocusNode;

  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);

    _searchController = TextEditingController();
    _searchFocusNode = FocusNode();
    _searchController.addListener(() {
      setState(() {
        _searchQuery = _searchController.text.toLowerCase();
      });
    });

    _migrateRemainingCustomersIfNeeded();
  }

  /// فحص تلقائي صامت: إذا كان هناك أي عميل ما زال في الجدول القديم ينقله فوراً إلى جدول العملاء
  Future<void> _migrateRemainingCustomersIfNeeded() async {
    try {
      final oldCustomersSnap = await _firestore
          .collection('partners')
          .where('type', isEqualTo: 'customer')
          .get();

      if (oldCustomersSnap.docs.isNotEmpty) {
        WriteBatch batch = _firestore.batch();
        for (var doc in oldCustomersSnap.docs) {
          DocumentReference newRef =
          _firestore.collection(_customersCollection).doc(doc.id);
          batch.set(newRef, doc.data(), SetOptions(merge: true));
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
    } catch (e) {
      debugPrint('Auto customer migration check: $e');
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  double _parseSafeBalance(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString()) ?? 0.0;
  }

  // دالة لإزالة الأصفار العشرية
  String _formatMoney(double amount) {
    return amount.toStringAsFixed(2).replaceAll(RegExp(r'\.00$'), '');
  }

  void _showAddCustomerModal(BuildContext context) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController nameController = TextEditingController();
    final TextEditingController phoneController = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext modalContext) {
        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(modalContext).viewInsets.bottom,
              left: 20,
              right: 20,
              top: 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isArabic ? 'إضافة عميل جديد' : 'Add New Customer',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                          color: primaryNavy,
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(modalContext),
                        icon: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.black87,
                              width: 1.2,
                            ),
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            color: Colors.black87,
                            size: 20,
                          ),
                        ),
                      )
                    ],
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: nameController,
                    style: const TextStyle(fontFamily: 'Cairo'),
                    decoration: InputDecoration(
                      labelText: isArabic ? 'اسم العميل' : 'Customer Name',
                      labelStyle: const TextStyle(fontFamily: 'Cairo'),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      prefixIcon: const Icon(Icons.person),
                    ),
                  ),
                  const SizedBox(height: 15),
                  TextField(
                    controller: phoneController,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(fontFamily: 'Cairo'),
                    decoration: InputDecoration(
                      labelText: isArabic ? 'رقم الهاتف' : 'Phone Number',
                      labelStyle: const TextStyle(fontFamily: 'Cairo'),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      prefixIcon: const Icon(Icons.phone),
                    ),
                  ),
                  const SizedBox(height: 30),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      backgroundColor: brandOrange,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                    onPressed: () async {
                      if (nameController.text.trim().isEmpty) return;
                      DocumentReference docRef =
                      _firestore.collection(_customersCollection).doc();
                      await docRef.set({
                        'id': docRef.id,
                        'name': nameController.text.trim(),
                        'phone': phoneController.text.trim(),
                        'type': 'customer',
                        'balance': 0.0,
                        'createdAt': FieldValue.serverTimestamp(),
                      });
                      if (modalContext.mounted) {
                        Navigator.pop(modalContext);
                      }
                      if (mounted) {
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isArabic
                                  ? 'تم حفظ العميل بنجاح'
                                  : 'Customer saved successfully',
                              style: const TextStyle(fontFamily: 'Cairo'),
                            ),
                          ),
                        );
                      }
                    },
                    child: Text(
                      isArabic ? 'حفظ البيانات' : 'Save Details',
                      style: const TextStyle(
                        fontSize: 16,
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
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
          title: Text(
            context.tr('حسابات العملاء', 'Customer Accounts'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              fontSize: 18,
              color: Colors.white,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
        ),
        body: Column(
          children: [
            Container(
              color: primaryNavy,
              padding: const EdgeInsets.only(
                bottom: 12,
                left: 16,
                right: 16,
                top: 4,
              ),
              child: TextField(
                controller: _searchController,
                focusNode: _searchFocusNode,
                style: const TextStyle(fontFamily: 'Cairo'),
                decoration: InputDecoration(
                  hintText: context.tr(
                    'ابحث بالاسم أو رقم الهاتف...',
                    'Search by name or phone...',
                  ),
                  hintStyle: const TextStyle(fontFamily: 'Cairo', fontSize: 13),
                  prefixIcon: const Icon(Icons.search, color: Colors.grey),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () => _searchController.clear(),
                  )
                      : null,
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
                stream: _firestore.collection(_customersCollection).snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return Center(
                      child: CircularProgressIndicator(color: brandOrange),
                    );
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Text(
                        isArabic
                            ? 'حدث خطأ: ${snapshot.error}'
                            : 'Error: ${snapshot.error}',
                        style: const TextStyle(fontFamily: 'Cairo'),
                      ),
                    );
                  }

                  var allCustomers = snapshot.data?.docs.toList() ?? [];

                  // ترتيب محلي آمن حسب تاريخ الإنشاء حتى لا يختفي أي عميل ليس له تاريخ
                  allCustomers.sort((a, b) {
                    final dataA = a.data() as Map<String, dynamic>;
                    final dataB = b.data() as Map<String, dynamic>;
                    final timeA = dataA['createdAt'] as Timestamp?;
                    final timeB = dataB['createdAt'] as Timestamp?;
                    if (timeA == null && timeB == null) return 0;
                    if (timeA == null) return 1;
                    if (timeB == null) return -1;
                    return timeB.compareTo(timeA);
                  });

                  double totalDebt = 0;
                  for (var doc in allCustomers) {
                    var data = doc.data() as Map<String, dynamic>;
                    double bal = _parseSafeBalance(data['balance']);
                    if (bal > 0) totalDebt += bal;
                  }

                  var searchFiltered = allCustomers.where((doc) {
                    var data = doc.data() as Map<String, dynamic>;
                    String name =
                    (data['name'] ?? '').toString().toLowerCase();
                    String phone =
                    (data['phone'] ?? '').toString().toLowerCase();
                    return name.contains(_searchQuery) ||
                        phone.contains(_searchQuery);
                  }).toList();

                  var debtorsList = searchFiltered.where((doc) {
                    double bal =
                    _parseSafeBalance((doc.data() as Map)['balance']);
                    return bal > 0;
                  }).toList();

                  debtorsList.sort(
                        (a, b) => _parseSafeBalance((b.data() as Map)['balance'])
                        .compareTo(
                      _parseSafeBalance((a.data() as Map)['balance']),
                    ),
                  );

                  var clearedList = searchFiltered.where((doc) {
                    double bal =
                    _parseSafeBalance((doc.data() as Map)['balance']);
                    return bal <= 0;
                  }).toList();

                  return Column(
                    children: [
                      Container(
                        color: primaryNavy,
                        padding: const EdgeInsets.only(
                          bottom: 20,
                          left: 16,
                          right: 16,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.2),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  context.tr(
                                    'إجمالي الديون بالخارج',
                                    'Total Receivables',
                                  ),
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    color: Colors.white70,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: brandOrange,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  '${context.fmtNum(_formatMoney(totalDebt))} $currency',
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
                      Container(
                        color: Colors.white,
                        child: TabBar(
                          controller: _tabController,
                          labelColor: brandOrange,
                          unselectedLabelColor: Colors.grey.shade600,
                          indicatorColor: brandOrange,
                          labelPadding: const EdgeInsets.symmetric(
                            horizontal: 2,
                          ),
                          tabs: [
                            Tab(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  isArabic
                                      ? 'الكل (${context.fmtNum(searchFiltered.length)})'
                                      : 'All (${searchFiltered.length})',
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
                                  isArabic
                                      ? 'رصيد صفري (${context.fmtNum(clearedList.length)})'
                                      : 'Settled (${clearedList.length})',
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
                                  isArabic
                                      ? 'أرصدة مستحقة (${context.fmtNum(debtorsList.length)})'
                                      : 'Due (${debtorsList.length})',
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
                            _buildCustomersList(
                              context,
                              searchFiltered,
                              context.tr('لا توجد نتائج', 'No results found'),
                            ),
                            _buildCustomersList(
                              context,
                              clearedList,
                              context.tr(
                                'لا يوجد عملاء بأرصدة صفرية',
                                'No customers with zero balance',
                              ),
                            ),
                            _buildCustomersList(
                              context,
                              debtorsList,
                              context.tr(
                                'لا يوجد عملاء عليهم مستحقات',
                                'No customers with due balances',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _showAddCustomerModal(context),
          backgroundColor: brandOrange,
          icon: const Icon(Icons.person_add, color: Colors.white),
          label: Text(
            context.tr('إضافة عميل', 'Add Customer'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCustomersList(
      BuildContext context,
      List<QueryDocumentSnapshot> list,
      String emptyMessage,
      ) {
    final bool isArabic = context.isArabic;
    final String shortCurrency = isArabic ? 'ج' : 'EGP';

    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.folder_off_outlined,
              size: 60,
              color: Colors.grey.shade300,
            ),
            const SizedBox(height: 12),
            Text(
              emptyMessage,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 16,
                color: Colors.grey.shade600,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 90),
      itemCount: list.length,
      itemBuilder: (context, index) {
        final doc = list[index];
        final data = doc.data() as Map<String, dynamic>;
        final customerId = doc.id;
        final String rawName = (data['name'] ?? '').toString().trim();
        final String customerName = rawName.isEmpty
            ? context.tr('بدون اسم', 'No Name')
            : rawName;
        final String customerPhone = (data['phone'] ?? '').toString().trim();
        final double balance = _parseSafeBalance(data['balance']);

        bool hasDebt = balance > 0;
        Color cardBorderColor =
        hasDebt ? Colors.red.shade500 : Colors.green.shade500;
        Color badgeBgColor =
        hasDebt ? Colors.red.shade50 : Colors.green.shade50;
        Color badgeTextColor =
        hasDebt ? Colors.red.shade700 : Colors.green.shade700;
        String badgeText = hasDebt
            ? context.tr('مستحقات', 'Due')
            : context.tr('صافي الحساب', 'Settled');
        IconData badgeIcon = hasDebt
            ? Icons.warning_amber_rounded
            : Icons.check_circle_outline;

        return Card(
          elevation: 1.5,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              _searchFocusNode.unfocus();

              Navigator.push(
                context,
                PageRouteBuilder(
                  pageBuilder: (context, animation1, animation2) =>
                      CustomerLedgerScreen(
                        customerId: customerId,
                        customerName: customerName,
                        currentBalance: balance,
                      ),
                  transitionDuration: Duration.zero,
                  reverseTransitionDuration: Duration.zero,
                ),
              );
            },
            child: Container(
              decoration: BoxDecoration(
                border: isArabic
                    ? Border(
                  right: BorderSide(color: cardBorderColor, width: 4),
                )
                    : Border(
                  left: BorderSide(color: cardBorderColor, width: 4),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: badgeBgColor,
                      child: Icon(
                        Icons.person,
                        color: badgeTextColor,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            customerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Cairo',
                              fontSize: 15,
                              color: primaryNavy,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  customerPhone.isEmpty
                                      ? context.tr('بدون هاتف', 'No Phone')
                                      : customerPhone,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                    color: Colors.grey,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: badgeBgColor,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      badgeIcon,
                                      size: 10,
                                      color: badgeTextColor,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      badgeText,
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: badgeTextColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          context.tr('الرصيد', 'Balance'),
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            color: Colors.grey.shade600,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${context.fmtNum(_formatMoney(balance))} $shortCurrency',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            color: cardBorderColor,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    )
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}