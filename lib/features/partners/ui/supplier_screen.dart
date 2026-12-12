import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/localization/locale_cubit.dart';
import '../../on_demand/core/on_demand_ui.dart';
import '../../on_demand/data/models/on_demand_supplier_model.dart';
import '../../on_demand/logic/on_demand_cubit.dart';
import '../../on_demand/logic/on_demand_state.dart';
import '../../on_demand/ui/on_demand_suppliers_screen.dart';
import 'supplier_ledger_screen.dart';

enum _SupplierModeFilter { all, stock, onDemand, hybrid }

class _UnifiedSupplierRow {
  final String id;
  final String name;
  final String phone;
  final String pickupArea;
  final double stockBalance;
  final double onDemandPendingBalance;
  final double onDemandPayableBalance;
  final bool hasStock;
  final bool hasOnDemand;
  final String? stockDocId;
  final String? onDemandDocId;
  final OnDemandSupplierModel? onDemandModel;
  final Timestamp? createdAt;

  const _UnifiedSupplierRow({
    required this.id,
    required this.name,
    required this.phone,
    required this.pickupArea,
    required this.stockBalance,
    required this.onDemandPendingBalance,
    required this.onDemandPayableBalance,
    required this.hasStock,
    required this.hasOnDemand,
    this.stockDocId,
    this.onDemandDocId,
    this.onDemandModel,
    this.createdAt,
  });

  bool get isHybrid => hasStock && hasOnDemand;

  double get netCombinedBalance =>
      odRoundMoney(stockBalance - onDemandPayableBalance - onDemandPendingBalance);
}

class SupplierScreen extends StatefulWidget {
  const SupplierScreen({super.key});

  @override
  State<SupplierScreen> createState() => _SupplierScreenState();
}

