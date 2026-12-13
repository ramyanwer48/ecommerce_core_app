import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ecommerce_core_app/core/localization/locale_cubit.dart';

typedef IssueJsonMap = Map<String, dynamic>;
typedef IssueDynamicList = List<dynamic>;

class InternalStockIssueSheet extends StatefulWidget {
  const InternalStockIssueSheet({super.key});

  /// فتح نافذة الصرف الداخلي والهدايا والعينات كـ Modal
  static Future<bool> show(BuildContext context) async {
    final bool? result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const InternalStockIssueSheet(),
    );
    return result == true;
  }

  @override
  State<InternalStockIssueSheet> createState() =>
      _InternalStockIssueSheetState();
}

class _InternalStockIssueSheetState extends State<InternalStockIssueSheet> {
  static const String _issueTypeMarketing = 'marketing_gift';
  static const String _issueTypePartnerPersonal = 'partner_personal';
  static const String _shareholdersCollection = 'shareholders';

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  final Color primaryNavy = const Color(0xFF0D1B2A);
  final Color brandOrange = const Color(0xFFFF8C24);
  final Color successGreen = const Color(0xFF10B981);

  final TextEditingController _quantityController =
  TextEditingController(text: '1');
  final TextEditingController _recipientController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();

  String _issueType = _issueTypeMarketing;
  IssueJsonMap? _selectedProduct;
  IssueJsonMap? _selectedPartner;
  bool _isSubmitting = false;
  String? _inlineError;

