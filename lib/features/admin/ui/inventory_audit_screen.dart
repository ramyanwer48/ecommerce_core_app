import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/localization/locale_cubit.dart';

typedef AuditJsonMap = Map<String, dynamic>;
typedef AuditDynamicList = List<dynamic>;

class InventoryAuditScreen extends StatefulWidget {
  const InventoryAuditScreen({super.key});

  @override
  State<InventoryAuditScreen> createState() => _InventoryAuditScreenState();
}

class _InventoryAuditScreenState extends State<InventoryAuditScreen>
    with SingleTickerProviderStateMixin {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;
  final Color successGreen = const Color(0xFF10B981);

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  late TabController _tabController;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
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

  String _formatNumber(double value) {
    final double rounded = _roundMoney(value);
    if (rounded == rounded.truncateToDouble()) {
      return rounded.truncate().toString();
    }
    return rounded
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'0*$'), '')
        .replaceAll(RegExp(r'\.$'), '');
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

  /// حساب مجموع قطع دفعات الـ FIFO وتكلفتها الفعلية لمنتج واحد
  AuditJsonMap _computeProductFifoStats(AuditJsonMap data) {
    final int stockQuantity = _toInt(data['stockQuantity']);
    final double fallbackUnitCost = _roundMoney(_toDouble(data['costPrice']));
    final Object? rawBatches = data['batches'];

    int batchesQuantity = 0;
    double batchesCostTotal = 0.0;
    bool hasValidBatches = false;

    if (rawBatches is List && rawBatches.isNotEmpty) {
      for (final entry in rawBatches) {
        if (entry is! Map) continue;
        final int qty = _toInt(entry['quantity']);
        if (qty <= 0) continue;
        hasValidBatches = true;
        final double unitCost = _roundMoney(
          _toDouble(entry['costPrice'] ?? fallbackUnitCost),
        );
        batchesQuantity += qty;
        batchesCostTotal = _roundMoney(batchesCostTotal + (qty * unitCost));
      }
    }

    final double effectiveFifoValue = hasValidBatches
        ? batchesCostTotal
        : _roundMoney(
      (stockQuantity > 0 ? stockQuantity : 0) * fallbackUnitCost,
    );
    final double avgUnitCost = hasValidBatches && batchesQuantity > 0
        ? _roundMoney(batchesCostTotal / batchesQuantity)
        : fallbackUnitCost;
    final bool hasDrift = hasValidBatches && batchesQuantity != stockQuantity;

    return {
      'batchesQuantity': hasValidBatches ? batchesQuantity : stockQuantity,
      'fifoValue': effectiveFifoValue,
      'avgUnitCost': avgUnitCost,
      'hasDrift': hasDrift,
      'hasValidBatches': hasValidBatches,
    };
  }

  void _handleBackNavigation(BuildContext context) {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      try {
        Navigator.pushReplacementNamed(context, '/admin');
      } catch (_) {}
    }
  }

  void _showFastCenterMessage(
      BuildContext context,
      bool isSuccess,
      String message,
      ) {
    final bool isArabic = context.isArabicRead;
    showDialog<void>(
      context: context,
      barrierColor: Colors.black12,
      barrierDismissible: true,
      builder: (ctx) {
        Future.delayed(const Duration(milliseconds: 1400), () {
          if (ctx.mounted && Navigator.canPop(ctx)) {
            Navigator.pop(ctx);
          }
        });

        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Dialog(
            elevation: 0,
            backgroundColor: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BoxShadow(color: Colors.black12, blurRadius: 10),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color:
                      isSuccess ? Colors.green.shade50 : Colors.red.shade50,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isSuccess
                          ? Icons.check_circle_outline_rounded
                          : Icons.cancel_outlined,
                      color: isSuccess ? Colors.green : Colors.red,
                      size: 60,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    message,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 17,
                      color: isSuccess
                          ? Colors.green.shade700
                          : Colors.red.shade700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// المعاملة الذرية لتحديث المخزون + مزامنة دفعات الـ FIFO + توليد قيد العجز/التالف/الزيادة المتوازن
  Future<double> _applyFifoInventoryAdjustment({
    required String productId,
    required String fallbackProductName,
    required int newGoodStock,
    int additionalDamagedQty = 0,
    required String reasonNote,
    String submittedBy = '',
    String? pendingRequestId,
    double? surplusUnitCostOverride,
  }) async {
    if (newGoodStock < 0) {
      throw Exception('الرصيد السليم الجديد لا يمكن أن يكون سالباً');
    }

    final String approvedBy = _auth.currentUser?.email ?? 'admin';
    double fifoCostImpact = 0.0;

    await _firestore.runTransaction((tx) async {
      // 1. جميع القراءات أولاً
      DocumentReference? pendingRef;
      if (pendingRequestId != null && pendingRequestId.trim().isNotEmpty) {
        pendingRef =
            _firestore.collection('pending_audits').doc(pendingRequestId.trim());
        final DocumentSnapshot pendingSnap = await tx.get(pendingRef);
        if (!pendingSnap.exists || pendingSnap.data() is! Map) {
          throw Exception('طلب الجرد المعلّق غير موجود');
        }
        final AuditJsonMap pendingData =
        AuditJsonMap.from(pendingSnap.data() as Map);
        if ((pendingData['status'] ?? '') != 'pending') {
          throw Exception('تمت معالجة طلب الجرد هذا مسبقاً');
        }
      }

      final DocumentReference productRef =
      _firestore.collection('products').doc(productId.trim());
      final DocumentSnapshot productSnap = await tx.get(productRef);
      if (!productSnap.exists || productSnap.data() is! Map) {
        throw Exception('المنتج غير موجود في قاعدة البيانات');
      }

      final AuditJsonMap pData = AuditJsonMap.from(productSnap.data() as Map);
      final String liveProductName =
      (pData['name'] ?? fallbackProductName).toString();
      final int currentStock = _toInt(pData['stockQuantity']);
      final double fallbackUnitCost = _roundMoney(_toDouble(pData['costPrice']));
      final Timestamp nowTs = Timestamp.now();

      // تجهيز دفعات الـ FIFO مرتبة بالأقدم أولاً
      final List<AuditJsonMap> batches = [];
      final Object? rawBatches = pData['batches'];
      if (rawBatches is List) {
        for (final entry in rawBatches) {
          if (entry is! Map) continue;
          final AuditJsonMap map = AuditJsonMap.from(entry);
          if (_toInt(map['quantity']) > 0) {
            batches.add(map);
          }
        }
      }

      if (batches.isEmpty && currentStock > 0) {
        batches.add({
          'batchId': 'legacy_opening_${DateTime.now().millisecondsSinceEpoch}',
          'quantity': currentStock,
          'costPrice': fallbackUnitCost,
          'supplierName': 'رصيد مخزني سابق',
          'supplier': 'رصيد مخزني سابق',
          'dateAdded': nowTs,
        });
      }

      batches.sort((a, b) {
        final Timestamp tA = a['dateAdded'] is Timestamp
            ? a['dateAdded'] as Timestamp
            : nowTs;
        final Timestamp tB = b['dateAdded'] is Timestamp
            ? b['dateAdded'] as Timestamp
            : nowTs;
        return tA.compareTo(tB);
      });

      final int baseBatchesQty = batches.fold<int>(
        0,
            (acc, b) => acc + _toInt(b['quantity']),
      );
      final int deltaBatches = newGoodStock - baseBatchesQty;
      final int stockDifference = newGoodStock - currentStock;
      final int safeDamaged =
      additionalDamagedQty < 0 ? 0 : additionalDamagedQty;

      double damagedFifoCost = 0.0;
      double shortageFifoCost = 0.0;
      double surplusFifoCost = 0.0;
      final List<AuditJsonMap> updatedBatches = [];

      if (deltaBatches < 0) {
        // عجز أو تالف: خصم من أقدم دفعات FIFO
        final int unitsToDeduct = -deltaBatches;
        int remainingDamagedToCost =
        safeDamaged <= unitsToDeduct ? safeDamaged : unitsToDeduct;
        int remainingShortageToCost = unitsToDeduct - remainingDamagedToCost;

        for (final batch in batches) {
          int bQty = _toInt(batch['quantity']);
          final double bCost = _roundMoney(
            _toDouble(batch['costPrice'] ?? fallbackUnitCost),
          );

          if (remainingDamagedToCost > 0 && bQty > 0) {
            final int takeDamaged =
            bQty >= remainingDamagedToCost ? remainingDamagedToCost : bQty;
            damagedFifoCost =
                _roundMoney(damagedFifoCost + (takeDamaged * bCost));
            bQty -= takeDamaged;
            remainingDamagedToCost -= takeDamaged;
          }

          if (remainingShortageToCost > 0 && bQty > 0) {
            final int takeShortage = bQty >= remainingShortageToCost
                ? remainingShortageToCost
                : bQty;
            shortageFifoCost =
                _roundMoney(shortageFifoCost + (takeShortage * bCost));
            bQty -= takeShortage;
            remainingShortageToCost -= takeShortage;
          }

          if (bQty > 0) {
            batch['quantity'] = bQty;
            updatedBatches.add(batch);
          }
        }
        fifoCostImpact = _roundMoney(-(damagedFifoCost + shortageFifoCost));
      } else if (deltaBatches > 0) {
        // فائض جرد: إضافة دفعة FIFO جديدة بالتكلفة الفعلية
        updatedBatches.addAll(batches);
        final double surplusUnitCost = (surplusUnitCostOverride != null &&
            surplusUnitCostOverride > 0)
            ? _roundMoney(surplusUnitCostOverride)
            : (batches.isNotEmpty
            ? _roundMoney(_toDouble(batches.last['costPrice']))
            : fallbackUnitCost);

        updatedBatches.add({
          'batchId': 'audit_surplus_${DateTime.now().millisecondsSinceEpoch}',
          'quantity': deltaBatches,
          'costPrice': surplusUnitCost,
          'supplierName': 'تسوية جرد مخزني (زيادة)',
          'supplier': 'تسوية جرد مخزني (زيادة)',
          'source': 'inventory_audit_surplus',
          'dateAdded': nowTs,
        });
        surplusFifoCost = _roundMoney(deltaBatches * surplusUnitCost);
        fifoCostImpact = surplusFifoCost;
      } else {
        // إعادة مزامنة فقط (الدفعات مطابقة بالفعل للرصيد السليم الجديد)
        updatedBatches.addAll(batches);
      }

      // 2. تحديث مستند المنتج بمزامنة تامة بين stockQuantity وbatches
      final AuditJsonMap productUpdates = {
        'batches': updatedBatches,
        'stockQuantity': newGoodStock,
        'inStock': newGoodStock > 0,
        'updatedAt': nowTs,
      };
      if (safeDamaged > 0) {
        productUpdates['damagedQuantity'] = FieldValue.increment(safeDamaged);
      }
      tx.update(productRef, productUpdates);

      // 3. تحديث حالة الجرد المعلق إن وجد
      if (pendingRef != null) {
        tx.update(pendingRef, {
          'status': 'approved',
          'actionDate': nowTs,
          'approvedBy': approvedBy,
          'fifoCostImpact': fifoCostImpact,
        });
      }

      // 4. توثيق حركة الجرد في inventory_audits
      final DocumentReference auditRef =
      _firestore.collection('inventory_audits').doc();
      final bool isLoss = deltaBatches < 0 || safeDamaged > 0;
      tx.set(auditRef, {
        'id': auditRef.id,
        'productId': productId,
        'productName': liveProductName,
        'oldStock': currentStock,
        'oldBatchesQty': baseBatchesQty,
        'newStock': newGoodStock,
        'difference': stockDifference,
        'batchesDelta': deltaBatches,
        'damagedStock': safeDamaged,
        'fifoCostImpact': fifoCostImpact,
        'damagedFifoCost': damagedFifoCost,
        'shortageFifoCost': shortageFifoCost,
        'surplusFifoCost': surplusFifoCost,
        'note': reasonNote,
        'type': isLoss ? 'loss' : 'gain',
        'date': nowTs,
        'submittedBy': submittedBy.isNotEmpty ? submittedBy : approvedBy,
        'approvedBy': approvedBy,
      });

      // 5. توليد القيد المحاسبي المزدوج المتوازن في ledger_entries
      final List<AuditJsonMap> journalEntries = [];
      if (damagedFifoCost > 0) {
        journalEntries.add({
          'account': 'مصروف توالف وهالك مخزون',
          'debit': damagedFifoCost,
          'credit': 0.0,
        });
        journalEntries.add({
          'account': 'المخزون',
          'debit': 0.0,
          'credit': damagedFifoCost,
        });
      }
      if (shortageFifoCost > 0) {
        journalEntries.add({
          'account': 'عجز جرد مخزني (مصروف)',
          'debit': shortageFifoCost,
          'credit': 0.0,
        });
        journalEntries.add({
          'account': 'المخزون',
          'debit': 0.0,
          'credit': shortageFifoCost,
        });
      }
      if (surplusFifoCost > 0) {
        journalEntries.add({
          'account': 'المخزون',
          'debit': surplusFifoCost,
          'credit': 0.0,
        });
        journalEntries.add({
          'account': 'فائض جرد مخزني (إيراد تسوية)',
          'debit': 0.0,
          'credit': surplusFifoCost,
        });
      }

      if (journalEntries.isNotEmpty) {
        final double totalJournalAmount = _roundMoney(
          damagedFifoCost + shortageFifoCost + surplusFifoCost,
        );
        final DocumentReference ledgerRef =
        _firestore.collection('ledger_entries').doc();
        tx.set(ledgerRef, {
          'id': ledgerRef.id,
          'auditId': auditRef.id,
          'productId': productId,
          'productName': liveProductName,
          'date': nowTs,
          'timestamp': nowTs,
          'type': isLoss ? 'inventory_audit_loss' : 'inventory_audit_gain',
          'transactionType':
          isLoss ? 'inventory_audit_loss' : 'inventory_audit_gain',
          'sourceTrack': 'owned_stock',
          'treasuryAccount': 'inventory_fifo',
          'isNonCashStockIssue': true,
          'expenseCategory': damagedFifoCost > 0
              ? 'inventory_spoilage'
              : (shortageFifoCost > 0 ? 'inventory_shortage' : ''),
          'amount': totalJournalAmount,
          'totalDebit': totalJournalAmount,
          'totalCredit': totalJournalAmount,
          'performedBy': approvedBy,
          'description':
          'تسوية جرد مخزني متزامن FIFO — $liveProductName ($reasonNote)',
          'entries': journalEntries,
        });
      }
    });

    return fifoCostImpact;
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;

    return Directionality(
      textDirection: context.appDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          title: Text(
            context.tr(
              'إدارة المخزون وتقييم الأصول (FIFO)',
              'Inventory & FIFO Valuation',
            ),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontSize: 16,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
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
          actions: isArabic
              ? [
            IconButton(
              icon: const Icon(
                Icons.arrow_forward_ios_rounded,
                color: Colors.white,
                size: 20,
              ),
              onPressed: () => _handleBackNavigation(context),
            ),
            const SizedBox(width: 8),
          ]
              : null,
          bottom: TabBar(
            controller: _tabController,
            isScrollable: false,
            labelColor: brandOrange,
            unselectedLabelColor: Colors.white70,
            indicatorColor: brandOrange,
            indicatorWeight: 4,
            labelPadding: EdgeInsets.zero,
            tabs: [
              Tab(
                icon: const Icon(Icons.pending_actions_rounded),
                child: Text(
                  context.tr('الاعتمادات', 'Approvals'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
              Tab(
                icon: const Icon(Icons.fact_check_rounded),
                child: Text(
                  context.tr('جرد سريع', 'Quick Edit'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
              Tab(
                icon: const Icon(Icons.account_balance_wallet_rounded),
                child: Text(
                  context.tr('التقييم FIFO', 'FIFO Value'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
              Tab(
                icon: const Icon(Icons.history_edu_rounded),
                child: Text(
                  context.tr('السجل', 'History'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
        body: Column(
          children: [
            Container(
              color: primaryNavy,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: TextField(
                onChanged: (val) =>
                    setState(() => _searchQuery = val.toLowerCase()),
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 14),
                decoration: InputDecoration(
                  hintText: context.tr(
                    'ابحث عن منتج...',
                    'Search for a product...',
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
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildPendingAuditsTab(),
                  _buildReconciliationTab(),
                  _buildValuationTab(),
                  _buildSpoilageTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =====================================================================
  // 1. التاب الأول: الاعتمادات المعلقة (متزامنة مع FIFO + قيد مزدوج)
  // =====================================================================
  Widget _buildPendingAuditsTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: _firestore
          .collection('pending_audits')
          .where('status', isEqualTo: 'pending')
          .snapshots(),
      builder: (context, snapshot) {
        final bool isArabic = context.isArabic;

        if (snapshot.hasError) {
          return Center(
            child: Text(
              isArabic ? 'خطأ: ${snapshot.error}' : 'Error: ${snapshot.error}',
              style: const TextStyle(fontFamily: 'Cairo', color: Colors.red),
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator(color: brandOrange));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  size: 60,
                  color: Colors.grey.shade400,
                ),
                const SizedBox(height: 12),
                Text(
                  context.tr(
                    'لا توجد طلبات جرد معلقة.',
                    'No pending inventory audits.',
                  ),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    color: Colors.grey,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          );
        }

        final List<QueryDocumentSnapshot> docs = snapshot.data!.docs.toList();
        docs.sort((a, b) {
          final Object? rawA = a.data();
          final Object? rawB = b.data();
          final Timestamp tA = (rawA is Map && rawA['timestamp'] is Timestamp)
              ? rawA['timestamp'] as Timestamp
              : Timestamp.now();
          final Timestamp tB = (rawB is Map && rawB['timestamp'] is Timestamp)
              ? rawB['timestamp'] as Timestamp
              : Timestamp.now();
          return tB.compareTo(tA);
        });

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final QueryDocumentSnapshot doc = docs[index];
            final Object? raw = doc.data();
            final AuditJsonMap data =
            raw is Map ? AuditJsonMap.from(raw) : AuditJsonMap();
            final String productName = (data['productName'] ??
                context.tr('غير معروف', 'Unknown'))
                .toString();
            final int systemStock = _toInt(data['systemStock']);
            final int goodStock = _toInt(data['actualGoodStock']);
            final int damagedStock = _toInt(data['damagedStock']);
            final String? photoUrl = data['photoUrl']?.toString();
            final String submittedBy = (data['submittedBy'] ??
                context.tr('موظف مجهول', 'Unknown Staff'))
                .toString();

            final int goodDelta = goodStock - systemStock;
            final Color diffColor = goodDelta < 0
                ? Colors.red
                : (goodDelta > 0 ? Colors.green : Colors.blue);
            final String diffText = goodDelta < 0
                ? (isArabic
                ? 'عجز/تالف (${context.fmtNum(goodDelta.abs())})'
                : 'Shortage/Damaged (${goodDelta.abs()})')
                : (goodDelta > 0
                ? (isArabic
                ? 'زيادة (+${context.fmtNum(goodDelta)})'
                : 'Surplus (+$goodDelta)')
                : context.tr('مطابق', 'Matched'));

            return Card(
              margin: const EdgeInsets.only(bottom: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              elevation: 4,
              shadowColor: Colors.black12,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            isArabic
                                ? 'جرد: $productName'
                                : 'Audit: $productName',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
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
                            color: diffColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: diffColor.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Text(
                            diffText,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              color: diffColor,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(),
                    Row(
                      children: [
                        const Icon(Icons.person, size: 16, color: Colors.grey),
                        const SizedBox(width: 4),
                        Text(
                          isArabic
                              ? 'أمين المخزن: $submittedBy'
                              : 'Storekeeper: $submittedBy',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: _buildStockInfoCard(
                            context.tr('السيستم', 'System'),
                            context.fmtNum(systemStock),
                            Colors.blue,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildStockInfoCard(
                            context.tr('سليم (فعلي)', 'Good (Actual)'),
                            context.fmtNum(goodStock),
                            Colors.green,
                          ),
                        ),
                        if (damagedStock > 0) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildStockInfoCard(
                              context.tr('تالف (فعلي)', 'Damaged (Actual)'),
                              context.fmtNum(damagedStock),
                              Colors.red,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (damagedStock > 0 &&
                        photoUrl != null &&
                        photoUrl.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        context.tr(
                          'صورة البضاعة التالفة:',
                          'Damaged Stock Photo:',
                        ),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.red,
                        ),
                      ),
                      const SizedBox(height: 8),
                      GestureDetector(
                        onTap: () => _showImageDialog(context, photoUrl),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            photoUrl,
                            width: double.infinity,
                            height: 160,
                            fit: BoxFit.cover,
                            loadingBuilder: (ctx, child, progress) {
                              if (progress == null) return child;
                              return Container(
                                height: 160,
                                width: double.infinity,
                                color: Colors.grey.shade100,
                                child: const Center(
                                  child: CircularProgressIndicator(),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red,
                              side: const BorderSide(color: Colors.red),
                            ),
                            onPressed: () =>
                                _handleAuditAction(doc.id, 'rejected', data),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                context.tr('رفض وإعادة جرد', 'Reject & Recount'),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: brandOrange,
                            ),
                            onPressed: () =>
                                _handleAuditAction(doc.id, 'approved', data),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                context.tr('اعتماد ومزامنة FIFO', 'Approve FIFO'),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  fontSize: 13,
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
            );
          },
        );
      },
    );
  }

  void _showImageDialog(BuildContext context, String imageUrl) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.network(
                imageUrl,
                fit: BoxFit.contain,
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return Container(
                    height: 300,
                    color: Colors.white,
                    child: const Center(child: CircularProgressIndicator()),
                  );
                },
              ),
            ),
            Container(
              margin: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Colors.black54,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStockInfoCard(String title, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 10,
              color: color,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: color.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleAuditAction(
      String requestId,
      String action,
      AuditJsonMap data,
      ) async {
    final bool isArabic = context.isArabicRead;
    final String productName =
    (data['productName'] ?? (isArabic ? 'غير معروف' : 'Unknown'))
        .toString();
    final int systemStock = _toInt(data['systemStock']);
    final int goodStock = _toInt(data['actualGoodStock']);
    final int damagedStock = _toInt(data['damagedStock']);
    final int goodDiff = goodStock - systemStock;

    if (action == 'approved' && (goodDiff < 0 || damagedStock > 0)) {
      final bool? confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.orange.shade700,
                  size: 28,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isArabic
                        ? 'تنبيه اعتماد جرد ومزامنة FIFO'
                        : 'FIFO Inventory Audit Alert',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
            content: Text(
              isArabic
                  ? 'أنت على وشك اعتماد جرد لـ "$productName":\n\n'
                  '• رصيد السيستم: $systemStock\n'
                  '• السليم الفعلي: $goodStock\n'
                  '• التالف المسجل: $damagedStock\n'
                  '• سيتم خصم الفرق من أقدم دفعات الـ FIFO وتسجيل قيد محاسبي متوازن في دفتر اليومية.\n\n'
                  'هل أنت متأكد من الاعتماد؟'
                  : 'You are about to approve an audit for "$productName":\n\n'
                  '• System Stock: $systemStock\n'
                  '• Actual Good: $goodStock\n'
                  '• Damaged: $damagedStock\n'
                  '• FIFO batches will be synchronized and a balanced ledger entry will be posted.\n\n'
                  'Confirm approval?',
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                height: 1.45,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(
                  isArabic ? 'مراجعة، إلغاء' : 'Cancel',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    color: Colors.grey,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red.shade600,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(
                  isArabic ? 'نعم، اعتماد ومزامنة' : 'Yes, Approve & Sync',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

      if (confirm != true || !mounted) return;
    }

    try {
      if (action == 'approved') {
        final String productId = (data['productId'] ?? '').toString().trim();
        final String note = damagedStock > 0
            ? 'اعتماد جرد مخزني (تالف موثق بصورة)'
            : (goodDiff < 0
            ? 'اعتماد عجز جرد مخزني'
            : (goodDiff > 0 ? 'اعتماد فائض جرد مخزني' : 'تطابق جرد مخزني'));

        await _applyFifoInventoryAdjustment(
          productId: productId,
          fallbackProductName: productName,
          newGoodStock: goodStock,
          additionalDamagedQty: damagedStock,
          reasonNote: note,
          submittedBy: (data['submittedBy'] ?? '').toString(),
          pendingRequestId: requestId,
        );
      } else {
        await _firestore.collection('pending_audits').doc(requestId).update({
          'status': 'rejected',
          'actionDate': FieldValue.serverTimestamp(),
          'rejectedBy': _auth.currentUser?.email ?? 'admin',
        });
      }

      if (mounted) {
        _showFastCenterMessage(
          context,
          action == 'approved',
          action == 'approved'
              ? (isArabic
              ? 'تم اعتماد الجرد ومزامنة الـ FIFO والقيد المحاسبي ✅'
              : 'Audit approved, FIFO & ledger synced ✅')
              : (isArabic
              ? 'تم رفض الجرد وإعادته للموظف'
              : 'Audit rejected and returned to staff'),
        );
      }
    } catch (e) {
      if (mounted) {
        final String cleanErr =
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              cleanErr.isNotEmpty
                  ? cleanErr
                  : (isArabic ? 'خطأ أثناء اعتماد الجرد' : 'Audit error'),
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // =====================================================================
  // 2. التاب الثاني: تعديل وجرد سريع متزامن مع FIFO للمدير
  // =====================================================================
  Widget _buildReconciliationTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: _firestore.collection('products').snapshots(),
      builder: (context, snapshot) {
        final bool isArabic = context.isArabic;

        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator(color: brandOrange));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Text(
              context.tr('المخزن فارغ', 'Inventory is empty'),
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          );
        }

        List<QueryDocumentSnapshot> docs = snapshot.data!.docs;
        if (_searchQuery.isNotEmpty) {
          docs = docs.where((doc) {
            final Object? raw = doc.data();
            if (raw is! Map) return false;
            final String nAr = (raw['name'] ?? '').toString().toLowerCase();
            final String nEn = (raw['nameEn'] ?? '').toString().toLowerCase();
            return nAr.contains(_searchQuery) || nEn.contains(_searchQuery);
          }).toList();
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final Object? raw = docs[index].data();
            final AuditJsonMap data =
            raw is Map ? AuditJsonMap.from(raw) : AuditJsonMap();
            final String productId = docs[index].id;
            final String nameAr =
            (data['name'] ?? context.tr('غير معروف', 'Unknown')).toString();
            final String nameEn = (data['nameEn'] ?? '').toString().trim();
            final String displayName =
            isArabic ? nameAr : (nameEn.isNotEmpty ? nameEn : nameAr);
            final int currentStock = _toInt(data['stockQuantity']);
            final AuditJsonMap fifoStats = _computeProductFifoStats(data);
            final int batchesQty = _toInt(fifoStats['batchesQuantity']);
            final double avgUnitCost = _toDouble(fifoStats['avgUnitCost']);
            final bool hasDrift = fifoStats['hasDrift'] == true;
            final String? imageUrl =
            (data['imageUrl'] ?? data['image'])?.toString();

            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: hasDrift ? Colors.red.shade400 : Colors.grey.shade300,
                  width: hasDrift ? 1.5 : 1.0,
                ),
              ),
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: (imageUrl != null && imageUrl.isNotEmpty)
                          ? ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Icon(
                            Icons.image_not_supported,
                            color: Colors.blue.shade300,
                          ),
                        ),
                      )
                          : Icon(
                        Icons.inventory_2_rounded,
                        color: Colors.blue.shade700,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            isArabic
                                ? 'الرصيد: ${context.fmtNum(currentStock)} • دفعات FIFO: ${context.fmtNum(batchesQty)}'
                                : 'Stock: $currentStock • FIFO Batches: $batchesQty',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                              color: hasDrift
                                  ? Colors.red.shade700
                                  : Colors.grey.shade700,
                              fontWeight: hasDrift
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                          if (hasDrift)
                            Text(
                              isArabic
                                  ? 'تنبيه: تفاوت بين الرصيد ودفعات FIFO — اضغط جرد للمزامنة'
                                  : 'Drift between stock & FIFO batches — tap to sync',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10.5,
                                color: Colors.red.shade700,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                        ],
                      ),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: hasDrift ? Colors.red.shade600 : brandOrange,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () => _showDirectAuditBottomSheet(
                        productId: productId,
                        storedProductName: nameAr,
                        displayName: displayName,
                        currentStock: currentStock,
                        batchesQty: batchesQty,
                        defaultUnitCost: avgUnitCost,
                      ),
                      child: Text(
                        hasDrift
                            ? context.tr('مزامنة FIFO', 'Sync FIFO')
                            : context.tr('جرد يـدوي', 'Audit Edit'),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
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

  void _showDirectAuditBottomSheet({
    required String productId,
    required String storedProductName,
    required String displayName,
    required int currentStock,
    required int batchesQty,
    required double defaultUnitCost,
  }) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController actualStockCtrl =
    TextEditingController(text: currentStock.toString());
    final TextEditingController damagedCtrl = TextEditingController(text: '0');
    final TextEditingController surplusCostCtrl = TextEditingController(
      text: defaultUnitCost > 0 ? _formatNumber(defaultUnitCost) : '',
    );
    final TextEditingController noteCtrl = TextEditingController();
    bool isSaving = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final int actualStock =
              int.tryParse(actualStockCtrl.text.trim()) ?? currentStock;
          final int damagedQty = int.tryParse(damagedCtrl.text.trim()) ?? 0;
          final int batchesDelta = actualStock - batchesQty;
          final bool hasChanges =
              actualStock != currentStock ||
                  actualStock != batchesQty ||
                  damagedQty > 0;

          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Container(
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
                        height: 5,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      isArabic
                          ? 'تسوية جرد متزامن FIFO: $displayName'
                          : 'FIFO Stock Audit: $displayName',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        color: primaryNavy,
                        fontSize: 15.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isArabic
                          ? 'السيستم: ${context.fmtNum(currentStock)} • دفعات FIFO: ${context.fmtNum(batchesQty)}'
                          : 'System: $currentStock • FIFO Batches: $batchesQty',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        color: Colors.black54,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: actualStockCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            textAlign: TextAlign.center,
                            autofocus: true,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                            decoration: InputDecoration(
                              labelText: isArabic
                                  ? 'السليم الفعلي الجديد'
                                  : 'New Good Stock',
                              labelStyle: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12.5,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide:
                                BorderSide(color: brandOrange, width: 2),
                              ),
                            ),
                            onChanged: (_) => setSheetState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: damagedCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.red.shade700,
                            ),
                            decoration: InputDecoration(
                              labelText: isArabic
                                  ? 'منها تالف (اختياري)'
                                  : 'Damaged Units',
                              labelStyle: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12.5,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onChanged: (_) => setSheetState(() {}),
                          ),
                        ),
                      ],
                    ),
                    if (batchesDelta > 0) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: surplusCostCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [_decimalFormatter],
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: InputDecoration(
                          labelText: isArabic
                              ? 'تكلفة القطعة لدفعة الفائض (+${context.fmtNum(batchesDelta)} قطعة)'
                              : 'Unit Cost for Surplus Batch (+$batchesDelta)',
                          labelStyle: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                          ),
                          filled: true,
                          fillColor: Colors.green.shade50,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      style: const TextStyle(fontFamily: 'Cairo', fontSize: 13),
                      decoration: InputDecoration(
                        labelText: isArabic
                            ? 'سبب التسوية / ملاحظة الجرد'
                            : 'Audit Reason / Note',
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
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandOrange,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: (isSaving || !hasChanges)
                            ? null
                            : () async {
                          FocusManager.instance.primaryFocus?.unfocus();
                          setSheetState(() => isSaving = true);
                          try {
                            final String customNote =
                            noteCtrl.text.trim().isNotEmpty
                                ? noteCtrl.text.trim()
                                : 'تسوية جرد إداري مباشر (متزامن FIFO)';
                            final double? surplusCost =
                            double.tryParse(surplusCostCtrl.text.trim());

                            await _applyFifoInventoryAdjustment(
                              productId: productId,
                              fallbackProductName: storedProductName,
                              newGoodStock: actualStock,
                              additionalDamagedQty: damagedQty,
                              reasonNote: customNote,
                              surplusUnitCostOverride: surplusCost,
                            );

                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              _showFastCenterMessage(
                                context,
                                true,
                                isArabic
                                    ? 'تم تحديث الرصيد ومزامنة الـ FIFO والقيد بنجاح ✅'
                                    : 'Stock, FIFO & ledger synced ✅',
                              );
                            }
                          } catch (e) {
                            if (sheetContext.mounted) {
                              setSheetState(() => isSaving = false);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    e.toString().replaceFirst(
                                      RegExp(r'^Exception:\s*'),
                                      '',
                                    ),
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                    ),
                                  ),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                        child: isSaving
                            ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                            : Text(
                          isArabic
                              ? 'اعتماد التسوية ومزامنة الـ FIFO'
                              : 'Approve Audit & Sync FIFO',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            fontSize: 15.5,
                          ),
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
    ).whenComplete(
          () => _disposeControllersSafely([
        actualStockCtrl,
        damagedCtrl,
        surplusCostCtrl,
        noteCtrl,
      ]),
    );
  }

  // =====================================================================
  // 3. التاب الثالث: تقييم رأس المال الفعلي بتكلفة دفعات الـ FIFO
  // =====================================================================
  Widget _buildValuationTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: _firestore.collection('products').snapshots(),
      builder: (context, snapshot) {
        final bool isArabic = context.isArabic;
        final String currency = isArabic ? 'ج.م' : 'EGP';

        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator(color: brandOrange));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Text(
              context.tr('المخزن فارغ', 'Inventory is empty'),
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          );
        }

        double totalGoodFifoCost = 0.0;
        double totalGoodRetailValue = 0.0;
        double totalDamagedCostValue = 0.0;

        final List<AuditJsonMap> valuedProducts = [];

        for (final doc in snapshot.data!.docs) {
          final Object? raw = doc.data();
          if (raw is! Map) continue;
          final AuditJsonMap data = AuditJsonMap.from(raw);

          final int goodStock = _toInt(data['stockQuantity']);
          final int damagedStock = _toInt(
            data['damagedQuantity'] ?? data['damagedStockQuantity'],
          );
          final double sellPrice = _roundMoney(_toDouble(data['price']));

          final AuditJsonMap fifoStats = _computeProductFifoStats(data);
          final double goodFifoCost = _roundMoney(_toDouble(fifoStats['fifoValue']));
          final double avgUnitCost =
          _roundMoney(_toDouble(fifoStats['avgUnitCost']));
          final bool hasDrift = fifoStats['hasDrift'] == true;

          final double goodRetail = goodStock > 0
              ? _roundMoney(goodStock * sellPrice)
              : 0.0;
          final double damagedCost = damagedStock > 0
              ? _roundMoney(damagedStock * avgUnitCost)
              : 0.0;

          totalGoodFifoCost = _roundMoney(totalGoodFifoCost + goodFifoCost);
          totalGoodRetailValue =
              _roundMoney(totalGoodRetailValue + goodRetail);
          totalDamagedCostValue =
              _roundMoney(totalDamagedCostValue + damagedCost);

          if (goodStock > 0 || damagedStock > 0 || goodFifoCost > 0) {
            final String nameAr =
            (data['name'] ?? context.tr('غير معروف', 'Unknown')).toString();
            final String nameEn = (data['nameEn'] ?? '').toString().trim();
            final String displayName =
            isArabic ? nameAr : (nameEn.isNotEmpty ? nameEn : nameAr);
            if (_searchQuery.isNotEmpty &&
                !displayName.toLowerCase().contains(_searchQuery)) {
              continue;
            }
            valuedProducts.add({
              'name': displayName,
              'goodStock': goodStock,
              'damagedStock': damagedStock,
              'avgUnitCost': avgUnitCost,
              'sellPrice': sellPrice,
              'fifoValue': goodFifoCost,
              'damagedCost': damagedCost,
              'hasDrift': hasDrift,
            });
          }
        }

        valuedProducts.sort(
              (a, b) =>
              (_toDouble(b['fifoValue'])).compareTo(_toDouble(a['fifoValue'])),
        );

        return Column(
          children: [
            Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: primaryNavy,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: primaryNavy.withValues(alpha: 0.3),
                    blurRadius: 10,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Text(
                    context.tr(
                      'رأس المال الفعلي للمخزون السليم (بتكلفة FIFO)',
                      'Actual Good Inventory Capital (FIFO Cost)',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      color: Colors.white70,
                      fontSize: 12.5,
                    ),
                  ),
                  Text(
                    '${context.fmtNum(_formatNumber(totalGoodFifoCost))} $currency',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      color: brandOrange,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Divider(color: Colors.white24, height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              context.tr(
                                'القيمة البيعية المتوقعة',
                                'Expected Retail Value',
                              ),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                color: Colors.white70,
                                fontSize: 11.5,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${context.fmtNum(_formatNumber(totalGoodRetailValue))} $currency',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                color: Colors.greenAccent,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(width: 1, height: 35, color: Colors.white24),
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              context.tr(
                                'تكلفة التالف (FIFO)',
                                'Damaged Cost (FIFO)',
                              ),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                color: Colors.white70,
                                fontSize: 11.5,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${context.fmtNum(_formatNumber(totalDamagedCostValue))} $currency',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                color: Colors.redAccent,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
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
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: valuedProducts.length,
                itemBuilder: (context, index) {
                  final AuditJsonMap item = valuedProducts[index];
                  final int goodStockItem = _toInt(item['goodStock']);
                  final int damagedStockItem = _toInt(item['damagedStock']);
                  final double avgCostItem = _toDouble(item['avgUnitCost']);
                  final double sellPriceItem = _toDouble(item['sellPrice']);
                  final double fifoValueItem = _toDouble(item['fifoValue']);
                  final bool hasDamage = damagedStockItem > 0;
                  final bool hasDrift = item['hasDrift'] == true;

                  return Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(
                        color: hasDrift
                            ? Colors.red.shade300
                            : Colors.grey.shade200,
                      ),
                    ),
                    child: ListTile(
                      title: Text(
                        item['name'].toString(),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isArabic
                                ? 'سليم: ${context.fmtNum(goodStockItem)} | تكلفة FIFO: ${context.fmtNum(_formatNumber(avgCostItem))} | بيع: ${context.fmtNum(_formatNumber(sellPriceItem))}'
                                : 'Good: $goodStockItem | FIFO Cost: ${_formatNumber(avgCostItem)} | Sell: ${_formatNumber(sellPriceItem)}',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              color: Colors.grey,
                            ),
                          ),
                          if (hasDamage)
                            Text(
                              isArabic
                                  ? 'تالف بالمخزن: ${context.fmtNum(damagedStockItem)} قطعة'
                                  : 'Damaged in stock: $damagedStockItem units',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                color: Colors.red,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          if (hasDrift)
                            Text(
                              isArabic
                                  ? 'تفاوت FIFO — يُرجى المزامنة من تبويب جرد سريع'
                                  : 'FIFO drift — sync from Quick Edit tab',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10.5,
                                color: Colors.deepOrange,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                        ],
                      ),
                      trailing: Text(
                        '${context.fmtNum(_formatNumber(fifoValueItem))} $currency',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          color: primaryNavy,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  // =====================================================================
  // 4. التاب الرابع: سجل الجرد والأثر المالي على الـ FIFO
  // =====================================================================
  Widget _buildSpoilageTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: _firestore
          .collection('inventory_audits')
          .orderBy('date', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        final bool isArabic = context.isArabic;
        final String currency = isArabic ? 'ج.م' : 'EGP';

        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator(color: brandOrange));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Text(
              context.tr(
                'لا يوجد سجل حركات حتى الآن.',
                'No audit history yet.',
              ),
              style: const TextStyle(
                fontFamily: 'Cairo',
                color: Colors.grey,
                fontSize: 16,
              ),
            ),
          );
        }

        final List<QueryDocumentSnapshot> docs = snapshot.data!.docs;

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final Object? raw = docs[index].data();
            final AuditJsonMap data =
            raw is Map ? AuditJsonMap.from(raw) : AuditJsonMap();
            final String productName = (data['productName'] ??
                context.tr('منتج غير معروف', 'Unknown Product'))
                .toString();
            final int difference = _toInt(data['difference']);
            final double fifoImpact = _toDouble(data['fifoCostImpact']);
            final String note = (data['note'] ?? '').toString();
            final String type = (data['type'] ?? 'loss').toString();

            DateTime date = DateTime.now();
            if (data['date'] is Timestamp) {
              date = (data['date'] as Timestamp).toDate();
            }

            final String amPm = isArabic
                ? (date.hour >= 12 ? 'م' : 'ص')
                : (date.hour >= 12 ? 'PM' : 'AM');
            final int hour12 = date.hour > 12
                ? date.hour - 12
                : (date.hour == 0 ? 12 : date.hour);
            final String formattedDate = context.fmtNum(
              '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} | $hour12:${date.minute.toString().padLeft(2, '0')} $amPm',
            );

            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: type == 'loss'
                      ? Colors.red.shade100
                      : Colors.green.shade100,
                ),
              ),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: type == 'loss'
                      ? Colors.red.shade50
                      : Colors.green.shade50,
                  child: Icon(
                    type == 'loss' ? Icons.trending_down : Icons.trending_up,
                    color: type == 'loss' ? Colors.red : Colors.green,
                  ),
                ),
                title: Text(
                  productName,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4),
                    Text(
                      isArabic ? 'البيان: $note' : 'Note: $note',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        color: Colors.grey.shade800,
                      ),
                    ),
                    if (fifoImpact != 0)
                      Text(
                        isArabic
                            ? 'الأثر المالي (FIFO): ${fifoImpact > 0 ? '+' : ''}${context.fmtNum(_formatNumber(fifoImpact))} $currency'
                            : 'FIFO Impact: ${fifoImpact > 0 ? '+' : ''}${_formatNumber(fifoImpact)} $currency',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: fifoImpact < 0
                              ? Colors.red.shade700
                              : successGreen,
                        ),
                      ),
                    Text(
                      isArabic
                          ? 'التاريخ: $formattedDate'
                          : 'Date: $formattedDate',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        color: Colors.grey,
                      ),
                    ),
                  ],
                ),
                trailing: Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: type == 'loss'
                        ? Colors.red.shade50
                        : Colors.green.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    context.fmtNum(difference.abs()),
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      color: type == 'loss' ? Colors.red : Colors.green,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}