class _SupplierScreenState extends State<SupplierScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static const String _suppliersCollection = 'suppliers';
  static const String _onDemandSuppliersCollection = 'on_demand_suppliers';

  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = Colors.orange.shade600;

  String _searchQuery = '';
  _SupplierModeFilter _modeFilter = _SupplierModeFilter.all;
  List<String> _selectedSupplierIds = [];

  @override
  void initState() {
    super.initState();
    _migrateRemainingSuppliersIfNeeded();
  }

  Future<void> _migrateRemainingSuppliersIfNeeded() async {
    try {
      final oldSuppliersSnap = await _firestore
          .collection('partners')
          .where('type', isEqualTo: 'supplier')
          .get();

      if (oldSuppliersSnap.docs.isNotEmpty) {
        WriteBatch batch = _firestore.batch();
        for (var doc in oldSuppliersSnap.docs) {
          DocumentReference newRef =
          _firestore.collection(_suppliersCollection).doc(doc.id);
          batch.set(newRef, doc.data(), SetOptions(merge: true));
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
    } catch (e) {
      debugPrint('Auto supplier migration check: $e');
    }
  }

  double _parseSafeBalance(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString()) ?? 0.0;
  }

  String _normalizePhone(String raw) {
    return raw
        .replaceAll(RegExp(r'[\u200E\u200F\u202A-\u202E\s\-\(\)+]'), '')
        .trim();
  }

  String _normalizeNameKey(String raw) {
    return raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  String _modeLabel(bool hasStock, bool hasOnDemand, bool isArabic) {
    if (hasStock && hasOnDemand) {
      return isArabic ? 'مخزون + توريد' : 'Stock + On-Demand';
    }
    if (hasStock) {
      return isArabic ? 'مخزون' : 'Stock';
    }
    return isArabic ? 'توريد بدون مخزون' : 'On-Demand Only';
  }

  Color _modeColor(bool hasStock, bool hasOnDemand) {
    if (hasStock && hasOnDemand) return const Color(0xFF7C3AED);
    if (hasStock) return Colors.blue.shade700;
    return const Color(0xFFFF8C24);
  }

  List<_UnifiedSupplierRow> _mergeSuppliers({
    required List<QueryDocumentSnapshot> stockDocs,
    required List<QueryDocumentSnapshot> odDocs,
  }) {
    final Map<String, Map<String, dynamic>> stockById = {};
    for (final d in stockDocs) {
      stockById[d.id] = Map<String, dynamic>.from(
        (d.data() as Map?) ?? const {},
      );
    }

    final Map<String, OnDemandSupplierModel> odById = {};
    for (final d in odDocs) {
      try {
        final raw = Map<String, dynamic>.from((d.data() as Map?) ?? const {});
        final model = OnDemandSupplierModel.fromJson(raw, d.id);        if (!model.isArchived) {
          odById[d.id] = model;
        }
      } catch (_) {}
    }

    final Set<String> matchedStockIds = {};
    final Set<String> matchedOdIds = {};
    final List<_UnifiedSupplierRow> rows = [];

    // 1. ربط سجلات التوريد بسجلات المخزون المرتبطة صراحة أو بالهاتف/الاسم
    for (final od in odById.values) {
      String? matchedStockId;
      if (od.linkedPartnerId.trim().isNotEmpty &&
          stockById.containsKey(od.linkedPartnerId.trim())) {
        matchedStockId = od.linkedPartnerId.trim();
      } else {
        final odPhone = _normalizePhone(od.phone.isNotEmpty ? od.phone : od.whatsappNumber);
        final odName = _normalizeNameKey(od.name);
        for (final entry in stockById.entries) {
          if (matchedStockIds.contains(entry.key)) continue;
          final stPhone = _normalizePhone((entry.value['phone'] ?? '').toString());
          final stName = _normalizeNameKey((entry.value['name'] ?? '').toString());
          final bool phoneMatch =
              odPhone.length >= 7 && stPhone.length >= 7 && odPhone == stPhone;
          final bool nameMatch = odName.length >= 3 && stName == odName;
          if (phoneMatch || nameMatch) {
            matchedStockId = entry.key;
            break;
          }
        }
      }

      if (matchedStockId != null) {
        matchedStockIds.add(matchedStockId);
        matchedOdIds.add(od.id);
        final stData = stockById[matchedStockId]!;
        final stName = (stData['name'] ?? '').toString().trim();
        final stPhone = (stData['phone'] ?? '').toString().trim();
        rows.add(
          _UnifiedSupplierRow(
            id: 'hybrid_${matchedStockId}_${od.id}',
            name: stName.isNotEmpty ? stName : od.name,
            phone: stPhone.isNotEmpty ? stPhone : od.phone,
            pickupArea: od.pickupArea,
            stockBalance: _parseSafeBalance(stData['balance']),
            onDemandPendingBalance: od.pendingBalance,
            onDemandPayableBalance: od.payableBalance,
            hasStock: true,
            hasOnDemand: true,
            stockDocId: matchedStockId,
            onDemandDocId: od.id,
            onDemandModel: od,
            createdAt: stData['createdAt'] as Timestamp?,
          ),
        );
      }
    }

    // 2. إضافة موردي المخزون المستقلين
    for (final entry in stockById.entries) {
      if (matchedStockIds.contains(entry.key)) continue;
      final stData = entry.value;
      final name = (stData['name'] ?? '').toString().trim();
      rows.add(
        _UnifiedSupplierRow(
          id: entry.key,
          name: name,
          phone: (stData['phone'] ?? '').toString().trim(),
          pickupArea: (stData['pickupArea'] ?? '').toString().trim(),
          stockBalance: _parseSafeBalance(stData['balance']),
          onDemandPendingBalance: 0.0,
          onDemandPayableBalance: 0.0,
          hasStock: true,
          hasOnDemand: false,
          stockDocId: entry.key,
          createdAt: stData['createdAt'] as Timestamp?,
        ),
      );
    }

    // 3. إضافة موردي التوريد بدون مخزون المستقلين
    for (final od in odById.values) {
      if (matchedOdIds.contains(od.id)) continue;
      rows.add(
        _UnifiedSupplierRow(
          id: od.id,
          name: od.name,
          phone: od.phone.isNotEmpty ? od.phone : od.whatsappNumber,
          pickupArea: od.pickupArea,
          stockBalance: 0.0,
          onDemandPendingBalance: od.pendingBalance,
          onDemandPayableBalance: od.payableBalance,
          hasStock: false,
          hasOnDemand: true,
          onDemandDocId: od.id,
          onDemandModel: od,
        ),
      );
    }

    return rows;
  }

  /// تفعيل مسار المخزون لمورد توريد بدون مخزون (ليصبح مختلطاً مخزون + توريد)
  Future<void> _enableStockTrackForOnDemandSupplier(
      _UnifiedSupplierRow row,
      ) async {
    final bool isArabic = context.isArabicRead;
    if (row.onDemandDocId == null) return;
    try {
      final docRef = _firestore.collection(_suppliersCollection).doc();
      await _firestore.runTransaction((tx) async {
        tx.set(docRef, {
          'id': docRef.id,
          'name': row.name,
          'phone': row.phone,
          'pickupArea': row.pickupArea,
          'type': 'supplier',
          'supplierMode': 'hybrid',
          'linkedOnDemandSupplierId': row.onDemandDocId,
          'balance': 0.0,
          'createdAt': FieldValue.serverTimestamp(),
        });
        tx.update(
          _firestore
              .collection(_onDemandSuppliersCollection)
              .doc(row.onDemandDocId!),
          {
            'linkedPartnerId': docRef.id,
            'updatedAt': FieldValue.serverTimestamp(),
          },
        );
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'تم تفعيل مسار المخزون للمورد «${row.name}» — أصبح يعمل (مخزون + توريد)'
                : 'Stock track enabled for ${row.name} (Stock + On-Demand)',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic ? 'تعذر تفعيل مسار المخزون: $e' : 'Failed: $e',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  /// تفعيل مسار التوريد لمورد مخزون (ليصبح مختلطاً مخزون + توريد)
  Future<void> _enableOnDemandTrackForStockSupplier(
      _UnifiedSupplierRow row,
      ) async {
    final bool isArabic = context.isArabicRead;
    if (row.stockDocId == null) return;
    try {
      final odRef = _firestore.collection(_onDemandSuppliersCollection).doc();
      final now = DateTime.now();
      final model = OnDemandSupplierModel(
        id: odRef.id,
        name: row.name,
        phone: row.phone,
        whatsappNumber: row.phone,
        pickupArea: row.pickupArea,
        linkedPartnerId: row.stockDocId!,
        createdAt: now,
        updatedAt: now,
      );
      await _firestore.runTransaction((tx) async {
        tx.set(odRef, model.toJson());
        tx.update(
          _firestore.collection(_suppliersCollection).doc(row.stockDocId!),
          {
            'supplierMode': 'hybrid',
            'linkedOnDemandSupplierId': odRef.id,
            'updatedAt': FieldValue.serverTimestamp(),
          },
        );
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'تم تفعيل مسار التوريد للمورد «${row.name}» — أصبح يعمل (مخزون + توريد)'
                : 'On-Demand track enabled for ${row.name} (Stock + On-Demand)',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic ? 'تعذر تفعيل مسار التوريد: $e' : 'Failed: $e',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  /// نافذة إضافة مورد جديد وتحديد نوع تعامله عبر Modal (بدون Dropdowns)
  void _showAddSupplierModal(BuildContext context) {
    final bool isArabic = context.isArabicRead;
    final TextEditingController nameController = TextEditingController();
    final TextEditingController phoneController = TextEditingController();
    final TextEditingController areaController = TextEditingController();

    String selectedMode = 'stock'; // 'stock' | 'on_demand' | 'hybrid'
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext modalContext) {
        return StatefulBuilder(
          builder: (BuildContext sheetContext, StateSetter setModalState) {
            Widget modeOptionTile({
              required String value,
              required String title,
              required String subtitle,
              required IconData icon,
            }) {
              final bool active = selectedMode == value;
              return InkWell(
                onTap: () => setModalState(() => selectedMode = value),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: active
                        ? brandOrange.withValues(alpha: 0.12)
                        : Colors.grey.shade50,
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: primaryNavy,
                              ),
                            ),
                            Text(
                              subtitle,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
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
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 20,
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
                        isArabic ? 'إضافة مورد موحّد' : 'Add Unified Supplier',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                          color: primaryNavy,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 18),
                      TextField(
                        controller: nameController,
                        style: const TextStyle(fontFamily: 'Cairo'),
                        decoration: InputDecoration(
                          labelText: isArabic ? 'اسم المورد *' : 'Supplier Name *',
                          labelStyle: TextStyle(
                            fontFamily: 'Cairo',
                            color: Colors.grey.shade600,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Colors.grey.shade300),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: brandOrange, width: 2),
                          ),
                          prefixIcon: Icon(Icons.storefront, color: brandOrange),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: phoneController,
                        keyboardType: TextInputType.phone,
                        style: const TextStyle(fontFamily: 'Cairo'),
                        decoration: InputDecoration(
                          labelText: isArabic
                              ? 'رقم الهاتف (اختياري)'
                              : 'Phone Number (Optional)',
                          labelStyle: TextStyle(
                            fontFamily: 'Cairo',
                            color: Colors.grey.shade600,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Colors.grey.shade300),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: brandOrange, width: 2),
                          ),
                          prefixIcon:
                          Icon(Icons.phone_android, color: brandOrange),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: areaController,
                        style: const TextStyle(fontFamily: 'Cairo'),
                        decoration: InputDecoration(
                          labelText: isArabic
                              ? 'منطقة الاستلام / العنوان (اختياري)'
                              : 'Pickup Area (Optional)',
                          labelStyle: TextStyle(
                            fontFamily: 'Cairo',
                            color: Colors.grey.shade600,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Colors.grey.shade300),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: brandOrange, width: 2),
                          ),
                          prefixIcon: Icon(
                            Icons.location_on_outlined,
                            color: brandOrange,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        isArabic ? 'نوع تعامل المورد:' : 'Supplier Track:',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                          color: primaryNavy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      modeOptionTile(
                        value: 'stock',
                        title: isArabic ? 'مخزون' : 'Stock',
                        subtitle: isArabic
                            ? 'توريد بضاعة بفواتير للمخزون والـ FIFO'
                            : 'Inventory purchase invoices & FIFO',
                        icon: Icons.inventory_2_rounded,
                      ),
                      modeOptionTile(
                        value: 'on_demand',
                        title: isArabic
                            ? 'توريد بدون مخزون'
                            : 'On-Demand Only',
                        subtitle: isArabic
                            ? 'كتالوجات وطلبات توريد بدون تخزين مسبق'
                            : 'Catalog & on-demand fulfillment',
                        icon: Icons.local_shipping_rounded,
                      ),
                      modeOptionTile(
                        value: 'hybrid',
                        title: isArabic
                            ? 'مخزون + توريد (مختلط)'
                            : 'Stock + On-Demand (Hybrid)',
                        subtitle: isArabic
                            ? 'يعمل في الفواتير والتوريد بكشف حساب موحّد'
                            : 'Both stock invoices & on-demand orders',
                        icon: Icons.hub_rounded,
                      ),
                      const SizedBox(height: 18),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          backgroundColor: brandOrange,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                        onPressed: isSaving
                            ? null
                            : () async {
                          final name = nameController.text.trim();
                          if (name.isEmpty) return;
                          setModalState(() => isSaving = true);

                          try {
                            final phone = phoneController.text.trim();
                            final area = areaController.text.trim();
                            final now = DateTime.now();

                            final bool needStock =
                                selectedMode == 'stock' ||
                                    selectedMode == 'hybrid';
                            final bool needOd =
                                selectedMode == 'on_demand' ||
                                    selectedMode == 'hybrid';

                            final stockRef = needStock
                                ? _firestore
                                .collection(_suppliersCollection)
                                .doc()
                                : null;
                            final odRef = needOd
                                ? _firestore
                                .collection(_onDemandSuppliersCollection)
                                .doc()
                                : null;

                            final batch = _firestore.batch();
                            if (stockRef != null) {
                              batch.set(stockRef, {
                                'id': stockRef.id,
                                'name': name,
                                'phone': phone,
                                'pickupArea': area,
                                'type': 'supplier',
                                'supplierMode': selectedMode,
                                if (odRef != null)
                                  'linkedOnDemandSupplierId': odRef.id,
                                'balance': 0.0,
                                'createdAt':
                                FieldValue.serverTimestamp(),
                              });
                            }
                            if (odRef != null) {
                              final odModel = OnDemandSupplierModel(
                                id: odRef.id,
                                name: name,
                                phone: phone,
                                whatsappNumber: phone,
                                pickupArea: area,
                                linkedPartnerId: stockRef?.id ?? '',
                                createdAt: now,
                                updatedAt: now,
                              );
                              batch.set(odRef, odModel.toJson());
                            }
                            await batch.commit();

                            if (modalContext.mounted) {
                              Navigator.pop(modalContext);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(this.context)
                                  .showSnackBar(
                                SnackBar(
                                  content: Text(
                                    isArabic
                                        ? 'تم حفظ المورد بنجاح في المركز الموحّد'
                                        : 'Supplier saved in unified hub',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                    ),
                                  ),
                                  backgroundColor: Colors.green,
                                ),
                              );
                            }
                          } catch (e) {
                            if (sheetContext.mounted) {
                              setModalState(() => isSaving = false);
                            }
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
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showFilterModal(List<_UnifiedSupplierRow> allSuppliers) {
    final bool isArabic = context.isArabicRead;
    List<String> tempSelected = List.from(_selectedSupplierIds);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext modalContext) {
        return StatefulBuilder(
          builder: (BuildContext sheetContext, StateSetter setModalState) {
            return Directionality(
              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: Container(
                height: MediaQuery.of(sheetContext).size.height * 0.7,
                padding: const EdgeInsets.only(
                  top: 16,
                  left: 20,
                  right: 20,
                  bottom: 20,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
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
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            isArabic
                                ? 'تصفية حسب المورد'
                                : 'Filter by Supplier',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Cairo',
                              color: primaryNavy,
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (tempSelected.isNotEmpty)
                              TextButton(
                                onPressed: () =>
                                    setModalState(() => tempSelected.clear()),
                                child: Text(
                                  isArabic ? 'إلغاء التحديد' : 'Clear',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    color: Colors.red.shade700,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            const SizedBox(width: 8),
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border:
                                Border.all(color: Colors.black, width: 1.5),
                              ),
                              child: IconButton(
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: Colors.black,
                                  size: 16,
                                ),
                                onPressed: () => Navigator.pop(modalContext),
                                padding: EdgeInsets.zero,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    Expanded(
                      child: ListView.builder(
                        itemCount: allSuppliers.length,
                        itemBuilder: (context, index) {
                          final item = allSuppliers[index];
                          final String name = item.name.isEmpty
                              ? (isArabic ? 'بدون اسم' : 'No Name')
                              : item.name;
                          final bool isSelected =
                          tempSelected.contains(item.id);

                          return CheckboxListTile(
                            title: Text(
                              name,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              _modeLabel(
                                item.hasStock,
                                item.hasOnDemand,
                                isArabic,
                              ),
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                color: Colors.grey.shade600,
                              ),
                            ),
                            value: isSelected,
                            activeColor: brandOrange,
                            checkboxShape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                            onChanged: (bool? value) {
                              setModalState(() {
                                if (value == true) {
                                  tempSelected.add(item.id);
                                } else {
                                  tempSelected.remove(item.id);
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: brandOrange,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                        onPressed: () {
                          setState(() {
                            _selectedSupplierIds = List.from(tempSelected);
                          });
                          Navigator.pop(modalContext);
                        },
                        child: Text(
                          isArabic ? 'تطبيق الفلتر' : 'Apply Filter',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: Colors.white,
                          ),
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

  Widget _modeChip({
    required _SupplierModeFilter mode,
    required String label,
  }) {
    final bool selected = _modeFilter == mode;
    return InkWell(
      onTap: () => setState(() => _modeFilter = mode),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? brandOrange : Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? brandOrange : Colors.white24,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11.5,
            fontWeight: FontWeight.bold,
            color: selected ? primaryNavy : Colors.white,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final String shortCurrency = isArabic ? 'ج' : 'EGP';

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
          actions: [
            IconButton(
              tooltip: isArabic
                  ? 'إعدادات التوريد والربط'
                  : 'On-Demand & Sync Config',
              icon: const Icon(
                Icons.tune_rounded,
                size: 21,
                color: Color(0xFFFFD166),
              ),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => BlocProvider<OnDemandCubit>(
                    create: (_) => OnDemandCubit()..startWatching(),
                    child: const OnDemandSuppliersScreen(),
                  ),
                ),
              ),
            ),
            if (isArabic) ...[
              IconButton(
                icon: const Icon(
                  Icons.arrow_forward_ios,
                  size: 20,
                  color: Colors.white,
                ),
                onPressed: () => Navigator.pop(context),
              ),
              const SizedBox(width: 8),
            ],
          ],
          title: Text(
            context.tr(
              'الموردين وكشوف الحسابات',
              'Unified Suppliers & Ledgers',
            ),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              fontSize: 17.5,
              color: Colors.white,
            ),
          ),
          centerTitle: true,
          backgroundColor: primaryNavy,
          elevation: 0,
        ),
        body: StreamBuilder<QuerySnapshot>(
          stream: _firestore.collection(_suppliersCollection).snapshots(),
          builder: (context, stockSnap) {
            return StreamBuilder<QuerySnapshot>(
              stream:
              _firestore.collection(_onDemandSuppliersCollection).snapshots(),
              builder: (context, odSnap) {
                final allUnified = _mergeSuppliers(
                  stockDocs: stockSnap.data?.docs ?? const [],
                  odDocs: odSnap.data?.docs ?? const [],
                );
                final bool hasFilter = _selectedSupplierIds.isNotEmpty;

                return Column(
                  children: [
                    Container(
                      color: primaryNavy,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  onChanged: (val) => setState(
                                        () => _searchQuery = val.toLowerCase(),
                                  ),
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 14,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: context.tr(
                                      'ابحث باسم المورد أو الهاتف أو المنطقة...',
                                      'Search supplier, phone, or area...',
                                    ),
                                    prefixIcon: const Icon(
                                      Icons.search,
                                      color: Colors.grey,
                                    ),
                                    filled: true,
                                    fillColor: Colors.white,
                                    contentPadding: const EdgeInsets.symmetric(
                                      vertical: 0,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              if (hasFilter) ...[
                                InkWell(
                                  onTap: () => setState(
                                        () => _selectedSupplierIds.clear(),
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    height: 48,
                                    width: 48,
                                    decoration: BoxDecoration(
                                      color: Colors.red.shade50,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: Colors.red.shade200,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.close_rounded,
                                      color: Colors.red.shade700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              InkWell(
                                onTap: () {
                                  if (allUnified.isNotEmpty) {
                                    _showFilterModal(allUnified);
                                  }
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  height: 48,
                                  width: 48,
                                  decoration: BoxDecoration(
                                    color: hasFilter
                                        ? brandOrange
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      const Icon(
                                        Icons.filter_list_rounded,
                                        color: Colors.white,
                                      ),
                                      if (hasFilter)
                                        Positioned(
                                          top: 8,
                                          right: 8,
                                          child: Container(
                                            padding: const EdgeInsets.all(2),
                                            decoration: const BoxDecoration(
                                              color: Colors.white,
                                              shape: BoxShape.circle,
                                            ),
                                            child: Text(
                                              context.fmtNum(
                                                _selectedSupplierIds.length,
                                              ),
                                              style: TextStyle(
                                                fontSize: 8,
                                                fontWeight: FontWeight.bold,
                                                color: brandOrange,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _modeChip(
                                  mode: _SupplierModeFilter.all,
                                  label: isArabic ? 'الكل' : 'All',
                                ),
                                const SizedBox(width: 6),
                                _modeChip(
                                  mode: _SupplierModeFilter.stock,
                                  label: isArabic ? 'مخزون' : 'Stock',
                                ),
                                const SizedBox(width: 6),
                                _modeChip(
                                  mode: _SupplierModeFilter.onDemand,
                                  label: isArabic
                                      ? 'توريد بدون مخزون'
                                      : 'On-Demand',
                                ),
                                const SizedBox(width: 6),
                                _modeChip(
                                  mode: _SupplierModeFilter.hybrid,
                                  label: isArabic
                                      ? 'مخزون + توريد'
                                      : 'Hybrid',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: (stockSnap.connectionState ==
                          ConnectionState.waiting &&
                          odSnap.connectionState ==
                              ConnectionState.waiting)
                          ? Center(
                        child: CircularProgressIndicator(
                          color: brandOrange,
                        ),
                      )
                          : _buildFilteredList(
                        context,
                        allUnified,
                        isArabic,
                        shortCurrency,
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _showAddSupplierModal(context),
          backgroundColor: brandOrange,
          elevation: 2,
          icon: const Icon(Icons.add, color: Colors.white, size: 20),
          label: Text(
            context.tr('إضافة مورد', 'Add Supplier'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: Colors.white,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilteredList(
      BuildContext context,
      List<_UnifiedSupplierRow> source,
      bool isArabic,
      String shortCurrency,
      ) {
    var list = source.where((item) {
      if (_selectedSupplierIds.isNotEmpty &&
          !_selectedSupplierIds.contains(item.id)) {
        return false;
      }
      if (_modeFilter == _SupplierModeFilter.stock && !item.hasStock) {
        return false;
      }
      if (_modeFilter == _SupplierModeFilter.onDemand && !item.hasOnDemand) {
        return false;
      }
      if (_modeFilter == _SupplierModeFilter.hybrid && !item.isHybrid) {
        return false;
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim();
        final matchName = item.name.toLowerCase().contains(q);
        final matchPhone = item.phone.toLowerCase().contains(q);
        final matchArea = item.pickupArea.toLowerCase().contains(q);
        return matchName || matchPhone || matchArea;
      }
      return true;
    }).toList();

    list.sort((a, b) {
      final timeA = a.createdAt;
      final timeB = b.createdAt;
      if (timeA == null && timeB == null) return a.name.compareTo(b.name);
      if (timeA == null) return 1;
      if (timeB == null) return -1;
      return timeB.compareTo(timeA);
    });

    if (list.isEmpty) {
      return Center(
        child: Text(
          context.tr(
            'لا يوجد موردون مطابقون للبحث أو التصفية.',
            'No suppliers match your search or filter.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'Cairo', color: Colors.grey.shade600),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
      itemCount: list.length,
      itemBuilder: (context, index) {
        final item = list[index];
        final String displayName = item.name.isEmpty
            ? context.tr('بدون اسم', 'No Name')
            : item.name;
        final Color badgeColor = _modeColor(item.hasStock, item.hasOnDemand);
        final String badgeText =
        _modeLabel(item.hasStock, item.hasOnDemand, isArabic);

        final double odTotal =
        odRoundMoney(item.onDemandPayableBalance + item.onDemandPendingBalance);
        final String primaryBalanceStr = item.hasStock
            ? item.stockBalance.abs().toStringAsFixed(2)
            : odTotal.abs().toStringAsFixed(2);

        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: item.isHybrid
                  ? const Color(0xFF7C3AED).withValues(alpha: 0.4)
                  : Colors.grey.shade300,
              width: item.isHybrid ? 1.3 : 1,
            ),
          ),
          child: InkWell(
            onTap: () {
              final ledgerPartnerId = item.stockDocId ?? item.onDemandDocId ?? '';
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PartnerLedgerScreen(
                    partnerId: ledgerPartnerId,
                    partnerName: displayName,
                    partnerType: 'supplier',
                    currentBalance: item.stockBalance,
                    stockSupplierId: item.stockDocId,
                    onDemandSupplierId: item.onDemandDocId,
                  ),
                ),
              );
            },
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          item.isHybrid
                              ? Icons.hub_rounded
                              : Icons.storefront_rounded,
                          color: badgeColor,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontFamily: 'Cairo',
                                fontSize: 14.5,
                                color: primaryNavy,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: badgeColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: badgeColor.withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Text(
                                    badgeText,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontFamily: 'Cairo',
                                      color: badgeColor,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                if (item.phone.isNotEmpty)
                                  Text(
                                    item.phone,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: primaryNavy,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: brandOrange, width: 1.2),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              item.hasStock
                                  ? context.tr('رصيد المخزون', 'Stock Bal')
                                  : context.tr('حساب التوريد', 'OD Bal'),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 9,
                                color: Colors.white70,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${context.fmtNum(primaryBalanceStr)} $shortCurrency',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                color: brandOrange,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (item.isHybrid) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F3FF),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        isArabic
                            ? 'مخزون: ${context.fmtNum(item.stockBalance.toStringAsFixed(0))} $shortCurrency • توريد مستحق: ${context.fmtNum(item.onDemandPayableBalance.toStringAsFixed(0))} $shortCurrency • معلق: ${context.fmtNum(item.onDemandPendingBalance.toStringAsFixed(0))} $shortCurrency'
                            : 'Stock: ${item.stockBalance.toStringAsFixed(0)} • OD Payable: ${item.onDemandPayableBalance.toStringAsFixed(0)} • Pending: ${item.onDemandPendingBalance.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 10.8,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF5B21B6),
                        ),
                      ),
                    ),
                  ] else if (item.hasOnDemand && !item.hasStock) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: () =>
                            _enableStockTrackForOnDemandSupplier(item),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.add_circle_outline, size: 15),
                        label: Text(
                          isArabic
                              ? 'تفعيل مسار المخزون أيضاً (يصبح مخزون + توريد)'
                              : 'Also enable Stock track (Hybrid)',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ] else if (item.hasStock && !item.hasOnDemand) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: () =>
                            _enableOnDemandTrackForStockSupplier(item),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.add_circle_outline, size: 15),
                        label: Text(
                          isArabic
                              ? 'تفعيل مسار التوريد أيضاً (يصبح مخزون + توريد)'
                              : 'Also enable On-Demand track (Hybrid)',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}