import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/localization/locale_cubit.dart';
import '../logic/partners_profit_cubit.dart';
import '../logic/partners_profit_state.dart';
import '../../../core/widgets/custom_date_range_filter.dart';
import '../../../core/models/erp_models.dart';
import '../../on_demand/data/models/on_demand_config_model.dart';

typedef PartnerJsonMap = Map<String, dynamic>;
typedef PartnerResultMap = Map<String, PartnerCalculationResult>;

class PartnersManagementScreen extends StatefulWidget {
  const PartnersManagementScreen({super.key});

  @override
  State<PartnersManagementScreen> createState() =>
      _PartnersManagementScreenState();
}

class _PartnersManagementScreenState extends State<PartnersManagementScreen> {
  final PartnersProfitCubit _profitCubit = PartnersProfitCubit();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  static const String _shareholdersCollection = 'shareholders';
  static const String _ledgerEntriesCollection = 'ledger_entries';

  static final TextInputFormatter _decimalFormatter =
  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

  double _currentManagementPool = 30.0;

  double _periodStockSales = 0.0;
  double _periodStockExpenses = 0.0;
  double _periodStockNetProfit = 0.0;
  double _periodOnDemandRawProfit = 0.0;
  double _periodIncludedOnDemandProfit = 0.0;
  double _fetchedNetOperatingProfit = 0.0;
  double _totalStoreCapital = 0.0;

  bool _shareOnDemandProfits = true;
  double _onDemandProfitSharePercent = 100.0;

  bool _isLoadingData = true;
  bool _needsMigration = false;

  List<PartnerModel> _firebasePartners = [];
  List<LedgerEntryModel> _firebaseLedgers = [];
  List<PartnerJsonMap> _rawLedgerDocs = [];
  List<PartnerJsonMap> _rawOnDemandOrders = [];

  final Map<String, double> _partnerDirectCapital = {};
  PartnerResultMap _calculatedResultsMap = {};
  final Map<String, String?> _firebaseImageUrls = {};

  DateTime? _filterStartDate;
  DateTime? _filterEndDate;

  @override
  void initState() {
    super.initState();
    final DateTime now = DateTime.now();
    _filterStartDate = DateTime(now.year, now.month, 1);
    _filterEndDate = DateTime(now.year, now.month + 1, 0);

    _fetchAllDataFromFirebase();
  }