  @override
  void dispose() {
    _quantityController.dispose();
    _recipientController.dispose();
    _noteController.dispose();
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

  String _formatCleanMoney(double value) {
    final double rounded = _roundMoney(value);
    if (rounded == rounded.toInt()) {
      return rounded.toInt().toString();
    }
    return rounded.toStringAsFixed(2);
  }

  /// تقدير تكلفة الـ FIFO للكمية المختارة للعرض اللحظي قبل الاعتماد
  double _estimateFifoCost(IssueJsonMap product, int requestedQty) {
    if (requestedQty <= 0) return 0.0;
    final Object? rawBatches = product['batches'];
    if (rawBatches is! List || rawBatches.isEmpty) {
      return _roundMoney(_toDouble(product['costPrice']) * requestedQty);
    }

    final List<IssueJsonMap> batches = [];
    for (final entry in rawBatches) {
      if (entry is Map) {
        final IssueJsonMap map = IssueJsonMap.from(entry);
        if (_toInt(map['quantity']) > 0) {
          batches.add(map);
        }
      }
    }

    if (batches.isEmpty) {
      return _roundMoney(_toDouble(product['costPrice']) * requestedQty);
    }

    batches.sort((a, b) {
      final Timestamp tA = a['dateAdded'] is Timestamp
          ? a['dateAdded'] as Timestamp
          : Timestamp.now();
      final Timestamp tB = b['dateAdded'] is Timestamp
          ? b['dateAdded'] as Timestamp
          : Timestamp.now();
      return tA.compareTo(tB);
    });

    int remaining = requestedQty;
    double totalCost = 0.0;
    for (final batch in batches) {
      if (remaining <= 0) break;
      final int qty = _toInt(batch['quantity']);
      final double cost = _toDouble(batch['costPrice']);
      final int take = qty >= remaining ? remaining : qty;
      totalCost = _roundMoney(totalCost + (take * cost));
      remaining -= take;
    }

    if (remaining > 0) {
      totalCost = _roundMoney(
        totalCost + (remaining * _toDouble(product['costPrice'])),
      );
    }
    return totalCost;
  }

  /// Modal لاختيار المنتج من المخزون (بدون Dropdown)
  Future<void> _openProductPickerModal() async {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    FocusManager.instance.primaryFocus?.unfocus();
    String search = '';

    final IssueJsonMap? picked = await showModalBottomSheet<IssueJsonMap>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Container(
              height: MediaQuery.of(ctx).size.height * 0.78,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isArabic
                        ? 'اختر المنتج للصرف الداخلي'
                        : 'Select Stock Product to Issue',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: primaryNavy,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    onChanged: (val) =>
                        setSheetState(() => search = val.toLowerCase()),
                    decoration: InputDecoration(
                      hintText: isArabic
                          ? 'ابحث باسم المنتج أو الباركود...'
                          : 'Search product name or barcode...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: const Color(0xFFF4F7FB),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: _firestore.collection('products').snapshots(),
                      builder: (context, snapshot) {
                        if (!snapshot.hasData) {
                          return Center(
                            child: CircularProgressIndicator(color: brandOrange),
                          );
                        }

                        final List<IssueJsonMap> availableProducts = [];
                        for (final doc in snapshot.data!.docs) {
                          final Object? raw = doc.data();
                          if (raw is! Map) continue;
                          final IssueJsonMap data = IssueJsonMap.from(raw);
                          data['id'] = doc.id;
                          if (_toInt(data['stockQuantity']) <= 0) continue;

                          if (search.isNotEmpty) {
                            final String name =
                            (data['name'] ?? '').toString().toLowerCase();
                            final String barcode = (data['barcode'] ?? '')
                                .toString()
                                .toLowerCase();
                            if (!name.contains(search) &&
                                !barcode.contains(search)) {
                              continue;
                            }
                          }
                          availableProducts.add(data);
                        }

                        if (availableProducts.isEmpty) {
                          return Center(
                            child: Text(
                              isArabic
                                  ? 'لا توجد منتجات متاحة في المخزون'
                                  : 'No available stock products',
                              style: const TextStyle(fontFamily: 'Cairo'),
                            ),
                          );
                        }

                        return ListView.separated(
                          itemCount: availableProducts.length,
                          separatorBuilder: (_, _) =>
                          const Divider(height: 1, color: Color(0xFFEEEEEE)),
                          itemBuilder: (_, index) {
                            final IssueJsonMap product =
                            availableProducts[index];
                            final int stock = _toInt(product['stockQuantity']);
                            final double fifoUnit =
                            _estimateFifoCost(product, 1);

                            return ListTile(
                              leading: CircleAvatar(
                                backgroundColor:
                                brandOrange.withValues(alpha: 0.12),
                                child: Icon(
                                  Icons.inventory_2_outlined,
                                  color: brandOrange,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                (product['name'] ?? '').toString(),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                ),
                              ),
                              subtitle: Text(
                                isArabic
                                    ? 'المتاح: ${context.fmtNum(stock)} • تكلفة FIFO: ${context.fmtNum(_formatCleanMoney(fifoUnit))} $currency'
                                    : 'Stock: $stock • FIFO Cost: ${_formatCleanMoney(fifoUnit)} $currency',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.5,
                                ),
                              ),
                              onTap: () => Navigator.pop(ctx, product),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (picked != null && mounted) {
      setState(() {
        _selectedProduct = picked;
        _inlineError = null;
      });
    }
  }

  /// Modal لاختيار الشريك لتحميل الهدية الشخصية على جاري الشريك فقط
  Future<void> _openPartnerPickerModal() async {
    final bool isArabic = context.isArabicRead;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    FocusManager.instance.primaryFocus?.unfocus();

    final IssueJsonMap? picked = await showModalBottomSheet<IssueJsonMap>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          height: MediaQuery.of(ctx).size.height * 0.62,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                isArabic
                    ? 'اختر الشريك لتحميل الهدية على جاريه'
                    : 'Select Partner for Current Account Charge',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 15.5,
                  color: primaryNavy,
                ),
              ),
              const Divider(height: 18),
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: _firestore
                      .collection(_shareholdersCollection)
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return Center(
                        child: CircularProgressIndicator(color: brandOrange),
                      );
                    }
                    final docs = snapshot.data!.docs;
                    if (docs.isEmpty) {
                      return Center(
                        child: Text(
                          isArabic
                              ? 'لا يوجد شركاء مسجلون في شاشة الشركاء'
                              : 'No registered partners found',
                          style: const TextStyle(fontFamily: 'Cairo'),
                        ),
                      );
                    }

                    return ListView.separated(
                      itemCount: docs.length,
                      separatorBuilder: (_, _) =>
                      const Divider(height: 1, color: Color(0xFFEEEEEE)),
                      itemBuilder: (_, index) {
                        final Object? raw = docs[index].data();
                        final IssueJsonMap data =
                        raw is Map ? IssueJsonMap.from(raw) : IssueJsonMap();
                        data['id'] = docs[index].id;
                        final String partnerName =
                        (data['name'] ?? data['partnerName'] ?? 'شريك')
                            .toString();
                        final double currentAccount = _toDouble(
                          data['currentAccountBalance'] ??
                              data['personalDrawings'],
                        );

                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                            primaryNavy.withValues(alpha: 0.08),
                            child: Icon(
                              Icons.person_outline_rounded,
                              color: primaryNavy,
                            ),
                          ),
                          title: Text(
                            partnerName,
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Text(
                            isArabic
                                ? 'جاري الشريك الحالي: ${context.fmtNum(_formatCleanMoney(currentAccount))} $currency'
                                : 'Current Account: ${_formatCleanMoney(currentAccount)} $currency',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                            ),
                          ),
                          onTap: () => Navigator.pop(ctx, data),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (picked != null && mounted) {
      setState(() {
        _selectedPartner = picked;
        _inlineError = null;
      });
    }
  }

  /// تنفيذ الصرف الداخلي داخل Transaction ذرية (خصم FIFO + قيد التسويق أو جاري الشريك)
  Future<void> _submitInternalIssue() async {
    if (_isSubmitting) return;
    final bool isArabic = context.isArabicRead;
    FocusManager.instance.primaryFocus?.unfocus();

    if (_selectedProduct == null) {
      setState(() {
        _inlineError = isArabic
            ? 'برجاء اختيار المنتج من المخزون أولاً.'
            : 'Please select a product from stock first.';
      });
      return;
    }

    final int quantityToIssue = _toInt(_quantityController.text);
    final int availableStock = _toInt(_selectedProduct!['stockQuantity']);
    if (quantityToIssue <= 0) {
      setState(() {
        _inlineError = isArabic
            ? 'الكمية يجب أن تكون أكبر من صفر.'
            : 'Quantity must be greater than zero.';
      });
      return;
    }
    if (quantityToIssue > availableStock) {
      setState(() {
        _inlineError = isArabic
            ? 'الكمية المطلوبة أكبر من المتاح بالمخزون (${context.fmtNum(availableStock)}).'
            : 'Requested quantity exceeds available stock ($availableStock).';
      });
      return;
    }

    if (_issueType == _issueTypePartnerPersonal && _selectedPartner == null) {
      setState(() {
        _inlineError = isArabic
            ? 'برجاء اختيار الشريك الذي ستُحمَّل الهدية على جاريه.'
            : 'Please select the partner for personal gift charge.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _inlineError = null;
    });

    final String productId = (_selectedProduct!['id'] ?? '').toString().trim();
    final String recipient = _recipientController.text.trim();
    final String note = _noteController.text.trim();
    final String partnerId =
    (_selectedPartner?['id'] ?? '').toString().trim();
    final String partnerName = (_selectedPartner?['name'] ??
        _selectedPartner?['partnerName'] ??
        '')
        .toString()
        .trim();
    final String performedBy = _auth.currentUser?.email ?? 'admin';

    try {
      double actualFifoCost = 0.0;

      await _firestore.runTransaction((tx) async {
        // 1. جميع القراءات أولاً
        final DocumentReference productRef =
        _firestore.collection('products').doc(productId);
        final DocumentSnapshot productSnap = await tx.get(productRef);

        if (!productSnap.exists || productSnap.data() is! Map) {
          throw Exception('المنتج غير موجود في المخزون');
        }

        DocumentReference? partnerRef;
        DocumentSnapshot? partnerSnap;
        if (_issueType == _issueTypePartnerPersonal && partnerId.isNotEmpty) {
          partnerRef =
              _firestore.collection(_shareholdersCollection).doc(partnerId);
          partnerSnap = await tx.get(partnerRef);
        }

        final IssueJsonMap pData =
        IssueJsonMap.from(productSnap.data() as Map);
        final String liveProductName = (pData['name'] ?? 'منتج').toString();
        final int liveStock = _toInt(pData['stockQuantity']);
        if (liveStock < quantityToIssue) {
          throw Exception(
            'المخزون المتاح حالياً ($liveStock) أقل من الكمية المطلوب صرفها ($quantityToIssue)',
          );
        }

        final Object? rawBatches = pData['batches'];
        final IssueDynamicList batches =
        rawBatches is List ? IssueDynamicList.from(rawBatches) : [];
        batches.sort((a, b) {
          final Timestamp tA = (a is Map && a['dateAdded'] is Timestamp)
              ? a['dateAdded'] as Timestamp
              : Timestamp.now();
          final Timestamp tB = (b is Map && b['dateAdded'] is Timestamp)
              ? b['dateAdded'] as Timestamp
              : Timestamp.now();
          return tA.compareTo(tB);
        });

        final List<IssueJsonMap> updatedBatches = [];
        final List<IssueJsonMap> consumedBatches = [];
        int remainingToDeduct = quantityToIssue;
        double fifoCostSum = 0.0;

        if (batches.isNotEmpty) {
          for (final rawBatch in batches) {
            if (rawBatch is! Map) continue;
            final IssueJsonMap batchMap = IssueJsonMap.from(rawBatch);
            final int batchQty = _toInt(batchMap['quantity']);
            final double batchCost =
            _roundMoney(_toDouble(batchMap['costPrice']));
            if (batchQty <= 0) continue;

            if (remainingToDeduct > 0) {
              if (batchQty > remainingToDeduct) {
                batchMap['quantity'] = batchQty - remainingToDeduct;
                fifoCostSum = _roundMoney(
                  fifoCostSum + (remainingToDeduct * batchCost),
                );
                consumedBatches.add({
                  'batchId': batchMap['batchId'] ?? '',
                  'quantity': remainingToDeduct,
                  'costPrice': batchCost,
                });
                remainingToDeduct = 0;
                updatedBatches.add(batchMap);
              } else {
                fifoCostSum = _roundMoney(fifoCostSum + (batchQty * batchCost));
                consumedBatches.add({
                  'batchId': batchMap['batchId'] ?? '',
                  'quantity': batchQty,
                  'costPrice': batchCost,
                });
                remainingToDeduct -= batchQty;
              }
            } else {
              updatedBatches.add(batchMap);
            }
          }

          if (remainingToDeduct > 0) {
            throw Exception('دفعات الـ FIFO المتاحة غير كافية للصرف');
          }
        } else {
          final double fallbackUnitCost =
          _roundMoney(_toDouble(pData['costPrice']));
          fifoCostSum = _roundMoney(fallbackUnitCost * quantityToIssue);
          consumedBatches.add({
            'batchId': 'legacy_stock',
            'quantity': quantityToIssue,
            'costPrice': fallbackUnitCost,
          });
        }

        actualFifoCost = fifoCostSum;
        final int newStock = batches.isNotEmpty
            ? updatedBatches.fold<int>(
          0,
              (acc, b) => acc + _toInt(b['quantity']),
        )
            : (liveStock - quantityToIssue);
        final Timestamp nowTs = Timestamp.now();

        // 2. تحديث المخزون ودفعات الـ FIFO
        tx.update(productRef, {
          'batches': updatedBatches,
          'stockQuantity': newStock,
          'inStock': newStock > 0,
          'updatedAt': nowTs,
        });

        final String detailSuffix = [
          if (recipient.isNotEmpty) 'المستلم: $recipient',
          if (note.isNotEmpty) note,
        ].join(' — ');

        if (_issueType == _issueTypeMarketing) {
          // البند (1): هدية عميل / عينة تصوير فيديو → مصروف تسويق عام
          final String desc =
              'صرف داخلي (تسويق/عينة/هدية عميل): $liveProductName × $quantityToIssue${detailSuffix.isNotEmpty ? ' ($detailSuffix)' : ''}';

          final DocumentReference ledgerRef =
          _firestore.collection('ledger_entries').doc();
          tx.set(ledgerRef, {
            'id': ledgerRef.id,
            'date': nowTs,
            'timestamp': nowTs,
            'type': 'internal_issue_marketing',
            'transactionType': 'internal_issue_marketing',
            'sourceTrack': 'owned_stock',
            'treasuryAccount': 'inventory_fifo',
            'expenseCategory': 'marketing_gifts',
            'isNonCashStockIssue': true,
            'productId': productId,
            'productName': liveProductName,
            'quantity': quantityToIssue,
            'consumedBatches': consumedBatches,
            'recipient': recipient,
            'note': note,
            'performedBy': performedBy,
            'amount': actualFifoCost,
            'totalDebit': actualFifoCost,
            'totalCredit': actualFifoCost,
            'description': desc,
            'entries': [
              {
                'account': 'مصروف تسويق وهدايا عملاء وعينات',
                'debit': actualFifoCost,
                'credit': 0.0,
              },
              {
                'account': 'المخزون',
                'debit': 0.0,
                'credit': actualFifoCost,
              },
            ],
          });

          // توثيق بند المصروف في expenses (موسوم كصرف مخزني غير نقدي حتى لا يخصم من درج الكاش)
          final DocumentReference expenseRef =
          _firestore.collection('expenses').doc();
          tx.set(expenseRef, {
            'id': expenseRef.id,
            'title': 'هدية عميل / عينة تصوير ($liveProductName)',
            'description': desc,
            'category': 'تسويق وهدايا عملاء',
            'expenseCategory': 'marketing_gifts',
            'sourceTrack': 'owned_stock',
            'treasuryAccount': 'inventory_fifo',
            'isNonCashStockIssue': true,
            'productId': productId,
            'quantity': quantityToIssue,
            'amount': actualFifoCost,
            'ledgerEntryId': ledgerRef.id,
            'performedBy': performedBy,
            'date': nowTs,
            'createdAt': nowTs,
          });
        } else {
          // البند (2): هدية شخصية لصديق/زميل → تُحمّل على جاري الشريك فقط بدون ظلم الشريك الآخر
          final String desc =
              'هدية شخصية من المخزون على جاري الشريك ($partnerName): $liveProductName × $quantityToIssue${detailSuffix.isNotEmpty ? ' ($detailSuffix)' : ''}';

          if (partnerRef != null && partnerSnap != null && partnerSnap.exists) {
            tx.update(partnerRef, {
              'currentAccountBalance': FieldValue.increment(actualFifoCost),
              'personalDrawings': FieldValue.increment(actualFifoCost),
              'personalGiftsTotal': FieldValue.increment(actualFifoCost),
              'updatedAt': nowTs,
            });
          }

          final DocumentReference ledgerRef =
          _firestore.collection('ledger_entries').doc();
          tx.set(ledgerRef, {
            'id': ledgerRef.id,
            'date': nowTs,
            'timestamp': nowTs,
            'type': 'partner_personal_gift',
            'transactionType': 'partner_drawing_stock',
            'sourceTrack': 'owned_stock',
            'treasuryAccount': 'inventory_fifo',
            'partnerId': partnerId,
            'accountId': partnerId,
            'partnerName': partnerName,
            'isPartnerPersonalCharge': true,
            'isNonCashStockIssue': true,
            'productId': productId,
            'productName': liveProductName,
            'quantity': quantityToIssue,
            'consumedBatches': consumedBatches,
            'recipient': recipient,
            'note': note,
            'performedBy': performedBy,
            'amount': actualFifoCost,
            'totalDebit': actualFifoCost,
            'totalCredit': actualFifoCost,
            'description': desc,
            'entries': [
              {
                'account': 'جاري الشريك: $partnerName (هدية شخصية)',
                'debit': actualFifoCost,
                'credit': 0.0,
              },
              {
                'account': 'المخزون',
                'debit': 0.0,
                'credit': actualFifoCost,
              },
            ],
          });
        }
      });

      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _issueType == _issueTypeMarketing
                ? (isArabic
                ? 'تم صرف العينة/الهدية بخصم FIFO (${_formatCleanMoney(actualFifoCost)} ج.م) وقيدها مصروف تسويق ✅'
                : 'Issued as marketing gift/sample (${_formatCleanMoney(actualFifoCost)} EGP FIFO) ✅')
                : (isArabic
                ? 'تم صرف الهدية الشخصية بخصم FIFO (${_formatCleanMoney(actualFifoCost)} ج.م) وتحميلها على جاري الشريك ($partnerName) ✅'
                : 'Issued personal gift (${_formatCleanMoney(actualFifoCost)} EGP FIFO) charged to $partnerName ✅'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
            ),
          ),
          backgroundColor: successGreen,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _inlineError =
              e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isArabic = context.isArabic;
    final String currency = isArabic ? 'ج.م' : 'EGP';
    final int enteredQty = _toInt(_quantityController.text);
    final double estimatedCost = _selectedProduct != null && enteredQty > 0
        ? _estimateFifoCost(_selectedProduct!, enteredQty)
        : 0.0;

    return Directionality(
      textDirection: context.appDirection,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.90,
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.of(context).viewInsets.bottom + 20,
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
                  Icon(Icons.card_giftcard_rounded, color: brandOrange, size: 26),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.tr(
                        'الصرف الداخلي والهدايا والعينات',
                        'Internal Stock Issue & Gifts',
                      ),
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: primaryNavy,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed:
                    _isSubmitting ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const Divider(height: 18),

              // 1. اختيار بند الصرف (تسويق عام vs جاري الشريك)
              Text(
                context.tr('اختر بند الصرف المحاسبي:', 'Select Issue Category:'),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: primaryNavy,
                ),
              ),
              const SizedBox(height: 8),
              _buildTypeCard(
                value: _issueTypeMarketing,
                titleAr: '1) هدية عميل / عينة تصوير فيديو',
                titleEn: '1) Customer Gift / Video Sample',
                subtitleAr: 'يُقيد مصروف تسويق عام على الشركة بتكلفة الـ FIFO',
                subtitleEn:
                'Booked as general company marketing expense at FIFO cost',
                icon: Icons.campaign_rounded,
                isArabic: isArabic,
              ),
              const SizedBox(height: 8),
              _buildTypeCard(
                value: _issueTypePartnerPersonal,
                titleAr: '2) هدية شخصية لصديق / زميل',
                titleEn: '2) Personal Gift (Friend / Colleague)',
                subtitleAr:
                'تُحمَّل على «جاري الشريك» فقط بدون المساس بنصيب الشريك الآخر',
                subtitleEn:
                'Charged strictly to partner current account (fair to partners)',
                icon: Icons.person_pin_rounded,
                isArabic: isArabic,
              ),
              const SizedBox(height: 14),

              // 2. اختيار المنتج من المخزون عبر Modal
              InkWell(
                onTap: _isSubmitting ? null : _openProductPickerModal,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F7FA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _selectedProduct != null
                          ? brandOrange
                          : Colors.grey.shade300,
                      width: _selectedProduct != null ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.inventory_2_rounded, color: brandOrange),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.tr('المنتج المصروف *', 'Stock Product *'),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                color: Colors.black54,
                              ),
                            ),
                            Text(
                              _selectedProduct != null
                                  ? (_selectedProduct!['name'] ?? '').toString()
                                  : context.tr(
                                'اضغط لاختيار منتج من المخزون...',
                                'Tap to select stock product...',
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 13.5,
                                color: primaryNavy,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.keyboard_arrow_down_rounded),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // 3. اختيار الشريك (إلزامي في حالة الهدية الشخصية)
              if (_issueType == _issueTypePartnerPersonal) ...[
                InkWell(
                  onTap: _isSubmitting ? null : _openPartnerPickerModal,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: brandOrange, width: 1.4),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.handshake_rounded, color: primaryNavy),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.tr(
                                  'الشريك المُحمَّل عليه التكلفة *',
                                  'Charged Partner *',
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11,
                                  color: Colors.black54,
                                ),
                              ),
                              Text(
                                _selectedPartner != null
                                    ? (_selectedPartner!['name'] ??
                                    _selectedPartner!['partnerName'] ??
                                    '')
                                    .toString()
                                    : context.tr(
                                  'اضغط لاختيار الشريك...',
                                  'Tap to select partner...',
                                ),
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                  color: primaryNavy,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.keyboard_arrow_down_rounded),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // 4. الكمية + المستلم + الملاحظة
              Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _quantityController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textAlign: TextAlign.center,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: primaryNavy,
                      ),
                      decoration: InputDecoration(
                        labelText: context.tr('الكمية *', 'Qty *'),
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
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _recipientController,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'اسم المستلم / الجهة (اختياري)',
                          'Recipient Name (Optional)',
                        ),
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
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _noteController,
                maxLines: 2,
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 13),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'ملاحظة / سبب الصرف (اختياري)',
                    'Reason / Note (Optional)',
                  ),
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

              if (_selectedProduct != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: primaryNavy.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: primaryNavy.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        context.tr(
                          'التكلفة الفعلية المخصومة (FIFO):',
                          'Actual FIFO Cost Deducted:',
                        ),
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          color: primaryNavy,
                        ),
                      ),
                      Text(
                        '${context.fmtNum(_formatCleanMoney(estimatedCost))} $currency',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                          color: brandOrange,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (_inlineError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _inlineError!,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.red.shade700,
                  ),
                ),
              ],

              const SizedBox(height: 16),
              SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _isSubmitting ? null : _submitInternalIssue,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: brandOrange,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: _isSubmitting
                      ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                      : const Icon(Icons.check_circle_rounded),
                  label: Text(
                    context.tr(
                      'اعتماد الصرف وتوليد القيد المحاسبي',
                      'Approve Issue & Post Entry',
                    ),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTypeCard({
    required String value,
    required String titleAr,
    required String titleEn,
    required String subtitleAr,
    required String subtitleEn,
    required IconData icon,
    required bool isArabic,
  }) {
    final bool active = _issueType == value;
    return InkWell(
      onTap: _isSubmitting
          ? null
          : () => setState(() {
        _issueType = value;
        _inlineError = null;
      }),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(11),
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
            Icon(icon, color: active ? brandOrange : primaryNavy, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isArabic ? titleAr : titleEn,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: primaryNavy,
                    ),
                  ),
                  Text(
                    isArabic ? subtitleAr : subtitleEn,
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11,
                      color: Colors.black54,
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
}