  @override
  void dispose() {
    _profitCubit.close();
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

  DateTime _parseSafeDate(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
    return DateTime.now();
  }

  double _parseSafeDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim()) ?? 0.0;
  }

  double _roundMoney(double value) {
    if (!value.isFinite) return 0.0;
    return (value * 100).round() / 100.0;
  }

  bool _isDateInSelectedPeriod(DateTime date) {
    if (_filterStartDate == null || _filterEndDate == null) return true;
    final DateTime day = DateTime(date.year, date.month, date.day);
    final DateTime start = DateTime(
      _filterStartDate!.year,
      _filterStartDate!.month,
      _filterStartDate!.day,
    );
    final DateTime end = DateTime(
      _filterEndDate!.year,
      _filterEndDate!.month,
      _filterEndDate!.day,
    );
    return !day.isBefore(start) && !day.isAfter(end);
  }

  String _treasuryLedgerAccountName(String treasuryKey) {
    switch (treasuryKey) {
      case 'bank_instapay':
        return 'حساب إنستا باي / البنك';
      case 'e_wallet':
        return 'المحفظة الإلكترونية';
      default:
        return 'الخزينة (كاش)';
    }
  }

  Future<void> _migrateAndCleanFirebaseStructure() async {
    final bool isArabic = context.isArabicRead;
    setState(() => _isLoadingData = true);
    try {
      final QuerySnapshot allLedgersSnap =
      await _firestore.collection(_ledgerEntriesCollection).get();
      final Map<String, double> accountCapitalMap = {};
      for (final doc in allLedgersSnap.docs) {
        final Object? raw = doc.data();
        if (raw is! Map) continue;
        final String accId =
        (raw['accountId'] ?? raw['partnerId'] ?? '').toString();
        final double credit = _parseSafeDouble(raw['credit'] ?? raw['amount']);
        final double debit = _parseSafeDouble(raw['debit']);
        if (accId.isNotEmpty) {
          accountCapitalMap[accId] =
              (accountCapitalMap[accId] ?? 0.0) + (credit - debit);
        }
      }

      final QuerySnapshot oldPartnersSnap =
      await _firestore.collection('partners').get();
      final Map<String, QueryDocumentSnapshot> uniqueShareholdersByName = {};
      final List<QueryDocumentSnapshot> duplicatePartnerDocs = [];

      for (final doc in oldPartnersSnap.docs) {
        final Object? raw = doc.data();
        if (raw is! Map) continue;
        final PartnerJsonMap data = PartnerJsonMap.from(raw);
        final String type =
        (data['type'] ?? '').toString().trim().toLowerCase();
        final String name = (data['name'] ?? '').toString().trim();

        if (type == 'customer') {
          await _firestore
              .collection('customers')
              .doc(doc.id)
              .set(data, SetOptions(merge: true));
          await doc.reference.delete();
        } else if (type == 'supplier') {
          await _firestore
              .collection('suppliers')
              .doc(doc.id)
              .set(data, SetOptions(merge: true));
          await doc.reference.delete();
        } else if (type == 'partner' || data.containsKey('managementRatio')) {
          if (name == 'رامب' || name.isEmpty) {
            await doc.reference.delete();
            continue;
          }

          if (!uniqueShareholdersByName.containsKey(name)) {
            uniqueShareholdersByName[name] = doc;
          } else {
            final QueryDocumentSnapshot existingDoc =
            uniqueShareholdersByName[name]!;
            final PartnerJsonMap existingData =
            PartnerJsonMap.from(existingDoc.data() as Map);
            final double existingCap =
                (accountCapitalMap[existingDoc.id] ?? 0.0) +
                    _parseSafeDouble(existingData['capital']);
            final double currentCap = (accountCapitalMap[doc.id] ?? 0.0) +
                _parseSafeDouble(data['capital']);

            if (currentCap > existingCap) {
              duplicatePartnerDocs.add(existingDoc);
              uniqueShareholdersByName[name] = doc;
            } else {
              duplicatePartnerDocs.add(doc);
            }
          }
        } else {
          await doc.reference.delete();
        }
      }

      for (final entry in uniqueShareholdersByName.entries) {
        final QueryDocumentSnapshot doc = entry.value;
        final PartnerJsonMap data = PartnerJsonMap.from(doc.data() as Map);
        final double cap = (accountCapitalMap[doc.id] ?? 0.0) > 0
            ? accountCapitalMap[doc.id]!
            : _parseSafeDouble(data['capital']);

        data['type'] = 'partner';
        data['capital'] = cap;
        data['joinDate'] = data['joinDate'] ??
            data['createdAt'] ??
            FieldValue.serverTimestamp();

        await _firestore
            .collection(_shareholdersCollection)
            .doc(doc.id)
            .set(data);
        await doc.reference.delete();
      }

      for (final dupDoc in duplicatePartnerDocs) {
        await dupDoc.reference.delete();
      }

      _showSuccessMessage(
        isArabic ? 'تم الترحيل بنجاح!' : 'Migration completed successfully!',
      );
      await _fetchAllDataFromFirebase();
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingData = false);
        _showSuccessMessage(
          isArabic ? 'خطأ أثناء الترحيل: $e' : 'Error during migration: $e',
          isError: true,
        );
      }
    }
  }

  Future<void> _fetchAllDataFromFirebase() async {
    if (!mounted) return;
    setState(() => _isLoadingData = true);

    final List<PartnerModel> fetchedPartners = [];
    final List<LedgerEntryModel> fetchedLedgers = [];
    final List<PartnerJsonMap> fetchedRawLedgers = [];
    final List<PartnerJsonMap> fetchedOnDemandOrders = [];

    _partnerDirectCapital.clear();
    double tempStoreCapital = 0.0;
    bool shareOd = true;
    double odSharePercent = 100.0;

    // 1. قراءة إعدادات أرباح التوريد والشركاء من OnDemandConfigModel
    try {
      final DocumentSnapshot cfgSnap = await _firestore
          .collection('on_demand_settings')
          .doc('main_config')
          .get();
      if (cfgSnap.exists && cfgSnap.data() is Map) {
        final OnDemandConfigModel cfg = OnDemandConfigModel.fromJson(
          PartnerJsonMap.from(cfgSnap.data() as Map),
        );
        shareOd = cfg.shareOnDemandProfitsWithPartners;
        odSharePercent = cfg.onDemandPartnerProfitSharePercent;
      }
    } catch (_) {}

    // 2. فحص الحاجة للترحيل وجلب الشركاء
    bool hasUnmigratedEntities = false;
    try {
      final QuerySnapshot oldCheckSnap =
      await _firestore.collection('partners').limit(1).get();
      hasUnmigratedEntities = oldCheckSnap.docs.isNotEmpty;
    } catch (_) {}

    try {
      final QuerySnapshot shareholdersSnap =
      await _firestore.collection(_shareholdersCollection).get();
      if (shareholdersSnap.docs.isNotEmpty) {
        for (final doc in shareholdersSnap.docs) {
          final Object? raw = doc.data();
          if (raw is! Map) continue;
          final PartnerJsonMap data = PartnerJsonMap.from(raw);
          final PartnerModel partner = PartnerModel(
            id: doc.id,
            name: (data['name'] ?? 'شريك').toString(),
            type: 'partner',
            phone: (data['phone'] ?? '').toString(),
            managementRatio: _parseSafeDouble(data['managementRatio']),
            joinDate: _parseSafeDate(data['joinDate'] ?? data['createdAt']),
          );
          fetchedPartners.add(partner);
          _firebaseImageUrls[doc.id] = data['imageUrl']?.toString();

          final double directCap =
          _parseSafeDouble(data['capital'] ?? data['initialCapital']);
          if (directCap > 0) {
            _partnerDirectCapital[doc.id] = directCap;
          }
        }
      } else if (hasUnmigratedEntities) {
        final QuerySnapshot oldSnap =
        await _firestore.collection('partners').get();
        for (final doc in oldSnap.docs) {
          final Object? raw = doc.data();
          if (raw is! Map) continue;
          final PartnerJsonMap data = PartnerJsonMap.from(raw);
          final String docType =
          (data['type'] ?? '').toString().trim().toLowerCase();
          if (docType == 'partner' || data.containsKey('managementRatio')) {
            fetchedPartners.add(
              PartnerModel(
                id: doc.id,
                name: (data['name'] ?? 'شريك').toString(),
                type: 'partner',
                phone: (data['phone'] ?? '').toString(),
                managementRatio: _parseSafeDouble(data['managementRatio']),
                joinDate: _parseSafeDate(data['joinDate'] ?? data['createdAt']),
              ),
            );
            _firebaseImageUrls[doc.id] = data['imageUrl']?.toString();
            final double directCap = _parseSafeDouble(data['capital']);
            if (directCap > 0) _partnerDirectCapital[doc.id] = directCap;
          }
        }
      }
    } catch (e) {
      debugPrint('Shareholders fetch error: $e');
    }

    // 3. جلب دفتر اليومية الموحد (لحساب أرباح المخزون + رأس المال + الهدايا الشخصية + المسحوبات)
    try {
      final QuerySnapshot ledgersSnap =
      await _firestore.collection(_ledgerEntriesCollection).get();
      for (final doc in ledgersSnap.docs) {
        final Object? raw = doc.data();
        if (raw is! Map) continue;
        final PartnerJsonMap data = PartnerJsonMap.from(raw);
        data['id'] = doc.id;
        fetchedRawLedgers.add(data);

        final String txType =
        (data['transactionType'] ?? data['type'] ?? '').toString();
        final String accId =
        (data['accountId'] ?? data['partnerId'] ?? '').toString();

        if (txType == 'capital_deposit' ||
            txType == 'profit_capitalization' ||
            txType == 'capital_withdrawal') {
          fetchedLedgers.add(
            LedgerEntryModel(
              id: doc.id,
              accountId: accId,
              debit: _parseSafeDouble(data['debit']),
              credit: _parseSafeDouble(data['credit'] ?? data['amount']),
              referenceId: (data['referenceId'] ?? '').toString(),
              description: (data['description'] ?? '').toString(),
              timestamp: _parseSafeDate(
                data['timestamp'] ?? data['date'] ?? data['createdAt'],
              ),
              transactionType: txType,
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('Ledger entries fetch error: $e');
    }

    // 4. جلب أوردرات التوريد المسلمة لحساب صافي أرباح التوريد للفترة
    try {
      final QuerySnapshot odSnap = await _firestore
          .collection('on_demand_orders')
          .where('status', isEqualTo: 'delivered')
          .get();
      for (final doc in odSnap.docs) {
        final Object? raw = doc.data();
        if (raw is! Map) continue;
        final PartnerJsonMap data = PartnerJsonMap.from(raw);
        data['id'] = doc.id;
        fetchedOnDemandOrders.add(data);
      }
    } catch (e) {
      debugPrint('On-Demand orders fetch error: $e');
    }

    // 5. احتساب رأس المال المودع لكل شريك مع Fallback
    for (final partner in fetchedPartners) {
      final bool hasCapitalLedger = fetchedLedgers.any(
            (l) =>
        l.accountId == partner.id &&
            (l.transactionType == 'capital_deposit' ||
                l.transactionType == 'profit_capitalization' ||
                l.transactionType == 'capital_withdrawal'),
      );
      if (!hasCapitalLedger) {
        final double fallbackCap = _partnerDirectCapital[partner.id] ?? 0.0;
        fetchedLedgers.add(
          LedgerEntryModel(
            id: 'fallback_${partner.id}',
            accountId: partner.id,
            debit: 0.0,
            credit: fallbackCap,
            referenceId: 'initial_deposit',
            description: 'رأس مال أساسي',
            timestamp: partner.joinDate ?? DateTime(2020),
            transactionType: 'capital_deposit',
          ),
        );
      }

      double partnerCurrentCap = fetchedLedgers
          .where((l) => l.accountId == partner.id)
          .fold<double>(0.0, (sum, l) => sum + (l.credit - l.debit));

      if (partnerCurrentCap <= 0) {
        partnerCurrentCap = _partnerDirectCapital[partner.id] ?? 0.0;
      }
      tempStoreCapital = _roundMoney(tempStoreCapital + partnerCurrentCap);
    }

    if (!mounted) return;
    setState(() {
      _shareOnDemandProfits = shareOd;
      _onDemandProfitSharePercent = odSharePercent;
      _firebasePartners = fetchedPartners;
      _firebaseLedgers = fetchedLedgers;
      _rawLedgerDocs = fetchedRawLedgers;
      _rawOnDemandOrders = fetchedOnDemandOrders;
      _totalStoreCapital = tempStoreCapital;
      _needsMigration = hasUnmigratedEntities;
      _isLoadingData = false;
    });

    _triggerCubitCalculation();
  }

  /// حساب أرباح الفترة المختارة (مخزون FIFO + توريد حسب الإعدادات) وجاري/هدايا كل شريك
  void _triggerCubitCalculation() {
    if (_filterStartDate == null || _filterEndDate == null) return;

    double stockRevenues = 0.0;
    double stockReturns = 0.0;
    double stockCogs = 0.0;
    double operatingExpenses = 0.0;
    double auditSpoilage = 0.0;

    final Map<String, double> personalGiftsByPartner = {};
    final Map<String, double> cashDrawingsByPartner = {};

    for (final data in _rawLedgerDocs) {
      final DateTime docDate = _parseSafeDate(
        data['date'] ?? data['timestamp'] ?? data['createdAt'],
      );
      if (!_isDateInSelectedPeriod(docDate)) continue;

      final String type = (data['type'] ?? '').toString().toLowerCase();
      final String txType =
      (data['transactionType'] ?? '').toString().toLowerCase();
      final String accId =
      (data['accountId'] ?? data['partnerId'] ?? '').toString().trim();
      final String partnerNameInDoc =
      (data['partnerName'] ?? '').toString().trim();

      String resolvedPartnerId = accId;
      if (resolvedPartnerId.isEmpty && partnerNameInDoc.isNotEmpty) {
        for (final p in _firebasePartners) {
          if (p.name.trim() == partnerNameInDoc) {
            resolvedPartnerId = p.id;
            break;
          }
        }
      }

      // 1) الهدايا الشخصية من المخزون المحمّلة على جاري الشريك فقط
      if (type == 'partner_personal_gift' ||
          txType == 'partner_drawing_stock' ||
          data['isPartnerPersonalCharge'] == true) {
        final double giftCost = _roundMoney(_parseSafeDouble(data['amount']));
        if (resolvedPartnerId.isNotEmpty && giftCost > 0) {
          personalGiftsByPartner[resolvedPartnerId] = _roundMoney(
            (personalGiftsByPartner[resolvedPartnerId] ?? 0.0) + giftCost,
          );
        }
        continue;
      }

      // 2) مسحوبات الأرباح النقدية (جاري الشريك) — لا تدخل كمصروف تشغيلي
      if (type == 'partner_profit_withdrawal' ||
          txType == 'partner_profit_withdrawal') {
        final double drawingAmt =
        _roundMoney(_parseSafeDouble(data['amount'] ?? data['debit']));
        if (resolvedPartnerId.isNotEmpty && drawingAmt > 0) {
          cashDrawingsByPartner[resolvedPartnerId] = _roundMoney(
            (cashDrawingsByPartner[resolvedPartnerId] ?? 0.0) + drawingAmt,
          );
        }
        continue;
      }

      // 3) أرباح وخسائر المخزون والتشغيل من القيود المزدوجة
      final Object? rawEntries = data['entries'];
      if (rawEntries is List && rawEntries.isNotEmpty) {
        for (final rawEntry in rawEntries) {
          if (rawEntry is! Map) continue;
          final String account = (rawEntry['account'] ?? '').toString();
          final double debit = _roundMoney(_parseSafeDouble(rawEntry['debit']));
          final double credit =
          _roundMoney(_parseSafeDouble(rawEntry['credit']));

          if (account.contains('إيرادات المبيعات') ||
              account.contains('إيرادات فروق الاستبدال') ||
              account.contains('إيراد مصادرة عربون') ||
              account.contains('فائض جرد') ||
              account.contains('خصم مكتسب')) {
            stockRevenues = _roundMoney(stockRevenues + credit - debit);
          } else if (account.contains('مردودات المبيعات') ||
              account.contains('مردودات فروق الاستبدال')) {
            stockReturns = _roundMoney(stockReturns + debit - credit);
          } else if (account.contains('تكلفة البضاعة المباعة')) {
            stockCogs = _roundMoney(stockCogs + debit - credit);
          } else if (account.contains('مصروف توالف') ||
              account.contains('عجز جرد')) {
            auditSpoilage = _roundMoney(auditSpoilage + debit - credit);
          } else if (account.contains('مصروف') ||
              account.contains('مصاريف شحن') ||
              account.contains('فرق وزن') ||
              account.contains('عمولات دفع') ||
              account.contains('خسائر شحن') ||
              account.contains('خسائر مرتجعات')) {
            operatingExpenses = _roundMoney(operatingExpenses + debit - credit);
          }
        }
      } else if (type == 'expense' && data['isReversed'] != true) {
        operatingExpenses =
            _roundMoney(operatingExpenses + _parseSafeDouble(data['amount']));
      }
    }

    // 4) صافي أرباح التوريد المسلّمة خلال نفس الفترة
    double odRawProfit = 0.0;
    for (final odOrder in _rawOnDemandOrders) {
      final DateTime odDate = _parseSafeDate(
        odOrder['deliveredAt'] ?? odOrder['updatedAt'] ?? odOrder['createdAt'],
      );
      if (!_isDateInSelectedPeriod(odDate)) continue;
      odRawProfit = _roundMoney(
        odRawProfit + _parseSafeDouble(odOrder['netProfit']),
      );
    }

    final double netSales = _roundMoney(stockRevenues - stockReturns);
    final double totalCostsAndExpenses =
    _roundMoney(stockCogs + operatingExpenses + auditSpoilage);
    final double stockNet = _roundMoney(netSales - totalCostsAndExpenses);
    final double includedOd = _shareOnDemandProfits
        ? _roundMoney(odRawProfit * (_onDemandProfitSharePercent / 100.0))
        : 0.0;

    setState(() {
      _periodStockSales = netSales;
      _periodStockExpenses = totalCostsAndExpenses;
      _periodStockNetProfit = stockNet;
      _periodOnDemandRawProfit = odRawProfit;
      _periodIncludedOnDemandProfit = includedOd;
      _fetchedNetOperatingProfit = _roundMoney(stockNet + includedOd);
    });

    final List<PartnerModel> processedPartners = _firebasePartners.map((p) {
      return PartnerModel(
        id: p.id,
        name: p.name,
        type: p.type,
        phone: p.phone,
        managementRatio: p.managementRatio,
        joinDate: p.joinDate ?? DateTime(2020),
      );
    }).toList();

    _profitCubit.calculateProfitsForPeriod(
      startDate: _filterStartDate!,
      endDate: _filterEndDate!,
      totalSales: netSales,
      totalExpenses: totalCostsAndExpenses,
      partners: processedPartners,
      capitalLedgers: _firebaseLedgers,
      stockNetProfitOverride: stockNet,
      onDemandRawProfit: odRawProfit,
      shareOnDemandProfitsWithPartners: _shareOnDemandProfits,
      onDemandPartnerProfitSharePercent: _onDemandProfitSharePercent,
      partnerPersonalGifts: personalGiftsByPartner,
      partnerCashDrawings: cashDrawingsByPartner,
    );
  }

  Future<void> _addPartnerToFirebase(
      String name,
      double capital,
      double mngRatio,
      String treasuryKey,
      ) async {
    final bool isArabic = context.isArabicRead;
    setState(() => _isLoadingData = true);
    try {
      final WriteBatch batch = _firestore.batch();
      final Timestamp nowTs = Timestamp.now();

      final DocumentReference partnerRef =
      _firestore.collection(_shareholdersCollection).doc();
      final PartnerModel newPartner = PartnerModel(
        id: partnerRef.id,
        name: name,
        type: 'partner',
        phone: '',
        managementRatio: mngRatio,
        joinDate: DateTime.now(),
      );

      final PartnerJsonMap partnerData = newPartner.toMap();
      partnerData['capital'] = capital;
      partnerData['type'] = 'partner';
      partnerData['currentAccountBalance'] = 0.0;
      partnerData['personalDrawings'] = 0.0;
      partnerData['personalGiftsTotal'] = 0.0;
      batch.set(partnerRef, partnerData);

      if (capital > 0) {
        final DocumentReference ledgerRef =
        _firestore.collection(_ledgerEntriesCollection).doc();
        final String treasuryAccountLabel =
        _treasuryLedgerAccountName(treasuryKey);

        batch.set(ledgerRef, {
          'id': ledgerRef.id,
          'accountId': partnerRef.id,
          'partnerId': partnerRef.id,
          'partnerName': name,
          'debit': 0.0,
          'credit': capital,
          'amount': capital,
          'totalDebit': capital,
          'totalCredit': capital,
          'referenceId': 'initial_deposit',
          'description': 'إيداع رأس مال مبدئي للشريك $name',
          'note': 'إيداع رأس مال مبدئي للشريك $name',
          'date': nowTs,
          'timestamp': nowTs,
          'type': 'capital_deposit',
          'transactionType': 'capital_deposit',
          'treasuryAccount': treasuryKey,
          'performedBy': _auth.currentUser?.email ?? 'admin',
          'entries': [
            {'account': treasuryAccountLabel, 'debit': capital, 'credit': 0.0},
            {'account': 'رأس مال الشريك: $name', 'debit': 0.0, 'credit': capital},
          ],
        });
      }

      await batch.commit();
      _showSuccessMessage(
        isArabic ? 'تم إضافة الشريك بنجاح' : 'Partner added successfully',
      );
      await _fetchAllDataFromFirebase();
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingData = false);
        _showSuccessMessage(
          isArabic ? 'حدث خطأ أثناء الحفظ' : 'An error occurred while saving',
          isError: true,
        );
      }
    }
  }

  Future<void> _depositOrUpdateCapital(
      PartnerModel partner,
      double amount,
      String treasuryKey,
      ) async {
    final bool isArabic = context.isArabicRead;
    setState(() => _isLoadingData = true);
    try {
      final WriteBatch batch = _firestore.batch();
      final Timestamp nowTs = Timestamp.now();
      final String treasuryAccountLabel =
      _treasuryLedgerAccountName(treasuryKey);

      final DocumentReference partnerRef =
      _firestore.collection(_shareholdersCollection).doc(partner.id);
      batch.set(
        partnerRef,
        {'capital': FieldValue.increment(amount), 'updatedAt': nowTs},
        SetOptions(merge: true),
      );

      final DocumentReference ledgerRef =
      _firestore.collection(_ledgerEntriesCollection).doc();
      batch.set(ledgerRef, {
        'id': ledgerRef.id,
        'accountId': partner.id,
        'partnerId': partner.id,
        'partnerName': partner.name,
        'debit': 0.0,
        'credit': amount,
        'amount': amount,
        'totalDebit': amount,
        'totalCredit': amount,
        'referenceId': 'capital_topup',
        'description': 'إيداع رأس مال للشريك ${partner.name}',
        'note': 'إيداع رأس مال للشريك ${partner.name}',
        'date': nowTs,
        'timestamp': nowTs,
        'type': 'capital_deposit',
        'transactionType': 'capital_deposit',
        'treasuryAccount': treasuryKey,
        'performedBy': _auth.currentUser?.email ?? 'admin',
        'entries': [
          {'account': treasuryAccountLabel, 'debit': amount, 'credit': 0.0},
          {
            'account': 'رأس مال الشريك: ${partner.name}',
            'debit': 0.0,
            'credit': amount,
          },
        ],
      });

      await batch.commit();
      _showSuccessMessage(
        isArabic
            ? 'تم الإيداع وترحيله للخزينة بنجاح'
            : 'Deposit recorded and posted to treasury',
      );
      await _fetchAllDataFromFirebase();
    } catch (_) {
      if (mounted) setState(() => _isLoadingData = false);
    }
  }

  /// سحب أرباح (جاري) أو تخفيض رأس المال — قيد مزدوج متوازن بدون المساس بمصروفات الشركة
  Future<void> _withdrawPartnerCash({
    required PartnerModel partner,
    required double amount,
    required String description,
    required String treasuryKey,
    required bool isCapitalReduction,
  }) async {
    final bool isArabic = context.isArabicRead;
    setState(() => _isLoadingData = true);
    try {
      final WriteBatch batch = _firestore.batch();
      final Timestamp nowTs = Timestamp.now();
      final String treasuryAccountLabel =
      _treasuryLedgerAccountName(treasuryKey);
      final String txType = isCapitalReduction
          ? 'capital_withdrawal'
          : 'partner_profit_withdrawal';
      final String finalDesc = description.isNotEmpty
          ? description
          : (isCapitalReduction
          ? 'تخفيض/سحب من رأس المال - ${partner.name}'
          : 'صرف أرباح / مسحوبات جاري - ${partner.name}');

      if (isCapitalReduction) {
        final DocumentReference partnerRef =
        _firestore.collection(_shareholdersCollection).doc(partner.id);
        batch.set(
          partnerRef,
          {'capital': FieldValue.increment(-amount), 'updatedAt': nowTs},
          SetOptions(merge: true),
        );
      }

      final DocumentReference ledgerRef =
      _firestore.collection(_ledgerEntriesCollection).doc();
      batch.set(ledgerRef, {
        'id': ledgerRef.id,
        'accountId': partner.id,
        'partnerId': partner.id,
        'partnerName': partner.name,
        'debit': amount,
        'credit': 0.0,
        'amount': amount,
        'totalDebit': amount,
        'totalCredit': amount,
        'referenceId': txType,
        'description': finalDesc,
        'note': finalDesc,
        'date': nowTs,
        'timestamp': nowTs,
        'type': txType,
        'transactionType': txType,
        'treasuryAccount': treasuryKey,
        'performedBy': _auth.currentUser?.email ?? 'admin',
        'entries': [
          {
            'account': isCapitalReduction
                ? 'رأس مال الشريك: ${partner.name}'
                : 'توزيع أرباح / جاري الشريك: ${partner.name}',
            'debit': amount,
            'credit': 0.0,
          },
          {'account': treasuryAccountLabel, 'debit': 0.0, 'credit': amount},
        ],
      });

      await batch.commit();
      _showSuccessMessage(
        isArabic
            ? 'تم تنفيذ السحب وخصمه من الخزينة المختارة بنجاح'
            : 'Withdrawal posted from selected treasury successfully',
      );
      await _fetchAllDataFromFirebase();
    } catch (_) {
      if (mounted) setState(() => _isLoadingData = false);
    }
  }

  Future<void> _capitalizeProfit(PartnerModel partner, double amount) async {
    final bool isArabic = context.isArabicRead;
    setState(() => _isLoadingData = true);
    try {
      final WriteBatch batch = _firestore.batch();
      final Timestamp nowTs = Timestamp.now();

      final DocumentReference partnerRef =
      _firestore.collection(_shareholdersCollection).doc(partner.id);
      batch.set(
        partnerRef,
        {'capital': FieldValue.increment(amount), 'updatedAt': nowTs},
        SetOptions(merge: true),
      );

      final DocumentReference ledgerRef =
      _firestore.collection(_ledgerEntriesCollection).doc();
      batch.set(ledgerRef, {
        'id': ledgerRef.id,
        'accountId': partner.id,
        'partnerId': partner.id,
        'partnerName': partner.name,
        'debit': 0.0,
        'credit': amount,
        'amount': amount,
        'totalDebit': amount,
        'totalCredit': amount,
        'referenceId': 'profit_capitalization',
        'description': 'رسملة أرباح (إضافة لرأس المال) - ${partner.name}',
        'note': 'رسملة أرباح (إضافة لرأس المال) - ${partner.name}',
        'date': nowTs,
        'timestamp': nowTs,
        'type': 'profit_capitalization',
        'transactionType': 'profit_capitalization',
        'performedBy': _auth.currentUser?.email ?? 'admin',
        'entries': [
          {
            'account': 'أرباح محتجزة قابلة للتوزيع: ${partner.name}',
            'debit': amount,
            'credit': 0.0,
          },
          {
            'account': 'رأس مال الشريك: ${partner.name}',
            'debit': 0.0,
            'credit': amount,
          },
        ],
      });

      await batch.commit();
      _showSuccessMessage(
        isArabic
            ? 'تم رسملة الأرباح وإضافتها لرأس مال الشريك بنجاح'
            : 'Profits capitalized into partner capital successfully',
      );
      await _fetchAllDataFromFirebase();
    } catch (_) {
      if (mounted) setState(() => _isLoadingData = false);
    }
  }

  Future<void> _deletePartnerFromFirebase(String partnerId) async {
    final bool isArabic = context.isArabicRead;
    setState(() => _isLoadingData = true);
    try {
      final WriteBatch batch = _firestore.batch();
      batch.delete(
        _firestore.collection(_shareholdersCollection).doc(partnerId),
      );

      final QuerySnapshot snap = await _firestore
          .collection(_ledgerEntriesCollection)
          .where('accountId', isEqualTo: partnerId)
          .get();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }

      await batch.commit();
      _showSuccessMessage(isArabic ? 'تم إزالة الشريك' : 'Partner removed');
      await _fetchAllDataFromFirebase();
    } catch (_) {
      if (mounted) setState(() => _isLoadingData = false);
    }
  }

  Future<void> _updatePartnerManagementRatio(
      String partnerId,
      double newRatio,
      ) async {
    final bool isArabic = context.isArabicRead;
    setState(() => _isLoadingData = true);
    try {
      await _firestore
          .collection(_shareholdersCollection)
          .doc(partnerId)
          .update({'managementRatio': newRatio});
      _showSuccessMessage(
        isArabic
            ? 'تم تحديث نسبة الإدارة بنجاح'
            : 'Management share updated successfully',
      );
      await _fetchAllDataFromFirebase();
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingData = false);
        _showSuccessMessage(
          isArabic
              ? 'حدث خطأ أثناء التحديث'
              : 'An error occurred while updating',
          isError: true,
        );
      }
    }
  }

  Future<void> _pickPartnerImage(String partnerId) async {
    final bool isArabic = context.isArabicRead;
    final ImagePicker picker = ImagePicker();
    final XFile? pickedFile = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 70,
    );

    if (pickedFile != null) {
      setState(() => _isLoadingData = true);
      try {
        final String fileName =
            'partners_images/${partnerId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
        final Reference storageRef =
        FirebaseStorage.instance.ref().child(fileName);

        final UploadTask uploadTask = storageRef.putFile(File(pickedFile.path));
        final TaskSnapshot snapshot = await uploadTask;
        final String downloadUrl = await snapshot.ref.getDownloadURL();

        await _firestore
            .collection(_shareholdersCollection)
            .doc(partnerId)
            .update({'imageUrl': downloadUrl});

        _showSuccessMessage(
          isArabic
              ? 'تم رفع وحفظ صورة الشريك بنجاح!'
              : 'Partner photo uploaded and saved successfully!',
        );
        await _fetchAllDataFromFirebase();
      } catch (_) {
        if (mounted) {
          setState(() => _isLoadingData = false);
          _showSuccessMessage(
            isArabic
                ? 'خطأ في رفع الصورة: تأكد من اتصال الإنترنت'
                : 'Image upload error: check your internet connection',
            isError: true,
          );
        }
      }
    }
  }

  void _showSuccessMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isError ? Icons.error_outline : Icons.check_circle_rounded,
              color: Colors.white,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Widget _buildTreasuryChipsRow({
    required String selectedKey,
    required ValueChanged<String> onSelected,
    required bool isArabic,
  }) {
    Widget chip(String key, String ar, String en, IconData icon) {
      final bool active = selectedKey == key;
      return Expanded(
        child: InkWell(
          onTap: () => onSelected(key),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            decoration: BoxDecoration(
              color: active ? const Color(0xFF0D1B2A) : const Color(0xFFF5F7FA),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: active ? Colors.orange.shade600 : Colors.grey.shade300,
              ),
            ),
            child: Column(
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: active ? Colors.orange.shade400 : const Color(0xFF0D1B2A),
                ),
                const SizedBox(height: 2),
                Text(
                  isArabic ? ar : en,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: active ? Colors.white : const Color(0xFF0D1B2A),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        chip('cash_drawer', 'كاش الدرج', 'Cash', Icons.payments_outlined),
        const SizedBox(width: 6),
        chip(
          'bank_instapay',
          'بنك / إنستا',
          'Bank/Insta',
          Icons.account_balance_rounded,
        ),
        const SizedBox(width: 6),
        chip(
          'e_wallet',
          'محفظة',
          'Wallet',
          Icons.account_balance_wallet_outlined,
        ),
      ],
    );
  }

  void _showWithdrawalSheet(
      BuildContext context,
      PartnerModel partner,
      double netPayableProfit,
      ) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController amountController = TextEditingController(
      text: netPayableProfit > 0 ? netPayableProfit.toStringAsFixed(0) : '',
    );
    final TextEditingController noteController = TextEditingController();
    String selectedTreasury = 'cash_drawer';
    bool isCapitalReduction = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => Directionality(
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
                  Text(
                    isArabic
                        ? 'صرف أرباح / سحب: ${partner.name}'
                        : 'Profit Payout / Withdrawal: ${partner.name}',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Colors.red,
                    ),
                  ),
                  const Divider(),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () =>
                              setSheetState(() => isCapitalReduction = false),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: !isCapitalReduction
                                  ? Colors.red.shade50
                                  : Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: !isCapitalReduction
                                    ? Colors.red.shade400
                                    : Colors.grey.shade300,
                              ),
                            ),
                            child: Text(
                              isArabic ? 'صرف أرباح / جاري' : 'Profit Payout',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: !isCapitalReduction
                                    ? Colors.red.shade800
                                    : Colors.black54,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: InkWell(
                          onTap: () =>
                              setSheetState(() => isCapitalReduction = true),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isCapitalReduction
                                  ? Colors.red.shade50
                                  : Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isCapitalReduction
                                    ? Colors.red.shade400
                                    : Colors.grey.shade300,
                              ),
                            ),
                            child: Text(
                              isArabic
                                  ? 'تخفيض رأس المال'
                                  : 'Capital Reduction',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: isCapitalReduction
                                    ? Colors.red.shade800
                                    : Colors.black54,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isArabic ? 'الصرف من خزينة:' : 'Pay From Treasury:',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _buildTreasuryChipsRow(
                    selectedKey: selectedTreasury,
                    onSelected: (k) =>
                        setSheetState(() => selectedTreasury = k),
                    isArabic: isArabic,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountController,
                    keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [_decimalFormatter],
                    style: const TextStyle(fontFamily: 'Cairo'),
                    decoration: InputDecoration(
                      labelText: isArabic
                          ? 'مبلغ الصرف / السحب (ج.م)'
                          : 'Withdrawal Amount (EGP)',
                      labelStyle: const TextStyle(fontFamily: 'Cairo'),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      prefixIcon:
                      const Icon(Icons.money_off, color: Colors.red),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteController,
                    style: const TextStyle(fontFamily: 'Cairo'),
                    decoration: InputDecoration(
                      labelText:
                      isArabic ? 'البيان (اختياري)' : 'Note (Optional)',
                      hintText: isArabic
                          ? 'مثال: تسوية وصرف أرباح الشهر'
                          : 'e.g., Monthly profit settlement',
                      labelStyle: const TextStyle(fontFamily: 'Cairo'),
                      hintStyle: const TextStyle(fontFamily: 'Cairo'),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade700,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () {
                      final double amount =
                          double.tryParse(amountController.text) ?? 0.0;
                      if (amount > 0) {
                        Navigator.pop(ctx);
                        _withdrawPartnerCash(
                          partner: partner,
                          amount: amount,
                          description: noteController.text.trim(),
                          treasuryKey: selectedTreasury,
                          isCapitalReduction: isCapitalReduction,
                        );
                      }
                    },
                    child: Text(
                      isArabic
                          ? 'تأكيد الصرف من الخزينة'
                          : 'Confirm Treasury Payout',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ).whenComplete(
          () => _disposeControllersSafely([amountController, noteController]),
    );
  }

  void _showCapitalizeProfitSheet(
      BuildContext context,
      PartnerModel partner,
      double availableNetProfit,
      ) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController amountController = TextEditingController(
      text: availableNetProfit > 0 ? availableNetProfit.toStringAsFixed(0) : '',
    );
    showModalBottomSheet<void>(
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isArabic
                    ? 'رسملة صافي الأرباح: ${partner.name}'
                    : 'Capitalize Net Profits: ${partner.name}',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: Colors.green,
                ),
              ),
              Text(
                isArabic
                    ? 'تنقل صافي الأرباح المستحقة (بعد خصم جاري الشريك) إلى رأس المال بدون التأثير على السيولة.'
                    : 'Transfers net payable profit (after current account deductions) to capital.',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  color: Colors.grey,
                ),
              ),
              const Divider(),
              const SizedBox(height: 12),
              TextField(
                controller: amountController,
                keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [_decimalFormatter],
                style: const TextStyle(fontFamily: 'Cairo'),
                decoration: InputDecoration(
                  labelText: isArabic
                      ? 'المبلغ المراد إضافته لرأس المال (ج.م)'
                      : 'Amount to Add to Capital (EGP)',
                  labelStyle: const TextStyle(fontFamily: 'Cairo'),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  prefixIcon: const Icon(Icons.add_chart, color: Colors.green),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () {
                  final double amount =
                      double.tryParse(amountController.text) ?? 0.0;
                  if (amount > 0) {
                    Navigator.pop(ctx);
                    _capitalizeProfit(partner, amount);
                  }
                },
                child: Text(
                  isArabic ? 'رسملة وإضافة' : 'Capitalize & Add',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() => _disposeControllersSafely([amountController]));
  }

  void _showDepositCapitalDialog(BuildContext context, PartnerModel partner) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController amountController = TextEditingController();
    String selectedTreasury = 'cash_drawer';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => Directionality(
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isArabic
                      ? 'إيداع رأس مال جديد: ${partner.name}'
                      : 'Deposit New Capital: ${partner.name}',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: Color(0xFF0D1B2A),
                  ),
                ),
                const Divider(),
                const SizedBox(height: 8),
                Text(
                  isArabic ? 'الإيداع في خزينة:' : 'Deposit Into Treasury:',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                _buildTreasuryChipsRow(
                  selectedKey: selectedTreasury,
                  onSelected: (k) => setSheetState(() => selectedTreasury = k),
                  isArabic: isArabic,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountController,
                  keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [_decimalFormatter],
                  style: const TextStyle(fontFamily: 'Cairo'),
                  decoration: InputDecoration(
                    labelText:
                    isArabic ? 'مبلغ الإيداع (ج.م)' : 'Deposit Amount (EGP)',
                    labelStyle: const TextStyle(fontFamily: 'Cairo'),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D1B2A),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () {
                    final double amount =
                        double.tryParse(amountController.text) ?? 0.0;
                    if (amount > 0) {
                      Navigator.pop(ctx);
                      _depositOrUpdateCapital(
                        partner,
                        amount,
                        selectedTreasury,
                      );
                    }
                  },
                  child: Text(
                    isArabic
                        ? 'تأكيد الإيداع وترحيله للخزينة'
                        : 'Confirm Deposit',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() => _disposeControllersSafely([amountController]));
  }

  void _showEditManagementPoolSheet(BuildContext context) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController poolController =
    TextEditingController(text: _currentManagementPool.toString());
    showModalBottomSheet<void>(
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'تعديل نسب الإدارة والتشغيل'
                          : 'Edit Management & Operations Pool',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: Color(0xFF0D1B2A),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.black),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const Divider(),
              const SizedBox(height: 8),
              Text(
                isArabic
                    ? 'حدد نسبة الإدارة والتشغيل الإجمالية المستقطعة من الربح التشغيلي:'
                    : 'Set the total management & operations share deducted from operating profit:',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  color: Colors.grey,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: poolController,
                keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [_decimalFormatter],
                style: const TextStyle(fontFamily: 'Cairo'),
                decoration: InputDecoration(
                  labelText: isArabic ? 'النسبة المئوية (%)' : 'Percentage (%)',
                  labelStyle: const TextStyle(fontFamily: 'Cairo'),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0D1B2A),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () {
                  setState(
                        () => _currentManagementPool =
                        double.tryParse(poolController.text) ??
                            _currentManagementPool,
                  );
                  Navigator.pop(ctx);
                  _triggerCubitCalculation();
                  _showSuccessMessage(
                    isArabic ? 'تم التحديث' : 'Updated successfully',
                  );
                },
                child: Text(
                  isArabic ? 'حفظ التعديل' : 'Save Changes',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() => _disposeControllersSafely([poolController]));
  }

  void _showEditManagementShareSheet(
      BuildContext context,
      PartnerModel partner,
      ) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController ratioController = TextEditingController(
      text: partner.managementRatio.toStringAsFixed(0),
    );
    showModalBottomSheet<void>(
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'تعديل نسبة الإدارة: ${partner.name}'
                          : 'Edit Management Share: ${partner.name}',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: Color(0xFF0D1B2A),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.black),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const Divider(),
              const SizedBox(height: 12),
              TextField(
                controller: ratioController,
                keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [_decimalFormatter],
                style: const TextStyle(fontFamily: 'Cairo'),
                decoration: InputDecoration(
                  labelText: isArabic ? 'النسبة المئوية (%)' : 'Percentage (%)',
                  hintText: isArabic
                      ? 'أدخل 0 إذا لم يكن يشارك في الإدارة'
                      : 'Enter 0 if not participating in management',
                  labelStyle: const TextStyle(fontFamily: 'Cairo'),
                  hintStyle: const TextStyle(fontFamily: 'Cairo'),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0D1B2A),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () {
                  final double newRatio =
                      double.tryParse(ratioController.text) ?? 0.0;

                  final double otherPartnersRatios = _firebasePartners
                      .where((p) => p.id != partner.id)
                      .fold<double>(0.0, (sum, p) => sum + p.managementRatio);

                  if (otherPartnersRatios + newRatio > _currentManagementPool) {
                    _showSuccessMessage(
                      isArabic
                          ? 'خطأ: مجموع نسب الشركاء سيتجاوز نسبة الإدارة المستقطعة ($_currentManagementPool%)'
                          : 'Error: Total partner shares exceed the management pool ($_currentManagementPool%)',
                      isError: true,
                    );
                    return;
                  }

                  Navigator.pop(ctx);
                  _updatePartnerManagementRatio(partner.id, newRatio);
                },
                child: Text(
                  isArabic ? 'حفظ النسبة الجديدة' : 'Save New Share',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() => _disposeControllersSafely([ratioController]));
  }

  void _showAddPartnerDialog(BuildContext context) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController nameController = TextEditingController();
    final TextEditingController capitalController = TextEditingController();
    final TextEditingController managementShareController =
    TextEditingController(text: '0');
    bool isManagementActive = true;
    String selectedTreasury = 'cash_drawer';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Directionality(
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
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          isArabic
                              ? 'إضافة شريك أو رأس مال جديد'
                              : 'Add Partner or New Capital',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                            color: Color(0xFF0D1B2A),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.black),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const Divider(),
                  const SizedBox(height: 8),
                  TextField(
                    controller: nameController,
                    style: const TextStyle(fontFamily: 'Cairo'),
                    decoration: InputDecoration(
                      labelText: isArabic ? 'اسم الشريك' : 'Partner Name',
                      labelStyle: const TextStyle(fontFamily: 'Cairo'),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: capitalController,
                    keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [_decimalFormatter],
                    style: const TextStyle(fontFamily: 'Cairo'),
                    decoration: InputDecoration(
                      labelText: isArabic
                          ? 'مبلغ رأس المال (ج.م)'
                          : 'Capital Amount (EGP)',
                      labelStyle: const TextStyle(fontFamily: 'Cairo'),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isArabic ? 'خزينة إيداع رأس المال:' : 'Deposit Treasury:',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _buildTreasuryChipsRow(
                    selectedKey: selectedTreasury,
                    onSelected: (k) =>
                        setSheetState(() => selectedTreasury = k),
                    isArabic: isArabic,
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      isArabic
                          ? 'يشارك في الإدارة والتشغيل؟'
                          : 'Participates in management & operations?',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    value: isManagementActive,
                    activeThumbColor: Colors.orange.shade700,
                    onChanged: (val) =>
                        setSheetState(() => isManagementActive = val),
                  ),
                  if (isManagementActive) ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: managementShareController,
                      keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [_decimalFormatter],
                      style: const TextStyle(fontFamily: 'Cairo'),
                      decoration: InputDecoration(
                        labelText: isArabic
                            ? 'نسبة الإدارة الخاصة (%)'
                            : 'Partner Management Share (%)',
                        hintText: isArabic
                            ? 'مثلاً أدخل 15 إذا كانت حصته 15%'
                            : 'e.g., enter 15 for a 15% share',
                        labelStyle: const TextStyle(fontFamily: 'Cairo'),
                        hintStyle: const TextStyle(fontFamily: 'Cairo'),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D1B2A),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      if (nameController.text.trim().isNotEmpty &&
                          capitalController.text.trim().isNotEmpty) {
                        final double cap =
                            double.tryParse(capitalController.text) ?? 0.0;
                        final double mngRatio = isManagementActive
                            ? (double.tryParse(
                          managementShareController.text,
                        ) ??
                            0.0)
                            : 0.0;

                        final double currentTotalRatios =
                        _firebasePartners.fold<double>(
                          0.0,
                              (sum, p) => sum + p.managementRatio,
                        );
                        if (currentTotalRatios + mngRatio >
                            _currentManagementPool) {
                          _showSuccessMessage(
                            isArabic
                                ? 'خطأ: مجموع نسب الشركاء سيتجاوز النسبة المستقطعة للإدارة ($_currentManagementPool%)'
                                : 'Error: Total partner shares exceed the management pool ($_currentManagementPool%)',
                            isError: true,
                          );
                          return;
                        }

                        Navigator.pop(ctx);
                        _addPartnerToFirebase(
                          nameController.text.trim(),
                          cap,
                          mngRatio,
                          selectedTreasury,
                        );
                      } else {
                        _showSuccessMessage(
                          isArabic
                              ? 'يرجى إدخال الاسم ورأس المال'
                              : 'Please enter partner name and capital amount',
                          isError: true,
                        );
                      }
                    },
                    child: Text(
                      isArabic ? 'حفظ في قاعدة البيانات' : 'Save to Database',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ).whenComplete(
          () => _disposeControllersSafely([
        nameController,
        capitalController,
        managementShareController,
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    const Color primaryNavy = Color(0xFF0D1B2A);
    const Color bgColor = Color(0xFFF5F7FA);
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';

    final bool isNegativeProfit = _fetchedNetOperatingProfit < 0;

    return BlocProvider<PartnersProfitCubit>.value(
      value: _profitCubit,
      child: Directionality(
        textDirection: context.appDirection,
        child: Scaffold(
          backgroundColor: bgColor,
          appBar: AppBar(
            backgroundColor: primaryNavy,
            centerTitle: true,
            title: Text(
              context.tr(
                'حسابات الشركاء ورأس المال',
                'Partners & Capital Accounts',
              ),
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            automaticallyImplyLeading: false,
            leading: !isArabic
                ? IconButton(
              icon: const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: Colors.white,
                size: 18,
              ),
              onPressed: () => Navigator.pop(context),
            )
                : const SizedBox.shrink(),
            actions: isArabic
                ? [
              IconButton(
                icon: const Icon(
                  Icons.arrow_forward_ios,
                  color: Colors.white,
                  size: 18,
                ),
                onPressed: () => Navigator.pop(context),
              ),
            ]
                : null,
            elevation: 0,
          ),
          body: _isLoadingData
              ? const Center(
            child: CircularProgressIndicator(color: Colors.orange),
          )
              : RefreshIndicator(
            color: Colors.orange,
            onRefresh: _fetchAllDataFromFirebase,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_needsMigration) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.blue.shade400,
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            context.tr(
                              'تنظيم قاعدة البيانات: اضغط بالأسفل لنقل الشركاء إلى (shareholders).',
                              'Database Organization: Tap below to migrate partners to (shareholders).',
                            ),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: primaryNavy,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 10),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue.shade800,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: _migrateAndCleanFirebaseStructure,
                            icon: const Icon(
                              Icons.cleaning_services_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                            label: Text(
                              context.tr(
                                'ترحيل وتنظيف الفايربيز تلقائياً الآن',
                                'Migrate & Clean Firestore Now',
                              ),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // كارت الملخص المالي (مخزون FIFO + توريد حسب الإعدادات)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: primaryNavy,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisAlignment:
                          MainAxisAlignment.spaceBetween,
                          children: [
                            const SizedBox(width: 32),
                            Flexible(
                              child: Text(
                                context.tr(
                                  'صافي الربح القابل للتوزيع (للفترة)',
                                  'Distributable Net Profit (Period)',
                                ),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                            CustomDateRangeFilter(
                              onFilterChanged: (start, end) {
                                setState(() {
                                  _filterStartDate = start;
                                  _filterEndDate = end;
                                });
                                _triggerCubitCalculation();
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${context.fmtNum(_fetchedNetOperatingProfit.toStringAsFixed(2))} $currency',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 30,
                            fontWeight: FontWeight.bold,
                            color: isNegativeProfit
                                ? Colors.redAccent
                                : Colors.orangeAccent,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),

                        // تفصيل مصدر الأرباح: المخزون vs التوريد
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    context.tr(
                                      'صافي ربح المخزون (FIFO):',
                                      'Stock Net Profit (FIFO):',
                                    ),
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.5,
                                      color: Colors.white70,
                                    ),
                                  ),
                                  Text(
                                    '${context.fmtNum(_periodStockNetProfit.toStringAsFixed(2))} $currency',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: _periodStockNetProfit >= 0
                                          ? Colors.greenAccent
                                          : Colors.redAccent,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      _shareOnDemandProfits
                                          ? (isArabic
                                          ? 'أرباح التوريد المدرجة (${context.fmtNum(_onDemandProfitSharePercent.toStringAsFixed(0))}% من ${context.fmtNum(_periodOnDemandRawProfit.toStringAsFixed(0))}):'
                                          : 'Included On-Demand (${_onDemandProfitSharePercent.toStringAsFixed(0)}%):')
                                          : context.tr(
                                        'أرباح التوريد (مستثناة بالإعدادات):',
                                        'On-Demand Profit (Excluded):',
                                      ),
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11.5,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${context.fmtNum(_periodIncludedOnDemandProfit.toStringAsFixed(2))} $currency',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: _shareOnDemandProfits
                                          ? Colors.cyanAccent
                                          : Colors.white54,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    context.tr(
                                      'صافي مبيعات / تكاليف المخزون:',
                                      'Stock Sales / Costs:',
                                    ),
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 10.5,
                                      color: Colors.white54,
                                    ),
                                  ),
                                  Text(
                                    '${context.fmtNum(_periodStockSales.toStringAsFixed(0))} / ${context.fmtNum(_periodStockExpenses.toStringAsFixed(0))}',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 10.5,
                                      color: Colors.white60,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const Divider(
                          color: Colors.white24,
                          height: 22,
                        ),
                        Row(
                          mainAxisAlignment:
                          MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                isArabic
                                    ? 'إجمالي رأس مال المتجر: ${context.fmtNum(_totalStoreCapital.toStringAsFixed(0))} $currency'
                                    : 'Total Store Capital: ${_totalStoreCapital.toStringAsFixed(0)} $currency',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  color: Colors.white70,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment:
                          MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                isArabic
                                    ? 'إجمالي المستقطع للإدارة: ${context.fmtNum(_currentManagementPool)}%'
                                    : 'Total Management Pool: $_currentManagementPool%',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.settings_outlined,
                                color: Colors.orangeAccent,
                                size: 22,
                              ),
                              onPressed: () =>
                                  _showEditManagementPoolSheet(context),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange.shade700,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 2,
                    ),
                    onPressed: () => _showAddPartnerDialog(context),
                    icon: const Icon(
                      Icons.add_circle_outline,
                      size: 20,
                      color: Colors.white,
                    ),
                    label: Text(
                      context.tr(
                        'إضافة شريك جديد / إيداع',
                        'Add New Partner / Deposit',
                      ),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),

                  Center(
                    child: Text(
                      context.tr(
                        'هيكل الشركاء وحقوق الملكية والجاري',
                        'Partners Equity & Current Accounts',
                      ),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16.5,
                        fontWeight: FontWeight.bold,
                        color: primaryNavy,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  BlocConsumer<PartnersProfitCubit, PartnersProfitState>(
                    listener: (context, state) {
                      if (state is PartnersProfitLoaded) {
                        setState(() {
                          _calculatedResultsMap = {
                            for (final r in state.calculatedResults)
                              r.partner.id: r,
                          };
                        });
                      }
                    },
                    builder: (context, state) {
                      if (state is PartnersProfitLoaded) {
                        _calculatedResultsMap = {
                          for (final r in state.calculatedResults)
                            r.partner.id: r,
                        };
                      }

                      if (_firebasePartners.isEmpty) {
                        return Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.grey.shade300,
                            ),
                          ),
                          child: Column(
                            children: [
                              const Icon(
                                Icons.handshake_outlined,
                                size: 48,
                                color: Colors.grey,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                context.tr(
                                  'لا توجد بيانات شركاء في قاعدة البيانات',
                                  'No partner records found in database',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.grey,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        );
                      }

                      return ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _firebasePartners.length,
                        itemBuilder: (context, index) {
                          final PartnerModel partner =
                          _firebasePartners[index];

                          final double ledgerCapital = _firebaseLedgers
                              .where(
                                (l) =>
                            l.accountId == partner.id &&
                                (l.transactionType ==
                                    'capital_deposit' ||
                                    l.transactionType ==
                                        'profit_capitalization' ||
                                    l.transactionType ==
                                        'capital_withdrawal'),
                          )
                              .fold<double>(
                            0.0,
                                (sum, l) => sum + (l.credit - l.debit),
                          );

                          final double capital = ledgerCapital > 0
                              ? ledgerCapital
                              : (_partnerDirectCapital[partner.id] ??
                              0.0);
                          final double ownershipPercentage =
                          _totalStoreCapital > 0
                              ? (capital / _totalStoreCapital) * 100
                              : 0.0;

                          final PartnerCalculationResult? result =
                          _calculatedResultsMap[partner.id];
                          final double managementProfit =
                              result?.managementProfit ?? 0.0;
                          final double capitalProfit =
                              result?.capitalProfit ?? 0.0;
                          final double grossPartnerProfit =
                              result?.totalProfit ?? 0.0;
                          final double personalGifts =
                              result?.personalGiftsDeduction ?? 0.0;
                          final double cashDrawings =
                              result?.cashDrawingsDeduction ?? 0.0;
                          final double netPayable =
                              result?.netPayableProfit ??
                                  grossPartnerProfit;

                          final bool hasManagement =
                              partner.managementRatio > 0;
                          final double displayMgmtShare =
                              partner.managementRatio;
                          final String? imagePath =
                          _firebaseImageUrls[partner.id];

                          return Container(
                            margin: const EdgeInsets.only(bottom: 16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: Colors.orange.shade600,
                                width: 1.8,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.orange
                                      .withValues(alpha: 0.06),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Column(
                                crossAxisAlignment:
                                CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      GestureDetector(
                                        onTap: () =>
                                            _pickPartnerImage(partner.id),
                                        child: Stack(
                                          alignment:
                                          AlignmentDirectional
                                              .bottomEnd,
                                          children: [
                                            CircleAvatar(
                                              radius: 24,
                                              backgroundColor:
                                              primaryNavy,
                                              backgroundImage:
                                              imagePath != null
                                                  ? NetworkImage(
                                                imagePath,
                                              )
                                                  : null,
                                              child: imagePath == null
                                                  ? const Icon(
                                                Icons.person,
                                                color: Colors.white,
                                                size: 22,
                                              )
                                                  : null,
                                            ),
                                            Container(
                                              padding:
                                              const EdgeInsets.all(2),
                                              decoration: BoxDecoration(
                                                color: Colors
                                                    .orange.shade700,
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                Icons.camera_alt,
                                                size: 10,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              partner.name,
                                              style: const TextStyle(
                                                fontFamily: 'Cairo',
                                                fontWeight:
                                                FontWeight.bold,
                                                fontSize: 17,
                                                color: primaryNavy,
                                              ),
                                            ),
                                            Text(
                                              isArabic
                                                  ? 'حصة الملكية: ${context.fmtNum(ownershipPercentage.toStringAsFixed(1))}%'
                                                  : 'Ownership Share: ${ownershipPercentage.toStringAsFixed(1)}%',
                                              style: TextStyle(
                                                fontFamily: 'Cairo',
                                                fontWeight:
                                                FontWeight.bold,
                                                fontSize: 12,
                                                color:
                                                Colors.blue.shade700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: context.tr(
                                          'إيداع رأس مال',
                                          'Deposit Capital',
                                        ),
                                        icon: Icon(
                                          Icons.add_card,
                                          color: Colors.blue.shade800,
                                          size: 20,
                                        ),
                                        onPressed: () =>
                                            _showDepositCapitalDialog(
                                              context,
                                              partner,
                                            ),
                                      ),
                                      IconButton(
                                        tooltip: context.tr(
                                          'حذف الشريك',
                                          'Delete Partner',
                                        ),
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          color: Colors.red,
                                          size: 20,
                                        ),
                                        onPressed: () =>
                                            _deletePartnerFromFirebase(
                                              partner.id,
                                            ),
                                      ),
                                    ],
                                  ),
                                  const Divider(height: 20),

                                  _buildPartnerLine(
                                    label: context.tr(
                                      '• إجمالي رأس المال المودع:',
                                      '• Total Deposited Capital:',
                                    ),
                                    value:
                                    '${context.fmtNum(capital.toStringAsFixed(0))} $currency',
                                    valueColor: primaryNavy,
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                isArabic
                                                    ? '• نسبة الإدارة (${hasManagement ? "${context.fmtNum(displayMgmtShare.toStringAsFixed(0))}%" : "لا يوجد"}):'
                                                    : '• Management (${hasManagement ? "${displayMgmtShare.toStringAsFixed(0)}%" : "None"}):',
                                                style: const TextStyle(
                                                  fontFamily: 'Cairo',
                                                  fontSize: 13,
                                                  color: Colors.black87,
                                                  fontWeight:
                                                  FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            IconButton(
                                              icon: Icon(
                                                Icons.edit,
                                                size: 14,
                                                color:
                                                Colors.grey.shade600,
                                              ),
                                              onPressed: () =>
                                                  _showEditManagementShareSheet(
                                                    context,
                                                    partner,
                                                  ),
                                              constraints:
                                              const BoxConstraints(),
                                              padding:
                                              const EdgeInsetsDirectional
                                                  .only(start: 4),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '${context.fmtNum(managementProfit.toStringAsFixed(2))} $currency',
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: Colors.orange.shade800,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  _buildPartnerLine(
                                    label: context.tr(
                                      '• أرباح رأس المال (للفترة):',
                                      '• Capital Profit (Period):',
                                    ),
                                    value:
                                    '${context.fmtNum(capitalProfit.toStringAsFixed(2))} $currency',
                                    valueColor: Colors.blueAccent,
                                  ),
                                  const SizedBox(height: 8),
                                  _buildPartnerLine(
                                    label: context.tr(
                                      '• إجمالي نصيب الشريك (قبل الجاري):',
                                      '• Gross Partner Share:',
                                    ),
                                    value:
                                    '${context.fmtNum(grossPartnerProfit.toStringAsFixed(2))} $currency',
                                    valueColor: Colors.teal.shade700,
                                  ),

                                  if (personalGifts > 0) ...[
                                    const SizedBox(height: 6),
                                    _buildPartnerLine(
                                      label: context.tr(
                                        '• هدايا شخصية من المخزون (جاري الشريك):',
                                        '• Personal Stock Gifts (Current Acct):',
                                      ),
                                      value:
                                      '- ${context.fmtNum(personalGifts.toStringAsFixed(2))} $currency',
                                      valueColor: Colors.red.shade700,
                                    ),
                                  ],
                                  if (cashDrawings > 0) ...[
                                    const SizedBox(height: 6),
                                    _buildPartnerLine(
                                      label: context.tr(
                                        '• مسحوبات أرباح نقدية (خلال الفترة):',
                                        '• Profit Cash Drawings (Period):',
                                      ),
                                      value:
                                      '- ${context.fmtNum(cashDrawings.toStringAsFixed(2))} $currency',
                                      valueColor: Colors.red.shade700,
                                    ),
                                  ],

                                  const Divider(height: 20),

                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: netPayable >= 0
                                          ? Colors.green.shade50
                                          : Colors.red.shade50,
                                      borderRadius:
                                      BorderRadius.circular(10),
                                      border: Border.all(
                                        color: netPayable >= 0
                                            ? Colors.green.shade300
                                            : Colors.red.shade300,
                                        width: 1.2,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            netPayable >= 0
                                                ? context.tr(
                                              'صافي المستحق للصرف (بعد الجاري):',
                                              'Net Payable Profit:',
                                            )
                                                : context.tr(
                                              'رصيد مدين على جاري الشريك:',
                                              'Partner Overdrawn Balance:',
                                            ),
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13.5,
                                              color: netPayable >= 0
                                                  ? Colors.green.shade800
                                                  : Colors.red.shade800,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          '${context.fmtNum(netPayable.abs().toStringAsFixed(2))} $currency',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontWeight: FontWeight.bold,
                                            fontSize: 17,
                                            color: netPayable >= 0
                                                ? Colors.green.shade800
                                                : Colors.red.shade800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.white,
                                            foregroundColor:
                                            Colors.red.shade700,
                                            elevation: 0,
                                            side: BorderSide(
                                              color: Colors.red.shade200,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                              BorderRadius.circular(
                                                8,
                                              ),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.money_off,
                                            size: 16,
                                          ),
                                          label: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              context.tr(
                                                'صرف / سحب',
                                                'Payout / Cash',
                                              ),
                                              style: const TextStyle(
                                                fontFamily: 'Cairo',
                                                fontWeight:
                                                FontWeight.bold,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                          onPressed: () =>
                                              _showWithdrawalSheet(
                                                context,
                                                partner,
                                                netPayable,
                                              ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.white,
                                            foregroundColor:
                                            Colors.green.shade700,
                                            elevation: 0,
                                            side: BorderSide(
                                              color:
                                              Colors.green.shade200,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                              BorderRadius.circular(
                                                8,
                                              ),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.add_chart,
                                            size: 16,
                                          ),
                                          label: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              context.tr(
                                                'رسملة الصافي',
                                                'Capitalize',
                                              ),
                                              style: const TextStyle(
                                                fontFamily: 'Cairo',
                                                fontWeight:
                                                FontWeight.bold,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                          onPressed: () =>
                                              _showCapitalizeProfitSheet(
                                                context,
                                                partner,
                                                netPayable,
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
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPartnerLine({
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 13,
              color: Colors.black87,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.bold,
            fontSize: 14,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}